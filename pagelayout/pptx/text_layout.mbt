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
  origin_x~ : Double,
  origin_y~ : Double,
) -> Unit raise {
  guard width > 0.0 &&
    (style.underline || style.source.strikethrough is Some(StSingle | StDouble)) else {
    return
  }
  // PowerPoint places the two ends on the text grid, independently of
  // sub-point glyph advances. Snap relative to the inset, so the shape
  // position, cell margins and anchor remain precise. Adjacent runs with
  // different paint share a boundary. Keep very short marks visible.
  let office_metrics = style.line_metrics().nominal
  let (start, end, baseline) = if office_metrics {
    let left = origin_x + (x - origin_x).round()
    let right = origin_x + (x + width - origin_x).round()
    let y = origin_y + (baseline - origin_y).round()
    if right > left {
      (left, right, y)
    } else {
      (x, x + width, y)
    }
  } else {
    (x, x + width, baseline)
  }
  fn rule(y : Double, thickness : Double, ink : @pagelayout.Color) -> Unit {
    ops.push(
      Path({
        segments: [MoveTo(start, y), LineTo(end, y)],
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
  // Snap the top and thickness independently. Keep sub-point rules on
  // small text and full precision for non-Office faces.
  fn snapped(value : Double) -> Double {
    if office_metrics && value >= 0.5 {
      value.round()
    } else {
      value
    }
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
      // Carlito's post table puts a heavier rule higher than Calibri's.
      // The bundled face substitutes the glyphs, not the link decoration.
      let (offset, weight) = if style.calibri_layout &&
        style.face.family == "Carlito" {
        (style.size * 232 / 2048, style.size * 134 / 2048)
      } else {
        (
          style.face.underline_offset_pt(style.size),
          style.face.underline_width_pt(style.size),
        )
      }
      let thickness = match line.bind(stroke => stroke.width) {
        Some(width) => {
          let points = emu(width)
          if points < 1 {
            points
          } else {
            snapped(points)
          }
        }
        None => snapped(weight)
      }
      if alpha != style.alpha {
        ops.push(Alpha(style.alpha, alpha))
      }
      // Klee's post table places the underline closer to the baseline
      // than PowerPoint's ideographic clearance. Use the same minimum
      // clearance for a registered face and for its local SVG fallback.
      let offset = if style.font.family == "Klee" {
        @cmp.maximum(offset, 0.1 * style.size)
      } else {
        offset
      }
      rule(baseline + snapped(offset) + thickness / 2.0, thickness, ink)
      if alpha != style.alpha {
        ops.push(Alpha(style.alpha, style.alpha))
      }
    }
  }
  if style.source.strikethrough is Some(kind) && kind != StNoStrike {
    let (offset, weight) = style.face.strikeout_metrics_pt(style.size)
    let thickness = snapped(weight)
    // The fallback ideographs keep the Klee advance, but Noto's higher
    // strike would cut through the upper half of a locally drawn glyph.
    let top = if style.font.family == "Klee" &&
      style.face.family == "Noto Sans SC" {
      0.29 * style.size
    } else {
      offset + weight / 2
    }
    let y = baseline - snapped(top) + thickness / 2
    if kind == StDouble {
      rule(y - thickness, thickness, style.color)
      rule(y + thickness, thickness, style.color)
    } else {
      rule(y, thickness, style.color)
    }
  }
}
