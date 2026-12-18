///|
test "parse_legacy_kerning rejects out-of-bounds and overflowing kern table directory records" {
  // Construct an SFNT directory claiming kern table at offset 0x7fff0000 length 0x20000
  let oob_sfnt = b"\x00\x01\x00\x00\x00\x01\x00\x10\x00\x00\x00\x00kern\x00\x00\x00\x00\x7f\xff\x00\x00\x00\x02\x00\x00"
  // pdflite filters out-of-bounds records so parse_legacy_kerning sees no valid kern table
  assert_eq(parse_legacy_kerning(oob_sfnt).length(), 0)
  assert_eq(@pdflite.pdf_truetype_tables(oob_sfnt).length(), 0)
}
