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
  // Two sloped data segments and a separate stroke for each line key.
  let series = lines.filter(p => p.1 != 0)
  let keys = lines.filter(p => p.1 == 0)
  assert_eq(keys.map(p => p.0), ["#ed7d31", "#ed7d31", "#ed7d31"])
  assert_eq(series.map(p => p.0), ["#ed7d31", "#ed7d31"])
  assert_true(series[0].1 > 0 && (series[0].1 - series[1].1).abs() < 1.0e-6)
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

///|
test "category minor ticks sit between the boundaries and respect tick direction" {
  let plot = chart_sample("barChart", "<c:barDir val=\"col\"/>")
  fn bottom(extra : String) -> Array[@pagelayout.PathSegment] raise {
    let axes = sample_chart_axes().replace(
      old="</c:catAx>",
      new=extra + "</c:catAx>",
    )
    for op in chart_ops(plot + axes) {
      if op is Path({ segments, stroke: Some(_), .. }) &&
        segments is [MoveTo(_, a), LineTo(_, b), ..] &&
        a == b {
        return segments
      }
    }
    fail("missing horizontal axis")
  }
  let ticks = bottom("")
  // Four boundaries and three category centres, plus the axis.
  assert_eq(ticks.length(), 16)
  for i in 0..<3 {
    let start = 2 + 4 * i
    guard ticks[start] is MoveTo(x, top) &&
      ticks[start + 2] is MoveTo(mid, a) &&
      ticks[start + 3] is LineTo(_, b) &&
      ticks[start + 4] is MoveTo(next, _) else {
      fail("missing ticks")
    }
    assert_true((mid * 2 - x - next).abs() < 1.0e-6)
    assert_true(top < a && a < b)
  }
  let inside = bottom(
    "<c:majorTickMark val=\"in\"/><c:minorTickMark val=\"none\"/>",
  )
  assert_eq(inside.length(), 10)
  guard inside is [MoveTo(_, y), _, MoveTo(_, a), LineTo(_, b), ..] else {
    fail("missing inside tick")
  }
  assert_true(a < y && b == y)
  let outside = bottom(
    "<c:majorTickMark val=\"none\"/><c:minorTickMark val=\"out\"/>",
  )
  assert_eq(outside.length(), 8)
  guard outside is [MoveTo(_, y), _, MoveTo(_, a), LineTo(_, b), ..] else {
    fail("missing outside tick")
  }
  assert_true(a == y && b > y)
}

///|
test "radar minorUnit repeats perpendicular ticks without doubling the centre" {
  let radar = chart_sample("radarChart", "<c:radarStyle val=\"marker\"/>")
  fn spokes(mark : String) -> Array[Array[@pagelayout.PathSegment]] raise {
    let axes = sample_chart_axes(scaling="<c:max val=\"3\"/>").replace(
      old="</c:valAx>",
      new="<c:majorUnit val=\"1\"/><c:minorUnit val=\"0.25\"/>\{mark}</c:valAx>",
    )
    chart_ops(radar + axes).filter_map(op => {
      match op {
        Path({ segments, stroke: Some(Solid(color)), .. }) if color ==
          @pagelayout.black => Some(segments)
        _ => None
      }
    })
  }
  let all = spokes("")
  assert_eq(all.map(p => p.length()), [24, 24, 24])
  for path in all {
    guard path
      is [MoveTo(x0, y0), LineTo(x1, y1), MoveTo(x2, y2), LineTo(x3, y3), ..] else {
      fail("missing major ticks")
    }
    let dx = x2 + x3 - x0 - x1
    let dy = y2 + y3 - y0 - y1
    assert_true(((x1 - x0) * dx + (y1 - y0) * dy).abs() < 1.0e-6)
  }
  let major = spokes("<c:minorTickMark val=\"none\"/>")
  assert_eq(major.map(p => p.length()), [6, 6, 6])
}

///|
test "clustered columns centre the bar volume between the near and far axes" {
  let box = PlotBox::{
    left: 0,
    top: 0,
    width: 210,
    height: 300,
    size: 10,
    view: None,
  }
  let view = column_view(box, None, 20, 1.5)
  assert_eq(view.depth, 50)
  assert_eq(view.near, 15)
  assert_eq(view.far, 35)
  let projected = { ..box, view: Some(view), }
  let ops = []
  chart_bar(ops, projected, 50, 300, 20, 120, @pagelayout.black)
  guard ops[1] is Path({ segments: [MoveTo(x, y), ..], .. }) else {
    fail("missing projected front")
  }
  assert_eq((x, y), projected.position(40, 180, z=15))
  // The two shaded faces meet on a diagonal. The front fill must cover
  // the whole seam or antialiasing mixes the background into the column.
  guard ops[1] is Path({ segments: [_, LineTo(fx, fy), ..], .. }) else {
    fail("missing column backing")
  }
  assert_eq((fx, fy), projected.position(60, 180, z=35))
  assert_true((x, y) != projected.position(40, 180))
  let flush = column_view(box, None, 20, 0)
  assert_eq(flush.near, 0)
  assert_eq(flush.far, flush.depth)
}

///|
test "line keys follow the marker setting and keep the line at either side" {
  for markers in [true, false] {
    let ops = []
    chart_key(
      ops,
      Line(markers~, smooth=false),
      1,
      @pagelayout.black,
      20,
      12,
      10,
      19,
    )
    let shapes = ops.filter_map(op => {
      match op {
        Path({ segments, .. }) => Some(segments)
        _ => None
      }
    })
    assert_eq(shapes.length(), if markers { 2 } else { 1 })
    assert_true(shapes[0] is [MoveTo(20, 12), LineTo(39, 12)])
    if markers {
      guard shapes[1] is [Rectangle(x, _, w, _)] else { fail("no marker") }
      assert_true(x > 20 && x + w < 39)
    }
  }
}

///|
test "chart captions snap cumulative origins but data labels keep fractional widths" {
  let plot = chart_sample("barChart", "<c:barDir val=\"col\"/>", label=true)
  let decorations =
    #|<c:title><c:tx><c:rich><a:bodyPr/><a:lstStyle/><a:p><a:r><a:t>Totals</a:t></a:r></a:p></c:rich></c:tx></c:title>
    #|<c:legend><c:legendPos val="b"/></c:legend>
  let ops = chart_ops(plot + sample_chart_axes(), view=decorations)
  let runs = ops.filter_map(op => {
    match op {
      Text(run) => Some(run)
      _ => None
    }
  })
  guard runs.iter().find_first(r => r.text == "Series0") is Some(key) &&
    runs.iter().find_first(r => r.text == "Series0, Jan, 1") is Some(label) else {
    fail("missing chart labels")
  }
  let mut width = 0.0
  let mut snapped = 0.0
  for i, a in key.advances_pt {
    width += label.advances_pt[i]
    snapped += a
    assert_eq(snapped, width.round())
  }
  assert_true((width - snapped).abs() > 0.001)
  let mut baseline = 0.0
  for op in ops {
    if op is Transform(matrix) {
      baseline = matrix.f
    }
    if op is Text(run) && run.text == "Totals" {
      let unit = 100.0 / 16.0
      assert_true((baseline - unit * 1.11 - 0.75 * run.size_pt).abs() < 1.0e-6)
      return
    }
  }
  fail("missing chart title")
}

///|
test "stock high-low lines cross the markers at axis weight and honour the line style" {
  fn sample(line : String) -> Array[@pagelayout.GraphicOp] raise {
    chart_ops(chart_sample("stockChart", line, count=3) + sample_chart_axes())
  }
  fn high_low(
    ops : Array[@pagelayout.GraphicOp],
  ) -> (Int32, Double, @pagelayout.Color)? {
    for i, op in ops {
      if op
        is Path(
          {
            segments: [
              MoveTo(x, y),
              LineTo(x2, y2),
              MoveTo(_, _),
              LineTo(_, _),
              MoveTo(_, _),
              LineTo(_, _),
            ],
            stroke_style: { width: Width(width), .. },
            stroke: Some(Solid(ink)),
            ..
          },
        ) &&
        x == x2 &&
        y < y2 {
        return Some((i, width, ink))
      }
    }
    None
  }
  let ops = sample("<c:hiLowLines/>")
  let (index, weight, ink) = high_low(ops).unwrap()
  assert_eq(ink, @pagelayout.black)
  assert_eq(weight, 0.5)
  for i, op in ops {
    if op is Path({ fill: Some(_), .. }) {
      assert_true(i < index)
    }
  }
  let styled =
    #|<c:hiLowLines><c:spPr><a:ln w="25400"><a:solidFill>
    #|<a:srgbClr val="123456"/></a:solidFill></a:ln></c:spPr></c:hiLowLines>
  let (_, width, color) = high_low(sample(styled)).unwrap()
  assert_eq(width, 2)
  assert_eq(color, @pagelayout.Color::rgb(18, 52, 86))
  let line = chart_sample(
    "lineChart",
    "<c:grouping val=\"standard\"/>" + styled,
    count=2,
  ).replace(
    old=chart_points("val", [1, 2, 3]) + "</c:ser><c:axId",
    new=chart_points("val", [6, 7, 8]) + "</c:ser><c:axId",
  )
  guard high_low(chart_ops(line + sample_chart_axes()))
    is Some((_, line_width, _)) else {
    fail("the second series has the higher values")
  }
  assert_eq(line_width, width)
  let hidden =
    #|<c:hiLowLines><c:spPr><a:ln><a:noFill/></a:ln></c:spPr></c:hiLowLines>
  assert_true(high_low(sample(hidden)) is None)
  assert_true(high_low(sample("")) is None)
}

///|
test "clustered column series ticks use the projected far corner and authored visibility" {
  fn depth_ticks(options : String) -> Array[Double] raise {
    let plot = chart_sample(
      "bar3DChart", "<c:barDir val=\"col\"/><c:grouping val=\"clustered\"/>",
    )
    let z =
      $|<c:serAx><c:axId val="3"/><c:scaling/><c:axPos val="b"/>\{options}<c:crossAx val="2"/></c:serAx>
    let ops = chart_ops(plot + sample_chart_axes() + z)
    let mut anchor = None
    for op in ops {
      if op
        is Path(
          {
            segments: [MoveTo(left, _), LineTo(right, _), LineTo(x, y)],
            stroke: Some(_),
            ..
          },
        ) &&
        right > left {
        anchor = Some((x, y))
      }
    }
    let (cx, cy) = anchor.unwrap()
    let ticks = []
    for op in ops {
      if op is Path({ segments, stroke: Some(_), .. }) {
        for i in 1..<segments.length() {
          if segments[i - 1] is MoveTo(x, y) &&
            segments[i] is LineTo(r, b) &&
            y == cy &&
            b == cy &&
            x <= cx &&
            r >= cx {
            ticks.push(r - x)
          }
        }
      }
    }
    ticks
  }
  let cross = depth_ticks("")
  assert_eq(cross.length(), 1)
  let inside = depth_ticks(
    "<c:majorTickMark val=\"in\"/><c:minorTickMark val=\"none\"/>",
  )
  assert_eq(inside.length(), 1)
  assert_true((cross[0] - 2 * inside[0]).abs() < 0.00001)
  assert_true(depth_ticks("<c:delete val=\"1\"/>").is_empty())
  assert_true(
    depth_ticks(
      "<c:majorTickMark val=\"none\"/><c:minorTickMark val=\"none\"/>",
    ).is_empty(),
  )
}

///|
/// Check positions relative to a chart frame on the PDF export grid.
/// Frame dimensions are in points. The axis references below were measured
/// from PowerPoint exports, independent of the camera implementation.
fn printed_chart(
  area : String,
  view~ : String = "",
  width~ : Double = 271.968,
  height~ : Double = 405,
) -> Array[@pagelayout.GraphicOp] raise {
  let archive = @zip.read_all(sample_chart_deck(area, view~))
  let part = "ppt/slides/slide0.xml"
  fn emu(n : Double) -> Int32 {
    (n * 12700).round().to_int()
  }
  let xml = @utf8.decode(archive.get(part).unwrap()).replace(
    old="<a:ext cx=\"1270000\" cy=\"1270000\"/>",
    new="<a:ext cx=\"\{emu(width)}\" cy=\"\{emu(height)}\"/>",
  )
  assert_true(archive.replace(part, @utf8.encode(xml)))
  let layout = layout_presentation(
    @zip.write(archive),
    allow_bundled_fallbacks=true,
    pdf_text_metrics=true,
  )
  assert_eq(layout.charts_rendered, 1)
  graphic_ops(layout.model, 0)
}

///|
fn chart_anchors(
  ops : Array[@pagelayout.GraphicOp],
) -> Map[String, (Double, Double)] {
  let values = Map([])
  let mut origin = (0.0, 0.0)
  for op in ops {
    match op {
      Transform(m) => origin = (m.e, m.f)
      Text(r) => values[r.text] = origin
      _ => ()
    }
  }
  values
}

///|
test "flat and radar captions retain the cap clearance at the PDF grid" {
  let bar = chart_sample("barChart", "<c:barDir val=\"col\"/>")
  let flat = printed_chart(bar + sample_chart_axes(), width=806.4, height=378)
  assert_true((chart_anchors(flat)["Jan"].1 - 369.36).abs() < 0.001)
  let radar = chart_sample("radarChart", "<c:radarStyle val=\"marker\"/>").replace(
    old="Jan",
    new="Comfort",
  )
  let axes = sample_chart_axes(scaling="<c:max val=\"90\"/>").replace(
    old="</c:valAx>",
    new="<c:majorUnit val=\"10\"/></c:valAx>",
  )
  let anchors = chart_anchors(printed_chart(radar + axes))
  assert_true((anchors["70"].1 - 135.6).abs() < 0.001)
  assert_true((anchors["70"].0 - (271.968 / 2 - 10.14)).abs() < 0.01)
}

///|
test "perspective charts project ticks, captions and both floor edges together" {
  let plot = chart_sample(
    "bar3DChart",
    "<c:barDir val=\"col\"/><c:grouping val=\"clustered\"/>",
    count=2,
  )
  let depth =
    #|<c:serAx><c:axId val="3"/><c:scaling/><c:axPos val="b"/><c:crossAx val="2"/></c:serAx>
  let view =
    #|<c:view3D><c:rotX val="15"/><c:rotY val="20"/><c:rAngAx val="0"/></c:view3D>
  let axes = sample_chart_axes(scaling="<c:max val=\"200\"/>").replace(
    old="</c:valAx>",
    new="<c:majorUnit val=\"20\"/></c:valAx>",
  )
  let ops = printed_chart(plot + axes + depth, view~)
  let captions = chart_anchors(ops)
  for
    (name, y) in [
      ("0", 352.32),
      ("20", 321.6),
      ("40", 290.4),
      ("200", 26.4),
      ("Jan", 370.56),
      ("Feb", 379.2),
      ("Mar", 388.08),
    ] {
    assert_true((captions[name].1 - y).abs() < 0.001)
  }
  let mut front = None
  let mut rear = None
  for op in ops {
    if op
      is Path(
        {
          segments: [MoveTo(x0, y0), LineTo(x1, y1), LineTo(x2, y2)],
          stroke_style: { width: Width(w), .. },
          stroke: Some(_),
          ..
        },
      ) {
      if x1 > x0 {
        assert_true((y0 - 348.40).abs() < 0.05)
        assert_true((y1 - 374.88).abs() < 0.05)
        front = Some(((x0, y0), (x2, y2), w))
      } else {
        rear = Some(((x2, y2), (x0, y0), w))
      }
    }
  }
  guard front is Some((a, b, fw)) && rear is Some((c, d, rw)) else {
    fail("missing projected floor edges")
  }
  assert_eq((a, b), (c, d))
  assert_true(fw > 0.5 && rw < 0.5 && rw > 0)
}
