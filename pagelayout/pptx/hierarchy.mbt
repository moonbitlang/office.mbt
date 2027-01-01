///|
/// A node's position is determined from its leaves, not XML record order.
/// Transition and presentation points in a diagram are not employees.
priv struct HierarchyNode {
  text : String
  shape : @xml.XmlElement?
  props : @xml.XmlElement?
  children : Array[(Int32, String)]
  mut center : Double
  mut level : Int32
}

///|
priv struct HierarchyStyle {
  fill : @oxml.Fill
  line : @oxml.Stroke?
  ink : @pagelayout.Color
  outline : @oxml.Stroke?
}

///|
fn hierarchy_style(
  context : SlideContext,
  colors : @xml.XmlElement?,
  quick : @xml.XmlElement?,
  name : String,
) -> HierarchyStyle raise {
  fn label(part : @xml.XmlElement?) -> @xml.XmlElement? {
    part.bind(xml => {
      element_children(xml)
      .iter()
      .find_first(el => {
        el.name.local_name == "styleLbl" && attribute(el, "name") == Some(name)
      })
    })
  }
  let scheme = label(colors)
  fn first(list : String) -> @oxml.Color? raise {
    let entry = scheme
      .bind(el => child(el, list))
      .bind(el => element_children(el).get(0))
    match entry {
      Some(c) => Some(read_style_color(c))
      None => None
    }
  }
  let bg = first("fillClrLst").unwrap_or(
    if context.theme is Some(_) {
      @oxml.Color::scheme(Accent1)
    } else {
      @oxml.Color::srgb(@units.RgbColor::new(91, 155, 213))
    },
  )
  let fg = drawing_color(context, scheme.bind(s => child(s, "txFillClrLst")), {
    r: 255,
    g: 255,
    b: 255,
  })
  // The quick style selects a theme line, the color style supplies phClr.
  // The glyph outline has its own color list, independent of the box.
  let border = first("linClrLst")
  let reference = label(quick)
    .bind(el => child(el, "style"))
    .bind(el => child(el, "lnRef"))
  let fallback = border.map(c => solid_line(c, 12700L))
  let line = if reference is Some(entry) {
    if read_style_reference(entry) is Some((index, placeholder)) {
      let style = try
        theme_style(
          context,
          "lnStyleLst",
          index,
          merge_option(border, placeholder),
        )
      catch {
        InvalidPresentation(_) => None
        error => raise error
      } noraise {
        el => Some(el)
      }
      match style {
        Some(el) => Some(read_style_line(el))
        None => fallback
      }
    } else {
      None
    }
  } else {
    fallback
  }
  {
    fill: SolidFill(bg),
    ink: fg,
    line,
    outline: first("txLinClrLst").map(c => solid_line(c, 12700L)),
  }
}

///|
fn hierarchy_line(
  props : @xml.XmlElement?,
  inherited : @oxml.Stroke?,
) -> @oxml.Stroke? raise {
  guard props.bind(el => child(el, "ln")) is Some(line) else {
    return inherited
  }
  let own = read_style_line(line)
  match inherited {
    Some(base) => Some(merge_stroke(Some(own), base))
    None => Some(own)
  }
}

///|
fn draw_hierarchy(
  context : SlideContext,
  ids : @xml.XmlElement,
  data : @xml.XmlElement,
  box : PaintBox,
  ops : Array[@pagelayout.GraphicOp],
) -> Bool raise {
  guard data.name.uri == @oxml.diagram_ns &&
    child(data, "ptLst") is Some(points) &&
    child(data, "cxnLst") is Some(links) &&
    element_children(points)
    .iter()
    .find_first(p => attribute(p, "type") == Some("doc"))
    is Some(doc) &&
    attribute(doc, "modelId") is Some(root_id) &&
    child(doc, "prSet").bind(pr => attribute(pr, "loTypeId")) is Some(layout) &&
    layout.has_suffix("/layout/orgChart1") else {
    return false
  }
  let colors = attribute(ids, "cs")
    .bind(id => preview_xml(context, context.part, id, @opc.rt_diagram_colors))
    .map(pair => pair.1)
  let quick = attribute(ids, "qs")
    .bind(id => {
      preview_xml(context, context.part, id, @opc.rt_diagram_quick_style)
    })
    .map(pair => pair.1)
  let root_style = hierarchy_style(context, colors, quick, "node0")
  let child_style = hierarchy_style(context, colors, quick, "node1")
  let nodes : Map[String, HierarchyNode] = Map([])
  for pt in element_children(points) {
    let kind = attribute(pt, "type").unwrap_or("node")
    if kind == "asst" {
      return false
    }
    if kind != "node" {
      continue
    }
    guard attribute(pt, "modelId") is Some(id) &&
      !nodes.contains(id) &&
      id != root_id &&
      nodes.length() < 512 else {
      return false
    }
    let text = child(pt, "t")
    let label = text.map(el => drawing_text(el)).unwrap_or("")
    nodes[id] = {
      text: label,
      shape: child(pt, "spPr"),
      props: text
      .bind(t => child(t, "p"))
      .bind(p => child(p, "r"))
      .bind(r => child(r, "rPr")),
      children: [],
      center: 0,
      level: 0,
    }
  }
  let mut root = None
  let visited : Map[String, Unit] = Map([])
  for link in element_children(links) {
    guard attribute(link, "type").unwrap_or("parOf") == "parOf" else {
      continue
    }
    guard attribute(link, "srcId") is Some(from) &&
      attribute(link, "destId") is Some(to) &&
      nodes.contains(to) &&
      !visited.contains(to) else {
      return false
    }
    visited[to] = ()
    if from == root_id {
      guard root is None else { return false }
      root = Some(to)
    } else {
      guard nodes.get(from) is Some(parent) else { return false }
      let order = attribute(link, "srcOrd")
        .bind(@oxml.parse_signed_int)
        .unwrap_or(0)
      parent.children.push((order, to))
    }
  }
  guard root is Some(root) && visited.length() == nodes.length() else {
    return false
  }
  // The unique-parent check excludes cycles reachable from root. Reject
  // disconnected components and bound depth before producing any artwork.
  let mut leaves = 0
  let mut levels = 0
  let mut placed = 0
  fn position(id : String, level : Int32) -> Unit {
    if level >= MAX_SHAPE_NESTING_DEPTH {
      return
    }
    let node = nodes[id]
    node.level = level
    placed += 1
    levels = @cmp.maximum(levels, level + 1)
    if node.children.is_empty() {
      node.center = leaves.to_double()
      leaves += 1
    } else {
      node.children.mut_view().stable_sort_by((a, b) => a.0.compare(b.0))
      for (_, child) in node.children {
        position(child, level + 1)
      }
      let first = node.children[0].1
      let last = node.children[node.children.length() - 1].1
      node.center = (nodes[first].center + nodes[last].center) / 2.0
    }
  }
  position(root, 0)
  guard placed == nodes.length() && leaves > 0 else { return false }
  // orgChart1 specifies a 2:1 box with 21% sibling and tier spacing.
  let w = @cmp.minimum(
    box.width / (leaves.to_double() * 1.21 - 0.21),
    box.height / (levels.to_double() * 0.71 - 0.21),
  )
  let h = w * 0.5
  let gap = w * 0.21
  let left = (box.width - (leaves - 1).to_double() * (w + gap)) / 2
  let top = (box.height - h - (levels - 1).to_double() * (h + gap)) / 2
  fn x(node : HierarchyNode) -> Double {
    left + node.center * (w + gap)
  }
  fn y(node : HierarchyNode) -> Double {
    top + node.level.to_double() * (h + gap)
  }
  for _, parent in nodes {
    if parent.children.is_empty() {
      continue
    }
    let bend = y(parent) + h + gap * 0.5
    let paths : Array[@pagelayout.PathSegment] = [
      MoveTo(x(parent), y(parent) + h),
      LineTo(x(parent), bend),
    ]
    for (_, id) in parent.children {
      let node = nodes[id]
      paths.push(MoveTo(x(parent), bend))
      paths.push(LineTo(x(node), bend))
      paths.push(LineTo(x(node), y(node)))
    }
    vector_path(ops, paths, stroke=@pagelayout.black)
  }
  let outline = round_rect_segments(context, w, h, [], 0)
  let node_box = PaintBox::{ width: w, height: h, rotated: false, }
  for _, node in nodes {
    ops.push(Save)
    ops.push(
      Transform({ ..@pagelayout.identity, e: x(node) - w / 2, f: y(node), }),
    )
    let context = context.translated(x(node) - w / 2, y(node))
    let style = if node.level == 0 { root_style } else { child_style }
    let fill = if node.shape.bind(el => child(el, "solidFill")) is Some(solid) {
      read_style_fill(solid)
    } else if node.shape.bind(el => child(el, "noFill")) is Some(_) {
      NoFill
    } else {
      style.fill
    }
    paint_path(
      context,
      ops,
      node_box,
      outline,
      Some(fill),
      hierarchy_line(node.shape, style.line),
    )
    let ink = drawing_color(
      context,
      node.props.bind(p => child(p, "solidFill")),
      style.ink,
    )
    let fitted = h * (if node.level == 0 { 0.375 } else { 0.45 })
    let size = @cmp.minimum(
      44.0,
      if fitted >= 1 {
        fitted.round()
      } else {
        fitted
      },
    )
    let outline = hierarchy_line(node.props, style.outline)
    measure_label(context, node.text, size, ink~, outline?, kern=true).draw(
      context,
      ops,
      w / 2,
      h / 2 + size * 0.29,
      anchor=0.5,
      max_width=w * 0.94,
    )
    ops.push(Restore)
  }
  true
}
