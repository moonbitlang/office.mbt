///|
/// Project all faces, axes and category labels through the same camera.
/// The value axis and category axis meet on the front of the plot at z=0.
/// Positive z recedes into the slide, in local points.
fn column_view(
  frame : PlotBox,
  spec : @xml.XmlElement?,
  slots : Int32,
) -> ((Double, Double, Double) -> (Double, Double)) raise {
  fn option(name : String, fallback : Int32) -> Int32 {
    spec
    .bind(v => child(v, name))
    .bind(e => attribute(e, "val"))
    .bind(@oxml.parse_signed_int)
    .unwrap_or(fallback)
  }
  let pitch = option("rotX", 15)
  let yaw = option("rotY", 20)
  guard pitch >= 0 && pitch < 90 && yaw >= 0 && yaw < 90 && slots > 0 else {
    raise Unsupported("unsupported three-dimensional chart viewpoint")
  }
  let rx = pitch.to_double() * @math.PI / 180
  let ry = yaw.to_double() * @math.PI / 180
  let sx = @math.sin(rx)
  let cx = @math.cos(rx)
  let sy = @math.sin(ry)
  let cy = @math.cos(ry)
  let w = frame.width
  let h = frame.height
  let d = w / slots.to_double()
  let perspective = option("perspective", 30).clamp(min=0, max=240).to_double()
  let skew = if option("rAngAx", 1) != 0 {
    0.0
  } else {
    2 * @math.tan(perspective * @math.PI / 720) / @cmp.maximum(w, h)
  }
  // The perspective denominator is affine over the plot volume. Its
  // minimum is at the nearest corner for the accepted range of angles.
  guard (cx * (w * sy + d * cy) + h * sx) * skew / 2 < 1.0 - 1.0e-6 else {
    raise Unsupported("chart viewpoint intersects the plot")
  }
  fn rotate(x : Double, y : Double, z : Double) -> (Double, Double) {
    let u = x - w / 2
    let v = y - h / 2
    let t = z - d / 2
    let depth = u * sy - t * cy
    let factor = 1.0 - (depth * cx - v * sx) * skew
    ((u * cy + t * sy) / factor, (v * cx + depth * sx) / factor)
  }
  let mut min_x = 0.0
  let mut max_x = 0.0
  let mut min_y = 0.0
  let mut max_y = 0.0
  for x in [0.0, w] {
    for y in [0.0, h] {
      for z in [0.0, d] {
        let (u, v) = rotate(x, y, z)
        min_x = @cmp.minimum(min_x, u)
        max_x = @cmp.maximum(max_x, u)
        min_y = @cmp.minimum(min_y, v)
        max_y = @cmp.maximum(max_y, v)
      }
    }
  }
  guard max_x > min_x &&
    max_y > min_y &&
    is_finite(max_x - min_x) &&
    is_finite(max_y - min_y) else {
    raise Unsupported("degenerate three-dimensional chart viewpoint")
  }
  (x, y, z) => {
    let (u, v) = rotate(x - frame.left, y - frame.top, z)
    (
      frame.left + (u - min_x) * w / (max_x - min_x),
      frame.top + (v - min_y) * h / (max_y - min_y),
    )
  }
}

///|
fn PlotBox::position(
  self : PlotBox,
  x : Double,
  y : Double,
  z~ : Double = 0,
) -> (Double, Double) {
  match self.view {
    Some(f) => f(x, y, z)
    None => (x, y)
  }
}

///|
fn chart_bar(
  ops : Array[@pagelayout.GraphicOp],
  box : PlotBox,
  x : Double,
  bottom : Double,
  w : Double,
  h : Double,
  ink : @pagelayout.Color,
) -> Unit {
  if h == 0 {
    return
  }
  let top = @cmp.minimum(bottom - h, bottom)
  let base = top + h.abs()
  let l = x - w / 2
  let r = l + w
  if box.view is None {
    vector_path(ops, [Rectangle(l, top, w, h.abs())], fill=ink)
    return
  }
  fn shade(k : Double) -> @pagelayout.Color {
    {
      r: (ink.r.to_double() * k).round().to_int(),
      g: (ink.g.to_double() * k).round().to_int(),
      b: (ink.b.to_double() * k).round().to_int(),
    }
  }
  fn face(
    a : (Double, Double),
    b : (Double, Double),
    c : (Double, Double),
    d : (Double, Double),
    color : @pagelayout.Color,
  ) {
    vector_path(
      ops,
      [
        MoveTo(a.0, a.1),
        LineTo(b.0, b.1),
        LineTo(c.0, c.1),
        LineTo(d.0, d.1),
        Close,
      ],
      fill=color,
    )
  }
  let a = box.position(l, top)
  let b = box.position(r, top)
  let c = box.position(r, base)
  let d = box.position(l, base)
  let f = box.position(r, top, z=w)
  face(a, b, c, d, ink)
  face(a, box.position(l, top, z=w), f, b, shade(0.88))
  face(b, f, box.position(r, base, z=w), c, shade(0.67))
}
