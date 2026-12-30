///|
priv struct IndexedSpanRef {
  span : EditableTextSpan
  line_pos_in_block : Int32
  run_idx_in_line : Int32
}

///|
priv struct IndexedBlock {
  public_block : EditableTextBlock
  stream_idx : Int32
  line_indices : Array[Int32]
  span_refs : Array[IndexedSpanRef]
}

///|
fn char_is_non_space(ch : Char) -> Bool {
  ch != ' ' && ch != '\t' && ch != '\r' && ch != '\n'
}

///|
fn str_has_non_space(s : StringView) -> Bool {
  for ch in s {
    if char_is_non_space(ch) {
      return true
    }
  }
  false
}

///|
fn trimmed_line_bbox(line : IndexedLine) -> @geometry.PdfRectangle {
  let text = line.public_line.text
  let mut acc : @geometry.PdfRectangle? = None
  for atom in line.atoms {
    if atom.utf16_end <= text.length() &&
      str_has_non_space(text[atom.utf16_start:atom.utf16_end]) {
      acc = match acc {
        Some(prev) => Some(rect_union(prev, atom.bbox))
        None => Some(atom.bbox)
      }
    }
  }
  acc.unwrap_or(line.public_line.bbox)
}

///|
fn line_has_prose_run(line : IndexedLine) -> Bool {
  for run in line.runs {
    if !run.font_profile.is_monospace && str_has_non_space(run.text) {
      return true
    }
  }
  false
}

///|
fn dominant_prose_run(line : IndexedLine) -> IndexedRun {
  let mut best_idx = 0
  let mut best_chars = -1
  for i, run in line.runs {
    if !run.font_profile.is_monospace {
      let mut cnt = 0
      for ch in run.text {
        if char_is_non_space(ch) {
          cnt += 1
        }
      }
      if cnt > best_chars {
        best_chars = cnt
        best_idx = i
      }
    }
  }
  if best_chars > 0 {
    return line.runs[best_idx]
  }
  for i, run in line.runs {
    let mut cnt = 0
    for ch in run.text {
      if char_is_non_space(ch) {
        cnt += 1
      }
    }
    if cnt > best_chars {
      best_chars = cnt
      best_idx = i
    }
  }
  line.runs[best_idx]
}

///|
fn starts_with_list_marker(raw : String) -> Bool {
  let trimmed = raw.trim_start()
  if trimmed.is_empty() {
    return false
  }
  let chars : Array[Char] = [ for ch in trimmed => ch ]
  if chars.is_empty() {
    return false
  }
  let c0 = chars[0]
  let cp0 = c0.to_int()
  if c0 == '•' ||
    c0 == '·' ||
    c0 == '◦' ||
    c0 == '▪' ||
    c0 == '▸' ||
    (cp0 >= 0x2460 && cp0 <= 0x2473) {
    return true
  }
  if (c0 == '-' || c0 == '*') && chars.length() >= 2 && chars[1] == ' ' {
    return true
  }
  if c0 >= '0' && c0 <= '9' {
    let mut i = 1
    while i < chars.length() && i < 4 && chars[i] >= '0' && chars[i] <= '9' {
      i += 1
    }
    if i < chars.length() &&
      (chars[i] == '.' || chars[i] == ')' || chars[i] == '、') &&
      (
        i + 1 >= chars.length() ||
        chars[i + 1] == ' ' ||
        chars[i + 1].to_int() >= 0x2E80
      ) {
      return true
    }
  }
  if (c0 == '(' || c0 == '（') &&
    chars.length() >= 3 &&
    chars[1] >= '0' &&
    chars[1] <= '9' &&
    (chars[2] == ')' || chars[2] == '）') {
    return true
  }
  false
}

///|
fn is_ascii_wrap_space_neighbor(cp : Int32) -> Bool {
  (cp >= 0x30 && cp <= 0x39) ||
  (cp >= 0x41 && cp <= 0x5A) ||
  (cp >= 0x61 && cp <= 0x7A) ||
  (cp >= 0xC0 && cp <= 0x024F) ||
  cp == 0x2C ||
  cp == 0x2E ||
  cp == 0x3A ||
  cp == 0x3B ||
  cp == 0x29 ||
  cp == 0x5D
}

///|
fn needs_synthetic_wrap_space(prev_text : String, next_text : String) -> Bool {
  if prev_text.is_empty() || next_text.is_empty() {
    return false
  }
  let mut last_ch = ' '
  for ch in prev_text {
    last_ch = ch
  }
  let mut first_ch = ' '
  for ch in next_text {
    first_ch = ch
    break
  }
  if !char_is_non_space(last_ch) || !char_is_non_space(first_ch) {
    return false
  }
  if last_ch == '-' || last_ch == '/' {
    return false
  }
  let first_cp = first_ch.to_int()
  let first_is_latin = (first_cp >= 0x30 && first_cp <= 0x39) ||
    (first_cp >= 0x41 && first_cp <= 0x5A) ||
    (first_cp >= 0x61 && first_cp <= 0x7A) ||
    (first_cp >= 0xC0 && first_cp <= 0x024F) ||
    first_cp == 0x28 ||
    first_cp == 0x5B
  is_ascii_wrap_space_neighbor(last_ch.to_int()) && first_is_latin
}

///|
fn can_merge_into_paragraph_block(
  all_lines : ArrayView[IndexedLine],
  block_line_indices : ArrayView[Int32],
  next_line_idx : Int32,
) -> Bool {
  let first_idx = block_line_indices[0]
  let prev_idx = block_line_indices[block_line_indices.length() - 1]
  let first = all_lines[first_idx]
  let prev = all_lines[prev_idx]
  let next_line = all_lines[next_line_idx]
  if !(first.public_line.status is Editable) ||
    !(prev.public_line.status is Editable) ||
    !(next_line.public_line.status is Editable) {
    return false
  }
  if prev.stream_idx != next_line.stream_idx ||
    prev.public_line.in_form_xobject != next_line.public_line.in_form_xobject {
    return false
  }
  if prev.public_line.baseline_angle_rad.abs() > 0.01 ||
    next_line.public_line.baseline_angle_rad.abs() > 0.01 {
    return false
  }
  // Standalone monospace code blocks must keep one editable block per code line
  if !line_has_prose_run(first) {
    return false
  }
  let dom_first = dominant_prose_run(first)
  let dom_prev = dominant_prose_run(prev)
  let fs = dom_first.font_size_user
  if fs <= 0.0 {
    return false
  }
  if line_has_prose_run(next_line) {
    let dom_next = dominant_prose_run(next_line)
    let max_fs = dom_prev.font_size_user.max(dom_next.font_size_user)
    if (dom_prev.font_size_user - dom_next.font_size_user).abs() > max_fs * 0.08 {
      return false
    }
    let ap = dom_prev.font_profile
    let bp = dom_next.font_profile
    if ap.is_serif != bp.is_serif ||
      ap.is_italic != bp.is_italic ||
      (ap.font_weight() - bp.font_weight()).abs() > 100 ||
      dom_prev.fill_colour != dom_next.fill_colour {
      return false
    }
  } else {
    // Pure inline-code continuation line (e.g. a wrapped 0.8em code identifier
    // at the end of a prose sentence): only merge if smaller than prose size.
    let mono_next = dominant_prose_run(next_line)
    if mono_next.font_size_user > fs * 0.92 {
      return false
    }
  }
  if starts_with_list_marker(next_line.public_line.text) {
    return false
  }
  let dy = prev.public_line.baseline_origin.y -
    next_line.public_line.baseline_origin.y
  if dy < fs * 1.05 || dy > fs * 1.72 {
    return false
  }
  if block_line_indices.length() >= 2 {
    let l0 = all_lines[block_line_indices[0]].public_line.baseline_origin.y
    let l1 = all_lines[block_line_indices[1]].public_line.baseline_origin.y
    let established_dy = l0 - l1
    if (dy - established_dy).abs() > fs * 0.24 {
      return false
    }
  }
  let tb_first = trimmed_line_bbox(first)
  let tb_prev = trimmed_line_bbox(prev)
  let tb_next = trimmed_line_bbox(next_line)
  if block_line_indices.length() == 1 {
    if tb_first.min_x < tb_next.min_x - fs * 0.35 ||
      tb_first.min_x > tb_next.min_x + fs * 2.5 {
      return false
    }
  } else if (tb_prev.min_x - tb_next.min_x).abs() > fs * 0.45 {
    return false
  }
  let col_left = tb_first.min_x.min(tb_next.min_x)
  let prev_w = tb_prev.max_x - col_left
  let next_w = tb_next.max_x - tb_next.min_x
  if tb_next.min_x >= tb_prev.max_x - fs * 1.5 {
    return false
  }
  if prev_w < fs * 13.0 || prev_w < next_w * 0.68 {
    return false
  }
  // Ensure no other line sits vertically between `prev` and `next_line` inside
  // the same horizontal column X-range.
  let y_hi = prev.public_line.baseline_origin.y
  let y_lo = next_line.public_line.baseline_origin.y
  let col_right = tb_prev.max_x.max(tb_next.max_x)
  for other_idx, other in all_lines {
    if other_idx == prev_idx || other_idx == next_line_idx {
      continue
    }
    let oy = other.public_line.baseline_origin.y
    if oy < y_hi - 0.5 && oy > y_lo + 0.5 {
      let otb = trimmed_line_bbox(other)
      let overlap_x = otb.max_x.min(col_right) - otb.min_x.max(col_left)
      if overlap_x > fs * 0.5 {
        return false
      }
    }
  }
  true
}

///|
fn materialize_indexed_block(
  page_number : Int32,
  all_lines : ArrayView[IndexedLine],
  line_indices : Array[Int32],
) -> IndexedBlock {
  let first_line = all_lines[line_indices[0]]
  let is_multi = line_indices.length() >= 2
  let line_ids : Array[String] = [
    for idx in line_indices => all_lines[idx].public_line.line_id
  ]
  let mut bbox = first_line.public_line.bbox
  let mut trimmed = trimmed_line_bbox(first_line)
  let span_refs : Array[IndexedSpanRef] = []
  let text_buf = StringBuilder()
  let mut global_utf16 = 0
  for pos_in_block, l_idx in line_indices {
    let line = all_lines[l_idx]
    bbox = rect_union(bbox, line.public_line.bbox)
    trimmed = rect_union(trimmed, trimmed_line_bbox(line))
    let ltext = line.public_line.text
    if pos_in_block > 0 {
      let prev_line = all_lines[line_indices[pos_in_block - 1]]
      if needs_synthetic_wrap_space(prev_line.public_line.text, ltext) &&
        !span_refs.is_empty() {
        let last_i = span_refs.length() - 1
        let prev_ref = span_refs[last_i]
        let prev_sp = prev_ref.span
        span_refs[last_i] = {
          ..prev_ref,
          span: {
            ..prev_sp,
            text: "\{prev_sp.text} ",
            utf16_end: prev_sp.utf16_end + 1,
          },
        }
        text_buf.write_char(' ')
        global_utf16 += 1
      }
    }
    if line.atoms.is_empty() {
      if !ltext.is_empty() {
        let run = line.runs[0]
        let start_u = global_utf16
        let end_u = start_u + ltext.length()
        global_utf16 = end_u
        text_buf.write_string(ltext)
        let sp = EditableTextSpan::{
          span_index: span_refs.length(),
          line_index: pos_in_block,
          utf16_start: start_u,
          utf16_end: end_u,
          text: ltext,
          bbox: line.public_line.bbox,
          baseline_origin: line.public_line.baseline_origin,
          font_size_user: run.font_size_user,
          font_weight: if run.font_profile.is_bold {
            run.font_profile.font_weight().max(run.intrinsic_weight)
          } else if run.font_profile.font_weight() != 400 {
            run.font_profile.font_weight()
          } else {
            run.intrinsic_weight
          },
          font_profile: run.font_profile,
          fill_colour: run.fill_colour,
        }
        span_refs.push({
          span: sp,
          line_pos_in_block: pos_in_block,
          run_idx_in_line: 0,
        })
      }
      continue
    }
    let mut a_i = 0
    while a_i < line.atoms.length() {
      let r_idx = line.atoms[a_i].run_idx
      let run = line.runs[r_idx]
      let seg_sb = StringBuilder()
      let mut seg_box = line.atoms[a_i].bbox
      let first_atom = line.atoms[a_i]
      let base_origin = if first_atom.source is RealChar(..) ||
        first_atom.source is VirtualSpace(..) {
        run.baseline_origin
      } else {
        { x: first_atom.bbox.min_x, y: run.baseline_origin.y, }
      }
      while a_i < line.atoms.length() && line.atoms[a_i].run_idx == r_idx {
        let atom = line.atoms[a_i]
        seg_sb.write_view(ltext[atom.utf16_start:atom.utf16_end])
        seg_box = rect_union(seg_box, atom.bbox)
        a_i += 1
      }
      let seg_str = seg_sb.to_string()
      let start_u = global_utf16
      let end_u = start_u + seg_str.length()
      global_utf16 = end_u
      text_buf.write_string(seg_str)
      let sp = EditableTextSpan::{
        span_index: span_refs.length(),
        line_index: pos_in_block,
        utf16_start: start_u,
        utf16_end: end_u,
        text: seg_str,
        bbox: seg_box,
        baseline_origin: base_origin,
        font_size_user: run.font_size_user,
        font_weight: run.font_profile.font_weight(),
        font_profile: run.font_profile,
        fill_colour: run.fill_colour,
      }
      span_refs.push({
        span: sp,
        line_pos_in_block: pos_in_block,
        run_idx_in_line: r_idx,
      })
    }
  }
  let dom_fs = dominant_prose_run(first_line).font_size_user
  let (wrap_width_user, line_leading_user, first_line_indent_user) = if is_multi {
    let second_line = all_lines[line_indices[1]]
    let tb0 = trimmed_line_bbox(first_line)
    let tb1 = trimmed_line_bbox(second_line)
    let col_left = tb0.min_x.min(tb1.min_x)
    let indent = (tb0.min_x - col_left).max(0.0)
    let max_right = trimmed.max_x.max(bbox.max_x)
    let width = (max_right - col_left).max(dom_fs * 4.0)
    let leading = (first_line.public_line.baseline_origin.y -
    second_line.public_line.baseline_origin.y).max(dom_fs * 1.1)
    (width, leading, indent)
  } else {
    ((bbox.max_x - bbox.min_x).max(dom_fs), dom_fs * 1.4, 0.0)
  }
  let block_id = first_line.public_line.line_id
  let public_block = EditableTextBlock::{
    page: page_number,
    block_id,
    line_ids,
    bbox,
    trimmed_bbox: trimmed,
    baseline_origin: first_line.public_line.baseline_origin,
    baseline_angle_rad: first_line.public_line.baseline_angle_rad,
    text: text_buf.to_string(),
    spans: [
      for sr in span_refs => sr.span
    ],
    is_multiline_paragraph: is_multi,
    wrap_width_user,
    line_leading_user,
    first_line_indent_user,
    in_form_xobject: first_line.public_line.in_form_xobject,
    status: first_line.public_line.status,
  }
  { public_block, stream_idx: first_line.stream_idx, line_indices, span_refs, }
}

///|
fn build_page_blocks(index : PageIndex) -> Array[IndexedBlock] {
  let n = index.lines.length()
  if n == 0 {
    return []
  }
  let consumed : Array[Bool] = Array::make(n, false)
  let blocks : Array[IndexedBlock] = []
  for start_idx in 0..<n {
    if consumed[start_idx] {
      continue
    }
    consumed[start_idx] = true
    let group : Array[Int32] = [start_idx]
    let mut searching = true
    while searching {
      searching = false
      // Find the closest valid vertical continuation line below `group.last()`
      let mut best_cand : (Double, Int32)? = None
      let prev_y = index.lines[group[group.length() - 1]].public_line.baseline_origin.y
      for cand_idx in (start_idx + 1)..<n {
        if consumed[cand_idx] {
          continue
        }
        let dy = prev_y - index.lines[cand_idx].public_line.baseline_origin.y
        if dy <= 0.0 {
          continue
        }
        if can_merge_into_paragraph_block(index.lines, group, cand_idx) {
          match best_cand {
            Some((best_dy, _)) if best_dy <= dy => ()
            _ => best_cand = Some((dy, cand_idx))
          }
        }
      }
      if best_cand is Some((_, next_idx)) {
        consumed[next_idx] = true
        group.push(next_idx)
        searching = true
      }
    }
    blocks.push(
      materialize_indexed_block(index.page_number, index.lines, group),
    )
  }
  blocks
}

///|
/// Inspect a 1-based physical `page` of `doc` and return visual text blocks
/// (single-line headings/code lines and multi-line wrapped prose paragraphs)
/// complete with per-run rich spans and trimmed visual bounding boxes.
pub fn inspect_page_text_blocks(
  doc : @pdflite.PdfDocument,
  page : Int32,
) -> Array[EditableTextBlock] raise PdfTextEditError {
  let pages = doc.pages_of_pagetree() catch { err => raise Pdf(err) }
  let index = build_page_index(doc, pages, page)
  [
    for b in build_page_blocks(index) => b.public_block
  ]
}

///|
fn invert_transform_matrix(
  m : @geometry.TransformMatrix,
) -> @geometry.TransformMatrix {
  let det = m.a * m.d - m.b * m.c
  if det.abs() < 1.0e-12 {
    return @geometry.transform_identity_matrix
  }
  let inv_det = 1.0 / det
  {
    a: m.d * inv_det,
    b: -m.b * inv_det,
    c: -m.c * inv_det,
    d: m.a * inv_det,
    e: (m.c * m.f - m.d * m.e) * inv_det,
    f: (m.b * m.e - m.a * m.f) * inv_det,
  }
}

///|
priv struct PlannedRichGlyph {
  codepoint : Int32
  font_target : ReplacementFontTarget
  font_size_local : Double
  fill_colour : @colour.PdfContentColour?
  fill_cs_op : (@core.PdfName, Array[Double])?
  synthetic_bold_width : Double?
  extra_tc_local : Double
  bytes : Bytes
  advance_user : Double
  advance_local_in_anchor : Double
  is_newline : Bool
}

///|
fn is_cjk_closing_punct(cp : Int32) -> Bool {
  cp == 0x3001 || // 、
  cp == 0x3002 || // 。
  cp == 0xFF0C || // ，
  cp == 0xFF0E || // ．
  cp == 0xFF1A || // ：
  cp == 0xFF1B || // ；
  cp == 0xFF01 || // ！
  cp == 0xFF1F || // ？
  cp == 0xFF09 || // ）
  cp == 0x300B || // 》
  cp == 0x3009 || // 〉
  cp == 0x300D || // 」
  cp == 0x300F || // 』
  cp == 0x3011 || // 】
  cp == 0x201D || // ”
  cp == 0x2019 || // ’
  cp == 0x002C || // ,
  cp == 0x002E || // .
  cp == 0x003B || // ;
  cp == 0x003A || // :
  cp == 0x0029 || // )
  cp == 0x005D // ]
}

///|
fn is_cjk_breakable_cp(cp : Int32) -> Bool {
  (cp >= 0x2E80 && cp <= 0x9FFF) ||
  (cp >= 0xF900 && cp <= 0xFAFF) ||
  (cp >= 0xFE30 && cp <= 0xFE4F) ||
  (cp >= 0xFF00 && cp <= 0xFFEF) ||
  (cp >= 0x3000 && cp <= 0x303F) ||
  (cp >= 0x20000 && cp <= 0x2FA1F)
}

///|
fn wrap_rich_glyphs_into_rows(
  glyphs : ArrayView[PlannedRichGlyph],
  max_width_user : Double,
  first_line_indent_user : Double,
) -> Array[Array[PlannedRichGlyph]] {
  if glyphs.is_empty() {
    return [[]]
  }
  // Group glyphs into indivisible wrap units:
  // - Explicit `\n` forces a hard break.
  // - ASCII spaces form breakable whitespace units.
  // - Contiguous non-CJK non-space characters stay together as one word unit
  //   (so `theorem` or `And.intro` never breaks mid-identifier).
  // - Each CJK character is its own unit, with trailing closing punctuation
  //   attached to the preceding unit for kinsoku line-start prohibition.
  let units : Array[Array[PlannedRichGlyph]] = []
  let mut i = 0
  while i < glyphs.length() {
    let g = glyphs[i]
    if g.is_newline {
      units.push([g])
      i += 1
      continue
    }
    if g.codepoint == 0x20 || g.codepoint == 0x09 {
      units.push([g])
      i += 1
      continue
    }
    if is_cjk_breakable_cp(g.codepoint) {
      let u : Array[PlannedRichGlyph] = [g]
      i += 1
      while i < glyphs.length() &&
            !glyphs[i].is_newline &&
            is_cjk_closing_punct(glyphs[i].codepoint) {
        u.push(glyphs[i])
        i += 1
      }
      units.push(u)
      continue
    }
    // Contiguous non-CJK word/token unit
    let u : Array[PlannedRichGlyph] = [g]
    i += 1
    while i < glyphs.length() &&
          !glyphs[i].is_newline &&
          glyphs[i].codepoint != 0x20 &&
          glyphs[i].codepoint != 0x09 &&
          !is_cjk_breakable_cp(glyphs[i].codepoint) {
      u.push(glyphs[i])
      i += 1
    }
    while i < glyphs.length() &&
          !glyphs[i].is_newline &&
          is_cjk_closing_punct(glyphs[i].codepoint) {
      u.push(glyphs[i])
      i += 1
    }
    units.push(u)
  }
  let rows : Array[Array[PlannedRichGlyph]] = []
  let mut cur_row : Array[PlannedRichGlyph] = []
  let mut cur_w = first_line_indent_user.max(0.0)
  let limit = max_width_user.max(12.0)
  for unit in units {
    if unit.length() == 1 && unit[0].is_newline {
      rows.push(cur_row)
      cur_row = []
      cur_w = 0.0
      continue
    }
    let is_space_unit = unit.length() == 1 &&
      (unit[0].codepoint == 0x20 || unit[0].codepoint == 0x09)
    if is_space_unit && cur_row.is_empty() {
      // Trim leading wrap whitespace at the start of wrapped continuation lines
      if !rows.is_empty() {
        continue
      }
    }
    let mut unit_w = 0.0
    for ug in unit {
      unit_w += ug.advance_user
    }
    // Allow a tiny 2% tolerance so unchanged original paragraphs re-wrap at
    // their exact original line breaks without jitter.
    if !cur_row.is_empty() && !is_space_unit && cur_w + unit_w > limit * 1.02 {
      // Trim trailing space at the end of the wrapped row before breaking
      while !cur_row.is_empty() &&
            (
              cur_row[cur_row.length() - 1].codepoint == 0x20 ||
              cur_row[cur_row.length() - 1].codepoint == 0x09
            ) {
        ignore(cur_row.pop())
      }
      rows.push(cur_row)
      cur_row = []
      cur_w = 0.0
    }
    for ug in unit {
      cur_row.push(ug)
    }
    cur_w += unit_w
  }
  rows.push(cur_row)
  rows
}

///|
/// Surgically apply one or more rich multi-span / multi-line paragraph block
/// edits to `doc`, preserving per-span font size, weight, monospace/prose
/// family, and fill colour while automatically reflowing multi-line prose
/// paragraphs within `wrap_width_user`.
pub fn apply_rich_block_edits(
  doc : @pdflite.PdfDocument,
  edits : ArrayView[PdfRichBlockEdit],
  fonts~ : FontResolver,
) -> (@pdflite.PdfDocument, Array[AppliedTextEdit]) raise PdfTextEditError {
  if edits.is_empty() {
    return (doc, [])
  }
  let pages = doc.pages_of_pagetree() catch { err => raise Pdf(err) }
  let page_indices : Map[Int32, PageIndex] = Map([])
  for edit in edits {
    if !page_indices.contains(edit.page) {
      page_indices[edit.page] = build_page_index(doc, pages, edit.page)
    }
  }
  let resolved : Array[(PdfRichBlockEdit, IndexedBlock)] = []
  for edit in edits {
    if edit.line_ids.is_empty() {
      raise TargetNotFound(page=edit.page, expected="")
    }
    let p_index = page_indices[edit.page]
    let resolved_line_indices : Array[Int32] = []
    for pos, lid in edit.line_ids {
      let mut found : Int32? = None
      for i, l in p_index.lines {
        if l.public_line.line_id == lid {
          found = Some(i)
          break
        }
      }
      let exp = if pos < edit.expected_line_texts.length() {
        edit.expected_line_texts[pos]
      } else {
        ""
      }
      guard found is Some(l_idx) else {
        raise TargetNotFound(page=edit.page, expected=exp)
      }
      let line = p_index.lines[l_idx]
      if pos < edit.expected_line_texts.length() &&
        line.public_line.text != edit.expected_line_texts[pos] {
        raise TextMismatch(expected=exp, actual=line.public_line.text)
      }
      if !(line.public_line.status is Editable) {
        raise NotEditable(line.public_line.status)
      }
      resolved_line_indices.push(l_idx)
    }
    let block = materialize_indexed_block(
      edit.page,
      p_index.lines,
      resolved_line_indices,
    )
    resolved.push((edit, block))
  }
  apply_indexed_rich_edits(doc, pages, page_indices, resolved, fonts)
}

///|
fn apply_indexed_rich_edits(
  doc : @pdflite.PdfDocument,
  pages : Array[@page.PdfPage],
  page_indices : Map[Int32, PageIndex],
  resolved : ArrayView[(PdfRichBlockEdit, IndexedBlock)],
  fonts : FontResolver,
) -> (@pdflite.PdfDocument, Array[AppliedTextEdit]) raise PdfTextEditError {
  // In a batch of unwrapped single lines with matching spans, rewrite only
  // the changed slices and leave other spans byte-for-byte intact.
  let mut all_surgical_single_line = true
  let surgical_edits : Array[PdfTextEdit] = []
  let noop_reports : Array[(Int32, AppliedTextEdit)] = []
  for order, pair in resolved {
    let (edit, block) = pair
    if block.line_indices.length() == 1 && edit.wrap_width_user is None {
      let orig_spans = block.public_block.spans
      if edit.segments.length() == orig_spans.length() {
        let mut exact_mapping = true
        for k, seg in edit.segments {
          if seg.span_index != Some(k) || seg.text.contains("\n") {
            exact_mapping = false
            break
          }
        }
        if exact_mapping {
          let mut any_changed = false
          for k, seg in edit.segments {
            let osp = orig_spans[k]
            if seg.text != osp.text {
              any_changed = true
              surgical_edits.push({
                page: edit.page,
                target: ByLineId(
                  line_id=edit.line_ids[0],
                  char_range=Some((osp.utf16_start, osp.utf16_end)),
                ),
                expected_text: osp.text,
                replacement_text: seg.text,
                style_override: None,
                shift_trailing_in_line: true,
              })
            }
          }
          if !any_changed {
            noop_reports.push(
              (
                order,
                {
                  page: edit.page,
                  line_id: edit.line_ids[0],
                  old_bbox: block.public_block.bbox,
                  new_bbox: block.public_block.bbox,
                  reused_original_glyphs: orig_spans.fold(init=0, (acc, s) => {
                    acc + s.text.length()
                  }),
                  fallback_glyphs: 0,
                  embedded_fallback_fonts: [],
                },
              ),
            )
          }
          continue
        }
      }
    }
    all_surgical_single_line = false
  }
  if all_surgical_single_line {
    if surgical_edits.is_empty() {
      return (doc, [ for p in noop_reports => p.1 ])
    }
    return apply_indexed_text_edits(
      doc, pages, page_indices, surgical_edits, fonts,
    )
  }

  // General multi-span / multi-line reflow rewrite engine
  let orig_encoders : Map[String, @pdflite.PdfVerifiedFontEncoder] = Map([])
  let get_orig_encoder = (
    page_num : Int32,
    stream_idx : Int32,
    font_res_name : @core.PdfName,
    font_obj : @syntax.PdfObject,
  ) => {
    let key = "\{page_num}:\{stream_idx}:\{name_of_pdf_name(font_res_name)}"
    match orig_encoders.get(key) {
      Some(enc) => enc
      None => {
        let built = doc.verified_font_encoder(font_obj) catch {
          err => raise Pdf(err)
        }
        orig_encoders[key] = built
        built
      }
    }
  }
  let fallback_buckets : Map[String, FallbackBucket] = Map([])
  let register_fb = (
    fb_data : FallbackFontData,
    cp : Int32,
    used_fb_names : Array[String],
  ) => {
    let fb_key = fallback_bucket_key(fb_data)
    let bucket = fallback_buckets.get_or_init(fb_key, () => {
      data: fb_data,
      codepoints: [],
      seen: Map([]),
    })
    if !bucket.seen.contains(cp) {
      bucket.seen[cp] = true
      bucket.codepoints.push(cp)
    }
    if !used_fb_names.contains(fb_data.basefont_name) {
      used_fb_names.push(fb_data.basefont_name)
    }
    fb_key
  }

  // First pass: resolve blocks, check disjoint lines, plan glyphs & collect fallbacks
  let claimed_lines : Map[String, Bool] = Map([])
  let planned_blocks : Array[
    (
      Int32,
      PdfRichBlockEdit,
      IndexedBlock,
      Array[(Int32, IndexedRun, PlannedChar, Bool)], // is_newline
      Int32, // reused
      Int32, // fallback
      Array[String], // used_fb_names
    ),
  ] = []
  for order, pair in resolved {
    let (edit, iblock) = pair
    let p_index = page_indices[edit.page]
    for i, lid in edit.line_ids {
      let lkey = "\{edit.page}:\{lid}"
      if claimed_lines.contains(lkey) {
        raise OverlappingEditsOnLine(page=edit.page, line_id=lid)
      }
      claimed_lines[lkey] = true
      if p_index.lines[iblock.line_indices[i]].stream_idx != iblock.stream_idx {
        raise NotEditable(ReadOnlyVerticalOrDegenerateMatrix)
      }
    }
    let first_line = p_index.lines[iblock.line_indices[0]]
    let default_run = dominant_prose_run(first_line)
    let all_block_runs : Array[IndexedRun] = []
    for l_idx in iblock.line_indices {
      for r in p_index.lines[l_idx].runs {
        all_block_runs.push(r)
      }
    }
    let raw_planned : Array[(Int32, IndexedRun, PlannedChar, Bool)] = []
    let mut reused_count = 0
    let mut fallback_count = 0
    let used_fb_names : Array[String] = []

    for seg in edit.segments {
      let style_run = match seg.span_index {
        Some(si) if si >= 0 && si < iblock.span_refs.length() => {
          let sr = iblock.span_refs[si]
          let src_line = p_index.lines[iblock.line_indices[sr.line_pos_in_block]]
          src_line.runs[sr.run_idx_in_line]
        }
        _ => default_run
      }
      // Build compatible font pool for `style_run`
      let compat_fonts : Array[
        (
          @core.PdfName,
          PdfFontStyleProfile,
          @pdflite.PdfVerifiedFontEncoder,
          Int32,
        ),
      ] = []
      let seen_res : Map[String, Bool] = Map([])
      let push_compat = (r : IndexedRun) => {
        if !is_compatible_companion_run(style_run, r) {
          return
        }
        let rkey = name_of_pdf_name(r.font_res_name)
        if !seen_res.contains(rkey) {
          seen_res[rkey] = true
          let enc = get_orig_encoder(
            edit.page,
            iblock.stream_idx,
            r.font_res_name,
            r.font_obj,
          )
          compat_fonts.push(
            (r.font_res_name, r.font_profile, enc, r.intrinsic_weight),
          )
        }
      }
      push_compat(style_run)
      for r in all_block_runs {
        push_compat(r)
      }
      let mut non_cjk_compat : PdfFontStyleProfile? = None
      for entry in compat_fonts {
        if !entry.1.is_cjk {
          non_cjk_compat = Some(entry.1)
          break
        }
      }
      let word_fb_profile = match non_cjk_compat {
        Some(p) => p
        None => latin_companion_profile_for_cjk(style_run.font_profile)
      }
      let tokens = tokenize_replacement_text(seg.text)
      for token in tokens {
        match token {
          WordToken(cps) => {
            let mut chosen_orig : (
              @core.PdfName,
              @pdflite.PdfVerifiedFontEncoder,
              Int32,
            )? = None
            if style_run.font_profile.is_cjk {
              for entry in compat_fonts {
                if !entry.1.is_cjk &&
                  cps.iter().all(cp => entry.2.encode_bytes(cp) is Some(_)) {
                  chosen_orig = Some((entry.0, entry.2, entry.3))
                  break
                }
              }
            }
            if chosen_orig is None {
              for entry in compat_fonts {
                if cps.iter().all(cp => entry.2.encode_bytes(cp) is Some(_)) {
                  chosen_orig = Some((entry.0, entry.2, entry.3))
                  break
                }
              }
            }
            match chosen_orig {
              Some((f_name, enc, intrinsic_weight)) =>
                for cp in cps {
                  let (raw_b, width_em) = enc.encode_bytes(cp).unwrap()
                  raw_planned.push(
                    (
                      cp,
                      style_run,
                      OriginalChar(
                        font_res_name=f_name,
                        bytes=raw_b,
                        width_em~,
                        intrinsic_weight~,
                      ),
                      false,
                    ),
                  )
                  reused_count += 1
                }
              None => {
                let primary_fb = fonts.resolve(word_fb_profile, cps[0])
                match primary_fb {
                  Some(fb_data) if cps
                    .iter()
                    .all(cp => {
                      @pdflite.pdf_sfnt_has_glyph(
                        fb_data.bytes,
                        cp,
                        face_index=fb_data.face_index,
                      )
                    }) =>
                    for cp in cps {
                      let fb_key = register_fb(fb_data, cp, used_fb_names)
                      raw_planned.push(
                        (
                          cp,
                          style_run,
                          FallbackChar(
                            fb_key~,
                            fb_name=fb_data.basefont_name,
                            codepoint=cp,
                          ),
                          false,
                        ),
                      )
                      fallback_count += 1
                    }
                  _ =>
                    for cp in cps {
                      match fonts.resolve(word_fb_profile, cp) {
                        Some(fb_data) => {
                          let fb_key = register_fb(fb_data, cp, used_fb_names)
                          raw_planned.push(
                            (
                              cp,
                              style_run,
                              FallbackChar(
                                fb_key~,
                                fb_name=fb_data.basefont_name,
                                codepoint=cp,
                              ),
                              false,
                            ),
                          )
                          fallback_count += 1
                        }
                        None =>
                          raise FallbackGlyphMissing(
                            codepoint=cp,
                            basefont=word_fb_profile.basefont,
                          )
                      }
                    }
                }
              }
            }
          }
          SingleToken(cp) => {
            if cp == 0x0D {
              continue
            }
            if cp == 0x0A {
              raw_planned.push(
                (
                  cp,
                  style_run,
                  OriginalChar(
                    font_res_name=style_run.font_res_name,
                    bytes=b"",
                    width_em=0.0,
                    intrinsic_weight=style_run.intrinsic_weight,
                  ),
                  true,
                ),
              )
              continue
            }
            let mut encoded_orig : PlannedChar? = None
            for entry in compat_fonts {
              if entry.2.encode_bytes(cp) is Some((raw_b, width_em)) {
                encoded_orig = Some(
                  OriginalChar(
                    font_res_name=entry.0,
                    bytes=raw_b,
                    width_em~,
                    intrinsic_weight=entry.3,
                  ),
                )
                break
              }
            }
            match encoded_orig {
              Some(pch) => {
                raw_planned.push((cp, style_run, pch, false))
                reused_count += 1
              }
              None =>
                match fonts.resolve(style_run.font_profile, cp) {
                  Some(fb_data) => {
                    let fb_key = register_fb(fb_data, cp, used_fb_names)
                    raw_planned.push(
                      (
                        cp,
                        style_run,
                        FallbackChar(
                          fb_key~,
                          fb_name=fb_data.basefont_name,
                          codepoint=cp,
                        ),
                        false,
                      ),
                    )
                    fallback_count += 1
                  }
                  None =>
                    raise FallbackGlyphMissing(
                      codepoint=cp,
                      basefont=style_run.font_profile.basefont,
                    )
                }
            }
          }
        }
      }
    }
    planned_blocks.push(
      (
        order, edit, iblock, raw_planned, reused_count, fallback_count, used_fb_names,
      ),
    )
  }

  // Embed each distinct fallback font subset once into `doc`
  let embedded_fallbacks : Map[
    String,
    (Int32, @pdflite.PdfVerifiedFontEncoder, String, Int32),
  ] = Map([])
  for fb_key, bucket in fallback_buckets {
    let (font_obj_num, fb_encoder) = doc.embed_cid_font_subset(
      bucket.data.bytes,
      face_index=bucket.data.face_index,
      basefont_name=bucket.data.basefont_name,
      bucket.codepoints,
    ) catch {
      err => raise Pdf(err)
    }
    embedded_fallbacks[fb_key] = (
      font_obj_num,
      fb_encoder,
      bucket.data.basefont_name,
      fallback_effective_weight(bucket.data),
    )
  }

  // Materialize custom RichBlockOps, wrap paragraphs, and consume old block atoms
  let prepared_by_page_stream : Map[String, Array[PreparedEdit]] = Map([])
  let consumed_by_page_stream : Map[String, Map[String, Int32]] = Map([])
  let post_adj_by_page_stream : Map[String, Map[String, (AtomPos, Double)]] = Map([],
  )
  let reports_with_order : Array[(Int32, AppliedTextEdit)] = []

  for item in planned_blocks {
    let (
      order,
      edit,
      iblock,
      raw_planned,
      reused_count,
      fallback_count,
      used_fb_names,
    ) = item
    let p_index = page_indices[edit.page]
    let first_line = p_index.lines[iblock.line_indices[0]]
    let anchor_run = first_line.runs[0]
    let ps_key = "\{edit.page}:\{iblock.stream_idx}"
    let consumed_map = consumed_by_page_stream.get_or_init(ps_key, () => Map([]))
    let post_map = post_adj_by_page_stream.get_or_init(ps_key, () => Map([]))

    // Locate anchor AtomPos (first physical atom in `first_line`) and consume all
    // physical atoms across every line of `iblock`
    let mut anchor_pos_opt : AtomPos? = None
    let mut old_local_advance_chain0 = 0.0
    let block_run_orders : Map[Int32, Bool] = Map([])
    for l_idx in iblock.line_indices {
      let line = p_index.lines[l_idx]
      for r in line.runs {
        block_run_orders[r.run_order] = true
      }
      for atom in line.atoms {
        if atom_pos_opt(atom) is Some(pos) {
          if anchor_pos_opt is None {
            anchor_pos_opt = Some(pos)
          }
          consumed_map[pos.key()] = pos.op_index
          let r = line.runs[atom.run_idx]
          if r.flow_chain_id == anchor_run.flow_chain_id {
            old_local_advance_chain0 += atom.advance_local_x
          }
        }
      }
    }
    guard anchor_pos_opt is Some(anchor_pos) else {
      reports_with_order.push(
        (
          order,
          {
            page: edit.page,
            line_id: iblock.public_block.block_id,
            old_bbox: iblock.public_block.bbox,
            new_bbox: iblock.public_block.bbox,
            reused_original_glyphs: 0,
            fallback_glyphs: 0,
            embedded_fallback_fonts: [],
          },
        ),
      )
      continue
    }

    // Encode PlannedRichGlyph stream
    let rich_glyphs : Array[PlannedRichGlyph] = Array(
      capacity=raw_planned.length(),
    )
    for entry in raw_planned {
      let (cp, style_run, pch, is_nl) = entry
      if is_nl {
        rich_glyphs.push({
          codepoint: cp,
          font_target: OrigFont(style_run.font_res_name),
          font_size_local: style_run.font_size_user / anchor_run.user_scale,
          fill_colour: style_run.fill_colour,
          fill_cs_op: style_run.fill_cs_op,
          synthetic_bold_width: None,
          extra_tc_local: 0.0,
          bytes: b"",
          advance_user: 0.0,
          advance_local_in_anchor: 0.0,
          is_newline: true,
        })
        continue
      }
      let fs_local = style_run.font_size_user / anchor_run.user_scale
      match pch {
        OriginalChar(font_res_name~, bytes~, width_em~, intrinsic_weight~) => {
          let ws_local = if bytes.length() == 1 && bytes[0] == b' ' {
            anchor_run.word_spacing
          } else {
            0.0
          }
          let (synth_bold, extra_tc) = synthetic_bold_stroke_and_tracking(
            style_run,
            anchor_run,
            intrinsic_weight,
            true,
            style_run.font_size_user,
            anchor_run.ctm,
          )
          let adv_local = (
              width_em * fs_local +
              anchor_run.character_spacing +
              extra_tc +
              ws_local
            ) *
            anchor_run.horizontal_scaling
          rich_glyphs.push({
            codepoint: cp,
            font_target: OrigFont(font_res_name),
            font_size_local: fs_local,
            fill_colour: style_run.fill_colour,
            fill_cs_op: style_run.fill_cs_op,
            synthetic_bold_width: synth_bold,
            extra_tc_local: extra_tc,
            bytes,
            advance_user: adv_local * anchor_run.user_scale,
            advance_local_in_anchor: adv_local,
            is_newline: false,
          })
        }
        FallbackChar(fb_key~, fb_name~, codepoint~) => {
          guard embedded_fallbacks.get(fb_key)
            is Some((_, fb_enc, _, fb_weight)) &&
            fb_enc.encode_bytes(codepoint) is Some((bytes, width_em)) else {
            raise FallbackGlyphMissing(codepoint~, basefont=fb_name)
          }
          let (synth_bold, extra_tc) = synthetic_bold_stroke_and_tracking(
            style_run,
            anchor_run,
            fb_weight,
            false,
            style_run.font_size_user,
            anchor_run.ctm,
          )
          let adv_local = (
              width_em * fs_local + anchor_run.character_spacing + extra_tc
            ) *
            anchor_run.horizontal_scaling
          rich_glyphs.push({
            codepoint: cp,
            font_target: FallbackFont(fb_key),
            font_size_local: fs_local,
            fill_colour: style_run.fill_colour,
            fill_cs_op: style_run.fill_cs_op,
            synthetic_bold_width: synth_bold,
            extra_tc_local: extra_tc,
            bytes,
            advance_user: adv_local * anchor_run.user_scale,
            advance_local_in_anchor: adv_local,
            is_newline: false,
          })
        }
      }
    }

    let use_multiline_tm = iblock.line_indices.length() >= 2 ||
      edit.wrap_width_user is Some(_) ||
      rich_glyphs.iter().any(g => g.is_newline)
    let rows = match edit.wrap_width_user {
      Some(w) if w > 0.0 =>
        wrap_rich_glyphs_into_rows(
          rich_glyphs,
          w,
          iblock.public_block.first_line_indent_user,
        )
      _ =>
        if rich_glyphs.iter().any(g => g.is_newline) {
          wrap_rich_glyphs_into_rows(rich_glyphs, 1.0e9, 0.0)
        } else {
          [rich_glyphs]
        }
    }

    let custom_ops : Array[RichBlockOp] = []
    let mut active_font : ReplacementFontTarget = OrigFont(
      anchor_run.font_res_name,
    )
    let mut active_size = anchor_run.font_size_local
    let mut active_tc = anchor_run.character_spacing
    let mut active_colour = anchor_run.fill_colour
    let mut touched_colour = false
    let mut active_tr = anchor_run.rendering_mode
    let mut active_w = anchor_run.line_width
    let mut active_j = anchor_run.line_join
    let mut active_stroke_col = anchor_run.stroke_colour
    let mut active_stroke_cs = anchor_run.stroke_cs_op
    let mut touched_stroke_colour = false
    let normal_tr = if anchor_run.rendering_mode == 2 ||
      anchor_run.rendering_mode == 6 {
      0
    } else {
      anchor_run.rendering_mode
    }
    let bold_tr = if anchor_run.rendering_mode == 6 { 6 } else { 2 }
    let same_ft = (a : ReplacementFontTarget, b : ReplacementFontTarget) => {
      match (a, b) {
        (OrigFont(x), OrigFont(y)) => x == y
        (FallbackFont(x), FallbackFont(y)) => x == y
        _ => false
      }
    }
    let emit_row_glyphs = (row : ArrayView[PlannedRichGlyph]) => {
      let mut idx = 0
      while idx < row.length() {
        let g0 = row[idx]
        if g0.fill_colour != active_colour {
          if g0.fill_colour is Some(col) {
            custom_ops.push(BlockSetColour(col))
            touched_colour = true
          }
          active_colour = g0.fill_colour
        }
        if !same_ft(g0.font_target, active_font) ||
          (g0.font_size_local - active_size).abs() > 0.000001 {
          custom_ops.push(BlockSetFont(g0.font_target, g0.font_size_local))
          active_font = g0.font_target
          active_size = g0.font_size_local
        }
        let target_tc = anchor_run.character_spacing + g0.extra_tc_local
        if (target_tc - active_tc).abs() > 0.0001 {
          custom_ops.push(BlockSetCharSpacing(target_tc))
          active_tc = target_tc
        }
        let target_synth = g0.synthetic_bold_width
        match target_synth {
          Some(w) => {
            let desired_cs = if touched_colour { None } else { g0.fill_cs_op }
            if active_stroke_cs != desired_cs ||
              active_stroke_col != g0.fill_colour {
              match desired_cs {
                Some((cs_name, comps)) =>
                  custom_ops.push(BlockSetStrokeColourSpace(cs_name, comps))
                None =>
                  custom_ops.push(
                    BlockSetStrokeColour(
                      g0.fill_colour.unwrap_or(@colour.pdf_content_black),
                    ),
                  )
              }
              active_stroke_cs = desired_cs
              active_stroke_col = g0.fill_colour
              touched_stroke_colour = true
            }
            if (w - active_w).abs() > 0.0001 {
              custom_ops.push(BlockSetLineWidth(w))
              active_w = w
            }
            if active_j != 1 {
              custom_ops.push(BlockSetLineJoin(1))
              active_j = 1
            }
            if active_tr != bold_tr {
              custom_ops.push(BlockSetRenderingMode(bold_tr))
              active_tr = bold_tr
            }
          }
          None =>
            if active_tr != normal_tr {
              custom_ops.push(BlockSetRenderingMode(normal_tr))
              active_tr = normal_tr
            }
        }
        let chunks : Array[Bytes] = [g0.bytes]
        idx += 1
        while idx < row.length() &&
              row[idx].fill_colour == active_colour &&
              same_ft(row[idx].font_target, active_font) &&
              (row[idx].font_size_local - active_size).abs() <= 0.000001 &&
              same_synthetic_bold_width(
                row[idx].synthetic_bold_width,
                target_synth,
              ) &&
              (row[idx].extra_tc_local - g0.extra_tc_local).abs() <= 0.0001 {
          chunks.push(row[idx].bytes)
          idx += 1
        }
        let joined = concat_byte_chunks(chunks)
        if joined.length() > 0 {
          custom_ops.push(BlockShowBytes(joined))
        }
      }
    }

    let mut max_row_width_u = 0.0
    if use_multiline_tm {
      let inv_ctm = invert_transform_matrix(anchor_run.ctm)
      let base_combined = @geometry.transform_matrix_compose(
        anchor_run.ctm,
        anchor_run.start_tm,
      )
      let angle = iblock.public_block.baseline_angle_rad
      let cos_a = @math.cos(angle)
      let sin_a = @math.sin(angle)
      let leading_u = edit.line_leading_user.unwrap_or(
        iblock.public_block.line_leading_user,
      )
      let row0_origin = iblock.public_block.baseline_origin
      let cont_origin_x = if iblock.line_indices.length() >= 2 {
        p_index.lines[iblock.line_indices[1]].public_line.baseline_origin.x
      } else {
        row0_origin.x - iblock.public_block.first_line_indent_user * cos_a
      }
      for row_idx, row in rows {
        let mut row_w = 0.0
        for g in row {
          row_w += g.advance_user
        }
        if row_w > max_row_width_u {
          max_row_width_u = row_w
        }
        if row.is_empty() {
          continue
        }
        let start_x = if row_idx == 0 { row0_origin.x } else { cont_origin_x }
        let row_x = start_x + row_idx.to_double() * leading_u * sin_a
        let row_y = row0_origin.y - row_idx.to_double() * leading_u * cos_a
        let desired_combined = { ..base_combined, e: row_x, f: row_y, }
        let row_tm = @geometry.transform_matrix_compose(
          inv_ctm, desired_combined,
        )
        custom_ops.push(BlockSetTm(row_tm))
        emit_row_glyphs(row)
      }
      // Restore stream `text_line_matrix` to `anchor_run.start_tlm` so any
      // downstream relative `Td` operators land at their exact original coords.
      custom_ops.push(BlockSetTm(anchor_run.start_tlm))
    } else {
      let mut new_local_adv = 0.0
      for g in rows[0] {
        max_row_width_u += g.advance_user
        new_local_adv += g.advance_local_in_anchor
      }
      emit_row_glyphs(rows[0])
      // Preserve downstream unmerged table columns sharing `anchor_run.flow_chain_id`
      let mut last_chain_pos : AtomPos? = None
      let mut max_order = anchor_run.run_order
      for atom in first_line.atoms {
        if atom_pos_opt(atom) is Some(p) {
          let r = first_line.runs[atom.run_idx]
          if r.flow_chain_id == anchor_run.flow_chain_id {
            last_chain_pos = Some(p)
            if r.run_order > max_order {
              max_order = r.run_order
            }
          }
        }
      }
      let has_ext = p_index.all_runs
        .iter()
        .any(other => {
          other.stream_idx == iblock.stream_idx &&
          other.flow_chain_id == anchor_run.flow_chain_id &&
          !block_run_orders.contains(other.run_order) &&
          other.run_order > max_order
        })
      if has_ext && last_chain_pos is Some(c_pos) {
        let net_dx = new_local_adv - old_local_advance_chain0
        if net_dx.abs() > 0.000001 {
          let comp_tj = net_dx *
            1000.0 /
            (anchor_run.horizontal_scaling * anchor_run.font_size_local)
          let pkey = c_pos.key()
          let prev_post = post_map.get(pkey).map(p => p.1).unwrap_or(0.0)
          post_map[pkey] = (c_pos, prev_post + comp_tj)
        }
      }
    }

    // Restore synthetic bold rendering/stroke state, original font, and fill colour state
    if active_tr != anchor_run.rendering_mode {
      custom_ops.push(BlockSetRenderingMode(anchor_run.rendering_mode))
    }
    if (active_tc - anchor_run.character_spacing).abs() > 0.0001 {
      custom_ops.push(BlockSetCharSpacing(anchor_run.character_spacing))
    }
    if active_j != anchor_run.line_join {
      custom_ops.push(BlockSetLineJoin(anchor_run.line_join))
    }
    if (active_w - anchor_run.line_width).abs() > 0.0001 {
      custom_ops.push(BlockSetLineWidth(anchor_run.line_width))
    }
    if touched_stroke_colour {
      match anchor_run.stroke_cs_op {
        Some((cs_name, comps)) =>
          custom_ops.push(BlockSetStrokeColourSpace(cs_name, comps))
        None =>
          custom_ops.push(
            BlockSetStrokeColour(
              anchor_run.stroke_colour.unwrap_or(@colour.pdf_content_black),
            ),
          )
      }
    }
    if !same_ft(active_font, OrigFont(anchor_run.font_res_name)) ||
      (active_size - anchor_run.font_size_local).abs() > 0.000001 {
      custom_ops.push(
        BlockSetFont(
          OrigFont(anchor_run.font_res_name),
          anchor_run.font_size_local,
        ),
      )
    }
    if touched_colour {
      match anchor_run.fill_cs_op {
        Some((cs_name, comps)) =>
          custom_ops.push(BlockRestoreColourSpace(cs_name, comps))
        None =>
          if anchor_run.fill_colour is Some(orig_col) {
            custom_ops.push(BlockSetColour(orig_col))
          }
      }
    }

    let leading_u = edit.line_leading_user.unwrap_or(
      iblock.public_block.line_leading_user,
    )
    let extra_rows = (rows.length() - 1).max(0).to_double()
    let old_box = iblock.public_block.bbox
    let single_h = (first_line.public_line.bbox.max_y -
    first_line.public_line.bbox.min_y).max(anchor_run.font_size_user)
    let new_bbox = @geometry.PdfRectangle::{
      min_x: old_box.min_x,
      min_y: old_box.max_y - single_h - extra_rows * leading_u,
      max_x: old_box.min_x + max_row_width_u,
      max_y: old_box.max_y,
    }
    reports_with_order.push(
      (
        order,
        {
          page: edit.page,
          line_id: iblock.public_block.block_id,
          old_bbox: old_box,
          new_bbox,
          reused_original_glyphs: reused_count,
          fallback_glyphs: fallback_count,
          embedded_fallback_fonts: used_fb_names,
        },
      ),
    )
    let list = prepared_by_page_stream.get_or_init(ps_key, () => [])
    list.push({
      anchor_pos,
      insert_after: false,
      orig_font_name: anchor_run.font_res_name,
      orig_font_size: anchor_run.font_size_local,
      effective_font_size: anchor_run.font_size_local,
      orig_character_spacing: anchor_run.character_spacing,
      orig_fill_colour: anchor_run.fill_colour,
      orig_fill_cs_op: anchor_run.fill_cs_op,
      override_fill_colour: None,
      orig_rendering_mode: anchor_run.rendering_mode,
      orig_line_width: anchor_run.line_width,
      orig_line_join: anchor_run.line_join,
      orig_stroke_colour: anchor_run.stroke_colour,
      orig_stroke_cs_op: anchor_run.stroke_cs_op,
      runs: [],
      immediate_compensate_tj: 0.0,
      custom_ops: Some(custom_ops),
    })
  }

  for page_num, p_index in page_indices {
    let dirty_streams : Map[Int32, Bool] = Map([])
    for stream_idx in 0..<p_index.streams.length() {
      let ps_key = "\{page_num}:\{stream_idx}"
      guard prepared_by_page_stream.get(ps_key) is Some(stream_edits) &&
        !stream_edits.is_empty() else {
        continue
      }
      let consumed_map = consumed_by_page_stream.get(ps_key).unwrap_or(Map([]))
      let post_map = post_adj_by_page_stream.get(ps_key).unwrap_or(Map([]))
      rewrite_single_stream(
        doc,
        stream_idx,
        p_index.streams[stream_idx],
        p_index.all_runs,
        stream_edits,
        consumed_map,
        Map([]),
        post_map,
        embedded_fallbacks,
      ) catch {
        err => raise Pdf(err)
      }
      dirty_streams[stream_idx] = true
    }
    if !dirty_streams.is_empty() {
      let updated_page = commit_dirty_page_streams(doc, p_index, dirty_streams) catch {
        err => raise Pdf(err)
      }
      pages[page_num - 1] = updated_page
    }
  }
  let final_doc = doc.change_pages(pages) catch { err => raise Pdf(err) }
  reports_with_order.sort_by((a, b) => a.0.compare(b.0))
  (final_doc, [ for pair in reports_with_order => pair.1 ])
}
