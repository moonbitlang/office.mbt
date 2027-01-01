///|
/// Relative to the left edge and baseline, in points. Positive y is down.
/// Keep the pieces in reading order even when scripts share an x coordinate.
priv struct MathBox {
  mut width : Double
  mut ascent : Double
  mut descent : Double
  pieces : Array[(Double, Double, MathPiece)]
}

///|
priv enum MathPiece {
  Glyphs(MeasuredRun)
  Rule((@pagelayout.Color, Double), Double, Double)
}

///|
fn MathBox::empty() -> MathBox {
  { width: 0, ascent: 0, descent: 0, pieces: [], }
}

///|
fn MathBox::first_style(self : MathBox) -> TextStyle? {
  for (_, _, piece) in self.pieces {
    if piece is Glyphs(run) {
      return Some(run.style)
    }
  }
  None
}

///|
fn MathBox::is_display_integral(self : MathBox) -> Bool {
  self.first_style() is Some(style) &&
  (style.font.family == MathDisplay || style.math_role == DisplayIntegral)
}

///|
fn MathBox::single_glyph(self : MathBox) -> (MeasuredRun, Char)? {
  guard self.pieces is [(_, _, Glyphs(run))] &&
    run.text.get_char(0) is Some(ch) &&
    run.text.length() == (if ch.to_int() > 0xffff { 2 } else { 1 }) else {
    return None
  }
  Some((run, ch))
}

///|
fn MathBox::registered_atom(
  self : MathBox,
  context : SlideContext,
) -> (@mathfont.Variants, Int32)? {
  guard self.single_glyph() is Some((run, ch)) &&
    run.style.math_role != Ordinary &&
    context.fonts.cambria is Some(info) &&
    run.style.face.glyph_id(ch.to_int()) is Some(glyph) else {
    return None
  }
  Some((info, glyph))
}

///|
fn MathBox::place(
  self : MathBox,
  child : MathBox,
  x : Double,
  y : Double,
) -> Unit {
  if child.pieces.is_empty() {
    return
  }
  for (dx, dy, piece) in child.pieces {
    self.pieces.push((x + dx, y + dy, piece))
  }
  self.width = @cmp.maximum(self.width, x + child.width)
  self.ascent = @cmp.maximum(self.ascent, child.ascent - y)
  self.descent = @cmp.maximum(self.descent, child.descent + y)
}

///|
fn MathBox::append(self : MathBox, child : MathBox) -> Unit {
  self.place(child, self.width, 0)
}

///|
fn MathBox::draw(
  self : MathBox,
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  left : Double,
  baseline : Double,
) -> Unit raise {
  for (dx, dy, piece) in self.pieces {
    let x = left + dx
    let y = baseline + dy
    match piece {
      // A fallback without native math variants fits fences, large
      // operators and nested scripts by scaling the glyphs to their boxes.
      // Only native math variants use the print em like ordinary text.
      Glyphs(run) =>
        draw_measured_run(
          context,
          ops,
          run,
          x,
          context.pdf_baseline(y),
          preserve_size=run.style.math_role == Ordinary,
        )
      Rule((color, alpha), width, thickness) => {
        ops.push(Alpha(alpha, alpha))
        ops.push(
          Path({
            segments: [MoveTo(x, y), LineTo(x + width, y)],
            fill: None,
            fill_rule: NonZero,
            stroke: Some(Solid(color)),
            stroke_style: {
              ..@pagelayout.StrokeStyle::default(),
              width: Width(thickness),
            },
          }),
        )
      }
    }
  }
}

///|
/// Relation and binary-operator space in eighteenth-em math units.
fn math_operator_space(ch : Char) -> Double {
  match ch {
    '='
    | '≈'
    | '≠'
    | '≥'
    | '≤'
    | '<'
    | '>'
    | '∈'
    | '∉'
    | '→'
    | '←'
    | '↔'
    | '⇒'
    | '⇐'
    | '⇔'
    | '↦' => 5
    '+' | '×' | '÷' | '±' => 4
    _ => 0
  }
}

///|
/// An OMML run is a formatting boundary. A relation can share its run
/// with either operand. Leave identifiers, text and script runs together.
fn math_text(
  context : SlideContext,
  style : MathStyle,
  text : String,
) -> MathBox raise {
  if style.script_depth != 0 || text.length() <= 1 {
    return math_glyphs(context, style, text)
  }
  let result = MathBox::empty()
  let mut start = 0
  let mut i = 0
  for ch in text {
    let next = i + (if ch.to_int() > 0xffff { 2 } else { 1 })
    if math_operator_space(ch) > 0 {
      if i > start {
        result.append(math_glyphs(context, style, text[start:i].to_owned()))
      }
      result.append(math_glyphs(context, style, ch.to_string()))
      start = next
    }
    i = next
  }
  if start == 0 {
    return math_glyphs(context, style, text)
  }
  if start < i {
    result.append(math_glyphs(context, style, text[start:i].to_owned()))
  }
  result
}

///|
/// Map the bundled STIX text cut to Cambria's wider number cells. Keep
/// differential d and punctuation aligned across italic/upright changes.
/// Script figures have separate advances in the generated script face.
fn math_text_advances(run : MeasuredRun, script~ : Bool) -> Unit {
  let size = run.style.size
  let mut i = 0
  for ch in run.text {
    match ch {
      '=' | '+' | '−' | '×' | '÷' | '±' =>
        run.advances[i] = pptx_advance(0.73 * size)
      'ℝ' => run.advances[i] = pptx_advance(0.745 * size)
      '(' | ')' if script => run.advances[i] = pptx_advance(0.365 * size)
      _ if script => ()
      '0'..<='9' | 'd' => run.advances[i] = pptx_advance(0.55 * size)
      ',' => run.advances[i] = pptx_advance(0.20 * size)
      '→' | '←' => run.advances[i] = pptx_advance(15 * size / 18)
      '(' | ')' => run.advances[i] = pptx_advance(7.5 * size / 18)
      _ => ()
    }
    i += if ch.to_int() > 0xffff { 2 } else { 1 }
  }
}

///|
/// OMML formatting boundaries do not change a variable's right bearing
/// or the width of a thin space. Store the advance on the first UTF-16
/// unit of each scalar, matching measure_runs.
fn math_spacing(context : SlideContext, run : MeasuredRun) -> Unit {
  let face = run.style.face
  let size = run.style.size
  let registered = run.style.math_role != Ordinary
  let bundled = face.family is (MathSymbols | MathScript)
  if !bundled && !registered {
    return
  }
  let mut i = 0
  for ch in run.text {
    let cp = ch.to_int()
    if ch == '\u2009' {
      // Three math units, or a sixth of the surrounding em.
      run.advances[i] = if registered {
        pptx_advance(size / 6)
      } else {
        size / 6
      }
    } else if run.style.math_role is (DisplayIntegral | EquationFence(_)) {
      run.advances[i] = face.advance_pt(cp, size)
    } else if bundled && face.italic {
      let target = size * 10 / 18
      let limit = if face.family == MathScript { size / 18 } else { size / 12 }
      run.advances[i] += @cmp.maximum(
        0.0,
        @cmp.minimum(target - run.advances[i], limit),
      )
    } else if registered &&
      face.italic &&
      context.fonts.cambria is Some(info) &&
      face.glyph_id(cp) is Some(id) {
      run.advances[i] += info.italic_correction(id, size)
    }
    i += if cp > 0xffff { 2 } else { 1 }
  }
}

///|
fn math_glyphs(
  context : SlideContext,
  style : MathStyle,
  text : String,
  display_integral~ : Bool = false,
  fence? : Int32,
) -> MathBox raise {
  let box = MathBox::empty()
  let properties = style.properties.with_font_size(Pt(style.em()))
  let gap = if style.script_depth == 0 &&
    text.length() == 1 &&
    text.get_char(0) is Some(ch) {
    style.em() * math_operator_space(ch) / 18
  } else {
    0.0
  }
  box.width = gap
  let role : TextRole = if display_integral {
    DisplayIntegral
  } else if fence is Some(level) {
    EquationFence(level)
  } else if style.script_depth > 0 {
    EquationScript(@cmp.minimum(style.script_depth, 2))
  } else {
    Equation
  }
  for run in measure_runs(context, properties, text, role~) {
    let face = run.style.face
    let size = run.style.size
    if face.family == MathSymbols &&
      !face.italic &&
      properties.latin is Some({ typeface: "Cambria Math", .. }) {
      math_text_advances(run, script=style.script_depth != 0)
    }
    math_spacing(context, run)
    box.pieces.push((box.width, 0, Glyphs(run)))
    // Cambria's hhea covers ordinary text only. The display cut must
    // reserve the hooks, and script boxes use the typographic metrics.
    let (ascent, descent) = match run.style.math_role {
      DisplayIntegral | EquationFence(_) =>
        if context.fonts.cambria is Some(info) &&
          face.glyph_id(run.text[0].to_int()) is Some(glyph) &&
          info.extents(glyph, size) is Some((above, below)) {
          // Leave room beneath the bottom hook for a side limit. The
          // display line supplies the other half of the leading above.
          let gap = if run.style.math_role == DisplayIntegral {
            info.leading(size).unwrap_or(0.0)
          } else {
            0.0
          }
          (above + gap / 2, below + gap)
        } else {
          (face.ascent_pt(size), -face.typographic_descent_pt(size))
        }
      Equation | EquationScript(_) =>
        (
          face.typo_ascender.to_double() * size / face.units_per_em.to_double(),
          -face.typographic_descent_pt(size),
        )
      // Keep the replaced face's typo metrics on the script line. Using
      // the substitute's hhea ascent moves the whole display when an
      // upper limit is the tallest piece in the expression.
      Ordinary if face.family is (MathScript | MathNestedDigits | MathSymbols) =>
        (size * 1593 / 2048, size * 455 / 2048)
      Ordinary => (face.ascent_pt(size), -face.typographic_descent_pt(size))
    }
    box.ascent = @cmp.maximum(box.ascent, ascent)
    box.descent = @cmp.maximum(box.descent, descent)
    for advance in run.advances {
      box.width += advance
    }
  }
  box.width += gap
  box
}

///|
/// Align a large operator or fence with the mathematical axis, which is
/// about halfway up a lowercase letter in the surrounding text.
fn math_center_on_axis(glyph : MathBox, em : Double) -> MathBox {
  let result = MathBox::empty()
  result.place(glyph, 0, (glyph.ascent - glyph.descent) / 2 - 0.25 * em)
  result
}

///|
/// Use a registered math atom's own spacing where available. For bundled
/// faces, increase the separation for tall bases and nested scripts.
fn math_scripts(
  context : SlideContext,
  base : MathBox,
  lower : MathBox,
  upper : MathBox,
  em : Double,
  stacked~ : Bool = false,
  cramped~ : Bool = false,
  nested~ : Bool = false,
  upper_shift~ : Double = 0.0,
  lower_shift~ : Double = 0.0,
  display_integral~ : Bool = false,
) -> MathBox {
  let result = MathBox::empty()
  if stacked {
    let width = @cmp.maximum(base.width, @cmp.maximum(lower.width, upper.width))
    result.place(base, (width - base.width) / 2, 0)
    result.place(
      lower,
      (width - lower.width) / 2,
      base.descent + lower.ascent + 0.06 * em,
    )
    result.place(
      upper,
      (width - upper.width) / 2,
      -base.ascent - upper.descent - 0.06 * em,
    )
  } else {
    result.append(base)
    let atom = base.registered_atom(context)
    let limits = if display_integral && atom is Some((info, glyph)) {
      info.limits(glyph, em)
    } else if display_integral &&
      base.single_glyph() is Some((run, '∫' | '∬' | '∭')) &&
      run.style.face.family == MathDisplay {
      // Cambria Math display hooks and the two MATH baseline drops give
      // a rise of 2322/2048 em and a drop of 1943/2048 em. The fallback
      // keeps STIX's larger line box for clearance, independently of this
      // side-limit spacing.
      Some((em * 2322 / 2048, em * 1943 / 2048))
    } else {
      None
    }
    let script = if !display_integral &&
      atom is Some((info, glyph)) &&
      base.first_style() is Some(actual) {
      info.superscript(glyph, actual.size, cramped~)
    } else {
      None
    }
    // Upright operators already include a right side bearing.
    let upright = base.pieces.length() == 1 &&
      base.first_style() is Some(s) &&
      !s.font.italic &&
      (s.font.family == MathSymbols || s.math_role == Equation)
    let x = if display_integral || upright || script is Some(_) {
      base.width
    } else {
      base.width + 0.04 * em
    }
    // Side limits on a display integral sit alongside the two hooks,
    // while ordinary powers rise by roughly the lowercase x-height.
    let rise = if limits is Some((rise, _)) {
      rise
    } else if display_integral {
      base.ascent - 0.30 * em
    } else if script is Some((dy, _, _)) {
      dy
    } else if base.single_glyph() is Some((run, _)) &&
      run.style.face.family is (MathSymbols | MathScript | MathNestedDigits) {
      // The script's actual parent can have a different em than its
      // surrounding paragraph. Use the reference superscript shift in
      // that parent em, including the cramped cut within a lower limit.
      run.style.size * (if cramped { 615.0 } else { 750.0 }) / 2048
    } else if nested &&
      upper.first_style() is Some(s) &&
      (
        s.face.family is (MathScript | MathNestedDigits) ||
        s.math_role is EquationScript(_)
      ) {
      // Nested powers switch to the larger x-height of the script cut.
      // Keep cramped lower limits close, and give ordinary powers room
      // above the preceding exponent.
      @cmp.maximum(
        (if cramped { 0.285 } else { 0.39 }) * em,
        base.ascent - 0.48 * em,
      )
    } else {
      @cmp.maximum(
        (if cramped { 0.30 } else { 0.36 }) * em,
        base.ascent - 0.45 * em,
      )
    }
    let drop = if limits is Some((_, drop)) {
      drop
    } else if display_integral {
      base.descent + 0.03 * em
    } else {
      @cmp.maximum(0.25 * em, base.descent)
    }
    let extra = if !lower.pieces.is_empty() && !upper.pieces.is_empty() {
      @cmp.maximum(0.0, lower.ascent + upper.descent + 0.08 * em - rise - drop) /
      2
    } else {
      0.0
    }
    result.place(lower, x - lower_shift, drop + extra)
    // A side limit shares the integral's lower hook. A simple limit's
    // font descent belongs to its own line box, not to a second row.
    // Preserve the extra depth of nested subscripts and fractions.
    if display_integral && lower.first_style() is Some(style) {
      let line_descent = -style.face.typographic_descent_pt(style.size)
      result.descent = base.descent +
        extra +
        @cmp.maximum(0.0, lower.descent - line_descent)
    }
    let kern = if script is Some((_, dx, _)) { dx } else { 0.0 }
    result.place(upper, x + upper_shift + kern, -rise - extra)
    if display_integral &&
      atom is None &&
      !upper.pieces.is_empty() &&
      upper.pieces.iter().all(p => p.1 == 0 && p.2 is Glyphs(_)) {
      // Allow half a math unit of optical overlap at the right bearing of
      // a raised limit, without reducing the lower limit's clearance.
      result.width = @cmp.maximum(
        @cmp.maximum(base.width, x - lower_shift + lower.width),
        result.width - em / 36,
      )
    }
    // Display limits already clear the baseline. In particular, a
    // power in the lower limit reserves its own trailing space.
    if !display_integral &&
      (!lower.pieces.is_empty() || !upper.pieces.is_empty()) {
      result.width += if script is Some((_, _, after)) {
        after
      } else if base.first_style() is Some(s) &&
        s.face.family is (MathSymbols | MathScript | MathNestedDigits) {
        // Reserve the Office space after a script (about 0.042 em).
        // Repeated powers otherwise accumulate a visible advance error.
        em / 24
      } else if cramped {
        0.04 * em
      } else {
        em / 18
      }
    }
  }
  result
}

///|
fn math_fraction(
  context : SlideContext,
  style : MathStyle,
  numerator : MathBox,
  denominator : MathBox,
  kind : String,
) -> MathBox raise {
  let result = MathBox::empty()
  let em = style.em()
  if kind == "lin" || kind == "skw" {
    let shift = if kind == "skw" { 0.25 * em } else { 0.0 }
    result.place(numerator, 0, -shift)
    result.append(math_glyphs(context, style, "/"))
    result.place(denominator, result.width, shift)
    return result
  }
  let width = @cmp.maximum(numerator.width, denominator.width) + 0.24 * em
  let axis = -0.25 * em
  let gap = 0.1 * em
  result.place(
    numerator,
    (width - numerator.width) / 2,
    axis - gap - numerator.descent,
  )
  if kind != "noBar" {
    let ink = text_paint(context, style.properties)
    result.pieces.push((0, axis, Rule(ink, width, 0.05 * em)))
  }
  result.place(
    denominator,
    (width - denominator.width) / 2,
    axis + gap + denominator.ascent,
  )
  result.width = width
  result
}
