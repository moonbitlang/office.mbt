///|
fn marker_path(
  ops : Array[@pagelayout.GraphicOp],
  index : Int32,
  x : Double,
  y : Double,
  r : Double,
  ink : @pagelayout.Color,
) -> Unit {
  match index % 6 {
    0 =>
      vector_path(
        ops,
        [
          MoveTo(x - r, y),
          LineTo(x, y - r),
          LineTo(x + r, y),
          LineTo(x, y + r),
          Close,
        ],
        fill=ink,
        stroke=ink,
        thickness=r / 6,
      )
    1 =>
      vector_path(
        ops,
        [Rectangle(x - r, y - r, r * 2, r * 2)],
        fill=ink,
        stroke=ink,
        thickness=r / 6,
      )
    2 =>
      vector_path(
        ops,
        [MoveTo(x - r, y + r), LineTo(x, y - r), LineTo(x + r, y + r), Close],
        fill=ink,
        stroke=ink,
        thickness=r / 6,
      )
    3 | 4 as kind => {
      let diagonals : Array[@pagelayout.PathSegment] = [
        MoveTo(x - r, y - r),
        LineTo(x + r, y + r),
        MoveTo(x - r, y + r),
        LineTo(x + r, y - r),
      ]
      if kind == 4 {
        diagonals.push(MoveTo(x, y - r))
        diagonals.push(LineTo(x, y + r))
      }
      vector_path(ops, diagonals, stroke=ink, thickness=r / 6)
    }
    _ => vector_ellipse(ops, x, y, r, r, fill=ink, stroke=ink, thickness=r / 6)
  }
}

///|
/// A line-series key is a sample of the series, including its stroke.
/// Keep the symbol and the label attached when the text has to shrink.
fn chart_key(
  ops : Array[@pagelayout.GraphicOp],
  kind : PlotKind,
  index : Int32,
  ink : @pagelayout.Color,
  left : Double,
  y : Double,
  size : Double,
  width : Double,
) -> Unit {
  match kind {
    Line(markers~, ..) => {
      vector_path(
        ops,
        [MoveTo(left, y), LineTo(left + width, y)],
        stroke=ink,
        thickness=size * 0.15,
      )
      if markers {
        marker_path(ops, index, left + width / 2, y, size * 0.3, ink)
      }
    }
    _ =>
      vector_path(
        ops,
        [Rectangle(left, y - size * 0.275, width, size * 0.55)],
        fill=ink,
      )
  }
}

///|
fn chart_label(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  plot : PlotData,
  series : Series,
  index : Int32,
  ink : @pagelayout.Color,
  x : Double,
  y : Double,
  width : Double,
  size : Double,
  total~ : Double = 0,
) -> Unit raise {
  guard plot.labels is Some(labels) else { return }
  let parts : Array[String] = []
  let value = series.values[index]
  if labels.show_ser_name.unwrap_or(true) && series.label != "" {
    parts.push(series.label)
  }
  if labels.show_cat_name.unwrap_or(true) {
    parts.push(
      if series.xs.is_empty() {
        series.categories[index]
      } else {
        tick_text(series.xs[index])
      },
    )
  }
  if labels.show_val.unwrap_or(true) {
    parts.push(tick_text(value))
  }
  if labels.show_percent == Some(true) && total > 0 {
    parts.push(tick_text((value / total * 100).round()) + "%")
  }
  if labels.show_bubble_size == Some(true) && series.sizes.get(index) is Some(n) {
    parts.push(tick_text(n))
  }
  guard !parts.is_empty() else { return }
  let text = parts.join(labels.separator.unwrap_or(", "))
  let label = measure_label(context, text, size, layout=ChartValue)
  let by = match labels.d_lbl_pos {
    Some(DLblTop | DLblOutEnd) => y - size * 0.5
    Some(DLblBottom | DLblInEnd) => y + size * 1.5
    _ => y + size * 0.39
  }
  let key = labels.show_legend_key.unwrap_or(true)
  let key_width = size * (if plot.kind is Line(..) { 1.92 } else { 0.55 })
  let reserve = if key { (key_width + size * 0.82).round() } else { 0.0 }
  let max_width = @cmp.maximum(size, width - reserve)
  let left = x + (reserve - @cmp.minimum(label.width, max_width)) / 2
  if key {
    chart_key(
      ops,
      plot.kind,
      series.order,
      ink,
      left - size * 0.48 - key_width,
      by - size * 0.39,
      size,
      key_width,
    )
  }
  label.draw(context, ops, left, by, max_width~)
}

///|
fn draw_series(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  plot : PlotData,
  box : PlotBox,
  axis : PlotScale,
  horizontal : PlotScale?,
) -> Unit raise {
  let scale = box.size / 10.0
  let bottom = box.y(axis, @cmp.minimum(axis.high, @cmp.maximum(0.0, axis.low)))
  let mut largest = 0.0
  for series in plot.series {
    for n in series.sizes {
      largest = @cmp.maximum(largest, n)
    }
  }
  let labels = []
  for k, series in plot.series {
    let markers = []
    let count = series.values.length()
    let slot = box.width / count.to_double()
    let points = series.values.mapi((i, v) => {
      let x = match horizontal {
        Some(xs) => box.left + xs.unit(series.xs[i]) * box.width
        None => box.x(i, count)
      }
      (x, box.y(axis, v))
    })
    if plot.kind is Area {
      let path : Array[@pagelayout.PathSegment] = [MoveTo(points[0].0, bottom)]
      for (x, y) in points {
        path.push(LineTo(x, y))
      }
      path.push(LineTo(points[count - 1].0, bottom))
      path.push(Close)
      vector_path(ops, path, fill=series.color)
    }
    for i, (x, y) in points {
      let ink = if plot.vary && !(plot.kind is Area) {
        chart_color(context, i)
      } else {
        series.color
      }
      let mut lx = x
      let mut ly = y
      match plot.kind {
        Columns(gap~, ..) => {
          // OOXML gapWidth is a percentage of one bar, not of the cluster.
          let w = slot / (plot.series.length().to_double() + gap)
          let group = w * plot.series.length().to_double()
          lx = x - group / 2 + (k.to_double() + 0.5) * w
          ly = @cmp.maximum(box.top, @cmp.minimum(box.bottom(), y))
          chart_bar(ops, box, lx, bottom, w, bottom - ly, ink)
          if plot.labels.bind(l => l.d_lbl_pos).unwrap_or(DLblCenter) ==
            DLblCenter {
            ly = (bottom + ly) / 2
          }
        }
        Bubbles(scale~, diameter~) if largest > 0 && series.sizes[i] > 0 => {
          let ratio = series.sizes[i] / largest
          let r = @cmp.minimum(box.width, box.height) *
            0.125 *
            scale *
            (if diameter { ratio } else { ratio.sqrt() })
          vector_ellipse(ops, x, y, r, r, fill=ink)
        }
        Line(..) | Scatter(_) | Stock => {
          let (line, marker, curve) = match plot.kind {
            Line(markers~, smooth~) => (true, markers, smooth)
            Scatter(style) =>
              (
                style != None_,
                style is (LineMarker | Marker | SmoothMarker),
                style is (Smooth | SmoothMarker | Marker),
              )
            _ => (true, true, true)
          }
          if i > 0 && line {
            let (px, py) = points[i - 1]
            let end : @pagelayout.PathSegment = if series.smooth.unwrap_or(
                curve,
              ) {
              let (ax, ay) = points[@cmp.maximum(0, i - 2)]
              let (bx, by) = points[@cmp.minimum(count - 1, i + 1)]
              // Interior tangents use the two adjacent intervals.
              // Only one interval contributes at the ends of a series.
              let left = if i == 1 { 3.0 } else { 6.0 }
              let right = if i == count - 1 { 3.0 } else { 6.0 }
              CurveTo(
                px + (x - ax) / left,
                py + (y - ay) / left,
                x - (bx - px) / right,
                y - (by - py) / right,
                x,
                y,
              )
            } else {
              LineTo(x, y)
            }
            vector_path(
              ops,
              [MoveTo(px, py), end],
              stroke=ink,
              thickness=scale * 1.5,
            )
          }
          if marker {
            marker_path(
              markers,
              if plot.vary {
                i
              } else {
                series.order
              },
              x,
              y,
              scale * 3,
              ink,
            )
          }
        }
        _ => ()
      }
      let label_z = box.view.map(v => v.near).unwrap_or(0.0)
      let (label_x, label_y) = box.position(lx, ly, z=label_z)
      chart_label(
        context,
        labels,
        plot,
        series,
        i,
        ink,
        label_x,
        label_y,
        slot,
        box.size,
      )
    }
    ops.append(markers)
  }
  // PowerPoint paints the range over all series, including their
  // markers. A label is always in front of the corresponding point.
  if plot.hi_low_lines is Some(lines) && plot.series.length() > 1 {
    let segments = []
    for i, value in plot.series[0].values {
      let mut high = value
      let mut low = value
      for series in plot.series {
        high = @cmp.maximum(high, series.values[i])
        low = @cmp.minimum(low, series.values[i])
      }
      let x = box.x(i, plot.series[0].values.length())
      segments.push(@pagelayout.PathSegment::MoveTo(x, box.y(axis, high)))
      segments.push(LineTo(x, box.y(axis, low)))
    }
    let line = child(lines, "spPr")
      .bind(p => child(p, "ln"))
      .map(read_style_line)
    let black = @oxml.Color::srgb(@units.RgbColor::new(0, 0, 0))
    let stroke = merge_stroke(line, solid_line(black, 6350L))
    paint_path(
      context,
      ops,
      { width: box.width, height: box.height, rotated: false, },
      segments,
      None,
      Some(stroke),
    )
  }
  ops.append(labels)
}
