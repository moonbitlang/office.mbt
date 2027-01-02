///|
test "centred fallback ideographs retain the grid, proportional runs and supplied fonts" {
  let model = @pagelayout.PageModel::new()
  let font = model.add_font({ family: "Klee", bold: false, italic: false, })
  let run = @pagelayout.GlyphRun::{
    font,
    size_pt: 12,
    x_pt: 13,
    baseline_pt: 21,
    text: "中水",
    advances_pt: [10, 10],
    color: @pagelayout.black,
  }
  model.pages.push({
    width_pt: 100,
    height_pt: 100,
    items: [Text(run), Text({ ..run, text: "a水", })],
  })
  let svg = render_page(model, 0)
  assert_true(svg.contains("x=\"19 29\" y=\"21\""))
  assert_true(svg.contains("x=\"13 23\" y=\"21\""))
  assert_eq(svg.split("text-anchor=\"middle\"").count(), 2)
  assert_true(svg.contains("font-size-adjust:ex-height 0.482"))
  let fonts = @fonts.FontRegistry::new()
  fonts.register("Klee", @testfonts.probe_ttf()) |> ignore
  let explicit = render_page(model, 0, fonts~)
  assert_false(explicit.contains("text-anchor=\"middle\""))
  assert_false(explicit.contains("font-size-adjust"))
}
