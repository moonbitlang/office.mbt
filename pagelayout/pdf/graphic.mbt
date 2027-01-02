///|
// Vector graphics (`GraphicItem`) to content operators.
//
// A graphic's space is the page's y-down space translated to the item, so
// one `cm` that flips y maps it onto PDF's user space; after that, path
// coordinates and the graphic's own transformations are written as they
// are. Text and images, which PDF draws upright in a y-up space, are drawn
// inside a second flip of their own.
//
// Transparency becomes `/ExtGState` resources (one per distinct pair of
// alphas in the document), gradients shading patterns. A pattern's matrix
// maps pattern space to the page's default space rather than to the
// current one, so the emitter tracks the current transformation and bakes
// it into the pattern. When opacity varies, a matching grayscale shading
// becomes the path's soft mask.
//
// Numbers in a graphic's content are written exactly (`exact_real`), not
// rounded as pdflite writes reals (to six decimals below 0.0001, else to
// twelve significant digits): a graphic's own transformations can scale
// them by any factor. So are a pattern's matrix and its shading's
// coordinates (`PdfExactReal`): a shading's geometry is canonical (a
// linear one runs from (0, 0) to (1, 0)), the pattern matrix carrying it
// to the gradient's place on the page at whatever size it has there
// (within the range `PageModel::validate` accepts). So are the stitching
// bounds, whose distinct offsets stay distinct as written. Colours, from
// bytes, keep pdflite's precision.

///|
/// The paint and stroke parameters in effect, so each is written only
/// when it changes.
priv struct PaintState {
  mut fill : String?
  mut stroke : String?
  mut width : @pagelayout.StrokeWidth?
  mut cap : @pagelayout.LineCap?
  mut join : @pagelayout.LineJoin?
  mut miter : Double?
  mut dash : (Array[Double], Double)?
  mut alpha : (Double, Double)
  mut ctm : @pagelayout.Matrix
}

///|
fn PaintState::copy(self : PaintState) -> PaintState {
  { ..self, }
}

///|
/// Share alpha states, shadings and tile images across the document.
/// A pattern pairs a shading or image with its placement matrix.
priv struct GraphicResources {
  document : @pdflite.PdfDocument
  gstates : Map[String, Int32]
  shadings : Map[String, Int32]
  patterns : Map[String, Int32]
  tiles : Map[String, Int32]
}

///|
fn GraphicResources::new(document : @pdflite.PdfDocument) -> GraphicResources {
  {
    document,
    gstates: Map([]),
    shadings: Map([]),
    patterns: Map([]),
    tiles: Map([]),
  }
}

///|
/// The resources one page draws with, beyond fonts and images, in the
/// order of first use.
priv struct PageGraphics {
  gstates : Map[Int32, Unit]
  patterns : Map[Int32, Unit]
}

///|
fn PageGraphics::new() -> PageGraphics {
  { gstates: Map([]), patterns: Map([]), }
}

///|
fn gstate_resource_name(number : Int32) -> @core.PdfName {
  name("/GS" + number.to_string())
}

///|
fn pattern_resource_name(number : Int32) -> @core.PdfName {
  name("/P" + number.to_string())
}

///|
/// The `/ExtGState` object setting these alphas, shared by value.
fn GraphicResources::gstate(
  self : GraphicResources,
  fill : Double,
  stroke : Double,
) -> Int32 {
  let key = "\{fill}|\{stroke}"
  match self.gstates.get(key) {
    Some(number) => number
    None => {
      let number = self.document.add_object(
        PdfDictionary([
          (name("/Type"), PdfNameObject(name("/ExtGState"))),
          (name("/ca"), PdfReal(fill)),
          (name("/CA"), PdfReal(stroke)),
        ]),
      )
      self.gstates[key] = number
      number
    }
  }
}

///|
fn colour_array(c : @pagelayout.Color) -> @syntax.PdfObject {
  let (r, g, b) = colour_of(c)
  PdfArray([PdfReal(r), PdfReal(g), PdfReal(b)])
}

///|
/// The interpolations of a gradient, by stop index, shared by the colour
/// and opacity shadings. Interpolate from stop `.1` to stop `.2` over the
/// offsets from `.0` to the next one's `.0` (or 1). Stops at the same
/// offset make no interpolation of their own, only a sharp change from
/// the one before them to the one after; at offset 0 that leaves the last
/// of them to start from, and at offset 1 the first to end at (see
/// `@pagelayout.Gradient`). PDF's stitching function needs exactly this:
/// its bounds, the starts after the first, must strictly increase (PDF
/// 32000-1, 7.10.4). They are written exactly (`PdfExactReal`), as the
/// shortest decimals that read back as themselves, so offsets however
/// near stay distinct, and increasing, as written.
fn gradient_pieces(
  stops : Array[@pagelayout.GradientStop],
) -> Array[(Double, Int32, Int32)] {
  let pieces : Array[(Double, Int32, Int32)] = []
  for i in 1..<stops.length() {
    if stops[i].offset > stops[i - 1].offset {
      pieces.push((stops[i - 1].offset, i - 1, i))
    }
  }
  // stops that do not span an interval (see `PageModel::validate`): the
  // last colour throughout
  if pieces.is_empty() && !stops.is_empty() {
    let last = stops.length() - 1
    pieces.push((0.0, last, last))
  }
  pieces
}

///|
/// A gradient's shape in a space of its own where its geometry is simple,
/// and the transformation from there to gradient space: a linear gradient
/// runs from (0, 0) to (1, 0), the unit square turned and scaled onto its
/// line; a radial one is centred on its end circle and scaled by its
/// extent (see `radial_extent`), so that the larger of its circles and
/// their separation is of size 1. The shading type and coordinates follow
/// the transformation.
///
/// The gradient's own size goes into the pattern matrix, where it meets
/// the transformations that scale it to the page, so the matrix gives its
/// size there, as `PageModel::validate` measures it. (Scaled by the end
/// radius alone, a gradient from a 30-point circle to a 1e-7-point one
/// had a matrix a ten-millionth of a point in scale, which Cairo does not
/// paint.) The shape has extent (a gradient without is painted as its
/// colour; see `set_paint`).
fn canonical_shape(
  shape : @pagelayout.GradientShape,
) -> (Int32, Array[Double], @pagelayout.Matrix) {
  match shape {
    Linear(x1~, y1~, x2~, y2~) => {
      let dx = x2 - x1
      let dy = y2 - y1
      (2, [0, 0, 1, 0], { a: dx, b: dy, c: -dy, d: dx, e: x1, f: y1, })
    }
    Radial(x1~, y1~, r1~, x2~, y2~, r2~) => {
      let s = radial_extent(x1~, y1~, r1~, x2~, y2~, r2~)
      (
        3,
        [(x1 - x2) / s, (y1 - y2) / s, r1 / s, 0, 0, r2 / s],
        { a: s, b: 0, c: 0, d: s, e: x2, f: y2, },
      )
    }
  }
}

///|
/// The size of a radial gradient in gradient space: the largest of its
/// radii and of its centres' separation along either axis (as
/// `PageModel::validate` measures it).
fn radial_extent(
  x1~ : Double,
  y1~ : Double,
  r1~ : Double,
  x2~ : Double,
  y2~ : Double,
  r2~ : Double,
) -> Double {
  [r1, r2, (x1 - x2).abs(), (y1 - y2).abs()].fold(init=0.0, (m, v) => {
    if v > m {
      v
    } else {
      m
    }
  })
}

///|
/// The shading of a gradient in its canonical space (see
/// `canonical_shape`): axial or radial, with an exponential interpolation
/// function per interval between stops (stitched together when there is
/// more than one), extended past both ends. Shared by shape and stops.
fn GraphicResources::shading(
  self : GraphicResources,
  gradient : @pagelayout.Gradient,
  shading_type : Int32,
  coords : Array[Double],
  alphas? : Array[Double],
) -> Int32 {
  let sb = StringBuilder()
  sb.write_string("\{shading_type}")
  for x in coords {
    sb.write_string(" \{x}")
  }
  for i, stop in gradient.stops {
    match alphas {
      None => sb.write_string(" \{stop.offset}\{stop.color.to_hex()}")
      Some(a) => sb.write_string(" \{stop.offset}:\{a[i]}")
    }
  }
  let key = sb.to_string()
  match self.shadings.get(key) {
    Some(number) => return number
    None => ()
  }
  fn sample(i : Int32) -> @syntax.PdfObject {
    match alphas {
      Some(a) => PdfArray([PdfReal(a[i])])
      None => colour_array(gradient.stops[i].color)
    }
  }
  let intervals = gradient_pieces(gradient.stops)
  let pieces : Array[@syntax.PdfObject] = []
  for piece in intervals {
    let (_, from, to) = piece
    pieces.push(
      PdfDictionary([
        (name("/FunctionType"), PdfInteger(2)),
        (name("/Domain"), PdfArray([PdfReal(0.0), PdfReal(1.0)])),
        (name("/C0"), sample(from)),
        (name("/C1"), sample(to)),
        (name("/N"), PdfReal(1.0)),
      ]),
    )
  }
  let function : @syntax.PdfObject = if pieces.length() == 1 {
    pieces[0]
  } else {
    let bounds : Array[@syntax.PdfObject] = []
    let encode : Array[@syntax.PdfObject] = []
    for i in 1..<intervals.length() {
      bounds.push(PdfExactReal(intervals[i].0))
    }
    for _ in pieces {
      encode.push(PdfReal(0.0))
      encode.push(PdfReal(1.0))
    }
    PdfDictionary([
      (name("/FunctionType"), PdfInteger(3)),
      (name("/Domain"), PdfArray([PdfReal(0.0), PdfReal(1.0)])),
      (name("/Functions"), PdfArray(pieces)),
      (name("/Bounds"), PdfArray(bounds)),
      (name("/Encode"), PdfArray(encode)),
    ])
  }
  let number = self.document.add_object(
    PdfDictionary([
      (name("/ShadingType"), PdfInteger(shading_type)),
      (
        name("/ColorSpace"),
        PdfNameObject(
          name(if alphas is Some(_) { "/DeviceGray" } else { "/DeviceRGB" }),
        ),
      ),
      (name("/Coords"), PdfArray(coords.map(x => PdfExactReal(x)))),
      (name("/Function"), function),
      (name("/Extend"), PdfArray([PdfBoolean(true), PdfBoolean(true)])),
    ]),
  )
  self.shadings[key] = number
  number
}

///|
/// A shading pattern painting `gradient` where the current transformation
/// is `ctm` (from the gradient's user space to the page's default space),
/// one per shading and effective matrix: the matrix maps the shading's
/// canonical space through gradient space to the page. Its numbers are
/// written exactly (`PdfExactReal`): they carry the gradient's own size,
/// which may be anything within the range `PageModel::validate` accepts.
fn GraphicResources::pattern(
  self : GraphicResources,
  gradient : @pagelayout.Gradient,
  ctm : @pagelayout.Matrix,
) -> Int32 {
  let (shading_type, coords, canonical) = canonical_shape(gradient.shape)
  let shading = self.shading(gradient, shading_type, coords)
  let m = ctm.after(gradient.transform).after(canonical)
  let key = "\{shading} \{m.a} \{m.b} \{m.c} \{m.d} \{m.e} \{m.f}"
  match self.patterns.get(key) {
    Some(number) => return number
    None => ()
  }
  let number = self.document.add_object(
    PdfDictionary([
      (name("/Type"), PdfNameObject(name("/Pattern"))),
      (name("/PatternType"), PdfInteger(2)),
      (name("/Shading"), PdfIndirect(shading)),
      (
        name("/Matrix"),
        PdfArray([
          PdfExactReal(m.a),
          PdfExactReal(m.b),
          PdfExactReal(m.c),
          PdfExactReal(m.d),
          PdfExactReal(m.e),
          PdfExactReal(m.f),
        ]),
      ),
    ]),
  )
  self.patterns[key] = number
  number
}

///|
/// `v` written exactly as a PDF real, as pdflite writes `PdfExactReal`
/// (`@pdflite.pdf_write_exact_real`): the shortest decimal that reads back
/// as `v`, spelt out without an exponent, which PDF's number syntax does
/// not have (PDF 32000-1, 7.3.3), and with a decimal point when integral
/// beyond what a PDF integer surely holds (Annex C). `v` is finite and
/// within PDF's portable range (see `PageModel::validate`).
fn exact_real(v : Double) -> String {
  let bytes = @pdflite.pdf_write_exact_real(v) catch { _ => return "0" }
  let sb = StringBuilder()
  for byte in bytes {
    sb.write_char(byte.to_char())
  }
  sb.to_string()
}

///|
/// `op` with its numbers written exactly (see `exact_real`), for the
/// operators a graphic's content uses that take numbers of any size:
/// coordinates, transformations, stroke parameters, text positions and
/// sizes. Colours and alphas, which lie in 0..=1 and come from bytes,
/// and text strings are left to pdflite.
fn exact_op(op : @content.PdfContentOp) -> @content.PdfContentOp {
  let (numbers, operator) : (Array[Double], String) = match op {
    Op_cm(m) => ([m.a, m.b, m.c, m.d, m.e, m.f], "cm")
    Op_Tm(m) => ([m.a, m.b, m.c, m.d, m.e, m.f], "Tm")
    Op_m(x, y) => ([x, y], "m")
    Op_l(x, y) => ([x, y], "l")
    Op_c(x1, y1, x2, y2, x, y) => ([x1, y1, x2, y2, x, y], "c")
    Op_re(x, y, w, h) => ([x, y, w, h], "re")
    Op_w(width) => ([width], "w")
    Op_M(limit) => ([limit], "M")
    Op_Td(x, y) => ([x, y], "Td")
    Op_d(dash, phase) => {
      let text = "[\{dash.map(exact_real).join(" ")}] \{exact_real(phase)} d"
      return Op_Unknown(@utf8.encode(text))
    }
    Op_Tf(font, size) => {
      let sb = StringBuilder()
      for byte in @pdflite.pdf_write_name(font) {
        sb.write_char(byte.to_char())
      }
      sb.write_string(" \{exact_real(size)} Tf")
      return Op_Unknown(@utf8.encode(sb.to_string()))
    }
    _ => return op
  }
  Op_Unknown(@utf8.encode("\{numbers.map(exact_real).join(" ")} \{operator}"))
}

///|
fn cm_op(m : @pagelayout.Matrix) -> @content.PdfContentOp {
  Op_cm({ a: m.a, b: m.b, c: m.c, d: m.d, e: m.e, f: m.f, })
}

///|
fn emit_segments(
  ops : Array[@content.PdfContentOp],
  segments : Array[@pagelayout.PathSegment],
) -> Unit {
  for segment in segments {
    match segment {
      MoveTo(x, y) => ops.push(Op_m(x, y))
      LineTo(x, y) => ops.push(Op_l(x, y))
      CurveTo(x1, y1, x2, y2, x, y) => ops.push(Op_c(x1, y1, x2, y2, x, y))
      // drawn from its bottom-left corner in the page's y-up terms, as
      // PDF's `re` with a positive height would be
      Rectangle(x, y, w, h) => ops.push(Op_re(x, y + h, w, -h))
      Close => ops.push(Op_h)
    }
  }
}

///|
/// Set the fill (or stroke) paint, when it differs from the current one.
/// A gradient without extent is its colour (see
/// `@pagelayout.Gradient::degenerate_color`).
fn set_paint(
  ops : Array[@content.PdfContentOp],
  state : PaintState,
  paint : @pagelayout.Paint,
  stroke~ : Bool,
  resources : GraphicResources,
  page : PageGraphics,
) -> Unit {
  let paint : @pagelayout.Paint = match paint {
    GradientPaint(g) | GradientWithAlpha(g, _) if g.degenerate_color()
      is Some(colour) => Solid(colour)
    paint => paint
  }
  match paint {
    Solid(colour) => {
      let key = colour.to_hex()
      let current = if stroke { state.stroke } else { state.fill }
      if current == Some(key) {
        return
      }
      let (r, g, b) = colour_of(colour)
      if stroke {
        ops.push(Op_RG(r, g, b))
        state.stroke = Some(key)
      } else {
        ops.push(Op_rg(r, g, b))
        state.fill = Some(key)
      }
    }
    GradientPaint(gradient) | GradientWithAlpha(gradient, _) => {
      let number = resources.pattern(gradient, state.ctm)
      page.patterns[number] = ()
      // a pattern's key cannot be a colour's, which starts with `#`
      let key = "/P\{number}"
      let current = if stroke { state.stroke } else { state.fill }
      if current == Some(key) {
        return
      }
      if stroke {
        ops.push(Op_CS(name("/Pattern")))
        ops.push(Op_SCNName(pattern_resource_name(number), []))
        state.stroke = Some(key)
      } else {
        ops.push(Op_cs(name("/Pattern")))
        ops.push(Op_scnName(pattern_resource_name(number), []))
        state.fill = Some(key)
      }
    }
  }
}

///|
/// The stroke parameters of `style`, those `state` does not already have
/// (all of them for a state that knows nothing). A hairline is PDF's line
/// width 0.
fn set_stroke_style(
  ops : Array[@content.PdfContentOp],
  state : PaintState,
  style : @pagelayout.StrokeStyle,
) -> Unit {
  if state.width != Some(style.width) {
    ops.push(
      Op_w(
        match style.width {
          Width(width) => width
          Hairline => 0.0
        },
      ),
    )
    state.width = Some(style.width)
  }
  if state.cap != Some(style.cap) {
    ops.push(
      Op_J(
        match style.cap {
          ButtCap => 0
          RoundCap => 1
          SquareCap => 2
        },
      ),
    )
    state.cap = Some(style.cap)
  }
  if state.join != Some(style.join) {
    ops.push(
      Op_j(
        match style.join {
          MiterJoin => 0
          RoundJoin => 1
          BevelJoin => 2
        },
      ),
    )
    state.join = Some(style.join)
  }
  if state.miter != Some(style.miter_limit) {
    ops.push(Op_M(style.miter_limit))
    state.miter = Some(style.miter_limit)
  }
  let dash = (style.dash, style.dash_phase)
  if state.dash != Some(dash) {
    ops.push(Op_d(style.dash, style.dash_phase))
    state.dash = Some(dash)
  }
}

///|
/// Whether a path is painted with a pattern (a gradient with extent).
fn uses_pattern(path : @pagelayout.PathItem) -> Bool {
  [path.fill, path.stroke]
  .iter()
  .any(paint => {
    paint is Some(GradientPaint(g) | GradientWithAlpha(g, _)) &&
    g.degenerate_color() is None
  })
}

///|
/// For a transformation that shrinks areas below 1e-4 (but not to
/// nothing), the power of two `s` whose square is at most its determinant
/// and more than a quarter of it: scaling it up by `1 / s` brings its
/// determinant to between 1 and 4.
fn shrink(m : @pagelayout.Matrix) -> Double? {
  let det = (m.a * m.d - m.b * m.c).abs()
  guard det > 0.0 && det < 1.0e-4 else { return None }
  let mut s = 1.0
  while s * s > det {
    s = s * 0.5
  }
  Some(s)
}

///|
/// A path's numbers, and its stroke's, multiplied by `s`.
fn scaled_path(path : @pagelayout.PathItem, s : Double) -> @pagelayout.PathItem {
  let segments = path.segments.map(fn(segment) -> @pagelayout.PathSegment {
    match segment {
      MoveTo(x, y) => MoveTo(x * s, y * s)
      LineTo(x, y) => LineTo(x * s, y * s)
      CurveTo(x1, y1, x2, y2, x, y) =>
        CurveTo(x1 * s, y1 * s, x2 * s, y2 * s, x * s, y * s)
      Rectangle(x, y, w, h) => Rectangle(x * s, y * s, w * s, h * s)
      Close => Close
    }
  })
  let style = path.stroke_style
  {
    ..path,
    segments,
    stroke_style: {
      ..style,
      width: match style.width {
        Width(w) => Width(w * s)
        Hairline => Hairline
      },
      dash: style.dash.map(d => d * s),
      dash_phase: style.dash_phase * s,
    },
  }
}

///|
/// A state that knows nothing of the paint and stroke parameters in effect,
/// where the transformation is `ctm`.
fn PaintState::unknown(ctm : @pagelayout.Matrix) -> PaintState {
  {
    fill: None,
    stroke: None,
    width: None,
    cap: None,
    join: None,
    miter: None,
    dash: None,
    alpha: (1.0, 1.0),
    ctm,
  }
}

///|
/// A PDF soft mask applies to both painting operations. Give a masked fill
/// and a stroke separate operators, each in its own graphics state.
fn emit_path(
  ops : Array[@content.PdfContentOp],
  path : @pagelayout.PathItem,
  state : PaintState,
  resources : GraphicResources,
  page : PageGraphics,
  model_page : @pagelayout.Page,
) -> Unit {
  let mask = match (path.fill, path.stroke) {
    (Some(GradientWithAlpha(_, _)), Some(_))
    | (Some(_), Some(GradientWithAlpha(_, _))) => {
      emit_path(
        ops,
        { ..path, stroke: None, },
        state,
        resources,
        page,
        model_page,
      )
      emit_path(
        ops,
        { ..path, fill: None, },
        state,
        resources,
        page,
        model_page,
      )
      return
    }
    (Some(GradientWithAlpha(g, alphas)), None) =>
      resources.gradient_mask(g, alphas, state.ctm, state.alpha.0, model_page)
    (None, Some(GradientWithAlpha(g, alphas))) =>
      resources.gradient_mask(g, alphas, state.ctm, state.alpha.1, model_page)
    _ => None
  }
  // Poppler rejects patterns under a transformation with a determinant
  // below 1e-6. Scale the transformation and path inversely by a power of
  // two. Both shadings still use the original space in state.ctm.
  let shrunk = if uses_pattern(path) { shrink(state.ctm) } else { None }
  let scoped = mask is Some(_) || shrunk is Some(_)
  let state = if scoped {
    ops.push(Op_q)
    state.copy()
  } else {
    state
  }
  if mask is Some(number) {
    page.gstates[number] = ()
    ops.push(Op_gs(gstate_resource_name(number)))
  }
  let path = match shrunk {
    Some(s) => {
      ops.push(cm_op({ a: 1.0 / s, b: 0, c: 0, d: 1.0 / s, e: 0, f: 0, }))
      scaled_path(path, s)
    }
    None => path
  }
  let fill = path.fill
  let stroke = path.stroke
  match fill {
    Some(paint) => set_paint(ops, state, paint, stroke=false, resources, page)
    None => ()
  }
  match stroke {
    Some(paint) => {
      set_paint(ops, state, paint, stroke=true, resources, page)
      set_stroke_style(ops, state, path.stroke_style)
    }
    None => ()
  }
  emit_segments(ops, path.segments)
  let even_odd = path.fill_rule is EvenOdd
  ops.push(
    match (fill, stroke) {
      (Some(_), Some(_)) => if even_odd { Op_Bstar } else { Op_B }
      (Some(_), None) => if even_odd { Op_fstar } else { Op_f }
      (None, Some(_)) => Op_S
      (None, None) => Op_n
    },
  )
  if scoped {
    ops.push(Op_Q)
  }
}

///|
/// Sample a soft edge at one third of the effect radius. The Gaussian
/// falloff has sigma = radius/10. The cumulative values are the normal
/// CDF at half-sigma intervals from -3 to +3, closed at full coverage.
/// Work from the outside in, solving source-over for each stroke so the
/// total opacity never exceeds the author's value.
fn glow_strokes(radius : Double, opacity : Double) -> Array[(Double, Double)] {
  let strokes = []
  if opacity == 0 {
    return strokes
  }
  let mut previous = 0.0
  for
    i, coverage in [
      0.00135, 0.00621, 0.02275, 0.06681, 0.15866, 0.30854, 0.5, 0.69146, 0.84134,
      0.93319, 0.97725, 0.99379, 1.0,
    ] {
    // A centred stroke extends half its width beyond the glyph outline.
    let width = radius * (2.0 / 3 + (6.5 - i.to_double()) / 10)
    let target = opacity * coverage
    strokes.push((width, (target - previous) / (1 - previous)))
    previous = target
  }
  strokes
}

///|
/// Draw a graphic whose space's origin is at `(x_pt, y_pt)` on the page.
/// Glyph runs go through `text`, which draws a run in PDF's y-up terms on a
/// page of height 0 and records the font it used. Images go through
/// `image` likewise.
fn emit_graphic(
  ops : Array[@content.PdfContentOp],
  graphic : @pagelayout.GraphicItem,
  model_page : @pagelayout.Page,
  resources : GraphicResources,
  page : PageGraphics,
  text~ : (@pagelayout.GlyphRun) -> Unit,
  image~ : (@pagelayout.ImageItem) -> Unit,
) -> Unit {
  let origin = @pagelayout.Matrix::{
    a: 1,
    b: 0,
    c: 0,
    d: -1,
    e: graphic.x_pt,
    f: model_page.height_pt - graphic.y_pt,
  }
  // the flip back to y-up that text and images are drawn in
  let upright = @pagelayout.Matrix::{ a: 1, b: 0, c: 0, d: -1, e: 0, f: 0, }
  let start = ops.length()
  ops.push(Op_q)
  ops.push(cm_op(origin))
  let mut state = PaintState::unknown(origin)
  let stack : Array[PaintState] = []
  for index, op in graphic.ops {
    match op {
      Save => {
        ops.push(Op_q)
        stack.push(state.copy())
      }
      Restore =>
        match stack.pop() {
          Some(saved) => {
            ops.push(Op_Q)
            state = saved
          }
          // unbalanced (see `PageModel::validate`): ignored
          None => ()
        }
      Transform(m) => {
        ops.push(cm_op(m))
        state.ctm = state.ctm.after(m)
      }
      ClipText(run) => {
        // Mode 7 intersects the clip when the text object ends. The normal
        // text writer may start a fresh object for a repositioned segment.
        // Keep those Tm operations in one object so the glyphs form a union.
        let mark = ops.length()
        text(run)
        let body = ops[mark:].to_owned()
        ops.truncate(mark)
        if body.is_empty() {
          ops.push(Op_re(0, 0, 0, 0))
          ops.push(Op_W)
          ops.push(Op_n)
        } else {
          ops.push(cm_op(upright))
          ops.push(Op_BT)
          ops.push(Op_Tr(7))
          for item in body {
            match item {
              Op_BT | Op_ET | Op_rg(_, _, _) => ()
              _ => ops.push(item)
            }
          }
          ops.push(Op_ET)
          ops.push(Op_Tr(0))
          ops.push(cm_op(upright))
        }
      }
      Clip(segments, rule) => {
        emit_segments(ops, segments)
        ops.push(
          match rule {
            NonZero => Op_W
            EvenOdd => Op_Wstar
          },
        )
        ops.push(Op_n)
      }
      Alpha(fill, stroke) => {
        state.alpha = (fill, stroke)
        let number = resources.gstate(fill, stroke)
        page.gstates[number] = ()
        ops.push(Op_gs(gstate_resource_name(number)))
      }
      Path(path) =>
        if !emit_square_hatch(
            ops,
            path,
            graphic.ops,
            index,
            state,
            resources,
            page,
            model_page.height_pt,
          ) {
          emit_path(ops, path, state, resources, page, model_page)
        }
      Text(run) => {
        ops.push(Op_q)
        ops.push(cm_op(upright))
        text(run)
        ops.push(Op_Q)
      }
      GlowingText(run, ink, radius) => {
        // Approximate the falloff with concentric vector strokes. The
        // effect is decorative, so expose only the final run to readers.
        ops.push(Op_q)
        ops.push(cm_op(upright))
        // Use a Span so extractors reading the raw content stream also
        // honour the empty replacement text for all of the strokes.
        ops.push(
          Op_BDC(
            name("/Span"),
            PdfDictionary([(name("/ActualText"), PdfString(text_string("")))]),
          ),
        )
        ops.push(Op_q)
        let (r, g, b) = colour_of(ink)
        ops.push(Op_RG(r, g, b))
        ops.push(Op_Tr(1))
        set_stroke_style(ops, PaintState::unknown(state.ctm), {
          ..@pagelayout.StrokeStyle::default(),
          width: Width(radius),
          join: RoundJoin,
        })
        // Shape and encode once, retaining any per-glyph positioning.
        let mark = ops.length()
        text(run)
        let body = ops[mark:].to_owned()
        ops.truncate(mark)
        for (width, alpha) in glow_strokes(radius, state.alpha.1) {
          let number = resources.gstate(0, alpha)
          page.gstates[number] = ()
          ops.push(Op_gs(gstate_resource_name(number)))
          ops.push(Op_w(width))
          ops.append(body)
        }
        ops.push(Op_Q)
        ops.push(Op_EMC)
        ops.append(body)
        ops.push(Op_Q)
      }
      PaintedText(run, paint) => {
        ops.push(Op_q)
        ops.push(cm_op(upright))
        match paint.stroke {
          Some(colour) => {
            let (r, g, b) = colour_of(colour)
            ops.push(Op_RG(r, g, b))
            // the whole stroke style, inside the text's own `q`: whatever
            // the paths before it left in effect does not carry over, and
            // what is set here does not carry out
            set_stroke_style(
              ops,
              PaintState::unknown(state.ctm),
              paint.stroke_style,
            )
          }
          None => ()
        }
        // the text rendering mode (a text state parameter, valid outside a
        // text object and kept by the `Q`)
        ops.push(
          Op_Tr(
            match (paint.fill, paint.stroke) {
              (true, None) => 0
              (false, Some(_)) => 1
              (true, Some(_)) => 2
              (false, None) => 3
            },
          ),
        )
        text(run)
        ops.push(Op_Q)
      }
      Image(item) => {
        ops.push(Op_q)
        ops.push(cm_op(upright))
        image(item)
        ops.push(Op_Q)
      }
    }
  }
  // close whatever an unbalanced graphic left open
  for _ in stack {
    ops.push(Op_Q)
  }
  ops.push(Op_Q)
  // everything the graphic drew, its text and images too, is in a space
  // its transformations may have scaled by any factor
  for i in start..<ops.length() {
    ops[i] = exact_op(ops[i])
  }
}
