///|
test "TrueType and CFF programs travel from the catalog into standalone SVG" {
  for program in [@testfonts.probe_ttf(), @testfonts.probe_cff()] {
    let fonts = @fonts.FontRegistry::new()
    let face = fonts.register("Probe", program)
    inspect(face.ascent_pt(10), content="8")
    inspect(face.typographic_descent_pt(10), content="-3")
    inspect(face.typographic_line_height_pt(10), content="11")
    inspect(face.underline_offset_pt(10), content="1.2")
    inspect(face.underline_width_pt(10), content="0.6")
    inspect(face.kerning_pt(65, 66, 10), content="-1")
    inspect(face.kerning_pt(66, 65, 10), content="-0.5")
    inspect(face.kerning_pt(65, 32, 10), content="0")
    let body =
      #|<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr sz="1200"><a:latin typeface="Probe"/></a:rPr><a:t>A  B</a:t></a:r></a:p></p:txBody>
    let layout = layout_presentation(
      source_package([source_slide(source_shape(body))], [0]),
      fonts~,
    )
    assert_eq(
      layout.fonts.registered_face("Probe").unwrap().sfnt,
      Some(program),
    )
    let svg = @svg.render_page(layout.model, 0, fonts=layout.fonts)
    assert_true(svg.contains("@font-face"))
    assert_true(svg.contains("data:font/otf;base64,"))
    assert_true(svg.contains("text-rendering=\"geometricPrecision\""))
    assert_true(svg.contains("xml:space=\"preserve\""))
    assert_true(svg.contains(">A  B</text>"))
  }
}

///|
test "inline pages share font programs only within the same HTML document" {
  let fonts = @fonts.FontRegistry::new()
  fonts.register("Probe", @testfonts.probe_ttf()) |> ignore
  let slide = source_slide(source_shape(probe_body("AB")))
  let layout = layout_presentation(
    source_package([slide, slide], [0, 1]),
    fonts~,
  )
  for svg in @svg.render_pages(layout.model, fonts=layout.fonts) {
    assert_true(svg.contains("data:font/otf;base64,"))
  }
  for _ in 0..<2 {
    let pages = @svg.render_inline_pages(layout.model, fonts=layout.fonts).collect()
    assert_eq(pages.length(), 2)
    for (index, svg) in pages {
      assert_eq(svg.contains("data:font/otf;base64,"), index == 0)
      assert_true(svg.contains(">AB</text>"))
    }
  }
}

///|
test "an optional local face is quoted inside the SVG font rule" {
  let fonts = @fonts.FontRegistry::new()
  fonts.register("Probe", @testfonts.probe_ttf(), local_name="O'Neil</style>&")
  |> ignore
  let layout = layout_presentation(
    source_package([source_slide(source_shape(probe_body("AB")))], [0]),
    fonts~,
  )
  let svg = @svg.render_page(layout.model, 0, fonts=layout.fonts)
  assert_true(
    svg.contains(
      "local('O\\27 Neil\\3c \\2f style\\3e \\26 '),url(data:font/otf;base64,",
    ),
  )
  assert_eq(svg.split("</style>").count(), 2)
}

///|
test "kerning crosses rich text runs and honors the run's size threshold" {
  let fonts = @fonts.FontRegistry::new()
  fonts.register("Probe", @testfonts.probe_ttf()) |> ignore
  fn render(threshold : String) -> Array[@pagelayout.GlyphRun] raise {
    let body = "<p:txBody><a:bodyPr lIns=\"0\" tIns=\"0\"/><a:lstStyle/><a:p>" +
      "<a:r><a:rPr sz=\"1200\" kern=\"\{threshold}\"><a:latin typeface=\"Probe\"/></a:rPr><a:t>A</a:t></a:r>" +
      "<a:r><a:rPr sz=\"1200\" kern=\"\{threshold}\"><a:latin typeface=\"Probe\"/><a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill></a:rPr><a:t>BA</a:t></a:r>" +
      "</a:p></p:txBody>"
    text_runs(
      layout_presentation(
        source_package([source_slide(source_shape(body))], [0]),
        fonts~,
      ).model,
      0,
    )
  }
  debug_inspect(
    render("100").map(run => (run.text, run.x_pt, run.advances_pt)),
    content=(
      #|[("A", 0, [6.05]), ("BA", 6.05, [6.65, 7.25])]
    ),
  )
  debug_inspect(
    render("0").map(run => (run.text, run.x_pt, run.advances_pt)),
    content=(
      #|[("A", 0, [7.25]), ("BA", 7.25, [7.25, 7.25])]
    ),
  )
  debug_inspect(
    render("2000").map(run => (run.text, run.x_pt, run.advances_pt)),
    content=(
      #|[("A", 0, [7.25]), ("BA", 7.25, [7.25, 7.25])]
    ),
  )
}

///|
test "absent kerning threshold disables pair adjustments" {
  let fonts = @fonts.FontRegistry::new()
  fonts.register("Probe", @testfonts.probe_ttf()) |> ignore
  let body =
    #|<p:txBody><a:bodyPr lIns="0" tIns="0"/><a:lstStyle/><a:p><a:r><a:rPr sz="1000"><a:latin typeface="Probe"/></a:rPr><a:t>AB</a:t></a:r></a:p></p:txBody>
  let runs = text_runs(
    layout_presentation(
      source_package([source_slide(source_shape(body))], [0]),
      fonts~,
    ).model,
    0,
  )
  debug_inspect(runs[0].advances_pt, content="[6, 6]")
}

///|
test "PPTX uses the run language for default kinsoku and respects an explicit override" {
  let body =
    #|<p:txBody><a:bodyPr lIns="0" rIns="0" tIns="0" bIns="0"/><a:lstStyle/><a:p><a:r><a:rPr lang="en-US" sz="1200"><a:latin typeface="Probe"/><a:ea typeface="Probe"/></a:rPr><a:t>中中，中</a:t></a:r></a:p></p:txBody>
  fn layout_for(language : String, custom : Bool) -> Array[String] raise {
    let shape = source_shape(body.replace(old="en-US", new=language)).replace(
      old="cx=\"1270000\"",
      new="cx=\"184150\"",
    )
    let bytes = source_package([source_slide(shape)], [0])
    let fonts = @fonts.FontRegistry::new()
    fonts.register("Probe", @testfonts.probe_ttf()) |> ignore
    let bytes = if custom {
      let archive = @zip.read_all(bytes)
      let source = @utf8.decode(archive.get("ppt/presentation.xml").unwrap())
      archive.replace(
        "ppt/presentation.xml",
        @utf8.encode(
          source.replace(
            old="</p:presentation>",
            new="<p:kinsoku lang=\"zh-CN\" invalStChars=\"\" invalEndChars=\"\"/></p:presentation>",
          ),
        ),
      )
      |> ignore
      @zip.write(archive)
    } else {
      bytes
    }
    text_runs(layout_presentation(bytes, fonts~).model, 0).map(run => run.text)
  }
  debug_inspect(
    layout_for("en-US", false),
    content=(
      #|["中中", "，中"]
    ),
  )
  debug_inspect(
    layout_for("zh-CN", false),
    content=(
      #|["中", "中，", "中"]
    ),
  )
  debug_inspect(
    layout_for("ko-KR", false),
    content=(
      #|["中中", "，中"]
    ),
  )
  debug_inspect(
    layout_for("zh-CN", true),
    content=(
      #|["中中", "，中"]
    ),
  )
}

///|
test "a supplied face takes precedence before decoding an unsupported embedded container" {
  let fonts = @fonts.FontRegistry::new()
  fonts.register("Probe", @testfonts.probe_ttf()) |> ignore
  let source =
    #|<p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><p:embeddedFontLst><p:embeddedFont><p:font typeface="Probe"/><p:regular r:id="unneeded"/></p:embeddedFont></p:embeddedFontLst></p:presentation>
  register_embedded_fonts(
    @opc.Package::new(),
    "/ppt/presentation.xml",
    parse_root(@utf8.encode(source).to_fixedarray()),
    fonts,
  )
  assert_false(fonts.is_sealed())
  assert_eq(
    fonts.registered_face("Probe").unwrap().sfnt,
    Some(@testfonts.probe_ttf()),
  )
}

///|
test "missing glyphs fail before exporting a slide with replacement boxes" {
  let body =
    #|<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr><a:latin typeface="Probe"/></a:rPr><a:t>Z</a:t></a:r></a:p></p:txBody>
  try
    layout_presentation(
      source_package([source_slide(source_shape(body))], [0]),
      fonts=probe_fonts(),
    )
  catch {
    MissingFont(message) =>
      if !message.to_lower().contains("lacks u+5a") {
        fail(message)
      }
    error => raise error
  } noraise {
    _ => fail("a missing glyph must not become a replacement box")
  }
}

///|
test "a pair of em dashes can end a line before a Latin word" {
  let fonts = @fonts.FontRegistry::new()
  let face = @fonts.FaceMetrics::new(
    family="Dash",
    units_per_em=1000,
    ascender=800,
    descender=-200,
    line_gap=0,
    advances=[600, 600],
    cmap=Map([(32, 1), (65, 1), (66, 1), (0x4e2d, 1), (0x2014, 1)]),
  )
  fonts.register_standard("Dash", face, standard="Helvetica") |> ignore
  let body =
    #|<p:txBody><a:bodyPr lIns="0" rIns="0" tIns="0" bIns="0"/><a:lstStyle/><a:p><a:r><a:rPr lang="en-US" sz="1000"><a:latin typeface="Dash"/><a:ea typeface="Dash"/></a:rPr><a:t>中——AB</a:t></a:r></a:p></p:txBody>
  let shape = source_shape(body).replace(
    old="cx=\"1270000\"",
    new="cx=\"304800\"",
  )
  let runs = text_runs(
    layout_presentation(source_package([source_slide(shape)], [0]), fonts~).model,
    0,
  )
  assert_eq(runs.map(run => run.text), ["中", "——", "AB"])
  assert_eq(runs[0].baseline_pt, runs[1].baseline_pt)
  assert_true(runs[2].baseline_pt > runs[1].baseline_pt)
}

///|
test "explicit breaks are layout controls rather than missing font glyphs" {
  let body =
    #|<p:txBody><a:bodyPr lIns="0" tIns="0"/><a:lstStyle/><a:p><a:pPr><a:defRPr sz="1200"><a:latin typeface="Probe"/></a:defRPr></a:pPr><a:r><a:t>A</a:t></a:r><a:br><a:rPr sz="1200"><a:latin typeface="Probe"/></a:rPr></a:br><a:r><a:t>B</a:t></a:r></a:p></p:txBody>
  let runs = text_runs(
    layout_presentation(
      source_package([source_slide(source_shape(body))], [0]),
      fonts=probe_fonts(),
    ).model,
    0,
  )
  assert_eq(runs.map(run => run.text), ["A", "B"])
  assert_true(runs[1].baseline_pt > runs[0].baseline_pt)
}

///|
test "PowerPoint measurement rounding is symmetric across runtimes" {
  assert_eq(pptx_advance(1.0625), 1.125)
  assert_eq(pptx_advance(-1.0625), -1.125)
  assert_eq(pptx_round(-0.125, 100), -0.13)
}

///|
test "allow_bundled_fallbacks resolves non-CJK symbols across bundled faces" {
  let body =
    #|<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr sz="1600"><a:latin typeface="Libertinus Serif"/></a:rPr><a:t>✓ Fast ⇒ Safe ★ ◆ ▲</a:t></a:r><a:r><a:rPr sz="1400"><a:latin typeface="DejaVu Sans Mono"/></a:rPr><a:t> fn main</a:t></a:r></a:p></p:txBody>
  let layout = layout_presentation(
    source_package([source_slide(source_shape(body))], [0]),
    allow_bundled_fallbacks=true,
  )
  assert_eq(layout.unsupported, [])
  assert_eq(layout.model.validate(), [])
  let runs = text_runs(layout.model, 0)
  let run_families = runs.map(run => {
    (run.text, layout.model.fonts[run.font].family)
  })
  assert_true(run_families.contains(("✓", "Noto Sans SC")))
  assert_true(run_families.contains((" Fast ", "Liberation Serif")))
  assert_true(run_families.contains(("⇒", "Noto Sans SC")))
  assert_true(run_families.contains((" fn main", "Liberation Mono")))
  assert_true(
    layout.font_substitutions.contains("Libertinus Serif → Noto Sans SC"),
  )
  assert_true(
    layout.font_substitutions.contains("DejaVu Sans Mono → Liberation Mono"),
  )
}

///|
test "pitchFamily substitution hints pick bundled monospace, serif and sans faces" {
  let body =
    #|<p:txBody><a:bodyPr/><a:lstStyle/><a:p>
    #|<a:r><a:rPr sz="1200"><a:latin typeface="CustomCode" pitchFamily="49"/></a:rPr><a:t>x</a:t></a:r>
    #|<a:r><a:rPr sz="1200"><a:latin typeface="CustomBook" pitchFamily="18"/></a:rPr><a:t>y</a:t></a:r>
    #|<a:r><a:rPr sz="1200"><a:latin typeface="CustomUi" pitchFamily="34"/></a:rPr><a:t>z</a:t></a:r>
    #|<a:r><a:rPr sz="1200"><a:latin typeface="Calibri" pitchFamily="34"/></a:rPr><a:t>a</a:t></a:r>
    #|<a:r><a:rPr sz="1200"><a:latin typeface="OutOfRange" pitchFamily="-3"/></a:rPr><a:t>b</a:t></a:r>
    #|<a:r><a:rPr sz="1200"><a:latin typeface="+mn-lt" pitchFamily="49"/></a:rPr><a:t>c</a:t></a:r>
    #|</a:p></p:txBody>
  let layout = layout_presentation(
    source_package([source_slide(source_shape(body))], [0]),
    allow_bundled_fallbacks=true,
  )
  assert_eq(layout.model.validate(), [])
  // The model can retain a local name for SVG. Resolve it through the
  // same catalog as the PDF writer to check the actual measured family.
  let run_families = text_runs(layout.model, 0).map(run => {
    (run.text, layout.fonts.resolve_family(layout.model.fonts[run.font].family))
  })
  assert_true(layout.font_substitutions.contains("Calibri → Carlito"))
  assert_eq(run_families, [
    ("x", "Liberation Mono"),
    ("y", "Liberation Serif"),
    ("z", "Liberation Sans"),
    ("a", "Carlito"),
    ("b", "Carlito"),
    ("c", "Carlito"),
  ])
  assert_true(
    layout.font_substitutions.contains("CustomCode → Liberation Mono"),
  )
  assert_true(
    layout.font_substitutions.contains("CustomBook → Liberation Serif"),
  )
  assert_true(
    layout.font_substitutions.contains("CustomUi → Liberation Sans"),
  )
}

///|
test "missing Georgia keeps English and French justified breaks across rich text" {
  // The two frames in office-viewer #22 use the minor Latin theme face.
  // Use its resolved name here to exercise layout without a theme fixture.
  fn frame(width : String, words : Array[String]) -> String {
    let runs = words
      .map(word => {
        "<a:r><a:rPr sz=\"1520\" kern=\"100\"><a:latin typeface=\"Georgia\"/></a:rPr><a:t>\{word}</a:t></a:r>"
      })
      .join("")
    source_shape(
      "<p:txBody><a:bodyPr lIns=\"0\" rIns=\"0\"/><a:p><a:pPr algn=\"just\"/>\{runs}</a:p></p:txBody>",
    ).replace(old="cx=\"1270000\"", new="cx=\"\{width}\"")
  }
  let english = frame("4527931", [
    "“To see a W", "orld in a Grain of Sand, and a Heaven in a Wild Flower, hold Infinity in the palm of your hand, and Eternity in an hour.”",
  ])
  let french = frame("4945380", [
    "L’homme n’est qu’un roseau, le plus faible de la nature ; mais c’est un roseau pensant : quand l’univers l’écraserait, toute notre dignité consiste en la pensée.",
  ])
  let layout = layout_presentation(
    source_package([source_slide(english), source_slide(french)], [0, 1]),
    allow_bundled_fallbacks=true,
  )
  fn lines(page : Int32) -> Array[String] {
    let result : Array[String] = []
    let mut baseline = None
    for run in text_runs(layout.model, page) {
      if baseline == Some(run.baseline_pt) {
        result[result.length() - 1] += run.text
      } else {
        result.push(run.text)
        baseline = Some(run.baseline_pt)
      }
    }
    result.map(line => line.trim().to_owned())
  }
  assert_eq(lines(0), [
    "“To see a World in a Grain of Sand, and a Heaven in", "a Wild Flower, hold Infinity in the palm of your",
    "hand, and Eternity in an hour.”",
  ])
  assert_eq(lines(1), [
    "L’homme n’est qu’un roseau, le plus faible de la nature ;", "mais c’est un roseau pensant : quand l’univers",
    "l’écraserait, toute notre dignité consiste en la pensée.",
  ])
  assert_true(
    layout.fonts.registered_face(SerifSubstitute) is Some({ sfnt: Some(_), .. }),
  )
  let svg = @svg.render_page(layout.model, 0, fonts=layout.fonts)
  assert_true(svg.contains("src:local('Georgia'),url(data:font/otf;base64,"))
}

///|
test "Georgia advance substitution respects caller fonts, fallback lists and style" {
  let body = probe_body("AB").replace(old="Probe", new="Georgia")
  let bytes = source_package([source_slide(source_shape(body))], [0])
  let fonts = @fonts.FontRegistry::new()
  fonts.register("Georgia", @testfonts.probe_ttf()) |> ignore
  let specified = layout_presentation(
    bytes,
    fonts~,
    allow_bundled_fallbacks=true,
  )
  let alternate = layout_presentation(
    bytes,
    fonts=probe_fonts(),
    font_fallbacks={ "Georgia": ["Probe"] },
    allow_bundled_fallbacks=true,
  )
  let first = text_runs(specified.model, 0)[0]
  let second = text_runs(alternate.model, 0)[0]
  assert_eq(specified.model.fonts[first.font].family, "Georgia")
  assert_eq(alternate.model.fonts[second.font].family, "Probe")
  assert_eq(first.advances_pt, second.advances_pt)
  let svg = @svg.render_page(specified.model, 0, fonts=specified.fonts)
  assert_false(svg.contains("local("))
  assert_false(specified.fonts.is_registered(SerifSubstitute))
  assert_false(alternate.fonts.is_registered(SerifSubstitute))
  let catalog = PresentationFonts::new(@fonts.FontRegistry::new())
  for bold in [true, false] {
    for italic in [true, false] {
      let face = catalog.supplement(SerifSubstitute, bold~, italic~)
      assert_eq((face.bold, face.italic), (bold, italic))
      assert_true(face.has_char(0x201c) && face.has_char(0x00e9))
      // Borrowing To / Wo kerning from another serif pulls the next word
      // across the break even when every advance agrees with Georgia.
      assert_eq(face.kerning_pt(84, 111, 16), 0)
      assert_eq(face.kerning_pt(87, 111, 16), 0)
    }
  }
}

///|
test "local CJK families can precede the bundled face but never override an explicit chain" {
  for family in ["Klee", "SimSong", "簡宋"] {
    let body =
      $|<p:txBody><a:bodyPr/><a:p><a:r><a:rPr><a:ea typeface="\{family}"/></a:rPr>
      $|<a:t>中</a:t></a:r></a:p></p:txBody>
    let bytes = source_package([source_slide(source_shape(body))], [0])
    let implicit = layout_presentation(bytes, allow_bundled_fallbacks=true)
    let svg = @svg.render_page(implicit.model, 0, fonts=implicit.fonts)
    let names = match family {
      "簡宋" => "簡宋, SimSong"
      "Klee" => "Klee, Klee One"
      _ => family
    }
    assert_true(svg.contains("font-family=\"\{names}, Noto Sans SC\""))
    assert_eq(
      implicit.model.fonts[text_runs(implicit.model, 0)[0].font].family,
      family,
    )
    let fonts = @fonts.FontRegistry::new()
    fonts.register("Probe", @testfonts.probe_ttf()) |> ignore
    let chain : Map[String, Array[String]] = Map([])
    chain[family] = ["Probe"]
    let explicit = layout_presentation(
      bytes,
      fonts~,
      font_fallbacks=chain,
      allow_bundled_fallbacks=true,
    )
    let svg = @svg.render_page(explicit.model, 0, fonts=explicit.fonts)
    assert_true(svg.contains("font-family=\"Probe\""))
    assert_false(svg.contains(names + ", Noto Sans SC"))
  }
}

///|
test "Calibri fallback uses default title kerning while honoring authored thresholds" {
  fn width(size : Int32, threshold : String) -> Double raise {
    let body =
      $|<p:txBody><a:bodyPr lIns="0" wrap="none"/><a:p>
      $|<a:r><a:rPr sz="\{size}" \{threshold}><a:latin typeface="Calibri"/></a:rPr><a:t>T</a:t></a:r>
      $|<a:r><a:rPr sz="\{size}" \{threshold}><a:latin typeface="Calibri"/></a:rPr><a:t>e</a:t></a:r>
      $|</a:p></p:txBody>
    let result = layout_presentation(
      source_package([source_slide(source_shape(body))], [0]),
      allow_bundled_fallbacks=true,
    )
    text_runs(result.model, 0)[0].advances_pt[0]
  }
  let no_kern = width(4400, "kern=\"0\"")
  assert_eq(width(4400, "kern=\"4500\""), no_kern)
  assert_eq(width(4400, ""), no_kern - 3.91)
  assert_eq(width(4400, "kern=\"1200\""), no_kern - 3.91)
  assert_eq(width(1100, ""), width(1100, "kern=\"0\""))
  assert_eq(width(1200, ""), width(1200, "kern=\"100\""))
}

///|
test "authored Calibri uses the same kerning threshold with a registered face" {
  let fonts = @fonts.FontRegistry::new()
  fonts.register("Calibri", @testfonts.probe_ttf()) |> ignore
  fn render(threshold : String) -> @pagelayout.GlyphRun raise {
    let body =
      $|<p:txBody><a:bodyPr/><a:p><a:r><a:rPr sz="1200" \{threshold}><a:latin typeface="Calibri"/></a:rPr>
      $|<a:t>AB</a:t></a:r></a:p></p:txBody>
    let result = layout_presentation(
      source_package([source_slide(source_shape(body))], [0]),
      fonts~,
      allow_bundled_fallbacks=true,
    )
    let run = text_runs(result.model, 0)[0]
    assert_eq(result.model.fonts[run.font].family, "Calibri")
    run
  }
  let plain = render("kern=\"0\"")
  let kerned = render("")
  // The adjustment comes from this face's own AB pair, not Carlito's.
  assert_eq(kerned.advances_pt[0], plain.advances_pt[0] - 1.2)
  assert_eq(kerned.advances_pt[1], plain.advances_pt[1])
  assert_eq(plain.advances_pt, render("kern=\"1300\"").advances_pt)
}

///|
test "implicit Calibri exposes the installed family without moving text or changing explicit fallbacks" {
  for family in ["Calibri", "Calibri Light"] {
    let body =
      $|<p:txBody><a:bodyPr wrap="none"/><a:p><a:r><a:rPr b="1" sz="1800">
      $|<a:latin typeface="\{family}"/></a:rPr><a:t>Test A</a:t></a:r></a:p></p:txBody>
    let bytes = source_package([source_slide(source_shape(body))], [0])
    let implicit = layout_presentation(bytes, allow_bundled_fallbacks=true)
    let svg = @svg.render_page(implicit.model, 0, fonts=implicit.fonts)
    assert_true(svg.contains("font-family=\"\{family}, Carlito\""))
    assert_true(svg.contains("font-size-adjust:cap-height 0.6318359375"))
    let chain : Map[String, Array[String]] = Map([])
    chain[family] = ["Carlito"]
    let explicit = layout_presentation(
      bytes,
      allow_bundled_fallbacks=true,
      font_fallbacks=chain,
    )
    let plain = @svg.render_page(explicit.model, 0, fonts=explicit.fonts)
    assert_true(plain.contains("font-family=\"Carlito\""))
    assert_false(plain.contains("font-size-adjust"))
    let first = text_runs(implicit.model, 0)[0]
    let second = text_runs(explicit.model, 0)[0]
    assert_eq(first.advances_pt, second.advances_pt)
    assert_eq(first.baseline_pt, second.baseline_pt)
    assert_true(implicit.model.fonts[first.font].bold)
  }
}

///|
test "the Calibri cap-height adjustment leaves a supplied face at its authored size" {
  let fonts = @fonts.FontRegistry::new()
  fonts.register("Calibri", @testfonts.probe_ttf()) |> ignore
  let body =
    $|<p:txBody><a:bodyPr/><a:p><a:r><a:rPr sz="2000"><a:latin typeface="Calibri"/></a:rPr>
    $|<a:t>AB</a:t></a:r></a:p></p:txBody>
  let result = layout_presentation(
    source_package([source_slide(source_shape(body))], [0]),
    fonts~,
    allow_bundled_fallbacks=true,
  )
  let svg = @svg.render_page(result.model, 0, fonts=result.fonts)
  assert_true(svg.contains("font-size=\"20\""))
  assert_false(svg.contains("font-size-adjust"))
}

///|
test "Klee can use registered Klee One after an exact face and user fallbacks" {
  let body =
    #|<p:txBody><a:bodyPr/><a:p><a:r><a:rPr><a:ea typeface="Klee"/></a:rPr>
    #|<a:t>中</a:t></a:r></a:p></p:txBody>
  let bytes = source_package([source_slide(source_shape(body))], [0])
  fn selected(
    exact : Bool,
    chain : Map[String, Array[String]],
  ) -> String raise {
    let fonts = @fonts.FontRegistry::new()
    fonts.register("Klee One", @testfonts.probe_ttf()) |> ignore
    fonts.register("Custom", @testfonts.probe_ttf()) |> ignore
    if exact {
      fonts.register("Klee", @testfonts.probe_ttf()) |> ignore
    }
    let result = layout_presentation(
      bytes,
      fonts~,
      font_fallbacks=chain,
      allow_bundled_fallbacks=true,
    )
    result.model.fonts[text_runs(result.model, 0)[0].font].family
  }
  assert_eq(selected(false, {}), "Klee One")
  assert_eq(selected(false, { "Klee": ["Custom"] }), "Custom")
  assert_eq(selected(true, { "Klee": ["Custom"] }), "Klee")
}
