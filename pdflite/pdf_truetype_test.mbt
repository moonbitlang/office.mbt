///|
fn truetype_bytes_for_test(values : Array[Int32]) -> @core.PdfBytes {
  let output : Array[Byte] = []
  for value in values {
    output.push(value.to_byte())
  }
  Bytes::from_array(output)
}

///|
fn truetype_push_u16_for_test(output : Array[Int32], value : Int32) -> Unit {
  output.push((value >> 8) & 0xFF)
  output.push(value & 0xFF)
}

///|
fn truetype_push_u32_for_test(output : Array[Int32], value : Int32) -> Unit {
  output.push((value >> 24) & 0xFF)
  output.push((value >> 16) & 0xFF)
  output.push((value >> 8) & 0xFF)
  output.push(value & 0xFF)
}

///|
fn truetype_push_i16_for_test(output : Array[Int32], value : Int32) -> Unit {
  let mut normalized = value % 0x10000
  if normalized < 0 {
    normalized += 0x10000
  }
  truetype_push_u16_for_test(output, normalized)
}

///|
fn truetype_push_tag_for_test(output : Array[Int32], tag : String) -> Unit {
  let bytes = @ascii.encode(tag)
  for index in 0..<4 {
    output.push(if index < bytes.length() { bytes[index].to_int() } else { 32 })
  }
}

///|
fn truetype_append_for_test(
  output : Array[Int32],
  values : ArrayView[Int32],
) -> Unit {
  for value in values {
    output.push(value)
  }
}

///|
fn truetype_table_font_for_test(
  tables : ArrayView[(String, Array[Int32])],
) -> @core.PdfBytes {
  let table_data_offset = 12 + tables.length() * 16
  let output : Array[Int32] = []
  truetype_push_u32_for_test(output, 0x00010000)
  truetype_push_u16_for_test(output, tables.length())
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, 0)
  let mut table_offset = table_data_offset
  for record in tables {
    let (tag, data) = record
    truetype_push_tag_for_test(output, tag)
    truetype_push_u32_for_test(output, 0x10000000 + data.length())
    truetype_push_u32_for_test(output, table_offset)
    truetype_push_u32_for_test(output, data.length())
    table_offset += data.length()
  }
  for record in tables {
    let (_, data) = record
    truetype_append_for_test(output, data)
  }
  truetype_bytes_for_test(output)
}

///|
fn truetype_cmap_font_for_test(
  subtables : ArrayView[(Int32, Int32, Array[Int32])],
) -> @core.PdfBytes {
  let cmap = truetype_cmap_table_for_test(subtables)
  let cmap_offset = 28

  let output : Array[Int32] = []
  truetype_push_u32_for_test(output, 0x00010000)
  truetype_push_u16_for_test(output, 1)
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, 0)
  truetype_append_for_test(output, [0x63, 0x6D, 0x61, 0x70])
  truetype_push_u32_for_test(output, 0)
  truetype_push_u32_for_test(output, cmap_offset)
  truetype_push_u32_for_test(output, cmap.length())
  truetype_append_for_test(output, cmap)
  truetype_bytes_for_test(output)
}

///|
fn truetype_cmap_table_for_test(
  subtables : ArrayView[(Int32, Int32, Array[Int32])],
) -> Array[Int32] {
  let cmap_header_length = 4 + subtables.length() * 8
  let cmap : Array[Int32] = []
  truetype_push_u16_for_test(cmap, 0)
  truetype_push_u16_for_test(cmap, subtables.length())
  let mut subtable_offset = cmap_header_length
  for record in subtables {
    let (platform_id, encoding_id, subtable) = record
    truetype_push_u16_for_test(cmap, platform_id)
    truetype_push_u16_for_test(cmap, encoding_id)
    truetype_push_u32_for_test(cmap, subtable_offset)
    subtable_offset += subtable.length()
  }
  for record in subtables {
    let (_, _, subtable) = record
    truetype_append_for_test(cmap, subtable)
  }
  cmap
}

///|
fn truetype_format6_subtable_for_test(
  first_code : Int32,
  glyphs : ArrayView[Int32],
) -> Array[Int32] {
  let output : Array[Int32] = []
  truetype_push_u16_for_test(output, 6)
  truetype_push_u16_for_test(output, 10 + glyphs.length() * 2)
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, first_code)
  truetype_push_u16_for_test(output, glyphs.length())
  for glyph in glyphs {
    truetype_push_u16_for_test(output, glyph)
  }
  output
}

///|
fn truetype_format0_subtable_for_test(
  codepoint : Int32,
  glyph : Int32,
) -> Array[Int32] {
  let output : Array[Int32] = []
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, 262)
  truetype_push_u16_for_test(output, 0)
  for index in 0..<256 {
    output.push(if index == codepoint { glyph } else { 0 })
  }
  output
}

///|
fn truetype_format4_range_offset_subtable_for_test() -> Array[Int32] {
  let output : Array[Int32] = []
  truetype_push_u16_for_test(output, 4)
  truetype_push_u16_for_test(output, 36)
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, 4)
  truetype_push_u16_for_test(output, 4)
  truetype_push_u16_for_test(output, 1)
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, 71)
  truetype_push_u16_for_test(output, 0xFFFF)
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, 70)
  truetype_push_u16_for_test(output, 0xFFFF)
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, 1)
  truetype_push_u16_for_test(output, 4)
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, 15)
  truetype_push_u16_for_test(output, 16)
  output
}

///|
fn truetype_head_table_for_test(
  units_per_em : Int32,
  minx : Int32,
  miny : Int32,
  maxx : Int32,
  maxy : Int32,
  index_to_loc_format : Int32,
) -> Array[Int32] {
  let output : Array[Int32] = []
  truetype_push_u32_for_test(output, 0x00010000)
  truetype_push_u32_for_test(output, 0)
  truetype_push_u32_for_test(output, 0)
  truetype_push_u32_for_test(output, 0)
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, units_per_em)
  for _ in 0..<16 {
    output.push(0)
  }
  truetype_push_i16_for_test(output, minx)
  truetype_push_i16_for_test(output, miny)
  truetype_push_i16_for_test(output, maxx)
  truetype_push_i16_for_test(output, maxy)
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, 0)
  truetype_push_i16_for_test(output, 0)
  truetype_push_i16_for_test(output, index_to_loc_format)
  truetype_push_i16_for_test(output, 0)
  output
}

///|
fn truetype_maxp_table_for_test(num_glyphs : Int32) -> Array[Int32] {
  let output : Array[Int32] = []
  truetype_push_u32_for_test(output, 0x00010000)
  truetype_push_u16_for_test(output, num_glyphs)
  output
}

///|
fn truetype_hhea_table_for_test(
  num_of_long_hor_metrics : Int32,
) -> Array[Int32] {
  let output : Array[Int32] = []
  for _ in 0..<34 {
    output.push(0)
  }
  truetype_push_u16_for_test(output, num_of_long_hor_metrics)
  output
}

///|
fn truetype_hmtx_table_for_test(widths : ArrayView[Int32]) -> Array[Int32] {
  let output : Array[Int32] = []
  for width in widths {
    truetype_push_u16_for_test(output, width)
    truetype_push_i16_for_test(output, 0)
  }
  output
}

///|
fn truetype_os2_table_for_test(
  version : Int32,
  avgwidth : Int32,
  ascent : Int32,
  descent : Int32,
  xheight : Int32,
  capheight : Int32,
) -> Array[Int32] {
  let output : Array[Int32] = []
  truetype_push_u16_for_test(output, version)
  truetype_push_i16_for_test(output, avgwidth)
  for _ in 0..<64 {
    output.push(0)
  }
  truetype_push_i16_for_test(output, ascent)
  truetype_push_i16_for_test(output, descent)
  for _ in 0..<6 {
    output.push(0)
  }
  for _ in 0..<8 {
    output.push(0)
  }
  truetype_push_i16_for_test(output, xheight)
  truetype_push_i16_for_test(output, capheight)
  output
}

///|
fn truetype_post_table_for_test(italic_angle : Int32) -> Array[Int32] {
  let output : Array[Int32] = []
  truetype_push_u32_for_test(output, 0x00020000)
  truetype_push_i16_for_test(output, italic_angle)
  truetype_push_u16_for_test(output, 0)
  output
}

///|
fn truetype_loca_short_table_for_test(
  offsets : ArrayView[Int32],
) -> Array[Int32] {
  let output : Array[Int32] = []
  for offset in offsets {
    truetype_push_u16_for_test(output, offset / 2)
  }
  output
}

///|
fn truetype_loca_long_table_for_test(
  offsets : ArrayView[Int32],
) -> Array[Int32] {
  let output : Array[Int32] = []
  for offset in offsets {
    truetype_push_u32_for_test(output, offset)
  }
  output
}

///|
fn truetype_simple_glyph_for_test() -> Array[Int32] {
  let output : Array[Int32] = []
  truetype_push_i16_for_test(output, 1)
  for _ in 0..<8 {
    output.push(0)
  }
  output
}

///|
fn truetype_composite_glyph_for_test(
  components : ArrayView[(Int32, Int32, Int32)],
) -> Array[Int32] {
  let output : Array[Int32] = []
  truetype_push_i16_for_test(output, -1)
  for _ in 0..<8 {
    output.push(0)
  }
  for component in components {
    let (flags, glyph_index, extra_bytes) = component
    truetype_push_u16_for_test(output, flags)
    truetype_push_u16_for_test(output, glyph_index)
    for _ in 0..<extra_bytes {
      output.push(0)
    }
  }
  output
}

///|
fn truetype_glyf_table_for_test(
  glyphs : ArrayView[Array[Int32]],
) -> (Array[Int32], Array[Int32]) {
  let glyf : Array[Int32] = []
  let offsets : Array[Int32] = [0]
  let mut offset = 0
  for glyph in glyphs {
    truetype_append_for_test(glyf, glyph)
    offset += glyph.length()
    offsets.push(offset)
  }
  (glyf, offsets)
}

///|
fn truetype_subset_font_fixture_for_test() -> @core.PdfBytes {
  let (glyf, offsets) = truetype_glyf_table_for_test([
    truetype_simple_glyph_for_test(),
    truetype_simple_glyph_for_test(),
  ])
  truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 1)),
    ("name", [0xAA, 0xBB, 0xCC, 0xDD, 0xEE]),
    ("maxp", truetype_maxp_table_for_test(2)),
    (
      "cmap",
      truetype_cmap_table_for_test([
        (3, 1, truetype_format6_subtable_for_test(65, [1])),
      ]),
    ),
    ("loca", truetype_loca_long_table_for_test(offsets)),
    ("glyf", glyf),
  ])
}

///|
fn truetype_width_font_for_test() -> @core.PdfBytes {
  truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(2000, 0, 0, 1000, 1000, 1)),
    ("maxp", truetype_maxp_table_for_test(6)),
    ("hhea", truetype_hhea_table_for_test(3)),
    ("hmtx", truetype_hmtx_table_for_test([1000, 1500, 1800])),
    (
      "cmap",
      truetype_cmap_table_for_test([
        (3, 1, truetype_format6_subtable_for_test(65, [1, 5])),
      ]),
    ),
  ])
}

///|
fn truetype_parse_font_for_test() -> @core.PdfBytes {
  let (glyf, offsets) = truetype_glyf_table_for_test([
    truetype_simple_glyph_for_test(),
    truetype_simple_glyph_for_test(),
  ])
  truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, -50, -20, 900, 1000, 1)),
    ("maxp", truetype_maxp_table_for_test(2)),
    ("hhea", truetype_hhea_table_for_test(2)),
    ("hmtx", truetype_hmtx_table_for_test([1000, 1500])),
    ("OS/2", truetype_os2_table_for_test(2, 500, 800, -200, 450, 700)),
    ("post", truetype_post_table_for_test(11)),
    (
      "cmap",
      truetype_cmap_table_for_test([
        (3, 1, truetype_format6_subtable_for_test(65, [1])),
      ]),
    ),
    ("loca", truetype_loca_long_table_for_test(offsets)),
    ("glyf", glyf),
  ])
}

///|
test "pdf_truetype_cmaps returns cmap platform encoding pairs" {
  let font = truetype_bytes_for_test([
    0x00, 0x01, 0x00, 0x00, // scaler type
     0x00, 0x01, // numTables
     0x00, 0x00, 0x00, 0x00, 0x00, 0x00, // search metadata
     0x63, 0x6D, 0x61, 0x70, // cmap
     0x00, 0x00, 0x00, 0x00, // checksum
     0x00, 0x00, 0x00, 0x1C, // offset
     0x00, 0x00, 0x00, 0x14, // length
     0x00, 0x00, // cmap version
     0x00, 0x02, // cmap records
     0x00, 0x03, 0x00, 0x01, 0x00, 0x00, 0x00, 0x14, 0x00, 0x01, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x14,
  ])
  @test.assert_eq(@pdflite.pdf_truetype_cmaps(font), [(1, 0), (3, 1)])
}

///|
test "pdf_truetype_cmaps scans past non-cmap tables" {
  let font = truetype_bytes_for_test([
    0x00, 0x01, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x68,
    0x65, 0x61, 0x64, // head
     0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x2C, 0x00, 0x00, 0x00, 0x00, 0x63,
    0x6D, 0x61, 0x70, // cmap
     0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x2C, 0x00, 0x00, 0x00, 0x0C, 0x00,
    0x00, 0x00, 0x01, 0x00, 0x03, 0x00, 0x0A, 0x00, 0x00, 0x00, 0x0C,
  ])
  @test.assert_eq(@pdflite.pdf_truetype_cmaps(font), [(3, 10)])
}

///|
test "pdf_truetype_cmaps ignores malformed tails after complete records" {
  let font = truetype_bytes_for_test([
    0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x63,
    0x6D, 0x61, 0x70, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1C, 0x00, 0x00,
    0x00, 0x14, 0x00, 0x00, 0x00, 0x02, 0x00, 0x03, 0x00, 0x01, 0x00, 0x00, 0x00,
    0x14, 0x00, 0x01, // truncated second record
  ])
  @test.assert_eq(@pdflite.pdf_truetype_cmaps(font), [(3, 1)])
  @test.assert_eq(
    @pdflite.pdf_truetype_cmaps(truetype_bytes_for_test([0x00])),
    [],
  )
}

///|
test "pdf_truetype_tables reads table directory records" {
  let font = truetype_table_font_for_test([
    ("head", [1, 2]),
    ("maxp", [3, 4, 5]),
  ])
  @test.assert_eq(@pdflite.pdf_truetype_tables(font), [
    { tag: "head", checksum: 0x10000002U, offset: 44, length: 2, },
    { tag: "maxp", checksum: 0x10000003U, offset: 46, length: 3, },
  ])
  @test.assert_eq(
    @pdflite.pdf_truetype_table(font, "maxp"),
    Some({ tag: "maxp", checksum: 0x10000003U, offset: 46, length: 3, }),
  )
  @test.assert_eq(@pdflite.pdf_truetype_table(font, "hhea"), None)
}

///|
test "pdf_truetype_metrics reads cpdftruetype table prerequisites" {
  let font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(2048, -100, -200, 1000, 1500, 1)),
    ("maxp", truetype_maxp_table_for_test(3)),
    ("hhea", truetype_hhea_table_for_test(3)),
    ("hmtx", truetype_hmtx_table_for_test([500, 750, 1000])),
  ])
  @test.assert_eq(try! @pdflite.pdf_truetype_metrics(font), {
    units_per_em: 2048,
    minx: -49,
    miny: -98,
    maxx: 488,
    maxy: 732,
    index_to_loc_format: 1,
    num_glyphs: 3,
    num_of_long_hor_metrics: 3,
    advance_widths: [500, 750, 1000],
    max_width: 488,
  })
  let missing_hmtx : Result[@truetype.PdfTrueTypeMetrics, Error] = try
    @pdflite.pdf_truetype_metrics(
      truetype_table_font_for_test([
        ("head", truetype_head_table_for_test(1000, 0, 0, 10, 10, 0)),
        ("maxp", truetype_maxp_table_for_test(1)),
        ("hhea", truetype_hhea_table_for_test(1)),
      ]),
    )
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard missing_hmtx
    is Err(@core.PdfError::SoftError("No hmtx table found in TrueType font")) else {
    fail("expected missing hmtx table to fail")
  }
}

///|
test "pdf_truetype_metrics mirrors source optional hhea default" {
  let font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, -10, -20, 30, 40, 0)),
    ("maxp", truetype_maxp_table_for_test(1)),
    ("hmtx", truetype_hmtx_table_for_test([500])),
  ])
  @test.assert_eq(try! @pdflite.pdf_truetype_metrics(font), {
    units_per_em: 1000,
    minx: -10,
    miny: -20,
    maxx: 30,
    maxy: 40,
    index_to_loc_format: 0,
    num_glyphs: 1,
    num_of_long_hor_metrics: 0,
    advance_widths: [],
    max_width: 0,
  })
}

///|
test "pdf_truetype_widths maps encoding codes through cmap and hmtx" {
  let font = truetype_width_font_for_test()
  @test.assert_eq(
    try! @pdflite.pdf_truetype_widths(font, PdfWinAnsiEncoding, 65, 67, [65, 66]),
    [
      750, // U+0041 maps to glyph 1, width 1500 at 2000 units/em.
       900, // U+0042 maps beyond hmtx, so cpdf uses the final hmtx width.
       0, // U+0043 is not in the main subset.
    ],
  )
  @test.assert_eq(
    try! @pdflite.pdf_truetype_widths(font, PdfWinAnsiEncoding, 67, 67, [67]),
    [1000],
  )
  let reversed : Result[Array[Int32], Error] = try
    @pdflite.pdf_truetype_widths(font, PdfWinAnsiEncoding, 68, 67, [68])
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard reversed is Err(@core.PdfError::SoftError("lastchar < firstchar")) else {
    fail("expected reversed character range to fail")
  }
}

///|
test "pdf_truetype_widths_higher uses positional subset codepoints" {
  @test.assert_eq(
    try! @pdflite.pdf_truetype_widths_higher(
      truetype_width_font_for_test(),
      33,
      35,
      [65, 66, 67],
    ),
    [750, 900, 1000],
  )
}

///|
test "pdf_truetype_partition_subsets mirrors source find_main" {
  let partition = @pdflite.pdf_truetype_partition_subsets(PdfWinAnsiEncoding, [
    65, 0x20AC, 66, 0x0100, 67,
  ])
  @test.assert_eq(partition.main_subset, [65, 66, 67])
  @test.assert_eq(partition.higher_subsets, [[0x20AC, 0x0100]])

  let values : Array[Int32] = []
  for index in 0..<225 {
    values.push(300 + index)
  }
  let chunked = @pdflite.pdf_truetype_partition_subsets(
    PdfImplicitInFontFile,
    values,
  )
  let empty : Array[Int32] = []
  @test.assert_eq(chunked.main_subset, empty)
  @test.assert_eq(chunked.higher_subsets.length(), 2)
  @test.assert_eq(chunked.higher_subsets[0].length(), 224)
  @test.assert_eq(chunked.higher_subsets[1], [524])
}

///|
test "pdf_truetype_higher_tounicode maps higher subset codes" {
  @test.assert_eq(
    try! @pdflite.pdf_truetype_higher_tounicode([0x41, 0x20AC, 0x1D11E]),
    Some([
      (33, truetype_bytes_for_test([0x00, 0x41])),
      (34, truetype_bytes_for_test([0x20, 0xAC])),
      (35, truetype_bytes_for_test([0xD8, 0x34, 0xDD, 0x1E])),
    ]),
  )
  @test.assert_eq(try! @pdflite.pdf_truetype_higher_tounicode([]), None)
}

///|
test "pdf_truetype_parse builds main and higher subset records" {
  let parsed = try! @pdflite.pdf_truetype_parse(
    truetype_parse_font_for_test(),
    PdfWinAnsiEncoding,
    [65, 0x0100],
  )
  @test.assert_eq(parsed.length(), 2)
  let main = parsed[0]
  @test.assert_eq(main.flags, 96)
  @test.assert_eq(main.minx, -50)
  @test.assert_eq(main.maxx, 900)
  @test.assert_eq(main.ascent, 800)
  @test.assert_eq(main.descent, -200)
  @test.assert_eq(main.capheight, 700)
  @test.assert_eq(main.xheight, 450)
  @test.assert_eq(main.avgwidth, 500)
  @test.assert_eq(main.maxwidth, 1500)
  @test.assert_eq(main.firstchar, 65)
  @test.assert_eq(main.lastchar, 65)
  @test.assert_eq(main.widths, [1500])
  @test.assert_eq(main.subset, [65])
  @test.assert_eq(main.tounicode, None)
  @test.assert_eq(
    @pdflite.pdf_truetype_cmap_glyph(main.subset_fontfile, 65),
    Some(1),
  )

  let higher = parsed[1]
  @test.assert_eq(higher.flags, 68)
  @test.assert_eq(higher.firstchar, 33)
  @test.assert_eq(higher.lastchar, 33)
  @test.assert_eq(higher.widths, [1000])
  @test.assert_eq(higher.subset, [0x0100])
  @test.assert_eq(
    higher.tounicode,
    Some([(33, truetype_bytes_for_test([0x01, 0x00]))]),
  )
  @test.assert_eq(
    @pdflite.pdf_truetype_cmap_glyph(higher.subset_fontfile, 33),
    Some(0),
  )
}

///|
test "pdf_truetype_parse refuses subsets with no main encoding characters" {
  let parsed : Result[Array[@truetype.PdfTrueTypeParsedSubset], Error] = try
    @pdflite.pdf_truetype_parse(
      truetype_parse_font_for_test(),
      PdfImplicitInFontFile,
      [0x0100],
    )
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard parsed
    is Err(
      @core.PdfError::SoftError(
        "Cpdftruetype: Refusing to create font with no characters",
      ),
    ) else {
    fail("expected empty main TrueType subset to fail")
  }
}

///|
test "pdf_truetype_descriptor_metrics reads OS2 and post tables" {
  let font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(2000, 0, 0, 1000, 1000, 0)),
    ("OS/2", truetype_os2_table_for_test(2, 600, 1600, -400, 900, 1400)),
    ("post", truetype_post_table_for_test(12)),
  ])
  @test.assert_eq(try! @pdflite.pdf_truetype_descriptor_metrics(font), {
    ascent: 800,
    descent: -200,
    capheight: 700,
    xheight: 450,
    avgwidth: 300,
    italicangle: 12,
    nonsymbolic_flags: 96,
    symbolic_flags: 68,
  })

  let no_post_font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 0)),
    ("OS/2", truetype_os2_table_for_test(0, 500, 800, -200, 900, 700)),
  ])
  @test.assert_eq(try! @pdflite.pdf_truetype_descriptor_metrics(no_post_font), {
    ascent: 800,
    descent: -200,
    capheight: 0,
    xheight: 0,
    avgwidth: 500,
    italicangle: 0,
    nonsymbolic_flags: 32,
    symbolic_flags: 4,
  })
}

///|
test "pdf_truetype_descriptor_metrics requires OS2 like source parser" {
  let missing_os2 : Result[@truetype.PdfTrueTypeDescriptorMetrics, Error] = try
    @pdflite.pdf_truetype_descriptor_metrics(
      truetype_table_font_for_test([
        ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 0)),
      ]),
    )
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard missing_os2
    is Err(@core.PdfError::SoftError("No os/2 table found in truetype font")) else {
    fail("expected missing OS/2 table to fail")
  }
}

///|
test "pdf_truetype_loca_offsets decodes short and long formats" {
  let short_font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 0)),
    ("maxp", truetype_maxp_table_for_test(3)),
    ("loca", truetype_loca_short_table_for_test([0, 4, 4, 10])),
  ])
  @test.assert_eq(try! @pdflite.pdf_truetype_loca_offsets(short_font), [
    0, 4, 4, 10,
  ])

  let long_font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 1)),
    ("maxp", truetype_maxp_table_for_test(2)),
    ("loca", truetype_loca_long_table_for_test([0, 7, 20])),
  ])
  @test.assert_eq(try! @pdflite.pdf_truetype_loca_offsets(long_font), [0, 7, 20])
}

///|
test "pdf_truetype_loca_offsets reports source errors" {
  let unknown_format : Result[Array[Int32], Error] = try
    @pdflite.pdf_truetype_loca_offsets(
      truetype_table_font_for_test([
        ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 2)),
        ("maxp", truetype_maxp_table_for_test(1)),
        ("loca", truetype_loca_short_table_for_test([0, 2])),
      ]),
    )
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard unknown_format
    is Err(
      @core.PdfError::SoftError("Unknown indexToLocFormat in read_loca_table"),
    ) else {
    fail("expected unknown indexToLocFormat to fail")
  }

  let missing_loca : Result[Array[Int32], Error] = try
    @pdflite.pdf_truetype_loca_offsets(
      truetype_table_font_for_test([
        ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 0)),
        ("maxp", truetype_maxp_table_for_test(1)),
      ]),
    )
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard missing_loca
    is Err(@core.PdfError::SoftError("No loca table found in TrueType font")) else {
    fail("expected missing loca table to fail")
  }
}

///|
test "pdf_truetype_expand_composite_glyphs expands nested components" {
  let simple = truetype_simple_glyph_for_test()
  let composite_parent = truetype_composite_glyph_for_test([
    (0x0021, 2, 4),
    (0x0040, 3, 6),
  ])
  let composite_child = truetype_composite_glyph_for_test([(0, 0, 2)])
  let (glyf, offsets) = truetype_glyf_table_for_test([
    simple,
    composite_parent,
    composite_child,
    truetype_simple_glyph_for_test(),
  ])
  let font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 1)),
    ("maxp", truetype_maxp_table_for_test(4)),
    ("loca", truetype_loca_long_table_for_test(offsets)),
    ("glyf", glyf),
  ])
  @test.assert_eq(
    try! @pdflite.pdf_truetype_expand_composite_glyphs(font, [1]),
    [0, 1, 2, 3],
  )
  @test.assert_eq(try! @pdflite.pdf_truetype_glyph_byte_ranges(font, [1]), [
    { glyph_index: 0, start_offset: 0, end_offset: 10, },
    { glyph_index: 1, start_offset: 10, end_offset: 38, },
    { glyph_index: 2, start_offset: 38, end_offset: 54, },
    { glyph_index: 3, start_offset: 54, end_offset: 64, },
  ])
}

///|
test "pdf_truetype_expand_composite_glyphs sorts and validates glyph indices" {
  let (glyf, offsets) = truetype_glyf_table_for_test([
    truetype_simple_glyph_for_test(),
    truetype_simple_glyph_for_test(),
    truetype_simple_glyph_for_test(),
  ])
  let font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 1)),
    ("maxp", truetype_maxp_table_for_test(3)),
    ("loca", truetype_loca_long_table_for_test(offsets)),
    ("glyf", glyf),
  ])
  @test.assert_eq(
    try! @pdflite.pdf_truetype_expand_composite_glyphs(font, [2, 0, 2]),
    [0, 2],
  )
  let invalid : Result[Array[Int32], Error] = try
    @pdflite.pdf_truetype_expand_composite_glyphs(font, [3])
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard invalid
    is Err(@core.PdfError::SoftError("Invalid TrueType glyph index")) else {
    fail("expected invalid glyph index to fail")
  }
}

///|
test "pdf_truetype_expand_composite_glyphs requires glyf table" {
  let missing_glyf : Result[Array[Int32], Error] = try
    @pdflite.pdf_truetype_expand_composite_glyphs(
      truetype_table_font_for_test([
        ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 1)),
        ("maxp", truetype_maxp_table_for_test(1)),
        ("loca", truetype_loca_long_table_for_test([0, 10])),
      ]),
      [0],
    )
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard missing_glyf
    is Err(@core.PdfError::SoftError("No glyf table found in TrueType font")) else {
    fail("expected missing glyf table to fail")
  }
}

///|
test "pdf_truetype_subset_glyf_table copies notdef subset glyphs and composites" {
  let simple = truetype_simple_glyph_for_test()
  let composite = truetype_composite_glyph_for_test([(0, 2, 2)])
  let glyph2 : Array[Int32] = []
  truetype_append_for_test(glyph2, truetype_simple_glyph_for_test())
  glyph2.push(0xAB)
  let glyph3 = truetype_simple_glyph_for_test()
  let (glyf, offsets) = truetype_glyf_table_for_test([
    simple, composite, glyph2, glyph3,
  ])
  let font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 1)),
    ("maxp", truetype_maxp_table_for_test(4)),
    (
      "cmap",
      truetype_cmap_table_for_test([
        (3, 1, truetype_format6_subtable_for_test(65, [1, 3])),
      ]),
    ),
    ("loca", truetype_loca_long_table_for_test(offsets)),
    ("glyf", glyf),
  ])
  @test.assert_eq(try! @pdflite.pdf_truetype_subset_glyph_indices(font, [65]), [
    0, 1, 2,
  ])
  let table = try! @pdflite.pdf_truetype_subset_glyf_table(font, [65])
  let expected : Array[Int32] = []
  truetype_append_for_test(expected, simple)
  truetype_append_for_test(expected, composite)
  truetype_append_for_test(expected, glyph2)
  truetype_append_for_test(expected, [0, 0, 0])
  @test.assert_eq(table.length, 37)
  @test.assert_eq(@core.pdf_int_array_of_bytes(table.bytes), expected)
}

///|
test "pdf_truetype_subset_loca_table rewrites gaps and short entries" {
  let simple = truetype_simple_glyph_for_test()
  let composite = truetype_composite_glyph_for_test([(0, 2, 2)])
  let glyph2 : Array[Int32] = []
  truetype_append_for_test(glyph2, truetype_simple_glyph_for_test())
  glyph2.push(0xAB)
  let (long_glyf, long_offsets) = truetype_glyf_table_for_test([
    simple,
    composite,
    glyph2,
    truetype_simple_glyph_for_test(),
  ])
  let long_font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 1)),
    ("maxp", truetype_maxp_table_for_test(4)),
    (
      "cmap",
      truetype_cmap_table_for_test([
        (3, 1, truetype_format6_subtable_for_test(65, [1])),
      ]),
    ),
    ("loca", truetype_loca_long_table_for_test(long_offsets)),
    ("glyf", long_glyf),
  ])
  @test.assert_eq(
    @core.pdf_int_array_of_bytes(
      try! @pdflite.pdf_truetype_subset_loca_table(long_font, [65]),
    ),
    [
      0, 0, 0, 0, // glyph 0
       0, 0, 0, 10, // glyph 1
       0, 0, 0, 26, // glyph 2
       0, 0, 0, 37, // skipped glyph 3
       0, 0, 0, 37, // sentinel
    ],
  )

  let (short_glyf, short_offsets) = truetype_glyf_table_for_test([
    truetype_simple_glyph_for_test(),
    truetype_simple_glyph_for_test(),
  ])
  let short_font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 0)),
    ("maxp", truetype_maxp_table_for_test(2)),
    (
      "cmap",
      truetype_cmap_table_for_test([
        (3, 1, truetype_format6_subtable_for_test(65, [1])),
      ]),
    ),
    ("loca", truetype_loca_short_table_for_test(short_offsets)),
    ("glyf", short_glyf),
  ])
  @test.assert_eq(
    @core.pdf_int_array_of_bytes(
      try! @pdflite.pdf_truetype_subset_loca_table(short_font, [65]),
    ),
    [
      0, 0, // glyph 0
       0, 5, // glyph 1
       0, 10, // sentinel
       0, 0, // padding
    ],
  )
}

///|
test "pdf_truetype_subset_cmap_table writes source format 6 table" {
  let font = truetype_cmap_font_for_test([
    (3, 1, truetype_format6_subtable_for_test(65, [7, 8])),
  ])
  let table = try! @pdflite.pdf_truetype_subset_cmap_table(font, [65, 70])
  @test.assert_eq(table.length, 26)
  @test.assert_eq(@core.pdf_int_array_of_bytes(table.bytes), [
    0, 0, // table version
     0, 1, // one encoding table
     0, 1, // platform ID
     0, 0, // platform encoding ID
     0, 0, 0, 12, // subtable offset
     0, 6, // format
     0, 14, // subtable length
     0, 0, // language
     0, 33, // first character code
     0, 2, // entry count
     0, 7, // U+0041 glyph
     0, 0, // missing U+0046 glyph
     0, 0, // padding
  ])
}

///|
test "pdf_truetype_subset_font assembles source table directory" {
  let subset = try! @pdflite.pdf_truetype_subset_font(
    truetype_subset_font_fixture_for_test(),
    [65],
  )
  @test.assert_eq(@core.pdf_int_array_of_bytes(subset[0:12]), [
    0, 1, 0, 0, // scaler type
     0, 5, // numTables
     0, 64, // searchRange = 16 * 2^floor(log2 5)
     0, 2, // entrySelector = floor(log2 5)
     0, 16, // rangeShift = numTables * 16 - searchRange
  ])
  @test.assert_eq(@pdflite.pdf_truetype_tables(subset), [
    { tag: "head", checksum: 0x10000036U, offset: 92, length: 54, },
    { tag: "maxp", checksum: 0x10000006U, offset: 146, length: 6, },
    { tag: "cmap", checksum: 0x10000018U, offset: 152, length: 24, },
    { tag: "loca", checksum: 0x1000000CU, offset: 176, length: 12, },
    { tag: "glyf", checksum: 0x10000014U, offset: 188, length: 20, },
  ])
  @test.assert_eq(@pdflite.pdf_truetype_table(subset, "name"), None)
  @test.assert_eq(subset.length(), 208)
  @test.assert_eq(@pdflite.pdf_truetype_cmap_glyph(subset, 65), Some(1))
}

///|
test "pdf_truetype_subset_font rewrites implicit cmap and shifts later tables" {
  let subset = try! @pdflite.pdf_truetype_subset_font(
    truetype_subset_font_fixture_for_test(),
    [65, 70],
    rewrite_cmap=true,
  )
  @test.assert_eq(@pdflite.pdf_truetype_tables(subset), [
    { tag: "head", checksum: 0x10000036U, offset: 92, length: 54, },
    { tag: "maxp", checksum: 0x10000006U, offset: 146, length: 6, },
    { tag: "cmap", checksum: 0x10000018U, offset: 152, length: 26, },
    { tag: "loca", checksum: 0x1000000CU, offset: 180, length: 12, },
    { tag: "glyf", checksum: 0x10000014U, offset: 192, length: 20, },
  ])
  @test.assert_eq(subset.length(), 212)
  @test.assert_eq(@pdflite.pdf_truetype_cmap_glyph(subset, 33), Some(1))
  @test.assert_eq(@pdflite.pdf_truetype_cmap_glyph(subset, 34), Some(0))
  @test.assert_eq(@pdflite.pdf_truetype_cmap_glyph(subset, 65), None)
}

///|
test "pdf_truetype_cmap_glyphs reads source-supported format 6 tables" {
  let font = truetype_cmap_font_for_test([
    (3, 1, truetype_format6_subtable_for_test(30, [7, 8, 9])),
  ])
  @test.assert_eq(@pdflite.pdf_truetype_cmap_glyphs(font), [
    { codepoint: 30, glyph_index: 7, },
    { codepoint: 31, glyph_index: 8, },
    { codepoint: 32, glyph_index: 9, },
  ])
  @test.assert_eq(@pdflite.pdf_truetype_cmap_glyph(font, 31), Some(8))
  @test.assert_eq(@pdflite.pdf_truetype_cmap_glyph(font, 99), None)
}

///|
test "pdf_truetype_cmap_glyphs merges large overlapping tables in place" {
  // a later table replaces an earlier one's mapping where it stands, and
  // adds the rest after; thousands of codepoints, as in a real font
  let first = Array::makei(20000, i => i + 1)
  let second = Array::makei(20000, i => i + 2)
  let font = truetype_cmap_font_for_test([
    (3, 1, truetype_format6_subtable_for_test(0, first)),
    (3, 10, truetype_format6_subtable_for_test(10000, second)),
  ])
  let entries = @pdflite.pdf_truetype_cmap_glyphs(font)
  @test.assert_eq(entries.length(), 30000)
  for codepoint, entry in entries {
    @test.assert_eq(entry.codepoint, codepoint)
    let expected = if codepoint < 10000 {
      codepoint + 1
    } else {
      codepoint - 10000 + 2
    }
    @test.assert_eq(entry.glyph_index, expected)
  }
}

///|
test "pdf_truetype_cmap_glyphs keeps encounter order when later tables add lower codepoints" {
  // not sorted: a later table's lower codepoints come after the earlier
  // table's, across formats, and a replaced mapping keeps its place
  let font = truetype_cmap_font_for_test([
    (3, 1, truetype_format6_subtable_for_test(100, [1, 2, 3])),
    (3, 10, truetype_format4_range_offset_subtable_for_test()),
  ])
  @test.assert_eq(@pdflite.pdf_truetype_cmap_glyphs(font), [
    { codepoint: 100, glyph_index: 1, },
    { codepoint: 101, glyph_index: 2, },
    { codepoint: 102, glyph_index: 3, },
    { codepoint: 70, glyph_index: 15, },
    { codepoint: 71, glyph_index: 16, },
  ])
  let replaced = truetype_cmap_font_for_test([
    (3, 1, truetype_format6_subtable_for_test(69, [5, 6, 7])),
    (3, 10, truetype_format4_range_offset_subtable_for_test()),
  ])
  @test.assert_eq(@pdflite.pdf_truetype_cmap_glyphs(replaced), [
    { codepoint: 69, glyph_index: 5, },
    { codepoint: 70, glyph_index: 15, },
    { codepoint: 71, glyph_index: 16, },
  ])
}

///|
test "pdf_truetype_cmap_glyphs reads format 4 range-offset glyph arrays" {
  let font = truetype_cmap_font_for_test([
    (3, 1, truetype_format4_range_offset_subtable_for_test()),
  ])
  @test.assert_eq(@pdflite.pdf_truetype_cmap_glyphs(font), [
    { codepoint: 70, glyph_index: 15, },
    { codepoint: 71, glyph_index: 16, },
  ])
  @test.assert_eq(@pdflite.pdf_truetype_cmap_glyph(font, 70), Some(15))
}

///|
test "pdf_truetype_cmap_glyphs mirrors source table replacement and no-cmap fallback" {
  let format0_font = truetype_cmap_font_for_test([
    (1, 0, truetype_format0_subtable_for_test(65, 9)),
  ])
  @test.assert_eq(@pdflite.pdf_truetype_cmap_glyph(format0_font, 65), Some(9))

  let font = truetype_cmap_font_for_test([
    (3, 1, truetype_format6_subtable_for_test(65, [1])),
    (3, 10, truetype_format6_subtable_for_test(65, [2, 3])),
  ])
  @test.assert_eq(@pdflite.pdf_truetype_cmaps(font), [(3, 10), (3, 1)])
  @test.assert_eq(@pdflite.pdf_truetype_cmap_glyphs(font), [
    { codepoint: 65, glyph_index: 2, },
    { codepoint: 66, glyph_index: 3, },
  ])
  @test.assert_eq(
    @pdflite.pdf_truetype_cmap_glyphs(
      truetype_bytes_for_test([
        0x00, 0x01, 0x00, 0x00, // scaler type
         0x00, 0x00, // no table records
         0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
      ]),
    ).length(),
    256,
  )
  @test.assert_eq(
    @pdflite.pdf_truetype_cmap_glyph(
      truetype_bytes_for_test([
        0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
      ]),
      200,
    ),
    Some(200),
  )
}

///|
test "pdf_truetype subsetters reject int32-wrapping and out-of-bounds loca ranges" {
  // Craft a long-format loca entry where range.end_offset = 0x7FFFFFFE so
  // `glyf.offset + range.end_offset` would wrap negative in 32-bit arithmetic.
  let (glyf, _) = truetype_glyf_table_for_test([
    truetype_simple_glyph_for_test(),
    truetype_simple_glyph_for_test(),
  ])
  let wrapping_font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 1)),
    ("maxp", truetype_maxp_table_for_test(2)),
    (
      "cmap",
      truetype_cmap_table_for_test([
        (3, 1, truetype_format6_subtable_for_test(65, [1])),
      ]),
    ),
    ("loca", truetype_loca_long_table_for_test([0, 10, 0x7FFFFFFE])),
    ("glyf", glyf),
  ])
  let glyf_err : Result[@truetype.PdfTrueTypeSubsetTable, Error] = try
    @pdflite.pdf_truetype_subset_glyf_table(wrapping_font, [65])
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard glyf_err is Err(@core.PdfError::SoftError(_)) else {
    fail("expected int32-wrapping loca range to fail subset_glyf_table")
  }
  let loca_err : Result[@core.PdfBytes, Error] = try
    @pdflite.pdf_truetype_subset_loca_table(wrapping_font, [65])
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard loca_err is Err(@core.PdfError::SoftError(_)) else {
    fail("expected int32-wrapping loca range to fail subset_loca_table")
  }

  // Non-monotonic loca ranges that try to amplify output length beyond glyf.length.
  let amplified_font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 1)),
    ("maxp", truetype_maxp_table_for_test(3)),
    (
      "cmap",
      truetype_cmap_table_for_test([
        (3, 1, truetype_format6_subtable_for_test(65, [1, 2])),
      ]),
    ),
    ("loca", truetype_loca_long_table_for_test([0, 20, 0, 20])),
    ("glyf", glyf),
  ])
  let amplified_err : Result[@truetype.PdfTrueTypeSubsetTable, Error] = try
    @pdflite.pdf_truetype_subset_glyf_table(amplified_font, [65, 66])
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard amplified_err is Err(@core.PdfError::SoftError(_)) else {
    fail("expected amplified non-monotonic loca ranges to fail")
  }
}

///|
test "pdf_truetype metrics enforce declared table lengths against adjacent tables" {
  // OS/2 declared length 70 (< 72) followed by padding table should fail rather
  // than reading sTypoDescender from the adjacent table.
  let short_os2 : Array[Int32] = []
  truetype_push_u16_for_test(short_os2, 0) // version 0
  truetype_push_i16_for_test(short_os2, 500) // avgwidth
  for _ in 0..<66 {
    short_os2.push(0)
  }
  let font_short_os2 = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 0)),
    ("OS/2", short_os2),
    ("post", truetype_post_table_for_test(0)),
  ])
  let os2_err : Result[@truetype.PdfTrueTypeDescriptorMetrics, Error] = try
    @pdflite.pdf_truetype_descriptor_metrics(font_short_os2)
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard os2_err is Err(@core.PdfError::SoftError(_)) else {
    fail("expected truncated OS/2 table to fail")
  }

  // OS/2 version 2 with length 72 (< 90) followed by adjacent data must fail.
  let short_os2_v2 : Array[Int32] = []
  truetype_push_u16_for_test(short_os2_v2, 2) // version 2
  truetype_push_i16_for_test(short_os2_v2, 500)
  for _ in 0..<68 {
    short_os2_v2.push(0)
  }
  let font_short_os2_v2 = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 0)),
    ("OS/2", short_os2_v2),
    ("pad ", Array::make(32, 0)),
  ])
  let os2_v2_err : Result[@truetype.PdfTrueTypeDescriptorMetrics, Error] = try
    @pdflite.pdf_truetype_descriptor_metrics(font_short_os2_v2)
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard os2_v2_err is Err(@core.PdfError::SoftError(_)) else {
    fail("expected truncated OS/2 v2 table to fail")
  }

  // hmtx shorter than hhea.numOfLongHorMetrics * 4 followed by adjacent table must fail.
  let font_short_hmtx = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 0)),
    ("maxp", truetype_maxp_table_for_test(4)),
    ("hhea", truetype_hhea_table_for_test(4)),
    ("hmtx", truetype_hmtx_table_for_test([500])),
    ("pad ", Array::make(32, 0)),
  ])
  let hmtx_err : Result[@truetype.PdfTrueTypeMetrics, Error] = try
    @pdflite.pdf_truetype_metrics(font_short_hmtx)
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard hmtx_err is Err(@core.PdfError::SoftError(_)) else {
    fail("expected truncated hmtx table to fail")
  }
}

///|
test "pdf_truetype_subset_font rejects duplicate required table tags" {
  let (glyf, offsets) = truetype_glyf_table_for_test([
    truetype_simple_glyph_for_test(),
    truetype_simple_glyph_for_test(),
  ])
  let dup_font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 1)),
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 1)),
    ("maxp", truetype_maxp_table_for_test(2)),
    (
      "cmap",
      truetype_cmap_table_for_test([
        (3, 1, truetype_format6_subtable_for_test(65, [1])),
      ]),
    ),
    ("loca", truetype_loca_long_table_for_test(offsets)),
    ("glyf", glyf),
  ])
  let res : Result[@core.PdfBytes, Error] = try
    @pdflite.pdf_truetype_subset_font(dup_font, [65])
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  guard res is Err(@core.PdfError::SoftError("Duplicate TrueType head table")) else {
    fail("expected duplicate head table to be rejected")
  }
}

///|
test "pdf_truetype_expand_composite_glyphs expands deep composite chains linearly" {
  let chain_len = 1000
  let glyphs : Array[Array[Int32]] = []
  for i in 0..<chain_len {
    // Reference i + 1 twice (MORE_COMPONENTS on first entry) to exercise dedup.
    glyphs.push(
      truetype_composite_glyph_for_test([(0x0020, i + 1, 2), (0, i + 1, 2)]),
    )
  }
  glyphs.push(truetype_simple_glyph_for_test())
  let (glyf, offsets) = truetype_glyf_table_for_test(glyphs)
  let font = truetype_table_font_for_test([
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 1)),
    ("maxp", truetype_maxp_table_for_test(chain_len + 1)),
    ("loca", truetype_loca_long_table_for_test(offsets)),
    ("glyf", glyf),
  ])
  let expanded = try! @pdflite.pdf_truetype_expand_composite_glyphs(font, [0])
  @test.assert_eq(expanded, Array::makei(chain_len + 1, i => i))
}

///|
test "pdf_truetype_subset_font aligns directory offsets with OOB ignored table and trailing loca bytes" {
  let (glyf, offsets) = truetype_glyf_table_for_test([
    truetype_boxed_glyph_for_test((10, 20, 30, 40)),
    truetype_boxed_glyph_for_test((-5, 0, 50, 60)),
  ])
  let loca = truetype_loca_short_table_for_test(offsets)
  // Append 10 trailing bytes to source loca beyond the 6 bytes needed for 2 glyphs.
  for _ in 0..<10 {
    loca.push(0xFF)
  }
  let valid_tables : Array[(String, Array[Int32])] = [
    ("head", truetype_head_table_for_test(1000, 0, 0, 1000, 1000, 0)),
    ("maxp", truetype_maxp_table_for_test(2)),
    (
      "cmap",
      truetype_cmap_table_for_test([
        (3, 1, truetype_format6_subtable_for_test(65, [1])),
      ]),
    ),
    ("loca", loca),
    ("glyf", glyf),
  ]
  // Build raw SFNT with an extra OOB non-required "ZZZZ" record at index 0.
  let total_records = valid_tables.length() + 1
  let output : Array[Int32] = []
  truetype_push_u32_for_test(output, 0x00010000)
  truetype_push_u16_for_test(output, total_records)
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, 0)
  truetype_push_u16_for_test(output, 0)
  // OOB non-required table record
  truetype_push_tag_for_test(output, "ZZZZ")
  truetype_push_u32_for_test(output, 0)
  truetype_push_u32_for_test(output, 99999)
  truetype_push_u32_for_test(output, 100)
  let mut table_offset = 12 + total_records * 16
  for record in valid_tables {
    let (tag, data) = record
    truetype_push_tag_for_test(output, tag)
    truetype_push_u32_for_test(output, 0)
    truetype_push_u32_for_test(output, table_offset)
    truetype_push_u32_for_test(output, data.length())
    table_offset += data.length()
  }
  for record in valid_tables {
    let (_, data) = record
    truetype_append_for_test(output, data)
  }
  let font = truetype_bytes_for_test(output)
  let subset = try! @pdflite.pdf_truetype_subset_font(
    font,
    [65],
    recompute_head=true,
  )
  let tables = @pdflite.pdf_truetype_tables(subset)
  @test.assert_eq(tables.length(), 5)
  @test.assert_eq(tables[0].offset, 12 + 5 * 16)
  @test.assert_eq(tables[3].tag, "loca")
  @test.assert_eq(tables[3].length, 6)
  @test.assert_eq(tables[4].tag, "glyf")
  @test.assert_eq(tables[4].offset, tables[3].offset + 8)
  assert_true(truetype_checksums_valid_for_test(subset))
  @test.assert_eq(truetype_head_bbox_for_test(subset), (-5, 0, 50, 60))
}
