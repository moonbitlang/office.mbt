///|
priv struct ColumnView {
  project : (Double, Double, Double) -> (Double, Double)
  depth : Double
  near : Double
  far : Double
  top_light : Double
  side_light : Double
}

///|
/// Estimated front edge weight of a default 3D plot in Office exports.
fn projected_axis_width(size : Double) -> Double {
  size * 0.09
}

///|
/// Project all faces, axes and category labels through the same camera.
/// The value axis and category axis meet on the front of the plot at z=0.
/// Positive z recedes into the slide, in local points.
fn column_view(
  frame : PlotBox,
  spec : @xml.XmlElement?,
  bar_width : Double,
  depth_gap : Double,
) -> ColumnView raise {
  fn option(name : String, fallback : Int32) -> Int32 {
    spec
    .bind(v => child(v, name))
    .bind(e => attribute(e, "val"))
    .bind(@oxml.parse_signed_int)
    .unwrap_or(fallback)
  }
  let pitch = option("rotX", 15)
  let yaw = option("rotY", 20)
  guard pitch >= 0 && pitch < 90 && yaw >= 0 && yaw < 90 && bar_width > 0 else {
    raise Unsupported("unsupported three-dimensional chart viewpoint")
  }
  let rx = pitch.to_double() * @math.PI / 180
  let ry = yaw.to_double() * @math.PI / 180
  let sx = @math.sin(rx)
  let cx = @math.cos(rx)
  let sy = @math.sin(ry)
  let cy = @math.cos(ry)
  let w = frame.width
  // Include the two half strokes in the nominal height used by the
  // camera. Fit the projection back to the axis centrelines below.
  let h = frame.height + projected_axis_width(frame.size)
  // gapDepth is a percentage of one bar's depth. Centre the cluster
  // between the front and rear axes, sharing its unused depth equally.
  let bar_depth = bar_width *
    option("depthPercent", 100).clamp(min=20, max=2000).to_double() /
    100
  let d = bar_depth * (1 + depth_gap)
  let near = (d - bar_depth) / 2
  let perspective = option("perspective", 30).clamp(min=0, max=240).to_double()
  let skew = if option("rAngAx", 1) != 0 {
    0.0
  } else {
    let extent = @cmp.maximum(w * cy + d * sy, h * cx + (w * sy + d * cy) * sx)
    // Estimate the field of view over the labelled plot, including
    // the half labels above and below the outermost value ticks.
    let span = extent + 2 * chart_label_half_height(frame.size)
    2 * @math.tan(perspective * @math.PI / 720) / span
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
  fn project(x : Double, y : Double, z : Double) -> (Double, Double) {
    let (u, v) = rotate(x - frame.left, (y - frame.top) / frame.height * h, z)
    (
      frame.left + (u - min_x) * w / (max_x - min_x),
      frame.top + (v - min_y) * frame.height / (max_y - min_y),
    )
  }
  // Approximate the Office lighting with ambient and diffuse components.
  // Keep the series colour on the front, and vary the other two faces
  // with the viewing angles and a key light above the camera.
  let light = @cmp.minimum(@math.PI / 2, rx + @math.PI / 12)
  {
    project,
    depth: d,
    near,
    far: near + bar_depth,
    top_light: 0.50 + 0.50 * @math.sin(light),
    side_light: 0.48 + 0.52 * @math.cos(light) * sy,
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
    Some(view) => (view.project)(x, y, z)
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
  guard box.view is Some(view) else {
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
  let a = box.position(l, top, z=view.near)
  let b = box.position(r, top, z=view.near)
  let c = box.position(r, base, z=view.near)
  let d = box.position(l, base, z=view.near)
  let f = box.position(r, top, z=view.far)
  // Extend the opaque backing up to the far corner. The top and side
  // cover both triangles on either side of b–f, so their antialiased
  // inner edges blend against the column instead of the page.
  face(a, f, c, d, ink)
  face(a, box.position(l, top, z=view.far), f, b, shade(view.top_light))
  face(b, f, box.position(r, base, z=view.far), c, shade(view.side_light))
}

///|
/// Clustered columns occupy a single band in depth. Its far boundary
/// is the end of the right-hand floor edge, even under perspective.
fn chart_series_tick(
  ops : Array[@pagelayout.GraphicOp],
  box : PlotBox,
  spec : @chart.AxisCore,
) -> Unit {
  guard box.view is Some(view) else { return }
  let (x, y) = box.position(box.left + box.width, box.bottom(), z=view.depth)
  let ticks = []
  axis_tick(ticks, x, y, 1, 0, box.size, spec.major_tick_mark)
  if spec.major_tick_mark == Some(NoTick) {
    axis_tick(ticks, x, y, 1, 0, box.size, spec.minor_tick_mark, minor=true)
  }
  vector_path(ops, ticks, stroke=@pagelayout.black, thickness=box.size * 0.05)
}
