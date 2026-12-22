# pdflite/textedit

`moonbitlang/pdflite/textedit` inspects editable text lines in PDF Page User
Space and performs surgical in-place text replacement on PDF content streams.

```mermaid
flowchart LR
  Doc[PdfDocument] --> Inspect[inspect_page_text_lines]
  Inspect --> Target["ByLineId / ByGeometry"]
  Target --> Rewrite[apply_text_edits]
  Fonts[FontResolver] --> Rewrite
  Rewrite --> UpdatedDoc["Updated PdfDocument + AppliedTextEdit"]
```

## Checked Examples

```moonbit check
///|
fn readme_pdf_name(text : String) -> @core.PdfName {
  @core.pdf_name_of_bytes(@ascii.encode(text))
}

///|
test "inspect and edit a text span in place" {
  let doc = @pdflite.pdf_document_empty()
  let font = @pdflite.pdf_make_font(
    readme_pdf_name("/Helvetica"),
    PdfWinAnsiEncoding,
  )
  let page = @page.PdfPage::{
    ..@page.pdf_page_blank(@geometry.paper_a4),
    content: [
      @pdflite.pdf_content_stream_of_ops([
        Op_BT,
        Op_Tf(readme_pdf_name("/F0"), 12.0),
        Op_Tm({ a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 72.0, f: 720.0, }),
        Op_Tj(@ascii.encode("Version 2025")),
        Op_ET,
      ]),
    ],
    resources: @syntax.pdf_dictionary([
      (
        readme_pdf_name("/Font"),
        @syntax.pdf_dictionary([(readme_pdf_name("/F0"), font)]),
      ),
    ]),
  }
  let page_root = doc.add_pagetree([page])
  ignore(doc.add_root(page_root, []))
  let parsed = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(doc),
  )
  let lines = @textedit.inspect_page_text_lines(parsed, 1)
  assert_eq(lines.length(), 1)
  assert_eq(lines[0].text, "Version 2025")
  let layout = @textedit.inspect_page_text_layout(parsed, 1)[0]
  let session = @textedit.prepare_rich_block(parsed, layout.block)
  for text in ["Version 2", "Version 2026"] {
    let (_, draft) = session.preview(
      [{ span_index: Some(0), text, }],
      fonts=@textedit.FontResolver::none(),
    )
    assert_eq(draft[0].block.text, text)
    assert_eq(draft[0].carets[0].last().unwrap().0, text.length())
  }
  let (updated, _) = @textedit.apply_text_edits(
    parsed,
    [
      {
        page: 1,
        target: ByLineId(line_id=lines[0].line_id, char_range=Some((8, 12))),
        expected_text: "2025",
        replacement_text: "2026",
        style_override: None,
        shift_trailing_in_line: true,
      },
    ],
    fonts=@textedit.FontResolver::none(),
  )
  let reparsed = @pdflite.pdf_read_document_from_bytes(
    @pdflite.pdf_write_document(updated),
  )
  let after = @textedit.inspect_page_text_lines(reparsed, 1)
  assert_eq(after[0].text, "Version 2026")
}
```

## Package Notes

- For interactive editing, call `prepare_rich_block` once when focusing a
  block. Pass the full set of replacement segments to each `preview` call.
  Render page 1 of the returned document. Layout candidates cover just the
  affected text when possible, and may be empty after deletion. Shared text
  positioning and Form XObjects can require full-page inspection.
- Save against the original document with `apply_rich_block_edits`, using
  the original block's `line_ids` and the layout's `line_texts`. Discard the
  session after saving. Preview IDs belong to the temporary layout only.
- `inspect_page_text_lines` extracts single-line logical text spans in Page User
  Space without merging across wide horizontal column gaps (`> 1.5em`).
- `resolve_text_edit_target` validates a line or sub-span selector against
  `expected_text` before mutation, supporting both snapshot `line_id`s and
  PDF.js-style `ByGeometry` bounding boxes.
- `apply_text_edits` reuses verified glyphs from the original font resource
  (rejecting stripped subset glyph outlines) and embeds shared `/Type0`
  (`/Identity-H`) subsets with `/ToUnicode` CMaps for missing characters.
- Intra-line adjustments use `TJ` kerning offsets and `Tf` switches without
  clobbering the `BT..ET` text line matrix (`T_lm`), and shared Form XObjects
  are isolated via Copy-on-Write.
