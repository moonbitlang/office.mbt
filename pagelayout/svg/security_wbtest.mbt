///|
test "emit_image rejects XSS payload and svg data URI media types" {
  let model = @pagelayout.PageModel::new()
  let page = @pagelayout.Page::{ width_pt: 100, height_pt: 100, items: [], }
  page.items.push(
    Image({
      x_pt: 0,
      y_pt: 0,
      w_pt: 50,
      h_pt: 50,
      data: b"\x89PNG",
      mime: "image/png\" onload=\"alert(1)\" x=\"",
    }),
  )
  page.items.push(
    Image({
      x_pt: 0,
      y_pt: 0,
      w_pt: 50,
      h_pt: 50,
      data: b"<svg/>",
      mime: "image/svg+xml",
    }),
  )
  model.pages.push(page)
  let svg = render_page(model, 0)
  assert_false(svg.contains("<image"))
  assert_false(svg.contains("onload"))
  assert_false(svg.contains("image/svg+xml"))
}

///|
test "escape_css_string escapes every quote and CSS metacharacter" {
  let escaped = escape_css_string(
    "Bad'Font';}body{background:url(https://evil.example)}/*\\<style>",
  )
  assert_false(escaped.contains("'"))
  assert_false(escaped.contains("\""))
  assert_false(escaped.contains("{"))
  assert_false(escaped.contains("}"))
  assert_false(escaped.contains(";"))
  assert_false(escaped.contains("<"))
  assert_false(escaped.contains(">"))
  assert_false(escaped.contains("("))
  assert_false(escaped.contains(")"))
  assert_eq(escape_css_string("Noto Sans SC"), "Noto Sans SC")
}

///|
test "dashed hairline falls back cleanly on pathological micro-dash patterns" {
  let segments : Array[@pagelayout.PathSegment] = [
    MoveTo(0.0, 0.0),
    LineTo(500.0, 0.0),
  ]
  let result = dashed(segments, [0.00001, 0.00001], 0.0)
  // Pathological dash count exceeds MAX_HAIRLINE_DASH_STEPS and falls back to solid
  assert_eq(result, segments)
  // Negative dash lengths fall back to solid without moving s backwards
  assert_eq(dashed(segments, [10.0, -5.0], 0.0), segments)
  // Huge phase relative to tiny period does not overflow phase / period
  let large_phase = dashed(
    [MoveTo(0.0, 0.0), LineTo(10.0, 0.0)],
    [2.0, 2.0],
    1.0e308,
  )
  assert_true(large_phase.length() > 0)
}

///|
test "SVG font references keep numeric words and literal quotes within one family" {
  assert_eq(svg_family("Math Script 2"), "'Math Script 2'")
  assert_eq(svg_family("O'Neil 2"), "'O\\27 Neil 2'")
  assert_eq(svg_family("A, B"), "'A, B'")
  assert_eq(svg_family("Noto Sans SC"), "Noto Sans SC")
}
