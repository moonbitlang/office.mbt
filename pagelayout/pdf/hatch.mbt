///|
/// A light diagonal is a 4-by-4 grid of square dots. As in PowerPoint's
/// PDF, put two periods in each direction in a small interpolated image.
/// Filtering the whole tile avoids the seams from rasterising adjacent
/// dashed lines independently, particularly at fractional zoom.
fn GraphicResources::hatch_image(
  self : GraphicResources,
  up : Bool,
  fg : @pagelayout.Color,
  bg : @pagelayout.Color,
) -> Int32 {
  let key = "\{up} \{fg.to_hex()} \{bg.to_hex()}"
  if self.tiles.get(key) is Some(number) {
    return number
  }
  let rgb = Buffer()
  for y in 0..<64 {
    for x in 0..<64 {
      let col = x / 8
      let row = y / 8
      let dot = if up { (col + row) % 4 == 3 } else { col % 4 == row % 4 }
      let color = if dot { fg } else { bg }
      rgb.write_byte(color.r.to_byte())
      rgb.write_byte(color.g.to_byte())
      rgb.write_byte(color.b.to_byte())
    }
  }
  let number = self.document.add_object(
    rgb_bitmap_object(rgb.to_bytes(), 64, 64),
  )
  self.tiles[key] = number
  number
}

///|
/// Pattern coordinates are in default PDF user space. Reuse the image
/// across placements, with one pattern per tile origin.
fn GraphicResources::hatch_pattern(
  self : GraphicResources,
  image : Int32,
  x : Double,
  y : Double,
) -> Int32 {
  let key = "hatch \{image} \{x} \{y}"
  if self.patterns.get(key) is Some(number) {
    return number
  }
  let data = b"q 64 0 0 64 0 0 cm /Tile Do Q\n"
  let number = self.document.add_object(
    @syntax.pdf_stream(
      PdfDictionary([
        (name("/Type"), PdfNameObject(name("/Pattern"))),
        (name("/PatternType"), PdfInteger(1)),
        (name("/PaintType"), PdfInteger(1)),
        (name("/TilingType"), PdfInteger(3)),
        (
          name("/BBox"),
          PdfArray([
            PdfInteger(0),
            PdfInteger(0),
            PdfInteger(64),
            PdfInteger(64),
          ]),
        ),
        (name("/XStep"), PdfInteger(64)),
        (name("/YStep"), PdfInteger(64)),
        (
          name("/Matrix"),
          PdfArray([0.125, 0, 0, 0.125, x, y].map(v => PdfExactReal(v))),
        ),
        (
          name("/Resources"),
          PdfDictionary([
            (
              name("/XObject"),
              PdfDictionary([(name("/Tile"), PdfIndirect(image))]),
            ),
          ]),
        ),
        (name("/Length"), PdfInteger(data.length())),
      ]),
      StreamGot(data),
    ),
  )
  self.patterns[key] = number
  number
}

///|
/// Only replace the opaque, page-aligned grid over its own solid backing.
/// An unrelated clip, alpha, rotation or offset grid needs the original
/// vector strokes. In particular, a text clip stays in force and the
/// glyphs remain searchable.
fn emit_square_hatch(
  ops : Array[@content.PdfContentOp],
  path : @pagelayout.PathItem,
  source : Array[@pagelayout.GraphicOp],
  index : Int32,
  state : PaintState,
  resources : GraphicResources,
  page : PageGraphics,
  height : Double,
) -> Bool {
  guard index >= 2 &&
    state.alpha == (1.0, 1.0) &&
    source[index - 1] is Clip(clip, rule) &&
    source[index - 2]
    is Path({ fill: Some(Solid(bg)), stroke: None, segments, fill_rule, .. }) &&
    fill_rule == rule &&
    segments == clip &&
    state.ctm is { a: 1, b: 0, c: 0, d: -1, e, f, } &&
    @hatch.square_grid(path)
    is Some({ cell: 1, rows, top, direction, right, ink, count, }) else {
    return false
  }
  let up = direction < 0
  let row = height - f + top - 0.5
  let col = e + rows[0]
  let period = (if up { col + row + 1 } else { col - row }) / 4
  guard (row - row.round()).abs() < 1.0e-7 &&
    (period - period.round()).abs() < 1.0e-7 else {
    return false
  }
  // Select a nearby full tile on the page lattice. Its bottom left is
  // one tile below its top edge in PDF's upward-pointing y axis.
  let x = (e / 8).round() * 8
  let y = height - ((height - f) / 8).round() * 8 - 8
  let image = resources.hatch_image(up, ink, bg)
  let number = resources.hatch_pattern(image, x, y)
  page.patterns[number] = ()
  ops.push(Op_q)
  ops.push(Op_cs(name("/Pattern")))
  ops.push(Op_scnName(pattern_resource_name(number), []))
  // Fill once, preserving the start of each row and a partial last dot.
  for i in 0..<count {
    let left = rows[i % 4]
    ops.push(Op_re(left, top - 0.5 + i.to_double(), right - left, 1))
  }
  ops.push(Op_f)
  ops.push(Op_Q)
  true
}
