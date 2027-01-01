///|
/// Previews use only package-local relationships of the expected type.
/// There is no need to open linked workbooks or fetch external data.
fn preview_xml(
  context : SlideContext,
  owner : String,
  id : String,
  kind : String,
) -> (String, @xml.XmlElement)? {
  try {
    guard relationships(context.pkg, owner).by_id(id) is Some(rel) &&
      rel.target_mode == Internal &&
      rel.rel_type == kind else {
      return None
    }
    let path = @opc.resolve_target(owner, rel.target, Internal)
    guard context.pkg.part_by_name(path) is Some(part) else { return None }
    Some((path, parse_root(part.bytes())))
  } catch {
    _ => None
  }
}

///|
/// Cached title/series text is useful even when we cannot draw the chart.
/// Keep labels short and independent of the raw XML or formula strings.
fn preview_label(root : @xml.XmlElement) -> String {
  let label = StringBuilder()
  let mut count = 0
  fn visit(element : @xml.XmlElement, depth : Int32) -> Unit {
    guard depth < MAX_XML_NESTING_DEPTH && count < 64 else { return }
    let value = (
        element.name.uri == @oxml.drawing_ns && element.name.local_name == "t"
      ) ||
      (
        (
          element.name.uri == @oxml.chart_ns ||
          element.name.uri == @oxml.chart_ex_ns
        ) &&
        element.name.local_name == "v"
      )
    for node in element.children {
      match node {
        Text(text) | CData(text) if value =>
          for c in text {
            if count >= 64 {
              break
            }
            if c.to_int() >= 32 {
              label.write_char(c)
              count += 1
            }
          }
        Element(child) => visit(child, depth + 1)
        _ => ()
      }
    }
  }
  visit(root, 0)
  label.to_string().trim().to_owned()
}

///|
fn chart_type(root : @xml.XmlElement) -> String {
  guard child(root, "chart").bind(chart => child(chart, "plotArea"))
    is Some(plot) else {
    return "Chart"
  }
  let mut kind = None
  for group in element_children(plot) {
    guard group.name.uri == @oxml.chart_ns &&
      group.name.local_name.has_suffix("Chart") else {
      continue
    }
    if kind is Some(_) {
      return "Combo chart"
    }
    kind = Some(
      match group.name.local_name {
        "barChart" | "bar3DChart" =>
          if child(group, "barDir").bind(dir => attribute(dir, "val")) ==
            Some("col") {
            "Column chart"
          } else {
            "Bar chart"
          }
        "lineChart" | "line3DChart" => "Line chart"
        "pieChart" | "pie3DChart" | "ofPieChart" => "Pie chart"
        "doughnutChart" => "Doughnut chart"
        "areaChart" | "area3DChart" => "Area chart"
        "radarChart" => "Radar chart"
        "bubbleChart" => "Bubble chart"
        "scatterChart" => "Scatter chart"
        "stockChart" => "Stock chart"
        "surfaceChart" | "surface3DChart" => "Surface chart"
        _ => "Chart"
      },
    )
  }
  kind.unwrap_or("Chart")
}

///|
fn chart_labels(root : @xml.XmlElement) -> Array[String] {
  guard child(root, "chart") is Some(chart) else { return [] }
  let labels = []
  if child(chart, "title") is Some(title) {
    let name = preview_label(title)
    if !name.is_empty() {
      labels.push(name)
    }
  }
  if child(chart, "plotArea") is Some(plot) {
    for group in element_children(plot) {
      for entry in element_children(group) {
        if labels.length() >= 4 {
          return labels
        }
        if entry.name.local_name == "ser" && child(entry, "tx") is Some(tx) {
          let name = preview_label(tx)
          if !name.is_empty() && !labels.contains(name) {
            labels.push(name)
          }
        }
      }
    }
  }
  labels
}

///|
/// Diagram caches use the same shape geometry and text as presentation
/// shapes, wrapped in the diagram drawing namespace. Only project artwork
/// that can be drawn locally. In particular do not recurse into frames.
fn diagram_shapes(root : @xml.XmlElement) -> Array[@slide.Shape] raise {
  guard root.name.uri == @oxml.diagram_drawing_ns &&
    child(root, "spTree") is Some(tree) else {
    return []
  }
  fn convert(el : @xml.XmlElement, depth : Int32) -> @xml.XmlElement raise {
    guard depth < MAX_XML_NESTING_DEPTH else {
      raise InvalidPresentation("diagram drawing nesting depth exceeds maximum")
    }
    let name = if el.name.uri == @oxml.diagram_drawing_ns {
      @xml.QName::new(@oxml.presentation_ns, el.name.local_name)
    } else {
      el.name
    }
    let children = el.children.map(node => {
      match node {
        Element(n) => @xml.XmlNode::Element(convert(n, depth + 1))
        _ => node
      }
    })
    { ..el, name, children, }
  }
  let shapes : Array[@xml.XmlNode] = []
  for el in element_children(tree) {
    if el.name.uri != @oxml.diagram_drawing_ns {
      return []
    }
    match el.name.local_name {
      "sp" | "cxnSp" | "pic" | "grpSp" => shapes.push(Element(convert(el, 0)))
      "nvGrpSpPr" | "grpSpPr" | "extLst" => ()
      _ => return []
    }
  }
  fn wrap(name : String, children : Array[@xml.XmlNode]) -> @xml.XmlElement {
    {
      name: @xml.QName::new(@oxml.presentation_ns, name),
      attributes: [],
      children,
    }
  }
  let slide = wrap("sld", [
    Element(wrap("cSld", [Element(wrap("spTree", shapes))])),
  ])
  @slide.Slide::parse(xml_bytes(slide)).shapes
}

///|
/// A cache can predate a label edit. Match whole text bodies and consume
/// one occurrence per node so that a substring or repeated name cannot
/// mask a missing label.
fn cache_has_labels(points : @xml.XmlElement, root : @xml.XmlElement) -> Bool {
  let labels : Map[String, Int32] = Map([])
  fn visit(element : @xml.XmlElement, depth : Int32) -> Unit {
    guard depth < MAX_SHAPE_NESTING_DEPTH else { return }
    if element.name.local_name == "txBody" {
      let label = drawing_text(element)
      labels[label] = labels.get(label).unwrap_or(0) + 1
    } else {
      for child in element_children(element) {
        visit(child, depth + 1)
      }
    }
  }
  visit(root, 0)
  for point in element_children(points) {
    guard attribute(point, "type").unwrap_or("node") is ("node" | "asst") &&
      child(point, "t") is Some(text) else {
      continue
    }
    let label = drawing_text(text)
    if label.is_empty() {
      continue
    }
    guard labels.get(label) is Some(n) && n > 0 else { return false }
    labels[label] = n - 1
  }
  true
}

///|
/// PowerPoint stores the cached drawing relationship on either the
/// diagram data part or the containing slide. Use the ID on dataModelExt
/// to avoid accidentally taking the drawing of a different diagram.
fn draw_diagram_cache(
  context : SlideContext,
  part : String,
  data : @xml.XmlElement,
  ops : Array[@pagelayout.GraphicOp],
  depth : Int32,
) -> Bool raise {
  guard child(data, "extLst") is Some(list) else { return false }
  for ext in element_children(list) {
    guard child(ext, "dataModelExt") is Some(info) &&
      info.name.uri == @oxml.diagram_drawing_ns &&
      attribute(info, "relId") is Some(id) else {
      continue
    }
    for owner in [part, context.part] {
      guard preview_xml(context, owner, id, @opc.rt_diagram_drawing)
        is Some((drawing, root)) else {
        continue
      }
      // Reject a stale cache which has lost a data node's text in strict
      // mode. A preview can still use its geometry with an explicit notice.
      if !context.skip_unsupported &&
        child(data, "ptLst") is Some(points) &&
        !cache_has_labels(points, root) {
        continue
      }
      let shapes = diagram_shapes(root) catch { _ => continue }
      let start = ops.length()
      for shape in shapes {
        draw_shape({ ..context, part: drawing, }, shape, ops, depth=depth + 1)
      }
      for i in start..<ops.length() {
        if ops[i]
          is (Path(_)
          | Image(_)
          | Text(_)
          | PaintedText(_, _)
          | ClipText(_)
          | GlowingText(_, _, _)) {
          return true
        }
      }
      ops.truncate(start)
    }
  }
  false
}

///|
fn draw_frame_preview(
  context : SlideContext,
  frame : @slide.GraphicFrame,
  ops : Array[@pagelayout.GraphicOp],
  depth : Int32,
) -> Unit raise {
  let kind = match frame.content {
    ChartContent(_) | ChartExContent(_) => "chart"
    OtherGraphic(uri, _) if uri == @oxml.graphic_data_diagram_uri =>
      "SmartArt diagram"
    OtherGraphic(uri, _) if uri.has_suffix("/ole") => "embedded object"
    OtherGraphic(uri, _) => "graphic frame \{uri}"
    TableContent(_) => "table"
  }
  let detail = "\{kind} in \{context.part}, object \{frame.id}"
  guard kind is ("chart" | "SmartArt diagram") else {
    raise Unsupported("unimplemented \{detail}")
  }
  guard frame.transform is Some(transform) else {
    raise InvalidPresentation("\{kind} \{frame.id} has no position")
  }
  let box = begin_transform(ops, transform)
  let context = context.in_frame(transform)
  guard box.width > 0 && box.height > 0 else {
    raise InvalidPresentation("\{kind} \{frame.id} has no extent")
  }
  let rect = [@pagelayout.PathSegment::Rectangle(0, 0, box.width, box.height)]
  ops.push(Clip(rect, NonZero))
  let mut title = if kind == "chart" { "Chart" } else { "SmartArt" }
  let labels = []
  match frame.content {
    OtherGraphic(_, graphic) =>
      if child(graphic, "relIds") is Some(ids) &&
        attribute(ids, "dm") is Some(id) &&
        preview_xml(context, context.part, id, @opc.rt_diagram_data)
        is Some((part, data)) {
        if try_artwork(context, ops, step => {
            draw_hierarchy(step, ids, data, box, ops)
          }) {
          ops.push(Restore)
          return
        }
        if try_artwork(context, ops, step => {
            draw_diagram_cache(step, part, data, ops, depth)
          }) {
          if context.skip_unsupported {
            record_unsupported(
              context,
              Approximated,
              "cached drawing for \{detail}",
            )
          }
          ops.push(Restore)
          return
        }
        if child(data, "ptLst") is Some(points) {
          for point in element_children(points) {
            if labels.length() >= 5 {
              break
            }
            if child(point, "t") is Some(text) {
              let name = preview_label(text)
              if !name.is_empty() && !labels.contains(name) {
                labels.push(name)
              }
            }
          }
        }
      }
    ChartContent(id) | ChartExContent(id) => {
      let rel_type = if frame.content is ChartExContent(_) {
        @opc.rt_chart_ex
      } else {
        @opc.rt_chart
      }
      if preview_xml(context, context.part, id, rel_type) is Some((part, root)) {
        if frame.content is ChartContent(_) {
          if try_artwork(context, ops, step => draw_chart(step, ops, part, box)) {
            context.counts.charts_rendered += 1
            ops.push(Restore)
            return
          }
        }
        title = chart_type(root)
        labels.append(chart_labels(root))
      }
    }
    _ => ()
  }
  guard context.skip_unsupported else {
    raise Unsupported("unimplemented \{detail}")
  }
  if kind == "chart" {
    context.counts.chart_placeholders += 1
  }
  record_unsupported(context, Approximated, "placeholder for \{detail}")
  paint_path(
    context,
    ops,
    box,
    rect,
    Some(@oxml.Fill::solid(@units.RgbColor::new(244, 247, 250))),
    Some(
      solid_line(@oxml.Color::srgb(@units.RgbColor::new(135, 152, 170)), 12700L),
    ),
  )
  let title_width = title.length().to_double() * 0.65
  let size = @cmp.minimum(
    16.0,
    @cmp.minimum(box.width / title_width, box.height / 2),
  )
  let font = @slide.RunProperties::default()
    .with_font("Carlito")
    .with_font_size(Pt(size))
    .with_text_fill(@oxml.Fill::solid(@units.RgbColor::new(45, 64, 85)))
  let paragraphs = [
    @slide.Paragraph::of_styled_text(title, font.with_bold()).with_alignment(
      AlignCenter,
    ),
  ]
  let small = font.with_font_size(Pt(size * 0.8))
  for label in labels {
    // Reserve enough room to keep the object type visible on small frames.
    if (paragraphs.length() + 1).to_double() * size * 1.5 > box.height {
      break
    }
    if label.length().to_double() * size * 0.55 <= box.width {
      paragraphs.push(
        @slide.Paragraph::of_styled_text(label, small).with_alignment(
          AlignCenter,
        ),
      )
    }
  }
  let body = @slide.TextBody::of_paragraphs(paragraphs).with_body_properties(
    @slide.BodyProperties::default()
    .with_anchor(AnchorCenter)
    .with_insets(left=Emu(0L), right=Emu(0L), top=Emu(0L), bottom=Emu(0L)),
  )
  draw_text(context, body, box.width, box.height, ops)
  ops.push(Restore)
}
