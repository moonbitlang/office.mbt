///|
/// An uncompressed Windows RGB bitmap with validated row offsets.
pub struct Bitmap {
  priv data : Bytes
  width : Int32
  height : Int32
  /// A 24-bit BITMAPINFOHEADER has no embedded color profile or alpha.
  plain_rgb : Bool
  priv offset : Int32
  priv stride : Int32
  priv step : Int32
  priv bottom_up : Bool
}

///|
/// Share header validation between the image report and the writer.
/// The entire pixel array must fit in the input before allocating an
/// output buffer. This also bounds the row and buffer size calculations.
pub fn parse(data : Bytes) -> Bitmap? {
  guard data.length() >= 54 &&
    data.has_prefix(b"BM") &&
    data[10:]
    is [
      i32le(offset),
      i32le(header),
      i32le(width),
      i32le(rows),
      i16le(1),
      i16le(bits),
      i32le(0),
      ..,
    ] else {
    return None
  }
  guard header is (40 | 52 | 56 | 108 | 124) &&
    offset >= 14 + header &&
    offset < data.length() &&
    bits is (24 | 32) &&
    width > 0 &&
    rows != 0 &&
    rows != -2147483648 else {
    return None
  }
  let step = bits / 8
  let available = data.length() - offset
  guard width <= available / step else { return None }
  let stride = (width * step + 3) & -4
  let height = rows.abs()
  guard height <= available / stride else { return None }
  Some({
    plain_rgb: header == 40 && bits == 24,
    data,
    width,
    height,
    offset,
    stride,
    step,
    bottom_up: rows > 0,
  })
}

///|
/// Packed top-down RGB, without scanline padding or the reserved byte.
pub fn Bitmap::rgb(self : Bitmap) -> Bytes {
  let data = self.data
  let rgb : FixedArray[Byte] = FixedArray::make(self.width * self.height * 3, 0)
  let mut at = 0
  for y in 0..<self.height {
    let row = if self.bottom_up { self.height - y - 1 } else { y }
    let mut pos = self.offset + row * self.stride
    for _ in 0..<self.width {
      rgb[at] = data[pos + 2]
      rgb[at + 1] = data[pos + 1]
      rgb[at + 2] = data[pos]
      pos += self.step
      at += 3
    }
  }
  Bytes::from_array(rgb)
}
