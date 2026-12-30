///|
priv struct SynthFontBuf {
  out : Array[Int32]
}

///|
fn SynthFontBuf::new() -> SynthFontBuf {
  { out: [], }
}

///|
fn SynthFontBuf::u16(self : SynthFontBuf, v : Int32) -> Unit {
  self.out.push((v >> 8) & 0xFF)
  self.out.push(v & 0xFF)
}

///|
fn SynthFontBuf::u32(self : SynthFontBuf, v : Int32) -> Unit {
  self.u16((v >> 16) & 0xFFFF)
  self.u16(v & 0xFFFF)
}

///|
fn SynthFontBuf::bytes(self : SynthFontBuf, xs : ArrayView[Int32]) -> Unit {
  for b in xs {
    self.out.push(b & 0xFF)
  }
}

///|
fn SynthFontBuf::pad(self : SynthFontBuf, len : Int32) -> Unit {
  while self.out.length() < len {
    self.out.push(0)
  }
}

///|
fn SynthFontBuf::align4(self : SynthFontBuf) -> Unit {
  while self.out.length() % 4 != 0 {
    self.out.push(0)
  }
}

///|
fn synth_rect_glyph(
  x0 : Int32,
  y0 : Int32,
  x1 : Int32,
  y1 : Int32,
) -> Array[Int32] {
  let g = SynthFontBuf::new()
  g.u16(1)
  g.u16(x0)
  g.u16(y0)
  g.u16(x1)
  g.u16(y1)
  g.u16(3)
  g.u16(0)
  g.bytes([1, 1, 1, 1])
  for dx in [x0, x1 - x0, 0, x0 - x1] {
    g.u16(dx)
  }
  for dy in [y0, 0, y1 - y0, 0] {
    g.u16(dy)
  }
  g.out
}

///|
fn make_synthetic_ttf_with_weight(
  ps_name : String,
  chars : ArrayView[(Char, Int32)],
  us_weight_class~ : Int32,
  mac_style~ : Int32 = 0,
  fs_selection~ : Int32 = 0,
) -> Bytes {
  let sorted : Array[(Int32, Int32)] = [
    for pair in chars => (pair.0.to_int(), pair.1)
  ]
  sorted.sort_by((a, b) => a.0.compare(b.0))
  let n_glyphs = 1 + sorted.length()
  let head = SynthFontBuf::new()
  head.u32(0x00010000)
  head.u32(0x00010000)
  head.u32(0)
  head.u32(0x5F0F3CF5)
  head.u16(0)
  head.u16(1000) // unitsPerEm = 1000
  head.pad(36)
  head.u16(0)
  head.u16(-200)
  head.u16(1000)
  head.u16(850)
  head.u16(mac_style) // offset 44: macStyle
  head.pad(50)
  head.u16(1) // long loca
  head.u16(0)
  let maxp = SynthFontBuf::new()
  maxp.u32(0x00005000)
  maxp.u16(n_glyphs)
  let hhea = SynthFontBuf::new()
  hhea.u32(0x00010000)
  hhea.u16(850)
  hhea.u16(-150)
  hhea.pad(34)
  hhea.u16(n_glyphs)
  let hmtx = SynthFontBuf::new()
  hmtx.u16(500) // .notdef advance
  hmtx.u16(0)
  for pair in sorted {
    hmtx.u16(pair.1)
    hmtx.u16(0)
  }
  let os2 = SynthFontBuf::new()
  os2.u16(2)
  os2.u16(600)
  os2.u16(us_weight_class)
  os2.u16(5)
  os2.u16(0)
  os2.pad(62)
  os2.u16(fs_selection)
  os2.u16(0x20)
  os2.u16(0x9FFF)
  os2.u16(850)
  os2.u16(-150)
  os2.pad(88)
  os2.u16(700)
  os2.pad(96)
  let post = SynthFontBuf::new()
  post.u32(0x00030000)
  post.pad(32)
  let name_tbl = SynthFontBuf::new()
  name_tbl.u16(0)
  name_tbl.u16(1)
  name_tbl.u16(18)
  name_tbl.bytes([0, 3, 0, 1, 0x04, 0x09, 0, 6])
  name_tbl.u16(2 * ps_name.length())
  name_tbl.u16(0)
  for ch in ps_name {
    name_tbl.u16(ch.to_int())
  }
  // Format 12 cmap subtable (platform 3, encoding 10)
  let cmap = SynthFontBuf::new()
  cmap.u16(0)
  cmap.u16(1)
  cmap.u16(3)
  cmap.u16(10)
  cmap.u32(12)
  let sub_len = 16 + sorted.length() * 12
  cmap.u16(12)
  cmap.u16(0)
  cmap.u32(sub_len)
  cmap.u32(0)
  cmap.u32(sorted.length())
  for idx, pair in sorted {
    let gid = idx + 1
    cmap.u32(pair.0)
    cmap.u32(pair.0)
    cmap.u32(gid)
  }
  let glyf = SynthFontBuf::new()
  let loca = SynthFontBuf::new()
  loca.u32(glyf.out.length())
  glyf.bytes(synth_rect_glyph(50, 0, 450, 700))
  glyf.align4()
  for pair in sorted {
    loca.u32(glyf.out.length())
    if pair.0 != 0x20 {
      glyf.bytes(synth_rect_glyph(20, 0, pair.1 - 20, 720))
      glyf.align4()
    }
  }
  loca.u32(glyf.out.length())
  let tables : Array[(String, Array[Int32])] = [
    ("OS/2", os2.out),
    ("cmap", cmap.out),
    ("glyf", glyf.out),
    ("head", head.out),
    ("hhea", hhea.out),
    ("hmtx", hmtx.out),
    ("loca", loca.out),
    ("maxp", maxp.out),
    ("name", name_tbl.out),
    ("post", post.out),
  ]
  tables.sort_by((a, b) => a.0.compare(b.0))
  let sfnt = SynthFontBuf::new()
  sfnt.u32(0x00010000)
  sfnt.u16(tables.length())
  sfnt.u16(0)
  sfnt.u16(0)
  sfnt.u16(0)
  let mut offset = 12 + 16 * tables.length()
  for tbl in tables {
    for ch in tbl.0 {
      sfnt.out.push(ch.to_int())
    }
    sfnt.u32(0)
    sfnt.u32(offset)
    sfnt.u32(tbl.1.length())
    offset += tbl.1.length()
    while offset % 4 != 0 {
      offset += 1
    }
  }
  for tbl in tables {
    sfnt.bytes(tbl.1)
    sfnt.align4()
  }
  Bytes::from_array([ for b in sfnt.out => b.to_byte() ])
}

///|
/// Build a minimal valid OpenType/TrueType SFNT font in memory with a Format 12
/// `(3, 10)` Unicode CMap and non-empty `glyf` contours for all non-space
/// characters in `chars`.
fn make_synthetic_ttf(
  ps_name : String,
  chars : ArrayView[(Char, Int32)],
) -> Bytes {
  make_synthetic_ttf_with_weight(ps_name, chars, us_weight_class=400)
}

///|
fn pdf_name(s : String) -> @core.PdfName {
  @core.pdf_name_of_bytes(@ascii.encode(s))
}

///|
fn build_single_page_pdf_with_helvetica(
  ops : ArrayView[@content.PdfContentOp],
) -> @pdflite.PdfDocument raise @core.PdfError {
  let doc = @pdflite.pdf_document_empty()
  let helv = @pdflite.PdfFont::PdfFontStandard({
    font: PdfHelvetica,
    encoding: PdfWinAnsiEncoding,
  })
  let font_num = doc.write_font(helv)
  let stream_obj = @pdflite.pdf_content_stream_of_ops(ops)
  let stream_num = doc.add_object(stream_obj)
  let blank = @page.pdf_page_blank(@geometry.paper_a4)
  let resources = @syntax.PdfObject::PdfDictionary([
    (
      pdf_name("/Font"),
      PdfDictionary([(pdf_name("/F1"), PdfIndirect(font_num))]),
    ),
  ])
  let page = { ..blank, content: [PdfIndirect(stream_num)], resources, }
  let pagetree_num = doc.add_pagetree([page])
  ignore(doc.add_root(pagetree_num, []))
  let bytes = @pdflite.pdf_write_document(doc)
  @pdflite.pdf_read_document_from_bytes(bytes)
}

///|
test "partial substring edit via ByGeometry reuses Standard 14 font and round-trips bytes" {
  let ops : Array[@content.PdfContentOp] = [
    Op_BT,
    Op_Tf(pdf_name("/F1"), 12.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 720.0, }),
    Op_Tj(b"Report 2025 Summary"),
    Op_ET,
  ]
  let doc = build_single_page_pdf_with_helvetica(ops)
  let lines = @textedit.inspect_page_text_lines(doc, 1)
  assert_eq(lines.length(), 1)
  assert_eq(lines[0].text, "Report 2025 Summary")
  assert_eq(lines[0].status, Editable)
  // Resolve sub-span "2025" by slicing via line_id first to obtain its exact PDF user-space bbox
  let sub_target = @textedit.resolve_text_edit_target(
    doc,
    1,
    ByLineId(line_id=lines[0].line_id, char_range=Some((7, 11))),
    expected_text="2025",
  )
  // Now apply the edit using ByGeometry (mirroring a PDF.js selection bbox!)
  let (edited_doc, reports) = @textedit.apply_text_edits(
    doc,
    [
      {
        page: 1,
        target: ByGeometry(bbox=sub_target.bbox, iou_threshold=0.5),
        expected_text: "2025",
        replacement_text: "2026-Q4",
        style_override: None,
        shift_trailing_in_line: true,
      },
    ],
    fonts=@textedit.FontResolver::none(),
  )
  assert_eq(reports.length(), 1)
  assert_eq(reports[0].reused_original_glyphs, 7)
  assert_eq(reports[0].fallback_glyphs, 0)
  assert_true(reports[0].new_bbox.max_x > reports[0].old_bbox.max_x)
  let out_bytes = @pdflite.pdf_write_document(edited_doc)
  let reparsed = @pdflite.pdf_read_document_from_bytes(out_bytes)
  let after_lines = @textedit.inspect_page_text_lines(reparsed, 1)
  assert_eq(after_lines.length(), 1)
  assert_eq(after_lines[0].text, "Report 2026-Q4 Summary")
}

///|
test "multi-column TJ and relative Td lines preserve T_lm left margin and table column X" {
  let ops : Array[@content.PdfContentOp] = [
    Op_BT,
    Op_Tf(pdf_name("/F1"), 12.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 700.0, }),
    Op_TJ(
      PdfArray([
        PdfString(b"Item"),
        PdfReal(-250.0),
        PdfString(b"A"),
        PdfReal(-4500.0),
        PdfString(b"100.00"),
      ]),
    ),
    Op_Td(0.0, -20.0),
    Op_Tj(b"Next row margin"),
    Op_ET,
  ]
  let doc = build_single_page_pdf_with_helvetica(ops)
  let before = @textedit.inspect_page_text_lines(doc, 1)
  assert_eq(before.length(), 3)
  assert_eq(before[0].text, "Item A")
  assert_eq(before[1].text, "100.00")
  assert_eq(before[2].text, "Next row margin")
  let orig_col2_x = before[1].bbox.min_x
  let orig_row2_x = before[2].bbox.min_x
  let layout = @textedit.inspect_page_text_layout(doc, 1)
  assert_eq(layout[0].carets[0].map(p => p.0), [0, 1, 2, 3, 4, 5, 6])
  let prepared = @textedit.prepare_rich_block(doc, layout[0].block)
  let (preview, candidates) = prepared.preview(
    [{ span_index: Some(0), text: "Part A", }],
    fonts=@textedit.FontResolver::none(),
  )
  // Both columns share a TJ array. The neighboring column needs inspection.
  assert_eq(candidates, @textedit.inspect_page_text_layout(preview, 1))
  assert_eq(candidates[1].block.text, "100.00")
  let (edited_doc, _) = @textedit.apply_text_edits(
    doc,
    [
      {
        page: 1,
        target: ByLineId(line_id=before[0].line_id, char_range=None),
        expected_text: "Item A",
        replacement_text: "Item Extended Description",
        style_override: None,
        shift_trailing_in_line: true,
      },
    ],
    fonts=@textedit.FontResolver::none(),
  )
  let reparsed = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(edited_doc),
  )
  let after = @textedit.inspect_page_text_lines(reparsed, 1)
  assert_eq(after.length(), 3)
  assert_eq(after[0].text, "Item Extended Description")
  assert_eq(after[1].text, "100.00")
  assert_eq(after[2].text, "Next row margin")
  assert_true((after[1].bbox.min_x - orig_col2_x).abs() < 0.01)
  assert_true((after[2].bbox.min_x - orig_row2_x).abs() < 0.001)
}

///|
test "CJK subset font reuses existing glyphs and embeds one shared Type0 fallback subset for missing glyphs" {
  let full_ttf = make_synthetic_ttf("TestNotoSansSC-Regular", [
    (' ', 300),
    ('2', 550),
    ('0', 550),
    ('5', 550),
    ('6', 550),
    ('甲', 1000),
    ('方', 1000),
    ('乙', 1000),
    ('：', 1000),
    ('张', 1000),
    ('三', 1000),
    ('王', 1000),
    ('五', 1000),
    ('李', 1000),
    ('四', 1000),
  ])
  // Embed an initial subset containing ONLY "甲方：张三乙方王五" (NO '李' or '四'!)
  let doc = @pdflite.pdf_document_empty()
  let initial_cps : Array[Int32] = [
    for ch in "甲方：张三乙方王五" => ch.to_int()
  ]
  let (orig_font_num, orig_enc) = doc.embed_cid_font_subset(
    full_ttf,
    basefont_name="TestNotoSansSC-Regular",
    initial_cps,
  )
  // Verify '李' is indeed absent from the embedded subset
  assert_true(orig_enc.encode('甲'.to_int()) is Some(_))
  assert_true(orig_enc.encode('李'.to_int()) is None)
  let encode_line = (s : String) => {
    let buf : Array[Byte] = []
    for ch in s {
      let (b, _) = orig_enc.encode_bytes(ch.to_int()).unwrap()
      for byte in b {
        buf.push(byte)
      }
    }
    Bytes::from_array(buf)
  }
  let ops : Array[@content.PdfContentOp] = [
    Op_BT,
    Op_Tf(pdf_name("/F1"), 14.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 60.0, f: 740.0, }),
    Op_Tj(encode_line("甲方：张三")),
    Op_Td(0.0, -24.0),
    Op_Tj(encode_line("乙方：王五")),
    Op_ET,
  ]
  let stream_num = doc.add_object(@pdflite.pdf_content_stream_of_ops(ops))
  let blank = @page.pdf_page_blank(@geometry.paper_a4)
  let page = {
    ..blank,
    content: [PdfIndirect(stream_num)],
    resources: PdfDictionary([
      (
        pdf_name("/Font"),
        PdfDictionary([(pdf_name("/F1"), PdfIndirect(orig_font_num))]),
      ),
    ]),
  }
  let pt_num = doc.add_pagetree([page])
  ignore(doc.add_root(pt_num, []))
  let base_doc = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(doc),
  )
  let before = @textedit.inspect_page_text_lines(base_doc, 1)
  assert_eq(before.length(), 2)
  assert_eq(before[0].text, "甲方：张三")
  assert_eq(before[1].text, "乙方：王五")
  let resolver = @textedit.FontResolver::from_fonts([
    { basefont_name: "TestNotoSansSC-Regular", bytes: full_ttf, face_index: 0, },
  ])
  let (edited_doc, reports) = @textedit.apply_text_edits(
    base_doc,
    [
      {
        page: 1,
        target: ByLineId(line_id=before[0].line_id, char_range=None),
        expected_text: "甲方：张三",
        replacement_text: "甲方：李四",
        style_override: None,
        shift_trailing_in_line: true,
      },
      {
        page: 1,
        target: ByLineId(line_id=before[1].line_id, char_range=Some((3, 5))),
        expected_text: "王五",
        replacement_text: "李四",
        style_override: None,
        shift_trailing_in_line: true,
      },
    ],
    fonts=resolver,
  )
  // First edit reuses "甲方：" (3 glyphs) from original /F1 and uses fallback for "李四" (2 glyphs)
  assert_eq(reports[0].reused_original_glyphs, 3)
  assert_eq(reports[0].fallback_glyphs, 2)
  assert_eq(reports[0].embedded_fallback_fonts, ["TestNotoSansSC-Regular"])
  // Second edit replaces "王五" with "李四" (2 fallback glyphs)
  assert_eq(reports[1].reused_original_glyphs, 0)
  assert_eq(reports[1].fallback_glyphs, 2)
  let final_bytes = @pdflite.pdf_write_document(edited_doc)
  let reparsed = @pdflite.pdf_read_document_from_bytes(final_bytes)
  // Re-inspecting the reparsed PDF decodes all runs via their /ToUnicode CMaps!
  let after_lines = @textedit.inspect_page_text_lines(reparsed, 1)
  let joined = [ for l in after_lines => l.text ].join("")
  assert_true(joined.contains("甲方："))
  assert_true(joined.contains("乙方："))
  assert_eq(joined, "甲方：李四乙方：李四")
}

///|
test "shared Form XObject uses Copy-on-Write so editing page 1 leaves page 2 untouched" {
  let doc = @pdflite.pdf_document_empty()
  let helv = @pdflite.PdfFont::PdfFontStandard({
    font: PdfHelvetica,
    encoding: PdfWinAnsiEncoding,
  })
  let font_num = doc.write_font(helv)
  let form_resources = @syntax.PdfObject::PdfDictionary([
    (
      pdf_name("/Font"),
      PdfDictionary([(pdf_name("/F1"), PdfIndirect(font_num))]),
    ),
  ])
  let form_ops : Array[@content.PdfContentOp] = [
    Op_BT,
    Op_Tf(pdf_name("/F1"), 14.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 50.0, f: 780.0, }),
    Op_Tj(b"Shared Header v1"),
    Op_ET,
  ]
  let raw_form_bytes = @pdflite.pdf_content_stream_of_ops(form_ops).stream_bytes()
  let form_dict = @syntax.PdfObject::PdfDictionary([
    (pdf_name("/Type"), PdfNameObject(pdf_name("/XObject"))),
    (pdf_name("/Subtype"), PdfNameObject(pdf_name("/Form"))),
    (
      pdf_name("/BBox"),
      PdfArray([PdfReal(0.0), PdfReal(0.0), PdfReal(595.0), PdfReal(842.0)]),
    ),
    (pdf_name("/Resources"), form_resources),
    (pdf_name("/Length"), PdfInteger(raw_form_bytes.length())),
  ])
  let form_num = doc.add_object(
    @syntax.pdf_stream(form_dict, StreamGot(raw_form_bytes)),
  )
  // The page and the Form each define /F1. Only the page's font maps the
  // two CID strings to CJK characters, so the TJ gap must not add a space.
  let (page_font, enc) = doc.embed_cid_font_subset(
    make_synthetic_ttf("TestSongtiSC-Regular", [('甲', 1000), ('乙', 1000)]),
    basefont_name="TestSongtiSC-Regular",
    ['甲'.to_int(), '乙'.to_int()],
  )
  let page_res = @syntax.PdfObject::PdfDictionary([
    (
      pdf_name("/Font"),
      PdfDictionary([(pdf_name("/F1"), PdfIndirect(page_font))]),
    ),
    (
      pdf_name("/XObject"),
      PdfDictionary([(pdf_name("/Fm1"), PdfIndirect(form_num))]),
    ),
  ])
  let invoke_stream_1 = doc.add_object(
    @pdflite.pdf_content_stream_of_ops([
      Op_BT,
      Op_Tf(pdf_name("/F1"), 14.0),
      Op_Td(50.0, 700.0),
      Op_TJ(
        PdfArray([
          PdfString(enc.encode_bytes('甲'.to_int()).unwrap().0),
          PdfReal(-250.0),
          PdfString(enc.encode_bytes('乙'.to_int()).unwrap().0),
        ]),
      ),
      Op_ET,
      Op_Do(pdf_name("/Fm1")),
    ]),
  )
  let invoke_stream_2 = doc.add_object(
    @pdflite.pdf_content_stream_of_ops([Op_Do(pdf_name("/Fm1"))]),
  )
  let blank = @page.pdf_page_blank(@geometry.paper_a4)
  let p1 = {
    ..blank,
    content: [PdfIndirect(invoke_stream_1)],
    resources: page_res,
  }
  let p2 = {
    ..blank,
    content: [PdfIndirect(invoke_stream_2)],
    resources: page_res,
  }
  let pt_num = doc.add_pagetree([p1, p2])
  ignore(doc.add_root(pt_num, []))
  let base_doc = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(doc),
  )
  let p1_lines = @textedit.inspect_page_text_lines(base_doc, 1)
  assert_eq(p1_lines.length(), 2)
  let header = p1_lines.iter().find_first(l => l.in_form_xobject).unwrap()
  assert_eq(header.text, "Shared Header v1")
  assert_true(p1_lines.any(l => !l.in_form_xobject && l.text == "甲乙"))
  let second = @textedit.inspect_page_text_blocks(base_doc, 2)[0]
  let session = @textedit.prepare_rich_block(base_doc, second)
  for text in ["First draft", "Second draft"] {
    let (preview, layouts) = session.preview(
      [{ span_index: Some(0), text, }],
      fonts=@textedit.FontResolver::none(),
    )
    assert_eq(preview.pages_of_pagetree().length(), 1)
    assert_eq(layouts[0].block.text, text)
    assert_eq(layouts, @textedit.inspect_page_text_layout(preview, 1))
  }
  assert_eq(@textedit.inspect_page_text_blocks(base_doc, 2)[0], second)
  let (edited_doc, _) = @textedit.apply_text_edits(
    base_doc,
    [
      {
        page: 1,
        target: ByLineId(line_id=header.line_id, char_range=None),
        expected_text: "Shared Header v1",
        replacement_text: "Page 1 Custom Header v2",
        style_override: None,
        shift_trailing_in_line: true,
      },
    ],
    fonts=@textedit.FontResolver::none(),
  )
  let reparsed = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(edited_doc),
  )
  let after_p1 = @textedit.inspect_page_text_lines(reparsed, 1)
  let after_p2 = @textedit.inspect_page_text_lines(reparsed, 2)
  assert_true(after_p1.any(l => l.text == "Page 1 Custom Header v2"))
  assert_true(after_p1.any(l => l.text == "甲乙"))
  assert_eq(after_p2[0].text, "Shared Header v1")
}

///|
test "prepared drafts start from the same page after errors and preserve soft wrap carets" {
  let ops : Array[@content.PdfContentOp] = [
    Op_BT,
    Op_Tf(pdf_name("/F1"), 12.0),
    Op_Td(72.0, 745.0),
    Op_Tj(b"Header"),
    Op_Td(0.0, -45.0),
    Op_Tj(b"A long first line that wraps before"),
    Op_Td(0.0, -16.0),
    Op_Tj(b"the last few words."),
    Op_Td(0.0, -84.0),
    Op_Tj(b"Footer"),
    Op_ET,
  ]
  let doc = build_single_page_pdf_with_helvetica(ops)
  let original = @textedit.inspect_page_text_layout(doc, 1)
  let target = original[1]
  assert_eq(target.line_texts, [
    "A long first line that wraps before", "the last few words.",
  ])
  assert_eq(target.block.spans[0].text, target.line_texts[0] + " ")
  assert_eq(target.carets[0].last().unwrap().0, target.line_texts[0].length())
  let fonts = @textedit.FontResolver::none()
  let prepared = @textedit.prepare_rich_block(doc, target.block)
  let draft = (text : String) => {
    prepared.preview([{ span_index: Some(0), text, }], fonts~)
  }
  let (first, _) = draft("Shorter")
  try draft("中文") catch {
    FallbackGlyphMissing(..) => ()
    other => fail("unexpected error: \{Repr(other)}")
  } noraise {
    _ => fail("expected missing font")
  }
  let (_, empty) = draft("")
  assert_true(empty.is_empty())
  let (last, candidates) = draft("Shorter")
  let page = @textedit.inspect_page_text_layout(last, 1)
  assert_eq(page.map(b => b.block.text), ["Header", "Shorter", "Footer"])
  assert_eq(candidates.length(), 1)
  assert_eq(candidates[0].carets, page[1].carets)
  assert_eq(@textedit.inspect_page_text_layout(first, 1), page)
  assert_eq(@textedit.inspect_page_text_layout(doc, 1), original)
  try @textedit.prepare_rich_block(last, target.block) catch {
    TextMismatch(..) | TargetNotFound(..) => ()
    other => fail("unexpected error: \{Repr(other)}")
  } noraise {
    _ => fail("expected stale block rejection")
  }
}

///|
test "defensive refusals: text mismatch, ambiguous geometry, overlapping edits, and missing fallback glyph" {
  let ops : Array[@content.PdfContentOp] = [
    Op_BT,
    Op_Tf(pdf_name("/F1"), 12.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 700.0, }),
    Op_Tj(b"Duplicate"),
    Op_Td(0.0, -20.0),
    Op_Tj(b"Duplicate"),
    Op_ET,
  ]
  let doc = build_single_page_pdf_with_helvetica(ops)
  let lines = @textedit.inspect_page_text_lines(doc, 1)
  // 1. Expected text mismatch
  try
    @textedit.resolve_text_edit_target(
      doc,
      1,
      ByLineId(line_id=lines[0].line_id, char_range=None),
      expected_text="Wrong",
    )
  catch {
    TextMismatch(expected="Wrong", actual="Duplicate") => ()
    other => fail("unexpected error: \{Repr(other)}")
  } noraise {
    _ => fail("expected TextMismatch")
  }
  // 2. Ambiguous geometry covering both identical lines symmetrically
  let union_box = @geometry.PdfRectangle::{
    min_x: lines[0].bbox.min_x,
    min_y: lines[1].bbox.min_y,
    max_x: lines[0].bbox.max_x,
    max_y: lines[0].bbox.max_y,
  }
  try
    @textedit.resolve_text_edit_target(
      doc,
      1,
      ByGeometry(bbox=union_box, iou_threshold=0.25),
      expected_text="Duplicate",
    )
  catch {
    AmbiguousTarget(page=1, candidates=2) => ()
    other => fail("unexpected error: \{Repr(other)}")
  } noraise {
    _ => fail("expected AmbiguousTarget")
  }
  // 3. Overlapping edits on same line
  try
    @textedit.apply_text_edits(
      doc,
      [
        {
          page: 1,
          target: ByLineId(line_id=lines[0].line_id, char_range=Some((0, 5))),
          expected_text: "Dupli",
          replacement_text: "A",
          style_override: None,
          shift_trailing_in_line: true,
        },
        {
          page: 1,
          target: ByLineId(line_id=lines[0].line_id, char_range=Some((3, 9))),
          expected_text: "licate",
          replacement_text: "B",
          style_override: None,
          shift_trailing_in_line: true,
        },
      ],
      fonts=@textedit.FontResolver::none(),
    )
  catch {
    OverlappingEditsOnLine(page=1, ..) => ()
    other => fail("unexpected error: \{Repr(other)}")
  } noraise {
    _ => fail("expected OverlappingEditsOnLine")
  }
  // 4. Missing fallback glyph for CJK on Standard 14 Helvetica with FontResolver::none()
  try
    @textedit.apply_text_edits(
      doc,
      [
        {
          page: 1,
          target: ByLineId(line_id=lines[0].line_id, char_range=None),
          expected_text: "Duplicate",
          replacement_text: "中文",
          style_override: None,
          shift_trailing_in_line: true,
        },
      ],
      fonts=@textedit.FontResolver::none(),
    )
  catch {
    FallbackGlyphMissing(basefont="Helvetica", ..) => ()
    other => fail("unexpected error: \{Repr(other)}")
  } noraise {
    _ => fail("expected FallbackGlyphMissing")
  }
}

///|
test "WinAnsi simple TrueType subset rejects stripped glyf outlines instead of emitting notdef" {
  let full_ttf = make_synthetic_ttf("TestWinAnsiSubset", [
    ('A', 600),
    ('B', 600),
    ('C', 600),
  ])
  let doc = @pdflite.pdf_document_empty()
  // Embed a legacy WinAnsi simple-font TrueType subset containing ONLY 'A' and 'B'.
  // The embedded font retains 'C' in its cmap, but 'C' has a 0-byte stripped glyf slot!
  let pack = doc.embed_truetype(
    full_ttf,
    "TestWinAnsiSubset",
    ['A'.to_int(), 'B'.to_int()],
    PdfWinAnsiEncoding,
  )
  let font_num = doc.write_font(pack.fonts[0])
  let ops : Array[@content.PdfContentOp] = [
    Op_BT,
    Op_Tf(pdf_name("/F1"), 12.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 700.0, }),
    Op_Tj(b"AB"),
    Op_ET,
  ]
  let stream_num = doc.add_object(@pdflite.pdf_content_stream_of_ops(ops))
  let blank = @page.pdf_page_blank(@geometry.paper_a4)
  let page = {
    ..blank,
    content: [PdfIndirect(stream_num)],
    resources: PdfDictionary([
      (
        pdf_name("/Font"),
        PdfDictionary([(pdf_name("/F1"), PdfIndirect(font_num))]),
      ),
    ]),
  }
  let pt_num = doc.add_pagetree([page])
  ignore(doc.add_root(pt_num, []))
  let base_doc = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(doc),
  )
  // Verified encoder must accept 'A' and 'B' and REJECT stripped 'C'!
  let ver_enc = base_doc.verified_font_encoder(
    base_doc.lookup_object_or_null(font_num),
  )
  assert_true(ver_enc.encode('A'.to_int()) is Some(_))
  assert_true(ver_enc.encode('B'.to_int()) is Some(_))
  assert_true(ver_enc.encode('C'.to_int()) is None)
  let lines = @textedit.inspect_page_text_lines(base_doc, 1)
  let resolver = @textedit.FontResolver::from_fonts([
    { basefont_name: "TestWinAnsiSubset", bytes: full_ttf, face_index: 0, },
  ])
  let (edited, reports) = @textedit.apply_text_edits(
    base_doc,
    [
      {
        page: 1,
        target: ByLineId(line_id=lines[0].line_id, char_range=None),
        expected_text: "AB",
        replacement_text: "ABC",
        style_override: None,
        shift_trailing_in_line: true,
      },
    ],
    fonts=resolver,
  )
  // Because 'C' is missing from /F1, the contiguous word "ABC" uses the fallback
  // font as a single typographic unit and round-trips as ONE visual line!
  assert_eq(reports[0].reused_original_glyphs, 0)
  assert_eq(reports[0].fallback_glyphs, 3)
  let reparsed = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(edited),
  )
  let after = @textedit.inspect_page_text_lines(reparsed, 1)
  assert_eq(after.length(), 1)
  assert_eq(after[0].text, "ABC")
}

///|
test "mixed CJK-Latin replacement keeps whole English word in one font and merges back into a single visual line across repeated edits" {
  let cjk_ttf = make_synthetic_ttf("TestSongtiSC-Regular", [
    (' ', 300),
    ('e', 500),
    ('m', 780),
    ('证', 1000),
    ('明', 1000),
    ('即', 1000),
    ('构', 1000),
    ('造', 1000),
    ('类', 1000),
    ('型', 1000),
  ])
  let latin_fb_ttf = make_synthetic_ttf("TestLiberationSerif-Regular", [
    (' ', 250),
    ('t', 350),
    ('e', 450),
    ('r', 350),
    ('m', 780),
    ('l', 280),
    ('a', 450),
    ('b', 500),
    ('d', 500),
  ])
  // Original PDF subset intentionally contains 'e' and 'm' (from elsewhere in the
  // document) alongside "证明即构造", while lacking 't' and 'r'.
  let doc = @pdflite.pdf_document_empty()
  let subset_cps : Array[Int32] = [
    for ch in "证明即构造类型em" => ch.to_int()
  ]
  let (f1_num, f1_enc) = doc.embed_cid_font_subset(
    cjk_ttf,
    basefont_name="TestSongtiSC-Regular",
    subset_cps,
  )
  let encode_cjk = (s : String) => {
    let buf : Array[Byte] = []
    for ch in s {
      let (b, _) = f1_enc.encode_bytes(ch.to_int()).unwrap()
      for byte in b {
        buf.push(byte)
      }
    }
    Bytes::from_array(buf)
  }
  // Simulate Typst/XeLaTeX per-character Td positioning on line 1 + line 2 below
  let ops : Array[@content.PdfContentOp] = [
    Op_BT,
    Op_Tf(pdf_name("/F1"), 18.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 700.0, }),
    Op_Tj(encode_cjk("证")),
    Op_Td(18.0, 0.0),
    Op_Tj(encode_cjk("明")),
    Op_Td(18.0, 0.0),
    Op_Tj(encode_cjk("即")),
    Op_Td(18.0, 0.0),
    Op_Tj(encode_cjk("构")),
    Op_Td(18.0, 0.0),
    Op_Tj(encode_cjk("造")),
    Op_Td(-72.0, -30.0),
    Op_Tj(encode_cjk("类型")),
    Op_ET,
  ]
  let stream_num = doc.add_object(@pdflite.pdf_content_stream_of_ops(ops))
  let blank = @page.pdf_page_blank(@geometry.paper_a4)
  let page = {
    ..blank,
    content: [PdfIndirect(stream_num)],
    resources: PdfDictionary([
      (
        pdf_name("/Font"),
        PdfDictionary([(pdf_name("/F1"), PdfIndirect(f1_num))]),
      ),
    ]),
  }
  let pt_num = doc.add_pagetree([page])
  ignore(doc.add_root(pt_num, []))
  let doc0 = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(doc),
  )
  // 1. Visual line merging unites the 5 per-char Td runs into ONE line "证明即构造"
  let lines0 = @textedit.inspect_page_text_lines(doc0, 1)
  assert_eq(lines0.length(), 2)
  assert_eq(lines0[0].text, "证明即构造")
  assert_eq(lines0[1].text, "类型")
  let orig_line2_x = lines0[1].bbox.min_x
  let resolver = @textedit.FontResolver::from_fonts([
    {
      basefont_name: "TestLiberationSerif-Regular",
      bytes: latin_fb_ttf,
      face_index: 0,
    },
    { basefont_name: "TestSongtiSC-Regular", bytes: cjk_ttf, face_index: 0, },
  ])
  // 2. Edit #1: "证明即构造" -> "证明即term"
  // Even though 'e' and 'm' exist in /F1, all 4 chars of "term" must use one
  // consistent fallback font (fallback_glyphs == 4), and re-inspection must
  // return ONE merged visual line "证明即term" (not 4 fragments!).
  let (doc1_raw, rep1) = @textedit.apply_text_edits(
    doc0,
    [
      {
        page: 1,
        target: ByLineId(line_id=lines0[0].line_id, char_range=None),
        expected_text: "证明即构造",
        replacement_text: "证明即term",
        style_override: None,
        shift_trailing_in_line: true,
      },
    ],
    fonts=resolver,
  )
  assert_eq(rep1[0].reused_original_glyphs, 3)
  assert_eq(rep1[0].fallback_glyphs, 4)
  let doc1 = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(doc1_raw),
  )
  let lines1 = @textedit.inspect_page_text_lines(doc1, 1)
  assert_eq(lines1.length(), 2)
  assert_eq(lines1[0].text, "证明即term")
  assert_eq(lines1[1].text, "类型")
  assert_true((lines1[1].bbox.min_x - orig_line2_x).abs() < 0.01)
  // 3. Edit #2 on the already-edited multi-font line: "证明即term" -> "证明即lambda"
  let (doc2_raw, _) = @textedit.apply_text_edits(
    doc1,
    [
      {
        page: 1,
        target: ByLineId(line_id=lines1[0].line_id, char_range=None),
        expected_text: "证明即term",
        replacement_text: "证明即lambda",
        style_override: None,
        shift_trailing_in_line: true,
      },
    ],
    fonts=resolver,
  )
  let doc2 = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(doc2_raw),
  )
  let lines2 = @textedit.inspect_page_text_lines(doc2, 1)
  assert_eq(lines2.length(), 2)
  assert_eq(lines2[0].text, "证明即lambda")
  assert_eq(lines2[1].text, "类型")
  // 4. Edit #3 on the second line: "类型" -> "类型 term"
  let (doc3_raw, _) = @textedit.apply_text_edits(
    doc2,
    [
      {
        page: 1,
        target: ByLineId(line_id=lines2[1].line_id, char_range=None),
        expected_text: "类型",
        replacement_text: "类型 term",
        style_override: None,
        shift_trailing_in_line: true,
      },
    ],
    fonts=resolver,
  )
  let doc3 = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(doc3_raw),
  )
  let lines3 = @textedit.inspect_page_text_lines(doc3, 1)
  assert_eq(lines3.length(), 2)
  assert_eq(lines3[0].text, "证明即lambda")
  assert_eq(lines3[1].text, "类型 term")
}

///|
test "FontResolver::from_fonts prioritizes exact family, metric aliases, and regular weight over Light" {
  let glyphs : ReadOnlyArray[(Char, Int32)] = [('A', 600), ('原', 1000)]
  let heiti_light = make_synthetic_ttf("STHeitiSC-Light", glyphs)
  let hiragino_reg = make_synthetic_ttf("HiraginoSansGB-W3", glyphs)
  let songti_reg = make_synthetic_ttf("SongtiSC-Regular", glyphs)
  let arial_unicode = make_synthetic_ttf("ArialUnicodeMS", glyphs)
  let carlito_reg = make_synthetic_ttf("Carlito-Regular", glyphs)
  // Put STHeitiSC-Light FIRST to ensure scoring (not catalog order) selects the right match
  let resolver = @textedit.FontResolver::from_fonts([
    { basefont_name: "STHeitiSC-Light", bytes: heiti_light, face_index: 0, },
    { basefont_name: "HiraginoSansGB-W3", bytes: hiragino_reg, face_index: 0, },
    { basefont_name: "SongtiSC-Regular", bytes: songti_reg, face_index: 0, },
    { basefont_name: "ArialUnicodeMS", bytes: arial_unicode, face_index: 0, },
    { basefont_name: "Carlito-Regular", bytes: carlito_reg, face_index: 0, },
  ])
  let arial_profile = @textedit.PdfFontStyleProfile::{
    basefont: "ArialUnicodeMS",
    is_serif: false,
    is_monospace: false,
    is_bold: false,
    is_italic: false,
    is_cjk: true,
    cap_height_ratio: None,
  }
  assert_eq(
    resolver.resolve(arial_profile, '原'.to_int()).map(f => f.basefont_name),
    Some("ArialUnicodeMS"),
  )
  let simsun_profile = @textedit.PdfFontStyleProfile::{
    basefont: "SimSun",
    is_serif: true,
    is_monospace: false,
    is_bold: false,
    is_italic: false,
    is_cjk: true,
    cap_height_ratio: None,
  }
  assert_eq(
    resolver.resolve(simsun_profile, '原'.to_int()).map(f => f.basefont_name),
    Some("SongtiSC-Regular"),
  )
  let yahei_profile = @textedit.PdfFontStyleProfile::{
    basefont: "MicrosoftYaHei",
    is_serif: false,
    is_monospace: false,
    is_bold: false,
    is_italic: false,
    is_cjk: true,
    cap_height_ratio: None,
  }
  assert_eq(
    resolver.resolve(yahei_profile, '原'.to_int()).map(f => f.basefont_name),
    Some("HiraginoSansGB-W3"),
  )
  let calibri_profile = @textedit.PdfFontStyleProfile::{
    basefont: "Calibri",
    is_serif: false,
    is_monospace: false,
    is_bold: false,
    is_italic: false,
    is_cjk: false,
    cap_height_ratio: None,
  }
  assert_eq(
    resolver.resolve(calibri_profile, 'A'.to_int()).map(f => f.basefont_name),
    Some("Carlito-Regular"),
  )
  let menlo_reg = make_synthetic_ttf("Menlo-Regular", glyphs)
  let times_reg = make_synthetic_ttf("Times-Roman", glyphs)
  let mono_serif_resolver = @textedit.FontResolver::from_fonts([
    { basefont_name: "Carlito-Regular", bytes: carlito_reg, face_index: 0, },
    { basefont_name: "Menlo-Regular", bytes: menlo_reg, face_index: 0, },
    { basefont_name: "Times-Roman", bytes: times_reg, face_index: 0, },
  ])
  let mono_profile = @textedit.PdfFontStyleProfile::{
    basefont: "DejaVuSansMono",
    is_serif: false,
    is_monospace: true,
    is_bold: false,
    is_italic: false,
    is_cjk: false,
    cap_height_ratio: None,
  }
  assert_eq(
    mono_serif_resolver
    .resolve(mono_profile, 'A'.to_int())
    .map(f => f.basefont_name),
    Some("Menlo-Regular"),
  )
  let libertinus_profile = @textedit.PdfFontStyleProfile::{
    basefont: "LibertinusSerif-Regular",
    is_serif: true,
    is_monospace: false,
    is_bold: false,
    is_italic: false,
    is_cjk: false,
    cap_height_ratio: None,
  }
  assert_eq(
    mono_serif_resolver
    .resolve(libertinus_profile, 'A'.to_int())
    .map(f => f.basefont_name),
    Some("Times-Roman"),
  )
}

///|
test "inspect_page_text_lines resolves ICCBased, Indexed, Separation Type2/Type4, Pattern, and q/Q graphics state fill colours" {
  let doc = @pdflite.pdf_document_empty()
  let helv = @pdflite.PdfFont::PdfFontStandard({
    font: PdfHelvetica,
    encoding: PdfWinAnsiEncoding,
  })
  let font_num = doc.write_font(helv)

  // 1. ICCBased /N 3 (sRGB, as emitted by Typst / Cairo / Quartz)
  let icc_stream_num = doc.add_object(
    @syntax.pdf_stream(
      PdfDictionary([
        (pdf_name("/N"), PdfInteger(3)),
        (pdf_name("/Alternate"), PdfNameObject(pdf_name("/DeviceRGB"))),
        (pdf_name("/Length"), PdfInteger(0)),
      ]),
      StreamGot(b""),
    ),
  )
  // 2. Indexed palette over DeviceRGB: index 0 = white, index 1 = #1d4ed8 (29, 78, 216)
  let palette_bytes = Bytes::from_array([
    b'\xFF', b'\xFF', b'\xFF', b'\x1D', b'\x4E', b'\xD8',
  ])
  let indexed_cs : @syntax.PdfObject = PdfArray([
    PdfNameObject(pdf_name("/Indexed")),
    PdfNameObject(pdf_name("/DeviceRGB")),
    PdfInteger(1),
    PdfString(palette_bytes),
  ])
  // 3. Separation spot color with Type 2 exponential tint transform -> DeviceRGB
  let type2_fn_num = doc.add_object(
    PdfDictionary([
      (pdf_name("/FunctionType"), PdfInteger(2)),
      (pdf_name("/Domain"), PdfArray([PdfReal(0.0), PdfReal(1.0)])),
      (pdf_name("/C0"), PdfArray([PdfReal(1.0), PdfReal(1.0), PdfReal(1.0)])),
      (pdf_name("/C1"), PdfArray([PdfReal(0.8), PdfReal(0.2), PdfReal(0.0)])),
      (pdf_name("/N"), PdfReal(1.0)),
    ]),
  )
  let sep_type2_cs : @syntax.PdfObject = PdfArray([
    PdfNameObject(pdf_name("/Separation")),
    PdfNameObject(pdf_name("/BrandOrange")),
    PdfNameObject(pdf_name("/DeviceRGB")),
    PdfIndirect(type2_fn_num),
  ])
  // 4. Separation spot color with Type 4 PostScript calculator tint transform -> DeviceCMYK
  let ps_code = b"{ dup 0.5 mul exch 0.25 mul 0.0 0.0 }"
  let type4_fn_num = doc.add_object(
    @syntax.pdf_stream(
      PdfDictionary([
        (pdf_name("/FunctionType"), PdfInteger(4)),
        (pdf_name("/Domain"), PdfArray([PdfReal(0.0), PdfReal(1.0)])),
        (
          pdf_name("/Range"),
          PdfArray([
            PdfReal(0.0),
            PdfReal(1.0),
            PdfReal(0.0),
            PdfReal(1.0),
            PdfReal(0.0),
            PdfReal(1.0),
            PdfReal(0.0),
            PdfReal(1.0),
          ]),
        ),
        (pdf_name("/Length"), PdfInteger(ps_code.length())),
      ]),
      StreamGot(ps_code),
    ),
  )
  let sep_type4_cs : @syntax.PdfObject = PdfArray([
    PdfNameObject(pdf_name("/Separation")),
    PdfNameObject(pdf_name("/SpotTeal")),
    PdfNameObject(pdf_name("/DeviceCMYK")),
    PdfIndirect(type4_fn_num),
  ])
  // 5. Uncoloured Pattern over DeviceRGB
  let uncol_pat_cs : @syntax.PdfObject = PdfArray([
    PdfNameObject(pdf_name("/Pattern")),
    PdfNameObject(pdf_name("/DeviceRGB")),
  ])

  let ops : Array[@content.PdfContentOp] = [
    // Line 0: Default PDF graphics state (implicit DeviceGray 0.0 black)
    Op_BT,
    Op_Tf(pdf_name("/F1"), 12.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 760.0, }),
    Op_Tj(b"Default Black"),
    Op_ET,
    // Line 1: ICCBased sRGB via cs + scn inside q..Q
    Op_q,
    Op_cs(pdf_name("/CsSrgb")),
    Op_scn([0.11, 0.31, 0.85]),
    Op_BT,
    Op_Tf(pdf_name("/F1"), 12.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 736.0, }),
    Op_Tj(b"Typst ICC Blue"),
    Op_ET,
    Op_Q,
    // Line 2: After Q, graphics state must restore back to default black!
    Op_BT,
    Op_Tf(pdf_name("/F1"), 12.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 712.0, }),
    Op_Tj(b"Restored Black"),
    Op_ET,
    // Line 3: Indexed palette entry 1
    Op_cs(pdf_name("/CsIdx")),
    Op_sc([1.0]),
    Op_BT,
    Op_Tf(pdf_name("/F1"), 12.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 688.0, }),
    Op_Tj(b"Indexed Blue"),
    Op_ET,
    // Line 4: Separation Type 2 at tint 0.5 -> [0.9, 0.6, 0.5]
    Op_cs(pdf_name("/CsSep2")),
    Op_scn([0.5]),
    Op_BT,
    Op_Tf(pdf_name("/F1"), 12.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 664.0, }),
    Op_Tj(b"Spot Orange"),
    Op_ET,
    // Line 5: Separation Type 4 at tint 0.8 -> CMYK [0.4, 0.2, 0.0, 0.0]
    Op_cs(pdf_name("/CsSep4")),
    Op_scn([0.8]),
    Op_BT,
    Op_Tf(pdf_name("/F1"), 12.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 640.0, }),
    Op_Tj(b"Spot Teal"),
    Op_ET,
    // Line 6: Uncoloured Pattern with RGB tint + Coloured Pattern (None)
    Op_cs(pdf_name("/CsPatUncol")),
    Op_scnName(pdf_name("/P1"), [0.2, 0.7, 0.3]),
    Op_BT,
    Op_Tf(pdf_name("/F1"), 12.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 616.0, }),
    Op_Tj(b"Uncoloured Pattern Green"),
    Op_ET,
    Op_cs(pdf_name("/Pattern")),
    Op_scnName(pdf_name("/P2"), []),
    Op_BT,
    Op_Tf(pdf_name("/F1"), 12.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 592.0, }),
    Op_Tj(b"Coloured Pattern Fill"),
    Op_ET,
  ]
  let stream_num = doc.add_object(@pdflite.pdf_content_stream_of_ops(ops))
  let blank = @page.pdf_page_blank(@geometry.paper_a4)
  let resources = @syntax.PdfObject::PdfDictionary([
    (
      pdf_name("/Font"),
      PdfDictionary([(pdf_name("/F1"), PdfIndirect(font_num))]),
    ),
    (
      pdf_name("/ColorSpace"),
      PdfDictionary([
        (
          pdf_name("/CsSrgb"),
          PdfArray([
            PdfNameObject(pdf_name("/ICCBased")),
            PdfIndirect(icc_stream_num),
          ]),
        ),
        (pdf_name("/CsIdx"), indexed_cs),
        (pdf_name("/CsSep2"), sep_type2_cs),
        (pdf_name("/CsSep4"), sep_type4_cs),
        (pdf_name("/CsPatUncol"), uncol_pat_cs),
      ]),
    ),
  ])
  let page = { ..blank, content: [PdfIndirect(stream_num)], resources, }
  let pt_num = doc.add_pagetree([page])
  ignore(doc.add_root(pt_num, []))
  let parsed = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(doc),
  )
  let lines = @textedit.inspect_page_text_lines(parsed, 1)
  assert_eq(lines.length(), 8)
  assert_eq(lines[0].fill_colour, Some(PdfContentGrey(0.0)))
  assert_eq(lines[1].fill_colour, Some(PdfContentRGB(0.11, 0.31, 0.85)))
  assert_eq(lines[2].fill_colour, Some(PdfContentGrey(0.0)))
  match lines[3].fill_colour {
    Some(PdfContentRGB(r, g, b)) => {
      assert_true((r - 29.0 / 255.0).abs() < 0.001)
      assert_true((g - 78.0 / 255.0).abs() < 0.001)
      assert_true((b - 216.0 / 255.0).abs() < 0.001)
    }
    other => fail("expected Indexed RGB, got \{Repr(other)}")
  }
  match lines[4].fill_colour {
    Some(PdfContentRGB(r, g, b)) => {
      assert_true((r - 0.9).abs() < 0.001)
      assert_true((g - 0.6).abs() < 0.001)
      assert_true((b - 0.5).abs() < 0.001)
    }
    other => fail("expected Separation Type 2 RGB, got \{Repr(other)}")
  }
  match lines[5].fill_colour {
    Some(PdfContentCMYK(c, m, y, k)) => {
      assert_true((c - 0.4).abs() < 0.001)
      assert_true((m - 0.2).abs() < 0.001)
      assert_true(y.abs() < 0.001)
      assert_true(k.abs() < 0.001)
    }
    other => fail("expected Separation Type 4 CMYK, got \{Repr(other)}")
  }
  assert_eq(lines[6].fill_colour, Some(PdfContentRGB(0.2, 0.7, 0.3)))
  assert_eq(lines[7].fill_colour, None)
}

///|
test "inspect_page_text_blocks and apply_rich_block_edits preserve inline 0.8em code spans, avoid cross-run monospace theft, reflow wrapped prose paragraphs under top-down CTM, and isolate code blocks" {
  let cjk_glyphs : Array[(Char, Int32)] = []
  for
    ch in "写出命题，用给它命名；内核只检查本身是否合法。 " {
    let w = if ch == ' ' { 300 } else { 1000 }
    cjk_glyphs.push((ch, w))
  }
  let mono_glyphs : Array[(Char, Int32)] = []
  for ch in "1+=2theoremonePlusOprfby: " {
    mono_glyphs.push((ch, 600))
  }
  let sans_glyphs : Array[(Char, Int32)] = []
  for ch in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 " {
    sans_glyphs.push((ch, 520))
  }
  let full_mono_glyphs : Array[(Char, Int32)] = []
  for ch in "1+=2theoremonePlusOprfbytwTu: " {
    full_mono_glyphs.push((ch, 600))
  }
  let cjk_ttf = make_synthetic_ttf("NotoSansSC-Regular", cjk_glyphs)
  let mono_ttf = make_synthetic_ttf("FiraCode-Regular", mono_glyphs)
  let helv_neue_ttf = make_synthetic_ttf("HelveticaNeue", sans_glyphs)
  let menlo_ttf = make_synthetic_ttf("Menlo-Regular", full_mono_glyphs)

  let doc = @pdflite.pdf_document_empty()
  let (f_cjk_num, f_cjk_enc) = doc.embed_cid_font_subset(
    cjk_ttf,
    basefont_name="NotoSansSC-Regular",
    [
      for p in cjk_glyphs => p.0.to_int()
    ],
  )
  let (f_mono_num, f_mono_enc) = doc.embed_cid_font_subset(
    mono_ttf,
    basefont_name="FiraCode-Regular",
    [
      for p in mono_glyphs => p.0.to_int()
    ],
  )
  let enc_with = (enc : @pdflite.PdfVerifiedFontEncoder, s : String) => {
    let buf : Array[Byte] = []
    for ch in s {
      let (b, _) = enc.encode_bytes(ch.to_int()).unwrap()
      for byte in b {
        buf.push(byte)
      }
    }
    Bytes::from_array(buf)
  }

  // Simulate Typst top-down Y-flipped CTM `[1, 0, 0, -1, 0, 595]`!
  // Left column wrapped 2-line prose paragraph with 8.8pt white inline code
  // inside 11pt slate-gray Chinese prose, PLUS right column 2-line syntax-
  // highlighted monospace code block (`    p := by` with leading indentation).
  let ops : Array[@content.PdfContentOp] = [
    Op_q,
    Op_cm({ a: 1.0, b: 0.0, c: 0.0, d: -1.0, e: 0.0, f: 595.0, }),
    // Left column paragraph Line 0 (top-down y = 200 -> Page User Space y = 395)
    Op_BT,
    Op_rg(0.58, 0.64, 0.72),
    Op_Tf(pdf_name("/F1"), 11.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: -1.0, e: 60.0, f: 200.0, }),
    Op_Tj(enc_with(f_cjk_enc, "写出命题 ")),
    Op_rg(0.91, 0.94, 0.97),
    Op_Tf(pdf_name("/F2"), 8.8),
    Op_Tj(enc_with(f_mono_enc, "1+1=2")),
    Op_rg(0.58, 0.64, 0.72),
    Op_Tf(pdf_name("/F1"), 11.0),
    Op_Tj(enc_with(f_cjk_enc, "，用 ")),
    Op_rg(0.91, 0.94, 0.97),
    Op_Tf(pdf_name("/F2"), 8.8),
    Op_Tj(enc_with(f_mono_enc, "theorem")),
    Op_rg(0.58, 0.64, 0.72),
    Op_Tf(pdf_name("/F1"), 11.0),
    Op_Tj(enc_with(f_cjk_enc, " 给它命名；内核只检查命")),
    Op_ET,
    // Left column paragraph Line 1 (top-down y = 216 -> Page User Space y = 379, leading = 16pt)
    Op_BT,
    Op_rg(0.58, 0.64, 0.72),
    Op_Tf(pdf_name("/F1"), 11.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: -1.0, e: 60.0, f: 216.0, }),
    Op_Tj(enc_with(f_cjk_enc, "题本身是否合法。")),
    Op_ET,
    // Right column syntax-highlighted monospace code block (must NOT merge lines!)
    Op_BT,
    Op_rg(0.97, 0.44, 0.44),
    Op_Tf(pdf_name("/F2"), 10.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: -1.0, e: 360.0, f: 200.0, }),
    Op_Tj(enc_with(f_mono_enc, "theorem ")),
    Op_rg(0.38, 0.65, 0.98),
    Op_Tj(enc_with(f_mono_enc, "onePlusOne")),
    Op_ET,
    Op_BT,
    Op_rg(0.91, 0.94, 0.97),
    Op_Tf(pdf_name("/F2"), 10.0),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: -1.0, e: 360.0, f: 215.0, }),
    Op_Tj(enc_with(f_mono_enc, "    p : ")),
    Op_rg(0.97, 0.44, 0.44),
    Op_Tj(enc_with(f_mono_enc, "by")),
    Op_ET,
    Op_Q,
  ]
  let stream_num = doc.add_object(@pdflite.pdf_content_stream_of_ops(ops))
  let blank = @page.pdf_page_blank(@geometry.paper_a4)
  let page = {
    ..blank,
    content: [PdfIndirect(stream_num)],
    resources: PdfDictionary([
      (
        pdf_name("/Font"),
        PdfDictionary([
          (pdf_name("/F1"), PdfIndirect(f_cjk_num)),
          (pdf_name("/F2"), PdfIndirect(f_mono_num)),
        ]),
      ),
    ]),
  }
  let pt_num = doc.add_pagetree([page])
  ignore(doc.add_root(pt_num, []))
  let parsed = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(doc),
  )

  let blocks = @textedit.inspect_page_text_blocks(parsed, 1)
  // Expect 3 blocks:
  // - Block 0: 2-line merged prose paragraph with 6 spans (5 on line 0 + 1 on line 1)
  // - Block 1: single-line code `theorem onePlusOne` (2 color spans)
  // - Block 2: single-line indented code `    p : by` (trimmed_bbox.min_x > bbox.min_x!)
  assert_eq(blocks.length(), 3)
  assert_true(blocks[0].is_multiline_paragraph)
  assert_eq(blocks[0].line_ids.length(), 2)
  assert_eq(
    blocks[0].text,
    "写出命题 1+1=2，用 theorem 给它命名；内核只检查命题本身是否合法。",
  )
  assert_false(blocks[1].is_multiline_paragraph)
  assert_eq(blocks[1].spans.length(), 2)
  assert_false(blocks[2].is_multiline_paragraph)
  assert_true(blocks[2].trimmed_bbox.min_x > blocks[2].bbox.min_x + 15.0)

  // Replace `命` in `命名` with `orem` inside Span 4 of Block 0, AND replace
  // `onePlusOne` with `twoPlusTwo` inside Span 1 of Block 1!
  let resolver = @textedit.FontResolver::from_fonts([
    { basefont_name: "Menlo-Regular", bytes: menlo_ttf, face_index: 0, },
    { basefont_name: "HelveticaNeue", bytes: helv_neue_ttf, face_index: 0, },
  ])
  let b0_segments : Array[@textedit.PdfRichSegment] = [
    { span_index: Some(0), text: "写出命题 ", },
    { span_index: Some(1), text: "1+1=2", },
    { span_index: Some(2), text: "，用 ", },
    { span_index: Some(3), text: "theorem", },
    { span_index: Some(4), text: " 给它orem名；内核只检查命", },
    { span_index: Some(5), text: "题本身是否合法。", },
  ]
  let (edited_raw, reports) = @textedit.apply_rich_block_edits(
    parsed,
    [
      {
        page: 1,
        line_ids: blocks[0].line_ids,
        expected_line_texts: [
          "写出命题 1+1=2，用 theorem 给它命名；内核只检查命", "题本身是否合法。",
        ],
        segments: b0_segments,
        wrap_width_user: Some(blocks[0].wrap_width_user),
        line_leading_user: Some(blocks[0].line_leading_user),
      },
    ],
    fonts=resolver,
  )
  // `orem` inside CJK prose MUST use proportional `HelveticaNeue`, NOT steal
  // `theorem`'s `FiraCode-Regular` or fallback `Menlo-Regular`!
  assert_eq(reports[0].embedded_fallback_fonts, ["HelveticaNeue"])

  let reparsed = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(edited_raw),
  )
  let after_lines = @textedit.inspect_page_text_lines(reparsed, 1)
  // Verify paragraph wrapped within `wrap_width_user` instead of overflowing right!
  assert_true(
    after_lines[0].bbox.max_x - after_lines[0].bbox.min_x <=
    blocks[0].wrap_width_user * 1.03,
  )
  // Verify re-inspecting blocks re-groups the reflowed paragraph cleanly and
  // keeps `theorem` in `8.8pt` bright-white `FiraCode-Regular`!
  let after_blocks = @textedit.inspect_page_text_blocks(reparsed, 1)
  assert_eq(after_blocks.length(), 3)
  let prepared = @textedit.prepare_rich_block(parsed, blocks[0])
  // The stop before 只 is one narrow space and seven full-width glyphs
  // from the start of the final CJK span on the first line.
  let layout = @textedit.inspect_page_text_layout(parsed, 1)[0]
  let (offset, x) = layout.carets[4][8]
  assert_eq(offset, " 给它命名；内核".length())
  assert_true((x - blocks[0].spans[4].bbox.min_x - 7.3 * 11.0).abs() < 0.001)
  let (preview, candidates) = prepared.preview(b0_segments, fonts=resolver)
  let saved = @textedit.inspect_page_text_layout(reparsed, 1)
  assert_eq(candidates.length(), 1)
  assert_eq(candidates[0], saved[0])
  assert_eq(@textedit.inspect_page_text_blocks(preview, 1), after_blocks)
  let appended = b0_segments.copy()
  appended[5] = { ..appended[5], text: appended[5].text + "1", }
  let (next, changed) = prepared.preview(appended, fonts=resolver)
  let reopened = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(next),
  )
  assert_eq(changed[0], @textedit.inspect_page_text_layout(reopened, 1)[0])
  assert_eq(changed[0].block.text, candidates[0].block.text + "1")
  assert_true(after_blocks[0].is_multiline_paragraph)
  assert_eq(
    after_blocks[0].text,
    "写出命题 1+1=2，用 theorem 给它orem名；内核只检查命题本身是否合法。",
  )
  let theorem_span = after_blocks[0].spans
    .iter()
    .find_first(s => s.text == "theorem")
    .unwrap()
  assert_true((theorem_span.font_size_user - 8.8).abs() < 0.01)
  assert_true(theorem_span.font_profile.is_monospace)
  assert_eq(theorem_span.fill_colour, Some(PdfContentRGB(0.91, 0.94, 0.97)))

  let orem_span = after_blocks[0].spans
    .iter()
    .find_first(s => s.text == "orem")
    .unwrap()
  assert_true((orem_span.font_size_user - 11.0).abs() < 0.01)
  assert_false(orem_span.font_profile.is_monospace)
  assert_eq(orem_span.fill_colour, Some(PdfContentRGB(0.58, 0.64, 0.72)))

  // Now surgically edit Span 1 (`onePlusOne` -> `twoPlusTwo`) of single-line
  // syntax-highlighted code Block 1 while keeping Span 0 (`theorem `) red!
  let (edited_code_raw, code_reports) = @textedit.apply_rich_block_edits(
    reparsed,
    [
      {
        page: 1,
        line_ids: after_blocks[1].line_ids,
        expected_line_texts: ["theorem onePlusOne"],
        segments: [
          { span_index: Some(0), text: "theorem ", },
          { span_index: Some(1), text: "twoPlusTwo", },
        ],
        wrap_width_user: None,
        line_leading_user: None,
      },
    ],
    fonts=resolver,
  )
  assert_eq(code_reports[0].embedded_fallback_fonts, ["Menlo-Regular"])
  let reparsed2 = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(edited_code_raw),
  )
  let final_blocks = @textedit.inspect_page_text_blocks(reparsed2, 1)
  assert_eq(final_blocks[1].text, "theorem twoPlusTwo")
  assert_eq(final_blocks[1].spans.length(), 2)
  assert_eq(
    final_blocks[1].spans[0].fill_colour,
    Some(PdfContentRGB(0.97, 0.44, 0.44)),
  )
  assert_eq(
    final_blocks[1].spans[1].fill_colour,
    Some(PdfContentRGB(0.38, 0.65, 0.98)),
  )
  assert_true(final_blocks[1].spans[1].font_profile.is_monospace)

  // Standalone display lines (`20pt` with `36pt` = `1.80x` inter-block spacing
  // and `< 13em` width) must stay separate single-line blocks, not merge.
  let disp_doc = @pdflite.pdf_document_empty()
  let helv = @pdflite.PdfFont::PdfFontStandard({
    font: PdfHelvetica,
    encoding: PdfWinAnsiEncoding,
  })
  let helv_num = disp_doc.write_font(helv)
  let disp_ops : Array[@content.PdfContentOp] = [
    Op_BT,
    Op_Tf(pdf_name("/F1"), 20.0),
    Op_Td(72.0, 710.0),
    Op_Tj(b"OpenSeek PDF preview"),
    Op_Td(0.0, -36.0),
    Op_Tj(b"Selectable first page text"),
    Op_ET,
  ]
  let disp_stream = disp_doc.add_object(
    @pdflite.pdf_content_stream_of_ops(disp_ops),
  )
  let disp_page = {
    ..blank,
    content: [PdfIndirect(disp_stream)],
    resources: PdfDictionary([
      (
        pdf_name("/Font"),
        PdfDictionary([(pdf_name("/F1"), PdfIndirect(helv_num))]),
      ),
    ]),
  }
  let disp_pt = disp_doc.add_pagetree([disp_page])
  ignore(disp_doc.add_root(disp_pt, []))
  let disp_parsed = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(disp_doc),
  )
  let disp_blocks = @textedit.inspect_page_text_blocks(disp_parsed, 1)
  assert_eq(disp_blocks.length(), 2)
  assert_false(disp_blocks[0].is_multiline_paragraph)
  assert_false(disp_blocks[1].is_multiline_paragraph)

  // Typst `0.68em` (`7.82pt` inside `11.5pt`) inline `raw` code spans on the
  // same baseline must merge into ONE visual line (without skipping across
  // intervening giant/out-of-band runs).
  let sub_doc = @pdflite.pdf_document_empty()
  let helv_sub = sub_doc.write_font(helv)
  let cour_sub = sub_doc.write_font(
    PdfFontStandard({ font: PdfCourier, encoding: PdfWinAnsiEncoding, }),
  )
  let sub_ops : Array[@content.PdfContentOp] = [
    Op_BT,
    Op_Tf(pdf_name("/F1"), 11.5),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 58.0, f: 305.0, }),
    Op_Tj(b"Read "),
    Op_ET,
    Op_BT,
    Op_Tf(pdf_name("/F2"), 7.82),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 88.0, f: 305.0, }),
    Op_Tj(b"Prop"),
    Op_ET,
    Op_BT,
    Op_Tf(pdf_name("/F1"), 11.5),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 110.0, f: 305.0, }),
    Op_Tj(b" as a type: "),
    Op_ET,
    Op_BT,
    Op_Tf(pdf_name("/F2"), 7.82),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 170.0, f: 305.0, }),
    Op_Tj(b"theorem"),
    Op_ET,
    Op_BT,
    Op_Tf(pdf_name("/F1"), 11.5),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 206.0, f: 305.0, }),
    Op_Tj(b" names it."),
    Op_ET,
  ]
  let sub_stream = sub_doc.add_object(
    @pdflite.pdf_content_stream_of_ops(sub_ops),
  )
  let sub_page = {
    ..blank,
    content: [PdfIndirect(sub_stream)],
    resources: PdfDictionary([
      (
        pdf_name("/Font"),
        PdfDictionary([
          (pdf_name("/F1"), PdfIndirect(helv_sub)),
          (pdf_name("/F2"), PdfIndirect(cour_sub)),
        ]),
      ),
    ]),
  }
  let sub_pt = sub_doc.add_pagetree([sub_page])
  ignore(sub_doc.add_root(sub_pt, []))
  let sub_parsed = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(sub_doc),
  )
  let sub_blocks = @textedit.inspect_page_text_blocks(sub_parsed, 1)
  assert_eq(sub_blocks.length(), 1)
  assert_eq(sub_blocks[0].spans.length(), 5)
  assert_eq(sub_blocks[0].text, "Read Prop as a type: theorem names it.")
}

///|
fn line_grouping_fixture(
  ops : Array[@content.PdfContentOp],
) -> @pdflite.PdfDocument raise {
  let doc = @pdflite.pdf_document_empty()
  let helv = doc.write_font(
    PdfFontStandard({ font: PdfHelvetica, encoding: PdfWinAnsiEncoding, }),
  )
  let cour = doc.write_font(
    PdfFontStandard({ font: PdfCourier, encoding: PdfWinAnsiEncoding, }),
  )
  let stream = doc.add_object(@pdflite.pdf_content_stream_of_ops(ops))
  let blank = @page.pdf_page_blank(@geometry.paper_a4)
  let page = {
    ..blank,
    content: [PdfIndirect(stream)],
    resources: PdfDictionary([
      (
        pdf_name("/Font"),
        PdfDictionary([
          (pdf_name("/F1"), PdfIndirect(helv)),
          (pdf_name("/F2"), PdfIndirect(cour)),
        ]),
      ),
    ]),
  }
  let pt = doc.add_pagetree([page])
  ignore(doc.add_root(pt, []))
  @pdflite.pdf_read_document_from_bytes(@pdflite.pdf_write_document(doc))
}

///|
fn show_at(
  font : String,
  size : Double,
  x : Double,
  y : Double,
  text : Bytes,
) -> Array[@content.PdfContentOp] {
  [
    Op_BT,
    Op_Tf(pdf_name(font), size),
    Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: x, f: y, }),
    Op_Tj(text),
    Op_ET,
  ]
}

///|
test "visual lines group by shared baseline regardless of font size, and keep shifted scripts and distant labels separate" {
  // 1. A 5pt monospace span (0.43x of 11.5pt prose) on the same baseline joins
  //    the prose line as its own styled span.
  let tiny_code = line_grouping_fixture(
    [
      ..show_at("/F1", 11.5, 72.0, 700.0, b"Call "),
      ..show_at("/F2", 5.0, 100.0, 700.0, b"f(x)"),
      ..show_at("/F1", 11.5, 113.0, 700.0, b" now."),
    ],
  )
  let tiny_lines = @textedit.inspect_page_text_lines(tiny_code, 1)
  assert_eq(tiny_lines.length(), 1)
  assert_eq(tiny_lines[0].text, "Call f(x) now.")
  let tiny_blocks = @textedit.inspect_page_text_blocks(tiny_code, 1)
  assert_eq(tiny_blocks[0].spans.length(), 3)
  assert_eq(tiny_blocks[0].spans[0].font_size_user, 11.5)

  // 2. A superscript raised off the prose baseline stays a separate line, so
  //    rewriting the prose line never flattens it onto the baseline.
  let superscript = line_grouping_fixture(
    [
      ..show_at("/F1", 11.0, 72.0, 650.0, b"E = mc"),
      ..show_at("/F1", 7.0, 108.0, 654.5, b"2"),
    ],
  )
  let sup_lines = @textedit.inspect_page_text_lines(superscript, 1)
  assert_eq(sup_lines.length(), 2)
  assert_eq(sup_lines[0].text, "E = mc")
  assert_eq(sup_lines[1].text, "2")

  // 3. A small label sharing the baseline of a large heading but separated by
  //    more than 1.4x of the label's own size stays a separate line.
  let heading_label = line_grouping_fixture(
    [
      ..show_at("/F1", 24.0, 72.0, 600.0, b"Title"),
      ..show_at("/F1", 9.0, 160.0, 600.0, b"p. 3"),
    ],
  )
  let hl_lines = @textedit.inspect_page_text_lines(heading_label, 1)
  assert_eq(hl_lines.length(), 2)
  assert_eq(hl_lines[0].text, "Title")
  assert_eq(hl_lines[1].text, "p. 3")
}

///|
test "an adjacent row's font bounds do not split a mixed-font line" {
  let doc = line_grouping_fixture(
    [
      ..show_at("/F1", 20.0, 72.0, 710.0, b"H"),
      ..show_at("/F2", 20.0, 86.44, 710.0, b"i"),
      ..show_at("/F1", 20.0, 72.0, 730.0, b"Prior row"),
    ],
  )
  let lines = @textedit.inspect_page_text_lines(doc, 1)
  assert_eq(lines.length(), 2)
  assert_eq(lines[0].text, "Hi")
  assert_eq(lines[1].text, "Prior row")
}

///|
test "a raised exponent between two runs still interrupts the baseline" {
  let doc = line_grouping_fixture(
    [
      ..show_at("/F1", 20.0, 72.0, 710.0, b"x"),
      ..show_at("/F1", 12.0, 82.0, 718.0, b"2"),
      ..show_at("/F1", 20.0, 89.0, 710.0, b"+y"),
    ],
  )
  let lines = @textedit.inspect_page_text_lines(doc, 1)
  assert_eq(lines.map(line => line.text), ["x", "2", "+y"])
}

///|
test "bold detection reads embedded OS/2 weight and 2 Tr faux bold, and synthesizes 2 Tr bold when only a regular fallback font exists" {
  // 1. Subset font whose name has NO "Bold" and whose StemV is lowered to 80,
  //    but whose embedded OS/2 usWeightClass is 700, containing only "123".
  let anon_bold_subset = make_synthetic_ttf_with_weight(
    "CustomAnonSans",
    [('1', 550), ('2', 550), ('3', 550)],
    us_weight_class=700,
  )
  let reg_fallback_ttf = make_synthetic_ttf_with_weight(
    "FallbackSans-Regular",
    [
      (' ', 300),
      ('1', 550),
      ('2', 550),
      ('3', 550),
      ('4', 550),
      ('5', 550),
      ('6', 550),
      ('7', 550),
      ('测', 1000),
      ('试', 1000),
    ],
    us_weight_class=400,
  )
  let doc = @pdflite.pdf_document_empty()
  let (f_bold_num, f_bold_enc) = doc.embed_cid_font_subset(
    anon_bold_subset,
    basefont_name="CustomAnonSans",
    ['1'.to_int(), '2'.to_int(), '3'.to_int()],
  )
  // Replace /FontFile2 with the full TrueType bytes retaining OS/2 (as Word /
  // Acrobat / LibreOffice subsets do) and lower /StemV to 80 so ONLY embedded
  // OS/2 usWeightClass=700 identifies /F1 as bold. Also test a second font /F3
  // stripped of OS/2 (via subsetter) with /StemV 80 and /FontWeight 700 (as
  // Typst pdf-writer produces).
  let raw_os2_stream_num = doc.add_object(
    @syntax.pdf_stream(
      PdfDictionary([
        (pdf_name("/Length"), PdfInteger(anon_bold_subset.length())),
        (pdf_name("/Length1"), PdfInteger(anon_bold_subset.length())),
      ]),
      StreamGot(anon_bold_subset),
    ),
  )
  if doc.lookup_direct(
      pdf_name("/DescendantFonts"),
      doc.direct(PdfIndirect(f_bold_num)),
    )
    is Some(PdfArray([PdfIndirect(cid_num)])) &&
    doc.direct(PdfIndirect(cid_num)) is (PdfDictionary(_) as cid_dict) &&
    cid_dict.lookup_immediate(pdf_name("/FontDescriptor"))
    is Some(PdfIndirect(desc_num)) &&
    doc.direct(PdfIndirect(desc_num)) is (PdfDictionary(_) as desc_dict) {
    doc.add_object_given_number(
      desc_num,
      desc_dict
      .add_dict_entry(pdf_name("/StemV"), PdfInteger(80))
      .add_dict_entry(pdf_name("/FontFile2"), PdfIndirect(raw_os2_stream_num)),
    )
  }
  let (f_typst_num, f_typst_enc) = doc.embed_cid_font_subset(
    make_synthetic_ttf_with_weight(
      "AnonVariableMaster",
      [('1', 550), ('2', 550), ('3', 550)],
      us_weight_class=400,
    ),
    basefont_name="AnonVariableMaster",
    ['1'.to_int(), '2'.to_int(), '3'.to_int()],
  )
  if doc.lookup_direct(
      pdf_name("/DescendantFonts"),
      doc.direct(PdfIndirect(f_typst_num)),
    )
    is Some(PdfArray([PdfIndirect(cid_num)])) &&
    doc.direct(PdfIndirect(cid_num)) is (PdfDictionary(_) as cid_dict) &&
    cid_dict.lookup_immediate(pdf_name("/FontDescriptor"))
    is Some(PdfIndirect(desc_num)) &&
    doc.direct(PdfIndirect(desc_num)) is (PdfDictionary(_) as desc_dict) {
    doc.add_object_given_number(
      desc_num,
      desc_dict
      .add_dict_entry(pdf_name("/StemV"), PdfInteger(80))
      .add_dict_entry(pdf_name("/FontWeight"), PdfInteger(700)),
    )
  }
  let encode_typst_123 = {
    let chunks : Array[Byte] = []
    for ch in "123" {
      let (b, _) = f_typst_enc.encode_bytes(ch.to_int()).unwrap()
      for byte in b {
        chunks.push(byte)
      }
    }
    Bytes::from_array(chunks)
  }
  let encode_123 = {
    let chunks : Array[Byte] = []
    for ch in "123" {
      let (b, _) = f_bold_enc.encode_bytes(ch.to_int()).unwrap()
      for byte in b {
        chunks.push(byte)
      }
    }
    Bytes::from_array(chunks)
  }
  let helv_num = doc.write_font(
    PdfFontStandard({ font: PdfHelvetica, encoding: PdfWinAnsiEncoding, }),
  )
  let stream_num = doc.add_object(
    @pdflite.pdf_content_stream_of_ops([
      // Line 0: True bold subset "123" (via OS/2 weight=700, 0 Tr) in blue ink
      Op_BT,
      Op_rg(0.1, 0.2, 0.8),
      Op_Tf(pdf_name("/F1"), 20.0),
      Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 720.0, }),
      Op_Tj(encode_123),
      Op_ET,
      // Line 1: Regular Helvetica "123" drawn with 2 Tr faux bold
      Op_BT,
      Op_g(0.0),
      Op_G(0.0),
      Op_w(0.6),
      Op_Tr(2),
      Op_Tf(pdf_name("/F2"), 20.0),
      Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 680.0, }),
      Op_Tj(b"123"),
      Op_Tr(0),
      Op_w(1.0),
      Op_ET,
      // Line 2: Hollow outline text (1 Tr) must NOT be treated as bold
      Op_BT,
      Op_Tr(1),
      Op_Tf(pdf_name("/F2"), 20.0),
      Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 640.0, }),
      Op_Tj(b"Hollow"),
      Op_Tr(0),
      Op_ET,
      // Line 3: Typst-style stripped subset with /StemV 80 and /FontWeight 700
      Op_BT,
      Op_Tf(pdf_name("/F3"), 20.0),
      Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 600.0, }),
      Op_Tj(encode_typst_123),
      Op_ET,
    ]),
  )
  let blank = @page.pdf_page_blank(@geometry.paper_a4)
  let page = {
    ..blank,
    content: [PdfIndirect(stream_num)],
    resources: PdfDictionary([
      (
        pdf_name("/Font"),
        PdfDictionary([
          (pdf_name("/F1"), PdfIndirect(f_bold_num)),
          (pdf_name("/F2"), PdfIndirect(helv_num)),
          (pdf_name("/F3"), PdfIndirect(f_typst_num)),
        ]),
      ),
    ]),
  }
  let pt = doc.add_pagetree([page])
  ignore(doc.add_root(pt, []))
  let parsed = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(doc),
  )

  let blocks0 = @textedit.inspect_page_text_blocks(parsed, 1)
  assert_eq(blocks0.length(), 4)
  assert_true(blocks0[0].spans[0].font_profile.is_bold)
  assert_eq(blocks0[0].spans[0].font_weight, 700)
  assert_true(blocks0[1].spans[0].font_profile.is_bold)
  assert_eq(blocks0[1].spans[0].font_weight, 700)
  assert_false(blocks0[2].spans[0].font_profile.is_bold)
  assert_eq(blocks0[2].spans[0].font_weight, 400)
  assert_true(blocks0[3].spans[0].font_profile.is_bold)
  assert_eq(blocks0[3].spans[0].font_weight, 700)

  // Only a Regular (weight 400) fallback font is available when appending "456"
  let reg_only_resolver = @textedit.FontResolver::from_fonts([
    {
      basefont_name: "FallbackSans-Regular",
      bytes: reg_fallback_ttf,
      face_index: 0,
    },
  ])
  let (edited1, _) = @textedit.apply_rich_block_edits(
    parsed.copy(),
    [
      {
        page: 1,
        line_ids: blocks0[0].line_ids,
        expected_line_texts: ["123"],
        segments: [{ span_index: Some(0), text: "123456", }],
        wrap_width_user: None,
        line_leading_user: None,
      },
    ],
    fonts=reg_only_resolver,
  )
  let saved1 = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(edited1),
  )
  let page1 = saved1.pages_of_pagetree()[0]
  let ops1 = saved1.parse_content_ops_with_resources(
    page1.resources,
    page1.content,
  )
  // Verify synthetic bold operators were emitted for Line 0:
  // `Op_RG(0.1, 0.2, 0.8)` matching blue fill, `Op_j(1)` round join, `Op_Tr(2)`,
  // and proportional stroke width ~ 20.0 * 0.03 = 0.60, followed by restore `Op_Tr(0)`.
  assert_true(
    ops1
    .iter()
    .any(op => {
      match op {
        Op_RG(r, g, b) =>
          (r - 0.1).abs() < 0.001 &&
          (g - 0.2).abs() < 0.001 &&
          (b - 0.8).abs() < 0.001
        _ => false
      }
    }),
  )
  assert_true(ops1.contains(Op_j(1)))
  assert_true(ops1.contains(Op_Tr(2)))
  // Verify character-spacing compensation `Op_Tc(0.50)` (20pt * 0.025) and its
  // exact restoration `Op_Tc(0.0)` were emitted so stroked glyphs do not collide.
  assert_true(
    ops1.iter().any(op => op is Op_Tc(tc) && (tc - 0.50).abs() < 0.001),
  )
  assert_true(ops1.contains(Op_Tc(0.0)))
  // Re-inspecting saved1 must preserve bold status across a second sequential edit!
  let blocks1 = @textedit.inspect_page_text_blocks(saved1, 1)
  assert_eq(blocks1[0].text, "123456")
  assert_true(blocks1[0].spans[0].font_profile.is_bold)
  assert_eq(blocks1[0].spans[0].font_weight, 700)

  let (edited2, _) = @textedit.apply_rich_block_edits(
    saved1,
    [
      {
        page: 1,
        line_ids: blocks1[0].line_ids,
        expected_line_texts: ["123456"],
        segments: [{ span_index: Some(0), text: "123456 测试", }],
        wrap_width_user: None,
        line_leading_user: None,
      },
    ],
    fonts=reg_only_resolver,
  )
  let saved2 = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(edited2),
  )
  let blocks2 = @textedit.inspect_page_text_blocks(saved2, 1)
  assert_eq(blocks2[0].text, "123456 测试")
  assert_true(blocks2[0].spans.iter().all(s => s.font_profile.is_bold))

  // Now verify anti-double-bolding on Line 1 (which was Regular Helvetica + 2 Tr):
  // when a TRUE Bold fallback font (weight 700) IS available for "测试", the
  // true-bold fallback run must switch to 0 Tr instead of inheriting 2 Tr!
  let true_bold_ttf = make_synthetic_ttf_with_weight(
    "FallbackSans-Bold",
    [('测', 1000), ('试', 1000)],
    us_weight_class=700,
  )
  let bold_resolver = @textedit.FontResolver::from_fonts([
    {
      basefont_name: "FallbackSans-Regular",
      bytes: reg_fallback_ttf,
      face_index: 0,
    },
    { basefont_name: "FallbackSans-Bold", bytes: true_bold_ttf, face_index: 0, },
  ])
  let (edited_line1, reports_line1) = @textedit.apply_rich_block_edits(
    parsed.copy(),
    [
      {
        page: 1,
        line_ids: blocks0[1].line_ids,
        expected_line_texts: ["123"],
        segments: [{ span_index: Some(0), text: "123测试", }],
        wrap_width_user: None,
        line_leading_user: None,
      },
    ],
    fonts=bold_resolver,
  )
  assert_eq(reports_line1[0].embedded_fallback_fonts, ["FallbackSans-Bold"])
  let saved_line1 = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(edited_line1),
  )
  let blocks_line1 = @textedit.inspect_page_text_blocks(saved_line1, 1)
  assert_eq(blocks_line1[1].text, "123测试")
  assert_true(blocks_line1[1].spans.iter().all(s => s.font_profile.is_bold))
}

///|
test "FontResolver::from_fonts matches bold faces across MT/PSMT vendor suffixes and CJK serif/sans families" {
  let glyphs : ReadOnlyArray[(Char, Int32)] = [('4', 550), ('中', 1000)]
  let arial_reg = make_synthetic_ttf_with_weight(
    "ArialMT",
    glyphs,
    us_weight_class=400,
  )
  let arial_bold = make_synthetic_ttf_with_weight(
    "Arial-BoldMT",
    glyphs,
    us_weight_class=700,
  )
  let hiragino_w6 = make_synthetic_ttf_with_weight(
    "HiraginoSansGB-W6",
    glyphs,
    us_weight_class=600,
  )
  let songti_reg = make_synthetic_ttf_with_weight(
    "STSongti-SC-Regular",
    glyphs,
    us_weight_class=400,
  )
  let songti_bold = make_synthetic_ttf_with_weight(
    "STSongti-SC-Bold",
    glyphs,
    us_weight_class=700,
  )
  let resolver = @textedit.FontResolver::from_fonts([
    { basefont_name: "ArialMT", bytes: arial_reg, face_index: 0, },
    { basefont_name: "Arial-BoldMT", bytes: arial_bold, face_index: 0, },
    { basefont_name: "HiraginoSansGB-W6", bytes: hiragino_w6, face_index: 0, },
    { basefont_name: "STSongti-SC-Regular", bytes: songti_reg, face_index: 0, },
    { basefont_name: "STSongti-SC-Bold", bytes: songti_bold, face_index: 0, },
  ])
  // Even when basefont says "ArialMT" (e.g. bolded via 2 Tr or /FontWeight 700),
  // is_bold=true must pick "Arial-BoldMT" rather than "ArialMT".
  let bold_arial_profile = @textedit.PdfFontStyleProfile::{
    basefont: "ArialMT",
    is_serif: false,
    is_monospace: false,
    is_bold: true,
    is_italic: false,
    is_cjk: false,
    cap_height_ratio: None,
  }
  assert_eq(
    resolver.resolve(bold_arial_profile, '4'.to_int()).map(f => f.basefont_name),
    Some("Arial-BoldMT"),
  )
  // CJK serif bold (e.g. SourceHanSerifSC-Bold) must pick STSongti-SC-Bold over
  // HiraginoSansGB-W6 and STSongti-SC-Regular.
  let bold_cjk_serif = @textedit.PdfFontStyleProfile::{
    basefont: "SourceHanSerifSC-Bold",
    is_serif: true,
    is_monospace: false,
    is_bold: true,
    is_italic: false,
    is_cjk: true,
    cap_height_ratio: None,
  }
  assert_eq(
    resolver.resolve(bold_cjk_serif, '中'.to_int()).map(f => f.basefont_name),
    Some("STSongti-SC-Bold"),
  )
  // Light-named basefont that is bolded (`is_bold=true`) must infer weight 700.
  assert_eq(@textedit.infer_font_weight_from_name("Calibri-Light", true), 700)
  assert_eq(
    @textedit.infer_font_weight_from_name("STHeitiSC-Medium", true),
    700,
  )
}

///|
test "multi-line bold paragraph reflow synthesizes 2 Tr bold on regular fallback glyphs and restores stream state" {
  let bold_subset = make_synthetic_ttf_with_weight(
    "AnonParagraphFont",
    [('1', 550), ('2', 550), ('3', 550), (' ', 300)],
    us_weight_class=700,
  )
  let reg_fallback = make_synthetic_ttf_with_weight(
    "ParagraphFallback-Regular",
    [
      (' ', 300),
      ('1', 550),
      ('2', 550),
      ('3', 550),
      ('4', 550),
      ('5', 550),
      ('6', 550),
    ],
    us_weight_class=400,
  )
  let doc = @pdflite.pdf_document_empty()
  let (f_num, f_enc) = doc.embed_cid_font_subset(
    bold_subset,
    basefont_name="AnonParagraphFont",
    ['1'.to_int(), '2'.to_int(), '3'.to_int(), ' '.to_int()],
  )
  let enc_str = (s : String) => {
    let out : Array[Byte] = []
    for ch in s {
      let (b, _) = f_enc.encode_bytes(ch.to_int()).unwrap()
      for byte in b {
        out.push(byte)
      }
    }
    Bytes::from_array(out)
  }
  let stream_num = doc.add_object(
    @pdflite.pdf_content_stream_of_ops([
      Op_BT,
      Op_Tf(pdf_name("/F1"), 12.0),
      Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 720.0, }),
      Op_Tj(enc_str("123 123 123 123 123 123 123 123")),
      Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 704.0, }),
      Op_Tj(enc_str("123 123 123")),
      Op_ET,
    ]),
  )
  let blank = @page.pdf_page_blank(@geometry.paper_a4)
  let page = {
    ..blank,
    content: [PdfIndirect(stream_num)],
    resources: PdfDictionary([
      (
        pdf_name("/Font"),
        PdfDictionary([(pdf_name("/F1"), PdfIndirect(f_num))]),
      ),
    ]),
  }
  let pt = doc.add_pagetree([page])
  ignore(doc.add_root(pt, []))
  let parsed = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(doc),
  )
  let blocks = @textedit.inspect_page_text_blocks(parsed, 1)
  assert_eq(blocks.length(), 1)
  assert_true(blocks[0].is_multiline_paragraph)

  let resolver = @textedit.FontResolver::from_fonts([
    {
      basefont_name: "ParagraphFallback-Regular",
      bytes: reg_fallback,
      face_index: 0,
    },
  ])
  let prepared = @textedit.prepare_rich_block(parsed, blocks[0])
  let (preview_doc, preview_layouts) = prepared.preview(
    [
      { span_index: Some(0), text: "123 456 456 456 456 ", },
      { span_index: Some(1), text: "456 456", },
    ],
    fonts=resolver,
  )
  assert_eq(preview_layouts.length(), 1)
  assert_true(
    preview_layouts[0].block.spans.iter().all(s => s.font_profile.is_bold),
  )
  let p0 = preview_doc.pages_of_pagetree()[0]
  let p_ops = preview_doc.parse_content_ops_with_resources(
    p0.resources,
    p0.content,
  )
  assert_true(p_ops.contains(Op_Tr(2)))
  assert_true(p_ops.contains(Op_j(1)))
  assert_true(p_ops.contains(Op_Tr(0)))
  assert_true(
    p_ops.iter().any(op => op is Op_Tc(tc) && (tc - 0.30).abs() < 0.001),
  )
  assert_true(p_ops.contains(Op_Tc(0.0)))
}

///|
test "outline stem-thickness detects stripped-metadata bold variable subsets and semi-transparent ExtGState suppresses 2 Tr double-alpha" {
  // Build two stem-shaped fonts: one with 75-unit stems (Regular/Thin) and one
  // with 150-unit stems (Bold), then subset both via `embed_cid_font_subset`
  // (which strips OS/2) and overwrite `/StemV` to 80 with non-bold names.
  // Because `make_synthetic_ttf` sets glyph width = `advance - 40`, advance=115
  // produces a 75x720 stem and advance=190 produces a 150x720 stem.
  let thin_stem_ttf = make_synthetic_ttf_with_weight(
    "VarSans-Thin",
    [('1', 115), ('2', 115)],
    us_weight_class=400,
  )
  let bold_stem_ttf = make_synthetic_ttf_with_weight(
    "VarSans-Thin",
    [('1', 190), ('2', 190)],
    us_weight_class=400,
  )
  let doc = @pdflite.pdf_document_empty()
  let (f_thin, enc_thin) = doc.embed_cid_font_subset(
    thin_stem_ttf,
    basefont_name="VarSans-Thin",
    ['1'.to_int(), '2'.to_int()],
  )
  let (f_thick, enc_thick) = doc.embed_cid_font_subset(
    bold_stem_ttf,
    basefont_name="VarSans-Thin",
    ['1'.to_int(), '2'.to_int()],
  )
  for f_num in [f_thin, f_thick] {
    if doc.lookup_direct(
        pdf_name("/DescendantFonts"),
        doc.direct(PdfIndirect(f_num)),
      )
      is Some(PdfArray([PdfIndirect(cid_num)])) &&
      doc.direct(PdfIndirect(cid_num)) is (PdfDictionary(_) as cid_dict) &&
      cid_dict.lookup_immediate(pdf_name("/FontDescriptor"))
      is Some(PdfIndirect(desc_num)) &&
      doc.direct(PdfIndirect(desc_num)) is (PdfDictionary(_) as desc_dict) {
      doc.add_object_given_number(
        desc_num,
        desc_dict.add_dict_entry(pdf_name("/StemV"), PdfInteger(80)),
      )
    }
  }
  let (b_thin, _) = enc_thin.encode_bytes('1'.to_int()).unwrap()
  let (b_thick, _) = enc_thick.encode_bytes('1'.to_int()).unwrap()
  let stream_num = doc.add_object(
    @pdflite.pdf_content_stream_of_ops([
      // Line 0: Opaque stripped-metadata thin-stem "1" -> NOT bold
      Op_BT,
      Op_Tf(pdf_name("/FThin"), 18.0),
      Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 740.0, }),
      Op_Tj(b_thin),
      Op_ET,
      // Line 1: Opaque stripped-metadata thick-stem "1" -> detected as Bold!
      Op_BT,
      Op_Tf(pdf_name("/FThick"), 18.0),
      Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 700.0, }),
      Op_Tj(b_thick),
      Op_ET,
      // Line 2: Semi-transparent (`ca = 0.5`) bold line -> recognized as bold,
      // but fallback to a regular font must NOT inject `2 Tr` double-alpha halo!
      Op_q,
      Op_gs(pdf_name("/GSAlpha")),
      Op_BT,
      Op_Tf(pdf_name("/FBoldStd"), 18.0),
      Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 660.0, }),
      Op_Tj(b"123"),
      Op_ET,
      Op_Q,
    ]),
  )
  let helv_bold = doc.write_font(
    PdfFontStandard({ font: PdfHelveticaBold, encoding: PdfWinAnsiEncoding, }),
  )
  let blank = @page.pdf_page_blank(@geometry.paper_a4)
  let page = {
    ..blank,
    content: [PdfIndirect(stream_num)],
    resources: PdfDictionary([
      (
        pdf_name("/Font"),
        PdfDictionary([
          (pdf_name("/FThin"), PdfIndirect(f_thin)),
          (pdf_name("/FThick"), PdfIndirect(f_thick)),
          (pdf_name("/FBoldStd"), PdfIndirect(helv_bold)),
        ]),
      ),
      (
        pdf_name("/ExtGState"),
        PdfDictionary([
          (
            pdf_name("/GSAlpha"),
            PdfDictionary([(pdf_name("/ca"), PdfReal(0.5))]),
          ),
        ]),
      ),
    ]),
  }
  let pt = doc.add_pagetree([page])
  ignore(doc.add_root(pt, []))
  let parsed = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(doc),
  )
  let blocks = @textedit.inspect_page_text_blocks(parsed, 1)
  assert_eq(blocks.length(), 3)
  assert_false(blocks[0].spans[0].font_profile.is_bold)
  assert_true(blocks[1].spans[0].font_profile.is_bold)
  assert_eq(blocks[1].spans[0].font_weight, 700)
  assert_true(blocks[2].spans[0].font_profile.is_bold)

  let reg_cjk_fb = make_synthetic_ttf_with_weight(
    "OnlyRegularCJK",
    [('测', 1000)],
    us_weight_class=400,
  )
  let resolver = @textedit.FontResolver::from_fonts([
    { basefont_name: "OnlyRegularCJK", bytes: reg_cjk_fb, face_index: 0, },
  ])
  let (edited_alpha, _) = @textedit.apply_rich_block_edits(
    parsed,
    [
      {
        page: 1,
        line_ids: blocks[2].line_ids,
        expected_line_texts: ["123"],
        segments: [{ span_index: Some(0), text: "123测", }],
        wrap_width_user: None,
        line_leading_user: None,
      },
    ],
    fonts=resolver,
  )
  let saved_alpha = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(edited_alpha),
  )
  let p_alpha = saved_alpha.pages_of_pagetree()[0]
  let alpha_ops = saved_alpha.parse_content_ops_with_resources(
    p_alpha.resources,
    p_alpha.content,
  )
  assert_false(alpha_ops.contains(Op_Tr(2)))
}
