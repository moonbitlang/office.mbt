///|
priv struct PlotScale {
  low : Double
  high : Double
  step : Double
  reversed : Bool
}

///|
fn PlotScale::unit(self : PlotScale, value : Double) -> Double {
  let t = (value - self.low) / (self.high - self.low)
  if self.reversed {
    1 - t
  } else {
    t
  }
}

///|
fn PlotScale::ticks(self : PlotScale) -> Array[Double] {
  let n = ((self.high - self.low) / self.step + 0.000001)
    .to_int()
    .clamp(min=0, max=100)
  Array::makei(n + 1, i => self.low + self.step * i.to_double())
}

///|
fn tick_text(value : Double) -> String {
  let rounded = (value * 1.0e8).round() / 1.0e8
  if rounded == 0 && value.abs() < 1.0e-14 {
    "0"
  } else if rounded == 0 {
    value.to_string()
  } else {
    rounded.to_string()
  }
}

///|
fn scale_number(raw : String) -> Double raise {
  let v = @string.parse_double(raw) catch {
    _ => raise Unsupported("invalid chart scale")
  }
  guard is_finite(v) && v.abs() < 1.0e28 else {
    raise Unsupported("invalid chart scale")
  }
  v
}

///|
/// Choose a readable tick interval, then honour explicit axis bounds. Use
/// the series' axis IDs, so a combination plot does not share unlike units.
fn plot_scale(
  data : Array[Double],
  axis : @chart.AxisCore?,
  stock~ : Bool = false,
  horizontal~ : Bool = false,
  pad~ : Bool = true,
) -> PlotScale raise {
  guard data.get(0) is Some(first) else {
    raise Unsupported("empty chart axis")
  }
  let mut low = first
  let mut high = first
  for number in data {
    low = @cmp.minimum(low, number)
    high = @cmp.maximum(high, number)
  }
  let limits = axis.bind(a => a.scaling)
  guard limits.bind(s => s.log_base) is None else {
    raise Unsupported("logarithmic chart axis")
  }
  let min = limits.bind(s => s.min).map(scale_number)
  let max = limits.bind(s => s.max).map(scale_number)
  let range = high - low
  if stock && range > 0 {
    low = low - range * 0.35
    high = high + range * 0.1
  } else {
    low = @cmp.minimum(0.0, low)
    high = @cmp.maximum(0.0, high)
    if pad {
      high *= 1.05
      low *= 1.05
    }
  }
  low = min.unwrap_or(low)
  high = max.unwrap_or(high)
  if high == 0 && low == 0 && max is None {
    high = 1.0
  }
  let span = high - low
  guard span > 1.0e-20 else { raise Unsupported("degenerate chart axis") }
  let raw = span / (if stock { 6.0 } else { 10.0 })
  let base = @math.pow(10, @math.log10(raw).floor())
  let mut step = base * 10
  for m in [1.0, 2.0, 5.0, 10.0] {
    if m * base >= raw * 0.999999 {
      step = m * base
      break
    }
  }
  if horizontal && step < 1 && data.iter().all(n => n == n.floor()) {
    step = 1
  }
  if axis is Some(axis) {
    for ext in axis.extension {
      if ext.name.local_name == "majorUnit" && attribute(ext, "val") is Some(s) {
        step = scale_number(s)
      }
    }
  }
  guard step > 0 && span / step <= 100 else {
    raise Unsupported("chart tick interval")
  }
  if min is None {
    low = (low / step).floor() * step
  }
  if max is None {
    high = (high / step).ceil() * step
  }
  guard high > low && is_finite(low) && is_finite(high) else {
    raise Unsupported("degenerate chart axis")
  }
  {
    low,
    high,
    step,
    reversed: limits.bind(s => s.orientation) == Some(MaxMin),
  }
}

///|
priv struct PlotBox {
  left : Double
  top : Double
  width : Double
  height : Double
  size : Double
  view : ColumnView?
}

///|
fn PlotBox::y(self : PlotBox, axis : PlotScale, value : Double) -> Double {
  self.top + (1.0 - axis.unit(value)) * self.height
}

///|
fn PlotBox::bottom(self : PlotBox) -> Double {
  self.top + self.height
}

///|
fn PlotBox::x(self : PlotBox, index : Int32, count : Int32) -> Double {
  self.left + self.width * (index.to_double() + 0.5) / count.to_double()
}

///|
/// PowerPoint draws a cross tick for an unspecified axis in these
/// charts. Pass an outward unit vector so explicit inside/outside ticks
/// follow the correct side for a second value axis or a radar spoke.
fn axis_tick(
  path : Array[@pagelayout.PathSegment],
  x : Double,
  y : Double,
  dx : Double,
  dy : Double,
  size : Double,
  mark : @chart.TickMark?,
  minor~ : Bool = false,
) -> Unit {
  if mark == Some(NoTick) {
    return
  }
  let length = size * (if minor { 0.24 } else { 0.3173 })
  let inward = if mark == Some(Out) { 0.0 } else { length }
  let outward = if mark == Some(In) { 0.0 } else { length }
  path.push(MoveTo(x - inward * dx, y - inward * dy))
  path.push(LineTo(x + outward * dx, y + outward * dy))
}

///|
/// Do not overprint a major tick with a coincident minor tick. Like
/// majorUnit, an authored minorUnit must be positive and bounded.
fn PlotScale::minor_ticks(
  self : PlotScale,
  spec : @chart.AxisCore,
) -> Array[Double] raise {
  if spec.minor_tick_mark == Some(NoTick) {
    return []
  }
  let mut step = self.step / 5
  for e in spec.extension {
    if e.name.local_name == "minorUnit" && attribute(e, "val") is Some(s) {
      step = scale_number(s)
    }
  }
  let span = self.high - self.low
  guard step > 0 && span / step <= 510 else {
    raise Unsupported("chart minor tick interval")
  }
  let ticks = []
  let count = (span / step + 0.000001).to_int()
  for i in 0..<=count {
    let delta = i.to_double() * step
    let k = delta / self.step
    if spec.major_tick_mark == Some(NoTick) || (k - k.round()).abs() > 0.000001 {
      ticks.push(self.low + delta)
    }
  }
  ticks
}

///|
/// Distance from the value axis to the adjacent label edge, in points.
/// Keep the outer frame calculation and both label anchors in sync.
fn axis_label_gap(size : Double) -> Double {
  size * 0.928
}

///|
/// Approximate capital height of the default chart typeface. Use the
/// same metric for category captions and for clearance on radar axes.
fn chart_cap_height(size : Double) -> Double {
  size * 0.63
}

///|
fn chart_category_band(size : Double) -> Double {
  size * 1.395
}

///|
/// In projected charts and on radar spokes the centre of the label
/// box sits on the value tick. Use the same half-height for the camera.
fn chart_label_half_height(size : Double) -> Double {
  size * 0.39
}

///|
fn chart_axes(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  box : PlotBox,
  axis : PlotScale,
  spec : @chart.AxisCore,
) -> Unit raise {
  let s = box.size
  let right = spec.ax_pos == Some(Right)
  let dir = if right { 1.0 } else { -1.0 }
  let x = box.left + (if right { box.width } else { 0 })
  let (x0, y0) = box.position(x, box.top)
  let (x1, y1) = box.position(x, box.bottom())
  let edge : Array[@pagelayout.PathSegment] = [MoveTo(x0, y0), LineTo(x1, y1)]
  let lines = if box.view is Some(_) {
    // The projected outline is heavier than the overlaid 2D ticks.
    vector_path(
      ops,
      edge,
      stroke=@pagelayout.black,
      thickness=projected_axis_width(s),
    )
    []
  } else {
    edge
  }
  let guides = []
  for tick in axis.ticks() {
    let y = box.y(axis, tick)
    if spec.major_gridlines is Some(_) {
      let (l, t) = box.position(box.left, y)
      let (r, b) = box.position(box.left + box.width, y)
      guides.push(@pagelayout.PathSegment::MoveTo(l, t))
      guides.push(LineTo(r, b))
    }
    let (px, py) = box.position(x, y)
    axis_tick(lines, px, py, dir, 0, s, spec.major_tick_mark)
    if spec.tick_lbl_pos != Some(NoLbl) {
      chart_caption(
        context,
        ops,
        tick_text(tick),
        px + dir * axis_label_gap(s),
        py +
        (if box.view is Some(_) {
          chart_label_half_height(s)
        } else {
          s * 0.31
        }),
        s,
        @pagelayout.black,
        anchor=if right { 0 } else { 1 },
      )
    }
  }
  for v in axis.minor_ticks(spec) {
    let (px, py) = box.position(x, box.y(axis, v))
    axis_tick(lines, px, py, dir, 0, s, spec.minor_tick_mark, minor=true)
  }
  vector_path(ops, guides, stroke={ r: 213, g: 213, b: 213, }, thickness=0.5)
  vector_path(ops, lines, stroke=@pagelayout.black, thickness=s * 0.05)
}

///|
fn chart_categories(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  box : PlotBox,
  categories : Array[String],
  horizontal : PlotScale?,
  spec : @chart.AxisCore,
) -> Unit raise {
  let y = box.bottom()
  let s = box.size
  let (l, t) = box.position(box.left, y)
  let (r, b) = box.position(box.left + box.width, y)
  let edge : Array[@pagelayout.PathSegment] = [MoveTo(l, t), LineTo(r, b)]
  let lines = if box.view is Some(view) {
    let z = view.depth
    let (right, back) = box.position(box.left + box.width, y, z~)
    let (left, far) = box.position(box.left, y, z~)
    // PowerPoint renders the exposed front and side axes at twice
    // the weight of the edges behind the columns.
    vector_path(
      ops,
      [MoveTo(right, back), LineTo(left, far), LineTo(l, t)],
      stroke=@pagelayout.black,
      thickness=projected_axis_width(s) / 2,
    )
    edge.push(LineTo(right, back))
    vector_path(
      ops,
      edge,
      stroke=@pagelayout.black,
      thickness=projected_axis_width(s),
    )
    []
  } else {
    edge
  }
  fn tick(x : Double, minor : Bool) {
    let (x, y) = box.position(x, y)
    let mark = if minor { spec.minor_tick_mark } else { spec.major_tick_mark }
    axis_tick(lines, x, y, 0, 1, s, mark, minor~)
  }
  let labels = spec.tick_lbl_pos != Some(NoLbl)
  // The flat axis leaves one em before the cap line. Projected
  // labels are centred on the line below the category band instead.
  let offset = if box.view is Some(_) {
    chart_category_band(s) + chart_label_half_height(s)
  } else {
    s + chart_cap_height(s)
  }
  match horizontal {
    Some(axis) => {
      for t in axis.ticks() {
        let x = box.left + axis.unit(t) * box.width
        tick(x, false)
        if labels {
          chart_caption(
            context,
            ops,
            tick_text(t),
            x,
            y + offset,
            s,
            @pagelayout.black,
            anchor=0.5,
          )
        }
      }
      for v in axis.minor_ticks(spec) {
        tick(box.left + axis.unit(v) * box.width, true)
      }
    }
    None => {
      let slot = box.width / categories.length().to_double()
      let stride = @cmp.maximum(1, (s * 1.8 / slot).ceil().to_int())
      for i, category in categories {
        // A between-categories axis has a major tick at each boundary
        // and a minor tick at the centre. Label thinning affects neither.
        let centre = box.x(i, categories.length())
        tick(box.left + slot * i.to_double(), false)
        tick(centre, true)
        if labels && i % stride == 0 {
          let (px, py) = box.position(centre, y)
          chart_caption(
            context,
            ops,
            category,
            px,
            py + offset,
            s,
            @pagelayout.black,
            anchor=0.5,
            max_width=slot * stride.to_double() * 0.92,
          )
        }
      }
      tick(box.left + box.width, false)
    }
  }
  vector_path(ops, lines, stroke=@pagelayout.black, thickness=s * 0.05)
}

///|
/// A chart can store its axes in any order. Resolve categories, values
/// and depth by ID and type, then check that they describe the same plot.
fn resolve_plot_axes(
  plot : PlotData,
  axes : Map[Int32, @chart.Axis],
) -> PlotData raise {
  guard !(plot.kind is (Pie(..) | SplitPie(..))) else { return plot }
  let depth = plot.kind is Columns(depth_gap=Some(_), ..)
  let xy = plot.kind is (Scatter(_) | Bubbles(..))
  let pair = []
  let mut z = None
  for id in plot.axes {
    guard axes.get(id) is Some(axis) else {
      raise Unsupported("missing chart axis")
    }
    match axis {
      SerAx(core) if depth && z is None => z = Some(core)
      _ => pair.push(axis)
    }
  }
  guard pair is [first, second] else { raise Unsupported("invalid chart axes") }
  let (x, y) = match (first, second) {
    (CatAx(x), ValAx(y)) | (ValAx(y), CatAx(x)) if !xy => (x, y)
    (ValAx(a), ValAx(b)) if xy =>
      if b.ax_pos is Some(Bottom | Top) && !(a.ax_pos is Some(Bottom | Top)) {
        (b, a)
      } else {
        (a, b)
      }
    _ => raise Unsupported("incompatible chart axes")
  }
  guard x.ax_id != y.ax_id &&
    x.cross_ax.unwrap_or(y.ax_id) == y.ax_id &&
    y.cross_ax.unwrap_or(x.ax_id) == x.ax_id &&
    z.bind(a => a.cross_ax).unwrap_or(y.ax_id) == y.ax_id else {
    raise Unsupported("inconsistent chart axis references")
  }
  if !xy && x.scaling.bind(s => s.orientation) == Some(MaxMin) {
    raise Unsupported("reversed chart categories")
  }
  { ..plot, axes: [x.ax_id, y.ax_id], series_axis: z, }
}
