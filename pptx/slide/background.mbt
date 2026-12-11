// Slide background — typed `<p:bg>`.
//
// `<p:bg>` (CT_Background) was previously captured into `Slide.extension`.
// This lifts it into a typed `Slide.background` field while keeping
// full round-trip fidelity: both the `<p:bgPr>` (explicit fill) and
// `<p:bgRef>` (theme style-matrix reference) forms are modelled, and any
// unmodelled `<p:bgPr>` children survive via `BackgroundProperties.extension`.

///|
/// A slide background, lifted from `<p:cSld><p:bg>` (CT_Background,
/// ECMA-376 §19.3.1.1). A slide with no `<p:bg>` inherits its background
/// from the layout / master, modelled as `Slide.background == None`.
///
/// - `Properties` (`<p:bgPr>`) — an explicit fill, optionally with effects.
/// - `StyleReference` (`<p:bgRef>`) — a reference into the theme's
///   `bgFillStyleLst` (the `Int` `idx`, one-based) plus a colour that
///   resolves the referenced style's `phClr` placeholder. This is the form
///   `Presentation::new()` emits on its slide master.
#derive(Eq, Debug)
pub(all) enum Background {
  Properties(BackgroundProperties)
  StyleReference(Int32, @oxml.Color)
}

///|
pub extend Background with @debug.Debug::{to_repr}

///|
pub extend Background with Eq::{not_equal, equal}

///|
/// `<p:bgPr>` body (CT_BackgroundProperties, ECMA-376 §19.3.1.2).
///
/// - `fill` — The fill — `<a:solidFill>` / `<a:gradFill>` / `<a:blipFill>` /
///   `<a:pattFill>` / `<a:noFill>`. The schema requires a fill, but it is
///   `Option` (like `AutoShape.fill`) so the rare `<a:grpFill>` form, which
///   `@oxml.Fill` doesn't model, round-trips via `extension` rather than
///   being dropped.
/// - `shade_to_title` — The `shadeToTitle` attribute (default `false`).
/// - `effects` — `<a:effectLst>` if present.
#derive(Eq, Debug)
pub struct BackgroundProperties {
  fill : @oxml.Fill?
  shade_to_title : Bool
  effects : @oxml.EffectList?
  extension : Array[@xml.XmlElement]
}

///|
pub extend BackgroundProperties with @debug.Debug::{to_repr}

///|
pub extend BackgroundProperties with Eq::{not_equal, equal}

///|
/// Build a `<p:bgPr>` background from a fill (no effects, `shadeToTitle`
/// unset) — the common case behind `Slide::with_background`.
pub fn BackgroundProperties::of_fill(fill : @oxml.Fill) -> BackgroundProperties {
  { fill: Some(fill), shade_to_title: false, effects: None, extension: [], }
}

// --- Slide builders (immutable) ---

///|
/// Return a new `Slide` with a solid-fill background of the given colour.
/// The most common case — e.g. a full-bleed brand colour behind a slide.
pub fn Slide::with_background(self : Slide, fill : @oxml.Fill) -> Slide {
  { ..self, background: Some(Properties(BackgroundProperties::of_fill(fill))), }
}

///|
/// Return a new `Slide` whose background references a theme background style
/// (`<p:bgRef>`): `idx` is the one-based index into the theme's
/// `bgFillStyleLst` and `color` resolves the style's `phClr` placeholder
/// (typically a scheme colour such as `bg1`).
pub fn Slide::with_background_ref(
  self : Slide,
  idx : Int32,
  color : @oxml.Color,
) -> Slide {
  { ..self, background: Some(StyleReference(idx, color)), }
}

///|
/// Return a new `Slide` with no explicit background — it inherits the
/// layout / master background. Clears any previously set `background`.
pub fn Slide::without_background(self : Slide) -> Slide {
  { ..self, background: None, }
}

///|
/// The background as a `<p:bg>` element, for parts that keep their common
/// slide data as captured XML (slide masters and layouts).
pub fn Background::to_xml_element(
  self : Background,
) -> @xml.XmlElement raise SlideError {
  let xml = background_xml(self) catch { e => raise wrap_xml(e) }
  let r = @xml.XmlReader::new(xml)
  guard next_event(r) is StartElement(_, _) else {
    raise Malformed("background: expected <p:cSld>")
  }
  guard next_event(r) is StartElement(name, attrs) else {
    raise Malformed("background: expected <p:bg>")
  }
  collect_subtree_unknown(r, name, attrs)
}

///|
/// Read a captured `<p:bg>` element.
pub fn Background::from_xml_element(
  el : @xml.XmlElement,
) -> Background raise SlideError {
  let r = @xml.XmlReader::new(serialize_standalone_xml(el))
  guard next_event(r) is StartElement(_, _) else {
    raise Malformed("background: expected <p:bg>")
  }
  parse_bg(r)
}

///|
/// `<p:bg>` inside a `<p:cSld>` that declares the namespaces it uses.
fn background_xml(bg : Background) -> String raise @xml.XmlError {
  let w = @xml.XmlWriter::new()
  let ctx = @oxml.WriteCtx::with_well_known_prefixes()
  w.bind_namespace("p", @oxml.presentation_ns)
  w.bind_namespace("a", @oxml.drawing_ns)
  w.bind_namespace("r", @oxml.office_relationships_ns)
  w.start_element(@xml.QName::new(@oxml.presentation_ns, "cSld"))
  w.namespace_attr("p", @oxml.presentation_ns)
  w.namespace_attr("a", @oxml.drawing_ns)
  w.namespace_attr("r", @oxml.office_relationships_ns)
  write_bg(w, ctx, bg)
  w.end_element()
  w.to_string()
}
