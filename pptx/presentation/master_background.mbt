// Slide-master background: the background every slide inherits unless its
// layout or the slide itself sets one.

///|
/// Set the background of slide master `master_idx` (in `slide_masters()`
/// order). Slides and layouts without their own `<p:bg>` show it, and it is
/// what PowerPoint's "Format Background → Apply to All" edits.
///
/// Raises `Malformed` if the index is out of range or the master has no
/// `<p:cSld>`.
pub fn Presentation::set_master_background_mut(
  self : Presentation,
  master_idx : Int32,
  background : @slide.Background,
) -> Unit raise PptxError {
  let master_parts = self.pkg
    .parts()
    .filter(p => p.content_type == @oxml.ct_slide_master)
  guard master_idx >= 0 && master_idx < master_parts.length() else {
    raise Malformed(
      "set_master_background_mut: master_idx \{master_idx} out of range (have \{master_parts.length()} masters)",
    )
  }
  let part = master_parts[master_idx]
  let master = @slide_master.SlideMaster::parse(part.bytes()) catch {
    e => raise SlideMasterFailure(part.name + ": " + e.to_string())
  }
  let bg = background.to_xml_element() catch {
    e => raise Malformed("set_master_background_mut: " + e.to_string())
  }
  let mut found = false
  let extension = master.extension.map(el => {
    guard el.name.uri == @oxml.presentation_ns && el.name.local_name == "cSld" else {
      return el
    }
    found = true
    // CT_CommonSlideData: <p:bg> comes first, before <p:spTree>.
    let children : Array[@xml.XmlNode] = [Element(bg)]
    for child in el.children {
      if child is Element(c) &&
        c.name.uri == @oxml.presentation_ns &&
        c.name.local_name == "bg" {
        continue
      }
      children.push(child)
    }
    @xml.XmlElement::new(el.name, el.attributes, children)
  })
  guard found else {
    raise Malformed(
      "set_master_background_mut: " + part.name + " has no <p:cSld>",
    )
  }
  let bytes = { ..master, extension, }.serialize() catch {
    e => raise SlideMasterFailure(part.name + ": " + e.to_string())
  }
  self.replace_part_bytes(part.name, bytes, @oxml.ct_slide_master)
}

///|
/// The background of slide master `master_idx`, if it sets one.
pub fn Presentation::master_background(
  self : Presentation,
  master_idx : Int32,
) -> @slide.Background? raise PptxError {
  let master_parts = self.pkg
    .parts()
    .filter(p => p.content_type == @oxml.ct_slide_master)
  guard master_idx >= 0 && master_idx < master_parts.length() else {
    raise Malformed(
      "master_background: master_idx \{master_idx} out of range (have \{master_parts.length()} masters)",
    )
  }
  let part = master_parts[master_idx]
  let master = @slide_master.SlideMaster::parse(part.bytes()) catch {
    e => raise SlideMasterFailure(part.name + ": " + e.to_string())
  }
  for el in master.extension {
    guard el.name.uri == @oxml.presentation_ns && el.name.local_name == "cSld" else {
      continue
    }
    for child in el.children {
      if child is Element(c) &&
        c.name.uri == @oxml.presentation_ns &&
        c.name.local_name == "bg" {
        return Some(
          @slide.Background::from_xml_element(c) catch {
            e => raise SlideMasterFailure(part.name + ": " + e.to_string())
          },
        )
      }
    }
  }
  None
}
