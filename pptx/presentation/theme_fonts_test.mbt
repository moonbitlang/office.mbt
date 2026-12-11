///|
test "set_theme_fonts_mut: themes resolve the new major and minor fonts" {
  let prs = @presentation.Presentation::new()
  prs.set_theme_fonts_mut(
    major=@theme.FontCollection::of_typefaces("Inter", ea="Noto Sans CJK SC"),
    minor=@theme.FontCollection::of_typefaces("Source Serif 4"),
  )
  let reopened = @presentation.Presentation::open(prs.save())
  let themes = reopened.themes()
  debug_inspect(themes.length() > 0, content="true")
  let fonts = themes.map(t => {
    (
      t.font_scheme.major_font.latin,
      t.font_scheme.major_font.ea,
      t.font_scheme.minor_font.latin,
    )
  })
  debug_inspect(
    fonts,
    content=(
      #|[("Inter", "Noto Sans CJK SC", "Source Serif 4")]
    ),
  )
}
