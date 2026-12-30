///|
fn strip_subset_prefix(name : String) -> String {
  let clean = match name.strip_prefix("/") {
    Some(rest) => rest.to_owned()
    None => name
  }
  if clean.length() > 7 && clean[6] == '+' {
    let mut all_upper = true
    for i in 0..<6 {
      let c = clean[i]
      if !(c >= 'A' && c <= 'Z') {
        all_upper = false
        break
      }
    }
    if all_upper {
      return clean[7:].to_owned()
    }
  }
  clean
}

///|
fn string_has_cjk_codepoint(text : String) -> Bool {
  for ch in text {
    let cp = ch.to_int()
    if (cp >= 0x2E80 && cp <= 0x9FFF) ||
      (cp >= 0xF900 && cp <= 0xFAFF) ||
      (cp >= 0xFE30 && cp <= 0xFE4F) ||
      (cp >= 0xFF00 && cp <= 0xFFEF) ||
      (cp >= 0x20000 && cp <= 0x2FA1F) {
      return true
    }
  }
  false
}

///|
fn name_of_pdf_name(name : @core.PdfName) -> String {
  @ascii.decode_lossy(name.bytes())
}

///|
fn build_font_style_profile(
  font : @pdflite.PdfFont,
  sample_text : String,
  embedded_weight~ : Int32? = None,
) -> PdfFontStyleProfile {
  let (raw_name, descriptor, is_cid) = match font {
    PdfFontStandard({ font: std_font, .. }) => (std_font.name(), None, false)
    PdfFontSimple(simple) => {
      let name = match simple.basefont {
        Some(n) => name_of_pdf_name(n)
        None => "UnknownSimple"
      }
      (name, simple.fontdescriptor, false)
    }
    PdfFontCIDKeyed(cid) =>
      (
        name_of_pdf_name(cid.basefont),
        Some(cid.composite.cid_fontdescriptor),
        true,
      )
  }
  let basefont = strip_subset_prefix(raw_name)
  let lower = basefont.to_lower()
  let flags = match descriptor {
    Some(d) => d.flags
    None => 0
  }
  let italic_angle = match descriptor {
    Some(d) => d.italicangle
    None => 0.0
  }
  let stemv = match descriptor {
    Some(d) => d.stemv
    None => 0.0
  }
  let cap_height_ratio = match descriptor {
    Some(d) if d.capheight > 100.0 && d.capheight <= 1200.0 =>
      Some(d.capheight / 1000.0)
    _ => None
  }
  let is_monospace = (flags & 1) != 0 ||
    lower.contains("mono") ||
    lower.contains("courier") ||
    lower.contains("code") ||
    lower.contains("consolas") ||
    lower.contains("menlo")
  let is_serif = !is_monospace &&
    (
      (flags & 2) != 0 ||
      lower.contains("serif") ||
      lower.contains("times") ||
      lower.contains("song") ||
      lower.contains("mincho") ||
      lower.contains("ming") ||
      lower.contains("garamond") ||
      lower.contains("georgia") ||
      lower.contains("palatino") ||
      lower.contains("baskerville") ||
      lower.contains("cambria") ||
      lower.contains("lmroman") ||
      lower.contains("newcm") ||
      lower.has_prefix("cmr") ||
      lower.has_prefix("cmbx") ||
      lower.has_prefix("cmti")
    )
  let is_italic = (flags & 64) != 0 ||
    italic_angle.abs() > 0.5 ||
    lower.contains("italic") ||
    lower.contains("oblique")
  let is_bold = (flags & 0x40000) != 0 ||
    embedded_weight.map_or(false, w => w >= 600) ||
    stemv >= 115.0 ||
    lower.contains("bold") ||
    lower.contains("semibold") ||
    lower.contains("demi") ||
    lower.contains("heavy") ||
    lower.contains("black") ||
    lower.contains("-w6") ||
    lower.contains("-w7") ||
    lower.contains("-w8") ||
    lower.contains("-w9") ||
    lower.has_prefix("cmbx")
  let is_cjk = is_cid ||
    string_has_cjk_codepoint(sample_text) ||
    lower.contains("sc") ||
    lower.contains("tc") ||
    lower.contains("cjk") ||
    lower.contains("song") ||
    lower.contains("hei") ||
    lower.contains("kai") ||
    lower.contains("fang") ||
    lower.contains("gothic") ||
    lower.contains("mincho")
  {
    basefont,
    is_serif,
    is_monospace,
    is_bold,
    is_italic,
    is_cjk,
    cap_height_ratio,
  }
}
