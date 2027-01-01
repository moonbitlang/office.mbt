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
      Glyphs(run) => draw_measured_run(context, ops, run, x, y)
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
fn math_glyphs(
  context : SlideContext,
  style : MathStyle,
  text : String,
  display_integral~ : Bool = false,
) -> MathBox raise {
  let box = MathBox::empty()
  let properties = style.properties.with_font_size(Pt(style.em()))
  // The exporter may include a trailing space in a relation run ("= ").
  // Keep authored spaces and apply relation spacing to the operator itself.
  let gap = if style.script_depth > 0 {
    // Operators in a script do not take text-style binary/relation glue.
    0.0
  } else {
    match text.trim().to_owned() {
      "=" | "≈" | "≠" | "≥" | "≤" | "<" | ">" | "∈" | "∉" =>
        style.em() * 5 / 18
      "+" | "×" | "÷" | "±" => style.em() * 4 / 18
      _ => 0.0
    }
  }
  box.width = gap
  let role : TextRole = if display_integral {
    DisplayIntegral
  } else if style.script_depth > 0 {
    EquationScript
  } else {
    Equation
  }
  for run in measure_runs(context, properties, text, role~) {
    let face = run.style.face
    let size = run.style.size
    if face.family is (MathSymbols | MathScript) && run.advances.length() == 1 {
      if run.text == "\u2009" {
        // A thin math space is 3 mu (one sixth of the surrounding em).
        run.advances[0] = size / 6
      } else if face.italic {
        // A single italic identifier needs a right bearing before a
        // script or the next atom. Reserve up to half a thin space for
        // narrow letters, tapering to zero at an ordinary atom's width.
        let advance = run.advances[0]
        let target = size * 10 / 18
        let limit = if face.family == MathScript {
          size / 18
        } else {
          size / 12
        }
        run.advances[0] += @cmp.maximum(
          0.0,
          @cmp.minimum(target - advance, limit),
        )
      }
    }
    box.pieces.push((box.width, 0, Glyphs(run)))
    box.ascent = @cmp.maximum(box.ascent, face.ascent_pt(size))
    box.descent = @cmp.maximum(box.descent, -face.typographic_descent_pt(size))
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
/// The bundled metrics have no OpenType MATH constants. Use em-relative
/// offsets, increasing the separation for tall bases and nested scripts.
fn math_scripts(
  base : MathBox,
  lower : MathBox,
  upper : MathBox,
  em : Double,
  stacked~ : Bool = false,
  cramped~ : Bool = false,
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
    let x = if display_integral { base.width } else { base.width + 0.04 * em }
    // Side limits on a display integral sit alongside the two hooks,
    // while ordinary powers rise by roughly the lowercase x-height.
    let rise = if display_integral {
      base.ascent - 0.30 * em
    } else {
      @cmp.maximum(
        (if cramped { 0.30 } else { 0.36 }) * em,
        base.ascent - 0.45 * em,
      )
    }
    let drop = if display_integral {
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
    result.place(upper, x + upper_shift, -rise - extra)
    // Display limits already clear the baseline. In particular, a
    // power in the lower limit reserves its own trailing space.
    if !display_integral &&
      (!lower.pieces.is_empty() || !upper.pieces.is_empty()) {
      result.width += if cramped { 0.04 * em } else { em / 18 }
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
