///|
/// Retain the original pixel grid. PDF readers choose the display filter.
fn bitmap_object(bitmap : @bitmap.Bitmap) -> @syntax.PdfObject {
  let rgb = bitmap.rgb()
  let stream = @syntax.pdf_stream(
    PdfDictionary([
      (name("/Type"), PdfNameObject(name("/XObject"))),
      (name("/Subtype"), PdfNameObject(name("/Image"))),
      (name("/ColorSpace"), PdfNameObject(name("/DeviceRGB"))),
      (name("/BitsPerComponent"), PdfInteger(8)),
      (name("/Interpolate"), PdfBoolean(true)),
      (name("/Width"), PdfInteger(bitmap.width)),
      (name("/Height"), PdfInteger(bitmap.height)),
      (name("/Length"), PdfInteger(rgb.length())),
    ]),
    StreamGot(rgb),
  )
  @pdflite.pdf_encode_stream_with_filter(
    @pdflite.PdfStreamFlate.filter_name(),
    stream,
    only_if_smaller=true,
  ) catch {
    _ => stream
  }
}
