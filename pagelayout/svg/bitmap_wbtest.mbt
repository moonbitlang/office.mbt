///|
fn tiny_poster() -> @pagelayout.ImageItem {
  // Padded 2x2, bottom-up, in BGR order. Blue, white on the second row.
  let data : FixedArray[Byte] = FixedArray::make(70, 0)
  data.blit_from_bytes(0, b"BM", 0, 2)
  data[2] = 70
  data[10] = 54
  data[14] = 40
  data[18] = 2
  data[22] = 2
  data[26] = 1
  data[28] = 24
  data.blit_from_bytes(
    54, b"\xff\x00\x00\xff\xff\xff\x00\x00\x00\x00\xff\x00\xff\x00\x00\x00", 0, 16,
  )
  {
    x_pt: 0,
    y_pt: 0,
    w_pt: 80,
    h_pt: 50,
    mime: "image/bmp",
    data: Bytes::from_array(data),
  }
}

///|
test "magnified bitmap posters preserve geometry and leave unscaled images alone" {
  let image = tiny_poster()
  let sb = StringBuilder()
  emit_image(sb, image, fill=true)
  let svg = sb.to_string()
  assert_true(
    svg.contains("width=\"80\" height=\"50\" preserveAspectRatio=\"none\""),
  )
  assert_true(svg.contains("data:image/png;base64,"))
  for
    (original, fill) in [
      (image, false),
      ({ ..image, w_pt: 1.5, h_pt: 1.5, }, true),
      ({ ..image, data: b"BM", }, true),
    ] {
    let sb = StringBuilder()
    emit_image(sb, original, fill~)
    assert_true(
      sb
      .to_string()
      .contains("data:image/bmp;base64," + base64_encode(original.data)),
    )
  }
}

///|
test "cubic poster scaling keeps sample centers, row order and the color channels" {
  guard poster_png({ ..tiny_poster(), w_pt: 8, h_pt: 8, }) is Some(bytes) else {
    fail("missing poster")
  }
  let png = @pdflite.pdf_read_png(bytes)
  assert_eq(
    (png.width, png.height, png.bit_depth, png.color_type),
    (10, 10, 8, 2),
  )
  let data = @flate.pdf_flate_decode(png.idat)
  fn rgb(x : Int32, y : Int32) -> (Int32, Int32, Int32) {
    let i = y * 31 + 1 + x * 3
    (data[i].to_int(), data[i + 1].to_int(), data[i + 2].to_int())
  }
  assert_eq(rgb(2, 2), (255, 0, 0))
  assert_eq(rgb(7, 2), (0, 255, 0))
  assert_eq(rgb(2, 7), (0, 0, 255))
  assert_eq(rgb(7, 7), (255, 255, 255))
  assert_eq(rgb(3, 2), (216, 39, 0))
}
