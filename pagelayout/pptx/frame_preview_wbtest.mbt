///|
fn preview_rels(body : String) -> Bytes {
  @utf8.encode(
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    body +
    "</Relationships>",
  )
}

///|
fn chart_deck(external~ : Bool = false) -> Bytes raise {
  let chart =
    $|<c:chart xmlns:c="\{@oxml.chart_ns}" xmlns:r="\{@oxml.office_relationships_ns}" r:id="rChart"/>
  let frame = test_frame(3, @oxml.graphic_data_chart_uri, chart)
  let archive = @zip.read_all(source_package([source_slide(frame)], [0]))
  let target = if external {
    "TargetMode=\"External\" Target=\"https://example.invalid/chart.xml\""
  } else {
    "Target=\"../charts/chart.xml\""
  }
  archive.insert(
    "ppt/slides/_rels/slide0.xml.rels",
    preview_rels(
      "<Relationship Id=\"rChart\" Type=\"\{@opc.rt_chart}\" \{target}/>",
    ),
  )
  let data =
    $|<c:chartSpace xmlns:c="\{@oxml.chart_ns}" xmlns:a="\{@oxml.drawing_ns}">
    $|<c:chart><c:title><c:tx><c:rich><a:p><a:r><a:t>Revenue</a:t></a:r></a:p></c:rich></c:tx></c:title>
    $|<c:plotArea><c:barChart><c:ser><c:tx><c:strRef><c:f>Sheet1!B1</c:f>
    $|<c:strCache><c:pt idx="0"><c:v>Q4</c:v></c:pt></c:strCache></c:strRef></c:tx>
    $|<c:val><c:numLit><c:pt idx="0"><c:v>123</c:v></c:pt></c:numLit></c:val></c:ser></c:barChart>
    $|</c:plotArea></c:chart></c:chartSpace>
  archive.insert("ppt/charts/chart.xml", @utf8.encode(data))
  @zip.write(archive)
}

///|
test "a chart missing its axes keeps only cached labels in preview" {
  let bytes = chart_deck()
  try layout_presentation(bytes) catch {
    Unsupported(detail) => assert_true(detail.contains("unimplemented chart"))
    error => raise error
  } noraise {
    _ => fail("strict rendering accepted incomplete chart data")
  }
  let layout = layout_presentation(bytes, skip_unsupported=true)
  debug_inspect(
    findings(layout),
    content=(
      #|["slide 1, approximated: placeholder for chart in /ppt/slides/slide0.xml, object 3"]
    ),
  )
  assert_true(balanced(graphic_ops(layout.model, 0)))
  assert_true(layout.model.validate().is_empty())
  assert_eq(text_runs(layout.model, 0).map(run => run.text), [
    "Bar chart", "Revenue", "Q4",
  ])
  let external = layout_presentation(
    chart_deck(external=true),
    skip_unsupported=true,
  )
  assert_eq(text_runs(external.model, 0).map(run => run.text), ["Chart"])
}

///|
fn diagram_deck(cache_owner : String?, colors? : String) -> Bytes raise {
  let ids =
    $|<d:relIds xmlns:d="\{@oxml.diagram_ns}" xmlns:r="\{@oxml.office_relationships_ns}" r:dm="rData"\{if colors is Some(_) { " r:cs=\"rColors\"" } else { "" }}/>
  let frame = test_frame(4, @oxml.graphic_data_diagram_uri, ids)
  let archive = @zip.read_all(source_package([source_slide(frame)], [0]))
  let link =
    $|<Relationship Id="rCache" Type="\{@opc.rt_diagram_drawing}" Target="../diagrams/drawing.xml"/>
  let data_link =
    $|<Relationship Id="rData" Type="\{@opc.rt_diagram_data}" Target="../diagrams/data.xml"/>
  let color_link = match colors {
    Some(xml) => {
      archive.insert("ppt/diagrams/colors.xml", @utf8.encode(xml))
      let link =
        $|<Relationship Id="rColors" Type="\{@opc.rt_diagram_colors}" Target="../diagrams/colors.xml"/>
      link
    }
    None => ""
  }
  archive.insert(
    "ppt/slides/_rels/slide0.xml.rels",
    preview_rels(
      data_link +
      color_link +
      (if cache_owner == Some("slide") { link } else { "" }),
    ),
  )
  if cache_owner == Some("data") {
    archive.insert("ppt/diagrams/_rels/data.xml.rels", preview_rels(link))
  }
  let data =
    $|<d:dataModel xmlns:d="\{@oxml.diagram_ns}" xmlns:a="\{@oxml.drawing_ns}" xmlns:dsp="\{@oxml.diagram_drawing_ns}">
    $|<d:ptLst><d:pt><d:t><a:p><a:r><a:t>Root</a:t></a:r></a:p></d:t></d:pt></d:ptLst>
    $|<d:extLst><a:ext><dsp:dataModelExt relId="rCache"/></a:ext></d:extLst></d:dataModel>
  archive.insert("ppt/diagrams/data.xml", @utf8.encode(data))
  let box = source_shape(
    "",
    fill="<a:solidFill><a:srgbClr val=\"123456\"/></a:solidFill>",
  )
  let drawing =
    $|<p:drawing xmlns:p="\{@oxml.diagram_drawing_ns}" xmlns:a="\{@oxml.drawing_ns}">
    $|<p:spTree>\{box}</p:spTree></p:drawing>
  archive.insert("ppt/diagrams/drawing.xml", @utf8.encode(drawing))
  @zip.write(archive)
}

///|
test "SmartArt uses only the linked cache on the data part or slide, with a text fallback" {
  for owner in ["data", "slide"] {
    let layout = layout_presentation(
      diagram_deck(Some(owner)),
      skip_unsupported=true,
    )
    let ops = graphic_ops(layout.model, 0)
    assert_true(balanced(ops))
    assert_eq(path_fills(ops), ["18,52,86"])
    assert_true(text_runs(layout.model, 0).is_empty())
    assert_true(
      layout.unsupported is [{ outcome: Approximated, detail, .. }] &&
      detail.contains("cached drawing"),
    )
  }
  let bytes = diagram_deck(None)
  let layout = layout_presentation(bytes, skip_unsupported=true)
  assert_eq(text_runs(layout.model, 0).map(run => run.text), [
    "SmartArt", "Root",
  ])
  assert_true(balanced(graphic_ops(layout.model, 0)))
  try layout_presentation(bytes) catch {
    Unsupported(detail) => assert_true(detail.contains("SmartArt"))
    error => raise error
  } noraise {
    _ => fail("strict rendering must not substitute a SmartArt placeholder")
  }
}

///|
fn org_deck(
  bad~ : Bool = false,
  colors? : String,
  line~ : String = "",
) -> Bytes raise {
  let archive = @zip.read_all(diagram_deck(None, colors?))
  let parent = if bad { "child" } else { "root" }
  let data =
    $|<d:dataModel xmlns:d="\{@oxml.diagram_ns}" xmlns:a="\{@oxml.drawing_ns}"><d:ptLst>
    $|<d:pt type="doc" modelId="doc"><d:prSet loTypeId="urn:example/layout/orgChart1"/></d:pt>
    $|<d:pt modelId="child"><d:spPr><a:solidFill><a:srgbClr val="00AABB"/></a:solidFill></d:spPr>
    $|<d:t><a:p><a:r><a:rPr>\{line}</a:rPr><a:t>Staff</a:t></a:r></a:p></d:t></d:pt>
    $|<d:pt modelId="root"><d:t><a:p><a:r><a:t>CEO</a:t></a:r></a:p></d:t></d:pt>
    $|</d:ptLst><d:cxnLst><d:cxn srcId="doc" destId="root" type="parOf"/>
    $|<d:cxn srcId="\{parent}" destId="child" type="parOf"/></d:cxnLst></d:dataModel>
  assert_true(archive.replace("ppt/diagrams/data.xml", @utf8.encode(data)))
  @zip.write(archive)
}

///|
test "organisation nodes follow their parent edges even when a child occurs first" {
  let layout = layout_presentation(org_deck(), allow_bundled_fallbacks=true)
  let ops = graphic_ops(layout.model, 0)
  assert_true(balanced(ops))
  assert_true(layout.unsupported.is_empty())
  let runs = text_runs(layout.model, 0)
  assert_true(runs.map(r => r.text).contains("CEO"))
  assert_true(runs.map(r => r.text).contains("Staff"))
  assert_true(
    runs.iter().all(r => r.color.to_hex() == "#ffffff" && r.size_pt > 10),
  )
  assert_true(path_fills(ops).contains("0,170,187"))
  assert_true(
    ops.any(op => {
      op
      is Path(
        {
          segments: [
            MoveTo(x, y),
            LineTo(u, v),
            MoveTo(_, _),
            LineTo(_, _),
            LineTo(a, b),
          ],
          ..
        },
      ) &&
      x == u &&
      x == a &&
      y < v &&
      v < b
    }),
  )
  let broken = layout_presentation(org_deck(bad=true), skip_unsupported=true)
  assert_true(
    broken.unsupported is [{ detail, .. }] && detail.contains("placeholder"),
  )
  assert_false(path_fills(graphic_ops(broken.model, 0)).contains("0,170,187"))
}

///|
test "organisation charts inherit separate node and text outlines by level" {
  let colors =
    $|<d:colorsDef xmlns:d="\{@oxml.diagram_ns}" xmlns:a="\{@oxml.drawing_ns}">
    $|<d:styleLbl name="node0"><d:linClrLst><a:srgbClr val="123456"/></d:linClrLst>
    $|<d:txLinClrLst><a:srgbClr val="778899"/></d:txLinClrLst></d:styleLbl>
    $|<d:styleLbl name="node1"><d:txFillClrLst><a:srgbClr val="DDEEFF"/></d:txFillClrLst>
    $|<d:txLinClrLst><a:srgbClr val="ABCDEF"/></d:txLinClrLst></d:styleLbl></d:colorsDef>
  let layout = layout_presentation(
    org_deck(colors~, line="<a:ln w=\"25400\"/>"),
    allow_bundled_fallbacks=true,
  )
  let ops = graphic_ops(layout.model, 0)
  assert_true(
    ops.any(op => {
      op is Path({ stroke: Some(Solid({ r: 18, g: 52, b: 86, })), .. })
    }),
  )
  assert_true(
    ops.any(op => {
      op
      is PaintedText(
        { text: "CEO", .. },
        {
          stroke: Some({ r: 119, g: 136, b: 153, }),
          stroke_style: { width: Width(1.0), .. },
          ..
        },
      )
    }),
  )
  assert_true(
    ops.any(op => {
      op
      is PaintedText(
        { text: "Staff", color: { r: 221, g: 238, b: 255, }, .. },
        {
          stroke: Some({ r: 171, g: 205, b: 239, }),
          stroke_style: { width: Width(2.0), .. },
          ..
        },
      )
    }),
  )
  let plain = layout_presentation(
    org_deck(colors~, line="<a:ln><a:noFill/></a:ln>"),
    allow_bundled_fallbacks=true,
  )
  assert_true(text_runs(plain.model, 0).any(r => r.text == "Staff"))
}

///|
test "a strict SmartArt cache cannot silently drop a data label" {
  try layout_presentation(diagram_deck(Some("data"))) catch {
    Unsupported(detail) => assert_true(detail.contains("SmartArt"))
    error => raise error
  } noraise {
    _ => fail("the shape-only cache omitted Root")
  }
  let archive = @zip.read_all(diagram_deck(Some("slide")))
  let part = "ppt/diagrams/data.xml"
  let text = @utf8.decode(archive.get(part).unwrap()).replace(
    old="Root",
    new="",
  )
  assert_true(archive.replace(part, @utf8.encode(text)))
  let layout = layout_presentation(@zip.write(archive))
  assert_eq(path_fills(graphic_ops(layout.model, 0)), ["18,52,86"])
}

///|
test "cached SmartArt bodies match entire labels and preserve their multiplicity" {
  fn xml(content : String) -> @xml.XmlElement raise {
    parse_root(
      @utf8.encode("<root xmlns:a=\"\{@oxml.drawing_ns}\">\{content}</root>").to_fixedarray(),
    )
  }
  let point = "<pt><t><a:p><a:r><a:t>Dev</a:t></a:r></a:p></t></pt>"
  let body = "<txBody><a:p><a:r><a:t>D</a:t></a:r><a:r><a:t>ev</a:t></a:r></a:p></txBody>"
  assert_true(cache_has_labels(xml(point), xml(body)))
  assert_false(cache_has_labels(xml(point + point), xml(body)))
  assert_true(cache_has_labels(xml(point + point), xml(body + body)))
  assert_false(
    cache_has_labels(xml(point), xml(body.replace(old="ev", new="evelopment"))),
  )
}
