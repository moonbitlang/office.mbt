///|
/// Uncompressed Windows RGB bitmaps occur in PPTX pictures and the
/// poster frames of audio and video objects. PDF needs packed RGB pixels
/// in top-down order, without the scanline padding or the reserved byte.
priv struct Bitmap {
  width : Int32
  height : Int32
  offset : Int32
  stride : Int32
  step : Int32
  bottom_up : Bool
}

///|
/// Share header validation between the image report and the writer.
/// The entire pixel array must fit in the input before allocating an
/// output buffer. This also bounds the row and buffer size calculations.
fn bitmap_header(data : Bytes) -> Bitmap? {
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
  Some({ width, height, offset, stride, step, bottom_up: rows > 0, })
}

///|
fn Bitmap::image_object(self : Bitmap, data : Bytes) -> @syntax.PdfObject {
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
  let stream = @syntax.pdf_stream(
    PdfDictionary([
      (name("/Type"), PdfNameObject(name("/XObject"))),
      (name("/Subtype"), PdfNameObject(name("/Image"))),
      (name("/ColorSpace"), PdfNameObject(name("/DeviceRGB"))),
      (name("/BitsPerComponent"), PdfInteger(8)),
      // Match the smooth scaling of low-resolution posters in a browser.
      (name("/Interpolate"), PdfBoolean(true)),
      (name("/Width"), PdfInteger(self.width)),
      (name("/Height"), PdfInteger(self.height)),
      (name("/Length"), PdfInteger(rgb.length())),
    ]),
    StreamGot(Bytes::from_array(rgb)),
  )
  @pdflite.pdf_encode_stream_with_filter(
    @pdflite.PdfStreamFlate.filter_name(),
    stream,
    only_if_smaller=true,
  ) catch {
    _ => stream
  }
}
