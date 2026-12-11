// Top-level Theme model.
//
// A theme part (`/ppt/theme/theme1.xml`, content type
// `application/vnd.openxmlformats-officedocument.theme+xml`) carries:
//   * `themeElements` containing `clrScheme`, `fontScheme`, `fmtScheme`
//   * optional `objectDefaults`, `extraClrSchemeLst`, `custClrLst`, `extLst`
//
// Modelled: `clrScheme` and `fontScheme`. Everything else round-trips via
// `Theme.elements_extension` (inside `themeElements`) and `Theme.extension`.

///|
/// Parsed `<a:theme>` document. The `name` attribute mirrors the OOXML
/// `name` on the root element.
///
/// - `elements_extension` — unmodelled children of `<a:themeElements>`
///   (`<a:fmtScheme>`, `<a:extLst>`, foreign-namespace extensions), written
///   back inside it after the font scheme.
/// - `extension` — unmodelled children of `<a:theme>` (`<a:objectDefaults>`,
///   `<a:extraClrSchemeLst>`, `<a:custClrLst>`, `<a:extLst>`,
///   foreign-namespace extensions). An `<a:fmtScheme>` placed here is
///   written inside `<a:themeElements>`.
#derive(Eq, Debug)
pub(all) struct Theme {
  name : String
  color_scheme : ColorScheme
  font_scheme : FontScheme
  elements_extension : Array[@xml.XmlElement]
  extension : Array[@xml.XmlElement]
}

///|
pub extend Theme with @debug.Debug::{to_repr}

///|
pub extend Theme with Eq::{not_equal, equal}

///|
/// The theme's captured `<a:fmtScheme>` (fill, line, effect and background
/// style lists), from `elements_extension`, or from `extension` where a
/// caller put it.
pub fn Theme::format_scheme(self : Theme) -> @xml.XmlElement? {
  let is_format_scheme = (el : @xml.XmlElement) => {
    el.name.uri == @oxml.drawing_ns && el.name.local_name == "fmtScheme"
  }
  match self.elements_extension.iter().find_first(is_format_scheme) {
    Some(el) => Some(el)
    None => self.extension.iter().find_first(is_format_scheme)
  }
}
