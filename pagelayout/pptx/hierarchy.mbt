///|
/// A node's position is determined from its leaves, not XML record order.
/// Transition and presentation points in a diagram are not employees.
priv struct HierarchyNode {
  text : String
  fill : @pagelayout.Color
  ink : @pagelayout.Color
  children : Array[(Int32, String)]
  mut center : Double
  mut level : Int32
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
  let scheme = attribute(ids, "cs")
    .bind(id => preview_xml(context, context.part, id, @opc.rt_diagram_colors))
    .bind(pair => {
      element_children(pair.1)
      .iter()
      .find_first(el => attribute(el, "name") == Some("node0"))
    })
  let default_bg = if context.theme is Some(_) {
    color(context, @oxml.Color::scheme(Accent1)).0
  } else {
    { r: 91, g: 155, b: 213, }
  }
  let bg = drawing_color(
    context,
    scheme.bind(s => child(s, "fillClrLst")),
    default_bg,
  )
  let fg = drawing_color(context, scheme.bind(s => child(s, "txFillClrLst")), {
    r: 255,
    g: 255,
    b: 255,
  })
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
    let text_fill = text
      .bind(t => child(t, "p"))
      .bind(p => child(p, "r"))
      .bind(r => child(r, "rPr"))
      .bind(p => child(p, "solidFill"))
    nodes[id] = {
      text: label,
      fill: drawing_color(
        context,
        child(pt, "spPr").bind(p => child(p, "solidFill")),
        bg,
      ),
      ink: drawing_color(context, text_fill, fg),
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
  let line = @pagelayout.Color::{ r: 105, g: 105, b: 105, }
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
    vector_path(ops, paths, stroke=line, thickness=1.5)
  }
  let outline = round_rect_segments(context, w, h, [], 0)
  for _, node in nodes {
    ops.push(Save)
    ops.push(
      Transform({ ..@pagelayout.identity, e: x(node) - w / 2, f: y(node), }),
    )
    vector_path(ops, outline, fill=node.fill)
    let size = @cmp.minimum(
      44.0,
      h * (if node.level == 0 { 0.375 } else { 0.45 }),
    )
    vector_label(
      context,
      ops,
      node.text,
      w / 2,
      h / 2 + size * 0.31,
      size,
      node.ink,
      anchor=0.5,
      max_width=w * 0.94,
    )
    ops.push(Restore)
  }
  true
}
