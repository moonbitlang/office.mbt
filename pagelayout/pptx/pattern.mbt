///|
/// Emit a bounded, clipped hatch in local point coordinates. Keep the
/// foreground and background opacity independent, including for text.
fn paint_hatch(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  box : PaintBox,
  segments : Array[@pagelayout.PathSegment],
  pattern : @oxml.Pattern,
) -> Bool raise {
  let (up, down, horizontal, vertical, spacing, weight) = match pattern.preset {
    "ltUpDiag" => (true, false, false, false, 4.0, 0.5.sqrt())
    "ltDnDiag" => (false, true, false, false, 4.0, 0.5.sqrt())
    "wdUpDiag" => (true, false, false, false, 6.0, 0.7)
    "wdDnDiag" => (false, true, false, false, 6.0, 0.7)
    "dkUpDiag" => (true, false, false, false, 3.0, 1.35)
    "dkDnDiag" => (false, true, false, false, 3.0, 1.35)
    "upDiag" => (true, false, false, false, 6.0, 1.5)
    "dnDiag" => (false, true, false, false, 6.0, 1.5)
    "diagCross" => (true, true, false, false, 6.0, 0.7)
    "cross" => (false, false, true, true, 6.0, 0.75)
    "horz" | "ltHorz" => (false, false, true, false, 3.0, 0.75)
    "vert" | "ltVert" => (false, false, false, true, 3.0, 0.75)
    _ => return false
  }
  let (bg, background) = color(context, pattern.bg)
  let (fg, foreground) = color(context, pattern.fg)
  let lines : Array[@pagelayout.PathSegment] = []
  let w = box.width
  let h = box.height
  // Overscan one period so an italic overhang isn't cut at the advance.
  let edge = spacing * 2.0
  let step = @cmp.maximum(spacing, (w + h) / 4096.0)
  let count = ((w + h + edge * 4) / step).ceil().to_int()
  for i in 0..<=count {
    let d = i.to_double() * step - edge * 2
    if up {
      lines.push(MoveTo(d + edge, -edge))
      lines.push(LineTo(d - h - edge, h + edge))
    }
    if down {
      lines.push(MoveTo(d - h - edge, -edge))
      lines.push(LineTo(d + edge, h + edge))
    }
    if horizontal && d <= h + edge {
      lines.push(MoveTo(-edge, d))
      lines.push(LineTo(w + edge, d))
    }
    if vertical && d <= w + edge {
      lines.push(MoveTo(d, -edge))
      lines.push(LineTo(d, h + edge))
    }
  }
  ops.push(Save)
  ops.push(Alpha(background, foreground))
  ops.push(
    Path({
      segments,
      fill: Some(Solid(bg)),
      stroke: None,
      fill_rule: NonZero,
      stroke_style: @pagelayout.StrokeStyle::default(),
    }),
  )
  ops.push(Clip(segments, NonZero))
  ops.push(
    Path({
      segments: lines,
      fill: None,
      stroke: Some(Solid(fg)),
      fill_rule: NonZero,
      stroke_style: {
        ..@pagelayout.StrokeStyle::default(),
        width: Width(weight),
      },
    }),
  )
  ops.push(Restore)
  true
}
