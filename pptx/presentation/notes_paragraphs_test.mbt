///|
test "set_notes_mut makes a paragraph per line; set_notes_paragraphs_mut keeps formatting" {
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  let _ = prs.add_slide_mut(0)
  prs.set_notes_mut(0, "First point\nSecond point")
  let bullet : @slide.ParagraphProperties = {
    ..@slide.ParagraphProperties::default(),
    bullet: Some(Char("•")),
  }
  prs.set_notes_paragraphs_mut(1, [
    @slide.Paragraph::of_text("Intro"),
    @slide.Paragraph::of_text("Detail").with_properties(bullet),
  ])
  let reopened = @presentation.Presentation::open(prs.save())
  let bodies = reopened
    .notes_slides()
    .map(n => {
      guard n.shapes[0] is AutoShape({ text_body: Some(tb), .. }) else {
        abort("expected the notes body")
      }
      tb.paragraphs.map(p => (p.plain_text(), p.properties.bullet))
    })
  debug_inspect(
    bodies,
    content=(
      #|[
      #|  [("First point", None), ("Second point", None)],
      #|  [("Intro", None), ("Detail", Some(Char("•")))],
      #|]
    ),
  )
}

///|
test "set_notes_mut drops the CR of CRLF line ends" {
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  prs.set_notes_mut(0, "one\r\ntwo")
  guard prs.notes_slides()[0].shapes[0]
    is AutoShape({ text_body: Some(tb), .. }) else {
    fail("expected the notes body")
  }
  debug_inspect(
    tb.paragraphs.map(p => p.plain_text()),
    content="[\"one\", \"two\"]",
  )
}
