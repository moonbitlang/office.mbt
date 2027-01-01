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
    StyleReference(index, placeholder) =>
      if theme_fill(context, index, Some(placeholder)) is Some(fill) {
        paint(fill)
      }
  }
}
