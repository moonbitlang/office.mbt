///|
test "grid rows share local SVG definitions and preserve partial end cells" {
  let cells = @pagelayout.PathItem::{
    segments: [
      MoveTo(0, 0.5),
      LineTo(8.5, 0.5),
      MoveTo(1, 1.5),
      LineTo(8.5, 1.5),
      MoveTo(2, 2.5),
      LineTo(8.5, 2.5),
      MoveTo(3, 3.5),
      LineTo(8.5, 3.5),
      MoveTo(0, 4.5),
      LineTo(8.5, 4.5),
    ],
    stroke: Some(Solid(@pagelayout.Color::rgb(10, 30, 40))),
    stroke_style: { ..@pagelayout.StrokeStyle::default(), dash: [1, 3], },
    fill: None,
    fill_rule: NonZero,
  }
  let sb = StringBuilder()
  let ids = Defs::new(id_scope="page2-")
  assert_true(emit_square_hatch(sb, cells, ids, 0.75))
  let svg = sb.to_string()
  assert_true(svg.contains("fill=\"#0a1e28\""))
  assert_true(svg.contains("opacity=\"0.75\""))
  assert_true(svg.contains("shape-rendering=\"crispEdges\""))
  assert_true(svg.contains("x=\"8\" width=\"0.5\" height=\"1\""))
  assert_eq(svg.split("href=\"#page2-dots1-0\"").count(), 3)
  let broken = cells.segments.copy()
  broken[8] = MoveTo(2, 4.5)
  let huge = cells.segments.copy()
  huge[1] = LineTo(5000000, 0.5)
  for
    invalid in [
      { ..cells, segments: broken, },
      { ..cells, segments: huge, },
      { ..cells, stroke_style: { ..cells.stroke_style, dash_phase: 0.5, }, },
      { ..cells, stroke_style: { ..cells.stroke_style, dash: [2, 6], }, },
      { ..cells, segments: [MoveTo(0, 0.5), LineTo(8, 0.5)], },
    ] {
    let other = StringBuilder()
    assert_false(emit_square_hatch(other, invalid, ids, 1))
    assert_eq(other.to_string(), "")
  }
}
