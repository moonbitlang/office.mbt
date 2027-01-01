///|
/// `FaceMetrics::new` with `advances`, `cmap` and `units_per_em` as given
/// and plausible vertical metrics, or the error it raises as text.
fn built(
  advances : Array[Int32],
  cmap : Map[Int32, Int32],
  units_per_em~ : Int32 = 1000,
) -> Result[@fonts.FaceMetrics, String] {
  Ok(
    @fonts.FaceMetrics::new(
      family="Probe",
      units_per_em~,
      ascender=718,
      descender=-207,
      line_gap=231,
      advances~,
      cmap~,
    ),
  ) catch {
    e => Err(e.to_string())
  }
}

///|
test "FaceMetrics::new builds a face that measures with what it was given" {
  guard built([500, 600], Map([(0x41, 1)])) is Ok(face) else {
    fail("expected a face")
  }
  inspect(face.advance_pt(0x41, 10.0), content="6")
  // a character the cmap lacks takes glyph 0's advance
  inspect(face.advance_pt(0x42, 10.0), content="5")
  inspect(face.has_char(0x41), content="true")
  inspect(face.line_height_pt(10.0), content="11.56")
}

///|
test "strikeout metrics use the OS/2 top edge and thickness at the requested size" {
  // Liberation Serif has yStrikeoutPosition 420 and yStrikeoutSize 100
  // in 2048 units per em. The centre of the stroke is 370 units up.
  let face = @fonts.face("Liberation Serif")
  assert_eq(face.strikeout_metrics_pt(16.0), (2.890625, 0.78125))
}

///|
test "FaceMetrics::new copies its tables" {
  let advances = [500, 600]
  let cmap : Map[Int32, Int32] = Map([(0x41, 1)])
  guard built(advances, cmap) is Ok(face) else { fail("expected a face") }
  advances[1] = 9999
  cmap[0x41] = 0
  inspect(face.advance_pt(0x41, 10.0), content="6")
}

///|
test "FaceMetrics::new refuses metrics a face could not measure with" {
  let error = fn(result : Result[@fonts.FaceMetrics, String]) {
    match result {
      Ok(_) => "accepted"
      Err(message) => message
    }
  }
  // no advances at all: every lookup would index an empty table
  inspect(
    error(built([], Map([]))),
    content="invalid face metrics for Probe: no advances",
  )
  // units_per_em of zero would scale every advance to infinity
  inspect(
    error(built([500], Map([]), units_per_em=0)),
    content="invalid face metrics for Probe: units_per_em 0 is not positive",
  )
  inspect(
    error(built([500], Map([]), units_per_em=-1000)),
    content="invalid face metrics for Probe: units_per_em -1000 is not positive",
  )
  // a glyph index outside the advances
  inspect(
    error(built([500], Map([(0x41, -1)]))),
    content="invalid face metrics for Probe: U+0041 maps to glyph -1, outside the 1 advances",
  )
  inspect(
    error(built([500], Map([(0x41, 1)]))),
    content="invalid face metrics for Probe: U+0041 maps to glyph 1, outside the 1 advances",
  )
  // a key that is no codepoint
  inspect(
    error(built([500], Map([(-5, 0)]))),
    content="invalid face metrics for Probe: -5 is not a codepoint",
  )
  // a negative advance
  inspect(
    error(built([500, -1], Map([]))),
    content="invalid face metrics for Probe: glyph 1 advances by -1",
  )
}

///|
test "bundled Carlito retains style-specific horizontal pair positioning" {
  for
    (bold, italic, expected) in [
      (false, false, -182.0),
      (true, false, -177.0),
      (false, true, -173.0),
      (true, true, -154.0),
    ] {
    let face = @fonts.face("Carlito", bold~, italic~)
    assert_eq(face.kerning_pt(84, 101, 2048), expected)
    assert_eq(face.kerning_pt(84, 101, 32), expected / 64)
    // A non-ASCII e with an acute accent shares the e class.
    assert_eq(face.kerning_pt(84, 233, 2048), expected)
    assert_eq(face.kerning_pt(84, 0x10ffff, 32), 0)
  }
  let face = @fonts.face("Carlito")
  assert_eq(face.kerning_pt(120, 116, 2048), 6)
  assert_eq(face.kerning_pt(116, 116, 2048), -29)
  // An explicit face with that name must never pick up bundled pairs.
  let custom = @fonts.FaceMetrics::new(
    family="Carlito",
    units_per_em=1000,
    ascender=800,
    descender=-200,
    line_gap=0,
    advances=[500, 500, 500],
    cmap=Map([(84, 1), (101, 2)]),
  )
  assert_eq(custom.kerning_pt(84, 101, 32), 0)
}
