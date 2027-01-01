///|
/// An arc is split into at most four cubic segments. Reversing the inner
/// arc of a doughnut leaves the centre unpainted on any slide background.
fn sector(
  cx : Double,
  cy : Double,
  radius : Double,
  hole : Double,
  start : Double,
  end : Double,
) -> Array[@pagelayout.PathSegment] {
  let path : Array[@pagelayout.PathSegment] = []
  fn arc(r : Double, a : Double, b : Double) {
    let n = @cmp.maximum(1, ((b - a).abs() / (@math.PI / 2)).ceil().to_int())
    let step = (b - a) / n.to_double()
    let k = r * 4.0 / 3.0 * @math.tan(step / 4)
    let x = cx + r * @math.cos(a)
    let y = cy + r * @math.sin(a)
    path.push(if path.is_empty() { MoveTo(x, y) } else { LineTo(x, y) })
    for i in 0..<n {
      let t = a + i.to_double() * step
      let u = t + step
      let ex = cx + r * @math.cos(u)
      let ey = cy + r * @math.sin(u)
      path.push(
        CurveTo(
          cx + r * @math.cos(t) - k * @math.sin(t),
          cy + r * @math.sin(t) + k * @math.cos(t),
          ex + k * @math.sin(u),
          ey - k * @math.cos(u),
          ex,
          ey,
        ),
      )
    }
  }
  arc(radius, start, end)
  if hole > 0 {
    arc(radius * hole, end, start)
  } else {
    path.push(LineTo(cx, cy))
  }
  path.push(Close)
  path
}

///|
fn draw_pie(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  plot : PlotData,
  box : PlotBox,
) -> Unit raise {
  let series = plot.series[0]
  let weights = series.values.map(v => v.abs())
  let cy = box.top + box.height / 2
  let total = weights.fold(init=0.0, (a, b) => a + b)
  guard total > 0 else { raise Unsupported("empty pie chart") }
  fn pie(
    cx : Double,
    radius : Double,
    hole : Double,
    start : Double,
    weights : Array[Double],
    sum : Double,
    first : Int32,
    combined : Bool,
  ) -> Unit raise {
    let mut a = start
    for i, value in weights {
      let b = a + 2 * @math.PI * value / sum
      if b <= a {
        continue
      }
      let other = combined && i + 1 == weights.length()
      let index = if other { series.values.length() } else { first + i }
      let ink = if plot.vary {
        chart_color(context, index)
      } else {
        series.color
      }
      vector_path(ops, sector(cx, cy, radius, hole, a, b), fill=ink)
      if !other {
        let dist = radius * (0.58 + 0.42 * hole)
        let middle = (a + b) / 2
        chart_label(
          context,
          ops,
          plot,
          series,
          index,
          ink,
          cx + dist * @math.cos(middle),
          cy + dist * @math.sin(middle),
          radius,
          box.size,
          total~,
        )
      }
      a = b
    }
  }
  match plot.kind {
    Pie(hole~, angle~) =>
      pie(
        box.left + box.width / 2,
        @cmp.minimum(box.width, box.height) / 2,
        hole,
        (angle - 90) * @math.PI / 180,
        weights,
        total,
        0,
        false,
      )
    SplitPie(count~, scale~, gap~) => {
      guard count > 0 && count < weights.length() else {
        raise Unsupported("invalid pie split")
      }
      let split = weights.length() - count
      let main = weights[:split].to_owned()
      let second = weights[split:].to_owned()
      let rest = second.fold(init=0.0, (a, b) => a + b)
      guard rest > 0 else { raise Unsupported("empty secondary pie") }
      main.push(rest)
      let radius = @cmp.minimum(
        box.height / (2 * @cmp.maximum(1.0, scale)),
        box.width / (2 + 2 * scale + gap),
      )
      let cx = box.left + box.width / 2
      pie(
        cx - radius * (scale + gap / 2),
        radius,
        0,
        @math.PI * rest / total,
        main,
        total,
        0,
        true,
      )
      pie(
        cx + radius * (1 + gap / 2),
        radius * scale,
        0,
        @math.PI * rest / total,
        second,
        rest,
        split,
        false,
      )
    }
    _ => raise Unsupported("invalid pie type")
  }
}

///|
fn draw_radar(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  plot : PlotData,
  box : PlotBox,
  style : @chart.RadarStyle,
  axis : PlotScale,
) -> Unit raise {
  let categories = plot.series[0].categories
  guard categories.length() >= 3 else {
    raise Unsupported("insufficient radar axes")
  }
  let cx = box.left + box.width / 2
  let cy = box.top + box.height / 2
  let radius = @cmp.minimum(box.width, box.height) * 0.37
  fn project(i : Int32, r : Double) -> (Double, Double) {
    let a = i.to_double() * 2 * @math.PI / categories.length().to_double()
    (cx + r * @math.sin(a), cy - r * @math.cos(a))
  }
  let ticks = axis.ticks()
  for i, category in categories {
    let (x, y) = project(i, radius)
    let (tx, ty) = project(i, radius + box.size * 1.1)
    let path : Array[@pagelayout.PathSegment] = [MoveTo(cx, cy), LineTo(x, y)]
    for v in ticks {
      let (px, py) = project(i, radius * axis.unit(v))
      let dx = (cy - y) / radius * 2.0
      let dy = (x - cx) / radius * 2.0
      path.push(MoveTo(px - dx, py - dy))
      path.push(LineTo(px + dx, py + dy))
      if i == 0 {
        vector_label(
          context,
          ops,
          tick_text(v),
          px - 5,
          py + 3,
          box.size,
          @pagelayout.black,
          anchor=1,
        )
      }
    }
    vector_path(ops, path, stroke=@pagelayout.black, thickness=0.65)
    let anchor = if (tx - cx).abs() < 1 {
      0.5
    } else if tx > cx {
      0.0
    } else {
      1.0
    }
    vector_label(
      context,
      ops,
      category,
      tx,
      ty + box.size * 0.33,
      box.size,
      @pagelayout.black,
      anchor~,
      max_width=if anchor == 0.5 {
        radius
      } else {
        box.width / 2 - (tx - cx).abs()
      },
    )
  }
  for k, series in plot.series {
    let path : Array[@pagelayout.PathSegment] = []
    for i, v in series.values {
      let (x, y) = project(i, radius * axis.unit(v))
      path.push(if i == 0 { MoveTo(x, y) } else { LineTo(x, y) })
      if style == Marker {
        marker_path(ops, k, x, y, box.size * 0.3, series.color)
      }
      chart_label(
        context,
        ops,
        plot,
        series,
        i,
        series.color,
        x,
        y,
        radius,
        box.size,
      )
    }
    path.push(Close)
    let fill = if style == Filled { Some(series.color) } else { None }
    vector_path(
      ops,
      path,
      fill?,
      stroke=series.color,
      thickness=1.1,
      alpha=if style == Filled { 0.65 } else { 1.0 },
    )
  }
}
