///|
/// Title, key, plots, axes and labels all share a single measured frame.
/// Group data by the referenced value axis, not by the plot's position.
fn draw_chart(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  part : String,
  frame : PaintBox,
) -> Bool raise {
  guard context.pkg.part_by_name(part) is Some(source) else { return false }
  let body = (@chart.Chart::parse(source.bytes()) catch { _ => return false }).chart
  let area = body.plot_area
  guard !area.plots.is_empty() &&
    area.plots.length() <= 16 &&
    area.data_table is None else {
    return false
  }
  let refs : Map[Int32, @chart.Axis] = Map([])
  let axes : Map[Int32, @chart.AxisCore] = Map([])
  for axis in area.axes {
    let spec = axis.core()
    guard !refs.contains(spec.ax_id) else { return false }
    refs[spec.ax_id] = axis
    axes[spec.ax_id] = spec
  }
  let plots = area.plots.map(plot => {
    resolve_plot_axes(
      read_plot(context, plot, combo=area.plots.length() > 1),
      refs,
    )
  })
  let size = @cmp.minimum(10.0, @cmp.minimum(frame.width, frame.height) / 16)
  let title = body.title
    .bind(title => title.tx)
    .map(preview_label)
    .unwrap_or("")
  let key = body.legend
  let bottom = key is Some({ legend_pos: Some(LegendBottom), .. })
  let side = key
    is Some(
      { legend_pos: None | Some(LegendRight | LegendTopRight | LegendLeft), .. },
    )
  let top = key is Some({ legend_pos: Some(LegendTop), .. })
  let inset = size * 1.1
  // With no explicit layout, Office overlays an auto-positioned title and
  // key on the plot's outer margins.
  let reserve = if side { frame.width * 0.22 } else { 0.0 }
  let left = if key.bind(k => k.legend_pos) == Some(LegendLeft) {
    reserve
  } else {
    0.0
  }
  let key_space = if (bottom || top) && key.bind(k => k.overlay) == Some(false) {
    size * 1.6
  } else {
    0.0
  }
  let outer = PlotBox::{
    view: None,
    left: left + inset,
    top: inset + (if top { key_space } else { 0.0 }),
    width: frame.width - 2 * inset - reserve,
    height: frame.height - 2 * inset - key_space,
    size,
  }
  let plot = plots[0]
  if plot.kind is (Pie(..) | SplitPie(..)) {
    guard plots.length() == 1 else { return false }
    draw_pie(context, ops, plot, outer)
  } else {
    let values : Map[Int32, Array[Double]] = Map([])
    let ids = []
    let xs = []
    let xy = plot.kind is (Scatter(_) | Bubbles(..))
    let mut depth = false
    for layer in plots {
      guard layer.axes is [x_id, id] &&
        (layer.kind is (Scatter(_) | Bubbles(..))) == xy &&
        (!xy || x_id == plot.axes[0]) else {
        return false
      }
      guard !(layer.kind is (Radar(_) | Stock)) || plots.length() == 1 else {
        return false
      }
      if layer.kind is Columns(depth=true, ..) {
        depth = true
      }
      if !values.contains(id) {
        values[id] = []
        ids.push(id)
      }
      for s in layer.series {
        if !xy && s.categories != plot.series[0].categories {
          return false
        }
        values[id].append(s.values)
        xs.append(s.xs)
      }
    }
    guard ids.length() <= 2 else { return false }
    let scales : Map[Int32, PlotScale] = Map([])
    for id in ids {
      scales[id] = plot_scale(
        values[id],
        axes.get(id),
        stock=plot.kind is Stock,
        pad=!(depth || plot.kind is Radar(_)),
      )
    }
    if plot.kind is Radar(style) {
      draw_radar(context, ops, plot, outer, style, scales[ids[0]])
    } else {
      let horizontal = if xy {
        Some(plot_scale(xs, axes.get(plot.axes[0]), horizontal=true))
      } else {
        None
      }
      let mut l = 0.0
      let mut r = 0.0
      for id in ids {
        if axes[id].delete == Some(true) {
          continue
        }
        let width = scales[id]
          .ticks()
          .fold(init=0, (m, v) => @cmp.maximum(m, tick_text(v).length()))
        let margin = size * (0.45 + width.to_double() * 0.5)
        if axes[id].ax_pos == Some(Right) {
          r = margin
        } else {
          l = margin
        }
      }
      let box = PlotBox::{
        ..outer,
        left: outer.left + l,
        width: outer.width - l - r,
        height: outer.height - size * (if depth { 1.6 } else { 1.4 }),
      }
      guard box.width > 0 && box.height > 0 else { return false }
      let box = if depth {
        guard plots.length() == 1 else { return false }
        let view = column_view(box, body.view3d, plot.series[0].values.length())
        { ..box, view: Some(view), }
      } else {
        box
      }
      for id in ids {
        let spec = axes[id]
        if spec.delete != Some(true) {
          chart_axes(
            context,
            ops,
            box,
            scales[id],
            spec.ax_pos == Some(Right),
            spec.major_gridlines is Some(_),
          )
        }
      }
      if axes[plot.axes[0]].delete != Some(true) {
        chart_categories(
          context,
          ops,
          box,
          plot.series[0].categories,
          horizontal,
        )
      }
      for layer in plots {
        let scale = scales[layer.axes[1]]
        ops.push(Save)
        let extra = if depth { size * 1.2 } else { size * 0.5 }
        ops.push(
          Clip(
            [
              Rectangle(
                box.left - extra,
                box.top - extra,
                box.width + 2 * extra,
                box.height + 2 * extra,
              ),
            ],
            NonZero,
          ),
        )
        draw_series(context, ops, layer, box, scale, horizontal)
        ops.push(Restore)
      }
    }
  }
  if !title.is_empty() && body.auto_title_deleted != Some(true) {
    vector_label(
      context,
      ops,
      title,
      outer.left + outer.width / 2,
      outer.top + size * 1.25,
      size * 1.8,
      @pagelayout.black,
      anchor=0.5,
      family="Arial",
      max_width=outer.width,
    )
  }
  if key is Some(_) {
    draw_legend(context, ops, plots, frame, size, side, left > 0, top)
  }
  true
}

///|
fn draw_legend(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  plots : Array[PlotData],
  frame : PaintBox,
  size : Double,
  vertical : Bool,
  left : Bool,
  top : Bool,
) -> Unit raise {
  let entries = []
  for plot in plots {
    if plot.kind is (Pie(..) | SplitPie(..)) {
      for i, name in plot.series[0].categories {
        entries.push((name, chart_color(context, i), false))
      }
    } else {
      for s in plot.series {
        entries.push((s.label, s.color, plot.kind is Line(..)))
      }
    }
  }
  let count = entries.length().to_double()
  let slot = if vertical {
    frame.width * 0.21
  } else {
    @cmp.minimum(size * 7, frame.width / count)
  }
  let step = @cmp.minimum(size * 1.35, frame.height / count)
  for i, (name, ink, line) in entries {
    let x = if vertical {
      if left {
        0.0
      } else {
        frame.width - slot
      }
    } else {
      (frame.width - slot * count) / 2 + i.to_double() * slot
    }
    let y = if vertical {
      (frame.height - step * count) / 2 + (i.to_double() + 0.5) * step
    } else if top {
      size
    } else {
      frame.height - size * 1.55
    }
    if line {
      vector_path(ops, [MoveTo(x, y), LineTo(x + size * 1.8, y)], stroke=ink)
      marker_path(ops, i, x + size * 0.9, y, size * 0.27, ink)
    } else {
      vector_path(
        ops,
        [Rectangle(x, y - size * 0.31, size * 1.8, size * 0.62)],
        fill=ink,
      )
    }
    vector_label(
      context,
      ops,
      name,
      x + size * 2.1,
      y + size * 0.32,
      size,
      @pagelayout.black,
      max_width=slot - size * 2.2,
    )
  }
}
