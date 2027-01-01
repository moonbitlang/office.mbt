///|
fn probe_body(text : String) -> String {
  "<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr sz=\"1200\"><a:latin typeface=\"Probe\"/></a:rPr><a:t>" +
  text +
  "</a:t></a:r></a:p></p:txBody>"
}

///|
fn table_frame(id : Int32) -> String {
  test_frame(id, @oxml.graphic_data_table_uri, "<a:tbl/>")
}

///|
fn test_frame(id : Int32, uri : String, content : String) -> String {
  "<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id=\"\{id}\" name=\"frame\"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr><p:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1270000\"/></p:xfrm><a:graphic><a:graphicData uri=\"\{uri}\">\{content}</a:graphicData></a:graphic></p:graphicFrame>"
}

///|
fn group_of(id : Int32, children : String) -> String {
  "<p:grpSp><p:nvGrpSpPr><p:cNvPr id=\"\{id}\" name=\"group\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1270000\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"1270000\" cy=\"1270000\"/></a:xfrm></p:grpSpPr>" +
  children +
  "</p:grpSp>"
}

///|
fn findings(layout : PresentationLayout) -> Array[String] {
  layout.unsupported.map(finding => finding.to_string())
}

///|
fn graphic_ops(
  model : @pagelayout.PageModel,
  page : Int32,
) -> Array[@pagelayout.GraphicOp] {
  let result = []
  for item in model.pages[page].items {
    if item is Graphic(graphic) {
      result.append(graphic.ops)
    }
  }
  result
}

///|
/// Save and Restore must pair up, also after a shape was dropped mid-draw.
fn balanced(ops : Array[@pagelayout.GraphicOp]) -> Bool {
  let mut depth = 0
  for op in ops {
    match op {
      Save => depth += 1
      Restore => {
        depth -= 1
        if depth < 0 {
          return false
        }
      }
      _ => ()
    }
  }
  depth == 0
}

///|
fn path_fills(ops : Array[@pagelayout.GraphicOp]) -> Array[String] {
  ops.filter_map(op => {
    match op {
      Path({ fill: Some(Solid(color)), .. }) =>
        Some("\{color.r},\{color.g},\{color.b}")
      _ => None
    }
  })
}

///|
test "strict layout still rejects a shape it cannot draw" {
  let bytes = source_package(
    [source_slide(source_shape(probe_body("A")) + table_frame(2))],
    [0],
  )
  try layout_presentation(bytes, fonts=probe_fonts()) catch {
    Unsupported(message) => assert_true(message.contains("unimplemented table"))
    error => raise error
  } noraise {
    _ => fail("strict layout must not drop the table silently")
  }
}

///|
test "skip_unsupported leaves out undrawable shapes and keeps the rest of the slide" {
  let slides = [
    source_slide(source_shape(probe_body("A")) + table_frame(2)),
    // A group whose second child cannot be drawn: the group and its first
    // child stay, and the partial operations of the dropped child are gone.
    source_slide(
      group_of(3, source_shape(probe_body("B"), id=4) + table_frame(5)),
    ),
  ]
  let layout = layout_presentation(
    source_package(slides, [0, 1]),
    fonts=probe_fonts(),
    skip_unsupported=true,
  )
  debug_inspect(
    findings(layout),
    content=(
      #|[
      #|  "slide 1, omitted: unimplemented table in /ppt/slides/slide0.xml, object 2",
      #|  "slide 2, omitted: unimplemented table in /ppt/slides/slide1.xml, object 5",
      #|]
    ),
  )
  debug_inspect(layout.model.pages.length(), content="2")
  debug_inspect(
    text_runs(layout.model, 0).map(run => run.text),
    content=(
      #|["A"]
    ),
  )
  debug_inspect(
    text_runs(layout.model, 1).map(run => run.text),
    content=(
      #|["B"]
    ),
  )
  assert_true(balanced(graphic_ops(layout.model, 0)))
  assert_true(balanced(graphic_ops(layout.model, 1)))
  debug_inspect(layout.model.validate(), content="[]")
}

///|
test "skip_unsupported approximates effects, geometry and gradients instead of dropping text" {
  let glow = source_shape(probe_body("A"), id=1).replace(
    old="</p:spPr>",
    new="<a:effectLst><a:glow rad=\"12700\"><a:srgbClr val=\"FF0000\"/></a:glow></a:effectLst></p:spPr>",
  )
  let rounded = source_shape(probe_body("B"), id=2).replace(
    old="prst=\"rect\"",
    new="prst=\"hexagon\"",
  )
  let gradient = source_shape(
    "",
    id=3,
    fill="<a:gradFill><a:gsLst><a:gs pos=\"0\"><a:srgbClr val=\"112233\"/></a:gs><a:gs pos=\"100000\"><a:srgbClr val=\"FFFFFF\"/></a:gs></a:gsLst><a:path path=\"rect\"/></a:gradFill>",
  )
  let layout = layout_presentation(
    source_package([source_slide(glow + rounded + gradient)], [0]),
    fonts=probe_fonts(),
    skip_unsupported=true,
  )
  debug_inspect(
    findings(layout),
    content=(
      #|[
      #|  "slide 1, approximated: shape effects in /ppt/slides/slide0.xml, object 1",
      #|  "slide 1, approximated: shape geometry in /ppt/slides/slide0.xml, object 2",
      #|  "slide 1, approximated: gradient fill in /ppt/slides/slide0.xml",
      #|]
    ),
  )
  // Both texts survive; the rounded shape has no outline, and the gradient
  // is painted with its first stop.
  debug_inspect(
    text_runs(layout.model, 0).map(run => run.text),
    content=(
      #|["A", "B"]
    ),
  )
  debug_inspect(
    path_fills(graphic_ops(layout.model, 0)),
    content=(
      #|["17,34,51"]
    ),
  )
  assert_true(balanced(graphic_ops(layout.model, 0)))
}

///|
test "strict layout reports nothing as approximated" {
  let layout = layout_presentation(
    source_package([source_slide(source_shape(probe_body("A")))], [0]),
    fonts=probe_fonts(),
  )
  debug_inspect(findings(layout), content="[]")
}

///|
test "a shape dropped mid-draw leaves no paint and no approximations behind" {
  // The fill is painted and the glow approximated before the right-to-left
  // paragraph makes the shape undrawable.
  let shape = source_shape(
    "<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:pPr rtl=\"1\"/><a:r><a:rPr sz=\"1200\"><a:latin typeface=\"Probe\"/></a:rPr><a:t>A</a:t></a:r></a:p></p:txBody>",
    id=7,
    fill="<a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill>",
  ).replace(
    old="</p:spPr>",
    new="<a:effectLst><a:glow rad=\"12700\"><a:srgbClr val=\"FF0000\"/></a:glow></a:effectLst></p:spPr>",
  )
  let layout = layout_presentation(
    source_package([source_slide(shape + source_shape(probe_body("B")))], [0]),
    fonts=probe_fonts(),
    skip_unsupported=true,
  )
  debug_inspect(
    findings(layout),
    content=(
      #|["slide 1, omitted: right-to-left paragraph in /ppt/slides/slide0.xml"]
    ),
  )
  debug_inspect(path_fills(graphic_ops(layout.model, 0)), content="[]")
  debug_inspect(
    text_runs(layout.model, 0).map(run => run.text),
    content=(
      #|["B"]
    ),
  )
  assert_true(balanced(graphic_ops(layout.model, 0)))
}

///|
test "an inherited background is reported once, against its own part" {
  let archive = @zip.read_all(
    source_package([source_slide(""), source_slide("")], [0, 1]),
  )
  let rel_ns = "http://schemas.openxmlformats.org/package/2006/relationships"
  for index in 0..<2 {
    archive.insert(
      "ppt/slides/_rels/slide\{index}.xml.rels",
      @utf8.encode(
        "<Relationships xmlns=\"\{rel_ns}\"><Relationship Id=\"layout\" Type=\"" +
        @opc.rt_slide_layout +
        "\" Target=\"../slideLayouts/layout.xml\"/></Relationships>",
      ),
    )
  }
  archive.insert(
    "ppt/slideLayouts/layout.xml",
    @utf8.encode(
      "<p:sldLayout xmlns:p=\"\{@oxml.presentation_ns}\" xmlns:a=\"\{@oxml.drawing_ns}\"><p:cSld><p:bg><p:bgPr><a:gradFill><a:gsLst><a:gs pos=\"0\"><a:srgbClr val=\"FFFFFF\"><a:alpha val=\"0\"/></a:srgbClr></a:gs><a:gs pos=\"100000\"><a:srgbClr val=\"112233\"/></a:gs></a:gsLst><a:path path=\"shape\"/></a:gradFill></p:bgPr></p:bg><p:spTree/></p:cSld></p:sldLayout>",
    ),
  )
  let layout = layout_presentation(@zip.write(archive), skip_unsupported=true)
  debug_inspect(
    findings(layout),
    content=(
      #|["approximated: gradient fill in /ppt/slideLayouts/layout.xml"]
    ),
  )
  // The transparent first stop is passed over for the visible one.
  debug_inspect(
    path_fills(graphic_ops(layout.model, 0)),
    content=(
      #|["17,34,51"]
    ),
  )
  debug_inspect(
    path_fills(graphic_ops(layout.model, 1)),
    content=(
      #|["17,34,51"]
    ),
  )
}

///|
test "a tab is approximated by a space instead of dropping the text box" {
  let layout = layout_presentation(
    source_package([source_slide(source_shape(probe_body("A\tB")))], [0]),
    fonts=probe_fonts(),
    skip_unsupported=true,
  )
  debug_inspect(
    findings(layout),
    content=(
      #|["slide 1, approximated: text tab stops in /ppt/slides/slide0.xml"]
    ),
  )
  debug_inspect(
    text_runs(layout.model, 0).map(run => run.text),
    content=(
      #|["A B"]
    ),
  )
}

///|
test "unknown geometry without text is left out rather than drawn as a box" {
  let star = source_shape(
    "",
    id=3,
    fill="<a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill>",
  ).replace(old="prst=\"rect\"", new="prst=\"star5\"")
  let layout = layout_presentation(
    source_package([source_slide(star)], [0]),
    skip_unsupported=true,
  )
  debug_inspect(
    findings(layout),
    content=(
      #|["slide 1, omitted: shape geometry in /ppt/slides/slide0.xml, object 3"]
    ),
  )
  debug_inspect(graphic_ops(layout.model, 0).length(), content="0")
}

///|
test "skip_unsupported still raises for missing fonts" {
  let missing_font = source_package(
    [source_slide(source_shape(probe_body("A")))],
    [0],
  )
  try layout_presentation(missing_font, skip_unsupported=true) catch {
    MissingFont(_) => ()
    error => raise error
  } noraise {
    _ => fail("a missing font must not be skipped")
  }
}

///|
test "a shape with invalid source data is left out in skip mode only" {
  let no_position = source_shape(
    probe_body("A"),
    id=6,
    fill="<a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill>",
  ).replace(
    old="<a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1270000\"/></a:xfrm>",
    new="",
  )
  let bytes = source_package(
    [source_slide(no_position + source_shape(probe_body("B")))],
    [0],
  )
  try layout_presentation(bytes, fonts=probe_fonts()) catch {
    InvalidPresentation(_) => ()
    error => raise error
  } noraise {
    _ => fail("strict layout must reject an invalid shape")
  }
  let layout = layout_presentation(
    bytes,
    fonts=probe_fonts(),
    skip_unsupported=true,
  )
  debug_inspect(
    findings(layout),
    content=(
      #|["slide 1, omitted: invalid PPTX: shape 6 has no position in /ppt/slides/slide0.xml"]
    ),
  )
  debug_inspect(
    text_runs(layout.model, 0).map(run => run.text),
    content=(
      #|["B"]
    ),
  )
}

///|
test "findings carry their slide and outcome as data" {
  let layout = layout_presentation(
    source_package([source_slide(table_frame(2))], [0]),
    skip_unsupported=true,
  )
  guard layout.unsupported is [finding] else { fail("expected one finding") }
  assert_eq(finding.slide, Some(1))
  assert_true(finding.outcome == Omitted)
  debug_inspect(
    finding.detail,
    content=(
      #|"unimplemented table in /ppt/slides/slide0.xml, object 2"
    ),
  )
}

///|
test "unknown geometry with an empty text body is left out like bare artwork" {
  let arrow = source_shape(
    "<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:endParaRPr lang=\"en-US\"/></a:p></p:txBody>",
    id=8,
    fill="<a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill>",
  ).replace(old="prst=\"rect\"", new="prst=\"curvedRightArrow\"")
  let layout = layout_presentation(
    source_package([source_slide(arrow)], [0]),
    skip_unsupported=true,
  )
  debug_inspect(
    findings(layout),
    content=(
      #|["slide 1, omitted: shape geometry in /ppt/slides/slide0.xml, object 8"]
    ),
  )
  debug_inspect(graphic_ops(layout.model, 0).length(), content="0")
}

///|
test "skip_unsupported approximates missing individual glyphs and strips unmapped variation selectors" {
  let body =
    #|<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr sz="1600"><a:latin typeface="Carlito"/></a:rPr><a:t>⚡︎✦🚀 OK ✓︎★</a:t></a:r></a:p></p:txBody>
  let bytes = source_package([source_slide(source_shape(body))], [0])
  try layout_presentation(bytes, allow_bundled_fallbacks=true) catch {
    MissingFont(_) => ()
    error => raise error
  } noraise {
    _ =>
      fail(
        "strict mode must still fail on glyphs absent from all bundled fonts",
      )
  }
  let layout = layout_presentation(
    bytes,
    allow_bundled_fallbacks=true,
    skip_unsupported=true,
  )
  assert_eq(layout.model.validate(), [])
  assert_true(balanced(graphic_ops(layout.model, 0)))
  // Unmapped U+FE0E variation selectors are omitted so SVG `x` lists stay
  // aligned and fallback spans (`✓★` in Noto Sans SC) do not split.
  debug_inspect(
    findings(layout),
    content=(
      #|[
      #|  "slide 1, approximated: missing glyph U+26a1 in Carlito in /ppt/slides/slide0.xml",
      #|  "slide 1, approximated: missing glyph U+2726 in Carlito in /ppt/slides/slide0.xml",
      #|  "slide 1, approximated: missing glyph U+1f680 in Carlito in /ppt/slides/slide0.xml",
      #|]
    ),
  )
  let runs = text_runs(layout.model, 0)
  assert_eq(runs.length(), 2)
  assert_eq(runs[0].text, "⚡✦🚀 OK ")
  assert_eq(runs[0].advances_pt[0], 16.0)
  assert_eq(runs[0].advances_pt[1], 16.0)
  assert_eq(runs[0].advances_pt[2], 16.0)
  assert_eq(runs[0].advances_pt[3], 0.0)
  // `✓` + omitted U+FE0E + `★` stays one contiguous Noto Sans SC run.
  assert_eq(runs[1].text, "✓★")
  assert_eq(layout.model.fonts[runs[1].font].family, "Noto Sans SC")
  let svg = @svg.render_page(layout.model, 0, fonts=layout.fonts)
  assert_false(svg.contains("\u{FE0E}"))
  assert_true(svg.contains("✓★"))
}

///|
test "skip_unsupported approximates unmapped bullet glyphs and resolves multi-char bullets" {
  let covered_bullet =
    #|<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:pPr><a:buChar char="•✓"/></a:pPr><a:r><a:rPr sz="1400"><a:latin typeface="Carlito"/></a:rPr><a:t>Done</a:t></a:r></a:p></p:txBody>
  let covered_layout = layout_presentation(
    source_package([source_slide(source_shape(covered_bullet))], [0]),
    allow_bundled_fallbacks=true,
  )
  assert_eq(covered_layout.unsupported, [])
  assert_eq(covered_layout.model.validate(), [])
  let covered_runs = text_runs(covered_layout.model, 0)
  assert_eq(covered_runs.map(run => run.text), ["•", "✓", "Done"])
  let missing_bullet =
    #|<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:pPr><a:buChar char="⚡︎"/></a:pPr><a:r><a:rPr sz="1400"><a:latin typeface="Carlito"/></a:rPr><a:t>Fast</a:t></a:r></a:p></p:txBody>
  let missing_layout = layout_presentation(
    source_package([source_slide(source_shape(missing_bullet))], [0]),
    allow_bundled_fallbacks=true,
    skip_unsupported=true,
  )
  assert_eq(missing_layout.model.validate(), [])
  let missing_runs = text_runs(missing_layout.model, 0)
  assert_eq(missing_runs[0].text, "⚡")
  assert_eq(missing_runs[0].advances_pt, [14.0])
  debug_inspect(
    findings(missing_layout),
    content=(
      #|["slide 1, approximated: missing glyph U+26a1 in Carlito in /ppt/slides/slide0.xml"]
    ),
  )
}

///|
test "skip_unsupported omits invalid custom geometry, missing picture parts, and cleans up rollback findings" {
  let bad_custom = "<p:sp><p:nvSpPr><p:cNvPr id=\"9\" name=\"Bad\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1270000\"/></a:xfrm><a:custGeom><a:pathLst><a:path w=\"100\" h=\"100\"><a:lnTo><a:pt x=\"50\" y=\"50\"/></a:lnTo></a:path></a:pathLst></a:custGeom><a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill></p:spPr></p:sp>"
  // Path 0 has fill="darken" and path 1 has unsupported arcTo: fallback to bbox
  // must not leak a stale shaded-fill finding.
  let arc_with_text = "<p:sp><p:nvSpPr><p:cNvPr id=\"10\" name=\"ArcBox\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1270000\"/></a:xfrm><a:custGeom><a:pathLst><a:path w=\"100\" h=\"100\" fill=\"darken\"><a:moveTo><a:pt x=\"0\" y=\"0\"/></a:moveTo><a:lnTo><a:pt x=\"100\" y=\"0\"/></a:lnTo></a:path><a:path w=\"100\" h=\"100\"><a:moveTo><a:pt x=\"0\" y=\"0\"/></a:moveTo><a:arcTo wR=\"50\" hR=\"50\" stAng=\"0\" swAng=\"5400000\"/></a:path></a:pathLst></a:custGeom><a:solidFill><a:srgbClr val=\"112233\"/></a:solidFill></p:spPr>" +
    probe_body("A") +
    "</p:sp>"
  let missing_pic = "<p:pic><p:nvPicPr><p:cNvPr id=\"11\" name=\"MissingPic\"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:embed=\"rMissing\"/><a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"635000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></p:spPr></p:pic>"
  let archive = @zip.read_all(
    source_package(
      [
        "<p:sld xmlns:p=\"\{@oxml.presentation_ns}\" xmlns:a=\"\{@oxml.drawing_ns}\" xmlns:r=\"\{@oxml.office_relationships_ns}\"><p:cSld><p:spTree>\{bad_custom + arc_with_text + missing_pic}</p:spTree></p:cSld></p:sld>",
      ],
      [0],
    ),
  )
  archive.insert(
    "ppt/slides/_rels/slide0.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rMissing\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"../media/ghost.png\"/></Relationships>",
    ),
  )
  let layout = layout_presentation(
    @zip.write(archive),
    fonts=probe_fonts(),
    skip_unsupported=true,
  )
  assert_eq(layout.model.validate(), [])
  assert_true(balanced(graphic_ops(layout.model, 0)))
  assert_eq(text_runs(layout.model, 0).map(run => run.text), ["A"])
  debug_inspect(
    findings(layout),
    content=(
      #|[
      #|  "slide 1, omitted: invalid PPTX: custom path lineTo without moveTo for object 9 in /ppt/slides/slide0.xml",
      #|  "slide 1, approximated: custom geometry arc in /ppt/slides/slide0.xml, object 10",
      #|  "slide 1, omitted: invalid PPTX: picture part /ppt/media/ghost.png is missing in /ppt/slides/slide0.xml",
      #|]
    ),
  )
}
