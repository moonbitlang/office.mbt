// Modified for office.mbt: follow the workspace warning conventions.
// Text body parsing — `<p:txBody>` and everything beneath it.
//
// Split out of `parser.mbt` as part of the post-3d refactor. The
// recursive-descent contract is the same: each `parse_*` runs after
// its element's StartElement has been consumed and consumes events
// through the matching EndElement.

///|
/// Parse `<p:txBody>` body. Picks up `<a:bodyPr>`, `<a:lstStyle>`, and
/// the paragraph list (in source order).
fn parse_text_body(r : @xml.XmlReader) -> TextBody raise SlideError {
  let paragraphs : Array[Paragraph] = []
  let mut body_properties : BodyProperties? = None
  let mut list_style : ListStyle? = None
  let extension : Array[@xml.XmlElement] = []
  while true {
    let ev = next_event(r)
    match ev {
      StartElement(child, child_attrs) =>
        if child.uri != @oxml.drawing_ns {
          extension.push(collect_subtree_unknown(r, child, child_attrs))
        } else {
          match child.local_name {
            "bodyPr" =>
              body_properties = Some(parse_body_properties(r, child_attrs))
            "lstStyle" => list_style = Some(parse_list_style(r))
            "p" => paragraphs.push(parse_paragraph(r))
            _ => extension.push(collect_subtree_unknown(r, child, child_attrs))
          }
        }
      EndElement(_) => break
      _ => ()
    }
  }
  { body_properties, list_style, paragraphs, extension, }
}

///|
/// Parse `<a:bodyPr>` attributes + auto-fit child.
fn parse_body_properties(
  r : @xml.XmlReader,
  attrs : Array[(@xml.QName, String)],
) -> BodyProperties raise SlideError {
  let rotation = parse_angle_attr(attrs, "rot")
  let vertical_text = parse_enum_attr(attrs, "vert", VerticalText::from_xml)
  let wrap = parse_enum_attr(attrs, "wrap", WrapKind::from_xml)
  let anchor = parse_enum_attr(attrs, "anchor", Anchor::from_xml)
  let left_inset = parse_emu_attr(attrs, "lIns")
  let top_inset = parse_emu_attr(attrs, "tIns")
  let right_inset = parse_emu_attr(attrs, "rIns")
  let bottom_inset = parse_emu_attr(attrs, "bIns")
  let mut auto_fit : AutoFit? = None
  let extension : Array[@xml.XmlElement] = []
  while true {
    let ev = next_event(r)
    match ev {
      StartElement(child, child_attrs) =>
        if child.uri != @oxml.drawing_ns {
          extension.push(collect_subtree_unknown(r, child, child_attrs))
        } else {
          match child.local_name {
            "noAutofit" => {
              auto_fit = Some(NoAutoFit)
              skip_subtree(r)
            }
            "normAutofit" => {
              let font_scale = parse_thousandths_pct_attr(
                child_attrs, "fontScale",
              ).unwrap_or(Percentage(100.0))
              let line_reduction = parse_thousandths_pct_attr(
                child_attrs, "lnSpcReduction",
              ).unwrap_or(Percentage(0.0))
              auto_fit = Some(NormAutoFit(font_scale, line_reduction))
              skip_subtree(r)
            }
            "spAutoFit" => {
              auto_fit = Some(SpAutoFit)
              skip_subtree(r)
            }
            // prstTxWarp, scene3d, sp3d, flatTx, extLst — captured
            // verbatim so writers can re-emit them.
            _ => extension.push(collect_subtree_unknown(r, child, child_attrs))
          }
        }
      EndElement(_) => break
      _ => ()
    }
  }
  {
    rotation,
    vertical_text,
    wrap,
    anchor,
    compatible_line_spacing: parse_bool_attr(attrs, "compatLnSpc"),
    left_inset,
    top_inset,
    right_inset,
    bottom_inset,
    auto_fit,
    extension,
  }
}

///|
/// Parse `<a:lstStyle>` body — `<a:defPPr>` plus `<a:lvl1pPr>` …
/// `<a:lvl9pPr>`. Slots may appear in any order; missing levels stay
/// `None`. Unknown children are skipped.
fn parse_list_style(r : @xml.XmlReader) -> ListStyle raise SlideError {
  let level_props : Array[ParagraphProperties?] = [
    None,
    None,
    None,
    None,
    None,
    None,
    None,
    None,
    None,
  ]
  let mut default_props : ParagraphProperties? = None
  let extension : Array[@xml.XmlElement] = []
  while true {
    let ev = next_event(r)
    match ev {
      StartElement(child, child_attrs) =>
        if child.uri != @oxml.drawing_ns {
          extension.push(collect_subtree_unknown(r, child, child_attrs))
        } else if child.local_name == "defPPr" {
          default_props = Some(parse_paragraph_properties(r, child_attrs))
        } else {
          let lvl = match_level_name(child.local_name)
          match lvl {
            Some(idx) =>
              level_props[idx] = Some(
                parse_paragraph_properties(r, child_attrs),
              )
            None =>
              extension.push(collect_subtree_unknown(r, child, child_attrs))
          }
        }
      EndElement(_) => break
      _ => ()
    }
  }
  { default_props, level_props, extension, }
}

///|
/// Map `"lvl1pPr"` → `Some(0)` … `"lvl9pPr"` → `Some(8)`. Returns
/// `None` for any other local name.
fn match_level_name(name : String) -> Int32? {
  match name {
    "lvl1pPr" => Some(0)
    "lvl2pPr" => Some(1)
    "lvl3pPr" => Some(2)
    "lvl4pPr" => Some(3)
    "lvl5pPr" => Some(4)
    "lvl6pPr" => Some(5)
    "lvl7pPr" => Some(6)
    "lvl8pPr" => Some(7)
    "lvl9pPr" => Some(8)
    _ => None
  }
}

///|
/// Parse `<a:p>` body — `<a:pPr>?`, then a sequence of `<a:r>` / `<a:br>` /
/// `<a:fld>` content.
fn parse_paragraph(r : @xml.XmlReader) -> Paragraph raise SlideError {
  let content : Array[ParagraphContent] = []
  let mut properties : ParagraphProperties = ParagraphProperties::default()
  let mut end_run_properties : RunProperties? = None
  let extension : Array[@xml.XmlElement] = []
  while true {
    let ev = next_event(r)
    match ev {
      StartElement(child, child_attrs) =>
        if child.uri == @oxml.drawing_2010_ns && child.local_name == "m" {
          let el = collect_subtree_unknown(r, child, child_attrs)
          match math_zone_of_element(el) {
            Some(zone) => content.push(MathContent(zone))
            // An equation without OMML is kept as captured XML.
            None => extension.push(el)
          }
        } else if child.uri != @oxml.drawing_ns {
          extension.push(collect_subtree_unknown(r, child, child_attrs))
        } else {
          match child.local_name {
            "pPr" => properties = parse_paragraph_properties(r, child_attrs)
            "r" => content.push(RunContent(parse_run(r)))
            "br" => content.push(Break(parse_break(r)))
            "fld" => content.push(FieldContent(parse_field(r, child_attrs)))
            "endParaRPr" =>
              end_run_properties = Some(parse_run_properties(r, child_attrs))
            // Anything we don't yet model lands on `extension` so writers
            // can re-emit it verbatim.
            _ => extension.push(collect_subtree_unknown(r, child, child_attrs))
          }
        }
      EndElement(_) => break
      _ => ()
    }
  }
  { properties, content, end_run_properties, extension, }
}

///|
/// Parse `<a:pPr>` — attributes off the start tag plus bullet children.
fn parse_paragraph_properties(
  r : @xml.XmlReader,
  attrs : Array[(@xml.QName, String)],
) -> ParagraphProperties raise SlideError {
  let level = parse_int_attr_default(attrs, "lvl", 0)
  let alignment = parse_enum_attr(attrs, "algn", TextAlignment::from_xml)
  let margin_left = parse_emu_attr(attrs, "marL")
  let margin_right = parse_emu_attr(attrs, "marR")
  let indent = parse_emu_attr(attrs, "indent")
  let rtl = @oxml.bool_attr_opt(attrs, "rtl")
  let mut line_spacing : TextSpacing? = None
  let mut space_before : TextSpacing? = None
  let mut space_after : TextSpacing? = None
  let mut bullet : Bullet? = None
  let mut bullet_color : BulletColor? = None
  let mut bullet_size : BulletSize? = None
  let mut bullet_font : BulletFont? = None
  let extension : Array[@xml.XmlElement] = []
  while true {
    let ev = next_event(r)
    match ev {
      StartElement(child, child_attrs) =>
        if child.uri != @oxml.drawing_ns {
          extension.push(collect_subtree_unknown(r, child, child_attrs))
        } else {
          match child.local_name {
            "lnSpc" => line_spacing = Some(parse_text_spacing(r, "lnSpc"))
            "spcBef" => space_before = Some(parse_text_spacing(r, "spcBef"))
            "spcAft" => space_after = Some(parse_text_spacing(r, "spcAft"))
            "buNone" => {
              bullet = Some(BulNone)
              skip_subtree(r)
            }
            "buChar" => {
              bullet = Some(Char(optional_attr(child_attrs, "char")))
              skip_subtree(r)
            }
            "buAutoNum" => {
              let type_raw = require_attr(child_attrs, "type")
              let an = match AutoNumType::from_xml(type_raw) {
                Some(t) => t
                None => raise Malformed("unknown buAutoNum type: " + type_raw)
              }
              let start_at = parse_int_attr_default(child_attrs, "startAt", 1)
              bullet = Some(AutoNum(an, start_at))
              skip_subtree(r)
            }
            "buBlip" => bullet = Some(parse_bu_blip(r))
            "buClrTx" => {
              bullet_color = Some(BulletColorFollowText)
              skip_subtree(r)
            }
            "buClr" => {
              let el = collect_subtree_unknown(r, child, child_attrs)
              match bullet_color_of_element(el) {
                Some(color) => bullet_color = Some(BulletColorOf(color))
                // No readable colour: keep the element as captured XML.
                None => extension.push(el)
              }
            }
            "buSzTx" => {
              bullet_size = Some(BulletSizeFollowText)
              skip_subtree(r)
            }
            "buSzPct" =>
              match @oxml.pct_attr_opt(child_attrs, "val") {
                Some(pct) => {
                  bullet_size = Some(BulletSizePercent(pct))
                  skip_subtree(r)
                }
                None =>
                  extension.push(collect_subtree_unknown(r, child, child_attrs))
              }
            "buSzPts" =>
              match
                @oxml.optional_attr(child_attrs, "val").bind(
                  @oxml.parse_signed_int,
                ) {
                Some(hundredths) => {
                  bullet_size = Some(
                    BulletSizePoints(Pt(hundredths.to_double() / 100.0)),
                  )
                  skip_subtree(r)
                }
                None =>
                  extension.push(collect_subtree_unknown(r, child, child_attrs))
              }
            "buFontTx" => {
              bullet_font = Some(BulletFontFollowText)
              skip_subtree(r)
            }
            "buFont" => {
              bullet_font = Some(
                BulletFontTypeface(parse_text_font(child_attrs)),
              )
              skip_subtree(r)
            }
            // tabLst, defRPr, extLst — preserved verbatim for round-trip.
            _ => extension.push(collect_subtree_unknown(r, child, child_attrs))
          }
        }
      EndElement(_) => break
      _ => ()
    }
  }
  {
    level,
    alignment,
    margin_left,
    margin_right,
    indent,
    line_spacing,
    space_before,
    space_after,
    bullet_color,
    bullet_size,
    bullet_font,
    bullet,
    rtl,
    extension,
  }
}

///|
/// The colour inside a captured `<a:buClr>`, if it has a readable one.
fn bullet_color_of_element(el : @xml.XmlElement) -> @oxml.Color? {
  for node in el.children {
    guard node is Element(child) && child.name.uri == @oxml.drawing_ns else {
      continue
    }
    let xml = serialize_standalone_xml(child) catch { _ => return None }
    let r = @xml.XmlReader::new(xml)
    let first = next_event(r) catch { _ => return None }
    guard first is StartElement(name, attrs) else { return None }
    return try @oxml.parse_color_element(r, name, attrs) catch {
      _ => None
    } noraise {
      c => Some(c)
    }
  }
  None
}

///|
/// Parse a `CT_TextSpacing` wrapper (`<a:lnSpc>` / `<a:spcBef>` /
/// `<a:spcAft>`): exactly one `<a:spcPct val="…"/>` (1/1000 of a
/// percent) or `<a:spcPts val="…"/>` (1/100 of a point) choice child.
/// Raises `Malformed` when neither is present — the spec's choice is
/// required, matching the strict shape/fill paths.
fn parse_text_spacing(
  r : @xml.XmlReader,
  wrapper : String,
) -> TextSpacing raise SlideError {
  let mut result : TextSpacing? = None
  while true {
    let ev = next_event(r)
    match ev {
      StartElement(child, child_attrs) => {
        if child.uri == @oxml.drawing_ns && result is None {
          match child.local_name {
            "spcPct" =>
              match parse_thousandths_pct_attr(child_attrs, "val") {
                Some(p) => result = Some(Percent(p))
                None => ()
              }
            "spcPts" =>
              match parse_hundredths_pt_attr(child_attrs, "val") {
                Some(pt) => result = Some(Points(pt))
                None => ()
              }
            _ => ()
          }
        }
        skip_subtree(r)
      }
      EndElement(_) => break
      _ => ()
    }
  }
  match result {
    Some(t) => t
    None => raise Malformed("a:" + wrapper + ": expected spcPct or spcPts")
  }
}

///|
/// Parse `<a:buBlip>` body looking for the embedded
/// `<a:blip r:embed="…"/>`. The blip's relationship is in the
/// office-relationships namespace under local name `embed` (NOT `id`).
fn parse_bu_blip(r : @xml.XmlReader) -> Bullet raise SlideError {
  let mut rid = ""
  while true {
    let ev = next_event(r)
    match ev {
      StartElement(child, child_attrs) => {
        if child.uri == @oxml.drawing_ns && child.local_name == "blip" {
          for kv in child_attrs {
            if kv.0.uri == @oxml.office_relationships_ns &&
              kv.0.local_name == "embed" {
              rid = kv.1
            }
          }
        }
        skip_subtree(r)
      }
      EndElement(_) => break
      _ => ()
    }
  }
  Picture(rid)
}

///|
/// Parse `<a:r>` body — `<a:rPr>?` plus one or more `<a:t>` text runs.
fn parse_run(r : @xml.XmlReader) -> Run raise SlideError {
  let buf = StringBuilder(capacity=32)
  let mut properties = RunProperties::default()
  let extension : Array[@xml.XmlElement] = []
  while true {
    let ev = next_event(r)
    match ev {
      StartElement(child, attrs) =>
        if child.uri != @oxml.drawing_ns {
          extension.push(collect_subtree_unknown(r, child, attrs))
        } else {
          match child.local_name {
            "rPr" => properties = parse_run_properties(r, attrs)
            "t" => collect_text_until_end(r, buf)
            _ => extension.push(collect_subtree_unknown(r, child, attrs))
          }
        }
      EndElement(_) => break
      _ => ()
    }
  }
  { properties, text: buf.to_string(), extension, }
}

///|
/// Parse `<a:rPr>` — attributes off the start tag and its typed
/// children (`<a:ln>`, the fill-choice group — `<a:noFill>` /
/// `<a:solidFill>` / `<a:gradFill>` / `<a:pattFill>` / `<a:blipFill>`
/// via the shared `@oxml.parse_fill` — `<a:effectLst>`,
/// `<a:highlight>`, the underline's line and fill (`<a:uLnTx>` / `<a:uLn>`,
/// `<a:uFillTx>` / `<a:uFill>`), `<a:latin>`, `<a:ea>`, `<a:cs>`,
/// `<a:hlinkClick>` with its colour extension). Other children
/// (`<a:grpFill>`, `<a:effectDag>`, `<a:sym>`, `<a:hlinkMouseOver>`,
/// `<a:rtl>`, `<a:extLst>`) ride on the run's `extension`.
fn parse_run_properties(
  r : @xml.XmlReader,
  attrs : Array[(@xml.QName, String)],
) -> RunProperties raise SlideError {
  let lang = optional_attr(attrs, "lang")
  let font_size = parse_font_size_attr(attrs)
  let character_spacing = parse_character_spacing_attr(attrs)
  let kerning = parse_hundredths_pt_attr(attrs, "kern")
  let bold = parse_bool_attr(attrs, "b")
  let italic = parse_bool_attr(attrs, "i")
  let underline = parse_enum_attr(attrs, "u", UnderlineKind::from_xml)
  let strikethrough = parse_enum_attr(attrs, "strike", StrikeKind::from_xml)
  let baseline = parse_baseline_attr(attrs)
  let caps = parse_enum_attr(attrs, "cap", CapsKind::from_xml)
  let mut latin : TextFont? = None
  let mut east_asian : TextFont? = None
  let mut complex_script : TextFont? = None
  let mut fill : @oxml.Fill? = None
  let mut outline : @oxml.Stroke? = None
  let mut text_effects : @oxml.EffectList? = None
  let mut highlight : @oxml.Color? = None
  let mut underline_line : UnderlineLine? = None
  let mut underline_fill : UnderlineFill? = None
  let mut hyperlink_click : String? = None
  let mut hyperlink_tooltip : String? = None
  let mut hyperlink_action : String? = None
  let mut hyperlink_color : HyperlinkColor? = None
  let extension : Array[@xml.XmlElement] = []
  while true {
    let ev = next_event(r)
    match ev {
      StartElement(child, child_attrs) =>
        if child.uri == @oxml.drawing_ns {
          match child.local_name {
            "latin" => {
              latin = Some(parse_text_font(child_attrs))
              skip_subtree(r)
            }
            "ea" => {
              east_asian = Some(parse_text_font(child_attrs))
              skip_subtree(r)
            }
            "cs" => {
              complex_script = Some(parse_text_font(child_attrs))
              skip_subtree(r)
            }
            "noFill" | "solidFill" | "gradFill" | "pattFill" | "blipFill" =>
              fill = Some(
                @oxml.parse_fill(r, child, child_attrs) catch {
                  e =>
                    raise Malformed(
                      "a:" + child.local_name + ": " + e.to_string(),
                    )
                },
              )
            "ln" =>
              outline = Some(
                @oxml.parse_stroke(r, child_attrs) catch {
                  e => raise Malformed("a:ln: " + e.to_string())
                },
              )
            "effectLst" =>
              text_effects = Some(
                @oxml.parse_effect_list(r) catch {
                  e => raise Malformed("a:effectLst: " + e.to_string())
                },
              )
            "highlight" => highlight = parse_highlight_color(r)
            "uLnTx" => {
              underline_line = Some(UnderlineLineText)
              skip_subtree(r)
            }
            "uLn" =>
              underline_line = Some(
                UnderlineLineOf(
                  @oxml.parse_stroke(r, child_attrs) catch {
                    e => raise Malformed("a:uLn: " + e.to_string())
                  },
                ),
              )
            "uFillTx" => {
              underline_fill = Some(UnderlineFillText)
              skip_subtree(r)
            }
            "uFill" => underline_fill = parse_underline_fill(r)
            "hlinkClick" => {
              hyperlink_click = Some(extract_rid(child_attrs))
              let t = optional_attr(child_attrs, "tooltip")
              if !t.is_empty() {
                hyperlink_tooltip = Some(t)
              }
              let a = optional_attr(child_attrs, "action")
              if !a.is_empty() {
                hyperlink_action = Some(a)
              }
              hyperlink_color = parse_hyperlink_color(r)
            }
            // grpFill / effectDag / sym / hlinkMouseOver / rtl / extLst
            // etc.
            _ => extension.push(collect_subtree_unknown(r, child, child_attrs))
          }
        } else {
          extension.push(collect_subtree_unknown(r, child, child_attrs))
        }
      EndElement(_) => break
      _ => ()
    }
  }
  {
    lang,
    font_size,
    character_spacing,
    kerning,
    bold,
    italic,
    underline,
    strikethrough,
    baseline,
    caps,
    latin,
    east_asian,
    complex_script,
    fill,
    outline,
    text_effects,
    highlight,
    underline_line,
    underline_fill,
    hyperlink_click,
    hyperlink_tooltip,
    hyperlink_action,
    hyperlink_color,
    hyperlink_target: None,
    extension,
  }
}

///|
/// Read the rest of an `<a:uFill>` for its fill. `None` when it holds no
/// fill this reader knows.
fn parse_underline_fill(r : @xml.XmlReader) -> UnderlineFill? raise SlideError {
  let mut fill : UnderlineFill? = None
  while true {
    match next_event(r) {
      StartElement(child, child_attrs) if child.uri == @oxml.drawing_ns &&
        child.local_name
        is ("noFill" | "solidFill" | "gradFill" | "pattFill" | "blipFill") => {
        let f = @oxml.parse_fill(r, child, child_attrs) catch {
          e => raise Malformed("a:uFill: " + e.to_string())
        }
        if fill is None {
          fill = Some(UnderlineFillOf(f))
        }
      }
      StartElement(child, _) => {
        if child.uri == @oxml.drawing_ns &&
          child.local_name == "grpFill" &&
          fill is None {
          fill = Some(UnderlineFillGroup)
        }
        skip_subtree(r)
      }
      EndElement(_) => break
      _ => ()
    }
  }
  fill
}

///|
/// Read the rest of an `<a:hlinkClick>` for the colour its
/// `<ahyp:hlinkClr>` extension asks for: a child of the `<a:ext>` with the
/// hyperlink-colour URI. Everything else, and `<a:snd>`, is skipped.
fn parse_hyperlink_color(
  r : @xml.XmlReader,
) -> HyperlinkColor? raise SlideError {
  let mut color : HyperlinkColor? = None
  // Depth below the `<a:hlinkClick>`, whether its child at depth 1 is the
  // `<a:extLst>`, and the depth of the hyperlink-colour `<a:ext>` while
  // inside it.
  let mut depth = 0
  let mut in_ext_list = false
  let mut ext_depth : Int32? = None
  while true {
    match next_event(r) {
      StartElement(name, attrs) => {
        depth = depth + 1
        if depth == 1 {
          in_ext_list = name.uri == @oxml.drawing_ns &&
            name.local_name == "extLst"
        }
        if in_ext_list &&
          depth == 2 &&
          name.uri == @oxml.drawing_ns &&
          name.local_name == "ext" &&
          // `uri` is an `xsd:token`.
          optional_attr(attrs, "uri").trim() == @oxml.hyperlink_color_ext_uri {
          ext_depth = Some(depth)
        } else if ext_depth is Some(d) &&
          depth == d + 1 &&
          name.uri == @oxml.hyperlink_color_ns &&
          name.local_name == "hlinkClr" {
          color = HyperlinkColor::from_xml(optional_attr(attrs, "val"))
        }
      }
      EndElement(_) => {
        if ext_depth is Some(d) && depth == d {
          ext_depth = None
        }
        if depth == 0 {
          break
        }
        depth = depth - 1
      }
      _ => ()
    }
  }
  color
}

///|
/// Parse the body of a one-colour wrapper element — used for
/// `<a:highlight>` (the run fill now goes through `@oxml.parse_fill`,
/// run fills). Delegates colour parsing to `@oxml.parse_color_element` so
/// every colour kind (srgb / hsl / sys / scheme / prst / scrgb) and its
/// modifiers come through one path. Returns `None` if the body has no
/// recognised colour child.
fn parse_highlight_color(r : @xml.XmlReader) -> @oxml.Color? raise SlideError {
  let mut result : @oxml.Color? = None
  while true {
    let ev = next_event(r)
    match ev {
      StartElement(child, child_attrs) =>
        if child.uri == @oxml.drawing_ns {
          let color = @oxml.parse_color_element(r, child, child_attrs) catch {
            e => raise Malformed("solidFill: " + e.to_string())
          }
          if result is None {
            result = Some(color)
          }
        } else {
          skip_subtree(r)
        }
      EndElement(_) => break
      _ => ()
    }
  }
  result
}

///|
/// Convert the `sz` attribute (1/100 of a point per spec) to `Pt`.
/// Returns `None` if absent or unparseable so the caller's `Option<Pt>`
/// reflects "inherit".
fn parse_font_size_attr(attrs : Array[(@xml.QName, String)]) -> @units.Pt? {
  match @oxml.optional_attr(attrs, "sz") {
    Some(raw) =>
      match @oxml.parse_signed_int(raw) {
        Some(n) => Some(Pt(n.to_double() / 100.0))
        None => None
      }
    None => None
  }
}

///|
/// `spc` (character spacing) is `ST_TextPoint` — 1/100 of a point, and may be
/// negative (tightening). Same encoding as `sz`, so lift to `Pt` identically.
fn parse_character_spacing_attr(
  attrs : Array[(@xml.QName, String)],
) -> @units.Pt? {
  match @oxml.optional_attr(attrs, "spc") {
    Some(raw) =>
      match @oxml.parse_signed_int(raw) {
        Some(n) => Some(Pt(n.to_double() / 100.0))
        None => None
      }
    None => None
  }
}

///|
/// Parse an OOXML `xsd:boolean` attribute (`1` / `0` / `true` / `false`).
/// Returns `None` if absent; rejects any other value as `Malformed`.
fn parse_bool_attr(attrs : Array[(@xml.QName, String)], name : String) -> Bool? {
  @oxml.bool_attr_opt(attrs, name)
}

///|
/// `baseline` is `xsd:percentage` (1/1000 of a percent, may be negative).
fn parse_baseline_attr(
  attrs : Array[(@xml.QName, String)],
) -> @units.Percentage? {
  @oxml.pct_attr_opt(attrs, "baseline")
}

///|
/// Parse `<a:br>` body. The break may carry an `<a:rPr>` controlling the
/// break's font metrics; we parse it through the shared run-property
/// reader so any rPr extensions ride along on the returned record. Any
/// other `<a:br>` children (none defined in the spec but tools sometimes
/// add foreign-namespace decorations) land on the rPr's `extension`.
fn parse_break(r : @xml.XmlReader) -> RunProperties raise SlideError {
  let mut properties = RunProperties::default()
  while true {
    let ev = next_event(r)
    match ev {
      StartElement(child, attrs) =>
        if child.uri == @oxml.drawing_ns && child.local_name == "rPr" {
          properties = parse_run_properties(r, attrs)
        } else {
          properties.extension.push(collect_subtree_unknown(r, child, attrs))
        }
      EndElement(_) => break
      _ => ()
    }
  }
  properties
}

///|
/// Parse `<a:fld>` body. `id` and `type` come off the start tag; the
/// body is one or more `<a:t>` runs whose text we concatenate.
fn parse_field(
  r : @xml.XmlReader,
  attrs : Array[(@xml.QName, String)],
) -> Field raise SlideError {
  let id = optional_attr(attrs, "id")
  let field_type = optional_attr(attrs, "type")
  let buf = StringBuilder(capacity=16)
  let mut properties = RunProperties::default()
  let extension : Array[@xml.XmlElement] = []
  while true {
    let ev = next_event(r)
    match ev {
      StartElement(child, child_attrs) =>
        if child.uri == @oxml.drawing_ns {
          match child.local_name {
            "rPr" => properties = parse_run_properties(r, child_attrs)
            "t" => collect_text_until_end(r, buf)
            _ => extension.push(collect_subtree_unknown(r, child, child_attrs))
          }
        } else {
          extension.push(collect_subtree_unknown(r, child, child_attrs))
        }
      EndElement(_) => break
      _ => ()
    }
  }
  { id, field_type, properties, text: buf.to_string(), extension, }
}

///|
/// Read a `CT_TextFont` element's attributes: the typeface and its hints.
fn parse_text_font(attrs : Array[(@xml.QName, String)]) -> TextFont {
  let int_attr = (name : String) => {
    guard @oxml.optional_attr(attrs, name) is Some(v) else { None }
    // XML Schema collapses the whitespace around a number.
    @oxml.parse_signed_int(v.trim(chars=" \t\r\n").to_owned())
  }
  {
    typeface: optional_attr(attrs, "typeface"),
    panose: @oxml.optional_attr(attrs, "panose"),
    pitch_family: int_attr("pitchFamily"),
    charset: int_attr("charset"),
  }
}
