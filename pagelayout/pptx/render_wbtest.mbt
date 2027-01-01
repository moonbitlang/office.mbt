///|
fn probe_fonts() -> @fonts.FontRegistry raise {
  let registry = @fonts.FontRegistry::new()
  let metrics = @fonts.FaceMetrics::new(
    family="Probe",
    units_per_em=1000,
    ascender=800,
    descender=-200,
    line_gap=0,
    advances=[600, 600],
    cmap=Map([(65, 1), (66, 1), (32, 1)]),
  )
  registry.register_standard("Probe", metrics, standard="Helvetica") |> ignore
  registry
}

///|
fn source_slide(shapes : String, background~ : String = "") -> String {
  "<p:sld xmlns:p=\"" +
  @oxml.presentation_ns +
  "\" xmlns:a=\"" +
  @oxml.drawing_ns +
  "\"><p:cSld>" +
  background +
  "<p:spTree>" +
  shapes +
  "</p:spTree></p:cSld></p:sld>"
}

///|
fn source_shape(
  body : String,
  id~ : Int32 = 1,
  fill~ : String = "<a:noFill/>",
) -> String {
  "<p:sp><p:nvSpPr><p:cNvPr id=\"\{id}\" name=\"probe\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1270000\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom>" +
  fill +
  "</p:spPr>" +
  body +
  "</p:sp>"
}

///|
fn source_package(
  slides : Array[String],
  order : Array[Int32],
  extra_rels~ : String = "",
) -> Bytes raise {
  let archive = @zip.Archive::Archive()
  archive.insert(
    "[Content_Types].xml",
    @utf8.encode(
      "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Default Extension=\"png\" ContentType=\"image/png\"/></Types>",
    ),
  )
  archive.insert(
    "_rels/.rels",
    @utf8.encode(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rMain\" Type=\"" +
      @opc.rt_office_document +
      "\" Target=\"ppt/presentation.xml\"/></Relationships>",
    ),
  )
  let ids = order
    .map(index => "<p:sldId id=\"\{256 + index}\" r:id=\"r\{index}\"/>")
    .join("")
  archive.insert(
    "ppt/presentation.xml",
    @utf8.encode(
      "<p:presentation xmlns:p=\"" +
      @oxml.presentation_ns +
      "\" xmlns:r=\"" +
      @oxml.office_relationships_ns +
      "\"><p:sldIdLst>" +
      ids +
      "</p:sldIdLst><p:sldSz cx=\"9144000\" cy=\"5143500\"/></p:presentation>",
    ),
  )
  let rels = StringBuilder()
  rels.write_string(
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">",
  )
  for index, slide in slides {
    rels.write_string(
      "<Relationship Id=\"r\{index}\" Type=\"" +
      @opc.rt_slide +
      "\" Target=\"slides/slide\{index}.xml\"/>",
    )
    archive.insert("ppt/slides/slide\{index}.xml", @utf8.encode(slide))
  }
  rels.write_string(extra_rels)
  rels.write_string("</Relationships>")
  archive.insert(
    "ppt/_rels/presentation.xml.rels",
    @utf8.encode(rels.to_string()),
  )
  @zip.write(archive)
}

///|
fn text_runs(
  model : @pagelayout.PageModel,
  page : Int32,
) -> Array[@pagelayout.GlyphRun] {
  let result = []
  for item in model.pages[page].items {
    if item is Graphic(graphic) {
      for op in graphic.ops {
        if op is Text(run) {
          result.push(run)
        }
      }
    }
  }
  result
}

///|
test "render retains presentation relationship order, dimensions and source bytes" {
  let first = source_slide(
    source_shape(
      "",
      fill="<a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill>",
    ),
  )
  let second = source_slide(
    source_shape(
      "",
      fill="<a:solidFill><a:srgbClr val=\"00FF00\"/></a:solidFill>",
    ),
  )
  let bytes = source_package([first, second], [1, 0])
  let original = bytes.to_array()
  let layout = layout_presentation(bytes)
  debug_inspect(
    layout.slide_parts,
    content=(
      #|["/ppt/slides/slide1.xml", "/ppt/slides/slide0.xml"]
    ),
  )
  debug_inspect(
    (layout.model.pages[0].width_pt, layout.model.pages[0].height_pt),
    content="(720, 405)",
  )
  debug_inspect(layout.model.validate(), content="[]")
  assert_eq(bytes.to_array(), original)
  guard layout.model.pages[0].items[0] is Graphic(graphic) &&
    graphic.ops[3] is Path(path) else {
    fail("missing first shape")
  }
  assert_eq(path.fill, Some(Solid(@pagelayout.Color::rgb(0, 255, 0))))
}

///|
test "fixed line spacing includes paragraph-end metrics even with mixed run sizes" {
  let body =
    #|<p:txBody><a:bodyPr lIns="0" tIns="0" rIns="0" bIns="0"/>
    #|<a:lstStyle><a:lvl1pPr><a:defRPr sz="1800"><a:latin typeface="Probe"/></a:defRPr></a:lvl1pPr></a:lstStyle>
    #|<a:p><a:pPr><a:lnSpc><a:spcPts val="2000"/></a:lnSpc></a:pPr><a:r><a:rPr sz="1200"/><a:t>A</a:t></a:r><a:endParaRPr sz="1800"/></a:p>
    #|<a:p><a:pPr><a:lnSpc><a:spcPts val="2000"/></a:lnSpc></a:pPr><a:r><a:rPr sz="600"/><a:t>B</a:t></a:r><a:endParaRPr sz="1800"/></a:p></p:txBody>
  let caller = probe_fonts()
  let layout = layout_presentation(
    source_package([source_slide(source_shape(body))], [0]),
    fonts=caller,
  )
  let runs = text_runs(layout.model, 0)
  debug_inspect(
    runs.map(run => (run.text, run.size_pt, run.baseline_pt)),
    content=(
      #|[("A", 12, 16.4), ("B", 6, 36.4)]
    ),
  )
  assert_false(caller.is_sealed())
  assert_true(layout.fonts.is_sealed())
}

///|
test "style cascade keeps explicit false and zero, and never copies placeholder prompts" {
  let body =
    #|<p:txBody><a:bodyPr lIns="0"/><a:lstStyle/><a:p><a:pPr marL="0"/><a:r><a:rPr b="0"/><a:t>A</a:t></a:r></a:p></p:txBody>
  let slide = parse_root(
    @utf8.encode(source_slide(source_shape(body))).to_fixedarray(),
  )
  let style =
    #|<p:defaultTextStyle xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:lvl1pPr marL="12700"><a:defRPr sz="1800" b="1"><a:latin typeface="Probe"/></a:defRPr></a:lvl1pPr></p:defaultTextStyle>
  let defaults = parse_root(@utf8.encode(style).to_fixedarray())
  let resolved = resolved_slide(slide, None, None, Some(defaults))
  guard resolved.shapes[0] is AutoShape(shape) &&
    shape.text_body is Some(body) &&
    body.paragraphs[0].content[0] is RunContent(run) else {
    fail("missing text")
  }
  assert_eq(run.properties.bold, Some(false))
  assert_eq(run.properties.font_size, Some(Pt(18)))
  assert_eq(run.properties.latin, Some(@slide.TextFont::new("Probe")))
  assert_eq(body.paragraphs[0].properties.margin_left, Some(Emu(0L)))
  assert_eq(body.body_properties.unwrap().left_inset, Some(Emu(0L)))
}

///|
test "font compatibility normalization is restricted to the known namespace defect" {
  let pkg = @opc.Package::new()
  let malformed =
    #|<r:Relationships xmlns:r="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="font" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/font" Target="fonts/test.fntdata"/></r:Relationships>
  pkg.add_part(
    @opc.Part::new(
      "/ppt/_rels/presentation.xml.rels",
      "application/vnd.openxmlformats-package.relationships+xml",
      @utf8.encode(malformed).to_fixedarray(),
    ),
  )
  debug_inspect(
    relationships(pkg, "/ppt/presentation.xml")
    .by_id("font")
    .map(rel => rel.target),
    content=(
      #|Some("fonts/test.fntdata")
    ),
  )
  let bad = malformed.replace(
    old="/relationships/font",
    new="/relationships/slide",
  )
  pkg.replace_part(
    @opc.Part::new(
      "/ppt/_rels/presentation.xml.rels",
      "application/vnd.openxmlformats-package.relationships+xml",
      @utf8.encode(bad).to_fixedarray(),
    ),
  )
  |> ignore
  try relationships(pkg, "/ppt/presentation.xml") catch {
    @opc.OpcError::MalformedPackage(_) => ()
    error => raise error
  } noraise {
    _ => fail("non-font namespace defects must stay errors")
  }
}

///|
test "EOT validates bounds and supports the documented XOR flag" {
  let raw : FixedArray[Byte] = FixedArray::make(94, 0x00)
  raw[0] = 94
  raw[4] = 12
  raw[10] = 1
  raw[34] = 0x4c
  raw[35] = 0x50
  raw[83] = 1
  let plain = eot_program(Bytes::from_array(raw))
  raw[15] = 0x10
  for index in 82..<94 {
    raw[index] = (raw[index].to_int() ^ 0x50).to_byte()
  }
  assert_eq(eot_program(Bytes::from_array(raw)), plain)
  raw[4] = 95
  try eot_program(Bytes::from_array(raw)) catch {
    InvalidPresentation(_) => ()
    error => raise error
  } noraise {
    _ => fail("truncated EOT must stay an error")
  }
}

///|
test "mc:AlternateContent shapes draw their fallback; custom dashes draw" {
  let mc = "http://schemas.openxmlformats.org/markup-compatibility/2006"
  let p14 = "http://schemas.microsoft.com/office/powerpoint/2010/main"
  let wrapped = "<mc:AlternateContent xmlns:mc=\"\{mc}\"><mc:Choice xmlns:p14=\"\{p14}\" Requires=\"p14\">" +
    source_shape(
      "",
      id=2,
      fill="<a:solidFill><a:srgbClr val=\"00FF00\"/></a:solidFill>",
    ) +
    "</mc:Choice><mc:Fallback>" +
    source_shape(
      "",
      id=2,
      fill="<a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"000000\"/></a:solidFill><a:custDash><a:ds d=\"300000\" sp=\"100000\"/></a:custDash></a:ln>",
    ) +
    "</mc:Fallback></mc:AlternateContent>"
  let layout = layout_presentation(source_package([source_slide(wrapped)], [0]))
  guard layout.model.pages[0].items[0] is Graphic(graphic) else {
    fail("missing graphic")
  }
  let paths = graphic.ops.filter_map(op => {
    match op {
      Path(path) =>
        Some(
          (
            path.fill.map(fill => {
              guard fill is Solid(color) else { "other" }
              color.to_hex()
            }),
            path.stroke_style.dash,
          ),
        )
      _ => None
    }
  })
  debug_inspect(
    paths,
    content=(
      #|[(Some("#ff0000"), [3, 1])]
    ),
  )
}

///|
test "connectors draw straight, bent, curved and custom paths cleanly" {
  let shapes = [
    "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"2\" name=\"Line\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"127000\" y=\"254000\"/><a:ext cx=\"1270000\" cy=\"0\"/></a:xfrm><a:prstGeom prst=\"line\"><a:avLst/></a:prstGeom><a:ln w=\"25400\"><a:solidFill><a:srgbClr val=\"EC4899\"/></a:solidFill></a:ln></p:spPr></p:cxnSp>",
    "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"3\" name=\"Inv\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"lineInv\"><a:avLst/></a:prstGeom><a:ln w=\"0\"><a:solidFill><a:srgbClr val=\"112233\"/></a:solidFill><a:miter lim=\"50000\"/></a:ln></p:spPr></p:cxnSp>",
    "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"4\" name=\"Elbow\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"bentConnector3\"><a:avLst><a:gd name=\"adj1\" fmla=\"val 25000\"/></a:avLst></a:prstGeom><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"334155\"/></a:solidFill></a:ln></p:spPr></p:cxnSp>",
    "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"5\" name=\"Curved\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"curvedConnector3\"><a:avLst/></a:prstGeom><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"38BDF8\"/></a:solidFill></a:ln></p:spPr></p:cxnSp>",
  ].join("")
  let layout = layout_presentation(source_package([source_slide(shapes)], [0]))
  assert_eq(layout.unsupported, [])
  assert_eq(layout.model.validate(), [])
  guard layout.model.pages[0].items[0] is Graphic(graphic) else {
    fail("missing graphic")
  }
  let paths = graphic.ops.filter_map(op => {
    match op {
      Path(path) => Some(path)
      _ => None
    }
  })
  assert_eq(paths.length(), 4)
  assert_eq(paths[0].segments, [MoveTo(0.0, 0.0), LineTo(100.0, 0.0)])
  assert_eq(paths[1].segments, [MoveTo(0.0, 50.0), LineTo(100.0, 0.0)])
  assert_true(paths[1].stroke_style.width is Hairline)
  assert_eq(paths[1].stroke_style.miter_limit, 1.0)
  assert_eq(paths[2].segments, [
    MoveTo(0.0, 0.0),
    LineTo(25.0, 0.0),
    LineTo(25.0, 50.0),
    LineTo(100.0, 50.0),
  ])
  assert_eq(paths[3].segments.length(), 3)
  assert_true(paths[3].segments[1] is CurveTo(_, _, _, _, _, _))
  assert_true(paths[3].segments[2] is CurveTo(_, _, _, _, _, _))
}

///|
test "roundRect, ellipse, triangle, diamond and custGeom render natively" {
  let round_rect = "<p:sp><p:nvSpPr><p:cNvPr id=\"2\" name=\"Card\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"2540000\" cy=\"1270000\"/></a:xfrm><a:prstGeom prst=\"roundRect\"><a:avLst><a:gd name=\"adj\" fmla=\"val 10000\"/></a:avLst></a:prstGeom><a:solidFill><a:srgbClr val=\"162033\"/></a:solidFill><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"EC4899\"/></a:solidFill></a:ln></p:spPr></p:sp>"
  let pill = "<p:sp><p:nvSpPr><p:cNvPr id=\"3\" name=\"Pill\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"2540000\" cy=\"508000\"/></a:xfrm><a:prstGeom prst=\"roundRect\"><a:avLst><a:gd name=\"adj\" fmla=\"val 50000\"/></a:avLst></a:prstGeom><a:solidFill><a:srgbClr val=\"EC4899\"/></a:solidFill></p:spPr></p:sp>"
  let ellipse = "<p:sp><p:nvSpPr><p:cNvPr id=\"4\" name=\"Dot\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"508000\" cy=\"508000\"/></a:xfrm><a:prstGeom prst=\"ellipse\"><a:avLst/></a:prstGeom><a:solidFill><a:srgbClr val=\"38BDF8\"/></a:solidFill></p:spPr></p:sp>"
  let triangle = "<p:sp><p:nvSpPr><p:cNvPr id=\"5\" name=\"Tri\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"triangle\"><a:avLst><a:gd name=\"adj\" fmla=\"val 25000\"/></a:avLst></a:prstGeom><a:solidFill><a:srgbClr val=\"00FF00\"/></a:solidFill></p:spPr></p:sp>"
  let diamond = "<p:sp><p:nvSpPr><p:cNvPr id=\"6\" name=\"Dia\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"diamond\"><a:avLst/></a:prstGeom><a:solidFill><a:srgbClr val=\"FFFF00\"/></a:solidFill></p:spPr></p:sp>"
  let custom = "<p:sp><p:nvSpPr><p:cNvPr id=\"7\" name=\"Curve\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:custGeom><a:avLst/><a:gdLst/><a:pathLst><a:path w=\"100\" h=\"50\" fill=\"none\"><a:moveTo><a:pt x=\"0\" y=\"0\"/></a:moveTo><a:quadBezTo><a:pt x=\"50\" y=\"50\"/><a:pt x=\"100\" y=\"0\"/></a:quadBezTo></a:path><a:path w=\"100\" h=\"50\" stroke=\"0\"><a:moveTo><a:pt x=\"l\" y=\"t\"/></a:moveTo><a:lnTo><a:pt x=\"r\" y=\"t\"/></a:lnTo><a:lnTo><a:pt x=\"hc\" y=\"b\"/></a:lnTo><a:close/></a:path></a:pathLst></a:custGeom><a:solidFill><a:srgbClr val=\"FFFFFF\"/></a:solidFill><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill></a:ln></p:spPr></p:sp>"
  let layout = layout_presentation(
    source_package(
      [source_slide(round_rect + pill + ellipse + triangle + diamond + custom)],
      [0],
    ),
  )
  assert_eq(layout.unsupported, [])
  assert_eq(layout.model.validate(), [])
  guard layout.model.pages[0].items[0] is Graphic(graphic) else {
    fail("missing graphic")
  }
  let paths = graphic.ops.filter_map(op => {
    match op {
      Path(path) => Some(path)
      _ => None
    }
  })
  // 5 preset shapes + 2 subpaths in custom geometry
  assert_eq(paths.length(), 7)
  // roundRect with adj=10000 on 200x100 => r=10
  assert_eq(paths[0].segments[0], MoveTo(10.0, 0.0))
  // pill with adj=50000 on 200x40 => r=20
  assert_eq(paths[1].segments[0], MoveTo(20.0, 0.0))
  // ellipse on 40x40 => MoveTo(20, 0) + 4 CurveTo + Close
  assert_eq(paths[2].segments.length(), 6)
  assert_eq(paths[2].segments[0], MoveTo(20.0, 0.0))
  // triangle with adj=25000 on 100x50 => apex at (25, 0)
  assert_eq(paths[3].segments, [
    MoveTo(25.0, 0.0),
    LineTo(100.0, 50.0),
    LineTo(0.0, 50.0),
    Close,
  ])
  // diamond on 100x50
  assert_eq(paths[4].segments, [
    MoveTo(50.0, 0.0),
    LineTo(100.0, 25.0),
    LineTo(50.0, 50.0),
    LineTo(0.0, 25.0),
    Close,
  ])
  // custom subpath 1: fill=none, quadratic elevated to cubic
  assert_true(paths[5].fill is None)
  assert_true(paths[5].stroke is Some(_))
  assert_eq(paths[5].segments.length(), 2)
  assert_true(paths[5].segments[1] is CurveTo(_, _, _, _, _, _))
  // custom subpath 2: stroke=0, guide refs l/t/r/hc/b resolved
  assert_true(paths[6].fill is Some(_))
  assert_true(paths[6].stroke is None)
  assert_eq(paths[6].segments, [
    MoveTo(0.0, 0.0),
    LineTo(100.0, 0.0),
    LineTo(50.0, 50.0),
    Close,
  ])
  // Pill (adj=50000 on 200x40 => r=20) omits zero-length vertical LineTo sides.
  assert_eq(paths[1].segments.length(), 8)
}

///|
test "connectors support unclamped loopback adj1, style lnRef, and rtTriangle/close-lnTo" {
  let shapes = [
    "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"2\" name=\"Bent2\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"bentConnector2\"><a:avLst/></a:prstGeom><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"111111\"/></a:solidFill></a:ln></p:spPr></p:cxnSp>",
    "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"3\" name=\"Curved2\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"curvedConnector2\"><a:avLst/></a:prstGeom><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"222222\"/></a:solidFill></a:ln></p:spPr></p:cxnSp>",
    // Unclamped loopback adj1=150000 and negative adj1=-25000.
     "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"4\" name=\"Loopback\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"bentConnector3\"><a:avLst><a:gd name=\"adj1\" fmla=\"val 150000\"/></a:avLst></a:prstGeom><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"333333\"/></a:solidFill></a:ln></p:spPr></p:cxnSp>",
    "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"5\" name=\"NegCurve\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"curvedConnector3\"><a:avLst><a:gd name=\"adj1\" fmla=\"val -25000\"/></a:avLst></a:prstGeom><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"444444\"/></a:solidFill></a:ln></p:spPr></p:cxnSp>",
    // Custom connector with fill="darken" must not fill or emit approximation findings.
     "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"6\" name=\"CustConn\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:custGeom><a:pathLst><a:path w=\"100\" h=\"50\" fill=\"darken\"><a:moveTo><a:pt x=\"0\" y=\"0\"/></a:moveTo><a:lnTo><a:pt x=\"100\" y=\"50\"/></a:lnTo></a:path></a:pathLst></a:custGeom><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"555555\"/></a:solidFill></a:ln></p:spPr></p:cxnSp>",
    // Line AutoShape ignores the gradient fill per ECMA-376.
     "<p:sp><p:nvSpPr><p:cNvPr id=\"7\" name=\"LineShape\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"0\"/></a:xfrm><a:prstGeom prst=\"line\"><a:avLst/></a:prstGeom><a:gradFill><a:gsLst><a:gs pos=\"0\"><a:srgbClr val=\"FF0000\"/></a:gs><a:gs pos=\"100000\"><a:srgbClr val=\"0000FF\"/></a:gs></a:gsLst></a:gradFill><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"666666\"/></a:solidFill></a:ln></p:spPr></p:sp>",
    // Right triangle + close followed by duplicate close and lnTo re-anchors MoveTo.
     "<p:sp><p:nvSpPr><p:cNvPr id=\"8\" name=\"RtTri\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"rtTriangle\"><a:avLst/></a:prstGeom><a:solidFill><a:srgbClr val=\"777777\"/></a:solidFill></p:spPr></p:sp>",
    "<p:sp><p:nvSpPr><p:cNvPr id=\"9\" name=\"CloseLnTo\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:custGeom><a:pathLst><a:path w=\"100\" h=\"50\"><a:moveTo><a:pt x=\"10\" y=\"10\"/></a:moveTo><a:lnTo><a:pt x=\"40\" y=\"10\"/></a:lnTo><a:close/><a:close/><a:lnTo><a:pt x=\"80\" y=\"40\"/></a:lnTo></a:path></a:pathLst></a:custGeom><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"888888\"/></a:solidFill></a:ln></p:spPr></p:sp>",
  ].join("")
  let layout = layout_presentation(source_package([source_slide(shapes)], [0]))
  assert_eq(layout.unsupported, [])
  assert_eq(layout.model.validate(), [])
  guard layout.model.pages[0].items[0] is Graphic(graphic) else {
    fail("missing graphic")
  }
  let paths = graphic.ops.filter_map(op => {
    match op {
      Path(path) => Some(path)
      _ => None
    }
  })
  assert_eq(paths.length(), 8)
  assert_eq(paths[0].segments, [
    MoveTo(0.0, 0.0),
    LineTo(100.0, 0.0),
    LineTo(100.0, 50.0),
  ])
  assert_eq(paths[1].segments.length(), 2)
  assert_true(paths[1].segments[1] is CurveTo(_, _, _, _, _, _))
  assert_eq(paths[2].segments, [
    MoveTo(0.0, 0.0),
    LineTo(150.0, 0.0),
    LineTo(150.0, 50.0),
    LineTo(100.0, 50.0),
  ])
  assert_eq(paths[3].segments[0], MoveTo(0.0, 0.0))
  guard paths[3].segments[1] is CurveTo(cx1, _, _, _, mx, _) else {
    fail("expected negative curvedConnector3 segment")
  }
  assert_eq(mx, -25.0)
  assert_true(cx1 < 0.0)
  assert_true(paths[4].fill is None)
  assert_true(paths[5].fill is None)
  assert_eq(paths[6].segments, [
    MoveTo(0.0, 0.0),
    LineTo(100.0, 50.0),
    LineTo(0.0, 50.0),
    Close,
  ])
  assert_eq(paths[7].segments, [
    MoveTo(10.0, 10.0),
    LineTo(40.0, 10.0),
    Close,
    MoveTo(10.0, 10.0),
    LineTo(80.0, 40.0),
  ])
}

///|
fn styled_deck(shapes : String) -> Bytes raise {
  let archive = @zip.read_all(source_package([source_slide(shapes)], [0]))
  let p = @oxml.presentation_ns
  let a = @oxml.drawing_ns
  let rel_ns = "http://schemas.openxmlformats.org/package/2006/relationships"
  archive.insert(
    "ppt/slides/_rels/slide0.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"\{rel_ns}\"><Relationship Id=\"rLayout\" Type=\"" +
      @opc.rt_slide_layout +
      "\" Target=\"../slideLayouts/layout.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "ppt/slideLayouts/layout.xml",
    @utf8.encode(
      "<p:sldLayout xmlns:p=\"\{p}\" xmlns:a=\"\{a}\"><p:cSld><p:spTree/></p:cSld></p:sldLayout>",
    ),
  )
  archive.insert(
    "ppt/slideLayouts/_rels/layout.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"\{rel_ns}\"><Relationship Id=\"rMaster\" Type=\"" +
      @opc.rt_slide_master +
      "\" Target=\"../slideMasters/master.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "ppt/slideMasters/master.xml",
    @utf8.encode(
      "<p:sldMaster xmlns:p=\"\{p}\" xmlns:a=\"\{a}\"><p:cSld><p:spTree/></p:cSld><p:clrMap accent1=\"accent1\" accent2=\"accent2\" accent3=\"accent3\" accent4=\"accent4\" accent5=\"accent5\" accent6=\"accent6\" bg1=\"lt1\" bg2=\"lt2\" folHlink=\"folHlink\" hlink=\"hlink\" tx1=\"dk1\" tx2=\"dk2\"/></p:sldMaster>",
    ),
  )
  archive.insert(
    "ppt/slideMasters/_rels/master.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"\{rel_ns}\"><Relationship Id=\"rTheme\" Type=\"" +
      @opc.rt_theme +
      "\" Target=\"../theme/theme1.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "ppt/theme/theme1.xml",
    @utf8.encode(
      "<a:theme xmlns:a=\"\{a}\" name=\"Test\"><a:themeElements><a:clrScheme name=\"Test\"><a:dk1><a:srgbClr val=\"000000\"/></a:dk1><a:lt1><a:srgbClr val=\"FFFFFF\"/></a:lt1><a:dk2><a:srgbClr val=\"111111\"/></a:dk2><a:lt2><a:srgbClr val=\"EEEEEE\"/></a:lt2><a:accent1><a:srgbClr val=\"EC4899\"/></a:accent1><a:accent2><a:srgbClr val=\"38BDF8\"/></a:accent2><a:accent3><a:srgbClr val=\"00FF00\"/></a:accent3><a:accent4><a:srgbClr val=\"FFFF00\"/></a:accent4><a:accent5><a:srgbClr val=\"FF00FF\"/></a:accent5><a:accent6><a:srgbClr val=\"00FFFF\"/></a:accent6><a:hlink><a:srgbClr val=\"0000FF\"/></a:hlink><a:folHlink><a:srgbClr val=\"800080\"/></a:folHlink></a:clrScheme><a:fontScheme name=\"Test\"><a:majorFont><a:latin typeface=\"Calibri\"/></a:majorFont><a:minorFont><a:latin typeface=\"Calibri\"/></a:minorFont></a:fontScheme><a:fmtScheme name=\"Test\"><a:fillStyleLst><a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill></a:fillStyleLst><a:lnStyleLst><a:ln w=\"25400\" cap=\"rnd\"><a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill></a:ln></a:lnStyleLst><a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst><a:bgFillStyleLst><a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>",
    ),
  )
  @zip.write(archive)
}

///|
test "theme-styled connector resolves p:style a:lnRef with phClr substitution" {
  let connector = "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"2\" name=\"ThemeLine\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"0\"/></a:xfrm><a:prstGeom prst=\"straightConnector1\"><a:avLst/></a:prstGeom></p:spPr><p:style><a:lnRef idx=\"1\"><a:schemeClr val=\"accent1\"/></a:lnRef><a:fillRef idx=\"0\"><a:schemeClr val=\"accent1\"/></a:fillRef><a:effectRef idx=\"0\"><a:schemeClr val=\"accent1\"/></a:effectRef><a:fontRef idx=\"minor\"><a:schemeClr val=\"tx1\"/></a:fontRef></p:style></p:cxnSp>"
  let layout = layout_presentation(styled_deck(connector))
  assert_eq(layout.unsupported, [])
  assert_eq(layout.model.validate(), [])
  guard layout.model.pages[0].items[0] is Graphic(graphic) else {
    fail("missing graphic")
  }
  let paths = graphic.ops.filter_map(op => {
    match op {
      Path(path) => Some(path)
      _ => None
    }
  })
  assert_eq(paths.length(), 1)
  assert_eq(paths[0].stroke, Some(Solid(@pagelayout.Color::rgb(236, 72, 153))))
  assert_eq(paths[0].stroke_style.width, Width(2.0))
  assert_eq(paths[0].stroke_style.cap, RoundCap)
}

///|
test "pictures clip to roundRect and ellipse, and non-val adjust formulas fail in strict mode" {
  let png_bytes = Bytes::from_array([
    b'\x89', b'P', b'N', b'G', b'\r', b'\n', b'\x1a', b'\n', b'\x00', b'\x00', b'\x00',
    b'\r', b'I', b'H', b'D', b'R', b'\x00', b'\x00', b'\x00', b'\x01', b'\x00', b'\x00',
    b'\x00', b'\x01', b'\x08', b'\x06', b'\x00', b'\x00', b'\x00', b'\x1f', b'\x15',
    b'\xc4', b'\x89', b'\x00', b'\x00', b'\x00', b'\n', b'I', b'D', b'A', b'T', b'\x78',
    b'\x9c', b'\x63', b'\x00', b'\x01', b'\x00', b'\x00', b'\x05', b'\x00', b'\x01',
    b'\r', b'\n', b'\x2d', b'\xb4', b'\x00', b'\x00', b'\x00', b'\x00', b'I', b'E',
    b'N', b'D', b'\xae', b'B', b'\x60', b'\x82',
  ])
  let ellipse_pic = "<p:pic><p:nvPicPr><p:cNvPr id=\"2\" name=\"Avatar\"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:embed=\"rImg\"/><a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"635000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"ellipse\"><a:avLst/></a:prstGeom></p:spPr></p:pic>"
  let rounded_pic = "<p:pic><p:nvPicPr><p:cNvPr id=\"3\" name=\"CardImg\"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:embed=\"rImg\"/><a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"roundRect\"><a:avLst><a:gd name=\"adj\" fmla=\"val 10000\"/><a:gd name=\"adj\" fmla=\"val 20000\"/></a:avLst></a:prstGeom></p:spPr></p:pic>"
  let slide = "<p:sld xmlns:p=\"\{@oxml.presentation_ns}\" xmlns:a=\"\{@oxml.drawing_ns}\" xmlns:r=\"\{@oxml.office_relationships_ns}\"><p:cSld><p:spTree>\{ellipse_pic + rounded_pic}</p:spTree></p:cSld></p:sld>"
  let archive = @zip.read_all(source_package([slide], [0]))
  archive.insert(
    "ppt/slides/_rels/slide0.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rImg\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"../media/dot.png\"/></Relationships>",
    ),
  )
  archive.insert("ppt/media/dot.png", png_bytes)
  let layout = layout_presentation(@zip.write(archive))
  assert_eq(layout.unsupported, [])
  assert_eq(layout.model.validate(), [])
  guard layout.model.pages[0].items[0] is Graphic(graphic) else {
    fail("missing graphic")
  }
  let clips = graphic.ops.filter_map(op => {
    match op {
      Clip(segments, _) => Some(segments)
      _ => None
    }
  })
  assert_eq(clips.length(), 2)
  assert_eq(clips[0][0], MoveTo(25.0, 0.0))
  // Last matching adj=20000 on 100x50 => radius 10.0.
  assert_eq(clips[1][0], MoveTo(10.0, 0.0))
  // Non-val adjust formula raises Unsupported in strict mode.
  let bad_formula = "<p:sp><p:nvSpPr><p:cNvPr id=\"4\" name=\"Formula\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"roundRect\"><a:avLst><a:gd name=\"adj\" fmla=\"*/ w 1 4\"/></a:avLst></a:prstGeom><a:solidFill><a:srgbClr val=\"112233\"/></a:solidFill></p:spPr></p:sp>"
  try
    layout_presentation(source_package([source_slide(bad_formula)], [0]))
  catch {
    Unsupported(message) => assert_true(message.contains("adjust formula"))
    error => raise error
  } noraise {
    _ => fail("non-val adjust formula must raise Unsupported in strict mode")
  }
}

///|
test "bentConnector4/5 and curvedConnector4/5 follow ECMA-376 geometry in cxnSp and sp" {
  // 1270000 EMU = 100pt, 1016000 EMU = 80pt
  let shapes = [
    "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"2\" name=\"Bent4\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1016000\"/></a:xfrm><a:prstGeom prst=\"bentConnector4\"><a:avLst><a:gd name=\"adj1\" fmla=\"val 25000\"/><a:gd name=\"adj2\" fmla=\"val 50000\"/></a:avLst></a:prstGeom><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"111111\"/></a:solidFill></a:ln></p:spPr></p:cxnSp>",
    "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"3\" name=\"Bent5\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1016000\"/></a:xfrm><a:prstGeom prst=\"bentConnector5\"><a:avLst><a:gd name=\"adj1\" fmla=\"val 20000\"/><a:gd name=\"adj2\" fmla=\"val 50000\"/><a:gd name=\"adj3\" fmla=\"val 80000\"/></a:avLst></a:prstGeom><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"222222\"/></a:solidFill></a:ln></p:spPr></p:cxnSp>",
    "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"4\" name=\"Curved4\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1016000\"/></a:xfrm><a:prstGeom prst=\"curvedConnector4\"><a:avLst><a:gd name=\"adj1\" fmla=\"val 40000\"/><a:gd name=\"adj2\" fmla=\"val 50000\"/></a:avLst></a:prstGeom><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"333333\"/></a:solidFill></a:ln></p:spPr></p:cxnSp>",
    "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"5\" name=\"Curved5\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1016000\"/></a:xfrm><a:prstGeom prst=\"curvedConnector5\"><a:avLst><a:gd name=\"adj1\" fmla=\"val 20000\"/><a:gd name=\"adj2\" fmla=\"val 50000\"/><a:gd name=\"adj3\" fmla=\"val 80000\"/></a:avLst></a:prstGeom><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"444444\"/></a:solidFill></a:ln></p:spPr></p:cxnSp>",
    "<p:sp><p:nvSpPr><p:cNvPr id=\"6\" name=\"AutoShapeBent4\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1016000\"/></a:xfrm><a:prstGeom prst=\"bentConnector4\"><a:avLst/></a:prstGeom><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"555555\"/></a:solidFill></a:ln></p:spPr></p:sp>",
  ].join("")
  let layout = layout_presentation(source_package([source_slide(shapes)], [0]))
  assert_eq(layout.unsupported, [])
  assert_eq(layout.model.validate(), [])
  guard layout.model.pages[0].items[0] is Graphic(graphic) else {
    fail("missing graphic")
  }
  let paths = graphic.ops.filter_map(op => {
    match op {
      Path(path) => Some(path)
      _ => None
    }
  })
  assert_eq(paths.length(), 5)
  assert_eq(paths[0].segments, [
    MoveTo(0.0, 0.0),
    LineTo(25.0, 0.0),
    LineTo(25.0, 40.0),
    LineTo(100.0, 40.0),
    LineTo(100.0, 80.0),
  ])
  assert_eq(paths[1].segments, [
    MoveTo(0.0, 0.0),
    LineTo(20.0, 0.0),
    LineTo(20.0, 40.0),
    LineTo(80.0, 40.0),
    LineTo(80.0, 80.0),
    LineTo(100.0, 80.0),
  ])
  // curvedConnector4: w=100, h=80, adj1=0.4 (x2=40), adj2=0.5 (y4=40)
  // x1=20, x3=70, x4=55, x5=85; y1=20, y2=10, y3=30, y5=60
  assert_eq(paths[2].segments, [
    MoveTo(0.0, 0.0),
    CurveTo(20.0, 0.0, 40.0, 10.0, 40.0, 20.0),
    CurveTo(40.0, 30.0, 55.0, 40.0, 70.0, 40.0),
    CurveTo(85.0, 40.0, 100.0, 60.0, 100.0, 80.0),
  ])
  // curvedConnector5: w=100, h=80, adj1=0.2 (x3=20), adj2=0.5 (y4=40), adj3=0.8 (x6=80)
  // x1=50, x2=10, x4=35, x5=65, x7=90; y1=20, y2=10, y3=30, y5=60, y6=50, y7=70
  assert_eq(paths[3].segments, [
    MoveTo(0.0, 0.0),
    CurveTo(10.0, 0.0, 20.0, 10.0, 20.0, 20.0),
    CurveTo(20.0, 30.0, 35.0, 40.0, 50.0, 40.0),
    CurveTo(65.0, 40.0, 80.0, 50.0, 80.0, 60.0),
    CurveTo(80.0, 70.0, 90.0, 80.0, 100.0, 80.0),
  ])
  // AutoShape bentConnector4 with default adj1=adj2=0.5
  assert_eq(paths[4].segments, [
    MoveTo(0.0, 0.0),
    LineTo(50.0, 0.0),
    LineTo(50.0, 40.0),
    LineTo(100.0, 40.0),
    LineTo(100.0, 80.0),
  ])
  assert_true(paths[4].fill is None)
}

///|
test "PPTX theme shape fills and outlines respect explicit overrides" {
  let style =
    #|<p:style><a:lnRef idx="1"><a:schemeClr val="accent2"/></a:lnRef>
    #|<a:fillRef idx="1"><a:schemeClr val="accent1"/></a:fillRef></p:style>
  let shapes = source_shape(style, fill="") +
    source_shape(style, id=2, fill="<a:noFill/><a:ln w=\"38100\"/>") +
    source_shape(
      style,
      id=3,
      fill="<a:solidFill><a:srgbClr val=\"123456\"/></a:solidFill><a:ln><a:noFill/></a:ln>",
    ) +
    source_shape(style, id=4, fill="<a:noFill/><a:ln><a:noFill/></a:ln>")
  let layout = layout_presentation(styled_deck(shapes))
  let paths = graphic_ops(layout.model, 0).filter_map(op => {
    match op {
      Path(path) => Some(path)
      _ => None
    }
  })
  guard paths is [inherited, line, fill] else { fail("wrong visible shapes") }
  assert_eq(inherited.fill, Some(Solid(@pagelayout.Color::rgb(236, 72, 153))))
  assert_eq(inherited.stroke, Some(Solid(@pagelayout.Color::rgb(56, 189, 248))))
  assert_eq(inherited.stroke_style.width, Width(2))
  assert_eq(line.fill, None)
  assert_eq(line.stroke, inherited.stroke)
  assert_eq(line.stroke_style.width, Width(3))
  assert_eq(fill.stroke, None)
  assert_eq(fill.fill, Some(Solid(@pagelayout.Color::rgb(18, 52, 86))))
}

///|
test "rightArrow bounds its shaft and scales the head against the short side" {
  let arrow = source_shape(
      "",
      fill="<a:solidFill><a:srgbClr val=\"112233\"/></a:solidFill>",
    )
    .replace(old="prst=\"rect\"", new="prst=\"rightArrow\"")
    .replace(old="cy=\"1270000\"", new="cy=\"635000\"")
  let adjusted = arrow.replace(
    old="<a:avLst/>",
    new="<a:avLst><a:gd name=\"adj1\" fmla=\"val 200000\"/><a:gd name=\"adj2\" fmla=\"val 25000\"/></a:avLst>",
  )
  let layout = layout_presentation(
    source_package([source_slide(arrow), source_slide(adjusted)], [0, 1]),
  )
  assert_true(
    graphic_ops(layout.model, 0).any(op => {
      op
      is Path(
        {
          segments: [
            MoveTo(0, 12.5),
            LineTo(75, 12.5),
            LineTo(75, 0),
            LineTo(100, 25),
            LineTo(75, 50),
            LineTo(75, 37.5),
            LineTo(0, 37.5),
            Close,
          ],
          ..
        },
      )
    }),
  )
  assert_true(
    graphic_ops(layout.model, 1).any(op => {
      op is Path({ segments: [MoveTo(0, 0), LineTo(87.5, 0), ..], .. })
    }),
  )
}
