///|
priv struct TextStyle {
  font : @pagelayout.FontSpec
  face : @fonts.FaceMetrics
  size : Double
  spacing : Double
  color : @pagelayout.Color
  alpha : Double
  underline : Bool
  language : String
  source : @slide.RunProperties
  calibri_layout : Bool
  marker_layout : Bool
  math_role : TextRole
}

///|
priv struct TextSpan {
  start : Int32
  end : Int32
  style : TextStyle
  equation : MathBox?
}

///|
priv struct MeasuredRun {
  text : String
  style : TextStyle
  advances : Array[Double]
}

///|
priv struct TextLine {
  baseline : Double
  x : Double
  text : String
  range : @linebreak.LineRange
  advances : Array[Double]
  spans : Array[TextSpan]
  end_adjustments : Array[Double]
  visible_end : Int32
  justified : Bool
  bullet : (Array[MeasuredRun], Double)?
}

///|
priv struct KerningState {
  mut previous : (Int32, TextStyle, Int32)?
}

///|
/// Invisible zero-width format controls (ZWSP/ZWNJ/ZWJ, word joiner,
/// directional marks, variation selectors, soft hyphen, BOM) carry no
/// horizontal advance when a font lacks an explicit zero-width glyph for them.
fn is_zero_width_format(code : Int32) -> Bool {
  code == 0x00AD ||
  (code >= 0x200B && code <= 0x200F) ||
  code == 0x2060 ||
  (code >= 0xFE00 && code <= 0xFE0F) ||
  code == 0xFEFF ||
  (code >= 0xE0100 && code <= 0xE01EF)
}

///|
/// Symbols and emoji rendered by system fallback fonts (Misc Technical, Misc
/// Symbols, Dingbats, Misc Symbols and Arrows, and SMP emoji blocks) are
/// typically full-em wide, wider than a Latin face's `.notdef` box.
fn is_wide_missing_symbol(code : Int32) -> Bool {
  (code >= 0x2300 && code <= 0x23FF) ||
  (code >= 0x2600 && code <= 0x27BF) ||
  (code >= 0x2B00 && code <= 0x2BFF) ||
  (code >= 0x1F000 && code <= 0x1FAFF)
}

///|
/// When an unknown family falls through to the generic default (`Carlito`),
/// refine the bundled substitute using the run's GDI `pitchFamily` hint when
/// present (fixed pitch or modern -> monospace, roman -> serif, swiss -> sans).
fn resolve_bundled_family(family : String, font : @slide.TextFont?) -> String {
  let resolved = @fonts.resolve_family(family)
  if resolved != "Carlito" {
    return resolved
  }
  let lower = family.to_lower()
  if lower == "cambria math" {
    return "Liberation Serif"
  }
  if lower == "carlito" || lower == "calibri" || lower == "calibri light" {
    return resolved
  }
  match font.bind(f => f.pitch_family) {
    Some(pf) if pf >= 0 && pf <= 0x5F =>
      if (pf & 0x03) == 1 || (pf & 0xF0) == 0x30 {
        "Liberation Mono"
      } else if (pf & 0xF0) == 0x10 {
        "Liberation Serif"
      } else if (pf & 0xF0) == 0x20 {
        "Liberation Sans"
      } else {
        resolved
      }
    _ => resolved
  }
}

///|
fn is_link(properties : @slide.RunProperties) -> Bool {
  properties.hyperlink_click is Some(_) ||
  properties.hyperlink_action is Some(_) ||
  properties.hyperlink_target is Some(_)
}

///|
fn text_paint(
  context : SlideContext,
  properties : @slide.RunProperties,
) -> (@pagelayout.Color, Double) raise {
  if is_link(properties) && properties.hyperlink_color != Some(HlinkColorText) {
    if context.theme is Some(_) {
      return color(context, @oxml.Color::scheme(Hlink))
    }
    return ({ r: 0, g: 0, b: 255, }, 1.0)
  }
  match properties.fill {
    Some(NoFill) => (@pagelayout.black, 0.0)
    // The run colour is also used for decorations. Its actual fill is
    // painted in glyph space once placement and advances are known.
    Some(PatternFill(pattern)) => color(context, pattern.fg)
    Some(GradientFill(gradient)) if gradient.stops.get(0) is Some(stop) =>
      color(context, stop.color)
    // An approximated fill without a usable color keeps the text visible.
    Some(fill) => fill_color(context, fill).unwrap_or((@pagelayout.black, 1.0))
    None => (@pagelayout.black, 1.0)
  }
}

///|
#derive(Eq)
priv enum TextRole {
  Ordinary
  Equation
  EquationScript(Int32)
  EquationFence(Int32)
  DisplayIntegral
}

///|
fn text_style(
  context : SlideContext,
  properties : @slide.RunProperties,
  cjk : Bool,
  codepoint~ : Int32 = 32,
  role~ : TextRole = Ordinary,
  fitted~ : Bool = false,
) -> TextStyle raise {
  if properties.underline is Some(kind) && kind != UlNone && kind != UlSingle {
    approximate(context, "underline style in \{context.part}")
  }
  if properties.text_effects is Some(effects) &&
    effects !=
    (match effects.glow {
      Some(glow) => @oxml.EffectList::empty().with_glow(glow)
      None => @oxml.EffectList::empty()
    }) {
    approximate(context, "text effects in \{context.part}")
  }
  let source_font = if cjk {
    match properties.east_asian {
      Some(_) as font => font
      None => properties.latin
    }
  } else {
    match properties.latin {
      Some(_) as font => font
      None => properties.east_asian
    }
  }
  let raw_family = source_font
    .map(font => font.typeface)
    .unwrap_or(if context.theme is Some(_) { "+mn-lt" } else { "Arial" })
  let hint_font = if raw_family.has_prefix("+") { None } else { source_font }
  let family = if raw_family.has_prefix("+") {
    context.theme
    .map(theme => {
      let resolved = theme.font_scheme.resolve_typeface(raw_family)
      if resolved != "" || !cjk {
        return resolved
      }
      let collection = if raw_family.has_prefix("+mj") {
        theme.font_scheme.major_font
      } else {
        theme.font_scheme.minor_font
      }
      let script = if (codepoint >= 0x3040 && codepoint <= 0x30ff) ||
        (codepoint >= 0x31f0 && codepoint <= 0x31ff) {
        "Jpan"
      } else if (codepoint >= 0xac00 && codepoint <= 0xd7af) ||
        (codepoint >= 0x1100 && codepoint <= 0x11ff) {
        "Hang"
      } else if properties.lang.has_prefix("zh-TW") ||
        properties.lang.has_prefix("zh-HK") ||
        properties.lang.has_prefix("zh-MO") {
        "Hant"
      } else {
        "Hans"
      }
      collection.typeface_for_script(script)
    })
    .unwrap_or(raw_family)
  } else {
    raw_family
  }
  let fonts = context.fonts.catalog
  let mut primary_family = family
  let mut substitute_math = false
  let mut substitute_georgia = false
  if !fonts.is_registered(primary_family) &&
    !@fonts.bundled_families().contains(primary_family) {
    let fallback = context.font_fallbacks
      .get(family)
      .unwrap_or([])
      .iter()
      .find_first(candidate => {
        fonts.is_registered(candidate) ||
        @fonts.bundled_families().contains(candidate)
      })
    primary_family = match fallback {
      Some(family) => family
      // Fontworks' Klee One retains Klee's full-width ideographs. Use an
      // available program for both measurement and embedding, with the
      // same glyph fallback checks as any caller-selected family.
      None if context.allow_bundled_fallbacks &&
        family.to_lower() == "klee" &&
        fonts.is_registered("Klee One") => "Klee One"
      None if context.allow_bundled_fallbacks => {
        substitute_math = role != Ordinary &&
          family.to_lower().has_suffix("math")
        substitute_georgia = role == Ordinary && family.to_lower() == "georgia"
        resolve_bundled_family(family, hint_font)
      }
      None => raise MissingFont(family)
    }
  }

  let bold = properties.bold.unwrap_or(false)
  let italic = properties.italic.unwrap_or(false)
  let mut face = fonts.face(primary_family, bold~, italic~)
  if substitute_georgia && !cjk {
    let serif = context.fonts.supplement(SerifSubstitute, bold~, italic~)
    if serif.has_char(codepoint) {
      face = serif
    }
  }
  let triangle = role == Ordinary &&
    codepoint is (0x25b6..<=0x25b9 | 0x25c0..<=0x25c3)
  if codepoint != 10 && (substitute_math || !face.has_char(codepoint)) {
    for candidate in context.font_fallbacks.get(family).unwrap_or([]) {
      if !fonts.is_registered(candidate) &&
        !@fonts.bundled_families().contains(candidate) {
        continue
      }
      let fallback = fonts.face(candidate, bold~, italic~)
      if fallback.has_char(codepoint) {
        face = fallback
        break
      }
    }
    // Keep explicit faces and fallback lists first. Prefer one consistent
    // symbol face over mixed CJK and Latin substitutes for a missing math font.
    if (substitute_math || !face.has_char(codepoint)) &&
      role != Ordinary &&
      context.allow_bundled_fallbacks {
      let symbols = context.fonts.math_face(role, codepoint, italic~)
      if symbols.has_char(codepoint) {
        face = symbols
      }
    }
    if !face.has_char(codepoint) && cjk {
      face = fonts.cjk_fallback(bold~, italic~)
    }
    if !face.has_char(codepoint) && context.allow_bundled_fallbacks {
      // Preserve the user's fallback list first. If the corresponding
      // Office symbol face was supplied, use its actual glyph advances.
      let preferred = if triangle {
        Some("Segoe UI Symbol")
      } else if codepoint is (0x10330..<=0x1034f) {
        Some("Segoe UI Historic")
      } else {
        None
      }
      if preferred is Some(name) &&
        fonts.registered_face(name) is Some(symbols) &&
        symbols.metrics.has_char(codepoint) {
        face = symbols.metrics
      }
    }
    if !face.has_char(codepoint) && context.allow_bundled_fallbacks {
      for candidate in @fonts.bundled_families() {
        let fallback = fonts.face(candidate, bold~, italic~)
        if fallback.has_char(codepoint) {
          face = fallback
          break
        }
      }
      if !face.has_char(codepoint) {
        let symbols = match codepoint {
          0x10330..<=0x1034f => Some(GothicSymbols)
          _ if triangle => Some(TextMarkers)
          0x25a0..<=0x25ff => Some(MathSymbols)
          _ => None
        }
        if symbols is Some(family) {
          let extra = context.fonts.supplement(family)
          if extra.has_char(codepoint) {
            face = extra
          }
        }
      }
    }
  }
  let mut math_role = Ordinary
  if role != Ordinary &&
    family == "Cambria Math" &&
    face.family == family &&
    !face.italic &&
    !face.bold &&
    context.fonts.cambria is Some(_) {
    if context.fonts.equation_face(role, codepoint, italic) is Some(variant) {
      face = variant
      math_role = role
    } else {
      math_role = Equation
    }
  }
  if face.family != family && math_role == Ordinary {
    context.font_substitutions[family + " → " + face.family] = ()
  }
  let (color, alpha) = text_paint(context, properties)
  // These substitutions use the same advance grid as the authored face.
  // Retain the preferred name for SVG viewers when the application did
  // not supply a face or choose a fallback chain.
  let prefer_local = (
      (cjk && face.family == "Noto Sans SC") ||
      (
        family.to_lower() is ("calibri" | "calibri light") &&
        face.family == "Carlito"
      )
    ) &&
    family != face.family &&
    @fonts.resolve_family(family) == face.family &&
    !fonts.is_registered(family) &&
    !fonts.is_registered(face.family) &&
    !context.font_fallbacks.contains(family)
  // Apply the same line grid and pair threshold when the presentation
  // provides Calibri. Advances and kerning still come from the selected face.
  let calibri_layout = family.to_lower() is ("calibri" | "calibri light") &&
    (
      face.family == family ||
      (face.family == "Carlito" && !fonts.is_registered(face.family))
    )
  // Fit the base em before deriving scripts. Keep ordinary fractional sizes.
  let nominal = properties.font_size.map(size => size.value()).unwrap_or(18.0)
  let properties = if calibri_layout && fitted && nominal >= 1 {
    properties.with_font_size(Pt(nominal.round()))
  } else {
    properties
  }
  let size = properties.font_size.map(size => size.value()).unwrap_or(18.0)
  let size = if properties.baseline is Some(shift) && shift.value() != 0 {
    if calibri_layout {
      size * 2 / 3
    } else {
      size * 0.65
    }
  } else {
    size
  }
  {
    math_role,
    font: if math_role != Ordinary ||
      face.family
      is (MathSymbols
      | MathScript
      | MathNestedDigits
      | MathDisplay
      | GothicSymbols
      | TextMarkers) {
      { family: face.family, bold: face.bold, italic: face.italic, }
    } else {
      { family: if prefer_local { family } else { face.family }, bold, italic, }
    },
    face,
    calibri_layout,
    marker_layout: face.family == TextMarkers ||
    (triangle && face.family == "Segoe UI Symbol" && family != face.family),
    size,
    spacing: properties.character_spacing
    .map(spacing => spacing.value())
    .unwrap_or(0.0),
    color,
    alpha,
    underline: match properties.underline {
      Some(kind) => kind != UlNone
      None => is_link(properties)
    },
    language: properties.lang,
    source: properties,
  }
}

///|
fn append_text(
  context : SlideContext,
  builder : StringBuilder,
  spans : Array[TextSpan],
  advances : Array[Double],
  end_adjustments : Array[Double],
  text : String,
  properties : @slide.RunProperties,
  kerning : KerningState,
  fitted~ : Bool,
) -> Unit raise {
  let small_caps = properties.caps == Some(CapsSmall)
  let text = if properties.caps == Some(CapsAll) {
    text.to_upper()
  } else {
    text
  }
  // Tab stops are not laid out; a tab is approximated by one space.
  let text = if text.contains("\t") {
    approximate(context, "text tab stops in \{context.part}")
    text.replace_all(old="\t", new=" ")
  } else {
    text
  }
  let mut active_style : TextStyle? = None
  let mut active_cjk = false
  let mut active_offset = advances.length()
  fn flush_span() {
    if active_style is Some(style) && advances.length() > active_offset {
      spans.push({
        start: active_offset,
        end: advances.length(),
        style,
        equation: None,
      })
    }
    active_offset = advances.length()
  }
  fn append_glyph(ch : Char, small : Bool) -> Unit raise {
    let code = ch.to_int()
    let is_cjk = @linebreak.is_cjk(code)
    let resolved = text_style(
      context,
      properties,
      is_cjk,
      codepoint=code,
      fitted~,
    )
    let resolved = if small {
      { ..resolved, size: resolved.size * 0.8, }
    } else {
      resolved
    }
    let missing = code != 10 && !resolved.face.has_char(code)
    if missing && is_zero_width_format(code) && context.skip_unsupported {
      // Omit unmapped zero-width format controls so they neither inject extra
      // SVG `x` coordinates / span breaks nor overlay `.notdef` boxes in PDF.
      kerning.previous = None
      return
    }
    if missing {
      if context.skip_unsupported {
        approximate(
          context,
          "missing glyph U+\{code.to_string(radix=16)} in \{resolved.font.family} in \{context.part}",
        )
      } else {
        raise MissingFont(
          "\{resolved.font.family} lacks U+\{code.to_string(radix=16)}",
        )
      }
    }
    let style = match active_style {
      Some(current) if current.font == resolved.font &&
        current.size == resolved.size &&
        current.marker_layout == resolved.marker_layout &&
        active_cjk == is_cjk => current
      _ => {
        flush_span()
        active_style = Some(resolved)
        active_cjk = is_cjk
        resolved
      }
    }
    let glyph_index = advances.length()
    if code == 10 {
      kerning.previous = None
    } else {
      if kerning.previous is Some((previous, previous_style, previous_index)) &&
        previous_style.font == style.font &&
        previous_style.size == style.size &&
        style.kerning_enabled() &&
        previous_style.kerning_enabled() {
        let adjustment = style.pair_adjustment(previous, code)
        advances[previous_index] += adjustment
        let previous_end = previous_index +
          (if previous > 0xffff { 1 } else { 0 })
        end_adjustments[previous_end] += adjustment
      }
      kerning.previous = Some((code, style, glyph_index))
    }
    builder.write_char(ch)
    advances.push(
      if code == 10 {
        0.0
      } else {
        let raw_advance = style.face.advance_pt(code, style.size)
        let measured = if missing && is_wide_missing_symbol(code) {
          @cmp.maximum(raw_advance, style.size)
        } else {
          raw_advance
        }
        pptx_advance(measured) + style.spacing
      },
    )
    if code > 0xffff {
      end_adjustments.push(0.0)
      end_adjustments.push(style.spacing)
      advances.push(0.0)
    } else {
      end_adjustments.push(if code == 10 { 0.0 } else { style.spacing })
    }
  }
  for ch in text {
    if small_caps {
      let original = ch.to_string()
      let upper = original.to_upper()
      for mapped in upper {
        append_glyph(mapped, upper != original)
      }
    } else {
      append_glyph(ch, false)
    }
  }
  flush_span()
}

///|
priv struct LineMetrics {
  ascent : Double
  descent : Double
  leading : Double
  nominal : Bool
}

///|
/// The bundled substitutes cover much larger character sets than the
/// requested Office faces. Their extreme ink extents should not enlarge
/// highlights or displace adjacent Latin text.
fn TextStyle::line_metrics(
  self : TextStyle,
  ink~ : Bool = false,
  fitted~ : Bool = false,
  compatible~ : Bool = false,
) -> LineMetrics {
  let size = if !ink &&
    (
      (self.source.baseline is Some(offset) && offset.value() != 0) ||
      self.source.caps == Some(CapsSmall)
    ) {
    self.source.font_size.map(size => size.value()).unwrap_or(18)
  } else {
    self.size
  }
  // Non-Latin substitutes may use different ink and fitted line metrics.
  let em = if fitted && size >= 1 { size.round() } else { size }
  if compatible {
    // Compatibility spacing uses the requested em, including on empty
    // lines and lines rendered entirely by a script fallback. Use the
    // base Latin face for the baseline even when it lacks those glyphs.
    let ascent = if self.source.latin is Some({ typeface: "Arial", .. }) {
      em
    } else {
      0.94 * em
    }
    let leading = 1.2 * em
    return { ascent, descent: leading - ascent, leading, nominal: true, }
  }
  let (ascent, descent, leading) = match self.face.family {
    "Noto Sans SC" | "Klee" | "Klee One" | "簡宋" | "SimSong" =>
      (0.92 * em, 0.2 * em, 1.2 * em)
    // A substituted directional mark must not impose the extents of
    // the entire symbol font on a line of ordinary text.
    _ if self.marker_layout => (0.96 * em, 0.25 * em, 1.2 * em)
    _ if self.calibri_layout && self.face.ascender > self.face.descender => {
      // Fit the hhea ascent/descent ratio into Office's 1.2 em line box.
      let asc = self.face.ascent_pt(em)
      let leading = 1.2 * em
      let ascent = leading * asc / (asc - self.face.descent_pt(em))
      (ascent, leading - ascent, leading)
    }
    "Carlito" | GothicSymbols =>
      (
        @cmp.minimum(self.face.ascent_pt(em), 0.94 * em),
        -self.face.typographic_descent_pt(em),
        1.2 * em,
      )
    "Liberation Sans" | "Arial" => (em, 0.2 * em, 1.16 * em)
    SerifSubstitute | "Georgia" => (0.9 * em, 0.26 * em, 1.2 * em)
    _ =>
      return {
        ascent: self.face.ascent_pt(size),
        descent: -self.face.typographic_descent_pt(size),
        leading: self.face.typographic_line_height_pt(size),
        nominal: false,
      }
  }
  { ascent, descent, leading, nominal: true, }
}

///|
fn spacing_value(
  source : @slide.TextSpacing?,
  size : Double,
  default : Double,
) -> Double {
  match source {
    Some(Points(value)) => {
      let pts = value.value()
      if pts.is_nan() || pts.is_inf() {
        default
      } else {
        pts
      }
    }
    Some(Percent(value)) => {
      let pts = size * value.value() / 100.0
      if pts.is_nan() || pts.is_inf() {
        default
      } else {
        pts
      }
    }
    None => default
  }
}

///|
/// Wrapping depends on width, while vertical anchoring needs the final
/// frame height. Automatic table rows can reuse the same measured lines.
priv struct MeasuredText {
  lines : Array[TextLine]
  has_highlights : Bool
  top : Double
  height : Double
  trailing_leading : Double
  anchor : Double
}

///|
fn draw_text(
  context : SlideContext,
  body : @slide.TextBody,
  width : Double,
  height : Double,
  ops : Array[@pagelayout.GraphicOp],
) -> Unit raise {
  measure_text(context, body, width).paint(context, height, ops)
}

///|
fn measure_text(
  context : SlideContext,
  body : @slide.TextBody,
  width : Double,
) -> MeasuredText raise {
  let properties = body.body_properties.unwrap_or(
    @slide.BodyProperties::default(),
  )
  if properties.rotation is Some(angle) && angle.degrees() != 0 {
    raise Unsupported("text-body rotation in \{context.part}")
  }
  if properties.vertical_text is Some(kind) && kind != VertHorz {
    raise Unsupported("vertical text in \{context.part}")
  }
  // normAutofit stores the result of fitting, not a target font size.
  // spAutoFit keeps the authored size and lets the text exceed the frame.
  let (scale, reduction) = match properties.auto_fit {
    Some(NormAutoFit(scale, reduction)) => {
      let factor = scale.value() / 100.0
      let shrink = reduction.value() / 100.0
      guard factor > 0 && factor <= 1 && shrink >= 0 && shrink <= 1 else {
        raise InvalidPresentation("invalid text auto-fit in \{context.part}")
      }
      (factor, shrink)
    }
    _ => (1.0, 0.0)
  }
  fn scaled(source : @slide.RunProperties) -> @slide.RunProperties {
    if scale == 1 {
      return source
    }
    source.with_font_size(
      Pt(scale * source.font_size.map(size => size.value()).unwrap_or(18)),
    )
  }
  let counter = ListCounter::{ levels: Array::make(9, None), }
  let left = properties.left_inset.map(emu).unwrap_or(7.2)
  let right = properties.right_inset.map(emu).unwrap_or(7.2)
  let top = properties.top_inset.map(emu).unwrap_or(3.6)
  let bottom = properties.bottom_inset.map(emu).unwrap_or(3.6)
  let mut y = 0.0
  let placed : Array[TextLine] = []
  let mut trailing_leading = 0.0
  let mut has_highlights = false
  for paragraph_index, paragraph in body.paragraphs {
    let builder = StringBuilder()
    let spans : Array[TextSpan] = []
    let advances : Array[Double] = []
    let end_adjustments : Array[Double] = []
    let kerning = KerningState::{ previous: None, }
    let mut has_equations = false
    for content in paragraph.content {
      match content {
        RunContent(run) =>
          append_text(
            context,
            builder,
            spans,
            advances,
            end_adjustments,
            run.text,
            scaled(run.properties),
            kerning,
            fitted=scale < 1,
          )
        FieldContent(field) =>
          append_text(
            context,
            builder,
            spans,
            advances,
            end_adjustments,
            context.fields.text(context.slide, field),
            scaled(field.properties),
            kerning,
            fitted=scale < 1,
          )
        MathContent(math) => {
          let equation = layout_equation(context, math, paragraph, scale)
          guard equation.first_style() is Some(style) else { continue }
          // One object replacement character gives the line breaker a single
          // measured advance. Only the equation's glyphs reach the page.
          kerning.previous = None
          has_equations = true
          let start = advances.length()
          builder.write_char('\u{fffc}')
          advances.push(equation.width)
          end_adjustments.push(0.0)
          spans.push({ start, end: start + 1, style, equation: Some(equation), })
        }
        Break(properties) =>
          append_text(
            context,
            builder,
            spans,
            advances,
            end_adjustments,
            "\n",
            scaled(properties),
            kerning,
            fitted=scale < 1,
          )
      }
    }
    let text = builder.to_string()
    if spans.is_empty() && paragraph.end_run_properties is None {
      continue
    }
    let end_style = match paragraph.end_run_properties {
      Some(properties) =>
        text_style(context, scaled(properties), false, fitted=scale < 1)
      None if has_equations =>
        spans
        .iter()
        .find_first(span => span.equation is None)
        .unwrap_or(spans[0]).style
      None => spans[spans.length() - 1].style
    }
    if spans.iter().any(s => s.style.source.highlight is Some(_)) {
      has_highlights = true
    }
    let p = paragraph.properties
    if p.rtl is Some(true) {
      raise Unsupported("right-to-left paragraph in \{context.part}")
    }
    match p.alignment {
      None | Some(AlignLeft | AlignCenter | AlignRight | AlignJustify) => ()
      _ => approximate(context, "paragraph justification in \{context.part}")
    }
    let margin = p.margin_left.map(emu).unwrap_or(0.0)
    let indent = p.indent.map(emu).unwrap_or(0.0)
    let available = width -
      left -
      right -
      margin -
      p.margin_right.map(emu).unwrap_or(0.0)
    let has_bullet = p.bullet is Some(Char(_) | AutoNum(_, _) | Picture(_))
    let bullet = match (counter.marker(context, p), spans.get(0)) {
      (Some(marker), Some(span)) => {
        let runs = bullet_runs(context, p, span.style.source, marker)
        if runs.is_empty() {
          None
        } else {
          Some((runs, left + margin + indent))
        }
      }
      _ => None
    }
    // A hanging indent usually reserves the marker's entire width. Producers
    // can also omit the indent altogether, so account for any overhang.
    let text_indent = match bullet {
      Some((runs, _)) => {
        let mut marker_width = 0.0
        for run in runs {
          for advance in run.advances {
            marker_width += advance
          }
        }
        @cmp.maximum(0.0, indent + marker_width)
      }
      None if has_bullet => 0.0
      None => indent
    }
    let lines = if properties.wrap is Some(WrapNone) {
      @linebreak.break_lines(text, advances, 1.0e15, 1.0e15, line_end_adjustment=end => {
        end_adjustments.get(end - 1).unwrap_or(0.0)
      })
    } else {
      @linebreak.break_lines(
        text,
        advances,
        available - text_indent,
        available,
        line_end_adjustment=end => end_adjustments.get(end - 1).unwrap_or(0.0),
        break_opportunity=(text, index) => {
          pptx_break_at(context, text, index, spans)
        },
      )
    }
    // A terminal break starts a final empty line. The shared line breaker
    // consumes separators and intentionally leaves that decision to callers.
    if text.has_suffix("\n") {
      lines.push({ start: text.length(), end: text.length(), width_pt: 0.0, })
    }
    let mut next_span = 0
    for index, range in lines {
      // Use only visible runs to size this line. endParaRPr formats the
      // paragraph mark and empty lines, not every line of a mixed-size run.
      while next_span < spans.length() && spans[next_span].end <= range.start {
        next_span += 1
      }
      // An explicit point height overrides compatibility spacing.
      let compatible = properties.compatible_line_spacing == Some(true) &&
        !(p.line_spacing is Some(Points(_)))
      let mut on_grid = !has_equations
      let mut math_em = 0.0
      let mut ascent = 0.0
      let mut descent = 0.0
      let mut natural_height = 0.0
      for i in next_span..<spans.length() {
        let span = spans[i]
        if span.start >= range.end {
          break
        }
        if span.equation is Some(box) {
          if box.first_style() is Some(first) &&
            (first.face.family == MathSymbols || first.math_role == Equation) &&
            first.source.latin is Some({ typeface: "Cambria Math", .. }) {
            math_em = @cmp.maximum(math_em, first.size)
          }
          continue
        }
        // Exporters use a zero-width run to terminate an OMML label. Its
        // unrelated fallback font must not set the height of that label.
        if has_equations &&
          text[span.start:span.end]
          .iter()
          .all(c => is_zero_width_format(c.to_int())) {
          continue
        }
        on_grid = on_grid &&
          (compatible || span.style.calibri_layout || span.style.marker_layout)
        let metrics = span.style.line_metrics(fitted=scale < 1, compatible~)
        descent = @cmp.maximum(descent, metrics.descent)
        ascent = @cmp.maximum(ascent, metrics.ascent)
        natural_height = @cmp.maximum(natural_height, metrics.leading)
      }
      let math_label = natural_height <= 0 && math_em >= 1
      if math_label {
        // Use the nominal line for a standalone inline expression. A tall
        // fraction or a script still expands it through the actual box below.
        natural_height = 1.2 * math_em
        ascent = 0.94 * math_em
        descent = natural_height - ascent
      } else if natural_height <= 0 {
        // An equation owns its own ascent/descent. Its first glyph can
        // be a display-size integral with a separate font line gap.
        let mark = if range.start < text.length() &&
          next_span < spans.length() &&
          spans[next_span].equation is None {
          spans[next_span].style
        } else {
          end_style
        }
        on_grid = on_grid && (compatible || mark.calibri_layout)
        let metrics = mark.line_metrics(fitted=scale < 1, compatible~)
        descent = metrics.descent
        ascent = metrics.ascent
        natural_height = metrics.leading
      }
      let requested = spacing_value(
        p.line_spacing,
        natural_height,
        natural_height,
      )
      let (line_height, baseline_offset) = match p.line_spacing {
        Some(Points(_)) => {
          let exact = requested * scale
          // Exact boxes include the paragraph mark's descent. A fallback
          // face can have an unrelated descender, so preserve the ascent
          // fraction of the nominal box when stretching those lines.
          let end_metrics = end_style.line_metrics(fitted=scale < 1)
          let offset = if on_grid {
            // In a custom line box Calibri uses its OS/2 typographic
            // ascent (3/4 em), rather than the hhea proportion.
            exact * 0.75
          } else if end_metrics.nominal && natural_height > 0 {
            exact * @cmp.minimum(1.0, ascent / natural_height)
          } else {
            exact - @cmp.maximum(descent, end_metrics.descent)
          }
          (exact, offset)
        }
        _ => {
          let height = @cmp.maximum(0.0, requested - reduction * natural_height)
          let top = if math_label {
            (requested * ascent / natural_height).round()
          } else if natural_height > 0 {
            requested * ascent / natural_height
          } else {
            ascent
          }
          if on_grid &&
            (
              reduction > 0 ||
              (
                p.line_spacing is Some(Percent(spacing)) &&
                spacing.value() != 100
              )
            ) {
            (height, height * 0.75)
          } else {
            (height, top + height - requested)
          }
        }
      }
      if index == 0 && paragraph_index > 0 {
        y += spacing_value(p.space_before, natural_height, 0.0)
      }
      let first_indent = if index == 0 { text_indent } else { 0.0 }
      let slack = available - first_indent - range.width_pt
      let align_offset = match p.alignment {
        Some(AlignCenter) => slack / 2.0
        Some(AlignRight) => slack
        _ => 0.0
      }
      let x = left + margin + first_indent + align_offset
      let bullet = if index == 0 { bullet } else { None }
      let mut visible_end = range.end
      while visible_end > range.start && text[visible_end - 1] == ' ' {
        visible_end -= 1
      }
      // Only soft wraps are justified. All breaks are final now, so the
      // disjoint line ranges can share the paragraph's adjusted advances.
      let justified = p.alignment is Some(AlignJustify) &&
        range.end < text.length() &&
        text[range.end] != '\n'
      if justified {
        justify_line(
          context,
          text,
          spans,
          advances,
          end_adjustments,
          range.start,
          visible_end,
          slack,
        )
      }
      // Enlarge just the line containing the equation. An explicitly fixed
      // line height still positions its baseline as specified by the author.
      let mut above = 0.0
      let mut below = 0.0
      if has_equations && !(p.line_spacing is Some(Points(_))) {
        for span in spans {
          if span.start >= range.start &&
            span.start < range.end &&
            span.equation is Some(equation) {
            above = @cmp.maximum(above, equation.ascent - baseline_offset)
            below = @cmp.maximum(
              below,
              equation.descent - (line_height - baseline_offset),
            )
          }
        }
      }
      // Snap the baseline in text-frame coordinates. Carry full precision
      // into the next line so fractional leading cannot accumulate drift.
      let baseline = y + above + baseline_offset
      placed.push({
        end_adjustments,
        visible_end,
        justified,
        baseline: if on_grid {
          baseline.round()
        } else {
          baseline
        },
        x,
        text,
        range,
        advances,
        spans,
        bullet,
      })
      // Interline spacing below the final descender is not part of the
      // cell's content. Preserve it between lines and for fixed frames.
      trailing_leading = if line_height > natural_height &&
        p.line_spacing is Some(Percent(_)) &&
        !has_equations {
        @cmp.maximum(0.0, line_height - baseline_offset - descent)
      } else {
        0.0
      }
      y += above + line_height + below
      if index + 1 == lines.length() &&
        paragraph_index + 1 < body.paragraphs.length() {
        y += spacing_value(p.space_after, natural_height, 0.0)
      }
    }
  }
  {
    lines: placed,
    has_highlights,
    top,
    height: top + y + bottom,
    trailing_leading,
    anchor: match properties.anchor {
      Some(AnchorCenter) => 0.5
      Some(AnchorBottom) => 1.0
      _ => 0.0
    },
  }
}

///|
fn MeasuredText::paint(
  self : MeasuredText,
  context : SlideContext,
  height : Double,
  ops : Array[@pagelayout.GraphicOp],
) -> Unit raise {
  let shift_y = self.top + (height - self.height) * self.anchor
  let { lines: placed, has_highlights, .. } = self
  // Paint all highlights first. Glyphs can overhang the next run, even
  // across a font change in the middle of a highlighted word.
  let foreground = if has_highlights { [] } else { ops }
  for line in placed {
    let baseline = shift_y + line.baseline
    // Native text lines have a frame-relative, whole-point baseline
    // before the device grid is applied. Keep the measured baseline for
    // the decoration paths and for inline math boxes with their own axis.
    let dy = if context.pdf_text_metrics &&
      !line.spans
      .iter()
      .any(span => {
        span.equation is Some(_) &&
        span.start < line.range.end &&
        span.end > line.range.start
      }) {
      line.baseline.round() - line.baseline
    } else {
      0.0
    }
    if line.bullet is Some((runs, bullet_x)) {
      let mut bx = bullet_x
      for run in runs {
        draw_measured_run(
          context,
          foreground,
          run,
          bx,
          context.pdf_baseline(baseline + dy),
        )
        for advance in run.advances {
          bx += advance
        }
      }
    }
    let mut x = line.x
    for span in line.spans {
      let start = if span.start > line.range.start {
        span.start
      } else {
        line.range.start
      }
      let end = if span.end < line.range.end {
        span.end
      } else {
        line.range.end
      }
      if end <= start {
        continue
      }
      if span.equation is Some(equation) {
        equation.draw(context, foreground, x, baseline)
        x += equation.width
        continue
      }
      let text = line.text[start:end].to_owned()
      let advances = line.advances[start:end].to_owned()
      let tail = line.visible_end - 1
      if tail >= start && tail < end {
        let lead = if line.text[tail].to_int() >= 0xDC00 &&
          line.text[tail].to_int() <= 0xDFFF {
          tail - 1
        } else {
          tail
        }
        advances[lead - start] -= line.end_adjustments[tail]
      }
      let style = span.style
      let baseline = baseline -
        style.source.baseline
        .map(offset => {
          offset.value() *
          style.source.font_size.map(size => size.value()).unwrap_or(18) /
          100.0
        })
        .unwrap_or(0.0)
      // A justified line fills the box before its hanging spaces. Elsewhere
      // underlines can deliberately extend through trailing spaces.
      let run_x = x
      let mut visible_width = 0.0
      for i, advance in advances {
        x += advance
        if start + i < line.visible_end {
          visible_width += advance
        }
      }
      if style.source.highlight is Some(source) {
        draw_highlight(
          context, ops, style, source, run_x, baseline, visible_width,
        )
      }
      draw_measured_run(
        context,
        foreground,
        { text, style, advances, },
        run_x,
        context.pdf_baseline(baseline + dy),
      )
      let width = if line.justified { visible_width } else { x - run_x }
      draw_decorations(
        context,
        foreground,
        style,
        run_x,
        baseline,
        width,
        origin_x=line.x,
        origin_y=shift_y,
      )
    }
  }
  if has_highlights {
    ops.append(foreground)
  }
}

///|
fn draw_highlight(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  style : TextStyle,
  source : @oxml.Color,
  x : Double,
  baseline : Double,
  width : Double,
) -> Unit raise {
  guard width > 0.0 else { return }
  let (background, alpha) = color(context, source) catch {
    Unsupported(detail) => {
      approximate(context, "text highlight with \{detail}")
      return
    }
    error => raise error
  }
  let metrics = style.line_metrics(ink=true)
  // PowerPoint positions the top and bottom of nominal highlight bands
  // on the point grid. Keep partial glyph advances at either edge.
  let upper = baseline - metrics.ascent
  let lower = baseline + metrics.descent
  let (top, height) = if metrics.nominal && lower - upper >= 1 {
    (upper.round(), lower.round() - upper.round())
  } else {
    (upper, metrics.ascent + metrics.descent)
  }
  ops.push(Alpha(alpha, 1.0))
  ops.push(
    Path({
      segments: [Rectangle(x, top, width, height)],
      fill: Some(Solid(background)),
      fill_rule: NonZero,
      stroke: None,
      stroke_style: @pagelayout.StrokeStyle::default(),
    }),
  )
}

///|
fn bullet_runs(
  context : SlideContext,
  paragraph : @slide.ParagraphProperties,
  source : @slide.RunProperties,
  text : String,
) -> Array[MeasuredRun] raise {
  let mut source = source
  if paragraph.bullet_font is Some(BulletFontTypeface(font)) {
    source = {
      ..source,
      latin: Some(font),
      east_asian: Some(font),
      complex_script: Some(font),
    }
  }
  match paragraph.bullet_size {
    Some(BulletSizePercent(scale)) =>
      source = {
        ..source,
        font_size: Some(
          Pt(
            source.font_size.map(size => size.value()).unwrap_or(18) *
            scale.0 /
            100.0,
          ),
        ),
      }
    Some(BulletSizePoints(size)) =>
      source = { ..source, font_size: Some(size), }
    Some(BulletSizeFollowText) | None => ()
  }
  if paragraph.bullet_color is Some(BulletColorOf(color)) {
    source = { ..source, fill: Some(SolidFill(color)), }
  }
  measure_runs(context, source, text)
}

///|
fn measure_runs(
  context : SlideContext,
  source : @slide.RunProperties,
  text : String,
  role~ : TextRole = Ordinary,
  kern~ : Bool = false,
  fractional~ : Bool = false,
) -> Array[MeasuredRun] raise {
  let runs : Array[MeasuredRun] = []
  let mut active_style : TextStyle? = None
  let mut active_cjk = false
  let mut active_text = StringBuilder()
  let mut active_advances : Array[Double] = []
  fn flush_run() {
    if active_style is Some(style) && !active_advances.is_empty() {
      runs.push({
        text: active_text.to_string(),
        style,
        advances: active_advances,
      })
    }
    active_text = StringBuilder()
    active_advances = []
  }
  let mut previous = 0
  let mut i = 0
  while i < text.length() {
    let ch = text.get_char(i).unwrap()
    let code = ch.to_int()
    let step = if code > 0xffff { 2 } else { 1 }
    let is_cjk = @linebreak.is_cjk(code)
    let resolved = text_style(context, source, is_cjk, codepoint=code, role~)
    let missing = !resolved.face.has_char(code)
    if missing && is_zero_width_format(code) && context.skip_unsupported {
      i += step
      continue
    }
    if missing {
      if context.skip_unsupported {
        approximate(
          context,
          "missing glyph U+\{code.to_string(radix=16)} in \{resolved.font.family} in \{context.part}",
        )
      } else {
        let glyph = if role != Ordinary {
          "U+\{code.to_string(radix=16)}"
        } else {
          "a bullet glyph"
        }
        raise MissingFont("\{resolved.font.family} lacks \{glyph}")
      }
    }
    let style = match active_style {
      Some(current) if current.font == resolved.font &&
        current.size == resolved.size &&
        current.marker_layout == resolved.marker_layout &&
        active_cjk == is_cjk => current
      _ => {
        flush_run()
        active_style = Some(resolved)
        active_cjk = is_cjk
        resolved
      }
    }
    if kern && style.kerning_enabled() && !active_advances.is_empty() {
      let index = active_advances.length() -
        (if previous > 0xffff { 2 } else { 1 })
      active_advances[index] += style.pair_adjustment(previous, code)
    }
    previous = code
    active_text.write_char(ch)
    let raw_advance = style.face.advance_pt(code, style.size)
    let measured = if missing && is_wide_missing_symbol(code) {
      @cmp.maximum(raw_advance, style.size)
    } else if missing && role != Ordinary && code >= 0x2100 && code <= 0x214F {
      // Leave room for the system fallback glyph (e.g. ℝ) before a script.
      @cmp.maximum(raw_advance, 0.8 * style.size)
    } else {
      raw_advance
    }
    active_advances.push(
      if fractional {
        measured
      } else {
        pptx_advance(measured)
      },
    )
    if code > 0xffff {
      active_advances.push(0.0)
    }
    i += step
  }
  flush_run()
  runs
}

///|
/// DrawingML uses the presentation's kinsoku setting and the run language.
/// Do not impose Japanese punctuation rules on English-language slide text.
fn pptx_break_at(
  context : SlideContext,
  text : String,
  index : Int32,
  spans : Array[TextSpan],
) -> Bool {
  let dash_break = index > 0 &&
    index < text.length() &&
    text[index - 1] == '—' &&
    text[index] != '—'
  let language = spans
    .iter()
    .find_first(span => span.start <= index && span.end > index)
    .map(span => span.style.language.to_lower())
    .unwrap_or("")
  if context.kinsoku is Some(settings) &&
    (
      language == "" ||
      settings.language == "" ||
      language == settings.language ||
      language.has_prefix(settings.language + "-")
    ) {
    if index > 0 && index < text.length() {
      let next = text.get_char(index)
      let unit = text[index - 1].to_int()
      let previous = text.get_char(
        if unit >= 0xdc00 && unit <= 0xdfff && index >= 2 {
          index - 2
        } else {
          index - 1
        },
      )
      if settings.no_start.iter().any(ch => Some(ch) == next) ||
        settings.no_end.iter().any(ch => Some(ch) == previous) {
        return false
      }
    }
    return @linebreak.can_break_at(text, index, apply_default_kinsoku=false) ||
      dash_break
  }
  @linebreak.can_break_at(
    text,
    index,
    apply_default_kinsoku=language.has_prefix("ja") || language.has_prefix("zh"),
  ) ||
  dash_break
}

///|
fn TextStyle::pair_adjustment(
  self : TextStyle,
  previous : Int32,
  code : Int32,
) -> Double {
  (self.face.kerning_pt(previous, code, self.size) * 100).round() / 100
}

///|
/// Calibri uses Office's 12 pt threshold even in a theme without text
/// styles. Keep explicit thresholds (including zero) intact.
fn TextStyle::kerning_enabled(self : TextStyle) -> Bool {
  match self.source.kerning {
    Some(threshold) => threshold.value() > 0 && self.size >= threshold.value()
    None => self.calibri_layout && self.size >= 12
  }
}

///|
/// PowerPoint rounds intrinsic glyph advances to eighths of a point before
/// applying character spacing. Tracking retains its hundredth-point precision.
/// Keep font sizes and shape geometry at their authored precision.
fn pptx_advance(points : Double) -> Double {
  pptx_round(points, 8)
}

///|
fn pptx_round(value : Double, scale : Double) -> Double {
  let scaled = value * scale
  let rounded = if scaled < 0 {
    (scaled - 0.5).to_int64()
  } else {
    (scaled + 0.5).to_int64()
  }
  rounded.to_double() / scale
}
