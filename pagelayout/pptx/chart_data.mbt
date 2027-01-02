///|
/// Normalised static chart data. Never open an externalData workbook or
/// evaluate a formula. A cache that cannot be placed unambiguously should
/// fall back as a whole rather than display a plausible but wrong chart.
priv struct Series {
  label : String
  categories : Array[String]
  values : Array[Double]
  xs : Array[Double]
  sizes : Array[Double]
  color : @pagelayout.Color
  order : Int32
  smooth : Bool?
}

///|
priv enum PlotKind {
  Columns(gap~ : Double, depth_gap~ : Double?)
  Line(markers~ : Bool, smooth~ : Bool)
  Area
  Pie(hole~ : Double, angle~ : Double)
  SplitPie(count~ : Int32, scale~ : Double, gap~ : Double)
  Radar(@chart.RadarStyle)
  Scatter(@chart.ScatterStyle)
  Bubbles(scale~ : Double, diameter~ : Bool)
  Stock
}

///|
priv struct PlotData {
  kind : PlotKind
  series : Array[Series]
  labels : @chart.DLbls?
  axes : Array[Int32]
  series_axis : @chart.AxisCore?
  hi_low_lines : @xml.XmlElement?
  vary : Bool
}

///|
fn chart_color(
  context : SlideContext,
  index : Int32,
) -> @pagelayout.Color raise {
  let slot = index % 6
  if context.theme is Some(_) {
    let key = @units.ThemeColor::from_xml("accent\{slot + 1}")
    return color(context, @oxml.Color::scheme(key)).0
  }
  match slot {
    0 => { r: 91, g: 155, b: 213, }
    1 => { r: 237, g: 125, b: 49, }
    2 => { r: 165, g: 165, b: 165, }
    3 => { r: 255, g: 192, b: 0, }
    4 => { r: 68, g: 114, b: 196, }
    _ => { r: 112, g: 173, b: 71, }
  }
}

///|
fn chart_value(node : @xml.XmlElement) -> String {
  let text = StringBuilder()
  for item in node.children {
    match item {
      Text(s) | CData(s) => text.write_string(s)
      _ => ()
    }
  }
  text.to_string()
}

///|
fn chart_cache(source : @xml.XmlElement?) -> Array[String] raise {
  guard source is Some(source) else { return [] }
  let mut points = None
  for entry in element_children(source) {
    guard entry.name.uri == @oxml.chart_ns else { continue }
    guard points is None else {
      raise Unsupported("ambiguous chart data source")
    }
    points = match entry.name.local_name {
      "strLit" | "numLit" => Some(entry)
      "numRef" | "strRef" => {
        let tag = if entry.name.local_name == "numRef" {
          "numCache"
        } else {
          "strCache"
        }
        let caches = element_children(entry).filter(e => {
          e.name == @xml.QName::new(@oxml.chart_ns, tag)
        })
        guard caches is [cache] else {
          raise Unsupported("uncached chart data")
        }
        Some(cache)
      }
      _ => raise Unsupported("unsupported chart data source")
    }
  }
  guard points is Some(cache) else { raise Unsupported("uncached chart data") }
  let by_id : Map[Int32, String] = Map([])
  let mut declared = None
  for pt in element_children(cache) {
    guard pt.name.uri == @oxml.chart_ns else { continue }
    if pt.name.local_name == "ptCount" {
      guard declared is None &&
        attribute(pt, "val").bind(@oxml.parse_signed_int) is Some(count) else {
        raise Unsupported("invalid chart point count")
      }
      declared = Some(count)
      continue
    }
    guard pt.name.local_name == "pt" else { continue }
    guard attribute(pt, "idx").bind(@oxml.parse_signed_int) is Some(index) &&
      index >= 0 &&
      index < 4096 &&
      !by_id.contains(index) &&
      element_children(pt).filter(el => {
        el.name == @xml.QName::new(@oxml.chart_ns, "v")
      })
      is [value] else {
      raise Unsupported("ambiguous chart data")
    }
    by_id[index] = chart_value(value)
  }
  guard declared.unwrap_or(by_id.length()) == by_id.length() else {
    raise Unsupported("incomplete chart data")
  }
  let values = []
  for i in 0..<by_id.length() {
    guard by_id.get(i) is Some(value) else {
      raise Unsupported("sparse chart data")
    }
    values.push(value)
  }
  values
}

///|
fn chart_numbers(source : @xml.XmlElement?) -> Array[Double] raise {
  chart_cache(source).map(text => {
    let number = @string.parse_double(text.trim()) catch {
      _ => raise Unsupported("non-numeric chart data")
    }
    guard is_finite(number) && number.abs() < 1.0e28 else {
      raise Unsupported("chart value out of range")
    }
    number
  })
}

///|
/// The chart model preserves series-level smoothing as an extension.
fn series_smoothing(extra : Array[@xml.XmlElement]) -> Bool? {
  for e in extra {
    if e.name.uri == @oxml.chart_ns && e.name.local_name == "smooth" {
      return Some(@oxml.bool_attr_opt(e.attributes, "val").unwrap_or(true))
    }
  }
  None
}

///|
fn chart_series(
  context : SlideContext,
  index : Int32,
  order : Int32,
  name : @xml.XmlElement?,
  style : @xml.XmlElement?,
  values : @xml.XmlElement?,
  categories? : @xml.XmlElement,
  xs? : @xml.XmlElement,
  sizes? : @xml.XmlElement,
  smooth? : Bool,
) -> Series raise {
  guard index >= 0 && order >= 0 else {
    raise Unsupported("invalid chart index")
  }
  let label = name.map(preview_label).unwrap_or("")
  let values = chart_numbers(values)
  guard !values.is_empty() else { raise Unsupported("empty chart series") }
  let categories = match categories {
    None => Array::makei(values.length(), i => (i + 1).to_string())
    Some(_) => chart_cache(categories)
  }
  let x = chart_numbers(xs)
  let radii = chart_numbers(sizes)
  guard categories.length() == values.length() &&
    (xs is None || x.length() == values.length()) &&
    (sizes is None || radii.length() == values.length()) else {
    raise Unsupported("inconsistent chart series")
  }
  let paint = style.bind(s => {
    match child(s, "solidFill") {
      None => child(s, "ln").bind(line => child(line, "solidFill"))
      other => other
    }
  })
  let ink = drawing_color(context, paint, chart_color(context, index))
  { label, categories, values, xs: x, sizes: radii, color: ink, order, smooth, }
}

///|
fn read_plot(
  context : SlideContext,
  plot : @chart.Plot,
  combo~ : Bool,
) -> PlotData raise {
  let series : Array[Series] = []
  let indexes : Map[Int32, Unit] = Map([])
  let orders : Map[Int32, Unit] = Map([])
  fn check_series(
    index : Int32,
    order : Int32,
    extensions : Array[@xml.XmlElement],
  ) -> Unit raise {
    guard !indexes.contains(index) &&
      !orders.contains(order) &&
      series.length() < 64 else {
      raise Unsupported("ambiguous chart series")
    }
    if extensions
      .iter()
      .any(e => {
        e.name.uri == @oxml.chart_ns &&
        e.name.local_name is ("errBars" | "dPt" | "dLbls" | "explosion")
      }) {
      raise Unsupported("unsupported chart series overrides")
    }
    indexes[index] = ()
    orders[order] = ()
  }
  fn read(data : Array[@chart.ChartSeriesCore]) -> Unit raise {
    for s in data {
      check_series(s.idx, s.order, s.extension)
      guard s.trendlines.is_empty() else {
        raise Unsupported("chart trendline")
      }
      let categories = s.cat
      let smooth = series_smoothing(s.extension)
      series.push(
        chart_series(
          context,
          s.idx,
          s.order,
          s.tx,
          s.sp_pr,
          s.val,
          categories?,
          smooth?,
        ),
      )
    }
  }
  let (kind, labels, axes, vary) : (
    PlotKind,
    @chart.DLbls?,
    Array[Int32],
    Bool?,
  ) = match plot {
    BarChart(p) if p.bar_dir == Col &&
      p.grouping is (None | Some(Clustered | Standard)) &&
      p.overlap.unwrap_or(0) == 0 => {
      read(p.series)
      (
        Columns(
          gap=p.gap_width.unwrap_or(150).clamp(min=0, max=500).to_double() / 100,
          depth_gap=None,
        ),
        p.d_lbls,
        p.ax_ids,
        p.vary_colors,
      )
    }
    Bar3DChart(p) if p.bar_dir == Col &&
      p.grouping is (None | Some(Clustered | Standard)) &&
      p.shape is (None | Some(Box)) => {
      read(p.series)
      (
        Columns(
          gap=p.gap_width.unwrap_or(150).clamp(min=0, max=500).to_double() / 100,
          depth_gap=Some(
            p.gap_depth.unwrap_or(150).clamp(min=0, max=500).to_double() / 100,
          ),
        ),
        p.d_lbls,
        p.ax_ids,
        p.vary_colors,
      )
    }
    LineChart(p) if p.grouping == Standard => {
      read(p.series)
      (
        Line(markers=p.marker.unwrap_or(true), smooth=p.smooth.unwrap_or(true)),
        p.d_lbls,
        p.ax_ids,
        p.vary_colors,
      )
    }
    AreaChart(p) if p.grouping is (None | Some(Standard)) => {
      read(p.series)
      (Area, p.d_lbls, p.ax_ids, p.vary_colors)
    }
    PieChart(p) => {
      read(p.series)
      (
        Pie(hole=0, angle=p.first_slice_ang.unwrap_or(0).to_double()),
        p.d_lbls,
        [],
        p.vary_colors,
      )
    }
    DoughnutChart(p) => {
      read(p.series)
      (
        Pie(
          hole=p.hole_size.unwrap_or(50).clamp(min=10, max=90).to_double() / 100,
          angle=p.first_slice_ang.unwrap_or(0).to_double(),
        ),
        p.d_lbls,
        [],
        p.vary_colors,
      )
    }
    OfPieChart(p) if p.of_pie_type == Pie &&
      p.split_type is (None | Some(Auto | Pos)) => {
      read(p.series)
      let split = p.split_pos.bind(@oxml.parse_signed_int).unwrap_or(2)
      let scale = p.second_pie_size
        .unwrap_or(75)
        .clamp(min=5, max=200)
        .to_double() /
        100
      let gap = p.gap_width.unwrap_or(100).clamp(min=0, max=500).to_double() /
        100
      (SplitPie(count=split, scale~, gap~), p.d_lbls, [], p.vary_colors)
    }
    RadarChart(p) => {
      read(p.series)
      (Radar(p.radar_style), p.d_lbls, p.ax_ids, p.vary_colors)
    }
    StockChart(p) if p.series.length() == 3 && p.up_down_bars is None => {
      read(p.series)
      (Stock, p.d_lbls, p.ax_ids, None)
    }
    ScatterChart(p) => {
      for s in p.series {
        check_series(s.idx, s.order, s.extension)
        guard s.x_val is Some(xs) && s.trendlines.is_empty() else {
          raise Unsupported("scatter data")
        }
        let smooth = series_smoothing(s.extension)
        series.push(
          chart_series(
            context,
            s.idx,
            s.order,
            s.tx,
            s.sp_pr,
            s.y_val,
            xs~,
            smooth?,
          ),
        )
      }
      (Scatter(p.scatter_style), p.d_lbls, p.ax_ids, p.vary_colors)
    }
    BubbleChart(p) => {
      for s in p.series {
        check_series(s.idx, s.order, s.extension)
        guard s.x_val is Some(xs) &&
          s.bubble_size is Some(sizes) &&
          s.trendlines.is_empty() else {
          raise Unsupported("bubble data")
        }
        series.push(
          chart_series(
            context,
            s.idx,
            s.order,
            s.tx,
            s.sp_pr,
            s.y_val,
            xs~,
            sizes~,
          ),
        )
      }
      let scale = p.bubble_scale
        .unwrap_or(100)
        .clamp(min=0, max=300)
        .to_double() /
        100
      (
        Bubbles(scale~, diameter=p.size_represents == Some(Width)),
        p.d_lbls,
        p.ax_ids,
        p.vary_colors,
      )
    }
    _ => raise Unsupported("unsupported chart plot")
  }
  guard !series.is_empty() else { raise Unsupported("empty chart") }
  if labels is Some(labels) && !labels.d_lbl.is_empty() {
    raise Unsupported("individual data labels")
  }
  series.mut_view().stable_sort_by((a, b) => a.order.compare(b.order))
  if kind is (Pie(..) | SplitPie(..)) {
    guard series.length() == 1 else { raise Unsupported("multi-ring chart") }
  } else {
    guard axes.length() >= 2 else { raise Unsupported("chart without axes") }
    if !(kind is (Scatter(_) | Bubbles(..))) {
      guard series.iter().all(s => s.categories == series[0].categories) else {
        raise Unsupported("multiple category sequences")
      }
    }
  }
  {
    kind,
    labels,
    axes,
    series_axis: None,
    hi_low_lines: match plot {
      StockChart(p) => p.hi_low_lines
      LineChart(p) => p.hi_low_lines
      _ => None
    },
    series,
    vary: vary.unwrap_or(
      !combo &&
      series.length() == 1 &&
      kind is (Line(..) | Pie(..) | SplitPie(..) | Bubbles(..) | Scatter(_)),
    ),
  }
}
