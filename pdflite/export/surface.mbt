// Drawing onto a surface (port of krilla's `surface` and `stream`
// modules).
//
// The coordinate system of a surface has its origin in the top-left corner
// with the y-axis pointing down. Every `push_*` must be matched by a `pop`.

///|
priv enum PushInstruction {
  PushTransform
  PushOpacity(Double)
  PushClipPath
  PushBlendMode
  PushMask(Mask)
  PushIsolated
}

///|
/// The content of a surface: identifies how the finished stream is used.
priv enum SurfaceKind {
  /// The surface of a page (with its tagging state).
  PageSurface(Page)
  /// A sub-surface whose stream is returned by `finish_stream`.
  StreamSurface
}

///|
/// A drawing surface.
struct Surface {
  sc : SerializeContext
  mut fill : Fill?
  mut stroke : Stroke?
  root_builder : ContentBuilder
  sub_builders : Array[ContentBuilder]
  push_instructions : Array[PushInstruction]
  /// The next marked content ID, if tagging is enabled.
  mut mcid : Int32?
  kind : SurfaceKind
}

///|
fn Surface::get_mut(self : Surface) -> ContentBuilder {
  if self.sub_builders.is_empty() {
    self.root_builder
  } else {
    self.sub_builders[self.sub_builders.length() - 1]
  }
}

///|
/// Create a sub-surface for drawing a stream (for tiling patterns and
/// masks); finish it with `finish_stream`.
pub fn Surface::stream_surface(self : Surface) -> Surface {
  {
    sc: self.sc,
    fill: None,
    stroke: None,
    root_builder: ContentBuilder::new(Transform::identity(), true),
    sub_builders: [],
    push_instructions: [],
    mcid: None,
    kind: StreamSurface,
  }
}

///|
/// Finish a stream sub-surface.
pub fn Surface::finish_stream(self : Surface) -> Stream {
  if !self.sub_builders.is_empty() || !self.push_instructions.is_empty() {
    abort("unbalanced push/pop on stream surface")
  }
  self.root_builder.finish()
}

///|
pub fn Surface::set_fill(self : Surface, fill : Fill?) -> Unit {
  self.fill = fill
}

///|
pub fn Surface::set_stroke(self : Surface, stroke : Stroke?) -> Unit {
  self.stroke = stroke
}

///|
fn Surface::has_complex_fill_or_stroke(self : Surface) -> Bool {
  let complex_stroke = match self.stroke {
    Some(s) => s.opacity != 1.0 || paint_has_translucent_stops(s.paint)
    None => false
  }
  let complex_fill = match self.fill {
    Some(f) => paint_has_translucent_stops(f.paint)
    None => false
  }
  complex_fill || complex_stroke
}

///|
/// Draw a path with the current fill and/or stroke (black fill if neither
/// is set).
pub fn Surface::draw_path(self : Surface, path : Path) -> Unit {
  if self.fill is Some(_) || self.stroke is Some(_) {
    if self.has_complex_fill_or_stroke() {
      self.get_mut().draw_path(self.sc, path, self.fill, None)
      self.get_mut().draw_path(self.sc, path, None, self.stroke)
    } else {
      self.get_mut().draw_path(self.sc, path, self.fill, self.stroke)
    }
  } else {
    self.get_mut().draw_path(self.sc, path, Some(Fill::default()), None)
  }
}

///|
/// Start a tagged content section and return its identifier.
pub fn Surface::start_tagged(self : Surface, tag : ContentTag) -> Identifier {
  guard self.kind is PageSurface(page) && self.mcid is Some(mcid) else {
    return Dummy
  }
  let sc = self.sc
  match tag {
    Artifact(artifact) => {
      if (artifact.kind == Header || artifact.kind == Footer) &&
        sc.settings.pdf_version() <
        HeaderFooterArtifactSubtypes.minimum_pdf_version() {
        sc.register_validation_error(
          RequiresNewerPdfVersion(HeaderFooterArtifactSubtypes, sc.location),
        )
      }
      if artifact.requires_properties(sc.settings.pdf_version()) {
        self.get_mut().start_marked_content_with_properties(sc, None, tag)
      } else {
        self.get_mut().start_marked_content(tag.name())
      }
      Dummy
    }
    _ =>
      if self.sub_builders.is_empty() {
        self.get_mut().start_marked_content_with_properties(sc, Some(mcid), tag)
        self.mcid = Some(mcid + 1)
        PageContent(page.page_index, mcid)
      } else {
        // Inside a layer, the content ends up in a form XObject: its marked
        // content IDs are counted per stream, and the structure tree refers
        // to them with the stream (krilla writes page MCIDs here, which
        // don't exist in the page's content stream).
        let builder = self.get_mut()
        let stream_id = match builder.tag_stream {
          Some(id) => id
          None => {
            let id = sc.num_tag_streams
            sc.num_tag_streams += 1
            builder.tag_stream = Some(id)
            id
          }
        }
        let stream_mcid = builder.tag_mcids
        builder.tag_mcids += 1
        builder.start_marked_content_with_properties(sc, Some(stream_mcid), tag)
        StreamContent(page.page_index, stream_id, stream_mcid)
      }
  }
}

///|
/// End the current tagged section.
pub fn Surface::end_tagged(self : Surface) -> Unit {
  if self.mcid is Some(_) {
    self.get_mut().end_marked_content()
  }
}

///|
/// The context color of color glyphs: the rgb fill, else the rgb stroke,
/// else black (`0xRRGGBB`).
fn Surface::context_color(self : Surface) -> Int32 {
  // (The paints are matched in place of `Paint::as_rgb`, which makes a
  // tuple: this is asked for every run of text.)
  if self.fill is Some({ paint: Color(Regular(Rgb(r, g, b))), .. }) {
    return (r << 16) | (g << 8) | b
  }
  if self.stroke is Some({ paint: Color(Regular(Rgb(r, g, b))), .. }) {
    return (r << 16) | (g << 8) | b
  }
  0
}

///|
/// Draw a sequence of glyphs with the current fill and/or stroke.
pub fn Surface::draw_glyphs(
  self : Surface,
  start : Point,
  glyphs : ArrayView[Glyph],
  font : Font,
  text : String,
  font_size : Double,
) -> Unit {
  let sc = self.sc
  let ctx = self.context_color()
  let fill = self.fill
  let stroke = self.stroke
  // (No closure for the call that the cases share: this is called for
  // every run of text.)
  if fill is Some(_) && stroke is Some(_) {
    if self.has_complex_fill_or_stroke() {
      // Fill as text and stroke separately (krilla outlines the glyphs;
      // here the stroke is drawn as stroked text).
      self
      .get_mut()
      .draw_glyphs(sc, start, fill, None, ctx, glyphs, font, text, font_size)
      self
      .get_mut()
      .draw_glyphs(sc, start, None, stroke, ctx, glyphs, font, text, font_size)
    } else {
      self
      .get_mut()
      .draw_glyphs(sc, start, fill, stroke, ctx, glyphs, font, text, font_size)
    }
  } else if fill is None && stroke is None {
    self
    .get_mut()
    .draw_glyphs(
      sc,
      start,
      Some(Fill::default()),
      None,
      ctx,
      glyphs,
      font,
      text,
      font_size,
    )
  } else {
    // A fill alone or a stroke alone.
    self
    .get_mut()
    .draw_glyphs(sc, start, fill, stroke, ctx, glyphs, font, text, font_size)
  }
}

///|
/// Set the location assumed for subsequent operations.
pub fn Surface::set_location(self : Surface, location : Location) -> Unit {
  self.sc.set_location(location)
}

///|
pub fn Surface::reset_location(self : Surface) -> Unit {
  self.sc.reset_location()
}

///|
/// The current transformation matrix.
pub fn Surface::ctm(self : Surface) -> Transform {
  self.get_mut().cur_transform()
}

///|
/// Concatenate a transform to the current transformation matrix.
pub fn Surface::push_transform(self : Surface, transform : Transform) -> Unit {
  self.push_instructions.push(PushTransform)
  self.get_mut().save_graphics_state()
  self.get_mut().concat_transform(transform)
}

///|
/// Push a blend mode (a PDF blend mode name).
pub fn Surface::push_blend_mode(self : Surface, mode : String) -> Unit {
  self.push_instructions.push(PushBlendMode)
  self.get_mut().save_graphics_state()
  self.get_mut().set_blend_mode(mode)
}

///|
/// Push a clip path.
pub fn Surface::push_clip_path(
  self : Surface,
  path : Path,
  rule : FillRule,
) -> Unit {
  self.push_instructions.push(PushClipPath)
  self.get_mut().push_clip_path(path, rule)
}

///|
/// Push a mask.
pub fn Surface::push_mask(
  self : Surface,
  stream : Stream,
  luminosity : Bool,
) -> Unit {
  self.push_instructions.push(
    PushMask({ stream, luminosity, custom_bbox: None, }),
  )
  self.sub_builders.push(ContentBuilder::new(Transform::identity(), true))
}

///|
/// Push an opacity.
pub fn Surface::push_opacity(self : Surface, opacity : Double) -> Unit {
  self.push_instructions.push(PushOpacity(opacity))
  if opacity != 1.0 {
    self.sub_builders.push(ContentBuilder::new(Transform::identity(), true))
  }
}

///|
/// Push an isolated layer.
pub fn Surface::push_isolated(self : Surface) -> Unit {
  self.push_instructions.push(PushIsolated)
  self.sub_builders.push(ContentBuilder::new(Transform::identity(), true))
}

///|
/// Pop the last `push` instruction.
pub fn Surface::pop(self : Surface) -> Unit {
  guard self.push_instructions.pop() is Some(instr) else {
    abort("pop without push")
  }
  match instr {
    PushTransform | PushBlendMode => self.get_mut().restore_graphics_state()
    PushOpacity(o) =>
      if o != 1.0 {
        let stream = self.sub_builders.pop().unwrap().finish()
        self.get_mut().draw_opacified(self.sc, o, stream)
      }
    PushClipPath => self.get_mut().pop_clip_path()
    PushMask(mask) => {
      let stream = self.sub_builders.pop().unwrap().finish()
      self.get_mut().draw_masked(self.sc, mask, stream)
    }
    PushIsolated => {
      let stream = self.sub_builders.pop().unwrap().finish()
      self.get_mut().draw_isolated(self.sc, stream)
    }
  }
}

///|
/// An embedder of external objects, e.g. the pages of a PDF file (krilla's
/// `pdf` module, where hayro-write extracts them).
///
/// Contract:
/// - `key` identifies the XObject within the document: the first draw with
///   a key calls `write` once, later draws (on any page) reuse the object
///   written then, so equal keys must denote equal objects.
/// - `write(root, new_ref, put)` must write a form XObject with the
///   reference `root` and all objects it depends on, allocating further
///   references with `new_ref` and writing them with `put`. A `/Length`
///   in stream dictionaries is replaced by the actual length.
/// - The form is drawn with the current transformation matrix of the
///   surface (y-down, origin at the top-left corner): to draw a page of a
///   PDF (y-up), push a flipping transform, or give the form a `/Matrix`.
///   `bbox` is the area the form draws in the surface's current user space
///   (i.e. after the form's `/Matrix`); it extends the bounding boxes of
///   enclosing layers and patterns.
/// - Neither the PDF version nor the validators are checked against the
///   imported content (krilla rejects embedded PDFs with a newer version;
///   callers have to check this themselves).
pub(all) struct ExternalXObject {
  /// Identifies the XObject; XObjects with the same key are written once.
  key : String
  /// The bounding box of the XObject in the current user space.
  bbox : Rect
  write : (Int32, () -> Int32, (Int32, Indirect) -> Unit) -> Unit
}

///|
/// Draw an external XObject by reference (krilla's `draw_pdf_page` minus
/// the transforms). The first use of each XObject registers a
/// `ValidationError::EmbeddedPDF` at the current location.
pub fn Surface::draw_external_xobject(
  self : Surface,
  xobject : ExternalXObject,
) -> Unit {
  let sc = self.sc
  let r = sc.cached("external-xobject:" + xobject.key, r => {
    sc.register_validation_error(EmbeddedPDF(sc.location))
    (xobject.write)(r, () => sc.new_ref(), (id, obj) => sc.objects[id] = obj)
  })
  self.get_mut().draw_xobject_by_reference(sc, xobject.bbox, r)
}

///|
/// The reference of the page tree (the parent of all pages). External
/// objects that contain page objects (e.g. hayro-write extracting a page
/// with its annotations) use it as their `/Parent`.
pub fn Surface::page_tree_ref(self : Surface) -> Int32 {
  self.sc.page_tree_ref
}

///|
/// Draw a raster image scaled to the given size.
pub fn Surface::draw_image(self : Surface, image : Image, size : Size) -> Unit {
  self.get_mut().draw_image(self.sc, image, size)
}

///|
/// Draw a stream (e.g. a pattern tile or an imported form) as a form
/// XObject.
pub fn Surface::draw_stream(self : Surface, stream : Stream) -> Unit {
  self
  .get_mut()
  .draw_xobject(
    self.sc,
    XObject::new(stream, false, false, None),
    ExtGState::new(),
  )
}
