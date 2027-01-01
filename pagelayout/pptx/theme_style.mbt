///|
/// Style matrix references carry the color for phClr inside the chosen
/// theme entry. Ignore a disabled reference before consulting the theme.
fn style_reference(
  extension : Array[@xml.XmlElement],
  kind : String,
) -> (Int32, @oxml.Color?)? raise {
  guard extension
    .iter()
    .find_first(element => {
      element.name.uri == @oxml.presentation_ns &&
      element.name.local_name == "style"
    })
    .bind(style => child(style, kind))
    is Some(reference) else {
    return None
  }
  read_style_reference(reference)
}

///|
fn read_style_reference(
  reference : @xml.XmlElement,
) -> (Int32, @oxml.Color?)? raise {
  let index = attribute(reference, "idx")
    .bind(@oxml.parse_signed_int)
    .unwrap_or(0)
  guard index > 0 && index != 1000 else { return None }
  guard element_children(reference).get(0) is Some(element) else {
    return Some((index, None))
  }
  Some((index, Some(read_style_color(element))))
}

///|
fn read_style_color(element : @xml.XmlElement) -> @oxml.Color raise {
  let reader = @xml.XmlReader::new(
    @xml.decode_xml_bytes(Bytes::from_array(xml_bytes(element))),
  )
  guard reader.next() is Some(StartElement(name, attributes)) else {
    raise InvalidPresentation("invalid style color")
  }
  @oxml.parse_color_element(reader, name, attributes)
}

///|
fn theme_style(
  context : SlideContext,
  list : String,
  index : Int32,
  placeholder : @oxml.Color?,
) -> @xml.XmlElement raise {
  guard context.theme
    .bind(theme => theme.format_scheme())
    .bind(format => child(format, list))
    .bind(styles => element_children(styles).get(index - 1))
    is Some(element) else {
    raise InvalidPresentation(
      "missing theme \{list} style \{index} in \{context.part}",
    )
  }
  guard placeholder is Some(placeholder) else { return element }
  let (resolved, alpha) = color(context, placeholder)
  substitute_ph_clr(element, resolved, alpha)
}

///|
fn theme_fill(
  context : SlideContext,
  index : Int32,
  placeholder : @oxml.Color?,
) -> @oxml.Fill? raise {
  guard index > 0 && index != 1000 else { return None }
  let element = if index >= 1001 {
    theme_style(context, "bgFillStyleLst", index - 1000, placeholder)
  } else {
    theme_style(context, "fillStyleLst", index, placeholder)
  }
  Some(read_style_fill(element))
}

///|
fn read_style_fill(element : @xml.XmlElement) -> @oxml.Fill raise {
  let reader = @xml.XmlReader::new(
    @xml.decode_xml_bytes(Bytes::from_array(xml_bytes(element))),
  )
  guard reader.next() is Some(StartElement(name, attributes)) else {
    raise InvalidPresentation("invalid theme fill")
  }
  @oxml.parse_fill(reader, name, attributes)
}

///|
/// A direct line can override just the width or cap. An explicit noFill
/// suppresses the inherited line, including its decorations.
fn styled_stroke(
  context : SlideContext,
  extension : Array[@xml.XmlElement],
  stroke : @oxml.Stroke?,
) -> @oxml.Stroke? raise {
  if stroke is Some({ fill: Some(NoFill), .. }) {
    return stroke
  }
  guard style_reference(extension, "lnRef") is Some((index, placeholder)) else {
    return stroke
  }
  let styled_line = theme_style(context, "lnStyleLst", index, placeholder) catch {
    // An explicit paint still works if the referenced theme entry is missing.
    InvalidPresentation(_) if stroke is Some({ fill: Some(_), .. }) =>
      return stroke
    error => raise error
  }
  Some(merge_stroke(stroke, read_style_line(styled_line)))
}

///|
fn read_style_line(element : @xml.XmlElement) -> @oxml.Stroke raise {
  let reader = @xml.XmlReader::new(
    @xml.decode_xml_bytes(Bytes::from_array(xml_bytes(element))),
  )
  guard reader.next() is Some(StartElement(_, attributes)) else {
    raise InvalidPresentation("invalid theme line style")
  }
  @oxml.parse_stroke(reader, attributes)
}

///|
fn merge_stroke(stroke : @oxml.Stroke?, base : @oxml.Stroke) -> @oxml.Stroke {
  match stroke {
    Some(own) =>
      {
        width: merge_option(own.width, base.width),
        cap: merge_option(own.cap, base.cap),
        compound: merge_option(own.compound, base.compound),
        alignment: merge_option(own.alignment, base.alignment),
        fill: merge_option(own.fill, base.fill),
        dash: merge_option(own.dash, base.dash),
        join: merge_option(own.join, base.join),
        head_end: merge_option(own.head_end, base.head_end),
        tail_end: merge_option(own.tail_end, base.tail_end),
        extension: own.extension,
      }
    None => base
  }
}
