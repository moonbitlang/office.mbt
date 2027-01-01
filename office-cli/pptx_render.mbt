///|
priv struct OfficePptxLayout {
  model : @pagelayout.PageModel
  fonts : @layout_fonts.FontRegistry
  font_substitutions : Array[String]
  unsupported : Array[@pagelayout_pptx.PresentationFinding]
  charts_rendered : Int32
  chart_placeholders : Int32
  images_omitted : Int32
}

///|
/// Read an optional font catalog for slide rendering. Explicit font bytes and
/// fallback chains are shared by measurement and drawing.
async fn office_pptx_layout(
  source : OfficeReadPackage,
  matches : @argparse.Matches,
  preview~ : Bool = false,
  pdf_text_metrics~ : Bool = false,
) -> OfficePptxLayout {
  let fonts = @layout_fonts.FontRegistry::new()
  let fallback : Map[String, Array[String]] = Map([])
  if matches.values.get("font-manifest") is Some([path]) {
    let document = @afs.read_text(path)
    let manifest = @json.parse(document)
    guard manifest is Array(entries) else {
      raise CliFailure(
        @lib.protocol_error(
          "office.invalid_arguments", "font manifest must be an array",
        ),
      )
    }
    for entry in entries {
      guard entry
        is {
          "family": String(family),
          "path": String(font_path),
          "bold": False
          | True as bold,
          "italic": False
          | True as italic,
          ..
        } else {
        raise CliFailure(
          @lib.protocol_error(
            "office.invalid_arguments", "font entry needs family, path, bold and italic",
          ),
        )
      }
      let face_index = match entry {
        { "face_index": Number(n, ..), .. } if n >= 0 &&
          n <= 2147483647 &&
          n == n.floor() => Some(n.to_int())
        { "face_index": _, .. } =>
          raise CliFailure(
            @lib.protocol_error(
              "office.invalid_arguments", "font face_index must be a non-negative integer",
            ),
          )
        _ => None
      }
      let input = @afs.open(font_path, mode=ReadOnly)
      defer input.close()
      guard input.size() <= office_read_max_package_bytes.to_int64() else {
        raise CliFailure(
          @lib.protocol_error(
            "office.pptx.resource_limit", "font program exceeds input byte limit",
          ),
        )
      }
      fonts.register(
        family,
        input.read_all(),
        face_index?,
        bold=bold is True,
        italic=italic is True,
      )
      |> ignore
      if entry is { "fallback_for": Array(families), .. } {
        for candidate in families {
          guard candidate is String(source) else {
            raise CliFailure(
              @lib.protocol_error(
                "office.invalid_arguments", "font fallback families must be strings",
              ),
            )
          }
          if !fallback.contains(source) {
            fallback[source] = []
          }
          fallback[source].push(family)
        }
      }
    }
  }
  let layout = @pagelayout_pptx.layout_presentation(
    source.bytes,
    fonts~,
    font_fallbacks=fallback,
    allow_bundled_fallbacks=true,
    skip_unsupported=preview,
    pdf_text_metrics~,
  ) catch {
    error =>
      raise CliFailure(
        @lib.protocol_error(
          "office.pptx.render_failed",
          "cannot lay out this presentation: \{error}",
        ),
      )
  }
  {
    model: layout.model,
    fonts: pptx_offline_fonts(layout.model, layout.fonts),
    font_substitutions: layout.font_substitutions,
    unsupported: layout.unsupported,
    charts_rendered: layout.charts_rendered,
    chart_placeholders: layout.chart_placeholders,
    images_omitted: layout.images_omitted,
  }
}

///|
/// A requested style may share its physical face with other styles. Subset
/// once per measured face, across every run and page. A cmap entry alone
/// survives subsetting even when the corresponding outline was dropped.
fn pptx_offline_fonts(
  model : @pagelayout.PageModel,
  fonts : @layout_fonts.FontRegistry,
) -> @layout_fonts.FontRegistry raise {
  let faces : Map[(String, Bool, Bool), Map[Int32, Unit]] = Map([])
  let characters = model.fonts.map(font => {
    let family = fonts.resolve_family(font.family)
    if fonts.registered_face(family, bold=font.bold, italic=font.italic)
      is Some(_) {
      return None
    }
    let face = fonts.face(family, bold=font.bold, italic=font.italic)
    let key = (face.family, face.bold, face.italic)
    if !faces.contains(key) {
      faces[key] = Map([])
    }
    // Chromium can derive font-size-adjust from the x outline when it
    // loads a subset, even if every displayed glyph is an ideograph.
    if font.family.to_lower() == "klee" && face.family == "Noto Sans SC" {
      faces[key]['x'.to_int()] = ()
    }
    Some(faces[key])
  })
  fn record(run : @pagelayout.GlyphRun) {
    guard characters[run.font] is Some(chars) else { return }
    for char in run.text {
      chars[char.to_int()] = ()
    }
  }
  for page in model.pages {
    for item in page.items {
      match item {
        Text(run) => record(run)
        Graphic(graphic) =>
          for op in graphic.ops {
            match op {
              Text(run)
              | PaintedText(run, _)
              | ClipText(run)
              | GlowingText(run, _, _) => record(run)
              _ => ()
            }
          }
        _ => ()
      }
    }
  }
  let catalog = fonts.clone()
  for key, chars in faces {
    let (family, bold, italic) = key
    if @fontoutlines.browser_sfnt(
        family,
        bold~,
        italic~,
        codepoints=chars.keys().to_array(),
      )
      is Some(program) {
      catalog.register(family, program, bold~, italic~) |> ignore
    }
  }
  catalog
}

///|
async fn office_preview_render_pptx(
  source : OfficeReadPackage,
  matches : @argparse.Matches,
) -> (String, OfficePreviewStats) {
  let layout = office_pptx_layout(source, matches, preview=true)
  guard layout.model.pages.length() <= office_render_max_pages else {
    raise CliFailure(
      @lib.protocol_error(
        "office.pptx.resource_limit", "presentation exceeds slide limit",
      ),
    )
  }
  let html = StringBuilder()
  html.write_string(
    "<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><title>",
  )
  html.write_string(@xlsx2html.escape_html(source.file))
  html.write_string(
    "</title><style>body{margin:0;padding:24px;background:#252525;color:#eee;font:14px system-ui}.slide{max-width:1200px;margin:0 auto 24px}.slide svg{display:block;width:100%;height:auto;background:white}.slide figcaption{padding:8px 0}</style></head><body>",
  )
  let warnings = []
  if !layout.unsupported.is_empty() {
    html.write_string(
      "<details><summary>Layout limitations (\{layout.unsupported.length()})</summary><ul>",
    )
    for finding in layout.unsupported {
      if warnings.length() >= office_preview_max_warnings {
        break
      }
      let warning = office_preview_clean_text(
        bounded_text(finding.to_string(), 240),
      )
      warnings.push(warning)
      html.write_string("<li>" + @xlsx2html.escape_html(warning) + "</li>")
    }
    html.write_string("</ul></details>")
  }
  for substitution in layout.font_substitutions {
    if warnings.length() >= office_preview_max_warnings {
      break
    }
    warnings.push(
      office_preview_clean_text(
        bounded_text("Font substitution: " + substitution, 240),
      ),
    )
  }
  let mut images = 0
  let pages = @pagelayout_svg.render_inline_pages(
    layout.model,
    fonts=layout.fonts,
  )
  for (index, svg) in pages {
    let page = layout.model.pages[index]
    html.write_string(
      "<figure class=\"slide\" data-slide=\"\{index+1}\"><figcaption>\{index+1} / \{layout.model.pages.length()}</figcaption>",
    )
    html.write_string(svg)
    html.write_string("</figure>")
    for item in page.items {
      if item is Graphic(graphic) {
        for op in graphic.ops {
          if op is Image(_) {
            images += 1
          }
        }
      }
    }
    guard html.to_string().length() <= office_preview_max_output_bytes else {
      raise CliFailure(
        @lib.protocol_error(
          "office.pptx.resource_limit", "preview exceeds output byte limit",
        ),
      )
    }
  }
  html.write_string("</body></html>")
  (
    html.to_string(),
    {
      charts_rendered: layout.charts_rendered,
      charts_placeholder: layout.chart_placeholders,
      truncated_sheets: [],
      images_embedded: images,
      images_omitted: layout.images_omitted,
      warnings,
      slides_rendered: Some(layout.model.pages.length()),
    },
  )
}
