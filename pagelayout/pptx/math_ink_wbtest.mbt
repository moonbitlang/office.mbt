///|
/// Check the embedded outlines as delivered to SVG and PDF. Advances alone
/// cannot detect a sign sitting below its neighbours on the math axis.
fn math_ink_bounds(
  fonts : PresentationFonts,
  family : String,
  ch : Char,
  italic~ : Bool = false,
) -> (Int32, Int32, Int32, Int32) raise {
  let face = fonts.supplement(family, italic~)
  assert_eq(face.units_per_em, 1000)
  let glyph = face.glyph_id(ch.to_int()).unwrap()
  let data = fonts.catalog.registered_face(family, italic~).unwrap().sfnt.unwrap()
  let loca = @pdflite.pdf_truetype_loca_offsets(data)
  let start = @pdflite.pdf_truetype_table(data, "glyf").unwrap().offset +
    loca[glyph]
  guard data[start + 2:]
    is [i16be(left), i16be(bottom), i16be(right), i16be(top), ..] else {
    fail("missing outline bounds")
  }
  (left.to_int(), bottom.to_int(), right.to_int(), top.to_int())
}

///|
test "offline relation signs, arrows and infinity share the equation axis" {
  let fonts = PresentationFonts::new(@fonts.FontRegistry::new())
  for ch in "+−=×÷≤≥←→∞" {
    let (left, bottom, right, top) = math_ink_bounds(fonts, MathSymbols, ch)
    let axis = (bottom + top) / 2
    assert_true(axis >= 280 && axis <= 290)
    if ch == '←' || ch == '→' {
      // The 15 mu advance must leave comparable space at both ends.
      assert_true(left > 40 && right < 795)
      assert_true((left + right - 833).abs() < 10)
    }
  }
}

///|
test "scaled equation parentheses straddle both sides of the script line" {
  let fonts = PresentationFonts::new(@fonts.FontRegistry::new())
  let (_, bottom, _, top) = math_ink_bounds(fonts, MathSymbols, '(')
  let (_, other_bottom, _, other_top) = math_ink_bounds(fonts, MathSymbols, ')')
  assert_eq((bottom, top), (other_bottom, other_top))
  // The enlarged fallback uses the group's height for its em. Leave
  // room for at most 0.2 pt of inset per end in a 13.6 pt group.
  assert_true((1000 - top + bottom).abs() <= 29)
  assert_true((top + bottom - 600).abs() < 10)
}

///|
test "offline display integrals keep hook clearance around the equation axis" {
  let fonts = PresentationFonts::new(@fonts.FontRegistry::new())
  for ch in "∫∬∭" {
    let (_, bottom, _, top) = math_ink_bounds(fonts, MathDisplay, ch)
    assert_true(top >= 1340 && top <= 1355)
    assert_true(bottom >= -790 && bottom <= -775)
  }
}

///|
test "offline powers retain tabular digits with a smaller script cap height" {
  let fonts = PresentationFonts::new(@fonts.FontRegistry::new())
  let face = fonts.supplement(MathScript)
  for ch in "0123456789" {
    let (left, _, right, top) = math_ink_bounds(fonts, MathScript, ch)
    assert_eq(face.advance_pt(ch.to_int(), 1000), 580.0)
    assert_true(left > 0 && right < 580)
    assert_true(top >= 610 && top <= 650)
  }
  let nested = fonts.supplement(MathNestedDigits)
  for ch in "0123456789" {
    let (left, _, right, top) = math_ink_bounds(fonts, MathNestedDigits, ch)
    assert_eq(nested.advance_pt(ch.to_int(), 1000), 595.0)
    assert_true(left > 0 && right < 595)
    assert_true(top >= 585 && top < 610)
  }
  for ch in "exrπ" {
    let (_, _, _, normal) = math_ink_bounds(fonts, MathSymbols, ch, italic=true)
    let (_, _, _, script) = math_ink_bounds(fonts, MathScript, ch, italic=true)
    assert_true(normal < script && script <= 510)
  }
}

///|
test "narrow fallback variables keep their bearings across math run boundaries" {
  fn positions(content : String) -> Array[Double] raise {
    let math =
      $|<m:oMath><m:r><m:t>\{content}</m:t></m:r></m:oMath>
    let end_properties =
      #|<a:endParaRPr sz="1800" i="1"><a:latin typeface="Cambria Math"/></a:endParaRPr>
    let layout = layout_presentation(
      equation_deck(math, end_properties~),
      allow_bundled_fallbacks=true,
    )
    let result = []
    for run in text_runs(layout.model, 0) {
      let mut x = run.x_pt
      for advance in run.advances_pt {
        result.push(x)
        x += advance
      }
    }
    result
  }
  let split = positions("e</m:t></m:r><m:r><m:t>r</m:t></m:r><m:r><m:t>t")
  assert_eq(split.length(), 3)
  assert_eq(positions("ert"), split)
  let spaced = positions("1&#x2009;2")
  assert_eq(spaced.length(), 3)
  assert_eq(spaced[2] - spaced[1], 3.0)
  assert_eq(
    spaced,
    positions("1</m:t></m:r><m:r><m:t>&#x2009;</m:t></m:r><m:r><m:t>2"),
  )
}

///|
test "registered italic correction is independent of OMML formatting boundaries" {
  let fonts = @fonts.FontRegistry::new()
  fonts.register("Cambria Math", @testfonts.probe_math_ttf()) |> ignore
  fn advances(content : String) -> Array[Double] raise {
    let math =
      $|<m:oMath><m:r><m:t>\{content}</m:t></m:r></m:oMath>
    let end_properties =
      #|<a:endParaRPr sz="2000" i="1"><a:latin typeface="Cambria Math"/></a:endParaRPr>
    let layout = layout_presentation(
      equation_deck(math, end_properties~),
      fonts~,
    )
    let widths = []
    for run in text_runs(layout.model, 0) {
      widths.append(run.advances_pt)
    }
    widths
  }
  // The synthetic mathematical italic A has a 50/1000 em correction.
  let split = advances("A</m:t></m:r><m:r><m:t>A")
  assert_eq(split, [14.0, 14.0])
  assert_eq(advances("AA"), split)
}

///|
test "nested powers use a distinct tabular cut without changing the text" {
  let math =
    #|<m:oMath><m:sSup><m:e><m:r><m:t>e</m:t></m:r></m:e><m:sup>
    #|<m:r><m:t>2</m:t></m:r>
    #|<m:sSup><m:e><m:r><m:t>x</m:t></m:r></m:e><m:sup><m:r><m:t>2</m:t></m:r></m:sup></m:sSup>
    #|<m:sSup><m:e><m:r><m:t>y</m:t></m:r></m:e><m:sup><m:r><m:t>3</m:t></m:r></m:sup></m:sSup>
    #|</m:sup></m:sSup></m:oMath>
  let end_properties =
    #|<a:endParaRPr sz="2000" i="1"><a:latin typeface="Cambria Math"/></a:endParaRPr>
  let layout = layout_presentation(
    equation_deck(math, end_properties~),
    allow_bundled_fallbacks=true,
  )
  guard text_runs(layout.model, 0) is [_, two, x, square, y, cube] else {
    fail("lost a nested power")
  }
  assert_eq(two.text, square.text)
  assert_eq(layout.model.fonts[two.font].family, MathScript)
  assert_true(two.font != square.font)
  assert_eq(square.font, cube.font)
  assert_eq(square.size_pt, 12)
  assert_eq(square.advances_pt, cube.advances_pt)
  assert_eq(square.baseline_pt, cube.baseline_pt)
  assert_true(square.baseline_pt < two.baseline_pt)
  assert_true(((square.x_pt - x.x_pt) / x.size_pt - 0.63).abs() < 0.015)
  assert_true(((cube.x_pt - y.x_pt) / y.size_pt - 0.67).abs() < 0.015)
  assert_true(layout.model.validate().is_empty())
}
