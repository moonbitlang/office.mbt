///|
test "display and script cuts preserve character codes, glyph IDs and SFNT checksums" {
  let fonts = @fonts.FontRegistry::new()
  let original = fonts.register("Math", @testfonts.probe_math_ttf())
  let variants = read(fonts.registered_face("Math").unwrap()).unwrap()
  for
    (cut, ch, id, width) in [
      (Cut::Display, '∫', 5, 850),
      (Fence(0), '(', 3, 650),
      (Text(depth=0, italic=true), 'A', 3, 650),
      (Text(depth=1, italic=false), '2', 4, 775),
      (Text(depth=2, italic=true), 'A', 5, 850),
    ] {
    let data = variants.program(cut).unwrap()
    assert_eq(sum_words(data), 0xb1b0afbaU)
    let registry = @fonts.FontRegistry::new()
    let alternate = registry.register("Alternate", data)
    assert_eq(alternate.glyph_id(ch.to_int()), Some(id))
    assert_eq(alternate.advance_pt(ch.to_int(), 1000), width.to_double())
    let offsets = @pdflite.pdf_truetype_loca_offsets(data)
    assert_true(offsets[id + 1] > offsets[id])
    assert_true(offsets[1] == offsets[2] && offsets[2] == offsets[3])
  }
  assert_eq(variants.fence('('.to_int(), 1.25), Some(0))
  assert_eq(variants.fence('('.to_int(), 2), Some(1))
  assert_eq(variants.fence('('.to_int(), 5), None)
  assert_eq(variants.extents(5, 20), Some((14.0, 0.0)))
  assert_eq(variants.limits(5, 20), Some((10.0, 3.0)))
  assert_eq(variants.limits(1, 20), None)
  assert_eq(variants.leading(20), Some(3.0))
  assert_eq(variants.italic_correction(3, 20), 1)
  assert_eq(variants.italic_correction(5, 20), 3.6)
  assert_eq(variants.superscript(3, 20, cramped=false), Some((8.0, 0.8, 1.0)))
  assert_eq(variants.superscript(3, 20, cramped=true), Some((6.0, -0.4, 1.0)))
  assert_eq(original.glyph_id('∫'.to_int()), Some(2))
  assert_eq(original.glyph_id('A'.to_int()), Some(2))
  assert_eq(variants.program(Text(depth=0, italic=false)), None)
}

///|
test "ordinary fonts and truncated optional math tables retain their ordinary glyphs" {
  let fonts = @fonts.FontRegistry::new()
  fonts.register("Text", @testfonts.probe_ttf()) |> ignore
  assert_true(read(fonts.registered_face("Text").unwrap()) is None)
  assert_eq(variable(0x68), Some(0x210e))
  assert_eq(variable(0x3b8), Some(0x1d703))
  assert_eq(variable(0x3a2), None)
  assert_eq(
    coverage(b"\x00\x02\x00\x01\x00\x04\x00\x09\x00\x02", 0, 7),
    Some(5),
  )
  let fixture = @testfonts.probe_math_ttf()
  let face = @fonts.FontRegistry::new().register("Math", fixture)
  for tag in ["MATH", "GSUB"] {
    let data = table(fixture, tag)
    for end in 0..<data.length() {
      if tag == "MATH" {
        let result = vertical_cuts(data[:end], face) catch { _ => continue }
        assert_true(result.is_empty() || result.get(0x222b) is Some(_))
      } else {
        let parts = script_lookup(data[:end]) catch { _ => continue }
        assert_true(parts.iter().all(offset => offset < end))
      }
    }
  }
}

///|
test "a non-subsettable face never produces a derived program" {
  let fixture = @testfonts.probe_math_ttf()
  let offset = @pdflite.pdf_truetype_table(fixture, "OS/2").unwrap().offset + 8
  for mask in [0x2, 0x100, 0x200] {
    let data = fixture.to_fixedarray()
    data[offset] = (mask >> 8).to_byte()
    data[offset + 1] = mask.to_byte()
    let fonts = @fonts.FontRegistry::new()
    let base = fonts.register("Math", Bytes::from_array(data))
    assert_true(read(fonts.registered_face("Math").unwrap()) is None)
    assert_eq(base.glyph_id('∫'.to_int()), Some(2))
  }
}
