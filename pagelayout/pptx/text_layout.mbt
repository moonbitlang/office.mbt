///|
/// Prefer word spaces. On unspaced CJK lines, expand only legal boundaries
/// between ideographs, including across run changes. Advances are indexed by
/// UTF-16 code unit and a supplementary character's width is on its lead.
fn justify_line(
  context : SlideContext,
  text : String,
  spans : Array[TextSpan],
  advances : Array[Double],
  start : Int32,
  end : Int32,
  slack : Double,
) -> Unit {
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
  ops : Array[@pagelayout.GraphicOp],
  style : TextStyle,
  x : Double,
  baseline : Double,
  width : Double,
) -> Unit {
  guard width > 0.0 else { return }
  fn rule(y : Double, thickness : Double) -> Unit {
    ops.push(
      Path({
        segments: [MoveTo(x, y), LineTo(x + width, y)],
        fill: None,
        fill_rule: NonZero,
        stroke: Some(Solid(style.color)),
        stroke_style: {
          ..@pagelayout.StrokeStyle::default(),
          width: Width(thickness),
        },
      }),
    )
  }
  if style.underline {
    let thickness = style.face.underline_width_pt(style.size)
    rule(
      baseline + style.face.underline_offset_pt(style.size) + thickness / 2.0,
      thickness,
    )
  }
  if style.source.strikethrough is Some(kind) && kind != StNoStrike {
    let (offset, thickness) = style.face.strikeout_metrics_pt(style.size)
    let y = baseline - offset
    if kind == StDouble {
      rule(y - thickness, thickness)
      rule(y + thickness, thickness)
    } else {
      rule(y, thickness)
    }
  }
}
