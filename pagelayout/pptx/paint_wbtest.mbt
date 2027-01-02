///|
test "highlights follow the measured part of a run on each line behind the glyphs" {
  // Probe advances by 6pt at 10pt. With 1pt tracking, three letters fit
  // exactly in 20pt once the line's final tracking has been removed.
  let body =
    #|<p:txBody><a:bodyPr lIns="0" rIns="0" tIns="0" bIns="0"/><a:lstStyle/>
    #|<a:p><a:pPr algn="ctr"/><a:r><a:rPr sz="1000" spc="100" u="sng">
    #|<a:solidFill><a:srgbClr val="282522"><a:alpha val="75000"/></a:srgbClr></a:solidFill>
    #|<a:highlight><a:srgbClr val="F2E3DF"><a:alpha val="50000"/></a:srgbClr></a:highlight>
    #|<a:latin typeface="Probe"/></a:rPr><a:t>AAAAA</a:t></a:r></a:p></p:txBody>
  let shape = source_shape(body).replace(
    old="cx=\"1270000\"",
    new="cx=\"254000\"",
  )
  let layout = layout_presentation(
    source_package([source_slide(shape)], [0]),
    fonts=probe_fonts(),
  )
  assert_true(layout.model.validate().is_empty())
  assert_true(findings(layout).is_empty())
  let runs = text_runs(layout.model, 0)
  assert_eq(runs.map(r => r.text), ["AAA", "AA"])
  let mut alpha = 1.0
  let mut backgrounds = 0
  for op in graphic_ops(layout.model, 0) {
    match op {
      Alpha(fill, _) => alpha = fill
      Path({ fill: Some(Solid(c)), segments: [Rectangle(x, y, w, h)], .. }) => {
        let run = runs[backgrounds]
        assert_eq(c.to_hex(), "#f2e3df")
        assert_eq(alpha, 0.5)
        assert_eq(x, run.x_pt)
        assert_eq(y, run.baseline_pt - 8.0)
        assert_eq(w, run.advances_pt.fold(init=0.0, (sum, a) => sum + a))
        assert_eq(h, 10.0)
        backgrounds += 1
      }
      Text(run) => {
        assert_eq(backgrounds, 2)
        assert_eq(run.color.to_hex(), "#282522")
        assert_eq(alpha, 0.75)
      }
      _ => ()
    }
  }
  assert_eq(backgrounds, 2)
}

///|
test "a highlight on one run leaves its neighbours and the text colour alone" {
  let body =
    #|<p:txBody><a:bodyPr/><a:lstStyle/><a:p>
    #|<a:pPr><a:defRPr sz="1000"><a:latin typeface="Probe"/></a:defRPr></a:pPr>
    #|<a:r><a:t>A</a:t></a:r>
    #|<a:r><a:rPr><a:highlight><a:srgbClr val="E0E7E4"/></a:highlight></a:rPr><a:t>B</a:t></a:r>
    #|<a:r><a:t>A</a:t></a:r></a:p></p:txBody>
  let layout = layout_presentation(
    source_package([source_slide(source_shape(body))], [0]),
    fonts=probe_fonts(),
    skip_unsupported=true,
  )
  assert_true(findings(layout).is_empty())
  let runs = text_runs(layout.model, 0)
  assert_eq(runs.map(r => r.text), ["A", "B", "A"])
  assert_true(runs.iter().all(r => r.color == @pagelayout.black))
  let ops = graphic_ops(layout.model, 0)
  assert_eq(path_fills(ops), ["224,231,228"])
  let rects = ops.filter_map(op => {
    match op {
      Path({ segments: [Rectangle(x, _, w, _)], .. }) => Some((x, w))
      _ => None
    }
  })
  assert_eq(rects, [(runs[1].x_pt, 6.0)])
}

///|
test "PPTX circular gradient fades through the last specified stop on an ellipse" {
  // The last transparent stop is at the edge of the inscribed circle,
  // about 70.711% of the distance to a corner of the box.
  let fill =
    #|<a:gradFill rotWithShape="1"><a:gsLst>
    #|<a:gs pos="0"><a:srgbClr val="B08443"><a:alpha val="14118"/></a:srgbClr></a:gs>
    #|<a:gs pos="35355"><a:srgbClr val="49687E"><a:alpha val="7059"/></a:srgbClr></a:gs>
    #|<a:gs pos="70711"><a:srgbClr val="FAF7F2"><a:alpha val="0"/></a:srgbClr></a:gs>
    #|</a:gsLst><a:path path="circle"><a:fillToRect l="50000" t="50000" r="50000" b="50000"/></a:path></a:gradFill>
  let shape = source_shape("", fill~).replace(
    old="prst=\"rect\"",
    new="prst=\"ellipse\"",
  )
  let layout = layout_presentation(source_package([source_slide(shape)], [0]))
  assert_true(layout.model.validate().is_empty())
  assert_true(findings(layout).is_empty())
  let paints = graphic_ops(layout.model, 0).filter_map(op => {
    match op {
      Path(path) => path.fill
      _ => None
    }
  })
  guard paints is [GradientWithAlpha(g, _)] && g.shape is Radial(r1~, r2~, ..) else {
    fail("expected a radial fade")
  }
  assert_eq(r1, 0.0)
  assert_true((r2 * r2 - 5000.0).abs() < 1.0e-8)
  assert_eq(g.stops.map(s => s.offset), [0.0, 0.35355, 0.70711, 1.0])
  let svg = @svg.render_page(layout.model, 0)
  assert_true(svg.contains("<radialGradient"))
  assert_true(svg.contains("cx=\"50\" cy=\"50\""))
  assert_true(svg.contains("stop-color=\"#b08443\" stop-opacity=\"0.14118\""))
  assert_true(svg.contains("stop-color=\"#49687e\" stop-opacity=\"0.07059\""))
  assert_true(
    svg.contains("offset=\"1\" stop-color=\"#faf7f2\" stop-opacity=\"0\""),
  )
}

///|
test "PPTX linear gradient strokes retain their direction, opacity and line width" {
  let line =
    #|<a:noFill/><a:ln w="25400"><a:gradFill rotWithShape="1"><a:gsLst>
    #|<a:gs pos="0"><a:srgbClr val="49687E"><a:alpha val="20000"/></a:srgbClr></a:gs>
    #|<a:gs pos="33333"><a:srgbClr val="527967"><a:alpha val="20000"/></a:srgbClr></a:gs>
    #|<a:gs pos="100000"><a:srgbClr val="B6634B"><a:alpha val="20000"/></a:srgbClr></a:gs>
    #|</a:gsLst><a:lin ang="2100000" scaled="0"/></a:gradFill></a:ln>
  let shape = source_shape("", fill=line).replace(
    old="cy=\"1270000\"",
    new="cy=\"635000\"",
  )
  let layout = layout_presentation(
    source_package([source_slide(shape)], [0]),
    skip_unsupported=true,
  )
  assert_true(layout.model.validate().is_empty())
  assert_true(findings(layout).is_empty())
  let ops = graphic_ops(layout.model, 0)
  assert_true(ops.contains(Alpha(1.0, 0.2)))
  let paths = ops.filter_map(op => {
    match op {
      Path(path) => Some(path)
      _ => None
    }
  })
  guard paths
    is [
      {
        fill: None,
        stroke: Some(GradientPaint(g)),
        stroke_style: { width: Width(2.0), .. },
        ..
      },
    ] else {
    fail("missing gradient stroke")
  }
  guard g.shape is Linear(x1~, y1~, x2~, y2~) else {
    fail("expected a linear gradient")
  }
  assert_true((x1 + x2 - 100.0).abs() < 1.0e-8)
  assert_true((y1 + y2 - 50.0).abs() < 1.0e-8)
  // At 35 degrees the line through the first stop perpendicular to the
  // ramp must pass through the top-left corner.
  let angle = 35.0 * @math.PI / 180.0
  let (dx, dy) = (x2 - x1, y2 - y1)
  assert_true(
    dx > 0.0 && (dx * @math.sin(angle) - dy * @math.cos(angle)).abs() < 1.0e-8,
  )
  assert_true((x1 * dx + y1 * dy).abs() < 1.0e-8)
  assert_eq(g.stops.map(s => s.color.to_hex()), [
    "#49687e", "#527967", "#b6634b",
  ])
}

///|
test "scaled background gradients use the slide diagonal and pad sharp stops in order" {
  let background =
    #|<p:bg><p:bgPr><a:gradFill><a:gsLst>
    #|<a:gs pos="75000"><a:srgbClr val="0000FF"><a:alpha val="25000"/></a:srgbClr></a:gs>
    #|<a:gs pos="25000"><a:srgbClr val="FF0000"><a:alpha val="75000"/></a:srgbClr></a:gs>
    #|<a:gs pos="25000"><a:srgbClr val="00FF00"/></a:gs>
    #|</a:gsLst><a:lin ang="2700000" scaled="1"/><a:tileRect/></a:gradFill></p:bgPr></p:bg>
  let layout = layout_presentation(
    source_package([source_slide("", background~)], [0]),
  )
  assert_true(layout.model.validate().is_empty())
  let paths = graphic_ops(layout.model, 0).filter_map(op => {
    match op {
      Path(path) => path.fill
      _ => None
    }
  })
  guard paths is [GradientWithAlpha(g, alphas)] &&
    g.shape is Linear(x1~, y1~, x2~, y2~) else {
    fail("expected a linear background")
  }
  assert_true(x1.abs() < 1.0e-8 && y1.abs() < 1.0e-8)
  assert_true((x2 - 720.0).abs() < 1.0e-8 && (y2 - 405.0).abs() < 1.0e-8)
  assert_eq(g.stops.map(s => s.offset), [0, 0.25, 0.25, 0.75, 1])
  assert_eq(g.stops.map(s => s.color.to_hex()), [
    "#ff0000", "#ff0000", "#00ff00", "#0000ff", "#0000ff",
  ])
  assert_eq(alphas, [0.75, 0.75, 1.0, 0.25, 0.25])
}

///|
test "a text outline uses its own stroke alongside a supported highlight" {
  let body = probe_body("A").replace(
    old="<a:latin",
    new="<a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill></a:ln><a:highlight><a:srgbClr val=\"FFFF00\"/></a:highlight><a:latin",
  )
  let layout = layout_presentation(
    source_package([source_slide(source_shape(body))], [0]),
    fonts=probe_fonts(),
    skip_unsupported=true,
  )
  assert_true(findings(layout).is_empty())
  assert_true(
    graphic_ops(layout.model, 0).any(op => {
      op
      is PaintedText(
        { text: "A", .. },
        {
          fill: true,
          stroke: Some({ r: 255, g: 0, b: 0, }),
          stroke_style: { width: Width(1.0), .. },
        },
      )
    }),
  )
  assert_eq(path_fills(graphic_ops(layout.model, 0)), ["255,255,0"])
}

///|
test "wrapped highlights stop before hanging spaces" {
  let body =
    #|<p:txBody><a:bodyPr lIns="0" rIns="0"/><a:lstStyle/><a:p>
    #|<a:pPr><a:defRPr sz="1000"><a:highlight><a:srgbClr val="E8E3E7"/></a:highlight><a:latin typeface="Probe"/></a:defRPr></a:pPr>
    #|<a:r><a:t>AA BB</a:t></a:r></a:p></p:txBody>
  let shape = source_shape(body).replace(
    old="cx=\"1270000\"",
    new="cx=\"152400\"",
  )
  let layout = layout_presentation(
    source_package([source_slide(shape)], [0]),
    fonts=probe_fonts(),
  )
  let widths = graphic_ops(layout.model, 0).filter_map(op => {
    match op {
      Path({ segments: [Rectangle(_, _, w, _)], .. }) => Some(w)
      _ => None
    }
  })
  assert_eq(widths, [12.0, 12.0])
}

///|
test "preview keeps the text when it cannot resolve a highlight colour" {
  let body = probe_body("AB").replace(
    old="<a:latin",
    new="<a:highlight><a:prstClr val=\"unknown\"/></a:highlight><a:latin",
  )
  let layout = layout_presentation(
    source_package([source_slide(source_shape(body))], [0]),
    fonts=probe_fonts(),
    skip_unsupported=true,
  )
  assert_eq(text_runs(layout.model, 0).map(r => r.text), ["AB"])
  assert_true(
    findings(layout) is [message] &&
    message.contains("approximated: text highlight"),
  )
}

///|
test "Georgia and ideographic highlights use nominal ink bounds without moving the advances" {
  let body =
    #|<p:txBody><a:bodyPr wrap="none" tIns="0"/><a:p>
    #|<a:pPr><a:lnSpc><a:spcPts val="2600"/></a:lnSpc></a:pPr>
    #|<a:r><a:rPr sz="1520"><a:highlight><a:srgbClr val="E0E7E4"/></a:highlight><a:latin typeface="Georgia"/></a:rPr><a:t>World</a:t></a:r>
    #|<a:r><a:rPr sz="1520"><a:highlight><a:srgbClr val="E8E3E7"/></a:highlight><a:ea typeface="Klee"/></a:rPr><a:t>水</a:t></a:r>
    #|</a:p></p:txBody>
  let layout = layout_presentation(
    source_package([source_slide(source_shape(body))], [0]),
    allow_bundled_fallbacks=true,
  )
  let runs = text_runs(layout.model, 0)
  let mut index = 0
  for op in graphic_ops(layout.model, 0) {
    if op
      is Path({ fill: Some(Solid(_)), segments: [Rectangle(x, y, w, h)], .. }) {
      let run = runs[index]
      assert_eq(x, run.x_pt)
      assert_eq(w, run.width_pt())
      assert_eq(y, 6.0)
      assert_true(run.baseline_pt > 19.9 && run.baseline_pt < 20.0)
      assert_eq(h, if index == 0 { 18.0 } else { 17.0 })
      index += 1
    }
  }
  assert_eq(index, 2)
}
