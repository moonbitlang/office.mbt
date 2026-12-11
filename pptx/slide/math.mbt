// Equations (`<a14:m>`, [MS-ODRAWXML] 2.2.5 Math).
//
// PowerPoint stores an equation as OMML inside `<a14:m>`, a child of the
// paragraph. Because `a14` is an Office 2010 extension, the whole shape is
// wrapped in markup compatibility:
//
//   <mc:AlternateContent xmlns:mc="…">
//     <mc:Choice xmlns:a14="…" Requires="a14">
//       <p:sp> … <a:p><a:r>…</a:r><a14:m><m:oMath xmlns:m="…">…</m:oMath></a14:m></a:p> … </p:sp>
//     </mc:Choice>
//     <mc:Fallback>
//       <p:sp> … the same shape, each equation replaced by its fallback run … </p:sp>
//     </mc:Fallback>
//   </mc:AlternateContent>
//
// Build equations with `MathZone::new` and `ParagraphContent::MathContent`;
// the slide writer adds the wrapper to every `AutoShape` and table
// `GraphicFrame` that contains one. PowerPoint's own fallback is a picture
// of the equation; ours is the equation's text (typically its linear
// format), so consumers that do not understand `a14` still show something
// editable.
//
// Parsing leaves a slide's `<mc:AlternateContent>` as an `Unknown` shape so
// that PowerPoint's fallback pictures round-trip unchanged. Use
// `Shape::math_choice` to read the equation-bearing shape inside it.

///|
/// An equation in a paragraph.
///
/// - `omml` — The `<m:oMath>` (inline) or `<m:oMathPara>` (display) element.
/// - `fallback` — The run written in place of the equation for consumers
///   without equation support (the `mc:Fallback` branch).
#derive(Eq, Debug)
pub(all) struct MathZone {
  omml : @xml.XmlElement
  fallback : Run
}

///|
pub extend MathZone with @debug.Debug::{to_repr}

///|
pub extend MathZone with Eq::{not_equal, equal}

///|
/// An equation from its OMML element (`<m:oMath>` or `<m:oMathPara>`) and
/// the plain text shown by consumers without equation support.
pub fn MathZone::new(
  omml : @xml.XmlElement,
  fallback_text : String,
  properties~ : RunProperties = RunProperties::default(),
) -> MathZone {
  { omml, fallback: { properties, text: fallback_text, extension: [], }, }
}

///|
fn TextBody::has_math(self : TextBody) -> Bool {
  self.paragraphs
  .iter()
  .any(p => p.content.iter().any(c => c is MathContent(_)))
}

///|
fn TextBody::math_fallback(self : TextBody) -> TextBody {
  let paragraphs = self.paragraphs.map(p => {
    ..p,
    content: p.content.map(c => {
      match c {
        MathContent(m) => RunContent(m.fallback)
        other => other
      }
    }),
  })
  { ..self, paragraphs, }
}

///|
/// Whether the shape must be written inside `<mc:AlternateContent>`.
fn Shape::has_math(self : Shape) -> Bool {
  match self {
    AutoShape({ text_body: Some(body), .. }) => body.has_math()
    GraphicFrame({ content: TableContent(table), .. }) =>
      table.rows
      .iter()
      .any(row => {
        row.cells
        .iter()
        .any(cell => cell.text_body is Some(body) && body.has_math())
      })
    _ => false
  }
}

///|
/// The shape with every equation replaced by its fallback run.
fn Shape::math_fallback(self : Shape) -> Shape {
  match self {
    AutoShape({ text_body: Some(body), .. } as s) =>
      AutoShape({ ..s, text_body: Some(body.math_fallback()), })
    GraphicFrame({ content: TableContent(table), .. } as f) => {
      let rows = table.rows.map(row => {
        ..row,
        cells: row.cells.map(cell => {
          ..cell,
          text_body: cell.text_body.map(b => b.math_fallback()),
        }),
      })
      GraphicFrame({ ..f, content: TableContent({ ..table, rows, }), })
    }
    other => other
  }
}

///|
/// Write `shape` inside `<mc:AlternateContent>`: the shape with its
/// equations as the `a14` choice, and its fallback as `mc:Fallback`.
fn write_math_alternate(
  w : @xml.XmlWriter,
  ctx : @oxml.WriteCtx,
  shape : Shape,
  write : (@xml.XmlWriter, @oxml.WriteCtx, Shape) -> Unit raise @xml.XmlError,
) -> Unit raise @xml.XmlError {
  let mc = @oxml.markup_compatibility_ns
  let mc_scope = declare_scoped(w, ctx, "mc", mc)
  w.start_element(@xml.QName::new(mc, "AlternateContent"))
  mc_scope.emit(w)
  w.start_element(@xml.QName::new(mc, "Choice"))
  let a14_scope = declare_scoped(w, ctx, "a14", @oxml.drawing_2010_ns)
  a14_scope.emit(w)
  w.attribute(@xml.QName::unqualified("Requires"), "a14")
  write(w, ctx, shape)
  w.end_element()
  a14_scope.close(ctx)
  w.start_element(@xml.QName::new(mc, "Fallback"))
  write(w, ctx, shape.math_fallback())
  w.end_element()
  w.end_element()
  mc_scope.close(ctx)
}

///|
/// A namespace binding made for one element's subtree.
priv struct ScopedNamespace {
  prefix : String
  uri : String
  /// False when the namespace was already in scope, so nothing is
  /// declared or forgotten.
  fresh : Bool
}

///|
/// Bind `uri` to `prefix` for the next element unless it is already in
/// scope. Call `emit` right after opening that element and `close`
/// after ending it.
fn declare_scoped(
  w : @xml.XmlWriter,
  ctx : @oxml.WriteCtx,
  prefix : String,
  uri : String,
) -> ScopedNamespace {
  match ctx.prefix_of(uri) {
    Some(existing) => { prefix: existing, uri, fresh: false, }
    None => {
      w.bind_namespace(prefix, uri)
      ctx.bind_namespace(prefix, uri)
      { prefix, uri, fresh: true, }
    }
  }
}

///|
fn ScopedNamespace::emit(
  self : ScopedNamespace,
  w : @xml.XmlWriter,
) -> Unit raise @xml.XmlError {
  if self.fresh {
    w.namespace_attr(self.prefix, self.uri)
  }
}

///|
fn ScopedNamespace::close(self : ScopedNamespace, ctx : @oxml.WriteCtx) -> Unit {
  if self.fresh {
    ctx.forget_namespace(self.uri)
  }
}

///|
/// Write `<a14:m>` around the equation's OMML. The `m` namespace is
/// declared here so each equation is self-contained.
fn write_math_zone(
  w : @xml.XmlWriter,
  ctx : @oxml.WriteCtx,
  m : MathZone,
) -> Unit raise @xml.XmlError {
  let a14 = declare_scoped(w, ctx, "a14", @oxml.drawing_2010_ns)
  w.start_element(@xml.QName::new(@oxml.drawing_2010_ns, "m"))
  a14.emit(w)
  let math = declare_scoped(w, ctx, "m", @oxml.math_ns)
  math.emit(w)
  @oxml.write_xml_element(w, ctx, m.omml)
  w.end_element()
  math.close(ctx)
  a14.close(ctx)
}

///|
/// Read a captured `<a14:m>` element as a `MathZone` with an empty
/// fallback run. `None` when it holds no `m:oMath` / `m:oMathPara`.
fn math_zone_of_element(el : @xml.XmlElement) -> MathZone? {
  for node in el.children {
    if node is Element(child) && child.name.uri == @oxml.math_ns {
      return Some(MathZone::new(child, ""))
    }
  }
  None
}

///|
/// The equation-bearing shape inside a parsed `<mc:AlternateContent>`:
/// for an `Unknown` shape whose choice requires `a14` and holds one
/// `<p:sp>` or `<p:graphicFrame>`, that shape parsed with its equations
/// as `MathContent`. `None` for anything else.
///
/// The `Unknown` shape itself is what the slide writes back, so reading
/// the choice does not disturb the original fallback.
pub fn Shape::math_choice(self : Shape) -> Shape? {
  guard self is Unknown(el) &&
    el.name.uri == @oxml.markup_compatibility_ns &&
    el.name.local_name == "AlternateContent" else {
    return None
  }
  for node in el.children {
    guard node is Element(choice) &&
      choice.name.uri == @oxml.markup_compatibility_ns &&
      choice.name.local_name == "Choice" else {
      continue
    }
    let requires = choice.attributes
      .iter()
      .find_first(a => a.0.uri == "" && a.0.local_name == "Requires")
      .map(a => a.1)
      .unwrap_or("")
    if !@oxml.xml_tokens(requires).contains("a14") {
      continue
    }
    let shapes = choice.children.filter_map(n => {
      match n {
        Element(e) => Some(e)
        _ => None
      }
    })
    guard shapes is [inner] else { return None }
    return parse_detached_shape(inner)
  }
  None
}

///|
/// Parse one detached `<p:sp>` / `<p:graphicFrame>` element by writing it
/// into a minimal slide and parsing that.
fn parse_detached_shape(el : @xml.XmlElement) -> Shape? {
  let w = @xml.XmlWriter::new()
  let ctx = @oxml.WriteCtx::with_well_known_prefixes()
  w.bind_namespace("p", @oxml.presentation_ns)
  w.bind_namespace("a", @oxml.drawing_ns)
  w.bind_namespace("r", @oxml.office_relationships_ns)
  let xml = try {
    w.start_element(@xml.QName::new(@oxml.presentation_ns, "sld"))
    w.namespace_attr("p", @oxml.presentation_ns)
    w.namespace_attr("a", @oxml.drawing_ns)
    w.namespace_attr("r", @oxml.office_relationships_ns)
    w.start_element(@xml.QName::new(@oxml.presentation_ns, "cSld"))
    w.start_element(@xml.QName::new(@oxml.presentation_ns, "spTree"))
    @oxml.write_xml_element(w, ctx, el)
    w.end_element()
    w.end_element()
    w.end_element()
    w.to_string()
  } catch {
    _ => return None
  }
  let slide = Slide::parse(@oxml.string_to_bytes(xml)) catch {
    _ => return None
  }
  match slide.shapes {
    [shape] => Some(shape)
    _ => None
  }
}

///|
/// The equation's text: its OMML `<m:t>` contents in document order, or
/// the fallback run's text when the OMML has none.
pub fn MathZone::plain_text(self : MathZone) -> String {
  let buf = StringBuilder()
  fn collect(el : @xml.XmlElement) -> Unit {
    let is_text = el.name.uri == @oxml.math_ns && el.name.local_name == "t"
    for node in el.children {
      match node {
        Element(child) => collect(child)
        Text(t) | CData(t) => if is_text { buf.write_string(t) }
      }
    }
  }
  collect(self.omml)
  let text = buf.to_string()
  if text.is_empty() {
    self.fallback.text
  } else {
    text
  }
}

///|
/// For a shape wrapped in `<mc:AlternateContent>`, the shape a consumer
/// that understands DrawingML 2010 equations should use: the `a14` choice
/// with its equations (`math_choice`), else the `mc:Fallback` shape. `None`
/// for other shapes, or when neither can be read.
pub fn Shape::resolve_alternate_content(self : Shape) -> Shape? {
  if self.math_choice() is Some(shape) {
    return Some(shape)
  }
  guard self is Unknown(el) &&
    el.name.uri == @oxml.markup_compatibility_ns &&
    el.name.local_name == "AlternateContent" else {
    return None
  }
  for node in el.children {
    guard node is Element(fallback) &&
      fallback.name.uri == @oxml.markup_compatibility_ns &&
      fallback.name.local_name == "Fallback" else {
      continue
    }
    let shapes = fallback.children.filter_map(n => {
      match n {
        Element(e) => Some(e)
        _ => None
      }
    })
    guard shapes is [inner] else { return None }
    return parse_detached_shape(inner)
  }
  None
}

///|
/// Whether the shape is an `<mc:AlternateContent>` wrapper kept as XML.
pub fn Shape::is_alternate_content(self : Shape) -> Bool {
  self is Unknown(el) &&
  el.name.uri == @oxml.markup_compatibility_ns &&
  el.name.local_name == "AlternateContent"
}
