///|
/// The scale is separate from the authored size: exporters often repeat the
/// base size on every run, including those nested inside a superscript.
priv struct MathStyle {
  properties : @slide.RunProperties
  scale : Double
  script_depth : Int32
  cramped : Bool
  fit : Double
  display : Bool
}

///|
fn MathStyle::em(self : MathStyle) -> Double {
  // PowerPoint repeats the base size (and sometimes the face) at the
  // leaves. Resolve the script scale here, after inheriting those runs.
  let cambria = self.properties.latin is Some({ typeface: "Cambria Math", .. })
  let script = match self.script_depth {
    0 => 1.0
    1 => if cambria { 0.73 } else { 0.70 }
    _ => if cambria { 0.60 } else { 0.55 }
  }
  self.properties.font_size.map(size => size.value()).unwrap_or(18.0) *
  self.scale *
  script *
  self.fit
}

///|
fn MathStyle::scaled(self : MathStyle, factor : Double) -> MathStyle {
  { ..self, scale: self.scale * factor, display: false, }
}

///|
/// Each MATH script percentage is relative to the unscripted size.
fn MathStyle::script(self : MathStyle) -> MathStyle {
  { ..self, script_depth: self.script_depth + 1, display: false, }
}

///|
/// An m:r can contain both m:rPr (math styling) and a:rPr (DrawingML).
fn math_child(
  node : @xml.XmlElement,
  name : String,
  ns~ : String = @oxml.math_ns,
) -> @xml.XmlElement? {
  for item in node.children {
    if item is Element(child) &&
      child.name.uri == ns &&
      child.name.local_name == name {
      return Some(child)
    }
  }
  None
}

///|
fn math_value(properties : @xml.XmlElement?, name : String) -> String? {
  properties.bind(p => math_child(p, name)).bind(p => attribute(p, "val"))
}

///|
fn math_flag(
  properties : @xml.XmlElement?,
  name : String,
  default~ : Bool = false,
) -> Bool {
  guard properties.bind(p => math_child(p, name)) is Some(flag) else {
    return default
  }
  match attribute(flag, "val") {
    Some("0" | "false" | "off") => false
    _ => true
  }
}

///|
/// Read the DrawingML properties used by equation runs and control symbols.
/// The rest of the paragraph has already gone through slide style resolution.
fn math_drawing_style(
  inherited : @slide.RunProperties,
  props : @xml.XmlElement,
) -> @slide.RunProperties raise {
  let attrs = props.attributes
  let mut result = {
    ..inherited,
    bold: merge_option(@oxml.bool_attr_opt(attrs, "b"), inherited.bold),
    italic: merge_option(@oxml.bool_attr_opt(attrs, "i"), inherited.italic),
    lang: @oxml.optional_attr_or(attrs, "lang", inherited.lang),
  }
  if @oxml.optional_attr(attrs, "sz").bind(@oxml.parse_signed_int) is Some(sz) &&
    sz > 0 {
    result = result.with_font_size(Pt(sz.to_double() / 100.0))
  }
  for child in element_children(props) {
    guard child.name.uri == @oxml.drawing_ns else { continue }
    match child.name.local_name {
      "latin" | "ea" | "cs" as script =>
        if attribute(child, "typeface") is Some(name) {
          let face = @slide.TextFont::new(name)
          result = match script {
            "latin" => { ..result, latin: Some(face), }
            "ea" => { ..result, east_asian: Some(face), }
            _ => { ..result, complex_script: Some(face), }
          }
        }
      "noFill" | "solidFill" | "gradFill" | "pattFill" | "blipFill" => {
        let reader = @xml.XmlReader::new(
          @xml.decode_xml_bytes(Bytes::from_array(xml_bytes(child))),
        )
        guard reader.next() is Some(StartElement(name, attributes)) else {
          raise InvalidPresentation("invalid equation fill")
        }
        let fill = @oxml.parse_fill(reader, name, attributes) catch {
          e => raise InvalidPresentation("invalid equation fill: \{e}")
        }
        result = result.with_text_fill(fill)
      }
      _ => ()
    }
  }
  result
}

///|
fn MathStyle::at(self : MathStyle, node : @xml.XmlElement) -> MathStyle raise {
  let mut properties = self.properties
  if math_child(node, "rPr", ns=@oxml.drawing_ns) is Some(drawing) {
    properties = math_drawing_style(properties, drawing)
  }
  let math = math_child(node, "rPr")
  if math_value(math, "sty") is Some(style) {
    properties = {
      ..properties,
      italic: Some(style == "i" || style == "bi"),
      bold: Some(style == "b" || style == "bi"),
    }
  }
  { ..self, properties, }
}

///|
fn MathStyle::control(
  self : MathStyle,
  props : @xml.XmlElement?,
) -> MathStyle raise {
  match props.bind(p => math_child(p, "ctrlPr")) {
    Some(ctrl) => self.at(ctrl)
    None => self
  }
}
