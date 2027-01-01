///|
/// Synthetic deck with an optional extra object on the second slide.
fn cli_slide_probe(extra~ : String = "") -> Bytes raise {
  let archive = @zip.Archive::Archive()
  archive.insert(
    "[Content_Types].xml",
    @utf8.encode(
      "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Default Extension=\"png\" ContentType=\"image/png\"/><Override PartName=\"/ppt/presentation.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml\"/><Override PartName=\"/ppt/slides/slide1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slide+xml\"/><Override PartName=\"/ppt/slides/slide2.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slide+xml\"/></Types>",
    ),
  )
  archive.insert(
    "_rels/.rels",
    @utf8.encode(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"main\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"ppt/presentation.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "ppt/presentation.xml",
    @utf8.encode(
      "<p:presentation xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><p:sldIdLst><p:sldId id=\"256\" r:id=\"first\"/><p:sldId id=\"257\" r:id=\"second\"/></p:sldIdLst><p:sldSz cx=\"9144000\" cy=\"5143500\"/></p:presentation>",
    ),
  )
  archive.insert(
    "ppt/_rels/presentation.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"first\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide\" Target=\"slides/slide1.xml\"/><Relationship Id=\"second\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide\" Target=\"slides/slide2.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "ppt/slides/slide1.xml",
    @utf8.encode(
      "<p:sld xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val=\"142F55\"/></a:solidFill></p:bgPr></p:bg><p:spTree><p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr><p:sp><p:nvSpPr><p:cNvPr id=\"2\" name=\"Text 2\"/><p:cNvSpPr txBox=\"1\"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"571500\" y=\"571500\"/><a:ext cx=\"7874000\" cy=\"889000\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom><a:noFill/><a:ln><a:noFill/></a:ln></p:spPr><p:txBody><a:bodyPr lIns=\"0\" rIns=\"0\" tIns=\"0\" bIns=\"0\"/><a:lstStyle/><a:p><a:r><a:rPr lang=\"en-US\" sz=\"3600\"><a:solidFill><a:srgbClr val=\"FFFFFF\"/></a:solidFill><a:latin typeface=\"Arial\"/></a:rPr><a:t>PPTX preview</a:t></a:r></a:p></p:txBody></p:sp><p:sp><p:nvSpPr><p:cNvPr id=\"3\" name=\"Text 3\"/><p:cNvSpPr txBox=\"1\"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"571500\" y=\"1714500\"/><a:ext cx=\"7747000\" cy=\"762000\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom><a:noFill/><a:ln><a:noFill/></a:ln></p:spPr><p:txBody><a:bodyPr lIns=\"0\" rIns=\"0\" tIns=\"0\" bIns=\"0\"/><a:lstStyle/><a:p><a:r><a:rPr lang=\"en-US\" sz=\"2000\"><a:solidFill><a:srgbClr val=\"FFFFFF\"/></a:solidFill><a:latin typeface=\"Arial\"/></a:rPr><a:t>Read-only slides. Selectable text.</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:sld>",
    ),
  )
  archive.insert(
    "ppt/slides/slide2.xml",
    @utf8.encode(
      "<p:sld xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val=\"F1F5F9\"/></a:solidFill></p:bgPr></p:bg><p:spTree><p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr><p:sp><p:nvSpPr><p:cNvPr id=\"2\" name=\"Text 2\"/><p:cNvSpPr txBox=\"1\"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"571500\" y=\"571500\"/><a:ext cx=\"7874000\" cy=\"889000\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom><a:noFill/><a:ln><a:noFill/></a:ln></p:spPr><p:txBody><a:bodyPr lIns=\"0\" rIns=\"0\" tIns=\"0\" bIns=\"0\"/><a:lstStyle/><a:p><a:r><a:rPr lang=\"en-US\" sz=\"3200\"><a:solidFill><a:srgbClr val=\"142F55\"/></a:solidFill><a:latin typeface=\"Arial\"/></a:rPr><a:t>Second slide 中文</a:t></a:r></a:p></p:txBody></p:sp><p:sp><p:nvSpPr><p:cNvPr id=\"3\" name=\"Text 3\"/><p:cNvSpPr txBox=\"1\"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"571500\" y=\"1651000\"/><a:ext cx=\"7747000\" cy=\"762000\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom><a:noFill/><a:ln><a:noFill/></a:ln></p:spPr><p:txBody><a:bodyPr lIns=\"0\" rIns=\"0\" tIns=\"0\" bIns=\"0\"/><a:lstStyle/><a:p><a:r><a:rPr lang=\"en-US\" sz=\"2000\"><a:solidFill><a:srgbClr val=\"142F55\"/></a:solidFill><a:latin typeface=\"Arial\"/></a:rPr><a:t>Search, zoom and page navigation</a:t></a:r></a:p></p:txBody></p:sp>" +
      extra +
      "</p:spTree></p:cSld></p:sld>",
    ),
  )
  @zip.write(archive)
}

///|
async test "PPTX preview embeds offline fonts and reports all slides without worksheet caps" {
  @async.with_task_group() <| group => {
    let directory = @afs.tmpdir(prefix="office-pptx-preview-")
    group.add_defer() <| () => {
      @async.protect_from_cancel(() => @afs.remove(directory, recursive=true))
    }
    let bytes = cli_slide_probe()
    let path = write_probe_package(directory, "slides.pptx", bytes)
    let source = read_office_package(path, presentation_render=true)
    let matches = preview_command().parse(argv=[
      path,
      "--output",
      directory + "/slides.html",
    ])
    let (html, stats) = office_preview_render_pptx(source, matches)
    assert_eq(stats.slides_rendered, Some(2))
    assert_true(html.contains("PPTX preview"))
    assert_true(html.contains("Second slide"))
    assert_true(html.contains("中文"))
    assert_true(html.contains("data:font/otf;base64,"))
    // Both slides use Arial. Only slide 2 introduces the CJK fallback.
    assert_eq(html.split("@font-face{font-family:'Liberation Sans'").count(), 2)
    assert_eq(html.split("@font-face{font-family:'Noto Sans SC'").count(), 2)
    assert_eq(@afs.read_binary(path), bytes)
    let report = office_preview_report(source, "out.html", html.length(), stats)
    assert_true(
      report
      is { "slides_rendered": Number(2, ..), "format": String("pptx"), .. },
    )
    guard report is { "truncation": Object(limits), .. } else {
      fail("missing preview limits")
    }
    assert_false(limits.contains("max_rows"))
    assert_false(limits.contains("max_cols"))
    assert_false(stats.warnings.is_empty())
    guard @lib.find_capability_command("preview") is Some(capability) else {
      fail("missing preview capability")
    }
    guard report is Object(fields) else {
      fail("preview report is not an object")
    }
    for field, _ in fields {
      assert_true(capability.outputs.any(output => output.name == field))
    }
  }
}

///|
async test "a Word package renamed to PPTX is rejected before producing slides" {
  @async.with_task_group() <| group => {
    let directory = @afs.tmpdir(prefix="office-pptx-wrong-format-")
    group.add_defer() <| () => {
      @async.protect_from_cancel(() => @afs.remove(directory, recursive=true))
    }
    let bytes = @afs.read_binary(
      "../docx2html/tests/cram/fixtures/single-paragraph.docx",
    )
    let path = write_probe_package(directory, "wrong.pptx", bytes)
    let source = read_office_package(path, presentation_render=true)
    let matches = preview_command().parse(argv=[
      path,
      "--output",
      directory + "/wrong.html",
    ])
    try office_preview_render_pptx(source, matches) catch {
      CliFailure(error) => assert_eq(error.code, "office.pptx.render_failed")
      error => raise error
    } noraise {
      _ => fail("renamed DOCX was rendered as a presentation")
    }
    assert_eq(@afs.read_binary(path), bytes)
  }
}

///|
test "PPTX offline font retains all CJK outlines shared by regular, bold and italic" {
  let model = @pagelayout.PageModel::new()
  let family = "Noto Sans SC"
  for
    (text, bold, italic) in [
      ("中", false, false),
      ("語", true, false),
      ("測", false, true),
    ] {
    let font = model.add_font({ family, bold, italic, })
    model.pages.push({
      width_pt: 100,
      height_pt: 100,
      items: [
        Text({
          font,
          text,
          size_pt: 12,
          advances_pt: [12],
          x_pt: 10,
          baseline_pt: 22,
          color: @pagelayout.black,
        }),
      ],
    })
  }
  let catalog = pptx_offline_fonts(model, @layout_fonts.FontRegistry::new())
  let expected = @fontoutlines.browser_sfnt(family, codepoints=[
    '中'.to_int(),
    '語'.to_int(),
    '測'.to_int(),
  ])
  assert_true(expected is Some(_))
  for font in model.fonts {
    guard catalog.registered_face(family, bold=font.bold, italic=font.italic)
      is Some(face) else {
      fail("missing embedded CJK face")
    }
    assert_true(face.sfnt == expected)
  }
}

///|
test "a Klee fallback subset keeps the browser x-height reference in CJK-only text" {
  let model = @pagelayout.PageModel::new()
  let font = model.add_font({ family: "Klee", bold: false, italic: false, })
  model.pages.push({
    width_pt: 100,
    height_pt: 100,
    items: [
      Text({
        font,
        text: "中",
        size_pt: 12,
        advances_pt: [12],
        x_pt: 10,
        baseline_pt: 22,
        color: @pagelayout.black,
      }),
    ],
  })
  let catalog = pptx_offline_fonts(model, @layout_fonts.FontRegistry::new())
  let face = catalog.registered_face("Noto Sans SC").unwrap()
  let expected = @fontoutlines.browser_sfnt("Noto Sans SC", codepoints=[
    '中'.to_int(),
    'x'.to_int(),
  ])
  assert_true(expected is Some(_) && face.sfnt == expected)
}

///|
fn cli_chart_frame(relationship : String) -> String {
  let frame =
    $|<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="9" name="Chart"/>
    $|<p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr><p:xfrm>
    $|<a:off x="0" y="0"/><a:ext cx="1270000" cy="1270000"/></p:xfrm>
    $|<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/chart">
    $|<c:chart xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart" r:id="\{relationship}"/>
    $|</a:graphicData></a:graphic></p:graphicFrame>
  frame
}

///|
async test "PPTX preview reports a completed chart separately from placeholders" {
  let archive = @zip.read_all(cli_slide_probe(extra=cli_chart_frame("rChart")))
  let rels =
    #|<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
    #|<Relationship Id="rChart" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/chart" Target="../charts/chart.xml"/>
    #|</Relationships>
  let chart =
    #|<c:chartSpace xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart">
    #|<c:chart><c:plotArea><c:pieChart><c:ser><c:idx val="0"/><c:order val="0"/>
    #|<c:val><c:numLit><c:ptCount val="2"/><c:pt idx="0"><c:v>2</c:v></c:pt>
    #|<c:pt idx="1"><c:v>3</c:v></c:pt></c:numLit></c:val>
    #|</c:ser></c:pieChart></c:plotArea></c:chart></c:chartSpace>
  archive.insert("ppt/slides/_rels/slide2.xml.rels", @utf8.encode(rels))
  archive.insert("ppt/charts/chart.xml", @utf8.encode(chart))
  @async.with_task_group() <| group => {
    let directory = @afs.tmpdir(prefix="office-pptx-chart-")
    group.add_defer() <| () => {
      @async.protect_from_cancel(() => @afs.remove(directory, recursive=true))
    }
    let path = write_probe_package(directory, "chart.pptx", @zip.write(archive))
    let source = read_office_package(path, presentation_render=true)
    let matches = preview_command().parse(argv=[
      path,
      "--output",
      directory + "/chart.html",
    ])
    let (_, stats) = office_preview_render_pptx(source, matches)
    assert_eq(stats.charts_rendered, 1)
    assert_eq(stats.charts_placeholder, 0)
  }
}

///|
async test "PPTX HTML counts placeholders and omitted pictures while PDF and SVG layout stays strict" {
  let extra = cli_chart_frame("missing") +
    (
      #|<p:pic><p:nvPicPr><p:cNvPr id="10" name="Missing"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr>
      #|<p:blipFill><a:blip r:embed="rPic"/><a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr/></p:pic>
    )
  @async.with_task_group() <| group => {
    let directory = @afs.tmpdir(prefix="office-pptx-frames-")
    group.add_defer() <| () => {
      @async.protect_from_cancel(() => @afs.remove(directory, recursive=true))
    }
    let path = write_probe_package(
      directory,
      "frames.pptx",
      cli_slide_probe(extra~),
    )
    let source = read_office_package(path, presentation_render=true)
    let matches = preview_command().parse(argv=[
      path,
      "--output",
      directory + "/frames.html",
    ])
    let (html, stats) = office_preview_render_pptx(source, matches)
    assert_eq(stats.charts_placeholder, 1)
    assert_eq(stats.charts_rendered, 0)
    assert_eq(stats.images_omitted, 1)
    assert_eq(stats.slides_rendered, Some(2))
    assert_true(html.contains(">Chart</text>"))
    assert_true(html.contains("placeholder for chart"))
    assert_true(stats.warnings.any(w => w.contains("picture has no position")))
    try office_pptx_layout(source, matches) catch {
      CliFailure(error) => assert_eq(error.code, "office.pptx.render_failed")
      error => raise error
    } noraise {
      _ => fail("strict export must not draw a chart placeholder")
    }
  }
}
