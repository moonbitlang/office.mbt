// Text body parser tests.

///|
/// Build a slide containing a single auto-shape whose `<p:txBody>` body
/// is supplied verbatim.
fn slide_with_txbody(inner : String) -> FixedArray[Byte] {
  let xml = "<?xml version=\"1.0\"?>" +
    "<p:sld xmlns:p=\"" +
    pml_ns +
    "\" xmlns:a=\"" +
    dml_ns +
    "\">" +
    "<p:cSld><p:spTree>" +
    "<p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>" +
    "<p:sp>" +
    "<p:nvSpPr><p:cNvPr id=\"2\" name=\"T\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>" +
    "<p:spPr/>" +
    "<p:txBody>" +
    inner +
    "</p:txBody>" +
    "</p:sp>" +
    "</p:spTree></p:cSld></p:sld>"
  @oxml.string_to_bytes(xml)
}

///|
fn first_auto_shape(s : @slide.Slide) -> @slide.AutoShape {
  match s.shapes[0] {
    AutoShape(sp) => sp
    _ => abort("expected AutoShape")
  }
}

// --- happy path ---

///|
test "parse: single paragraph with a single run" {
  let inner = "<a:bodyPr/><a:lstStyle/><a:p><a:r><a:t>Hello</a:t></a:r></a:p>"
  let slide = @slide.Slide::parse(slide_with_txbody(inner))
  let tb = first_auto_shape(slide).text_body.unwrap()
  debug_inspect(tb.paragraphs.length(), content="1")
  let p = tb.paragraphs[0]
  debug_inspect(p.content.length(), content="1")
  match p.content[0] {
    RunContent(r) => debug_inspect(r.text, content="\"Hello\"")
    _ => fail("expected Run")
  }
  debug_inspect(tb.plain_text(), content="\"Hello\"")
}

///|
test "parse: two paragraphs join with newline in plain_text" {
  let inner = "<a:p><a:r><a:t>Line 1</a:t></a:r></a:p>" +
    "<a:p><a:r><a:t>Line 2</a:t></a:r></a:p>"
  let slide = @slide.Slide::parse(slide_with_txbody(inner))
  let tb = first_auto_shape(slide).text_body.unwrap()
  debug_inspect(tb.paragraphs.length(), content="2")
  debug_inspect(tb.plain_text(), content="\"Line 1\\nLine 2\"")
}

///|
test "parse: paragraph with multiple runs concatenates text in source order" {
  let inner = "<a:p>" +
    "<a:r><a:t>Hello, </a:t></a:r>" +
    "<a:r><a:t>World</a:t></a:r>" +
    "<a:r><a:t>!</a:t></a:r>" +
    "</a:p>"
  let slide = @slide.Slide::parse(slide_with_txbody(inner))
  let tb = first_auto_shape(slide).text_body.unwrap()
  debug_inspect(tb.paragraphs[0].content.length(), content="3")
  debug_inspect(tb.plain_text(), content="\"Hello, World!\"")
}

///|
test "parse: run with rPr is consumed without losing text" {
  let inner = "<a:p>" +
    "<a:r>" +
    "<a:rPr lang=\"en-US\" sz=\"2400\" b=\"1\">" +
    "<a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill>" +
    "<a:latin typeface=\"Calibri\"/>" +
    "</a:rPr>" +
    "<a:t>Formatted</a:t>" +
    "</a:r>" +
    "</a:p>"
  let slide = @slide.Slide::parse(slide_with_txbody(inner))
  match first_auto_shape(slide).text_body.unwrap().paragraphs[0].content[0] {
    RunContent(r) => debug_inspect(r.text, content="\"Formatted\"")
    _ => fail("expected Run")
  }
}

///|
test "parse: br between runs inserts newline in plain_text" {
  let inner = "<a:p>" +
    "<a:r><a:t>A</a:t></a:r>" +
    "<a:br><a:rPr/></a:br>" +
    "<a:r><a:t>B</a:t></a:r>" +
    "</a:p>"
  let slide = @slide.Slide::parse(slide_with_txbody(inner))
  let tb = first_auto_shape(slide).text_body.unwrap()
  debug_inspect(tb.paragraphs[0].content.length(), content="3")
  debug_inspect(tb.plain_text(), content="\"A\\nB\"")
}

///|
test "parse: fld captures id, type, and body text" {
  let inner = "<a:p>" +
    "<a:fld id=\"{F7021451-1387-4CA6-816F-3879F97B5CBC}\" type=\"slidenum\">" +
    "<a:rPr/><a:t>1</a:t>" +
    "</a:fld>" +
    "</a:p>"
  let slide = @slide.Slide::parse(slide_with_txbody(inner))
  let p = first_auto_shape(slide).text_body.unwrap().paragraphs[0]
  match p.content[0] {
    FieldContent(f) => {
      debug_inspect(f.id, content="\"{F7021451-1387-4CA6-816F-3879F97B5CBC}\"")
      debug_inspect(f.field_type, content="\"slidenum\"")
      debug_inspect(f.text, content="\"1\"")
    }
    _ => fail("expected FieldContent")
  }
}

///|
test "parse: empty paragraph is preserved (gives blank line in plain_text)" {
  let inner = "<a:p><a:r><a:t>A</a:t></a:r></a:p>" +
    "<a:p/>" +
    "<a:p><a:r><a:t>B</a:t></a:r></a:p>"
  let slide = @slide.Slide::parse(slide_with_txbody(inner))
  let tb = first_auto_shape(slide).text_body.unwrap()
  debug_inspect(tb.paragraphs.length(), content="3")
  debug_inspect(tb.paragraphs[1].content.length(), content="0")
  debug_inspect(tb.plain_text(), content="\"A\\n\\nB\"")
}

///|
test "parse: bodyPr and lstStyle are silently skipped (3d4 will model them)" {
  let inner = "<a:bodyPr wrap=\"square\" anchor=\"ctr\"/>" +
    "<a:lstStyle><a:lvl1pPr/></a:lstStyle>" +
    "<a:p><a:r><a:t>X</a:t></a:r></a:p>"
  let slide = @slide.Slide::parse(slide_with_txbody(inner))
  let tb = first_auto_shape(slide).text_body.unwrap()
  debug_inspect(tb.plain_text(), content="\"X\"")
}

///|
test "parse: shape with no txBody leaves field None" {
  let xml = "<?xml version=\"1.0\"?>" +
    "<p:sld xmlns:p=\"" +
    pml_ns +
    "\" xmlns:a=\"" +
    dml_ns +
    "\">" +
    "<p:cSld><p:spTree>" +
    "<p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>" +
    "<p:sp>" +
    "<p:nvSpPr><p:cNvPr id=\"2\" name=\"T\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>" +
    "<p:spPr/>" +
    "</p:sp>" +
    "</p:spTree></p:cSld></p:sld>"
  let slide = @slide.Slide::parse(@oxml.string_to_bytes(xml))
  debug_inspect(first_auto_shape(slide).text_body is None, content="true")
}

///|
test "parse: text with XML-escaped characters round-trips" {
  let inner = "<a:p><a:r><a:t>&lt;a &amp; b&gt;</a:t></a:r></a:p>"
  let slide = @slide.Slide::parse(slide_with_txbody(inner))
  match first_auto_shape(slide).text_body.unwrap().paragraphs[0].content[0] {
    RunContent(r) => debug_inspect(r.text, content="\"<a & b>\"")
    _ => fail("expected Run")
  }
}

///|
test "bullet colour, size and font are typed and written in schema order" {
  let xml = "<a:bodyPr/><a:p><a:pPr marL=\"342900\" indent=\"-342900\"><a:buClr><a:schemeClr val=\"accent1\"/></a:buClr><a:buSzPct val=\"80000\"/><a:buFont typeface=\"Arial\" panose=\"020B0604020202020204\" pitchFamily=\"34\" charset=\"0\"/><a:buChar char=\"•\"/></a:pPr><a:r><a:t>x</a:t></a:r></a:p><a:p><a:pPr><a:buClrTx/><a:buSzPts val=\"1400\"/><a:buFontTx/><a:buAutoNum type=\"arabicPeriod\"/></a:pPr><a:r><a:t>y</a:t></a:r></a:p>"
  let slide = @slide.Slide::parse(slide_with_txbody_inner(xml))
  guard slide.shapes[0] is AutoShape({ text_body: Some(tb), .. }) else {
    fail("expected a text body")
  }
  let pp = tb.paragraphs.map(p => {
    (
      p.properties.bullet_color,
      p.properties.bullet_size,
      p.properties.bullet_font,
      p.properties.extension.length(),
    )
  })
  debug_inspect(
    pp,
    content=(
      #|[
      #|  (
      #|    Some(BulletColorOf({ base: Scheme(Accent1), transforms: [], extension: [] })),
      #|    Some(BulletSizePercent(Percentage(80))),
      #|    Some(
      #|      BulletFontTypeface(
      #|        {
      #|          typeface: "Arial",
      #|          panose: Some("020B0604020202020204"),
      #|          pitch_family: Some(34),
      #|          charset: Some(0),
      #|        },
      #|      ),
      #|    ),
      #|    0,
      #|  ),
      #|  (
      #|    Some(BulletColorFollowText),
      #|    Some(BulletSizePoints(Pt(14))),
      #|    Some(BulletFontFollowText),
      #|    0,
      #|  ),
      #|]
    ),
  )
  let out = @oxml.bytes_to_string(slide.serialize())
  let start = out.find("<a:pPr").unwrap()
  let end = out.find("</a:p></p:txBody>").unwrap()
  inspect(
    out[start:end].to_owned(),
    content=(
      #|<a:pPr marL="342900" indent="-342900"><a:buClr><a:schemeClr val="accent1"/></a:buClr><a:buSzPct val="80000"/><a:buFont typeface="Arial" panose="020B0604020202020204" pitchFamily="34" charset="0"/><a:buChar char="•"/></a:pPr><a:r><a:rPr/><a:t>x</a:t></a:r></a:p><a:p><a:pPr><a:buClrTx/><a:buSzPts val="1400"/><a:buFontTx/><a:buAutoNum type="arabicPeriod"/></a:pPr><a:r><a:rPr/><a:t>y</a:t></a:r>
    ),
  )
}

///|
test "unreadable bullet and equation elements stay as captured XML" {
  // Empty <a:buClr/> and <a14:m/>, a Strict percentage, and a buSzPts
  // without a value: the slide still parses and the odd elements round-trip.
  let xml = "<a:bodyPr/><a:p><a:pPr><a:buClr/><a:buSzPct val=\"80%\"/><a:buSzPts/><a:buChar char=\"-\"/></a:pPr><a14:m xmlns:a14=\"http://schemas.microsoft.com/office/drawing/2010/main\"/><a:r><a:t>x</a:t></a:r></a:p>"
  let slide = @slide.Slide::parse(slide_with_txbody_inner(xml))
  guard slide.shapes[0] is AutoShape({ text_body: Some(tb), .. }) else {
    fail("expected a text body")
  }
  let p = tb.paragraphs[0]
  debug_inspect(
    (
      p.properties.bullet_color,
      p.properties.bullet_size,
      p.properties.extension.map(e => e.name.local_name),
      p.extension.map(e => e.name.local_name),
    ),
    content=(
      #|(
      #|  None,
      #|  Some(BulletSizePercent(Percentage(80))),
      #|  ["buClr", "buSzPts"],
      #|  ["m"],
      #|)
    ),
  )
}

///|
test "prstTxWarp is written before the auto-fit choice" {
  let xml = "<a:bodyPr><a:prstTxWarp prst=\"textArchUp\"><a:avLst/></a:prstTxWarp><a:spAutoFit/></a:bodyPr><a:p/>"
  let slide = @slide.Slide::parse(slide_with_txbody_inner(xml))
  let out = @oxml.bytes_to_string(slide.serialize())
  let start = out.find("<a:bodyPr").unwrap()
  let end = out.find("</a:bodyPr>").unwrap()
  inspect(
    out[start:end].to_owned(),
    content=(
      #|<a:bodyPr><a:prstTxWarp prst="textArchUp"><a:avLst/></a:prstTxWarp><a:spAutoFit/>
    ),
  )
}
