///|
fn m(name : String, children : Array[@xml.XmlNode]) -> @xml.XmlNode {
  Element(
    @xml.XmlElement::new(@xml.QName::new(@oxml.math_ns, name), [], children),
  )
}

///|
fn mrun(text : String) -> @xml.XmlNode {
  m("r", [m("t", [Text(text)])])
}

///|
/// OMML for `E = mc²` as an inline `<m:oMath>`.
fn e_mc2() -> @xml.XmlElement {
  guard m("oMath", [
      mrun("E=m"),
      m("sSup", [m("e", [mrun("c")]), m("sup", [mrun("2")])]),
    ])
    is Element(el) else {
    abort("unreachable")
  }
  el
}

///|
test "equations: written in mc:AlternateContent, read back through math_choice" {
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  let paragraph : @slide.Paragraph = {
    ..@slide.Paragraph::of_text("Energy: "),
    content: [
      RunContent({
        properties: @slide.RunProperties::default(),
        text: "Energy: ",
        extension: [],
      }),
      MathContent(@slide.MathZone::new(e_mc2(), "E = mc^2")),
    ],
  }
  let body = @slide.TextBody::of_paragraphs([paragraph])
  let shape = @slide.AutoShape::textbox(
    id=2,
    name="Equation",
    x=Emu(0L),
    y=Emu(0L),
    cx=Emu(3_000_000L),
    cy=Emu(500_000L),
    "",
  ).with_text_body(body)
  prs.update_slide_mut(0, prs.slides()[0].with_shape(AutoShape(shape)))
  let xml = @oxml.bytes_to_string(prs.slides()[0].serialize())
  let start = xml.find("<mc:AlternateContent").unwrap()
  let end = xml.find("</mc:AlternateContent>").unwrap()
  inspect(
    xml[start:end].to_owned(),
    content=(
      #|<mc:AlternateContent xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006"><mc:Choice xmlns:a14="http://schemas.microsoft.com/office/drawing/2010/main" Requires="a14"><p:sp><p:nvSpPr><p:cNvPr id="2" name="Equation"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="3000000" cy="500000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr/><a:t>Energy: </a:t></a:r><a14:m><m:oMath xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math"><m:r><m:t>E=m</m:t></m:r><m:sSup><m:e><m:r><m:t>c</m:t></m:r></m:e><m:sup><m:r><m:t>2</m:t></m:r></m:sup></m:sSup></m:oMath></a14:m></a:p></p:txBody></p:sp></mc:Choice><mc:Fallback><p:sp><p:nvSpPr><p:cNvPr id="2" name="Equation"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="3000000" cy="500000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr/><a:t>Energy: </a:t></a:r><a:r><a:rPr/><a:t>E = mc^2</a:t></a:r></a:p></p:txBody></p:sp></mc:Fallback>
    ),
  )
  // Re-opened, the wrapper is kept verbatim as an Unknown shape and the
  // equation is readable through math_choice.
  let reopened = @presentation.Presentation::open(prs.save())
  let shapes = reopened.slides()[0].shapes
  debug_inspect(shapes[0] is Unknown(_), content="true")
  guard shapes[0].math_choice() is Some(AutoShape({ text_body: Some(tb), .. })) else {
    fail("expected the equation shape")
  }
  debug_inspect(
    tb.plain_text(),
    content=(
      #|"Energy: E=mc2"
    ),
  )
  debug_inspect(tb.paragraphs[0].content[1] is MathContent(_), content="true")
}

///|
test "equations: a table cell with an equation wraps the graphic frame" {
  let cell : @slide.TableCell = {
    ..@slide.TableCell::of_text(""),
    text_body: Some(
      @slide.TextBody::of_paragraphs([
        {
          ..@slide.Paragraph::of_text(""),
          content: [MathContent(@slide.MathZone::new(e_mc2(), "E = mc^2"))],
        },
      ]),
    ),
  }
  let table = @slide.Table::of_rows(
    [@slide.TableRow::of_cells([cell], height=Emu(400_000L))],
    col_widths=[Emu(2_000_000L)],
  )
  let frame = @slide.GraphicFrame::of_table(
    id=2,
    name="T",
    x=Emu(0L),
    y=Emu(0L),
    cx=Emu(2_000_000L),
    cy=Emu(400_000L),
    table,
  )
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  prs.update_slide_mut(0, prs.slides()[0].with_shape(GraphicFrame(frame)))
  // Re-parsing keeps the wrapped frame in the shape tree.
  debug_inspect(prs.slides()[0].shapes.length(), content="1")
  let reopened = @presentation.Presentation::open(prs.save())
  let shape = reopened.slides()[0].shapes[0]
  guard shape.math_choice()
    is Some(GraphicFrame({ content: TableContent(t), .. })) else {
    fail("expected the table frame")
  }
  debug_inspect(
    t.rows[0].cells[0].text_body.unwrap().plain_text(),
    content=(
      #|"E=mc2"
    ),
  )
}

///|
test "equations: OMML text with xml:space survives save and re-open" {
  let spaced = @xml.XmlElement::new(
    @xml.QName::new(@oxml.math_ns, "oMath"),
    [],
    [
      m("r", [
        Element(
          @xml.XmlElement::new(
            @xml.QName::new(@oxml.math_ns, "t"),
            [(@xml.QName::new(@oxml.xml_ns, "space"), "preserve")],
            [Text("a + b")],
          ),
        ),
      ]),
    ],
  )
  let shape = {
    ..@slide.AutoShape::textbox(
      id=2,
      name="Eq",
      x=Emu(0L),
      y=Emu(0L),
      cx=Emu(1_000_000L),
      cy=Emu(400_000L),
      "",
    ),
    text_body: Some(
      @slide.TextBody::of_paragraphs([
        {
          ..@slide.Paragraph::of_text(""),
          content: [MathContent(@slide.MathZone::new(spaced, "a + b"))],
        },
      ]),
    ),
  }
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  prs.update_slide_mut(0, prs.slides()[0].with_shape(AutoShape(shape)))
  // Save twice: the second save replays the parsed wrapper.
  let once = @presentation.Presentation::open(prs.save())
  let twice = @presentation.Presentation::open(once.save())
  guard twice.slides()[0].shapes[0].math_choice()
    is Some(AutoShape({ text_body: Some(tb), .. })) else {
    fail("equation lost")
  }
  debug_inspect(tb.plain_text(), content="\"a + b\"")
}
