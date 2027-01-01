///|
test "web font compression preserves every table of a TrueType and CFF face" {
  for source in [@testfonts.probe_ttf(), @testfonts.probe_cff()] {
    let result = web_font(source).unwrap()
    let tables = @pdflite.pdf_truetype_tables(source)
    assert_eq(result[:4], b"wOFF")
    assert_eq(result[4:8], source[:4])
    guard! result[8:] is [i32be(size), u16be(n), u16be(0), i32be(decoded), ..]
    assert_eq(size, result.length())
    assert_eq(n.reinterpret_as_int(), tables.length())
    assert_eq(decoded, source.length())
    let mut total = 44 + 20 * tables.length()
    for i, table in tables {
      let pos = 44 + i * 20
      assert_eq(result[pos:pos + 4], source[12 + i * 16:16 + i * 16])
      guard! result[pos + 4:]
        is [i32be(start), i32be(stored), i32be(original), u32be(checksum), ..]
      assert_eq(checksum, table.checksum)
      assert_eq(start % 4, 0)
      assert_true(stored > 0 && stored <= original)
      assert_eq(original, table.length)
      let data = result[start:start + stored]
      let bytes = if stored == original {
        data.to_owned()
      } else {
        @flate.pdf_flate_decode_view(data)
      }
      assert_eq(bytes[:], source[table.offset:table.offset + original])
      total += (stored + 3) / 4 * 4
    }
    assert_eq(total, result.length())
    assert_true(result.length() < source.length())
  }
}

///|
test "web compression keeps non-standalone or incomplete input unchanged" {
  let src = @testfonts.probe_ttf()
  for end in [0, 3, 6, 11, 16, src.length() - 17] {
    assert_true(web_font(src[:end].to_owned()) is None)
  }
  let invalid = src.to_fixedarray()
  for i in 0..<4 {
    invalid[20 + i] = invalid[36 + i]
  }
  assert_true(web_font(Bytes::from_array(invalid)) is None)
}
