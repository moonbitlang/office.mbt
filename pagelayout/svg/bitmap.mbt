///|
/// A small media poster can occupy most of a slide. Browsers sample
/// stretched BMPs linearly. Use a bounded intermediate grid for large
/// enlargements so the browser interpolates the cubic curve instead.
/// Keep native-size content, profiles and reserved/alpha bytes intact.
fn poster_png(image : @pagelayout.ImageItem) -> Bytes? {
  guard @bitmap.parse(image.data) is Some(bmp) && bmp.plain_rgb else {
    return None
  }
  // Odd factors retain every original pixel center. Take at most one
  // sample per CSS pixel at 96 dpi, with a 192x192 pixel budget, even
  // if the input requests an enormous target rectangle.
  let count = bmp.width * bmp.height
  guard [9, 5, 3]
    .iter()
    .find_first(factor => {
      let points = factor.to_double() * 72 / 96
      count <= 192 * 192 / (factor * factor) &&
      image.w_pt >= bmp.width.to_double() * points &&
      image.h_pt >= bmp.height.to_double() * points
    })
    is Some(scale) else {
    return None
  }
  let w = bmp.width * scale
  let h = bmp.height * scale
  let pixels = bmp.rgb()
  let rows : FixedArray[Double] = FixedArray::make(w * bmp.height * 3, 0)
  // Two separable Catmull-Rom passes. Clamp the sample indices at
  // boundaries, but clamp color values only after both passes.
  fn cubic(
    a : Double,
    b : Double,
    c : Double,
    d : Double,
    t : Double,
  ) -> Double {
    b +
    0.5 *
    t *
    (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)))
  }
  fn taps(i : Int32, count : Int32) -> (Int32, Int32, Int32, Int32, Double) {
    let x = (i.to_double() + 0.5) / scale.to_double() - 0.5
    let j = x.floor().to_int()
    fn bound(v : Int32) -> Int32 {
      v.clamp(min=0, max=count - 1)
    }
    (bound(j - 1), bound(j), bound(j + 1), bound(j + 2), x - j.to_double())
  }
  for x in 0..<w {
    let (a, b, c, d, t) = taps(x, bmp.width)
    for y in 0..<bmp.height {
      for channel in 0..<3 {
        let pos = y * bmp.width * 3 + channel
        fn sample(i : Int32) -> Double {
          pixels[pos + i * 3].to_int().to_double()
        }
        rows[(y * w + x) * 3 + channel] = cubic(
          sample(a),
          sample(b),
          sample(c),
          sample(d),
          t,
        )
      }
    }
  }
  let scanlines = Buffer(capacity=h * (1 + 3 * w))
  for y in 0..<h {
    scanlines.write_byte(0) // PNG filter type None
    let (a, b, c, d, t) = taps(y, bmp.height)
    for i in 0..<(3 * w) {
      fn sample(row : Int32) -> Double {
        rows[row * w * 3 + i]
      }
      let value = cubic(sample(a), sample(b), sample(c), sample(d), t)
      scanlines.write_byte(
        value.round().to_int().clamp(min=0, max=255).to_byte(),
      )
    }
  }
  Some(rgb_png(w, h, scanlines.contents()))
}

///|
/// Non-interlaced RGB8. Encode only the preview. The original bytes
/// remain available to the page model and the PDF writer.
fn rgb_png(w : Int32, h : Int32, scanlines : Bytes) -> Bytes {
  let out = Buffer()
  out.write_bytesview(b"\x89PNG\r\n\x1a\n")
  fn chunk(kind : Bytes, data : Bytes) {
    let payload = kind + data
    out.write_int_be(data.length())
    out.write_bytesview(payload)
    out.write_uint_be(@checksum.crc32(payload))
  }
  let header = Buffer()
  header.write_int_be(w)
  header.write_int_be(h)
  header.write_bytesview(b"\x08\x02\x00\x00\x00")
  chunk(b"IHDR", header.contents())
  chunk(b"IDAT", @flate.pdf_flate_encode(scanlines))
  chunk(b"IEND", b"")
  out.contents()
}
