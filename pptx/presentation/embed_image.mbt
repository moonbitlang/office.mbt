// Media registration without touching the slide XML.
//
// `add_picture_mut` adds a picture shape for the caller, which means
// re-parsing and re-serialising the slide for every image. Generators
// that build a slide's whole shape tree in memory use these instead:
// register the media, get its relationship id, build the `Picture`
// themselves and call `update_slide_mut` once per slide.

///|
/// Add `bytes` as an image the slide at `slide_idx` can reference and
/// return the relationship id to use as the picture's blip embed (e.g.
/// with `@slide.Picture::of_image`).
///
/// Identical image bytes are stored once per presentation, and a slide
/// that already references the image gets its existing relationship id
/// back. Supported formats: PNG, JPEG, GIF, BMP, TIFF; anything else
/// raises `Malformed`.
pub fn Presentation::embed_image_mut(
  self : Presentation,
  slide_idx : Int32,
  bytes : FixedArray[Byte],
) -> String raise PptxError {
  let fmt = match @oxml.detect_image_format(bytes) {
    Some(f) => f
    None =>
      raise Malformed(
        "embed_image_mut: unrecognised image bytes (expected PNG / JPEG / GIF / BMP / TIFF)",
      )
  }
  let slide_name = self.slide_part_name_at(slide_idx, "embed_image_mut")
  let media_name = self.media_part_mut(
    bytes,
    fmt.extension(),
    fmt.content_type(),
  )
  self.image_relationship_mut(slide_name, media_name)
}

///|
/// Add an SVG image with a raster fallback for the slide at `slide_idx`
/// and return `(fallback_rid, svg_rid)`, the relationship ids for
/// `@slide.Picture::of_svg_image`'s `png_embed_id` and `svg_embed_id`.
/// Media is deduplicated as in `embed_image_mut`. Raises `Malformed` if
/// `fallback_bytes` is not a recognised raster image.
pub fn Presentation::embed_svg_image_mut(
  self : Presentation,
  slide_idx : Int32,
  svg_bytes~ : FixedArray[Byte],
  fallback_bytes~ : FixedArray[Byte],
) -> (String, String) raise PptxError {
  let fmt = match @oxml.detect_image_format(fallback_bytes) {
    Some(f) => f
    None =>
      raise Malformed(
        "embed_svg_image_mut: unrecognised fallback image bytes (expected PNG / JPEG / GIF / BMP / TIFF)",
      )
  }
  let slide_name = self.slide_part_name_at(slide_idx, "embed_svg_image_mut")
  let fallback_name = self.media_part_mut(
    fallback_bytes,
    fmt.extension(),
    fmt.content_type(),
  )
  let svg_name = self.media_part_mut(svg_bytes, "svg", @oxml.ct_svg)
  let fallback_rid = self.image_relationship_mut(slide_name, fallback_name)
  let svg_rid = self.image_relationship_mut(slide_name, svg_name)
  (fallback_rid, svg_rid)
}

///|
/// The part name of the slide at `slide_idx`, or `Malformed` naming
/// `caller` when the index is out of range.
fn Presentation::slide_part_name_at(
  self : Presentation,
  slide_idx : Int32,
  caller : String,
) -> String raise PptxError {
  let parts = self.ordered_slide_parts()
  if slide_idx < 0 || slide_idx >= parts.length() {
    raise Malformed(
      caller +
      ": slide_idx " +
      slide_idx.to_string() +
      " out of range (0.." +
      parts.length().to_string() +
      ")",
    )
  }
  parts[slide_idx].name
}

///|
/// The name of a media part holding exactly `bytes`, adding one (and its
/// `Default` content type) when the package has none yet.
fn Presentation::media_part_mut(
  self : Presentation,
  bytes : FixedArray[Byte],
  extension : String,
  content_type : String,
) -> String raise PptxError {
  for part in self.pkg.parts() {
    if part.content_type == content_type &&
      part.name.has_prefix("/ppt/media/") &&
      same_bytes(part.bytes(), bytes) {
      return part.name
    }
  }
  let name = self.next_image_part_name(extension)
  let part = @opc.Part::new(name, content_type, bytes) catch {
    e => raise OpcFailure(e.to_string())
  }
  self.pkg.add_part(part) catch {
    e => raise OpcFailure(e.to_string())
  }
  self.ensure_default_content_type(extension, content_type)
  name
}

///|
/// The id of the slide's image relationship to `media_name`, adding one
/// when the slide has none.
fn Presentation::image_relationship_mut(
  self : Presentation,
  slide_name : String,
  media_name : String,
) -> String raise PptxError {
  let rels = self.pkg.relationships_for(slide_name) catch {
    e => raise OpcFailure(e.to_string())
  }
  let target = relative_target(slide_name, media_name)
  for rel in rels.by_type(@opc.rt_image) {
    // Compare resolved part names: opened decks may use absolute targets
    // ("/ppt/media/image1.png") or "./" forms.
    if rel.target_mode is Internal &&
      @opc.resolve_target(slide_name, rel.target, rel.target_mode) == media_name {
      return rel.id
    }
  }
  let rid = next_unused_rid(rels)
  let rels = rels.with_relationship({
    id: rid,
    rel_type: @opc.rt_image,
    target,
    target_mode: Internal,
  }) catch {
    e => raise OpcFailure(e.to_string())
  }
  self.write_rels_for_part(slide_name, rels)
  rid
}

///|
fn same_bytes(a : FixedArray[Byte], b : FixedArray[Byte]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i in 0..<a.length() {
    if a[i] != b[i] {
      return false
    }
  }
  true
}
