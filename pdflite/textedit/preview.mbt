///|
/// Physical line texts for edit validation and one caret list per block span.
/// Each pair is a span-relative UTF-16 offset and a horizontal page-space x.
/// A synthetic space at a soft wrap has no glyph or extra stop on that row.
#derive(Debug, Eq)
pub(all) struct TextBlockLayout {
  block : EditableTextBlock
  line_texts : Array[String]
  carets : Array[Array[(Int32, Double)]]
}

///|
fn page_text_layout(index : PageIndex) -> Array[TextBlockLayout] {
  build_page_blocks(index).map(b => {
    let carets : Array[Array[(Int32, Double)]] = []
    let mut row = -1
    let mut cursor = 0
    for entry in b.span_refs {
      let span = entry.span
      if row != span.line_index {
        row = span.line_index
        cursor = 0
      }
      let atoms = index.lines[b.line_indices[row]].atoms
      let stops : Array[(Int32, Double)] = [(0, span.bbox.min_x)]
      let mut end = span.text.length()
      if cursor < atoms.length() {
        let start = atoms[cursor].utf16_start
        while cursor < atoms.length() &&
              atoms[cursor].run_idx == entry.run_idx_in_line {
          let atom = atoms[cursor]
          if atom.utf16_start > start {
            stops.push((atom.utf16_start - start, atom.bbox.min_x))
          }
          end = atom.utf16_end - start
          cursor += 1
        }
      }
      stops.push((end, span.bbox.max_x))
      carets.push(stops)
    }
    {
      block: b.public_block,
      line_texts: [
        for i in b.line_indices => index.lines[i].public_line.text
      ],
      carets,
    }
  })
}

///|
/// Inspect blocks, physical lines and horizontal caret stops in one pass.
pub fn inspect_page_text_layout(
  doc : @pdflite.PdfDocument,
  page : Int32,
) -> Array[TextBlockLayout] raise PdfTextEditError {
  let pages = doc.pages_of_pagetree() catch { err => raise Pdf(err) }
  page_text_layout(build_page_index(doc, pages, page))
}

///|
/// A reusable snapshot of a single page and the original block to reflow.
pub struct PreparedRichBlock {
  priv doc : @pdflite.PdfDocument
  priv index : PageIndex
  priv block : IndexedBlock
  priv edit : PdfRichBlockEdit
  priv window : (Int32, Int32)?
}

///|
// Keep the untouched prefix and suffix lengths. A shared text position,
// interleaved column or Form invocation requires full-page inspection.
fn block_window(index : PageIndex, b : IndexedBlock) -> (Int32, Int32)? {
  if index.streams.length() != 1 {
    return None
  }
  let ops = index.streams[0].ops
  let mut first = ops.length()
  let mut last = -1
  for i in b.line_indices {
    for run in index.lines[i].runs {
      first = first.min(run.first_op)
      last = last.max(run.last_op)
    }
  }
  for i, line in index.lines {
    if !b.line_indices.contains(i) &&
      line.runs.iter().any(r => r.last_op >= first && r.first_op <= last) {
      return None
    }
  }
  let mut previous : Bool? = None
  for i, op in ops {
    match op {
      Op_BT | Op_ET | Op_Tm(_) | Op_Td(_, _) | Op_TD(_, _) | Op_Tstar =>
        previous = None
      Op_Tj(_) | Op_TJ(_) => {
        let inside = i >= first && i <= last
        if previous is Some(prev) && prev != inside {
          return None
        }
        previous = Some(inside)
      }
      Op_quote(_) | Op_double_quote(_, _, _) => return None
      _ => ()
    }
  }
  Some((first, ops.length() - last - 1))
}

///|
/// Prepare an inspected block once per editing session. Prepare again after
/// committing changes to the source document.
pub fn prepare_rich_block(
  doc : @pdflite.PdfDocument,
  block : EditableTextBlock,
) -> PreparedRichBlock raise PdfTextEditError {
  let count = doc.pages_of_pagetree_quick() catch { err => raise Pdf(err) }
  if block.page < 1 || block.page > count {
    raise PageOutOfRange(block.page)
  }
  let source = if count == 1 {
    doc.copy()
  } else {
    doc.pdf_of_pages([block.page]) catch {
      err => raise Pdf(err)
    }
  }
  let selected = source.pages_of_pagetree() catch { err => raise Pdf(err) }
  let index = index_page(source, selected[0], block.page)
  guard build_page_blocks(index)
    .iter()
    .find_first(b => b.public_block.block_id == block.block_id)
    is Some(b) else {
    raise TargetNotFound(page=block.page, expected=block.text)
  }
  let original = b.public_block
  if original.text != block.text {
    raise TextMismatch(expected=block.text, actual=original.text)
  }
  if original != block {
    raise TargetNotFound(page=block.page, expected=block.text)
  }
  for i in b.line_indices {
    let status = index.lines[i].public_line.status
    if status != Editable {
      raise NotEditable(status)
    }
  }
  let edit = PdfRichBlockEdit::{
    page: 1,
    line_ids: original.line_ids,
    expected_line_texts: [
      for i in b.line_indices => index.lines[i].public_line.text
    ],
    segments: [],
    wrap_width_user: if original.is_multiline_paragraph {
      Some(original.wrap_width_user)
    } else {
      None
    },
    line_leading_user: if original.is_multiline_paragraph {
      Some(original.line_leading_user)
    } else {
      None
    },
  }
  let window = block_window(index, b)
  // An independent block needs only its own runs for font lookup and
  // advance compensation. Keep their original operator positions for writing.
  let (snapshot, target) = if window is Some(_) {
    let lines = b.line_indices.map(i => index.lines[i])
    let all_runs : Array[IndexedRun] = []
    for line in lines {
      all_runs.append(line.runs)
    }
    let line_indices = [ for i in 0..<lines.length() => i ]
    ({ ..index, lines, all_runs, }, { ..b, line_indices, })
  } else {
    (index, b)
  }
  { doc: source, index: snapshot, block: target, edit, window, }
}

///|
/// Reflow a complete draft from the original snapshot. Returns a renderable
/// one-page document and layout candidates for the affected block, or all
/// blocks when text positioning is shared. Preview IDs are local to this
/// inspection. Use the original block and apply_rich_block_edits for saving.
pub fn PreparedRichBlock::preview(
  self : PreparedRichBlock,
  segments : ArrayView[PdfRichSegment],
  fonts~ : FontResolver,
) -> (@pdflite.PdfDocument, Array[TextBlockLayout]) raise PdfTextEditError {
  let index = self.index
  // Rewriting replaces stream fields and may patch a parent Form invocation.
  let streams = index.streams.map(s => { ..s, ops: s.ops.copy(), })
  let working = { ..index, streams, }
  let (edited, _) = apply_indexed_rich_edits(
    self.doc.copy(),
    [index.page],
    Map([(1, working)]),
    [({ ..self.edit, segments: segments.to_owned(), }, self.block)],
    fonts,
  )
  let pages = edited.pages_of_pagetree() catch { err => raise Pdf(err) }
  let window = self.window.map(w => (w.0, w.1, streams[0].ops.length()))
  (edited, page_text_layout(index_page(edited, pages[0], 1, window?)))
}
