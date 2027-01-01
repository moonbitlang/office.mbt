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
test "chart preview shows only cached labels and distinguishes it from strict rendering" {
  let bytes = chart_deck()
  try layout_presentation(bytes) catch {
    Unsupported(detail) => assert_true(detail.contains("unimplemented chart"))
    error => raise error
  } noraise {
    _ => fail("strict rendering must not claim to have drawn a chart")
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
fn diagram_deck(cache_owner : String?) -> Bytes raise {
  let ids =
    $|<d:relIds xmlns:d="\{@oxml.diagram_ns}" xmlns:r="\{@oxml.office_relationships_ns}" r:dm="rData"/>
  let frame = test_frame(4, @oxml.graphic_data_diagram_uri, ids)
  let archive = @zip.read_all(source_package([source_slide(frame)], [0]))
  let link =
    $|<Relationship Id="rCache" Type="\{@opc.rt_diagram_drawing}" Target="../diagrams/drawing.xml"/>
  let data_link =
    $|<Relationship Id="rData" Type="\{@opc.rt_diagram_data}" Target="../diagrams/data.xml"/>
  archive.insert(
    "ppt/slides/_rels/slide0.xml.rels",
    preview_rels(
      data_link + (if cache_owner == Some("slide") { link } else { "" }),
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
