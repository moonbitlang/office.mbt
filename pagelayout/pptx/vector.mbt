///|
/// Common primitives for cached chart data and static vector pictures.
/// These emit only page operations, never markup from the package.
fn vector_path(
  ops : Array[@pagelayout.GraphicOp],
  segments : Array[@pagelayout.PathSegment],
  fill? : @pagelayout.Color,
  stroke? : @pagelayout.Color,
  thickness~ : Double = 1.0,
  alpha~ : Double = 1.0,
) -> Unit {
  if segments.is_empty() || (fill is None && stroke is None) {
    return
  }
  ops.push(Alpha(alpha, alpha))
  ops.push(
    Path({
      segments,
      fill: fill.map(c => Solid(c)),
      stroke: stroke.map(c => Solid(c)),
      fill_rule: NonZero,
      stroke_style: {
        ..@pagelayout.StrokeStyle::default(),
        width: Width(thickness),
        join: RoundJoin,
      },
    }),
  )
}

///|
fn vector_ellipse(
  ops : Array[@pagelayout.GraphicOp],
  x : Double,
  y : Double,
  rx : Double,
  ry : Double,
  fill? : @pagelayout.Color,
  stroke? : @pagelayout.Color,
  thickness~ : Double = 1,
  alpha~ : Double = 1,
) -> Unit {
  if rx <= 0 || ry <= 0 {
    return
  }
  ops.push(Save)
  ops.push(Transform({ ..@pagelayout.identity, e: x - rx, f: y - ry, }))
  vector_path(
    ops,
    ellipse_segments(rx * 2, ry * 2),
    fill?,
    stroke?,
    thickness~,
    alpha~,
  )
  ops.push(Restore)
}

///|
priv struct VectorLabel {
  runs : Array[MeasuredRun]
  width : Double
}

///|
priv enum LabelLayout {
  DrawingLabel
  ChartCaption
  ChartValue
}

///|
/// Measure chart padding and anchors with the full font advances. Axis,
/// legend and title glyphs snap their cumulative origins to whole points
/// relative to the anchor. Individual data labels keep fractional origins.
fn measure_label(
  context : SlideContext,
  text : String,
  size : Double,
  ink~ : @pagelayout.Color = @pagelayout.black,
  family~ : String = "+mn-lt",
  bold~ : Bool = false,
  outline? : @oxml.Stroke,
  kern~ : Bool = false,
  layout~ : LabelLayout = DrawingLabel,
) -> VectorLabel raise {
  let props = @slide.RunProperties::default()
    .with_font(family)
    .with_font_size(Pt(size))
    .with_color(@units.RgbColor::new(ink.r, ink.g, ink.b))
  let props = { ..props, outline, }
  let runs = measure_runs(
    context,
    if bold {
      props.with_bold()
    } else {
      props
    },
    text,
    kern~,
    fractional=!(layout is DrawingLabel),
  )
  let mut width = 0.0
  for run in runs {
    for i, advance in run.advances {
      let end = width + advance
      if layout is ChartCaption {
        run.advances[i] = end.round() - width.round()
      }
      width = end
    }
  }
  { runs, width, }
}

///|
fn VectorLabel::draw(
  self : VectorLabel,
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  x : Double,
  baseline : Double,
  anchor~ : Double = 0,
  height_scale~ : Double = 1,
  max_width? : Double,
) -> Unit raise {
  if self.runs.is_empty() {
    return
  }
  let { runs, width, } = self
  let scale = match max_width {
    Some(w) if w > 0 && width > w => w / width
    _ => 1.0
  }
  ops.push(Save)
  ops.push(
    Transform({
      ..@pagelayout.identity,
      a: scale,
      d: scale * height_scale,
      e: x,
      f: context.pdf_baseline(baseline),
    }),
  )
  let mut cursor = -width * anchor
  for run in runs {
    draw_measured_run(context, ops, run, cursor, 0)
    for advance in run.advances {
      cursor += advance
    }
  }
  ops.push(Restore)
}

///|
fn chart_caption(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  text : String,
  x : Double,
  baseline : Double,
  size : Double,
  ink : @pagelayout.Color,
  anchor~ : Double = 0,
  family~ : String = "+mn-lt",
  bold~ : Bool = false,
  max_width? : Double,
) -> Unit raise {
  if text == "" {
    return
  }
  measure_label(context, text, size, ink~, family~, bold~, layout=ChartCaption).draw(
    context,
    ops,
    x,
    baseline,
    anchor~,
    max_width?,
  )
}

///|
/// Read DrawingML text, without including IDs, formulae or instructions.
fn drawing_text(root : @xml.XmlElement) -> String {
  let result = StringBuilder()
  fn visit(el : @xml.XmlElement, depth : Int32) -> Unit {
    guard depth < MAX_XML_NESTING_DEPTH else { return }
    let is_text = el.name.local_name == "t" && el.name.uri == @oxml.drawing_ns
    for node in el.children {
      match node {
        Text(raw) | CData(raw) if is_text => result.write_string(raw)
        Element(e) => visit(e, depth + 1)
        _ => ()
      }
    }
  }
  visit(root, 0)
  result.to_string()
}

///|
fn drawing_color(
  context : SlideContext,
  element : @xml.XmlElement?,
  default : @pagelayout.Color,
) -> @pagelayout.Color raise {
  guard element.bind(el => element_children(el).get(0)) is Some(source) else {
    return default
  }
  color(context, read_style_color(source)).0
}
