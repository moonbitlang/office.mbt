///|
// Every expectation here is a fact about the *source* font, read out of
// NotoSansSC-VF.ttf with fonttools — not a value this package produced.
// A bundle that decoded to something self-consistent but wrong would
// still have to disagree with these.

///|
test "the bundled program carries outlines, not just metrics" {
  guard @fontoutlines.outline_sfnt("Noto Sans SC") is Some(sfnt) else {
    fail("Noto Sans SC has no bundled outlines")
  }
  // sfnt version 0x00010000: TrueType outlines
  assert_true(sfnt is [u32be(0x00010000), ..])
  // the metrics bundle stops at `post`; a program a PDF can embed has to
  // carry the glyph descriptions and the index that finds them
  inspect(@pdflite.pdf_truetype_table(sfnt, "glyf") is Some(_), content="true")
  inspect(@pdflite.pdf_truetype_table(sfnt, "loca") is Some(_), content="true")
  inspect(sfnt.length(), content="10416220")
}

///|
test "the bundled program is the regular weight, not the thin default" {
  // NotoSansSC-VF's fvar default is wght=100, so the default master's
  // outlines are Thin. The generator instances at 400; if that step were
  // dropped the text would render visibly hairline.
  guard @fontoutlines.outline_sfnt("Noto Sans SC") is Some(sfnt) else {
    fail("Noto Sans SC has no bundled outlines")
  }
  guard @pdflite.pdf_truetype_table(sfnt, "OS/2") is Some(os2) else {
    fail("bundled program lacks an OS/2 table")
  }
  // usWeightClass follows version and xAvgCharWidth
  assert_true(sfnt[os2.offset + 4:] is [u16be(400), ..])
}

///|
test "glyph ids match the source font" {
  // Identity-H uses the glyph index as the CID, so an off-by-anything here
  // renders the wrong characters rather than failing loudly. fonttools
  // reports these ids for the instanced font.
  guard @fontoutlines.outline_sfnt("Noto Sans SC") is Some(sfnt) else {
    fail("Noto Sans SC has no bundled outlines")
  }
  let cmap : Map[Int32, Int32] = Map([])
  for entry in @pdflite.pdf_truetype_cmap_glyphs(sfnt) {
    cmap[entry.codepoint] = entry.glyph_index
  }
  debug_inspect(cmap.get(0x4E2D), content="Some(8805)") // 中
  debug_inspect(cmap.get(0x6587), content="Some(14750)") // 文
  debug_inspect(cmap.get(0x0041), content="Some(34)") // A
  debug_inspect(cmap.get(0x3002), content="Some(1142)") // 。
}

///|
test "outline lookup falls back within a family but never across" {
  // Noto Sans SC bundles a regular face only; a bold request has to get
  // the program the metrics were measured from, not nothing.
  inspect(
    @fontoutlines.outline_sfnt("Noto Sans SC", bold=true) is Some(_),
    content="true",
  )
  // Carlito bundles all four faces, so a bold request gets the bold
  // program rather than falling back to regular
  inspect(
    @fontoutlines.outline_sfnt("Carlito") ==
    @fontoutlines.outline_sfnt("Carlito", bold=true),
    content="false",
  )
  // a family with no bundled program embeds nothing rather than something
  // wrong under the right name
  inspect(@fontoutlines.outline_sfnt("Comic Sans MS") is None, content="true")
  debug_inspect(
    @fontoutlines.outlined_families(),
    content=(
      #|[
      #|  "Carlito",
      #|  "Liberation Sans",
      #|  "Liberation Serif",
      #|  "Liberation Mono",
      #|  "Noto Sans SC",
      #|]
    ),
  )
}

///|
test "browser subsets preserve cmap glyphs and required tables" {
  guard @fontoutlines.browser_sfnt("Noto Sans SC", codepoints=[
      0x4e2d, 0x6587, 65,
    ])
    is Some(program) else {
    fail("missing bundled face")
  }
  assert_true(program.length() < 1024 * 1024)
  for
    tag in [
      "name", "OS/2", "post", "cmap", "glyf", "loca", "hhea", "hmtx", "maxp", "head",
    ] {
    assert_true(@pdflite.pdf_truetype_table(program, tag) is Some(_))
  }
  let glyphs = @pdflite.pdf_truetype_cmap_glyphs(program)
  for (codepoint, expected) in [(0x4e2d, 8805), (0x6587, 14750), (65, 34)] {
    assert_eq(
      glyphs
      .iter()
      .find_first(entry => entry.codepoint == codepoint)
      .map(entry => entry.glyph_index),
      Some(expected),
    )
  }
  let mut sum : UInt32 = 0
  for at = 0; at < program.length(); at = at + 4 {
    guard! program[at:] is [u32be(word), ..]
    sum += word
  }
  assert_eq(sum, 0xb1b0afbaU)
}

///|
test "browser accepts a face used only for zero-width spaces in a PPTX" {
  // In office-viewer#22 every visible equation glyph can be supplied by
  // the math face. This leaves just U+200B for the surrounding serif face.
  guard @fontoutlines.browser_sfnt("Liberation Serif", codepoints=[0x200B])
    is Some(program) else {
    fail("missing bundled serif")
  }
  guard @pdflite.pdf_truetype_table(program, "glyf") is Some(glyf) else {
    fail("missing glyph table")
  }
  assert_true(glyf.length > 0)
  assert_true(@pdflite.pdf_truetype_loca_offsets(program).every(n => n == 0))
}
