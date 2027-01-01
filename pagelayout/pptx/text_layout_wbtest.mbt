///|
fn layout_text_box(
  body : String,
  width_pt : Int32,
  fonts : @fonts.FontRegistry,
  skip_unsupported~ : Bool = false,
) -> PresentationLayout raise {
  let shape = source_shape(body).replace(
    old="cx=\"1270000\"",
    new="cx=\"\{width_pt * 12700}\"",
  )
  layout_presentation(
    source_package([source_slide(shape)], [0]),
    fonts~,
    skip_unsupported~,
  )
}

///|
/// Only text decorations in these fixtures produce horizontal strokes.
fn decoration_lines(
  model : @pagelayout.PageModel,
) -> Array[(Double, Double, Double, Double, String)] {
  graphic_ops(model, 0).filter_map(op => {
    match op {
      Path(
        {
          segments: [MoveTo(x0, y0), LineTo(x1, y1)],
          stroke: Some(Solid(color)),
          stroke_style: { width: Width(thickness), .. },
          ..
        },
      ) if y0 == y1 => Some((x0, x1, y0, thickness, color.to_hex()))
      _ => None
    }
  })
}

///|
test "PPTX inherited single and double strikes respect noStrike, color and alpha" {
  let body =
    #|<p:txBody><a:bodyPr lIns="0" tIns="0"/><a:lstStyle/><a:p>
    #|<a:pPr><a:defRPr sz="1000" strike="sngStrike">
    #|<a:solidFill><a:srgbClr val="A23F4C"><a:alpha val="60000"/></a:srgbClr></a:solidFill>
    #|<a:latin typeface="Probe"/></a:defRPr></a:pPr>
    #|<a:r><a:t>AB</a:t></a:r>
    #|<a:r><a:rPr strike="noStrike"/><a:t>A</a:t></a:r>
    #|<a:r><a:rPr strike="dblStrike"/><a:t>B</a:t></a:r>
    #|</a:p></p:txBody>
  let layout = layout_text_box(body, 100, probe_fonts())
  assert_true(findings(layout).is_empty())
  assert_true(layout.model.validate().is_empty())
  let runs = text_runs(layout.model, 0)
  assert_eq(runs.map(r => r.text), ["AB", "A", "B"])
  let y = runs[0].baseline_pt - 3.0
  assert_eq(decoration_lines(layout.model), [
    (0.0, 12.0, y, 0.5, "#a23f4c"),
    (18.0, 24.0, y - 0.5, 0.5, "#a23f4c"),
    (18.0, 24.0, y + 0.5, 0.5, "#a23f4c"),
  ])
  let mut alpha = 1.0
  for op in graphic_ops(layout.model, 0) {
    match op {
      Alpha(_, stroke) => alpha = stroke
      Path({ stroke: Some(_), .. }) => assert_eq(alpha, 0.6)
      _ => ()
    }
  }
}

///|
test "PPTX justified lines share advances with highlights, strikes and underlines" {
  // The 27pt shape has 1pt and 2pt insets and a 1pt paragraph margin.
  // A 2pt first-line indent leaves 21pt, then 23pt. Probe advances by 6pt.
  let body =
    #|<p:txBody><a:bodyPr lIns="12700" rIns="25400"/><a:lstStyle/><a:p>
    #|<a:pPr algn="just" marL="12700" indent="25400">
    #|<a:defRPr sz="1000" strike="sngStrike" u="sng">
    #|<a:highlight><a:srgbClr val="FFEEDD"/></a:highlight><a:latin typeface="Probe"/>
    #|</a:defRPr></a:pPr>
    #|<a:r><a:t>A </a:t></a:r><a:r><a:t>B A B A B</a:t></a:r>
    #|</a:p></p:txBody>
  let layout = layout_text_box(body, 27, probe_fonts(), skip_unsupported=true)
  let runs = text_runs(layout.model, 0)
  assert_eq(runs.map(r => (r.text, r.x_pt, r.advances_pt)), [
    ("A ", 4.0, [6.0, 9.0]),
    ("B ", 19.0, [6.0, 6.0]),
    ("A B ", 2.0, [6.0, 11.0, 6.0, 6.0]),
    ("A B", 2.0, [6.0, 6.0, 6.0]),
  ])
  assert_true(findings(layout).is_empty())
  let backgrounds = graphic_ops(layout.model, 0).filter_map(op => {
    match op {
      Path({ segments: [Rectangle(x, _, w, _)], .. }) => Some((x, x + w))
      _ => None
    }
  })
  assert_eq(backgrounds, [(4.0, 19.0), (19.0, 25.0), (2.0, 25.0), (2.0, 20.0)])
  let lines = decoration_lines(layout.model)
  assert_eq(lines.length(), 2 * backgrounds.length())
  for i, (x, end, _, _, _) in lines {
    assert_eq((x, end), backgrounds[i / 2])
  }
}

///|
test "PPTX ordinary underlined runs still include authored trailing spaces" {
  let body =
    #|<p:txBody><a:bodyPr lIns="0" tIns="0"/><a:lstStyle/><a:p>
    #|<a:r><a:rPr sz="1000" u="sng"><a:latin typeface="Probe"/></a:rPr>
    #|<a:t>A  </a:t></a:r></a:p></p:txBody>
  let layout = layout_text_box(body, 100, probe_fonts())
  assert_eq(decoration_lines(layout.model).map(line => (line.0, line.1)), [
    (0.0, 18.0),
  ])
}

///|
test "PPTX justification uses the visible width after removing final tracking" {
  let body =
    #|<p:txBody><a:bodyPr lIns="0" rIns="0"/><a:lstStyle/><a:p>
    #|<a:pPr algn="just"><a:defRPr sz="1000" spc="100"><a:latin typeface="Probe"/></a:defRPr></a:pPr>
    #|<a:r><a:t>A B AB</a:t></a:r></a:p></p:txBody>
  let layout = layout_text_box(body, 22, probe_fonts())
  let runs = text_runs(layout.model, 0)
  assert_eq(runs.map(r => r.text), ["A B ", "AB"])
  assert_eq(runs[0].advances_pt, [7.0, 9.0, 6.0, 7.0])
  assert_eq(runs[1].advances_pt, [7.0, 6.0])
}

///|
test "PPTX justification respects CJK punctuation and supplementary ideographs" {
  let fonts = @fonts.FontRegistry::new()
  let face = @fonts.FaceMetrics::new(
    family="Probe",
    units_per_em=1000,
    ascender=800,
    descender=-200,
    line_gap=0,
    advances=[600, 600],
    cmap=Map([(0x4E2D, 1), (0xFF0C, 1), (0x20000, 1)]),
  )
  fonts.register_standard("Probe", face, standard="Helvetica") |> ignore
  let body =
    #|<p:txBody><a:bodyPr lIns="0" rIns="0"/><a:lstStyle>
    #|<a:lvl1pPr algn="just"><a:defRPr sz="1000" lang="zh-CN"><a:ea typeface="Probe"/></a:defRPr></a:lvl1pPr>
    #|</a:lstStyle><a:p><a:r><a:t>中𠀀中中，中中</a:t></a:r></a:p></p:txBody>
  let layout = layout_text_box(body, 20, fonts)
  let runs = text_runs(layout.model, 0)
  assert_eq(runs.map(r => r.text), ["中𠀀中", "中，中", "中"])
  assert_eq(runs[0].advances_pt, [7.0, 7.0, 0.0, 6.0])
  assert_eq(runs[1].advances_pt, [6.0, 8.0, 6.0])
  assert_eq(runs[2].advances_pt, [6.0])
}

///|
test "PPTX justification leaves explicit breaks, unbroken words and last lines alone" {
  let body =
    #|<p:txBody><a:bodyPr lIns="0" rIns="0"/><a:lstStyle/><a:p>
    #|<a:pPr algn="just"><a:defRPr sz="1000"><a:latin typeface="Probe"/></a:defRPr></a:pPr>
    #|<a:r><a:t>A B</a:t></a:r><a:br/><a:r><a:t>AAAAA B</a:t></a:r>
    #|</a:p></p:txBody>
  let layout = layout_text_box(body, 20, probe_fonts())
  let runs = text_runs(layout.model, 0)
  assert_eq(runs.map(r => r.text), ["A B", "AAA", "AA ", "B"])
  for run in runs {
    assert_true(run.advances_pt.iter().all(a => a == 6.0))
  }
}

///|
test "PPTX distributed and script-specific alignments still report an approximation" {
  for alignment in ["dist", "justLow", "thaiDist"] {
    let body = probe_body("A B").replace(
      old="<a:p>",
      new="<a:p><a:pPr algn=\"\{alignment}\"/>",
    )
    let layout = layout_text_box(
      body,
      100,
      probe_fonts(),
      skip_unsupported=true,
    )
    assert_true(
      findings(layout) is [message] &&
      message.contains("paragraph justification"),
    )
  }
}

///|
test "PPTX right margin narrows wrapping and alignment, with an explicit zero overriding defaults" {
  let body =
    #|<p:txBody><a:bodyPr lIns="12700" rIns="25400"/>
    #|<a:lstStyle><a:lvl1pPr algn="r" marL="12700" marR="127000">
    #|<a:defRPr sz="1000"><a:latin typeface="Probe"/></a:defRPr></a:lvl1pPr></a:lstStyle>
    #|<a:p><a:r><a:t>A B A</a:t></a:r></a:p>
    #|<a:p><a:pPr marR="0"/><a:r><a:t>A B A</a:t></a:r></a:p></p:txBody>
  let layout = layout_text_box(body, 34, probe_fonts())
  // With the 10pt right margin the visible line ends at x=22 rather than 32.
  assert_eq(text_runs(layout.model, 0).map(r => (r.text, r.x_pt)), [
    ("A B ", 4.0),
    ("A", 16.0),
    ("A B A", 2.0),
  ])
}

///|
test "condensed CJK justification keeps a uniform grid across punctuation and run boundaries" {
  let fonts = @fonts.FontRegistry::new()
  let face = @fonts.FaceMetrics::new(
    family="Probe",
    units_per_em=1000,
    ascender=800,
    descender=-200,
    line_gap=0,
    advances=[600, 600],
    cmap=Map([(0x4e2d, 1), (0xff0c, 1)]),
  )
  fonts.register_standard("Probe", face, standard="Helvetica") |> ignore
  let body =
    #|<p:txBody><a:bodyPr lIns="0" rIns="0"/><a:lstStyle>
    #|<a:lvl1pPr algn="just"><a:defRPr sz="1000" lang="zh-CN" spc="-100"><a:ea typeface="Probe"/></a:defRPr></a:lvl1pPr>
    #|</a:lstStyle><a:p><a:r><a:t>中，</a:t></a:r><a:r><a:t>中中中</a:t></a:r></a:p></p:txBody>
  let runs = text_runs(layout_text_box(body, 22, fonts).model, 0)
  guard runs is [first, second, last] else { fail("lost a tracked run") }
  assert_eq((first.text, second.text, last.text), ("中，", "中中", "中"))
  for
    advance in [
      first.advances_pt[0],
      first.advances_pt[1],
      second.advances_pt[0],
    ] {
    assert_true((advance - 17.0 / 3).abs() < 0.0001)
  }
  assert_true((second.x_pt + second.width_pt() - 22).abs() < 0.0001)
  assert_eq(last.width_pt(), 6.0)
}

///|
test "Office strike tops and nominal weights use the same grid across fallback faces" {
  let body =
    #|<p:txBody><a:bodyPr wrap="none"/><a:p>
    #|<a:r><a:rPr sz="1520" strike="sngStrike"><a:ea typeface="Klee"/></a:rPr>
    #|  <a:t>もとの水</a:t></a:r>
    #|<a:r><a:rPr sz="1520" strike="sngStrike"><a:latin typeface="Georgia"/></a:rPr>
    #|  <a:t>cautiverio</a:t></a:r>
    #|<a:r><a:rPr sz="1520" u="sng"><a:uLn w="15240"/><a:latin typeface="Georgia"/></a:rPr>
    #|  <a:t>Infinity</a:t></a:r>
    #|</a:p></p:txBody>
  let layout = layout_presentation(
    source_package([source_slide(source_shape(body))], [0]),
    allow_bundled_fallbacks=true,
  )
  let runs = text_runs(layout.model, 0)
  let rules = decoration_lines(layout.model)
  assert_eq(rules.length(), 3)
  for i in 0..<2 {
    let (_, _, centre, width, _) = rules[i]
    assert_eq(width, 1.0)
    let baseline = 3.6 + (runs[i].baseline_pt - 3.6).round()
    assert_true((baseline - centre - 3.5).abs() < 0.001)
  }
  // An authored 1.2 pt rule paints on a one-point grid for Office text.
  assert_eq(rules[2].3, 1.0)
  let baseline = 3.6 + (runs[2].baseline_pt - 3.6).round()
  assert_true((rules[2].2 - baseline - 1.5).abs() < 0.001)
}

///|
test "Calibri fallback link rules keep the inset and meet at shared endpoints" {
  let body =
    #|<p:txBody><a:bodyPr wrap="none" tIns="0"/><a:lstStyle><a:defPPr>
    #|<a:defRPr sz="1800" u="sng"><a:latin typeface="Calibri"/></a:defRPr>
    #|</a:defPPr></a:lstStyle><a:p>
    #|<a:r><a:t>Web Page</a:t></a:r>
    #|<a:r><a:rPr><a:solidFill><a:srgbClr val="234567"/></a:solidFill></a:rPr><a:t>Link</a:t></a:r>
    #|<a:r><a:rPr><a:uLn w="6350"/></a:rPr><a:t>Thin</a:t></a:r>
    #|</a:p></p:txBody>
  let layout = layout_presentation(
    source_package([source_slide(source_shape(body))], [0]),
    allow_bundled_fallbacks=true,
  )
  let runs = text_runs(layout.model, 0)
  let lines = decoration_lines(layout.model)
  assert_eq(lines.length(), 3)
  assert_eq((lines[0].0, lines[0].1), (7.2, 80.2))
  assert_eq(lines[0].1, lines[1].0)
  assert_eq(lines[1].1, lines[2].0)
  assert_eq(lines[0].3, 1.0)
  assert_eq(lines[0].2 - runs[0].baseline_pt, 2.5)
  assert_eq(lines[2].3, 0.5)
}
