// Modified for office.mbt: follow the workspace warning conventions.
// Speaker-notes builder.
//
// `set_notes_mut(slide_idx, text)` attaches a notes slide to the
// given source slide. If a notes slide already exists for that slide
// we replace its bytes; otherwise we synthesise a fresh
// `/ppt/notesSlides/notesSlideN.xml` part, plumb the slide → notes
// relationship, and register the Override content type.
//
// PowerPoint Online refuses to open a deck whose notes slides aren't
// backed by a notes master (it pops a "needs repair" banner), so on
// the first call to `set_notes_mut` we also synthesise a minimal
// `/ppt/notesMasters/notesMaster1.xml` linked to the existing
// `theme1.xml` and register it via `<p:notesMasterIdLst>` in
// `presentation.xml`. Subsequent calls reuse the master.

///|
/// Set the speaker notes on slide `slide_idx` to `text`. Creates the
/// underlying notesSlide part on first use; replaces its body on
/// subsequent calls. Raises `Malformed` if the slide index is out of
/// range.
///
/// Each line of `text` becomes its own paragraph, as when typing the notes
/// in PowerPoint.
///
/// The first notes of a deck create its notes master, whose slide image is
/// sized for the deck's slide size at that time: set the slide size first.
pub fn Presentation::set_notes_mut(
  self : Presentation,
  slide_idx : Int32,
  text : String,
) -> Unit raise PptxError {
  let paragraphs = text
    .split("\n")
    .map(line => {
      let line = line.to_owned()
      // CRLF input: drop the carriage return.
      let line = if line.has_suffix("\r") {
        line.exact_view(start=0, end=line.length() - 1).to_owned()
      } else {
        line
      }
      @slide.Paragraph::of_text(line)
    })
    .to_array()
  self.set_notes_paragraphs_mut(slide_idx, paragraphs)
}

///|
/// Set the speaker notes on slide `slide_idx` to `paragraphs`, which may
/// carry bullets, levels and run formatting. Creates the notesSlide part on
/// first use; replaces its body on subsequent calls. Raises `Malformed` if
/// the slide index is out of range.
///
/// Hyperlinks are not resolved in notes: a run's `hyperlink_target` is not
/// written. As with `set_notes_mut`, set the slide size before the first
/// notes.
pub fn Presentation::set_notes_paragraphs_mut(
  self : Presentation,
  slide_idx : Int32,
  paragraphs : Array[@slide.Paragraph],
) -> Unit raise PptxError {
  let slide_parts = self.ordered_slide_parts()
  if slide_idx < 0 || slide_idx >= slide_parts.length() {
    raise Malformed(
      "set_notes_mut: slide_idx " +
      slide_idx.to_string() +
      " out of range (have " +
      slide_parts.length().to_string() +
      " slides)",
    )
  }
  let slide_part = slide_parts[slide_idx]
  let slide_name = slide_part.name

  // Make sure a notes master is in place — PowerPoint Online flags a
  // notesSlide with no backing master as needing repair.
  let notes_master_name = self.ensure_notes_master()

  // Build the typed NotesSlide value first — text escaping comes for
  // free through the XML writer.
  let notes = build_notes_slide(paragraphs)
  let notes_bytes = notes.serialize() catch {
    e => raise NotesFailure(e.to_string())
  }

  // Is there already a notes slide attached to this slide? If so we
  // overwrite that part rather than creating a new one.
  let slide_rels = self.pkg.relationships_for(slide_name) catch {
    e => raise OpcFailure(e.to_string())
  }
  let existing_rels = slide_rels.by_type(@opc.rt_notes_slide)
  if !existing_rels.is_empty() {
    // Resolve relative target → absolute part name and replace bytes.
    let existing_target = @opc.resolve_target(
      slide_name,
      existing_rels[0].target,
      existing_rels[0].target_mode,
    )
    self.replace_part_bytes(existing_target, notes_bytes, @oxml.ct_notes_slide)
    return
  }

  // Fresh notesSlide. Allocate a part name + slide-rels rId.
  let notes_name = self.next_notes_part_name()
  let new_rid = next_unused_rid(slide_rels)
  // 1. Add the notes part.
  let notes_part = @opc.Part::new(notes_name, @oxml.ct_notes_slide, notes_bytes) catch {
    e => raise OpcFailure(e.to_string())
  }
  self.pkg.add_part(notes_part) catch {
    e => raise OpcFailure(e.to_string())
  }
  // 2. Add notesSlideN.xml.rels — link to the notes master + back to
  //    the source slide. PowerPoint expects the notes-master rel
  //    first; we match that ordering.
  let notes_rels = @opc.Relationships::new(notes_name)
    .with_relationship({
      id: "rId1",
      rel_type: @opc.rt_notes_master,
      target: relative_target(notes_name, notes_master_name),
      target_mode: Internal,
    })
    .with_relationship({
      id: "rId2",
      rel_type: @opc.rt_slide,
      target: relative_target(notes_name, slide_name),
      target_mode: Internal,
    }) catch {
      e => raise OpcFailure(e.to_string())
    }
  self.write_rels_for_part(notes_name, notes_rels)
  // 3. Add slideN.xml.rels — append slide → notesSlide rel.
  let updated_slide_rels = slide_rels.with_relationship({
    id: new_rid,
    rel_type: @opc.rt_notes_slide,
    target: relative_target(slide_name, notes_name),
    target_mode: Internal,
  }) catch {
    e => raise OpcFailure(e.to_string())
  }
  self.write_rels_for_part(slide_name, updated_slide_rels)
  // 4. Register an Override content type for the notes part.
  let ct = self.pkg
    .content_types()
    .with_override(notes_name, @oxml.ct_notes_slide)
  self.pkg.set_content_types(ct)
  self.pkg.regenerate_content_types_part() catch {
    e => raise OpcFailure(e.to_string())
  }
}

// --- notes-master synthesis ---

///|
/// Locate (or synthesise on first call) a notes-master part. Returns
/// its absolute OPC name (e.g. `/ppt/notesMasters/notesMaster1.xml`).
/// The synthesised master:
///   - lives at `/ppt/notesMasters/notesMaster1.xml`
///   - declares an Override content type
///   - has a `.rels` linking to the existing `theme1.xml` (we share
///     the deck's main theme rather than duplicating it as `theme2.xml`
///     — PowerPoint accepts this and we save a few KB)
///   - is referenced from `presentation.xml.rels`
///   - is registered in `presentation.xml`'s `<p:notesMasterIdLst>`
fn Presentation::ensure_notes_master(
  self : Presentation,
) -> String raise PptxError {
  // Already present? Reuse it.
  for p in self.pkg.parts() {
    if p.content_type == @oxml.ct_notes_master {
      return p.name
    }
  }
  let notes_master_name = "/ppt/notesMasters/notesMaster1.xml"
  // 1. Add the notes-master part itself.
  let master_part = @opc.Part::new(
    notes_master_name,
    @oxml.ct_notes_master,
    @oxml.string_to_bytes(self.notes_master_xml()),
  ) catch {
    e => raise OpcFailure(e.to_string())
  }
  self.pkg.add_part(master_part) catch {
    e => raise OpcFailure(e.to_string())
  }
  // 2. Duplicate `theme1.xml` as `theme2.xml` for the notes master.
  //    PowerPoint Online flags the file as needing repair if the
  //    notes master shares the main theme, even though the rels
  //    structure is otherwise legal — so we pay the small (~2 KB)
  //    cost of a separate theme part to keep the file repair-clean.
  let main_theme_name = find_theme_part_name(self.pkg)
  let theme2_name = "/ppt/theme/theme2.xml"
  let main_theme_bytes = self.pkg.require_part(main_theme_name) catch {
    e => raise OpcFailure(e.to_string())
  }
  let theme2_part = @opc.Part::new(
    theme2_name,
    @oxml.ct_theme,
    main_theme_bytes.bytes(),
  ) catch {
    e => raise OpcFailure(e.to_string())
  }
  self.pkg.add_part(theme2_part) catch {
    e => raise OpcFailure(e.to_string())
  }
  // 3. notesMaster1.xml.rels → theme2.xml.
  let master_rels = @opc.Relationships::new(notes_master_name).with_relationship({
      id: "rId1",
      rel_type: @opc.rt_theme,
      target: relative_target(notes_master_name, theme2_name),
      target_mode: Internal,
    },
  ) catch {
    e => raise OpcFailure(e.to_string())
  }
  self.write_rels_for_part(notes_master_name, master_rels)
  // 4. Add Override content types for both the notes master and the
  //    duplicated theme.
  let ct = self.pkg
    .content_types()
    .with_override(notes_master_name, @oxml.ct_notes_master)
    .with_override(theme2_name, @oxml.ct_theme)
  self.pkg.set_content_types(ct)
  self.pkg.regenerate_content_types_part() catch {
    e => raise OpcFailure(e.to_string())
  }
  // 4. presentation.xml.rels → notesMaster1.xml.
  let pres_name = match self.main_document_part_name() {
    Some(n) => n
    None =>
      raise Malformed(
        "ensure_notes_master: package has no main-document relationship",
      )
  }
  let pres_rels = self.pkg.relationships_for(pres_name) catch {
    e => raise OpcFailure(e.to_string())
  }
  let nm_rid = next_unused_rid(pres_rels)
  let updated_pres_rels = pres_rels.with_relationship({
    id: nm_rid,
    rel_type: @opc.rt_notes_master,
    target: relative_target(pres_name, notes_master_name),
    target_mode: Internal,
  }) catch {
    e => raise OpcFailure(e.to_string())
  }
  self.write_rels_for_part(pres_name, updated_pres_rels)
  // 5. presentation.xml: register the notes-master id list entry.
  let pres = match self.presentation_part() {
    Some(p) => p
    None =>
      raise Malformed(
        "ensure_notes_master: presentation.xml could not be parsed",
      )
  }
  // Notes-master id by convention sits above the slide-id range; use
  // a high but stable value (matches what PowerPoint emits).
  let new_pres : PresentationPart = {
    ..pres
    // The `id` field is unused for `<p:notesMasterId>` (spec defines
    // only `r:id` on this element); we leave it at 0 so round-trip
    // comparisons stay clean.
    ,
    notes_master_id: Some({ id: 0L, r_id: nm_rid, }),
  }
  let new_pres_bytes = new_pres.serialize()
  self.replace_part_bytes(pres_name, new_pres_bytes, @oxml.ct_presentation)
  notes_master_name
}

///|
/// Look up the (first) theme part inside `pkg`. `Presentation::new()`
/// always emits exactly one theme part, so this returns deterministically
/// in practice; defensively returns `/ppt/theme/theme1.xml` when no
/// theme is found at all (which is malformed input).
fn find_theme_part_name(pkg : @opc.Package) -> String {
  for p in pkg.parts() {
    if p.content_type == @oxml.ct_theme {
      return p.name
    }
  }
  "/ppt/theme/theme1.xml"
}

///|
/// The notes master: the slide's picture above the notes, as PowerPoint
/// lays out a notes page, and its 12pt notes text. ECMA-376 §19.3.1.27
/// requires only `<p:cSld>` and `<p:clrMap>`, but a notes page takes its
/// slide image and its notes' place and size from the master's
/// placeholders: without them, printed notes pages and notes exported to
/// PDF are blank in LibreOffice.
///
/// The slide image keeps the slide's shape, so it is sized for the slide
/// size the deck has when its first notes are set.
fn Presentation::notes_master_xml(self : Presentation) -> String {
  let slide = self.slide_size_or_default()
  let part = self.presentation_part() catch { _ => None }
  let notes = match part {
    Some({ notes_sz: Some(size), .. }) => size
    _ => { cx: Emu(6_858_000L), cy: Emu(9_144_000L), }
  }
  let (image, body) = notes_page_boxes(
    slide.cx.0,
    slide.cy.0,
    notes.cx.0,
    notes.cy.0,
  )
  let xfrm = (box : NotesBox) => {
    "<a:xfrm><a:off x=\"\{box.x}\" y=\"\{box.y}\"/><a:ext cx=\"\{box.w}\" cy=\"\{box.h}\"/></a:xfrm>"
  }
  // The notes' size in the body's own list style too: LibreOffice does not
  // read `<p:notesStyle>`.
  let sizes = StringBuilder()
  let levels = StringBuilder()
  for level in 1..<=9 {
    sizes.write_string(
      "<a:lvl\{level}pPr><a:defRPr sz=\"1200\"/></a:lvl\{level}pPr>",
    )
    levels.write_string(
      "<a:lvl\{level}pPr marL=\"\{(level - 1) * 457200}\" algn=\"l\" defTabSz=\"914400\" rtl=\"0\" eaLnBrk=\"1\" latinLnBrk=\"0\" hangingPunct=\"1\">" +
      "<a:defRPr sz=\"1200\" kern=\"1200\"><a:solidFill><a:schemeClr val=\"tx1\"/></a:solidFill>" +
      "<a:latin typeface=\"+mn-lt\"/><a:ea typeface=\"+mn-ea\"/><a:cs typeface=\"+mn-cs\"/></a:defRPr></a:lvl\{level}pPr>",
    )
  }
  "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
  "<p:notesMaster xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\"" +
  " xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"" +
  " xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\">" +
  "<p:cSld>" +
  "<p:bg><p:bgRef idx=\"1001\"><a:schemeClr val=\"bg1\"/></p:bgRef></p:bg>" +
  "<p:spTree>" +
  "<p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>" +
  "<p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/>" +
  "<a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr>" +
  "<p:sp><p:nvSpPr><p:cNvPr id=\"2\" name=\"Slide Image Placeholder 1\"/>" +
  "<p:cNvSpPr><a:spLocks noGrp=\"1\" noRot=\"1\" noChangeAspect=\"1\"/></p:cNvSpPr>" +
  "<p:nvPr><p:ph type=\"sldImg\" idx=\"2\"/></p:nvPr></p:nvSpPr>" +
  "<p:spPr>" +
  xfrm(image) +
  "<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom><a:noFill/>" +
  "<a:ln w=\"12700\"><a:solidFill><a:prstClr val=\"black\"/></a:solidFill></a:ln>" +
  "</p:spPr></p:sp>" +
  "<p:sp><p:nvSpPr><p:cNvPr id=\"3\" name=\"Notes Placeholder 2\"/>" +
  "<p:cNvSpPr><a:spLocks noGrp=\"1\"/></p:cNvSpPr>" +
  "<p:nvPr><p:ph type=\"body\" sz=\"quarter\" idx=\"3\"/></p:nvPr></p:nvSpPr>" +
  "<p:spPr>" +
  xfrm(body) +
  "<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></p:spPr>" +
  "<p:txBody><a:bodyPr vert=\"horz\" lIns=\"91440\" tIns=\"45720\" rIns=\"91440\" bIns=\"45720\" rtlCol=\"0\"/>" +
  "<a:lstStyle>" +
  sizes.to_string() +
  "</a:lstStyle><a:p><a:pPr lvl=\"0\"/><a:r><a:rPr lang=\"en-US\"/><a:t>Click to edit Master text styles</a:t></a:r></a:p></p:txBody>" +
  "</p:sp>" +
  "</p:spTree>" +
  "</p:cSld>" +
  "<p:clrMap bg1=\"lt1\" tx1=\"dk1\" bg2=\"lt2\" tx2=\"dk2\"" +
  " accent1=\"accent1\" accent2=\"accent2\" accent3=\"accent3\" accent4=\"accent4\"" +
  " accent5=\"accent5\" accent6=\"accent6\" hlink=\"hlink\" folHlink=\"folHlink\"/>" +
  "<p:notesStyle>" +
  levels.to_string() +
  "</p:notesStyle>" +
  "</p:notesMaster>"
}

///|
/// A box on a notes page, in EMU.
priv struct NotesBox {
  x : Int64
  y : Int64
  w : Int64
  h : Int64
}

///|
/// The slide image's and the notes' boxes on a notes page of `page_w` by
/// `page_h` for slides of `slide_w` by `slide_h`, as PowerPoint places
/// them: a tenth of the page's width at the sides, the slide image as large
/// as fits in the upper band and centered in it, the notes below. A size
/// that is not positive counts as PowerPoint's default (4:3 slides, a
/// portrait notes page).
///
/// The upper band ends at 72/160 of the page's height and the notes start
/// at 77/160, whatever the page's orientation, so the two never overlap.
/// The arithmetic does not overflow for any `Int64` size.
fn notes_page_boxes(
  slide_w : Int64,
  slide_h : Int64,
  page_w : Int64,
  page_h : Int64,
) -> (NotesBox, NotesBox) {
  let (slide_w, slide_h) = if slide_w > 0L && slide_h > 0L {
    (slide_w, slide_h)
  } else {
    (9_144_000L, 6_858_000L)
  }
  let (page_w, page_h) = if page_w > 0L && page_h > 0L {
    (page_w, page_h)
  } else {
    (6_858_000L, 9_144_000L)
  }
  // `v * n / d` without the overflow of `v * n`, for `n <= d`.
  let part = (v : Int64, n : Int64, d : Int64) => v / d * n + v % d * n / d
  let side = part(page_w, 1L, 10L)
  let top = part(page_h, 3L, 40L)
  let band_w = page_w - 2L * side
  let band_h = part(page_h, 3L, 8L)
  let scale_w = band_w.to_double() / slide_w.to_double()
  let scale_h = band_h.to_double() / slide_h.to_double()
  let scale = if scale_w < scale_h { scale_w } else { scale_h }
  // Truncated, so never larger than the band.
  let image_w = (slide_w.to_double() * scale)
    .to_int64()
    .clamp(min=0L, max=band_w)
  let image_h = (slide_h.to_double() * scale)
    .to_int64()
    .clamp(min=0L, max=band_h)
  let image = {
    x: side + (band_w - image_w) / 2L,
    y: top + (band_h - image_h) / 2L,
    w: image_w,
    h: image_h,
  }
  let body = {
    x: side,
    y: part(page_h, 77L, 160L),
    w: band_w,
    h: part(page_h, 63L, 160L),
  }
  (image, body)
}

// --- helpers ---

///|
/// Construct a `NotesSlide` whose body placeholder carries
/// `paragraphs`. The shape tree matches what PowerPoint emits when you
/// click "Add Notes" on a fresh slide: the slide-image placeholder, then a
/// body-type placeholder at idx 1. Both take their place from the notes
/// master's; a notes page without the slide image prints no picture.
fn build_notes_slide(paragraphs : Array[@slide.Paragraph]) -> @notes.NotesSlide {
  // An empty body still needs one paragraph.
  let paragraphs = if paragraphs.is_empty() {
    [@slide.Paragraph::of_text("")]
  } else {
    paragraphs
  }
  let body : @slide.TextBody = {
    body_properties: Some(@slide.BodyProperties::default()),
    list_style: Some(@slide.ListStyle::empty()),
    paragraphs,
    extension: [],
  }
  let image : @slide.AutoShape = {
    id: 2,
    name: "Slide Image Placeholder 1",
    placeholder: Some({ ph_type: "sldImg", idx: 0, }),
    transform: None,
    geometry: None,
    fill: None,
    stroke: None,
    effects: None,
    text_body: None,
    hyperlink: None,
    extension: [],
  }
  let placeholder_shape : @slide.AutoShape = {
    id: 3,
    name: "Notes Placeholder 2",
    placeholder: Some({ ph_type: "body", idx: 1, }),
    transform: None,
    geometry: None,
    fill: None,
    stroke: None,
    effects: None,
    text_body: Some(body),
    hyperlink: None,
    extension: [],
  }
  {
    name: "",
    shapes: [AutoShape(image), AutoShape(placeholder_shape)],
    clr_map_override: MasterMapping,
    extension: [],
  }
}

///|
/// Allocate the next `/ppt/notesSlides/notesSlideN.xml` part name
/// (shared scanner: `max_part_index`).
fn Presentation::next_notes_part_name(self : Presentation) -> String {
  "/ppt/notesSlides/notesSlide" +
  (self.max_part_index("/ppt/notesSlides/notesSlide") + 1).to_string() +
  ".xml"
}
