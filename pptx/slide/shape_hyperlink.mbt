// Shape-level hyperlink / click action (`<p:cNvPr><a:hlinkClick>`).
//
// A hyperlink on a *whole shape* lives on its `<p:cNvPr>` as an
// `<a:hlinkClick>` child. This mirrors the run-level model
// (`RunProperties::with_hyperlink`) exactly: the builder stores an
// **unresolved** `target` (a URL or a jump-to-slide index), and
// `Presentation::update_slide_mut` resolves it into a slide-rels `rId`
// (`click`) + the `action` attribute just before serialisation (shared
// resolver with run hyperlinks).
//
// Build-only, like media and animations: a *parsed* shape's
// `<a:hlinkClick>` round-trips losslessly through the captured `<p:cNvPr>`
// in `extension`, so the parser leaves `hyperlink = None`; the
// typed field is set only by the builders.

///|
/// A hyperlink attached to a whole shape (`<p:cNvPr><a:hlinkClick>`).
/// `target` is the unresolved destination set by the builder; `click` /
/// `action` are filled by the resolver (`update_slide_mut`).
///
/// - `target` — Unresolved destination set by `with_hyperlink` /
///   `with_hyperlink_to_slide`. Cleared once resolved.
/// - `click` — Resolved relationship id emitted as `<a:hlinkClick r:id="…">`.
/// - `action` — Optional `action` attribute — `"ppaction://hlinksldjump"` for
///   internal-slide jumps (set by the resolver), `None` for external URLs.
#derive(Eq, Debug)
pub(all) struct ShapeHyperlink {
  target : HyperlinkTarget?
  click : String?
  action : String?
}

///|
pub extend ShapeHyperlink with @debug.Debug::{to_repr}

///|
pub extend ShapeHyperlink with Eq::{not_equal, equal}

///|
/// A shape hyperlink to an external URL (`https://`, `mailto:`, …).
/// Unresolved until `Presentation::update_slide_mut` allocates its rId.
pub fn ShapeHyperlink::external(url : String) -> ShapeHyperlink {
  { target: Some(ExternalUrl(url)), click: None, action: None, }
}

///|
/// A shape hyperlink that jumps to another slide by zero-based index (as
/// in `Presentation::slides()`). Resolved to an `rt_slide` relationship +
/// `action="ppaction://hlinksldjump"`.
pub fn ShapeHyperlink::to_slide(slide_idx : Int32) -> ShapeHyperlink {
  { target: Some(InternalSlide(slide_idx)), click: None, action: None, }
}

///|
/// The resolved `<a:hlinkClick>` element to emit on `<p:cNvPr>`, or `None`
/// when the hyperlink is absent or not yet resolved (no `click` rId). Used
/// by the shape writer.
fn ShapeHyperlink::resolved_element(self : ShapeHyperlink) -> @xml.XmlElement? {
  match self.click {
    Some(rid) => {
      let attrs : Array[(@xml.QName, String)] = [
        (@xml.QName::new(@oxml.office_relationships_ns, "id"), rid),
      ]
      match self.action {
        Some(a) => attrs.push((@xml.QName::unqualified("action"), a))
        None => ()
      }
      Some(
        @xml.XmlElement::new(
          @xml.QName::new(@oxml.drawing_ns, "hlinkClick"),
          attrs,
          [],
        ),
      )
    }
    None => None
  }
}

///|
/// The relationship id of the shape's click hyperlink, if it has one.
///
/// Works for built shapes (the resolved `hyperlink.click`) and for parsed
/// shapes, whose `<a:hlinkClick>` stays in the captured `<p:cNvPr>` in
/// `extension`. Resolve the id with `Presentation::hyperlink_target`.
pub fn Shape::click_rid(self : Shape) -> String? {
  let (hyperlink, extension) = match self {
    AutoShape(s) => (s.hyperlink, s.extension)
    Picture(p) => (p.hyperlink, p.extension)
    Connector(c) => (c.hyperlink, c.extension)
    Group(g) => (g.hyperlink, g.extension)
    GraphicFrame(f) => (f.hyperlink, f.extension)
    Unknown(_) => (None, [])
  }
  if hyperlink is Some({ click: Some(rid), .. }) {
    return Some(rid)
  }
  for el in extension {
    guard el.name.uri == @oxml.presentation_ns && el.name.local_name == "cNvPr" else {
      continue
    }
    for child in el.children {
      guard child is Element(c) &&
        c.name.uri == @oxml.drawing_ns &&
        c.name.local_name == "hlinkClick" else {
        continue
      }
      for attr in c.attributes {
        let (name, value) = attr
        // `r:id=""` marks an action without a target (media play, end
        // show); it names no relationship.
        if name.uri == @oxml.office_relationships_ns &&
          name.local_name == "id" &&
          !value.is_empty() {
          return Some(value)
        }
      }
    }
  }
  None
}
