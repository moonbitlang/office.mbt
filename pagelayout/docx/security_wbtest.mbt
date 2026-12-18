///|
test "parse_decimal rejects 310-digit overflow to infinity and read_width rejects pct overflow" {
  let huge_digits = StringBuilder()
  for _ in 0..<310 {
    huge_digits.write_char('9')
  }
  assert_eq(parse_decimal(huge_digits.to_string()), None)

  // 1e307 parses as finite, but `* 50.0` overflows to +Infinity in read_width.
  let near_max = StringBuilder()
  near_max.write_char('1')
  for _ in 0..<307 {
    near_max.write_char('0')
  }
  near_max.write_char('%')
  let xml = "<w:tcW xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\" w:type=\"pct\" w:w=\"" +
    near_max.to_string() +
    "\"/>"
  let bytes = Bytes::from_array(xml.to_array().map(c => c.to_int().to_byte()))
  let el = @xml.read_xml_bytes_limited(
    bytes,
    default_budget(),
    namespace_map=namespace_map(),
  )
  assert_true(read_width(el) is Auto)
}
