///|
/// Prefer word spaces. Expand unspaced CJK lines at legal breaks or along
/// the authored condensed grid across runs. Advances are indexed by
/// UTF-16 code unit and a supplementary character's width is on its lead.
fn justify_line(
  context : SlideContext,
  text : String,
  spans : Array[TextSpan],
  advances : Array[Double],
  end_adjustments : Array[Double],
  start : Int32,
  end : Int32,
  slack : Double,
) -> Unit {
  guard slack >= 0.0 && end > start else { return }
  // A uniformly condensed CJK run is set on a character grid. The soft
  // wrap still honours punctuation prohibitions, but every cell carries
  // tracking, including the final one. Stretching only the legal wrap
  // points would leave narrower gaps just before commas and stops.
  let tracking = end_adjustments[end - 1]
  if tracking < 0 &&
    spans
    .iter()
    .all(s => s.end <= start || s.start >= end || s.style.spacing == tracking) {
    let cells = []
    let mut i = start
    while i < end {
      let code = text.get_char(i).unwrap().to_int()
      if !@linebreak.is_cjk(code) {
        break
      }
      cells.push(i)
      i += if code > 0xffff { 2 } else { 1 }
    }
    if i == end && cells.length() > 1 {
      let extra = (slack - tracking) / (cells.length() - 1).to_double()
      for index in 0..<(cells.length() - 1) {
        advances[cells[index]] += extra
      }
      end_adjustments[end - 1] = 0
      return
    }
  }
  guard slack > 0.0 else { return }
  let mut first = start
  while first < end && text[first] == ' ' {
    first += 1
  }
  let gaps = []
  for i in first..<end {
    if text[i] == ' ' {
      gaps.push(i)
    }
  }
  if gaps.is_empty() {
    let mut i = first
    while i < end {
      let code = text.get_char(i).unwrap().to_int()
      let next = i + (if code > 0xffff { 2 } else { 1 })
      if next < end &&
        @linebreak.is_cjk(code) &&
        @linebreak.is_cjk(text.get_char(next).unwrap().to_int()) &&
        pptx_break_at(context, text, next, spans) {
        gaps.push(i)
      }
      i = next
    }
  }
  guard !gaps.is_empty() else { return }
  let extra = slack / gaps.length().to_double()
  for i in gaps {
    advances[i] += extra
  }
}

///|
/// The glyph run has already selected the stroke alpha. Draw the rules in
/// the same coordinate system so group and shape transforms apply to both.
fn draw_decorations(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  style : TextStyle,
  x : Double,
  baseline : Double,
  width : Double,
) -> Unit raise {
  guard width > 0.0 else { return }
  fn rule(y : Double, thickness : Double, ink : @pagelayout.Color) -> Unit {
    ops.push(
      Path({
        segments: [MoveTo(x, y), LineTo(x + width, y)],
        fill: None,
        fill_rule: NonZero,
        stroke: Some(Solid(ink)),
        stroke_style: {
          ..@pagelayout.StrokeStyle::default(),
          width: Width(thickness),
        },
      }),
    )
  }
  if style.underline {
    let line = match style.source.underline_line {
      Some(UnderlineLineOf(stroke)) => Some(stroke)
      _ => None
    }
    let fill = match style.source.underline_fill {
      Some(UnderlineFillOf(fill)) => Some(fill)
      Some(UnderlineFillText) => None
      _ => line.bind(stroke => stroke.fill)
    }
    let paint = match fill {
      Some(fill) => fill_color(context, fill)
      None => Some((style.color, style.alpha))
    }
    if paint is Some((ink, alpha)) {
      let thickness = line
        .bind(stroke => stroke.width)
        .map(emu)
        .unwrap_or(style.face.underline_width_pt(style.size))
      if alpha != style.alpha {
        ops.push(Alpha(style.alpha, alpha))
      }
      rule(
        baseline + style.face.underline_offset_pt(style.size) + thickness / 2.0,
        thickness,
        ink,
      )
      if alpha != style.alpha {
        ops.push(Alpha(style.alpha, style.alpha))
      }
    }
  }
  if style.source.strikethrough is Some(kind) && kind != StNoStrike {
    let (offset, thickness) = style.face.strikeout_metrics_pt(style.size)
    let y = baseline - offset
    if kind == StDouble {
      rule(y - thickness, thickness, style.color)
      rule(y + thickness, thickness, style.color)
    } else {
      rule(y, thickness, style.color)
    }
  }
}
