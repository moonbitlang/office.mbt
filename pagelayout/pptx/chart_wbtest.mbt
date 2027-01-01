///|
fn chart_points(tag : String, values : Array[Int32]) -> String {
  let points = values
    .mapi((i, v) => "<c:pt idx=\"\{i}\"><c:v>\{v}</c:v></c:pt>")
    .join("")
  "<c:\{tag}><c:numLit><c:ptCount val=\"\{values.length()}\"/>\{points}</c:numLit></c:\{tag}>"
}

///|
fn chart_sample(
  tag : String,
  options : String,
  axis~ : Int32 = 1,
  offset~ : Int32 = 0,
  count~ : Int32 = 1,
  label~ : Bool = false,
) -> String {
  let data = StringBuilder()
  for i in 0..<count {
    let k = i + offset
    let v = if tag == "stockChart" {
      [[3, 5, 7], [1, 2, 3], [2, 4, 5]][i]
    } else {
      [1, 2, 3]
    }
    data.write_string(
      "<c:ser><c:idx val=\"\{k}\"/><c:order val=\"\{k}\"/><c:tx><c:v>Series\{k}</c:v></c:tx>",
    )
    if tag is ("scatterChart" | "bubbleChart") {
      data.write_string(chart_points("xVal", [1, 3, 4]))
      data.write_string(chart_points("yVal", v))
      if tag == "bubbleChart" {
        data.write_string(chart_points("bubbleSize", [1, 4, 9]))
      }
    } else {
      let categories =
        #|<c:cat><c:strRef><c:f>Sheet1!A1:A3</c:f><c:strCache><c:ptCount val="3"/>
        #|<c:pt idx="2"><c:v>Mar</c:v></c:pt><c:pt idx="0"><c:v>Jan</c:v></c:pt>
        #|<c:pt idx="1"><c:v>Feb</c:v></c:pt></c:strCache></c:strRef></c:cat>
      data.write_string(categories)
      data.write_string(chart_points("val", v))
    }
    data.write_string("</c:ser>")
  }
  if label {
    data.write_string("<c:dLbls><c:showVal val=\"1\"/></c:dLbls>")
  }
  if !(tag is ("pieChart" | "ofPieChart" | "doughnutChart")) {
    data.write_string("<c:axId val=\"\{axis}\"/><c:axId val=\"\{axis+1}\"/>")
    if tag == "bar3DChart" {
      data.write_string("<c:axId val=\"3\"/>")
    }
  }
  "<c:\{tag}>\{options}\{data.to_string()}</c:\{tag}>"
}

///|
fn sample_chart_axes(
  axis~ : Int32 = 1,
  xy~ : Bool = false,
  side~ : String = "l",
  scaling~ : String = "",
) -> String {
  let category = if xy { "valAx" } else { "catAx" }
  let axes =
    $|<c:\{category}><c:axId val="\{axis}"/><c:scaling/><c:axPos val="b"/><c:crossAx val="\{axis+1}"/></c:\{category}>
    $|<c:valAx><c:axId val="\{axis+1}"/><c:scaling>\{scaling}</c:scaling><c:axPos val="\{side}"/><c:crossAx val="\{axis}"/></c:valAx>
  axes
}

///|
fn sample_chart_deck(plot_area : String, view~ : String = "") -> Bytes raise {
  let archive = @zip.read_all(chart_deck())
  let data =
    $|<c:chartSpace xmlns:c="\{@oxml.chart_ns}" xmlns:a="\{@oxml.drawing_ns}">
    $|<c:chart>\{view}<c:plotArea>\{plot_area}</c:plotArea></c:chart></c:chartSpace>
  assert_true(archive.replace("ppt/charts/chart.xml", @utf8.encode(data)))
  @zip.write(archive)
}

///|
fn chart_ops(
  area : String,
  view~ : String = "",
) -> Array[@pagelayout.GraphicOp] raise {
  let bytes = sample_chart_deck(area, view~)
  let layout = layout_presentation(bytes, allow_bundled_fallbacks=true)
  assert_eq(layout.charts_rendered, 1)
  assert_eq(layout.chart_placeholders, 0)
  assert_true(layout.unsupported.is_empty())
  let ops = graphic_ops(layout.model, 0)
  assert_true(balanced(ops))
  assert_true(ops.iter().any(op => op is Path(_)))
  ops
}

///|
test "ordered caches and bar gaps preserve categories, value ratios and independent series" {
  let plot = chart_sample(
    "barChart",
    "<c:barDir val=\"col\"/><c:grouping val=\"clustered\"/>",
    count=2,
  )
  let ops = chart_ops(plot + sample_chart_axes())
  let names = ops.filter_map(op => {
    match op {
      Text(run) if run.text is ("Jan" | "Feb" | "Mar") => Some(run.text)
      _ => None
    }
  })
  assert_eq(names, ["Jan", "Feb", "Mar"])
  let bars = ops.filter_map(op => {
    match op {
      Path({ segments: [Rectangle(x, _, w, h)], fill: Some(Solid(ink)), .. }) =>
        Some((x, w, h, ink.to_hex()))
      _ => None
    }
  })
  assert_eq(bars.length(), 6)
  let (x, w, h, color) = bars[0]
  assert_eq((color, bars[3].3), ("#5b9bd5", "#ed7d31"))
  assert_true((bars[1].0 - x - w * 3.5).abs() < 1.0e-6)
  assert_true((bars[3].0 - x - w).abs() < 1.0e-6)
  assert_true((bars[2].2 - h * 3).abs() < 1.0e-6)
}

///|
test "area, radar, line, stock, scatter and bubble charts draw their cached data" {
  for
    (tag, opts) in [
      ("areaChart", "<c:grouping val=\"standard\"/>"),
      ("lineChart", "<c:grouping val=\"standard\"/>"),
      ("radarChart", "<c:radarStyle val=\"marker\"/>"),
      ("stockChart", ""),
      ("scatterChart", "<c:scatterStyle val=\"lineMarker\"/>"),
      ("bubbleChart", ""),
    ] {
    let xy = tag is ("bubbleChart" | "scatterChart")
    let plot = chart_sample(
      tag,
      opts,
      count=if tag == "stockChart" { 3 } else { 1 },
    )
    let ops = chart_ops(plot + sample_chart_axes(xy~))
    let colors = path_fills(ops)
    assert_true(colors.contains("91,155,213"), msg=tag)
    if tag == "bubbleChart" {
      let radii = ops.filter_map(op => {
        match op {
          Path(
            {
              segments: [MoveTo(x, _), CurveTo(_, _, _, _, _, _), ..],
              fill: Some(_),
              ..
            },
          ) => Some(x)
          _ => None
        }
      })
      assert_eq(radii.length(), 3)
      assert_true(radii[0] > 0 && (radii[2] / radii[0] - 3).abs() < 1.0e-6)
    }
  }
}

///|
test "pie sectors, ring holes and grouped slices preserve their geometry" {
  for
    (tag, opts) in [
      ("pieChart", ""),
      ("doughnutChart", ""),
      ("ofPieChart", "<c:ofPieType val=\"pie\"/>"),
    ] {
    let ops = chart_ops(chart_sample(tag, opts))
    let sectors = ops.filter_map(op => {
      match op {
        Path({ fill: Some(_), segments, .. }) => Some(segments)
        _ => None
      }
    })
    assert_eq(sectors.length(), if tag == "ofPieChart" { 4 } else { 3 })
    assert_true(sectors.iter().all(s => s.last() is Some(Close)))
    let count = sectors[0].filter(s => s is CurveTo(_, _, _, _, _, _)).length()
    assert_eq(count, if tag == "doughnutChart" { 2 } else { 1 })
  }
}

///|
test "3D chart projects the front and two shaded planes using its authored view" {
  let plot = chart_sample(
    "bar3DChart", "<c:barDir val=\"col\"/><c:grouping val=\"clustered\"/>",
  )
  let area = plot +
    sample_chart_axes() +
    "<c:serAx><c:axId val=\"3\"/><c:scaling/><c:axPos val=\"b\"/><c:crossAx val=\"2\"/></c:serAx>"
  fn front(angle : Int32) -> (Double, Double) raise {
    let ops = chart_ops(
      area,
      view="<c:view3D><c:rotX val=\"15\"/><c:rotY val=\"\{angle}\"/><c:rAngAx val=\"0\"/></c:view3D>",
    )
    assert_eq(path_fills(ops).length(), 9)
    for op in ops {
      if op
        is Path(
          {
            segments: [
              MoveTo(x, y),
              LineTo(_, _),
              LineTo(_, _),
              LineTo(_, _),
              Close,
            ],
            fill: Some(_),
            ..
          },
        ) {
        return (x, y)
      }
    }
    fail("no bar front face")
  }
  assert_true(front(20) != front(40))
}

///|
test "combination charts use the associated scale and retain their series colour" {
  let area = chart_sample("barChart", "<c:barDir val=\"col\"/>", label=true) +
    chart_sample(
      "lineChart",
      "<c:grouping val=\"standard\"/><c:smooth val=\"0\"/>",
      axis=3,
      offset=1,
      label=true,
    ) +
    sample_chart_axes() +
    sample_chart_axes(axis=3, side="r", scaling="<c:max val=\"6\"/>")
  let ops = chart_ops(area)
  let lines = ops.filter_map(op => {
    match op {
      Path(
        {
          stroke: Some(Solid(ink)),
          segments: [MoveTo(_, y), LineTo(_, y2)],
          ..
        },
      ) => Some((ink.to_hex(), y - y2))
      _ => None
    }
  })
  assert_eq(lines.map(p => p.0), ["#ed7d31", "#ed7d31"])
  assert_true(lines[0].1 > 0 && (lines[0].1 - lines[1].1).abs() < 1.0e-6)
  assert_true(
    ops.iter().any(op => op is Text(r) && r.text.contains("Series1, Mar, 3")),
  )
  assert_false(ops.iter().any(op => op is Text(r) && r.text.contains("Sheet1")))
}

///|
test "incomplete, ambiguous and unsupported chart data always fall back as a whole" {
  let plot = chart_sample("barChart", "<c:barDir val=\"col\"/>")
  for
    bad in [
      plot.replace(old="idx=\"2\"", new="idx=\"1\""),
      plot.replace(old="ptCount val=\"3\"", new="ptCount val=\"4\""),
      plot.replace(old="<c:v>3</c:v>", new="<c:v>NaN</c:v>"),
      plot
      .replace(old="<c:numLit>", new="<c:numRef><c:f>no-cache</c:f>")
      .replace(old="</c:numLit>", new="</c:numRef>"),
      plot.replace(
        old="<c:barDir",
        new="<c:grouping val=\"stacked\"/><c:barDir",
      ),
    ] {
    let bytes = sample_chart_deck(bad + sample_chart_axes())
    let layout = layout_presentation(
      bytes,
      allow_bundled_fallbacks=true,
      skip_unsupported=true,
    )
    assert_eq(layout.charts_rendered, 0)
    assert_eq(layout.chart_placeholders, 1)
    assert_true(balanced(graphic_ops(layout.model, 0)))
    assert_false(
      path_fills(graphic_ops(layout.model, 0)).contains("91,155,213"),
    )
    try layout_presentation(bytes, allow_bundled_fallbacks=true) catch {
      Unsupported(_) => ()
      error => raise error
    } noraise {
      _ => fail("strict chart drawing accepted an incomplete series")
    }
  }
}

///|
test "chart axes resolve by type and cross-reference, not declaration order" {
  let plot = chart_sample("barChart", "<c:barDir val=\"col\"/>")
  let axes = sample_chart_axes()
  let swapped = plot.replace(
    old="<c:axId val=\"1\"/><c:axId val=\"2\"/>",
    new="<c:axId val=\"2\"/><c:axId val=\"1\"/>",
  )
  assert_true(plot != swapped)
  assert_eq(
    path_fills(chart_ops(plot + axes)),
    path_fills(chart_ops(swapped + axes)),
  )
  let two = chart_sample("barChart", "<c:barDir val=\"col\"/>", count=2)
  for
    bad in [
      plot + axes + axes,
      plot + sample_chart_axes(xy=true),
      plot + axes.replace(old="crossAx val=\"1\"", new="crossAx val=\"3\""),
      plot + sample_chart_axes(scaling="<c:min val=\"7\"/><c:max val=\"2\"/>"),
      plot.replace(old="ptCount val=\"3\"", new="ptCount val=\"NaN\"") + axes,
      plot.replace(old="</c:numLit>", new="</c:numLit><c:numLit/>") + axes,
      plot.replace(old="</c:ser>", new="<c:errBars/></c:ser>") + axes,
      two.replace(old="c:order val=\"1\"", new="c:order val=\"0\"") + axes,
      two.replace(old="c:idx val=\"1\"", new="c:idx val=\"0\"") + axes,
    ] {
    let bytes = sample_chart_deck(bad)
    let layout = layout_presentation(
      bytes,
      allow_bundled_fallbacks=true,
      skip_unsupported=true,
    )
    assert_eq(layout.charts_rendered, 0)
    assert_eq(layout.chart_placeholders, 1)
    assert_true(layout.model.validate().is_empty())
    assert_false(
      path_fills(graphic_ops(layout.model, 0)).contains("91,155,213"),
    )
  }
}

///|
test "bounded three-dimensional charts do not project values through the camera" {
  let plot = chart_sample("bar3DChart", "<c:barDir val=\"col\"/>")
  let area = plot +
    sample_chart_axes(scaling="<c:max val=\"1\"/>") +
    "<c:serAx><c:axId val=\"3\"/><c:scaling/><c:axPos val=\"b\"/><c:crossAx val=\"2\"/></c:serAx>"
  let view = "<c:view3D><c:rotX val=\"40\"/><c:rotY val=\"60\"/><c:rAngAx val=\"0\"/><c:perspective val=\"240\"/></c:view3D>"
  let clipped = layout_presentation(
    sample_chart_deck(area),
    allow_bundled_fallbacks=true,
  )
  assert_true(clipped.model.validate().is_empty())
  let bad = layout_presentation(
    sample_chart_deck(area, view~),
    allow_bundled_fallbacks=true,
    skip_unsupported=true,
  )
  assert_eq(bad.charts_rendered, 0)
  assert_eq(bad.chart_placeholders, 1)
  assert_true(bad.model.validate().is_empty())
}

///|
test "smoothed chart series share tangents and respect a series override" {
  let plot = chart_sample("lineChart", "<c:grouping val=\"standard\"/>").replace(
    old="<c:v>3</c:v>",
    new="<c:v>5</c:v>",
  )
  fn curves(area : String) -> Array[(Double, Double, Double, Double)] raise {
    chart_ops(area + sample_chart_axes()).filter_map(op => {
      match op {
        Path(
          {
            segments: [MoveTo(_, y), CurveTo(_, a, _, b, _, z)],
            stroke: Some(_),
            ..
          },
        ) => Some((y, a, b, z))
        _ => None
      }
    })
  }
  let c = curves(plot)
  assert_eq(c.length(), 2)
  let (first, start, incoming, point) = c[0]
  let (next, outgoing, end, last) = c[1]
  assert_eq(point, next)
  assert_true(((start - first) * 3 - (point - first)).abs() < 1.0e-6)
  assert_true(((incoming - point) * 6 - (first - last)).abs() < 1.0e-6)
  assert_true((outgoing + incoming - 2 * point).abs() < 1.0e-6)
  assert_true(((last - end) * 3 - (last - point)).abs() < 1.0e-6)
  let straight = plot.replace(
    old="</c:ser>",
    new="<c:smooth val=\"0\"/></c:ser>",
  )
  assert_true(curves(straight).is_empty())
  assert_eq(curves(chart_sample("stockChart", "", count=3)).length(), 6)
}
