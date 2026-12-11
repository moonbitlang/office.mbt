// Theme fonts: the major (heading) and minor (body) font families that
// `+mj-lt` / `+mn-lt` references and PowerPoint's font picker resolve to.

///|
/// Set the major (heading) and minor (body) theme fonts of every theme
/// part in the presentation. Text that references the theme fonts, which
/// is the default for placeholders and new text boxes, uses these
/// families, and changing them in PowerPoint restyles that text.
///
/// The font scheme's name, per-script overrides of other scripts and
/// extensions are replaced by the given collections; the rest of each
/// theme is kept.
pub fn Presentation::set_theme_fonts_mut(
  self : Presentation,
  major~ : @theme.FontCollection,
  minor~ : @theme.FontCollection,
) -> Unit raise PptxError {
  let theme_parts = self.pkg
    .parts()
    .filter(p => p.content_type == @oxml.ct_theme)
  for part in theme_parts {
    let theme = @theme.Theme::parse(part.bytes()) catch {
      e => raise ThemeFailure(part.name + ": " + e.to_string())
    }
    let theme = {
      ..theme,
      font_scheme: {
        ..theme.font_scheme,
        major_font: major,
        minor_font: minor,
      },
    }
    let bytes = theme.serialize() catch {
      e => raise ThemeFailure(part.name + ": " + e.to_string())
    }
    self.replace_part_bytes(part.name, bytes, @oxml.ct_theme)
  }
}
