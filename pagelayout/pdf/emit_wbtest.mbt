///|
/// A minimal sfnt holding only a `name` table with the given (platform,
/// raw string bytes) records for name ID 6.
fn sfnt_with_names(records : Array[(Int32, Bytes)]) -> Bytes {
  let out : Array[Byte] = []
  let u16 = fn(v : Int32) {
    out.push((v >> 8).to_byte())
    out.push((v & 0xFF).to_byte())
  }
  let u32 = fn(v : Int32) {
    u16(v >> 16)
    u16(v & 0xFFFF)
  }
  // offset table: version, numTables = 1, search fields
  u32(0x00010000)
  u16(1)
  u16(16)
  u16(0)
  u16(0)
  // the one table record: 'name' at offset 28
  let table = 12 + 16
  let strings = 6 + records.length() * 12
  let mut length = strings
  for record in records {
    length += record.1.length()
  }
  u32(0x6E616D65)
  u32(0)
  u32(table)
  u32(length)
  // name table header and records
  u16(0)
  u16(records.length())
  u16(strings)
  let mut offset = 0
  for record in records {
    let (platform, text) = record
    u16(platform)
    u16(if platform == 3 { 1 } else { 0 })
    u16(if platform == 3 { 0x409 } else { 0 })
    u16(6)
    u16(text.length())
    u16(offset)
    offset += text.length()
  }
  for record in records {
    for byte in record.1 {
      out.push(byte)
    }
  }
  Bytes::from_array(out)
}

///|
fn utf16be_of(text : String) -> Bytes {
  let out : Array[Byte] = []
  for i in 0..<text.length() {
    let unit = text[i].to_int()
    out.push((unit >> 8).to_byte())
    out.push((unit & 0xFF).to_byte())
  }
  Bytes::from_array(out)
}

///|
test "postscript_name reads name ID 6, preferring the Windows record" {
  inspect(
    postscript_name(
      sfnt_with_names([(1, b"MacName"), (3, utf16be_of("NotoSerif-Bold"))]),
    ).unwrap_or("-"),
    content="NotoSerif-Bold",
  )
  inspect(
    postscript_name(sfnt_with_names([(1, b"mplus1mn-regular")])).unwrap_or("-"),
    content="mplus1mn-regular",
  )
  // delimiters and spaces cannot appear in a PDF name
  inspect(
    postscript_name(sfnt_with_names([(3, utf16be_of("Odd (Name)/X"))])).unwrap_or(
      "-",
    ),
    content="OddNameX",
  )
  inspect(postscript_name(sfnt_with_names([])).unwrap_or("-"), content="-")
  inspect(postscript_name(b"\x00\x01").unwrap_or("-"), content="-")
}

///|
test "lexical_compare orders bytes, not lengths" {
  assert_true(lexical_compare(b"ab", b"b") < 0)
  assert_true(lexical_compare(b"a", b"ab") < 0)
  assert_true(lexical_compare(b"ab", b"ab") == 0)
  assert_true(lexical_compare(b"b", b"a_long_name") > 0)
}

///|
test "glow coverage falls off with distance and composites to the requested opacity" {
  assert_true(glow_strokes(5, 0).is_empty())
  for radius in [1.0, 5.0, 20.0] {
    for opacity in [0.125, 0.75, 1.0] {
      let strokes = glow_strokes(radius, opacity)
      fn coverage(distance : Double) -> Double {
        let mut result = 0.0
        for (width, alpha) in strokes {
          if width / 2 >= distance {
            result += (1 - result) * alpha
          }
        }
        result
      }
      assert_true((coverage(0) - opacity).abs() < 0.00001)
      assert_true((coverage(radius / 3) - opacity / 2).abs() < 0.00001)
      assert_true(coverage(radius / 2) < opacity * 0.1)
      assert_eq(coverage(radius), 0)
      let mut previous = 2.0 * radius
      for (width, alpha) in strokes {
        assert_true(width > 0 && width < previous)
        assert_true(alpha > 0 && alpha <= 1)
        previous = width
      }
    }
  }
}

///|
test "Calibri substitution matches cap height without changing origins or horizontal advances" {
  let options = RenderOptions::new()
  for
    (family, bold, italic, ratio) in [
      ("Calibri", false, false, 1294.0 / 1314),
      ("Calibri", true, false, 1294.0 / 1328),
      ("Calibri", false, true, 1297.0 / 1314),
      ("Calibri Light", false, true, 1294.0 / 1314),
      ("Carlito", false, false, 1.0),
      ("unknown", false, false, 1.0),
    ] {
    let face = pdf_face({ family, bold, italic, }, options)
    for composite in [false, true] {
      let ops : Array[@content.PdfContentOp] = []
      let run = @pagelayout.GlyphRun::{
        font: 0,
        size_pt: 12,
        x_pt: 13,
        baseline_pt: 21,
        text: "AB",
        advances_pt: [8, 9],
        color: @pagelayout.Color::rgb(0, 0, 0),
      }
      emit_run(ops, run, { ..face, composite, }, font_resource_name(1), 100)
      guard ops[3] is Op_Tm(matrix) else { fail("expected a text matrix") }
      assert_eq(matrix.e, 13)
      assert_eq(matrix.f, 79)
      assert_eq(matrix.a, 1)
      assert_eq(matrix.d, ratio)
    }
  }
}

///|
test "offline presentation PDFs distinguish a preloaded substitute from an authored face" {
  guard @fontoutlines.browser_sfnt("Carlito", codepoints=[65]) is Some(program) else {
    fail("missing offline font")
  }
  let model = @pagelayout.PageModel::new()
  let font = model.add_font({ family: "Calibri", bold: false, italic: false, })
  model.pages.push({
    width_pt: 100,
    height_pt: 100,
    items: [
      Text({
        font,
        text: "A",
        size_pt: 12,
        advances_pt: [8],
        x_pt: 13,
        baseline_pt: 21,
        color: @pagelayout.black,
      }),
    ],
  })
  // pptx_offline_fonts registers a bundled program under its physical
  // family. Loading the same bytes under the authored name is an override.
  for (family, ratio) in [("Carlito", 1294.0 / 1314), ("Calibri", 1.0)] {
    let fonts = @fonts.FontRegistry::new()
    fonts.register(family, program) |> ignore
    let data = render_pdf(model, options=RenderOptions::new(fonts~))
    let doc = @pdflite.pdf_read_document_from_bytes(data)
    let page = doc.pages_of_pagetree()[0]
    let ops = doc.parse_content_ops(page.content)
    let mut count = 0
    for op in ops {
      if op is Op_Tm(matrix) {
        count += 1
        assert_eq(matrix.a, 1)
        assert_eq(matrix.e, 13)
        assert_eq(matrix.f, 79)
        assert_true((matrix.d - ratio).abs() < 0.0001)
      }
    }
    assert_eq(count, 1)
  }
}

///|
test "condensed CJK keeps each ideograph centred when Klee falls back to Noto" {
  let run = @pagelayout.GlyphRun::{
    font: 0,
    size_pt: 12,
    x_pt: 13,
    baseline_pt: 21,
    text: "中水",
    advances_pt: [10, 10],
    color: @pagelayout.black,
  }
  for family in ["Klee", "Noto Sans SC"] {
    let face = pdf_face(
      { family, bold: false, italic: false, },
      RenderOptions::new(),
    )
    let ops : Array[@content.PdfContentOp] = []
    emit_run(ops, run, { ..face, composite: true, }, font_resource_name(1), 100)
    guard ops[1] is Op_Tf(_, size) &&
      ops[3] is Op_Tm(matrix) &&
      ops[4] is Op_TJ(PdfArray([_, PdfReal(adjustment), ..])) else {
      fail("expected a positioned ideograph run")
    }
    let expected = if family == "Klee" { 12.0 * 482 / 543 } else { 12.0 }
    assert_true((size - expected).abs() < 0.00001)
    assert_true((matrix.e + size / 2 - 19).abs() < 0.00001)
    assert_eq(matrix.f, 79)
    assert_true((size * (1 - adjustment / 1000) - 10).abs() < 0.00001)
  }
}
