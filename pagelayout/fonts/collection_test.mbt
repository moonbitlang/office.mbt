///|
/// An OpenType face followed by a TrueType face. The first OS/2 record
/// requests bold, so regular selection must look beyond directory zero.
fn collection_sample() -> Bytes {
  let cff = @testfonts.probe_cff()
  let ttf = @testfonts.probe_ttf()
  let bytes = (b"ttcf\x00\x01\x00\x00\x00\x00\x00\x02\x00\x00\x00\x14\x00\x00\x00\x00" +
  cff +
  ttf).to_array()
  fn write(at : Int32, value : Int32) {
    for i in 0..<4 {
      bytes[at + i] = (value >> (24 - 8 * i)).to_byte()
    }
  }
  let second = 20 + cff.length()
  write(16, second)
  for at in [20, second] {
    let tables = (bytes[at + 4].to_int() << 8) | bytes[at + 5].to_int()
    for i in 0..<tables {
      let row = at + 12 + i * 16
      let old = (bytes[row + 10].to_int() << 8) | bytes[row + 11].to_int()
      write(row + 8, at + old)
      if bytes[row] == b'O' && bytes[row + 1] == b'S' && at == 20 {
        bytes[at + old + 4] = b'\x02'
        bytes[at + old + 5] = b'\xbc'
      }
    }
  }
  Bytes::from_array(bytes)
}

///|
test "TTC style selection and explicit index produce independent standalone font programs" {
  let bytes = collection_sample()
  let fonts = @fonts.FontRegistry::new()
  fonts.register("Probe", bytes) |> ignore
  fonts.register("Probe", bytes, bold=true) |> ignore
  fonts.register("Override", bytes, face_index=0) |> ignore
  let regular = fonts.registered_face("Probe").unwrap()
  let bold = fonts.registered_face("Probe", bold=true).unwrap()
  assert_true(regular.program is Some(p) && p.has_prefix(b"\x00\x01\x00\x00"))
  assert_true(
    bold.program is None && bold.sfnt is Some(p) && p.has_prefix(b"OTTO"),
  )
  assert_eq(bold.sfnt, fonts.registered_face("Override").unwrap().sfnt)
  for face in [regular, bold] {
    assert_true(face.metrics.has_char(65))
    let data = face.sfnt.unwrap()
    assert_true(data.length() < bytes.length())
    let mut sum = 0U
    for i = 0; i < data.length(); i = i + 4 {
      sum += (data[i].to_uint() << 24) |
        (data[i + 1].to_uint() << 16) |
        (data[i + 2].to_uint() << 8) |
        data[i + 3].to_uint()
    }
    assert_eq(sum, 0xb1b0afbaU)
  }
}

///|
test "TTC validation rejects bad indices and truncated directories before registering a face" {
  let valid = collection_sample()
  let short = valid[:36].to_owned()
  for
    (bytes, index) in [
      (b"ttcf", 0),
      (short, 0),
      (valid, -1),
      (valid, 2),
      (@testfonts.probe_ttf(), 1),
    ] {
    let fonts = @fonts.FontRegistry::new()
    try fonts.register("Probe", bytes, face_index=index) catch {
      _ => assert_false(fonts.is_registered("Probe"))
    } noraise {
      _ => fail("accepted invalid font collection")
    }
  }
}
