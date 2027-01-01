///|
const MAX_SCHEME_COLOR_DEPTH : Int32 = 16

///|
const MAX_SHAPE_NESTING_DEPTH : Int32 = 64

///|
fn safe_picture_mime(raw : String) -> String? {
  match raw.trim(chars=" \t\r\n").to_lower() {
    "image/png" => Some("image/png")
    "image/jpeg" | "image/jpg" => Some("image/jpeg")
    "image/gif" => Some("image/gif")
    "image/webp" => Some("image/webp")
    "image/bmp" | "image/x-ms-bmp" => Some("image/bmp")
    _ => None
  }
}

///|
/// Tint and shade mix with white and black in linear light. HSL
/// transformations below still operate on the encoded RGB components.
fn mix_channel(value : Double, factor : Double, white : Bool) -> Double {
  let x = value / 255.0
  let linear = if x <= 0.04045 {
    x / 12.92
  } else {
    @math.pow((x + 0.055) / 1.055, 2.4)
  }
  let mixed = linear * factor + (if white { 1.0 - factor } else { 0.0 })
  if mixed <= 0.0031308 {
    255 * 12.92 * mixed
  } else {
    255 * (1.055 * @math.pow(mixed, 1.0 / 2.4) - 0.055)
  }
}

///|
fn color(
  context : SlideContext,
  source : @oxml.Color,
  depth~ : Int32 = 0,
) -> (@pagelayout.Color, Double) raise {
  guard depth < MAX_SCHEME_COLOR_DEPTH else {
    raise InvalidPresentation("cyclic theme color reference in \{context.part}")
  }
  let rgb = match source.base {
    Srgb(rgb) => rgb
    Hsl(hsl) => hsl.to_rgb()
    Sys(system) => system.last_clr.unwrap_or(@units.RgbColor::new(0, 0, 0))
    Scheme(slot) => {
      guard context.theme is Some(theme) else {
        raise InvalidPresentation("theme color without a theme")
      }
      let slot = context.mapping
        .bind(mapping => mapping.resolve(slot))
        .unwrap_or(slot)
      let resolved = @slide_master.lookup_theme_slot(slot, theme.color_scheme)
      let (rgb, _) = color(context, resolved, depth=depth + 1)
      @units.RgbColor::new(rgb.r, rgb.g, rgb.b)
    }
    Preset(name) =>
      match name {
        "black" => @units.RgbColor::new(0, 0, 0)
        "white" => @units.RgbColor::new(255, 255, 255)
        "red" => @units.RgbColor::new(255, 0, 0)
        _ => raise Unsupported("preset color \{name} in \{context.part}")
      }
    Scrgb(r, g, b) =>
      @units.RgbColor::new(
        (r.value() * 2.55).to_int(),
        (g.value() * 2.55).to_int(),
        (b.value() * 2.55).to_int(),
      )
  }
  let mut r = rgb.r.to_double()
  let mut g = rgb.g.to_double()
  let mut b = rgb.b.to_double()
  let mut alpha = 1.0
  for transform in source.transforms {
    match transform {
      Alpha(percent) => alpha *= percent.value() / 100.0
      Tint(percent) => {
        let factor = percent.value() / 100.0
        r = mix_channel(r, factor, true)
        g = mix_channel(g, factor, true)
        b = mix_channel(b, factor, true)
      }
      Shade(percent) => {
        let factor = percent.value() / 100.0
        r = mix_channel(r, factor, false)
        g = mix_channel(g, factor, false)
        b = mix_channel(b, factor, false)
      }
      LumMod(percent) | LumOff(percent) => {
        let cr = if is_finite(r) { r.to_int().clamp(min=0, max=255) } else { 0 }
        let cg = if is_finite(g) { g.to_int().clamp(min=0, max=255) } else { 0 }
        let cb = if is_finite(b) { b.to_int().clamp(min=0, max=255) } else { 0 }
        let hsl = @units.RgbColor::new(cr, cg, cb).to_hsl()
        let updated = @units.HslColor::new(
          hsl.hue,
          hsl.saturation,
          if transform is LumOff(_) {
            hsl.lightness + percent.value()
          } else {
            hsl.lightness * percent.value() / 100.0
          },
        ).to_rgb()
        r = updated.r.to_double()
        g = updated.g.to_double()
        b = updated.b.to_double()
      }
      SatMod(percent) => {
        let cr = if is_finite(r) { r.to_int().clamp(min=0, max=255) } else { 0 }
        let cg = if is_finite(g) { g.to_int().clamp(min=0, max=255) } else { 0 }
        let cb = if is_finite(b) { b.to_int().clamp(min=0, max=255) } else { 0 }
        let hsl = @units.RgbColor::new(cr, cg, cb).to_hsl()
        let updated = @units.HslColor::new(
          hsl.hue,
          hsl.saturation * percent.value() / 100.0,
          hsl.lightness,
        ).to_rgb()
        r = updated.r.to_double()
        g = updated.g.to_double()
        b = updated.b.to_double()
      }
    }
  }
  let channel = fn(v : Double) -> Int32 {
    if !is_finite(v) {
      0
    } else {
      (v + 0.5).to_int().clamp(min=0, max=255)
    }
  }
  let clamped_alpha = if !is_finite(alpha) {
    1.0
  } else if alpha < 0.0 {
    0.0
  } else if alpha > 1.0 {
    1.0
  } else {
    alpha
  }
  (@pagelayout.Color::rgb(channel(r), channel(g), channel(b)), clamped_alpha)
}

///|
fn fill_color(
  context : SlideContext,
  fill : @oxml.Fill,
) -> (@pagelayout.Color, Double)? raise {
  match fill {
    NoFill => None
    SolidFill(source) => Some(color(context, source))
    // For text and unsupported path gradients, keep a fade's most opaque
    // stop in previews. This keeps light text on dark backgrounds readable.
    GradientFill(gradient) => {
      approximate(context, "gradient fill in \{context.part}")
      let mut best : (@pagelayout.Color, Double)? = None
      for stop in gradient.stops {
        let candidate = color(context, stop.color)
        if best is Some((_, alpha)) && alpha >= candidate.1 {
          continue
        }
        best = Some(candidate)
      }
      best
    }
    PatternFill(pattern) => {
      approximate(context, "pattern fill in \{context.part}")
      Some(color(context, pattern.bg))
    }
    BlipFillVariant(_) => {
      approximate(context, "picture fill in \{context.part}")
      None
    }
  }
}

///|
fn is_finite(v : Double) -> Bool {
  v - v == 0.0
}

///|
fn paint_path(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  box : PaintBox,
  segments : Array[@pagelayout.PathSegment],
  fill : @oxml.Fill?,
  stroke : @oxml.Stroke?,
) -> Unit raise {
  guard !segments.is_empty() else { return }
  let fill = match fill {
    Some(PatternFill(pattern)) if paint_hatch(
        context, ops, box, segments, pattern,
      ) => None
    Some(fill) => path_paint(context, box, fill)
    None => None
  }
  let stroke_paint = match stroke.bind(line => line.fill) {
    Some(fill) => path_paint(context, box, fill)
    None => None
  }
  if fill is None && stroke_paint is None {
    return
  }
  let raw_width = stroke.bind(stroke => stroke.width).map(emu).unwrap_or(1.0)
  let stroke_width : @pagelayout.StrokeWidth = if raw_width > 0.0 {
    Width(raw_width)
  } else {
    Hairline
  }
  let dash_unit = if raw_width > 0.0 { raw_width } else { 1.0 }
  if stroke.bind(stroke => stroke.compound) is Some(kind) && kind != CmpdSingle {
    approximate(context, "compound line in \{context.part}")
  }
  let cap = match stroke.bind(stroke => stroke.cap) {
    Some(CapRound) => @pagelayout.LineCap::RoundCap
    Some(CapSquare) => SquareCap
    _ => ButtCap
  }
  let join = match stroke.bind(stroke => stroke.join) {
    Some(JoinRound) => @pagelayout.LineJoin::RoundJoin
    Some(JoinBevel) => BevelJoin
    _ => MiterJoin
  }
  let raw_miter_limit = match stroke.bind(stroke => stroke.join) {
    Some(JoinMiter(Some(limit))) => limit.value() / 100.0
    _ => 10.0
  }
  let miter_limit = if is_finite(raw_miter_limit) && raw_miter_limit >= 1.0 {
    raw_miter_limit
  } else {
    1.0
  }
  let dash = match stroke.bind(stroke => stroke.dash) {
    None | Some(DashSolid) => []
    // `a:custDash` stops are percentages of the line width.
    Some(DashCustom(stops)) => {
      let pattern = []
      for stop in stops {
        let d = stop.dash.0 / 100.0 * dash_unit
        let s = stop.space.0 / 100.0 * dash_unit
        if is_finite(d) && is_finite(s) && d >= 0.0 && s >= 0.0 {
          pattern.push(d)
          pattern.push(s)
        }
      }
      if pattern.iter().any(d => d > 0.0) {
        pattern
      } else {
        []
      }
    }
    Some(_) => {
      approximate(context, "preset line dash pattern in \{context.part}")
      []
    }
  }
  ops.push(
    Alpha(
      fill.map(pair => pair.1).unwrap_or(1.0),
      stroke_paint.map(pair => pair.1).unwrap_or(1.0),
    ),
  )
  ops.push(
    Path({
      segments,
      fill: fill.map(pair => pair.0),
      stroke: stroke_paint.map(pair => pair.0),
      stroke_style: {
        width: stroke_width,
        cap,
        join,
        miter_limit,
        dash,
        dash_phase: 0.0,
      },
      fill_rule: NonZero,
    }),
  )
  if stroke is Some(line) &&
    stroke_paint is Some((ink, alpha)) &&
    (line.head_end is Some(_) || line.tail_end is Some(_)) {
    draw_arrows(ops, segments, line, ink, alpha, dash_unit)
  }
}

///|
/// Track the slide origin through nested shapes. Both diagonal fills and
/// printed baselines use a shared page grid.
fn SlideContext::translated(
  self : SlideContext,
  dx : Double,
  dy : Double,
) -> SlideContext {
  if dx == 0 && dy == 0 {
    return self
  }
  let (x, y) = self.slide_offset
  { ..self, slide_offset: (x + dx, y + dy), }
}

///|
/// The horizontal print grid only applies under translation. Preserve
/// fractional glyph geometry when the frame rotates or flips the text.
fn SlideContext::in_frame(
  self : SlideContext,
  transform : @slide.Transform,
) -> SlideContext {
  let next = self.translated(emu(transform.offset.x), emu(transform.offset.y))
  if next.pdf_text_metrics &&
    (
      transform.flip_h ||
      transform.flip_v ||
      transform.rotation.map(angle => angle.degrees()).unwrap_or(0.0) != 0
    ) {
    { ..next, pdf_text_metrics: false, }
  } else {
    next
  }
}

///|
fn begin_transform(
  ops : Array[@pagelayout.GraphicOp],
  transform : @slide.Transform,
) -> PaintBox {
  let x = emu(transform.offset.x)
  let y = emu(transform.offset.y)
  let width = emu(transform.extent.cx)
  let height = emu(transform.extent.cy)
  let radians = transform.rotation.map(angle => angle.degrees()).unwrap_or(0.0) *
    @math.PI /
    180.0
  let cos = @math.cos(radians)
  let sin = @math.sin(radians)
  let sx = if transform.flip_h { -1.0 } else { 1.0 }
  let sy = if transform.flip_v { -1.0 } else { 1.0 }
  ops.push(Save)
  ops.push(
    Transform({
      a: cos * sx,
      b: sin * sx,
      c: -sin * sy,
      d: cos * sy,
      e: x + width / 2.0 - cos * sx * width / 2.0 + sin * sy * height / 2.0,
      f: y + height / 2.0 - sin * sx * width / 2.0 - cos * sy * height / 2.0,
    }),
  )
  { width, height, rotated: radians != 0.0, }
}

///|
/// Whether a text body shows anything. PowerPoint writes an empty body, with
/// only paragraph-end properties, on most shapes that hold no text.
fn has_text(body : @slide.TextBody) -> Bool {
  body.paragraphs
  .iter()
  .any(paragraph => {
    paragraph.content
    .iter()
    .any(content => {
      match content {
        RunContent(run) => run.text != ""
        FieldContent(field) =>
          field.text != "" ||
          field.field_type.to_lower() is ("datetime1" | "slidenum")
        MathContent(_) => true
        Break(_) => false
      }
    })
  })
}

///|
/// Cubic Bézier handle ratio for a 90-degree circular arc: 4 * (sqrt(2) - 1) / 3.
const CIRCLE_BEZIER_K : Double = 0.5522847498307936

///|
const MAX_ADJUST_VALUE : Double = 2147483647.0

///|
fn parse_adjust_value(
  context : SlideContext,
  adjusts : Array[@slide.ShapeAdjustValue],
  name : String,
  shape_id : Int32,
) -> Double? raise {
  let mut matched : String? = None
  for gd in adjusts {
    if gd.name == name {
      matched = Some(gd.fmla)
    }
  }
  guard matched is Some(raw_fmla) else { return None }
  let fmla = raw_fmla.trim()
  let rest = match fmla.strip_prefix("val ") {
    Some(r) => Some(r.trim())
    None =>
      match fmla.strip_prefix("val\t") {
        Some(r) => Some(r.trim())
        None => None
      }
  }
  guard rest is Some(raw) else {
    raise Unsupported(
      "geometry adjust formula in \{context.part}, object \{shape_id}",
    )
  }
  let parsed = @string.parse_double(raw) catch {
    _ =>
      raise InvalidPresentation(
        "invalid geometry adjust value for object \{shape_id}",
      )
  }
  guard is_finite(parsed) else {
    raise InvalidPresentation(
      "non-finite geometry adjust value for object \{shape_id}",
    )
  }
  let clamped = if parsed < -MAX_ADJUST_VALUE {
    -MAX_ADJUST_VALUE
  } else if parsed > MAX_ADJUST_VALUE {
    MAX_ADJUST_VALUE
  } else {
    parsed
  }
  Some(clamped)
}

///|
fn adjust_fraction(
  context : SlideContext,
  adjusts : Array[@slide.ShapeAdjustValue],
  name : String,
  default : Double,
  min~ : Double,
  max~ : Double,
  shape_id : Int32,
) -> Double raise {
  let value = parse_adjust_value(context, adjusts, name, shape_id)
    .map(v => v / 100000.0)
    .unwrap_or(default)
  if value < min {
    min
  } else if value > max {
    max
  } else {
    value
  }
}

///|
fn adjust_fraction_unclamped(
  context : SlideContext,
  adjusts : Array[@slide.ShapeAdjustValue],
  name : String,
  default : Double,
  shape_id : Int32,
) -> Double raise {
  parse_adjust_value(context, adjusts, name, shape_id)
  .map(v => v / 100000.0)
  .unwrap_or(default)
}

///|
fn round_rect_radius(
  context : SlideContext,
  width : Double,
  height : Double,
  adjusts : Array[@slide.ShapeAdjustValue],
  shape_id : Int32,
) -> Double raise {
  let short_side = @cmp.minimum(width, height)
  let adj = adjust_fraction(
    context,
    adjusts,
    "adj",
    16667.0 / 100000.0,
    min=0.0,
    max=0.5,
    shape_id,
  )
  short_side * adj
}

///|
fn round_rect_segments(
  context : SlideContext,
  width : Double,
  height : Double,
  adjusts : Array[@slide.ShapeAdjustValue],
  shape_id : Int32,
) -> Array[@pagelayout.PathSegment] raise {
  let r = round_rect_radius(context, width, height, adjusts, shape_id)
  if width <= 0.0 || height <= 0.0 || r <= 0.0 {
    return [Rectangle(0.0, 0.0, width, height)]
  }
  let c = r * CIRCLE_BEZIER_K
  let has_horiz = width - 2.0 * r > 0.0
  let has_vert = height - 2.0 * r > 0.0
  let segments : Array[@pagelayout.PathSegment] = [MoveTo(r, 0.0)]
  if has_horiz {
    segments.push(LineTo(width - r, 0.0))
  }
  segments.push(CurveTo(width - r + c, 0.0, width, r - c, width, r))
  if has_vert {
    segments.push(LineTo(width, height - r))
  }
  segments.push(
    CurveTo(width, height - r + c, width - r + c, height, width - r, height),
  )
  if has_horiz {
    segments.push(LineTo(r, height))
  }
  segments.push(CurveTo(r - c, height, 0.0, height - r + c, 0.0, height - r))
  if has_vert {
    segments.push(LineTo(0.0, r))
  }
  segments.push(CurveTo(0.0, r - c, r - c, 0.0, r, 0.0))
  segments.push(Close)
  segments
}

///|
fn ellipse_segments(
  width : Double,
  height : Double,
) -> Array[@pagelayout.PathSegment] {
  if width <= 0.0 || height <= 0.0 {
    return [Rectangle(0.0, 0.0, width, height)]
  }
  let rx = width / 2.0
  let ry = height / 2.0
  let kx = rx * CIRCLE_BEZIER_K
  let ky = ry * CIRCLE_BEZIER_K
  [
    MoveTo(rx, 0.0),
    CurveTo(rx + kx, 0.0, width, ry - ky, width, ry),
    CurveTo(width, ry + ky, rx + kx, height, rx, height),
    CurveTo(rx - kx, height, 0.0, ry + ky, 0.0, ry),
    CurveTo(0.0, ry - ky, rx - kx, 0.0, rx, 0.0),
    Close,
  ]
}

///|
fn triangle_segments(
  context : SlideContext,
  width : Double,
  height : Double,
  adjusts : Array[@slide.ShapeAdjustValue],
  shape_id : Int32,
) -> Array[@pagelayout.PathSegment] raise {
  let adj = adjust_fraction(
    context,
    adjusts,
    "adj",
    0.5,
    min=0.0,
    max=1.0,
    shape_id,
  )
  [MoveTo(width * adj, 0.0), LineTo(width, height), LineTo(0.0, height), Close]
}

///|
fn right_arrow_segments(
  context : SlideContext,
  width : Double,
  height : Double,
  adjusts : Array[@slide.ShapeAdjustValue],
  shape_id : Int32,
) -> Array[@pagelayout.PathSegment] raise {
  // DrawingML adj1 is relative to height, adj2 to the shorter side.
  let shaft = adjust_fraction(
    context,
    adjusts,
    "adj1",
    0.5,
    min=0,
    max=1,
    shape_id,
  )
  let head = adjust_fraction_unclamped(context, adjusts, "adj2", 0.5, shape_id)
  let base = width -
    @cmp.maximum(0.0, @cmp.minimum(width, head * @cmp.minimum(width, height)))
  let inset = height * (1.0 - shaft) / 2.0
  [
    MoveTo(0, inset),
    LineTo(base, inset),
    LineTo(base, 0),
    LineTo(width, height / 2),
    LineTo(base, height),
    LineTo(base, height - inset),
    LineTo(0, height - inset),
    Close,
  ]
}

///|
fn rt_triangle_segments(
  width : Double,
  height : Double,
) -> Array[@pagelayout.PathSegment] {
  [MoveTo(0.0, 0.0), LineTo(width, height), LineTo(0.0, height), Close]
}

///|
fn diamond_segments(
  width : Double,
  height : Double,
) -> Array[@pagelayout.PathSegment] {
  [
    MoveTo(width / 2.0, 0.0),
    LineTo(width, height / 2.0),
    LineTo(width / 2.0, height),
    LineTo(0.0, height / 2.0),
    Close,
  ]
}

///|
fn custom_geometry_subpaths(
  context : SlideContext,
  custom : @slide.CustomGeometry,
  width : Double,
  height : Double,
  shape_id : Int32,
) -> Array[(Array[@pagelayout.PathSegment], @slide.PathFillMode, Bool)] raise {
  let subpaths : Array[
    (Array[@pagelayout.PathSegment], @slide.PathFillMode, Bool),
  ] = []
  for path in custom.paths {
    guard path.w.0 >= 0L && path.h.0 >= 0L else {
      raise InvalidPresentation(
        "negative custom path bounds for object \{shape_id}",
      )
    }
    let pw = path.w.0.to_double()
    let ph = path.h.0.to_double()
    fn resolve_x(coord : @slide.AdjCoordinate) -> Double raise {
      match coord {
        Literal(value) =>
          if pw > 0.0 {
            value.0.to_double() * width / pw
          } else {
            emu(value)
          }
        GuideRef("l") => 0.0
        GuideRef("r") | GuideRef("w") => width
        GuideRef("hc") => width / 2.0
        GuideRef(_) =>
          raise Unsupported(
            "custom geometry guide in \{context.part}, object \{shape_id}",
          )
      }
    }
    fn resolve_y(coord : @slide.AdjCoordinate) -> Double raise {
      match coord {
        Literal(value) =>
          if ph > 0.0 {
            value.0.to_double() * height / ph
          } else {
            emu(value)
          }
        GuideRef("t") => 0.0
        GuideRef("b") | GuideRef("h") => height
        GuideRef("vc") => height / 2.0
        GuideRef(_) =>
          raise Unsupported(
            "custom geometry guide in \{context.part}, object \{shape_id}",
          )
      }
    }
    let segments : Array[@pagelayout.PathSegment] = []
    let mut has_current = false
    let mut subpath_open = false
    let mut closed_point : (Double, Double)? = None
    let mut cur_x = 0.0
    let mut cur_y = 0.0
    let mut start_x = 0.0
    let mut start_y = 0.0
    fn ensure_current(op_name : String) -> Unit raise {
      if has_current {
        return
      }
      match closed_point {
        Some((sx, sy)) => {
          // PDF closes subpaths on `h` and requires a fresh `m` before drawing
          // again; start a new subpath explicitly at the previous close point.
          segments.push(MoveTo(sx, sy))
          has_current = true
          subpath_open = true
          closed_point = None
          cur_x = sx
          cur_y = sy
          start_x = sx
          start_y = sy
        }
        None =>
          raise InvalidPresentation(
            "custom path \{op_name} without moveTo for object \{shape_id}",
          )
      }
    }
    for command in path.commands {
      match command {
        MoveTo(pt) => {
          let x = resolve_x(pt.x)
          let y = resolve_y(pt.y)
          segments.push(MoveTo(x, y))
          has_current = true
          subpath_open = true
          closed_point = None
          cur_x = x
          cur_y = y
          start_x = x
          start_y = y
        }
        LnTo(pt) => {
          ensure_current("lineTo")
          let x = resolve_x(pt.x)
          let y = resolve_y(pt.y)
          segments.push(LineTo(x, y))
          cur_x = x
          cur_y = y
        }
        CubicBezTo(p1, p2, p3) => {
          ensure_current("cubicBezTo")
          let x1 = resolve_x(p1.x)
          let y1 = resolve_y(p1.y)
          let x2 = resolve_x(p2.x)
          let y2 = resolve_y(p2.y)
          let x3 = resolve_x(p3.x)
          let y3 = resolve_y(p3.y)
          segments.push(CurveTo(x1, y1, x2, y2, x3, y3))
          cur_x = x3
          cur_y = y3
        }
        QuadBezTo(q, p) => {
          ensure_current("quadBezTo")
          let qx = resolve_x(q.x)
          let qy = resolve_y(q.y)
          let px = resolve_x(p.x)
          let py = resolve_y(p.y)
          // Exact degree elevation from quadratic to cubic Bézier.
          let c1x = cur_x + 2.0 / 3.0 * (qx - cur_x)
          let c1y = cur_y + 2.0 / 3.0 * (qy - cur_y)
          let c2x = px + 2.0 / 3.0 * (qx - px)
          let c2y = py + 2.0 / 3.0 * (qy - py)
          segments.push(CurveTo(c1x, c1y, c2x, c2y, px, py))
          cur_x = px
          cur_y = py
        }
        Close =>
          if subpath_open {
            segments.push(Close)
            subpath_open = false
            has_current = false
            closed_point = Some((start_x, start_y))
            cur_x = start_x
            cur_y = start_y
          }
        ArcTo(_, _, _, _) =>
          raise Unsupported(
            "custom geometry arc in \{context.part}, object \{shape_id}",
          )
      }
    }
    if !segments.is_empty() {
      subpaths.push((segments, path.fill, path.stroke))
    }
  }
  subpaths
}

///|
fn connector_subpaths(
  context : SlideContext,
  geometry : @slide.Geometry?,
  width : Double,
  height : Double,
  connector_id : Int32,
) -> Array[(Array[@pagelayout.PathSegment], @slide.PathFillMode, Bool)] raise {
  match geometry {
    None | Some(Preset(Line | StraightConnector1, _)) =>
      [([MoveTo(0.0, 0.0), LineTo(width, height)], PathFillNone, true)]
    Some(Preset(LineInv, _)) =>
      [([MoveTo(0.0, height), LineTo(width, 0.0)], PathFillNone, true)]
    Some(Preset(BentConnector2, _)) =>
      [
        (
          [MoveTo(0.0, 0.0), LineTo(width, 0.0), LineTo(width, height)],
          PathFillNone,
          true,
        ),
      ]
    Some(Preset(BentConnector3, adjusts)) => {
      let adj1 = adjust_fraction_unclamped(
        context, adjusts, "adj1", 0.5, connector_id,
      )
      let mid_x = width * adj1
      [
        (
          [
            MoveTo(0.0, 0.0),
            LineTo(mid_x, 0.0),
            LineTo(mid_x, height),
            LineTo(width, height),
          ],
          PathFillNone,
          true,
        ),
      ]
    }
    Some(Preset(BentConnector4, adjusts)) => {
      let adj1 = adjust_fraction_unclamped(
        context, adjusts, "adj1", 0.5, connector_id,
      )
      let adj2 = adjust_fraction_unclamped(
        context, adjusts, "adj2", 0.5, connector_id,
      )
      let x1 = width * adj1
      let y2 = height * adj2
      [
        (
          [
            MoveTo(0.0, 0.0),
            LineTo(x1, 0.0),
            LineTo(x1, y2),
            LineTo(width, y2),
            LineTo(width, height),
          ],
          PathFillNone,
          true,
        ),
      ]
    }
    Some(Preset(BentConnector5, adjusts)) => {
      let adj1 = adjust_fraction_unclamped(
        context, adjusts, "adj1", 0.5, connector_id,
      )
      let adj2 = adjust_fraction_unclamped(
        context, adjusts, "adj2", 0.5, connector_id,
      )
      let adj3 = adjust_fraction_unclamped(
        context, adjusts, "adj3", 0.5, connector_id,
      )
      let x1 = width * adj1
      let y2 = height * adj2
      let x3 = width * adj3
      [
        (
          [
            MoveTo(0.0, 0.0),
            LineTo(x1, 0.0),
            LineTo(x1, y2),
            LineTo(x3, y2),
            LineTo(x3, height),
            LineTo(width, height),
          ],
          PathFillNone,
          true,
        ),
      ]
    }
    Some(Preset(CurvedConnector2, _)) =>
      [
        (
          [
            MoveTo(0.0, 0.0),
            CurveTo(
              width * CIRCLE_BEZIER_K,
              0.0,
              width,
              height * (1.0 - CIRCLE_BEZIER_K),
              width,
              height,
            ),
          ],
          PathFillNone,
          true,
        ),
      ]
    Some(Preset(CurvedConnector3, adjusts)) => {
      let adj1 = adjust_fraction_unclamped(
        context, adjusts, "adj1", 0.5, connector_id,
      )
      let mid_x = width * adj1
      let half_y = height * 0.5
      [
        (
          [
            MoveTo(0.0, 0.0),
            CurveTo(
              mid_x * CIRCLE_BEZIER_K,
              0.0,
              mid_x,
              half_y * (1.0 - CIRCLE_BEZIER_K),
              mid_x,
              half_y,
            ),
            CurveTo(
              mid_x,
              half_y * (1.0 + CIRCLE_BEZIER_K),
              width - (width - mid_x) * CIRCLE_BEZIER_K,
              height,
              width,
              height,
            ),
          ],
          PathFillNone,
          true,
        ),
      ]
    }
    Some(Preset(CurvedConnector4, adjusts)) => {
      // Exact ECMA-376 presetShapeDefinitions.xml guides for curvedConnector4.
      let adj1 = adjust_fraction_unclamped(
        context, adjusts, "adj1", 0.5, connector_id,
      )
      let adj2 = adjust_fraction_unclamped(
        context, adjusts, "adj2", 0.5, connector_id,
      )
      let x2 = width * adj1
      let x1 = x2 * 0.5
      let x3 = (width + x2) * 0.5
      let x4 = (x2 + x3) * 0.5
      let x5 = (x3 + width) * 0.5
      let y4 = height * adj2
      let y1 = y4 * 0.5
      let y2 = y1 * 0.5
      let y3 = (y1 + y4) * 0.5
      let y5 = (height + y4) * 0.5
      [
        (
          [
            MoveTo(0.0, 0.0),
            CurveTo(x1, 0.0, x2, y2, x2, y1),
            CurveTo(x2, y3, x4, y4, x3, y4),
            CurveTo(x5, y4, width, y5, width, height),
          ],
          PathFillNone,
          true,
        ),
      ]
    }
    Some(Preset(CurvedConnector5, adjusts)) => {
      // Exact ECMA-376 presetShapeDefinitions.xml guides for curvedConnector5.
      let adj1 = adjust_fraction_unclamped(
        context, adjusts, "adj1", 0.5, connector_id,
      )
      let adj2 = adjust_fraction_unclamped(
        context, adjusts, "adj2", 0.5, connector_id,
      )
      let adj3 = adjust_fraction_unclamped(
        context, adjusts, "adj3", 0.5, connector_id,
      )
      let x3 = width * adj1
      let x6 = width * adj3
      let x1 = (x3 + x6) * 0.5
      let x2 = x3 * 0.5
      let x4 = (x3 + x1) * 0.5
      let x5 = (x6 + x1) * 0.5
      let x7 = (x6 + width) * 0.5
      let y4 = height * adj2
      let y1 = y4 * 0.5
      let y2 = y1 * 0.5
      let y3 = (y1 + y4) * 0.5
      let y5 = (height + y4) * 0.5
      let y6 = (y5 + y4) * 0.5
      let y7 = (y5 + height) * 0.5
      [
        (
          [
            MoveTo(0.0, 0.0),
            CurveTo(x2, 0.0, x3, y2, x3, y1),
            CurveTo(x3, y3, x4, y4, x1, y4),
            CurveTo(x5, y4, x6, y6, x6, y5),
            CurveTo(x6, y7, x7, height, width, height),
          ],
          PathFillNone,
          true,
        ),
      ]
    }
    Some(Custom(custom)) =>
      custom_geometry_subpaths(context, custom, width, height, connector_id)
    _ =>
      raise Unsupported(
        "unimplemented connector in \{context.part}, object \{connector_id}",
      )
  }
}

///|
fn[T] merge_option(primary : T?, fallback : T?) -> T? {
  match primary {
    Some(_) => primary
    None => fallback
  }
}

///|
fn draw_shape(
  context : SlideContext,
  shape : @slide.Shape,
  ops : Array[@pagelayout.GraphicOp],
  depth~ : Int32 = 0,
) -> Unit raise {
  let start = ops.length()
  skippable(context, ops, context => {
    draw_shape_content(context, shape, ops, depth)
  })
  if context.skip_unsupported {
    match shape {
      Picture(_) if ops.length() == start => context.counts.images_omitted += 1
      _ => ()
    }
  }
}

///|
fn draw_shape_content(
  context : SlideContext,
  shape : @slide.Shape,
  ops : Array[@pagelayout.GraphicOp],
  depth : Int32,
) -> Unit raise {
  guard depth < MAX_SHAPE_NESTING_DEPTH else {
    raise InvalidPresentation(
      "shape nesting depth exceeds maximum in \{context.part}",
    )
  }
  match shape {
    AutoShape(shape) => {
      if shape.effects is Some(effects) && effects != @oxml.EffectList::empty() {
        approximate(
          context,
          "shape effects in \{context.part}, object \{shape.id}",
        )
      }
      guard shape.transform is Some(transform) else {
        raise InvalidPresentation("shape \{shape.id} has no position")
      }
      let box = begin_transform(ops, transform)
      let context = context.in_frame(transform)
      let { width, height, .. } = box
      let subpaths : Array[
        (Array[@pagelayout.PathSegment], @slide.PathFillMode, Bool),
      ] = match shape.geometry {
        None | Some(Preset(Rect, _)) =>
          [([Rectangle(0.0, 0.0, width, height)], PathFillNorm, true)]
        Some(Preset(Line | StraightConnector1, _)) =>
          [([MoveTo(0.0, 0.0), LineTo(width, height)], PathFillNone, true)]
        Some(Preset(LineInv, _)) =>
          [([MoveTo(0.0, height), LineTo(width, 0.0)], PathFillNone, true)]
        Some(
          Preset(
            BentConnector2
            | BentConnector3
            | BentConnector4
            | BentConnector5
            | CurvedConnector2
            | CurvedConnector3
            | CurvedConnector4
            | CurvedConnector5,
            _,
          ),
        ) =>
          connector_subpaths(context, shape.geometry, width, height, shape.id)
        Some(Preset(RoundRect, adjusts)) =>
          [
            (
              round_rect_segments(context, width, height, adjusts, shape.id),
              PathFillNorm,
              true,
            ),
          ]
        Some(Preset(Ellipse, _)) =>
          [(ellipse_segments(width, height), PathFillNorm, true)]
        Some(Preset(Triangle, adjusts)) =>
          [
            (
              triangle_segments(context, width, height, adjusts, shape.id),
              PathFillNorm,
              true,
            ),
          ]
        Some(Preset(RtTriangle, _)) =>
          [(rt_triangle_segments(width, height), PathFillNorm, true)]
        Some(Preset(RightArrow, adjusts)) =>
          [
            (
              right_arrow_segments(context, width, height, adjusts, shape.id),
              PathFillNorm,
              true,
            ),
          ]
        Some(Preset(Diamond, _)) =>
          [(diamond_segments(width, height), PathFillNorm, true)]
        Some(Custom(custom)) =>
          custom_geometry_subpaths(context, custom, width, height, shape.id) catch {
            Unsupported(feature) => {
              guard shape.text_body is Some(body) && has_text(body) else {
                raise Unsupported(feature)
              }
              approximate(context, feature)
              [([Rectangle(0.0, 0.0, width, height)], PathFillNorm, true)]
            }
            error => raise error
          }
        _ => {
          let feature = "shape geometry in \{context.part}, object \{shape.id}"
          // A shape with text is painted as its bounding box, so light text
          // on a dark shape stays readable. Bare artwork is left out.
          guard shape.text_body is Some(body) && has_text(body) else {
            raise Unsupported(feature)
          }
          approximate(context, feature)
          [([Rectangle(0.0, 0.0, width, height)], PathFillNorm, true)]
        }
      }
      let fill = match shape.fill {
        Some(_) as fill => fill
        None =>
          match style_reference(shape.extension, "fillRef") {
            Some((index, placeholder)) =>
              theme_fill(context, index, placeholder)
            None => None
          }
      }
      let stroke = styled_stroke(context, shape.extension, shape.stroke)
      let has_visible_fill = match fill {
        Some(NoFill) | None => false
        Some(_) => true
      }
      for subpath in subpaths {
        let (segments, fill_mode, stroke_enabled) = subpath
        let effective_fill = match fill_mode {
          PathFillNone => None
          PathFillNorm => fill
          PathFillLighten
          | PathFillLightenLess
          | PathFillDarken
          | PathFillDarkenLess => {
            if has_visible_fill {
              approximate(
                context,
                "shaded custom path fill in \{context.part}, object \{shape.id}",
              )
            }
            fill
          }
        }
        paint_path(
          context,
          ops,
          box,
          segments,
          effective_fill,
          if stroke_enabled {
            stroke
          } else {
            None
          },
        )
      }
      if shape.text_body is Some(body) {
        // The preset text rectangle is inscribed in the rounded corner arc.
        let inset = match shape.geometry {
          Some(Preset(RoundRect, adjusts)) =>
            round_rect_radius(context, width, height, adjusts, shape.id) *
            (1.0 - 0.5.sqrt())
          _ => 0.0
        }
        if inset > 0 {
          ops.push(Transform({ a: 1, b: 0, c: 0, d: 1, e: inset, f: inset, }))
        }
        draw_text(
          context.translated(inset, inset),
          body,
          width - 2 * inset,
          height - 2 * inset,
          ops,
        )
      }
      ops.push(Restore)
    }
    Picture(picture) => {
      if picture.effects is Some(effects) &&
        effects != @oxml.EffectList::empty() {
        approximate(
          context,
          "picture effects in \{context.part}, object \{picture.id}",
        )
      }
      guard picture.transform is Some(transform) else {
        raise InvalidPresentation("picture has no position")
      }
      let box = begin_transform(ops, transform)
      let { width, height, .. } = box
      let clip_segments : Array[@pagelayout.PathSegment] = match
        picture.geometry {
        None | Some(Preset(Rect, _)) => [Rectangle(0.0, 0.0, width, height)]
        Some(Preset(RoundRect, adjusts)) =>
          round_rect_segments(context, width, height, adjusts, picture.id)
        Some(Preset(Ellipse, _)) => ellipse_segments(width, height)
        // Other clipping shapes keep a rectangular frame.
        _ => {
          approximate(context, "picture clipping geometry in \{context.part}")
          [Rectangle(0.0, 0.0, width, height)]
        }
      }
      let fill = picture.blip_fill
      if fill.fill_mode is Tile(_) {
        raise Unsupported("tiled picture in \{context.part}")
      }
      let crop = fill.src_rect
      let left = crop.map(crop => crop.left.value() / 100.0).unwrap_or(0.0)
      let top = crop.map(crop => crop.top.value() / 100.0).unwrap_or(0.0)
      let right = crop.map(crop => crop.right.value() / 100.0).unwrap_or(0.0)
      let bottom = crop.map(crop => crop.bottom.value() / 100.0).unwrap_or(0.0)
      guard 1.0 - left - right > 0 && 1.0 - top - bottom > 0 else {
        raise InvalidPresentation("invalid picture crop")
      }
      let scaled_w = width / (1.0 - left - right)
      let scaled_h = height / (1.0 - top - bottom)
      ops.push(Save)
      ops.push(Clip(clip_segments, NonZero))
      ops.push(Alpha(1, 1))
      let mut painted = false
      if svg_blip_id(fill) is Some(id) {
        painted = try_artwork(context, ops, step => {
          draw_svg_picture(
            step,
            id,
            ops,
            -scaled_w * left,
            -scaled_h * top,
            scaled_w,
            scaled_h,
          ) catch {
            MissingFont(_) as error => raise error
            _ => return false
          }
          true
        })
        if !painted {
          approximate(
            context,
            "raster fallback for SVG in \{context.part}, object \{picture.id}",
          )
        }
      }
      if !painted {
        guard relationships(context.pkg, context.part).by_id(fill.embed_id)
          is Some(rel) &&
          rel.target_mode == Internal else {
          raise InvalidPresentation(
            "picture relationship \{fill.embed_id} is missing",
          )
        }
        let image_part_name = @opc.resolve_target(
          context.part,
          rel.target,
          Internal,
        )
        guard context.pkg.part_by_name(image_part_name) is Some(image) else {
          raise InvalidPresentation(
            "picture part \{image_part_name} is missing",
          )
        }
        guard safe_picture_mime(image.content_type) is Some(mime) else {
          raise Unsupported(
            "unsupported picture media type in \{context.part}, object \{picture.id}",
          )
        }
        ops.push(
          Image({
            x_pt: -scaled_w * left,
            y_pt: -scaled_h * top,
            w_pt: scaled_w,
            h_pt: scaled_h,
            data: Bytes::from_array(image.bytes()),
            mime,
          }),
        )
      }
      ops.push(Restore)
      paint_path(
        context,
        ops,
        box,
        clip_segments,
        None,
        styled_stroke(context, picture.extension, picture.stroke),
      )
      ops.push(Restore)
    }
    Group(group) => {
      guard group.transform is Some(transform) else {
        raise InvalidPresentation("group has no position")
      }
      let { width, height, .. } = begin_transform(ops, transform)
      let origin = group.child_offset.unwrap_or({ x: Emu(0L), y: Emu(0L), })
      let extent = group.child_extent.unwrap_or(transform.extent)
      let sx = if emu(extent.cx) != 0 { width / emu(extent.cx) } else { 1.0 }
      let sy = if emu(extent.cy) != 0 { height / emu(extent.cy) } else { 1.0 }
      ops.push(
        Transform({
          a: sx,
          b: 0,
          c: 0,
          d: sy,
          e: -emu(origin.x) * sx,
          f: -emu(origin.y) * sy,
        }),
      )
      let context = context.in_frame(transform)
      let (x, y) = context.slide_offset
      let context = {
        ..context,
        pdf_text_metrics: context.pdf_text_metrics && sx == 1 && sy == 1,
        slide_offset: (
          if sx != 0 {
            x / sx - emu(origin.x)
          } else {
            0.0
          },
          if sy != 0 {
            y / sy - emu(origin.y)
          } else {
            0.0
          },
        ),
      }
      for shape in group.children {
        draw_shape(context, shape, ops, depth=depth + 1)
      }
      ops.push(Restore)
    }
    Unknown(_) if shape.is_alternate_content() =>
      // Equations and other markup-compatibility shapes: draw the choice
      // we understand, or the fallback. Skip wrappers we can't read, as
      // before they were part of the shape tree.
      if shape.resolve_alternate_content() is Some(resolved) {
        draw_shape(context, resolved, ops, depth=depth + 1)
      }
    Connector(connector) => {
      if connector.effects is Some(effects) &&
        effects != @oxml.EffectList::empty() {
        approximate(
          context,
          "connector effects in \{context.part}, object \{connector.id}",
        )
      }
      guard connector.transform is Some(transform) else {
        raise InvalidPresentation("connector \{connector.id} has no position")
      }
      let box = begin_transform(ops, transform)
      let { width, height, .. } = box
      let stroke = styled_stroke(context, connector.extension, connector.stroke)
      let subpaths = connector_subpaths(
        context,
        connector.geometry,
        width,
        height,
        connector.id,
      )
      for subpath in subpaths {
        let (segments, _, stroke_enabled) = subpath
        if stroke_enabled {
          paint_path(context, ops, box, segments, None, stroke)
        }
      }
      ops.push(Restore)
    }
    GraphicFrame(frame) =>
      match frame.content {
        TableContent(table) => draw_table(context, frame, table, ops)
        _ => draw_frame_preview(context, frame, ops, depth)
      }
    Unknown(element) =>
      raise Unsupported(
        "unimplemented shape \{element.name.local_name} in \{context.part}",
      )
  }
}
