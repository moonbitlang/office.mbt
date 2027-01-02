///|
/// PowerPoint positions math atoms on a finer grid than character advances.
/// Round the individual bearings and spaces before accumulating the line.
fn math_adjustment(value : Double) -> Double {
  pptx_round(value, 200)
}

///|
fn TextStyle::uses_math_substitute(self : TextStyle) -> Bool {
  self.face.family
  is (MathSymbols | MathScript | MathNestedDigits | MathDisplay) &&
  self.source.latin is Some({ typeface: "Cambria Math", .. })
}

///|
/// Horizontal layout of lowercase Cambria Math identifiers in 2048ths
/// of an em. Each row pairs the text and script cuts. The four numbers
/// are the advance, italic correction and upper-right kerning at the two
/// superscript heights (normal and cramped). Only the STIX substitute
/// uses these measurements. Supplied fonts use their own MATH tables.
fn math_variable_metrics(
  style : TextStyle,
  ch : Char,
) -> (Double, Double, Double)? {
  let face = style.face
  guard face.italic && style.uses_math_substitute() else { return None }
  let (text, script) = match ch {
    'a' => ((1141, 50, 0, 0), (1279, 50, 0, 0))
    'b' => ((1104, 45, 20, 20), (1226, 55, 0, 0))
    'c' => ((942, 65, 35, 0), (1034, 65, 50, 0))
    'd' => ((1187, 65, 0, 0), (1309, 65, 0, 0))
    'e' => ((1016, 45, 65, 0), (1111, 62, 65, 0))
    'f' => ((1126, 60, 65, 0), (1229, 55, 0, 0))
    'g' => ((1253, 35, 0, 0), (1352, 35, 0, 0))
    'h' => ((1136, 35, 0, 0), (1273, 52, 0, 0))
    'i' => ((649, 65, 0, 0), (718, 70, 0, 0))
    'j' => ((736, 35, 0, 0), (961, 70, 0, 0))
    'k' => ((1130, 60, 0, 0), (1239, 60, 0, 0))
    'l' => ((647, 65, 0, 0), (722, 70, 0, 0))
    'm' => ((1717, 35, 0, 0), (1915, 35, 0, 0))
    'n' => ((1175, 35, 0, 0), (1330, 35, 0, 0))
    'o' => ((1091, 45, 20, 0), (1206, 45, 0, 0))
    'p' => ((1142, 25, 20, 20), (1289, 25, 0, 0))
    'q' => ((1103, 62, 0, 0), (1226, 62, 0, 0))
    'r' => ((974, 45, 55, 0), (1084, 65, 30, 0))
    's' => ((946, 42, 55, 0), (991, 42, 30, 0))
    't' => ((808, 50, -20, -20), (902, 55, -20, -20))
    'u' => ((1175, 52, 0, 0), (1330, 35, 0, 0))
    'v' => ((1114, 60, 60, -30), (1158, 52, 40, 0))
    'w' => ((1513, 60, -24, -24), (1676, 52, 40, 0))
    'x' => ((1090, 62, 50, 50), (1210, 55, 40, 0))
    'y' => ((1146, 35, 65, 65), (1297, 50, 30, 0))
    'z' => ((990, 35, 65, 0), (1084, 45, 65, 0))
    'α' => ((1228, 62, 40, 40), (1363, 62, 0, 0))
    'β' => ((1241, 62, 0, 0), (1405, 62, 0, 0))
    'γ' => ((1076, 55, 65, 0), (1214, 55, 0, 0))
    'δ' => ((1101, 80, 40, -20), (1222, 80, 0, 0))
    'ε' => ((932, 65, 50, 20), (1032, 65, 0, 0))
    'ζ' => ((972, 80, 0, -70), (1084, 90, 0, 0))
    'η' => ((1074, 60, 0, -20), (1233, 62, 0, 0))
    'θ' => ((1152, 60, 40, 0), (1297, 60, 0, 0))
    'ι' => ((532, 35, 0, 86), (651, 35, 0, 0))
    'κ' => ((1108, 55, 40, 40), (1226, 55, 0, 0))
    'λ' => ((1060, 35, -65, -65), (1192, 35, -40, 0))
    'μ' => ((1123, 55, 0, 86), (1324, 55, 0, 0))
    'ν' => ((1042, 60, 40, 0), (1177, 60, 0, 0))
    'ξ' => ((987, 80, 20, -60), (1109, 90, 0, 0))
    'ο' => ((1091, 45, 20, 0), (1206, 45, 0, 0))
    'π' => ((1214, 44, 70, 0), (1352, 44, 0, 0))
    'ρ' => ((1156, 25, 20, 0), (1318, 35, 0, 0))
    'ς' => ((885, 55, 65, 0), (993, 55, 0, 0))
    'σ' => ((1198, 50, 70, 0), (1334, 65, 0, 0))
    'τ' => ((939, 44, 70, 0), (1038, 44, 0, 0))
    'υ' => ((1036, 35, 50, 50), (1179, 35, 0, 0))
    'φ' => ((1387, 44, 20, 0), (1545, 44, 0, 0))
    'χ' => ((1190, 20, 65, 0), (1368, 35, 0, 0))
    'ψ' => ((1441, 30, 50, 50), (1622, 30, 0, 0))
    'ω' => ((1486, 45, 0, 40), (1661, 45, 0, 0))
    _ => return None
  }
  let (width, italic, normal, cramped) = if face.family == MathScript {
    script
  } else {
    text
  }
  // The letter sits on the ordinary eighth-point grid. The following
  // correction and the kern for a raised script keep finer precision.
  let scale = style.size / 2048
  Some(
    (
      pptx_advance(width.to_double() * scale) +
      math_adjustment(italic.to_double() * scale),
      normal.to_double() * scale,
      cramped.to_double() * scale,
    ),
  )
}

///|
/// Open integrals share the same hook offset. Each extra stem adds the
/// same width to the display cut without changing that offset.
fn MathBox::substitute_integral(self : MathBox) -> (MeasuredRun, Double)? {
  guard self.single_glyph() is Some((run, ch)) &&
    run.style.face.family == MathDisplay &&
    run.style.uses_math_substitute() else {
    return None
  }
  let advance = match ch {
    '∫' => 1652.0
    '∬' => 2466.0
    '∭' => 3280.0
    _ => return None
  }
  Some((run, math_adjustment(advance * run.style.size / 2048)))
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
      ' ' => run.advances[i] = pptx_advance(451 * size / 2048)
      '=' => run.advances[i] = pptx_advance(1530 * size / 2048)
      '∞' => run.advances[i] = pptx_advance(1892 * size / 2048)
      '+' | '−' | '×' | '÷' | '±' =>
        run.advances[i] = pptx_advance(1490 * size / 2048)
      'ℝ' => run.advances[i] = pptx_advance(0.745 * size)
      '(' | ')' if script => run.advances[i] = pptx_advance(0.365 * size)
      _ if script => ()
      'd' => run.advances[i] = pptx_advance(1136 * size / 2048)
      '0'..<='9' => run.advances[i] = pptx_advance(0.55 * size)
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
      run.advances[i] = if registered || run.style.uses_math_substitute() {
        pptx_advance(size / 6)
      } else {
        size / 6
      }
    } else if run.style.math_role is (DisplayIntegral | EquationFence(_)) {
      run.advances[i] = math_adjustment(face.advance_pt(cp, size))
    } else if math_variable_metrics(run.style, ch) is Some((width, _, _)) {
      run.advances[i] = width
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
      run.advances[i] += math_adjustment(info.italic_correction(id, size))
    }
    i += if cp > 0xffff { 2 } else { 1 }
  }
}
