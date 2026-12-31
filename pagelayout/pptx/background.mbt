///|
fn substitute_ph_clr(
  element : @xml.XmlElement,
  resolved : @pagelayout.Color,
  alpha : Double,
  depth~ : Int32 = 0,
) -> @xml.XmlElement raise {
  guard depth < MAX_XML_NESTING_DEPTH else {
    raise InvalidPresentation("theme fill XML nesting depth exceeds maximum")
  }
  if element.name.uri == @oxml.drawing_ns &&
    element.name.local_name == "schemeClr" &&
    attribute(element, "val") == Some("phClr") {
    let children = element.children.copy()
    children.insert(
      0,
      Element({
        name: @xml.QName::new(@oxml.drawing_ns, "alpha"),
        attributes: [
          (
            @xml.QName::unqualified("val"),
            (alpha * 100000.0).to_int().to_string(),
          ),
        ],
        children: [],
      }),
    )
    return {
      name: @xml.QName::new(@oxml.drawing_ns, "srgbClr"),
      attributes: [
        (@xml.QName::unqualified("val"), resolved.to_hex()[1:].to_owned()),
      ],
      children,
    }
  }
  let children : Array[@xml.XmlNode] = []
  for node in element.children {
    match node {
      Element(child_element) =>
        children.push(
          Element(
            substitute_ph_clr(child_element, resolved, alpha, depth=depth + 1),
          ),
        )
      _ => children.push(node)
    }
  }
  { ..element, children, }
}

///|
fn draw_background(
  context : SlideContext,
  background : @slide.Background,
  width : Double,
  height : Double,
  ops : Array[@pagelayout.GraphicOp],
) -> Unit raise {
  fn paint(fill : @oxml.Fill) -> Unit raise {
    paint_path(
      context,
      ops,
      { width, height, rotated: false, },
      [Rectangle(0, 0, width, height)],
      Some(fill),
      None,
    )
  }
  match background {
    Properties(properties) => {
      if properties.effects is Some(effects) &&
        effects != @oxml.EffectList::empty() {
        approximate(context, "background effects in \{context.part}")
      }
      if properties.fill is Some(fill) {
        paint(fill)
      }
    }
    StyleReference(index, placeholder) => {
      guard context.theme is Some(theme) &&
        theme.format_scheme() is Some(format) else {
        raise InvalidPresentation(
          "background style without a theme format scheme",
        )
      }
      let list_name = if index >= 1001 {
        "bgFillStyleLst"
      } else {
        "fillStyleLst"
      }
      let offset = if index >= 1001 { index - 1001 } else { index - 1 }
      guard child(format, list_name)
        .map(element_children)
        .bind(fills => fills.get(offset))
        is Some(fill) else {
        raise InvalidPresentation("background style index \{index} is missing")
      }
      let (resolved, alpha) = color(context, placeholder)
      let reader = @xml.XmlReader::new(
        @xml.decode_xml_bytes(
          Bytes::from_array(xml_bytes(substitute_ph_clr(fill, resolved, alpha))),
        ),
      )
      guard reader.next() is Some(StartElement(name, attributes)) else {
        raise InvalidPresentation("invalid theme fill")
      }
      let fill = @oxml.parse_fill(reader, name, attributes)
      paint(fill)
    }
  }
}
