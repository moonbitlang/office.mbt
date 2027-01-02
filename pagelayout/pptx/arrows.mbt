///|
/// DrawingML starts at headEnd. Use the first and last non-zero tangent
/// in the local path, before flips and rotations are applied.
fn draw_arrows(
  ops : Array[@pagelayout.GraphicOp],
  segments : Array[@pagelayout.PathSegment],
  stroke : @oxml.Stroke,
  ink : @pagelayout.Paint,
  alpha : Double,
  unit : Double,
) -> Unit {
  let mut point = None
  let mut first = None
  let mut last = None
  fn extend_to(x : Double, y : Double) -> Unit {
    if point is Some((px, py)) && (x != px || y != py) {
      if first is None {
        first = Some((px, py, x, y))
      }
      last = Some((x, y, px, py))
    }
    point = Some((x, y))
  }
  for segment in segments {
    match segment {
      MoveTo(x, y) => point = Some((x, y))
      LineTo(x, y) => extend_to(x, y)
      CurveTo(x1, y1, x2, y2, x, y) => {
        extend_to(x1, y1)
        extend_to(x2, y2)
        extend_to(x, y)
      }
      Rectangle(_, _, _, _) | Close => return
    }
  }
  fn extent(size : @oxml.ArrowSize?) -> Double {
    // Retain a visible marker on thin connectors without widening the line.
    @cmp.maximum(unit, 2.0) *
    (match size {
      Some(SizeSmall) => 2.0
      Some(SizeLarge) => 5.0
      _ => 3.0
    })
  }
  for (marker, direction) in [(stroke.head_end, first), (stroke.tail_end, last)] {
    guard marker is Some(marker) &&
      marker.arrow_type != ArrowNone &&
      direction is Some((x, y, to_x, to_y)) else {
      continue
    }
    let dx = to_x - x
    let dy = to_y - y
    let norm = (dx * dx + dy * dy).sqrt()
    guard norm > 0 && is_finite(norm) else { continue }
    let u = dx / norm
    let v = dy / norm
    let length = extent(marker.length)
    let half = extent(marker.width) / 2
    let lx = x + length * u
    let ly = y + length * v
    let a = half * v
    let b = half * u
    let open = marker.arrow_type == ArrowArrow
    let path : Array[@pagelayout.PathSegment] = match marker.arrow_type {
      ArrowNone => continue
      ArrowArrow =>
        [MoveTo(lx + a, ly - b), LineTo(x, y), LineTo(lx - a, ly + b)]
      ArrowTriangle =>
        [MoveTo(x, y), LineTo(lx + a, ly - b), LineTo(lx - a, ly + b), Close]
      ArrowStealth =>
        [
          MoveTo(x, y),
          LineTo(lx + a, ly - b),
          LineTo(x + u * length * 0.65, y + v * length * 0.65),
          LineTo(lx - a, ly + b),
          Close,
        ]
      ArrowDiamond =>
        [
          MoveTo(x, y),
          LineTo((x + lx) / 2 + a, (y + ly) / 2 - b),
          LineTo(lx, ly),
          LineTo((x + lx) / 2 - a, (y + ly) / 2 + b),
          Close,
        ]
      ArrowOval => {
        let points : Array[@pagelayout.PathSegment] = []
        for i in 0..<32 {
          let angle = i.to_double() * @math.PI / 16
          let t = (1.0 - @math.cos(angle)) * length / 2
          let px = x + u * t + a * @math.sin(angle)
          let py = y + v * t - b * @math.sin(angle)
          points.push(if i == 0 { MoveTo(px, py) } else { LineTo(px, py) })
        }
        points.push(Close)
        points
      }
    }
    ops.push(Alpha(alpha, alpha))
    ops.push(
      Path({
        segments: path,
        fill: if open {
          None
        } else {
          Some(ink)
        },
        stroke: if open {
          Some(ink)
        } else {
          None
        },
        stroke_style: {
          ..@pagelayout.StrokeStyle::default(),
          width: Width(unit),
          join: RoundJoin,
        },
        fill_rule: NonZero,
      }),
    )
  }
}
