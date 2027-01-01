///|
/// Tile coordinates are shared across runs and adjacent shapes. Express
/// the slide origin in local units so a new clip does not restart a hatch.
fn SlideContext::translated(
  self : SlideContext,
  dx : Double,
  dy : Double,
) -> SlideContext {
  if dx == 0 && dy == 0 {
    return self
  }
  let (x, y) = self.pattern_offset
  { ..self, pattern_offset: (x + dx, y + dy), }
}

///|
/// Light diagonals are one filled square per four cells, not continuous
/// diagonal strokes. Each row is one butt-capped dashed line. This keeps
/// the display list linear in the height, even for a full-slide pattern.
fn light_diagonal_rows(
  offset : (Double, Double),
  w : Double,
  h : Double,
  up : Bool,
) -> (Array[@pagelayout.PathSegment], @pagelayout.StrokeStyle) {
  let cell = @cmp.maximum(1.0, (w + h) / 4096.0)
  let (x, y) = offset
  let x = x / cell
  let y = y / cell
  let lines = []
  let count = (h / cell).ceil().to_int() + 17
  for i in 0..<count {
    let row = y.floor() + (i - 8).to_double()
    let phase = (if up { -1.0 - row } else { row }) - x
    let first = phase - 4 * (phase / 4).floor() - 12
    let centre = (row - y + 0.5) * cell
    lines.push(@pagelayout.PathSegment::MoveTo(first * cell, centre))
    lines.push(LineTo(w + cell * 8, centre))
  }
  (
    lines,
    {
      ..@pagelayout.StrokeStyle::default(),
      width: Width(cell),
      dash: [cell, cell * 3],
    },
  )
}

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
  let (lines, style) = if pattern.preset is ("ltUpDiag" | "ltDnDiag") {
    light_diagonal_rows(
      context.pattern_offset,
      box.width,
      box.height,
      pattern.preset == "ltUpDiag",
    )
  } else {
    guard hatch_lines(pattern.preset, box.width, box.height) is Some(hatch) else {
      return false
    }
    hatch
  }
  let (bg, background) = color(context, pattern.bg)
  let (fg, foreground) = color(context, pattern.fg)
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
      stroke_style: style,
    }),
  )
  ops.push(Restore)
  true
}

///|
fn hatch_lines(
  preset : String,
  w : Double,
  h : Double,
) -> (Array[@pagelayout.PathSegment], @pagelayout.StrokeStyle)? {
  let (up, down, horizontal, vertical, spacing, weight) = match preset {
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
    _ => return None
  }
  let lines : Array[@pagelayout.PathSegment] = []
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
  Some((lines, { ..@pagelayout.StrokeStyle::default(), width: Width(weight), }))
}
