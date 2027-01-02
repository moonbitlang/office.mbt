///|
fn svg_blip_id(fill : @oxml.BlipFill) -> String? {
  for blip in fill.extension {
    guard blip.name == @xml.QName::new(@oxml.drawing_ns, "blip") &&
      child(blip, "extLst") is Some(list) else {
      continue
    }
    for ext in element_children(list) {
      guard ext.name == @xml.QName::new(@oxml.drawing_ns, "ext") &&
        attribute(ext, "uri") == Some(@oxml.svg_blip_ext_uri) &&
        child(ext, "svgBlip") is Some(svg) &&
        svg.name.uri == @oxml.svg_ns else {
        continue
      }
      for pair in svg.attributes {
        if pair.0 == @xml.QName::new(@oxml.office_relationships_ns, "embed") {
          return Some(pair.1)
        }
      }
    }
  }
  None
}

///|
fn svg_number(s : StringView) -> Double raise {
  let value = @string.parse_double(s)
  guard is_finite(value) && value.abs() <= 1.0e7 else {
    raise Unsupported("SVG coordinate outside supported range")
  }
  value
}

///|
fn svg_ink(value : String) -> @pagelayout.Color? raise {
  match value {
    "none" => None
    "black" => Some(@pagelayout.black)
    "white" => Some({ r: 255, g: 255, b: 255, })
    _ => {
      guard value.has_prefix("#") && value.length() == 7 else {
        raise Unsupported("unsupported SVG colour")
      }
      let rgb = @units.RgbColor::parse_hex(value[1:].to_owned())
      Some({ r: rgb.r, g: rgb.g, b: rgb.b, })
    }
  }
}

///|
/// Translate a static subset to the same path and text operations as native
/// drawings. Never pass SVG source, URLs, CSS, entities or scripts through to
/// the viewer. An unsupported picture falls back atomically to its raster.
fn draw_svg_picture(
  context : SlideContext,
  id : String,
  ops : Array[@pagelayout.GraphicOp],
  x : Double,
  y : Double,
  width : Double,
  height : Double,
) -> Unit raise {
  guard relationships(context.pkg, context.part).by_id(id) is Some(rel) &&
    rel.target_mode == Internal &&
    rel.rel_type == @opc.rt_image &&
    context.pkg.part_by_name(
      @opc.resolve_target(context.part, rel.target, Internal),
    )
    is Some(part) &&
    part.content_type.to_lower() == "image/svg+xml" &&
    part.bytes().length() <= 2 * 1024 * 1024 else {
    raise Unsupported("missing static SVG picture")
  }
  let root = parse_root(part.bytes())
  let svg_uri = "http://www.w3.org/2000/svg"
  guard root.name == @xml.QName::new(svg_uri, "svg") &&
    root.attributes
    .iter()
    .all(p => {
      p.0.local_name is ("viewBox" | "width" | "height" | "version" | "id")
    }) else {
    raise Unsupported("unsupported SVG viewport")
  }
  fn dimension(key : String, fallback : Double) -> Double raise {
    guard attribute(root, key) is Some(raw) else { return fallback }
    let length = if raw.has_suffix("px") {
      svg_number(raw[:raw.length() - 2])
    } else {
      svg_number(raw)
    }
    guard length >= 0.001 else { raise Unsupported("invalid SVG dimension") }
    length
  }
  let view = match attribute(root, "viewBox") {
    Some(view) =>
      view
      .replace_all(old=",", new=" ")
      .replace_all(old="\n", new=" ")
      .replace_all(old="\t", new=" ")
      .split(" ")
      .filter(p => !p.is_empty())
      .to_array()
      .map(svg_number)
    None => [0.0, 0.0, dimension("width", 0), dimension("height", 0)]
  }
  guard view is [left, top, w, h] && w >= 0.001 && h >= 0.001 else {
    raise Unsupported("invalid SVG viewport")
  }
  // SVG fits the viewBox inside its intrinsic viewport first. DrawingML
  // then stretches the resulting picture (including any letterboxing)
  // independently on each axis, just like the alternate bitmap.
  let intrinsic_w = dimension("width", width)
  let intrinsic_h = dimension("height", height)
  let fit = @cmp.minimum(intrinsic_w / w, intrinsic_h / h)
  let sx = fit * width / intrinsic_w
  let sy = fit * height / intrinsic_h
  ops.push(Save)
  ops.push(
    Transform({
      a: sx,
      b: 0,
      c: 0,
      d: sy,
      e: x + (width - sx * w) / 2 - left * sx,
      f: y + (height - sy * h) / 2 - top * sy,
    }),
  )
  ops.push(Clip([Rectangle(left, top, w, h)], NonZero))
  let start = ops.length()
  for elem in element_children(root) {
    guard elem.name.uri == svg_uri &&
      element_children(elem).is_empty() &&
      elem.attributes
      .iter()
      .all(p => {
        p.0.uri == "" &&
        p.0.local_name
        is ("x"
        | "y"
        | "cx"
        | "cy"
        | "r"
        | "rx"
        | "ry"
        | "width"
        | "height"
        | "x1"
        | "y1"
        | "x2"
        | "y2"
        | "id"
        | "fill"
        | "stroke"
        | "stroke-width"
        | "font-family"
        | "font-size"
        | "font-weight"
        | "text-anchor")
      }) else {
      raise Unsupported("unsupported SVG attribute or group")
    }
    fn number(name : String, default : Double) -> Double raise {
      match attribute(elem, name) {
        Some(value) => svg_number(value)
        None => default
      }
    }
    let fill = svg_ink(attribute(elem, "fill").unwrap_or("black"))
    let stroke = svg_ink(attribute(elem, "stroke").unwrap_or("none"))
    let thickness = number("stroke-width", 1)
    guard thickness > 0 else { raise Unsupported("invalid SVG stroke") }
    match elem.name.local_name {
      "rect" => {
        guard number("rx", 0) == 0 && number("ry", 0) == 0 else {
          raise Unsupported("rounded SVG rectangle")
        }
        let rw = number("width", 0)
        let rh = number("height", 0)
        if rw > 0 && rh > 0 {
          vector_path(
            ops,
            [Rectangle(number("x", 0), number("y", 0), rw, rh)],
            fill?,
            stroke?,
            thickness~,
          )
        }
      }
      "circle" | "ellipse" => {
        let r = number("r", 0)
        vector_ellipse(
          ops,
          number("cx", 0),
          number("cy", 0),
          number("rx", r),
          number("ry", r),
          fill?,
          stroke?,
          thickness~,
        )
      }
      "line" =>
        vector_path(
          ops,
          [
            MoveTo(number("x1", 0), number("y1", 0)),
            LineTo(number("x2", 0), number("y2", 0)),
          ],
          stroke?,
          thickness~,
        )
      "text" => {
        let text = StringBuilder()
        for node in elem.children {
          match node {
            Text(s) | CData(s) => text.write_string(s)
            _ => raise Unsupported("nested SVG text")
          }
        }
        let family = match attribute(elem, "font-family") {
          Some("serif") => "Times New Roman"
          Some("monospace") => "Courier New"
          None | Some("sans-serif") => "Arial"
          Some(name) => name
        }
        let anchor = match attribute(elem, "text-anchor") {
          Some("middle") => 0.5
          Some("end") => 1.0
          _ => 0.0
        }
        let size = number("font-size", 16)
        guard fill is Some(ink) && stroke is None && size > 0 else {
          raise Unsupported("unsupported SVG text paint")
        }
        let bold = attribute(elem, "font-weight") == Some("bold")
        let label = measure_label(
          context,
          text.to_string(),
          size,
          ink~,
          family~,
          bold~,
        )
        // The Office sans-serif default is Arial. Liberation Sans has
        // matching advances but shorter capitals. Match OS/2 sCapHeight
        // (both use 2048 units/em) about the authored SVG baseline.
        let height_scale = if family == "Arial" &&
          !context.font_fallbacks.contains(family) &&
          !context.fonts.catalog.is_registered("Liberation Sans") &&
          label.runs
          .iter()
          .all(run => run.style.face.family == "Liberation Sans") {
          (if bold { 1466.0 } else { 1467.0 }) / 1409.0
        } else {
          1.0
        }
        label.draw(
          context,
          ops,
          number("x", 0),
          number("y", 0),
          anchor~,
          height_scale~,
        )
      }
      "title" | "desc" => ()
      _ => raise Unsupported("unsupported SVG primitive")
    }
  }
  guard ops.length() > start else { raise Unsupported("empty SVG") }
  ops.push(Restore)
}
