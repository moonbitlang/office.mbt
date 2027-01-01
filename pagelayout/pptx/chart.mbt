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
  let vertical_inset = size * 1.11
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
    top: vertical_inset + (if top { key_space } else { 0.0 }),
    width: frame.width - 2 * inset - reserve,
    height: frame.height - 2 * vertical_inset - key_space,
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
      if layer.kind is Columns(depth_gap=Some(_), ..) {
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
      draw_radar(
        context,
        ops,
        plot,
        outer,
        style,
        scales[ids[0]],
        axes[plot.axes[0]],
        axes[ids[0]],
      )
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
        if axes[id].tick_lbl_pos == Some(NoLbl) {
          continue
        }
        let mut width = 0.0
        for tick in scales[id].ticks() {
          width = @cmp.maximum(
            width,
            measure_label(context, tick_text(tick), size, layout=ChartCaption).width,
          )
        }
        // Labels begin 0.65 em from the frame edge. The free side keeps
        // the full inset, including when only the left axis is visible.
        let margin = size * 0.65 + width + axis_label_gap(size) - inset
        if axes[id].ax_pos == Some(Right) {
          r = margin
        } else {
          l = margin
        }
      }
      if horizontal is Some(x_axis) &&
        axes[plot.axes[0]].delete != Some(true) &&
        axes[plot.axes[0]].tick_lbl_pos != Some(NoLbl) {
        // A numeric axis has a label centred at the outermost tick.
        let end = if x_axis.reversed { x_axis.low } else { x_axis.high }
        r = @cmp.maximum(
          r,
          measure_label(context, tick_text(end), size, layout=ChartCaption).width /
          2,
        )
      }
      // Auto layout in a projected chart is asymmetric. Reserve the
      // protruding value ticks on the left and the full caption band
      // below the plot. Insets are in em, estimated from Office exports.
      let (tick, top_pad, end_pad, captions) = if depth {
        (size * 0.335, size / 2, size * 0.49, size * 1.9)
      } else {
        (0.0, 0.0, 0.0, chart_category_band(size))
      }
      let box = PlotBox::{
        ..outer,
        left: outer.left + l + tick,
        top: outer.top + top_pad,
        width: outer.width - l - r - tick - end_pad,
        height: outer.height - top_pad - captions,
      }
      guard box.width > 0 && box.height > 0 else { return false }
      let box = if depth {
        guard plots.length() == 1 &&
          plot.kind is Columns(gap~, depth_gap=Some(depth_gap)) else {
          return false
        }
        let slot = box.width / plot.series[0].values.length().to_double()
        let bar_width = slot / (gap + plot.series.length().to_double())
        let view = column_view(box, body.view3d, bar_width, depth_gap)
        { ..box, view: Some(view), }
      } else {
        box
      }
      for id in ids {
        let spec = axes[id]
        if spec.delete != Some(true) {
          chart_axes(context, ops, box, scales[id], spec)
        }
      }
      if axes[plot.axes[0]].delete != Some(true) {
        chart_categories(
          context,
          ops,
          box,
          plot.series[0].categories,
          horizontal,
          axes[plot.axes[0]],
        )
      }
      if plot.series_axis is Some(spec) && spec.delete != Some(true) {
        chart_series_tick(ops, box, spec)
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
    let title_size = size * 1.8
    chart_caption(
      context,
      ops,
      title,
      outer.left + outer.width / 2,
      outer.top + title_size * 0.75,
      title_size,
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
        let label = measure_label(context, name, size, layout=ChartCaption)
        entries.push((label, chart_color(context, i), plot.kind, i))
      }
    } else {
      for series in plot.series {
        let label = measure_label(
          context,
          series.label,
          size,
          layout=ChartCaption,
        )
        entries.push((label, series.color, plot.kind, series.order))
      }
    }
  }
  let count = entries.length().to_double()
  let key_width = size * 1.92
  let prefix = key_width + size * 0.2
  let gap = size * 1.1
  let step = @cmp.minimum(size * 1.35, frame.height / count)
  let slot = frame.width * 0.21
  let mut width = (count - 1) * gap
  for (label, _, _, _) in entries {
    width += prefix + label.width
  }
  // Scale an overflowing row as a unit so keys, text and gaps never
  // overlap. A vertical key uses a fixed margin next to the plot.
  let scale = if !vertical && width > frame.width {
    frame.width / width
  } else {
    1.0
  }
  let mut cursor = if vertical {
    if left {
      0.0
    } else {
      frame.width - slot
    }
  } else {
    // The row has a small leading inset inside the legend box.
    (frame.width - width * scale) / 2 +
    @cmp.minimum(size / 6, (frame.width - width * scale) / 2)
  }
  for i, (label, ink, kind, index) in entries {
    let y = if vertical {
      (frame.height - step * count) / 2 + (i.to_double() + 0.5) * step
    } else if top {
      size
    } else {
      frame.height - size * 1.5
    }
    chart_key(ops, kind, index, ink, cursor, y, size * scale, key_width * scale)
    label.draw(
      context,
      ops,
      cursor + prefix * scale,
      y + size * 0.31 * scale,
      max_width=if vertical { slot - prefix } else { label.width * scale },
    )
    if !vertical {
      cursor += (prefix + label.width + gap) * scale
    }
  }
}
