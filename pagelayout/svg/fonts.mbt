///|
fn write_hex_codepoint(sb : StringBuilder, code : Int32) -> Unit {
  let digits = "0123456789abcdef"
  let buf : Array[Char] = []
  let mut n = code
  if n == 0 {
    buf.push('0')
  } else {
    while n > 0 {
      buf.push(digits.get_char(n & 0xF).unwrap())
      n = n >> 4
    }
  }
  for i = buf.length() - 1; i >= 0; i = i - 1 {
    sb.write_char(buf[i])
  }
}

///|
/// Escape a font family name for use inside a single-quoted CSS string within
/// an SVG `<style>` element. Escapes every CSS/XML metacharacter and control
/// character using CSS hex escapes so untrusted names cannot break out of the
/// string or `@font-face` rule even under HTML5 foreign-content entity decoding.
fn escape_css_string(text : String) -> String {
  let sb = StringBuilder()
  for c in text {
    let code = c.to_int()
    if code == 0 {
      sb.write_string("\\fffd ")
    } else if code < 0x20 ||
      code == 0x7F ||
      c
      is ('\\'
      | '\''
      | '"'
      | '<'
      | '>'
      | '&'
      | '/'
      | '{'
      | '}'
      | ';'
      | '('
      | ')'
      | '@') {
      sb.write_char('\\')
      write_hex_codepoint(sb, code)
      sb.write_char(' ')
    } else {
      sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
/// SVG presentation attributes parse a family as a CSS value. An unquoted
/// numeric word (for instance a script level) invalidates the entire name.
/// Preserve simple identifiers and quote literal families where needed.
fn svg_family(name : String) -> String {
  let mut start = true
  for c in name {
    if c == ' ' {
      if start {
        return "'" + escape_xml(escape_css_string(name)) + "'"
      }
      start = true
      continue
    }
    if c.to_int() < 128 &&
      !(c is ('a'..<='z' | 'A'..<='Z' | '_') ||
      (!start && c is ('0'..<='9' | '-'))) {
      return "'" + escape_xml(escape_css_string(name)) + "'"
    }
    start = false
  }
  escape_xml(name)
}

///|
fn local_fallback(family : String) -> String? {
  if family.to_lower() is ("calibri" | "calibri light") {
    Some("Carlito")
  } else if family != "Noto Sans SC" &&
    @fonts.resolve_family(family) == "Noto Sans SC" {
    Some("Noto Sans SC")
  } else {
    None
  }
}

///|
fn emit_fonts(
  sb : StringBuilder,
  model : @pagelayout.PageModel,
  page : @pagelayout.Page,
  fonts : @fonts.FontRegistry,
  embedded : Set[String],
  inline_html~ : Bool,
) -> Unit {
  let used : Map[Int32, Unit] = Map([])
  fn record(run : @pagelayout.GlyphRun) {
    used[run.font] = ()
  }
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
  let faces : Map[String, @fonts.RegisteredFace] = Map([])
  for font_id, _ in used {
    let font = model.fonts[font_id]
    let family = if local_fallback(font.family) is Some(_) {
      fonts.resolve_family(font.family)
    } else {
      font.family
    }
    guard fonts.registered_face(family, bold=font.bold, italic=font.italic)
      is Some(face) &&
      face.sfnt is Some(_) else {
      continue
    }
    let key = "\{face.metrics.family}|\{face.metrics.bold}|\{face.metrics.italic}"
    if embedded.insert_and_check(key) {
      faces[key] = face
    }
  }
  let keys = faces.keys().to_array()
  keys.sort()
  for key in keys {
    let face = faces[key]
    let program = face.sfnt.unwrap()
    // Large CJK fonts can exhaust an offline HTML preview's byte budget.
    // Compress their tables without removing browser-required metadata.
    // Smaller programs and standalone SVGs keep the original SFNT.
    let (mime, data) = if inline_html &&
      program.length() >= 1024 * 1024 &&
      web_font(program) is Some(woff) {
      ("woff", woff)
    } else {
      ("otf", program)
    }
    let family = escape_css_string(face.metrics.family)
    sb.write_string("<style>@font-face{font-family:'")
    sb.write_string(escape_xml(family))
    sb.write_string("';font-weight:")
    sb.write_string(if face.metrics.bold { "bold" } else { "normal" })
    sb.write_string(";font-style:")
    sb.write_string(if face.metrics.italic { "italic" } else { "normal" })
    sb.write_string(";src:")
    if face.local_name is Some(name) && name != "" {
      sb.write_string("local('")
      sb.write_string(escape_xml(escape_css_string(name)))
      sb.write_string("'),")
    }
    sb.write_string("url(data:font/\{mime};base64,")
    sb.write_string(base64_encode(data))
    sb.write_string(")}</style>\n")
  }
}
