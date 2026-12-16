///|
priv struct AtomPos {
  op_index : Int32
  tj_elem_index : Int32
  start_byte : Int32
}

///|
fn AtomPos::compare(self : AtomPos, other : AtomPos) -> Int32 {
  let c1 = self.op_index.compare(other.op_index)
  if c1 != 0 {
    return c1
  }
  let c2 = self.tj_elem_index.compare(other.tj_elem_index)
  if c2 != 0 {
    return c2
  }
  self.start_byte.compare(other.start_byte)
}

///|
fn AtomPos::in_range(self : AtomPos, lo : AtomPos, hi : AtomPos) -> Bool {
  self.compare(lo) >= 0 && self.compare(hi) <= 0
}

///|
fn atom_pos_of(atom : IndexedAtom) -> AtomPos {
  match atom.source {
    RealChar(op_index~, tj_elem_index~, start_byte~) =>
      { op_index, tj_elem_index, start_byte, }
    VirtualSpace(op_index~, tj_elem_index~) =>
      { op_index, tj_elem_index, start_byte: 0, }
  }
}

///|
priv enum PlannedChar {
  OriginalChar(bytes~ : Bytes, width_em~ : Double)
  FallbackChar(fb_key~ : String, fb_name~ : String, codepoint~ : Int32)
}

///|
priv struct FallbackBucket {
  data : FallbackFontData
  codepoints : Array[Int32]
  seen : Map[Int32, Bool]
}

///|
priv struct EncodedReplacementRun {
  is_original : Bool
  fb_key : String
  bytes : Bytes
}

///|
priv struct PreparedEdit {
  start_pos : AtomPos
  end_pos : AtomPos
  is_insertion : Bool
  insert_after : Bool
  orig_font_name : @core.PdfName
  orig_font_size : Double
  effective_font_size : Double
  orig_fill_colour : @colour.PdfContentColour?
  override_fill_colour : @colour.PdfContentColour?
  runs : Array[EncodedReplacementRun]
  immediate_compensate_tj : Double
}

///|
fn colour_to_content_op(
  colour : @colour.PdfContentColour,
) -> @content.PdfContentOp {
  match colour {
    PdfContentGrey(g) => Op_g(g)
    PdfContentRGB(r, g, b) => Op_rg(r, g, b)
    PdfContentCMYK(c, m, y, k) => Op_k(c, m, y, k)
  }
}

///|
fn concat_byte_chunks(chunks : ArrayView[Bytes]) -> Bytes {
  if chunks.is_empty() {
    return b""
  }
  if chunks.length() == 1 {
    return chunks[0]
  }
  let mut total = 0
  for c in chunks {
    total += c.length()
  }
  let out = Array::make(total, b'\x00')
  let mut pos = 0
  for c in chunks {
    for b in c {
      out[pos] = b
      pos += 1
    }
  }
  Bytes::from_array(out)
}

///|
fn fallback_bucket_key(data : FallbackFontData) -> String {
  "\{data.basefont_name}#\{data.face_index}#\{data.bytes.length()}"
}

///|
fn add_font_to_resources_dict(
  doc : @pdflite.PdfDocument,
  resources : @syntax.PdfObject,
  prefix : String,
  font_obj_num : Int32,
) -> (@core.PdfName, @syntax.PdfObject) raise @core.PdfError {
  let font_key = pdf_key("/Font")
  let direct_res = match doc.direct(resources) {
    PdfDictionary(_) as d => d
    _ => PdfDictionary([])
  }
  let fonts_dict = match doc.lookup_direct(font_key, direct_res) {
    Some(PdfDictionary(_) as d) => d
    _ => PdfDictionary([])
  }
  let res_name = fonts_dict.unique_key(prefix)
  let updated_fonts = fonts_dict.add_dict_entry(
    res_name,
    PdfIndirect(font_obj_num),
  )
  (res_name, direct_res.add_dict_entry(font_key, updated_fonts))
}

///|
fn add_xobject_to_resources_dict(
  doc : @pdflite.PdfDocument,
  resources : @syntax.PdfObject,
  prefix : String,
  xobj_num : Int32,
) -> (@core.PdfName, @syntax.PdfObject) raise @core.PdfError {
  let xobj_key = pdf_key("/XObject")
  let direct_res = match doc.direct(resources) {
    PdfDictionary(_) as d => d
    _ => PdfDictionary([])
  }
  let xobjs_dict = match doc.lookup_direct(xobj_key, direct_res) {
    Some(PdfDictionary(_) as d) => d
    _ => PdfDictionary([])
  }
  let res_name = xobjs_dict.unique_key(prefix)
  let updated_xobjs = xobjs_dict.add_dict_entry(res_name, PdfIndirect(xobj_num))
  (res_name, direct_res.add_dict_entry(xobj_key, updated_xobjs))
}

///|
fn compute_updated_bbox(
  line : IndexedLine,
  old_bbox : @geometry.PdfRectangle,
  new_advance_local_x : Double,
  effective_font_size : Double,
) -> @geometry.PdfRectangle {
  let angle = line.public_line.baseline_angle_rad
  let cos_a = @math.cos(angle)
  let sin_a = @math.sin(angle)
  let new_width_user = (new_advance_local_x * line.user_scale).max(0.0)
  let size_ratio = if line.font_size_local > 0.0 {
    effective_font_size / line.font_size_local
  } else {
    1.0
  }
  let old_h = (old_bbox.max_y - old_bbox.min_y).max(0.0)
  let new_h = old_h * size_ratio
  if cos_a.abs() >= 0.99 {
    let min_x = if cos_a >= 0.0 {
      old_bbox.min_x
    } else {
      old_bbox.max_x - new_width_user
    }
    {
      min_x,
      min_y: old_bbox.min_y,
      max_x: min_x + new_width_user,
      max_y: old_bbox.min_y + new_h,
    }
  } else {
    let dx = cos_a * new_width_user
    let dy = sin_a * new_width_user
    let x0 = old_bbox.min_x
    let y0 = old_bbox.min_y
    let x1 = x0 + dx
    let y1 = y0 + dy
    {
      min_x: x0.min(x1),
      min_y: y0.min(y1),
      max_x: x0.max(x1) + sin_a.abs() * new_h,
      max_y: y0.max(y1) + cos_a.abs() * new_h,
    }
  }
}

///|
fn emit_prepared_edit_ops(
  out : Array[@content.PdfContentOp],
  edit : PreparedEdit,
  stream_fb_names : Map[String, @core.PdfName],
) -> Unit {
  let colour_changed = match edit.override_fill_colour {
    Some(new_col) => edit.orig_fill_colour != Some(new_col)
    None => false
  }
  if edit.override_fill_colour is Some(new_col) && colour_changed {
    out.push(colour_to_content_op(new_col))
  }
  let mut active_font = edit.orig_font_name
  let mut active_size = edit.orig_font_size
  for run in edit.runs {
    let target_font = if run.is_original {
      edit.orig_font_name
    } else {
      stream_fb_names.get(run.fb_key).unwrap_or(edit.orig_font_name)
    }
    let target_size = edit.effective_font_size
    if target_font != active_font ||
      (target_size - active_size).abs() > 0.000001 {
      out.push(Op_Tf(target_font, target_size))
      active_font = target_font
      active_size = target_size
    }
    if run.bytes.length() > 0 {
      out.push(Op_Tj(run.bytes))
    }
  }
  if active_font != edit.orig_font_name ||
    (active_size - edit.orig_font_size).abs() > 0.000001 {
    out.push(Op_Tf(edit.orig_font_name, edit.orig_font_size))
  }
  if colour_changed {
    let restore = edit.orig_fill_colour.unwrap_or(@colour.pdf_content_black)
    out.push(colour_to_content_op(restore))
  }
  if edit.immediate_compensate_tj.abs() > 0.0001 {
    out.push(Op_TJ(PdfArray([PdfReal(edit.immediate_compensate_tj)])))
  }
}

///|
priv enum RawOpPart {
  PartBytes(pos~ : AtomPos, bytes~ : Bytes)
  PartAdjustment(pos~ : AtomPos, obj~ : @syntax.PdfObject)
}

///|
fn decompose_text_op(
  op_index : Int32,
  op : @content.PdfContentOp,
  font : @pdflite.PdfFont,
) -> (Array[@content.PdfContentOp], Array[RawOpPart], Bool) raise @core.PdfError {
  let prefix_ops : Array[@content.PdfContentOp] = []
  let parts : Array[RawOpPart] = []
  let push_str = (tj_elem_index : Int32, bytes : Bytes) => {
    let spans = font.text_charcode_spans(bytes)
    for span in spans {
      parts.push(
        PartBytes(
          pos={ op_index, tj_elem_index, start_byte: span.start_byte, },
          bytes=bytes[span.start_byte:span.end_byte].to_owned(),
        ),
      )
    }
  }
  match op {
    Op_Tj(bytes) => {
      push_str(-1, bytes)
      (prefix_ops, parts, false)
    }
    Op_quote(bytes) => {
      prefix_ops.push(Op_Tstar)
      push_str(-1, bytes)
      (prefix_ops, parts, false)
    }
    Op_double_quote(aw, ac, bytes) => {
      prefix_ops.push(Op_Tw(aw))
      prefix_ops.push(Op_Tc(ac))
      prefix_ops.push(Op_Tstar)
      push_str(-1, bytes)
      (prefix_ops, parts, false)
    }
    Op_TJ(PdfArray(elems)) => {
      for elem_idx, elem in elems {
        match elem {
          PdfString(bytes) =>
            if bytes.length() > 0 {
              push_str(elem_idx, bytes)
            }
          PdfReal(_) | PdfExactReal(_) | PdfInteger(_) =>
            parts.push(
              PartAdjustment(
                pos={ op_index, tj_elem_index: elem_idx, start_byte: 0, },
                obj=elem,
              ),
            )
          _ => ()
        }
      }
      (prefix_ops, parts, true)
    }
    _ => (prefix_ops, parts, false)
  }
}

///|
fn flush_untouched_parts(
  out : Array[@content.PdfContentOp],
  as_tj_array : Bool,
  string_buf : Array[Bytes],
  tj_items : Array[@syntax.PdfObject],
) -> Unit {
  if as_tj_array {
    if !string_buf.is_empty() {
      tj_items.push(PdfString(concat_byte_chunks(string_buf)))
      string_buf.clear()
    }
    if !tj_items.is_empty() {
      out.push(Op_TJ(PdfArray(tj_items.copy())))
      tj_items.clear()
    }
  } else if !string_buf.is_empty() {
    out.push(Op_Tj(concat_byte_chunks(string_buf)))
    string_buf.clear()
  }
}

///|
fn rewrite_single_stream(
  doc : @pdflite.PdfDocument,
  stream : IndexedStream,
  page_lines : ArrayView[IndexedLine],
  stream_edits : ArrayView[PreparedEdit],
  line_end_compensations : Map[Int32, (AtomPos, Double)],
  embedded_fallbacks : Map[
    String,
    (Int32, @pdflite.PdfVerifiedFontEncoder, String),
  ],
) -> Unit raise @core.PdfError {
  // 1. Register any fallback fonts used by edits in this stream's /Resources
  let stream_fb_names : Map[String, @core.PdfName] = Map([])
  for edit in stream_edits {
    for run in edit.runs {
      if !run.is_original && !stream_fb_names.contains(run.fb_key) {
        if embedded_fallbacks.get(run.fb_key) is Some((font_obj_num, _, _)) {
          let (res_name, next_res) = add_font_to_resources_dict(
            doc,
            stream.resources,
            "FEdit",
            font_obj_num,
          )
          stream.resources = next_res
          stream_fb_names[run.fb_key] = res_name
        }
      }
    }
  }
  // 2. Index which op_indices are touched by edits or line-end compensations,
  //    and associate each touched op_index with its parsed PdfFont.
  let op_fonts : Map[Int32, @pdflite.PdfFont] = Map([])
  for line_idx, line in page_lines {
    if !line.atoms.is_empty() {
      for atom in line.atoms {
        let p = atom_pos_of(atom)
        if !op_fonts.contains(p.op_index) {
          op_fonts[p.op_index] = line.parsed_font
        }
      }
      if line_end_compensations.get(line_idx) is Some((end_pos, _)) {
        if !op_fonts.contains(end_pos.op_index) {
          op_fonts[end_pos.op_index] = line.parsed_font
        }
      }
    }
  }
  let touched_ops : Map[Int32, Bool] = Map([])
  for edit in stream_edits {
    for op_i in edit.start_pos.op_index..<=edit.end_pos.op_index {
      touched_ops[op_i] = true
    }
  }
  for _, pair in line_end_compensations {
    touched_ops[pair.0.op_index] = true
  }
  let sorted_edits = stream_edits.to_owned()
  sorted_edits.sort_by((a, b) => a.start_pos.compare(b.start_pos))
  let emitted_edit : Array[Bool] = Array::make(sorted_edits.length(), false)
  let new_ops : Array[@content.PdfContentOp] = Array(
    capacity=stream.ops.length() + sorted_edits.length() * 4,
  )
  for op_index, op in stream.ops {
    if !touched_ops.contains(op_index) {
      new_ops.push(op)
      continue
    }
    guard op_fonts.get(op_index) is Some(font) else {
      new_ops.push(op)
      continue
    }
    let (prefix_ops, parts, as_tj_array) = decompose_text_op(op_index, op, font)
    for pre in prefix_ops {
      new_ops.push(pre)
    }
    let string_buf : Array[Bytes] = []
    let tj_items : Array[@syntax.PdfObject] = []
    for part in parts {
      let pos = match part {
        PartBytes(pos~, ..) | PartAdjustment(pos~, ..) => pos
      }
      // Check pre-insertions or replacements starting at `pos`
      for e_idx, edit in sorted_edits {
        if !emitted_edit[e_idx] &&
          !(edit.is_insertion && edit.insert_after) &&
          pos.compare(edit.start_pos) == 0 {
          flush_untouched_parts(new_ops, as_tj_array, string_buf, tj_items)
          emit_prepared_edit_ops(new_ops, edit, stream_fb_names)
          emitted_edit[e_idx] = true
        }
      }
      // Check whether `pos` is consumed by a non-insertion edit
      let mut consumed = false
      for edit in sorted_edits {
        if !edit.is_insertion && pos.in_range(edit.start_pos, edit.end_pos) {
          consumed = true
          break
        }
      }
      if !consumed {
        match part {
          PartBytes(bytes~, ..) => string_buf.push(bytes)
          PartAdjustment(obj~, ..) => {
            if !string_buf.is_empty() {
              tj_items.push(PdfString(concat_byte_chunks(string_buf)))
              string_buf.clear()
            }
            tj_items.push(obj)
          }
        }
      }
      // Check post-insertions (insert at end of line) anchored after `pos`
      for e_idx, edit in sorted_edits {
        if !emitted_edit[e_idx] &&
          edit.is_insertion &&
          edit.insert_after &&
          pos.compare(edit.end_pos) == 0 {
          flush_untouched_parts(new_ops, as_tj_array, string_buf, tj_items)
          emit_prepared_edit_ops(new_ops, edit, stream_fb_names)
          emitted_edit[e_idx] = true
        }
      }
      // Check line-end flow compensations anchored right after `pos`
      for _, pair in line_end_compensations {
        let (end_pos, comp_tj) = pair
        if pos.compare(end_pos) == 0 && comp_tj.abs() > 0.0001 {
          flush_untouched_parts(new_ops, as_tj_array, string_buf, tj_items)
          new_ops.push(Op_TJ(PdfArray([PdfReal(comp_tj)])))
        }
      }
    }
    flush_untouched_parts(new_ops, as_tj_array, string_buf, tj_items)
  }
  stream.ops = new_ops
}

///|
fn commit_dirty_page_streams(
  doc : @pdflite.PdfDocument,
  page_index : PageIndex,
  dirty_streams : Map[Int32, Bool],
) -> @page.PdfPage raise @core.PdfError {
  // Propagate dirty flags upward from Form XObjects to their parent stream
  let mut idx = page_index.streams.length() - 1
  while idx >= 0 {
    if dirty_streams.contains(idx) {
      match page_index.streams[idx].owner {
        FormInvocation(parent_stream_idx~, ..) =>
          dirty_streams[parent_stream_idx] = true
        PageRoot => ()
      }
    }
    idx -= 1
  }
  // Commit children before parents (Copy-on-Write for Form XObjects)
  idx = page_index.streams.length() - 1
  while idx >= 0 {
    if dirty_streams.contains(idx) {
      let stream = page_index.streams[idx]
      let serialized = @pdflite.pdf_content_stream_of_ops(stream.ops)
      match stream.owner {
        FormInvocation(parent_stream_idx~, do_op_index~, form_stream~) => {
          let new_bytes = serialized.stream_bytes()
          let mut dict = form_stream.dictionary.deep_copy()
          dict = dict.remove_dict_entry(pdf_key("/Filter"))
          dict = dict.remove_dict_entry(pdf_key("/DecodeParms"))
          dict = dict.add_dict_entry(
            pdf_key("/Length"),
            PdfInteger(new_bytes.length()),
          )
          dict = dict.add_dict_entry(pdf_key("/Resources"), stream.resources)
          let cloned_num = doc.add_object(
            @syntax.pdf_stream(dict, StreamGot(new_bytes)),
          )
          let parent = page_index.streams[parent_stream_idx]
          let (fresh_xobj_name, next_parent_res) = add_xobject_to_resources_dict(
            doc,
            parent.resources,
            "FmEdit",
            cloned_num,
          )
          parent.resources = next_parent_res
          parent.ops[do_op_index] = Op_Do(fresh_xobj_name)
        }
        PageRoot => ()
      }
    }
    idx -= 1
  }
  let root_stream = page_index.streams[0]
  let new_page_stream = @pdflite.pdf_content_stream_of_ops(root_stream.ops)
  let new_stream_num = doc.add_object(new_page_stream)
  {
    ..page_index.page,
    content: [PdfIndirect(new_stream_num)],
    resources: root_stream.resources,
  }
}

///|
/// Surgically apply one or more in-place text edits to `doc`, reusing verified
/// glyphs from original font resources and embedding shared `/Type0`
/// (`/Identity-H`) subsets for any fallback characters.
///
/// Preserves surrounding vector graphics, images, marked-content tags, `BT..ET`
/// line matrices (`T_lm` for subsequent `Td`/`T*` lines), and isolates shared
/// Form XObjects via Copy-on-Write.
pub fn apply_text_edits(
  doc : @pdflite.PdfDocument,
  edits : ArrayView[PdfTextEdit],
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
  // 1. Resolve all targets and reject overlapping edits on the same line
  let resolved_edits : Array[(Int32, PdfTextEdit, ResolvedLineSlice)] = Array(
    capacity=edits.length(),
  )
  let edits_by_line : Map[String, Array[(Int32, Int32)]] = Map([])
  for order, edit in edits {
    let p_index = page_indices[edit.page]
    let slice = resolve_slice_in_page(p_index, edit.target, edit.expected_text)
    let line = p_index.lines[slice.line_idx]
    let line_key = "\{edit.page}:\{slice.line_idx}"
    let existing = edits_by_line.get_or_init(line_key, () => [])
    for prev in existing {
      let overlaps = if slice.atom_start == slice.atom_end && prev.0 == prev.1 {
        slice.atom_start == prev.0
      } else if slice.atom_start == slice.atom_end {
        slice.atom_start > prev.0 && slice.atom_start < prev.1
      } else if prev.0 == prev.1 {
        prev.0 > slice.atom_start && prev.0 < slice.atom_end
      } else {
        slice.atom_start < prev.1 && prev.0 < slice.atom_end
      }
      if overlaps {
        raise OverlappingEditsOnLine(
          page=edit.page,
          line_id=line.public_line.line_id,
        )
      }
    }
    existing.push((slice.atom_start, slice.atom_end))
    resolved_edits.push((order, edit, slice))
  }
  // 2. Plan glyph encodings and accumulate document-wide fallback subsets
  let orig_encoders : Map[String, @pdflite.PdfVerifiedFontEncoder] = Map([])
  let fallback_buckets : Map[String, FallbackBucket] = Map([])
  let planned_per_edit : Array[
    (Array[PlannedChar], Int32, Int32, Array[String]),
  ] = Array(capacity=resolved_edits.length())
  for item in resolved_edits {
    let (_, edit, slice) = item
    let p_index = page_indices[edit.page]
    let line = p_index.lines[slice.line_idx]
    let enc_key = "\{edit.page}:\{line.stream_idx}:\{name_of_pdf_name(line.font_res_name)}"
    let orig_enc = match orig_encoders.get(enc_key) {
      Some(e) => e
      None => {
        let built = doc.verified_font_encoder(line.font_obj) catch {
          err => raise Pdf(err)
        }
        orig_encoders[enc_key] = built
        built
      }
    }
    let planned : Array[PlannedChar] = []
    let mut reused_count = 0
    let mut fallback_count = 0
    let used_fb_names : Array[String] = []
    for ch in edit.replacement_text {
      let cp = ch.to_int()
      match orig_enc.encode_bytes(cp) {
        Some((raw_b, width_em)) => {
          planned.push(OriginalChar(bytes=raw_b, width_em~))
          reused_count += 1
        }
        None =>
          match fonts.resolve(line.public_line.font_profile, cp) {
            Some(fb_data) => {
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
              planned.push(
                FallbackChar(
                  fb_key~,
                  fb_name=fb_data.basefont_name,
                  codepoint=cp,
                ),
              )
              fallback_count += 1
            }
            None =>
              raise FallbackGlyphMissing(
                codepoint=cp,
                basefont=line.public_line.font_profile.basefont,
              )
          }
      }
    }
    planned_per_edit.push(
      (planned, reused_count, fallback_count, used_fb_names),
    )
  }
  // 3. Embed each distinct fallback font subset once into `doc`
  let embedded_fallbacks : Map[
    String,
    (Int32, @pdflite.PdfVerifiedFontEncoder, String),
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
    )
  }
  // 4. Materialize EncodedReplacementRuns, horizontal deltas, and compensations
  let prepared_by_page_stream : Map[String, Array[PreparedEdit]] = Map([])
  let line_flow_deltas : Map[String, Double] = Map([])
  let reports_with_order : Array[(Int32, AppliedTextEdit)] = Array(
    capacity=resolved_edits.length(),
  )
  for idx, item in resolved_edits {
    let (order, edit, slice) = item
    let (planned, reused_count, fallback_count, used_fb_names) = planned_per_edit[idx]
    let p_index = page_indices[edit.page]
    let line = p_index.lines[slice.line_idx]
    let effective_font_size = match edit.style_override {
      Some({ font_size_user: Some(fs_u), .. }) if fs_u > 0.0 =>
        fs_u / line.user_scale
      _ => line.font_size_local
    }
    let override_fill_colour = match edit.style_override {
      Some({ fill_colour, .. }) => fill_colour
      None => None
    }
    let runs : Array[EncodedReplacementRun] = []
    let mut cur_is_orig = true
    let mut cur_fb_key = ""
    let cur_chunks : Array[Bytes] = []
    let mut new_advance_local_x = 0.0
    let flush_run = () => {
      if !cur_chunks.is_empty() {
        runs.push({
          is_original: cur_is_orig,
          fb_key: cur_fb_key,
          bytes: concat_byte_chunks(cur_chunks),
        })
        cur_chunks.clear()
      }
    }
    for pch in planned {
      match pch {
        OriginalChar(bytes~, width_em~) => {
          if !cur_chunks.is_empty() && !cur_is_orig {
            flush_run()
          }
          cur_is_orig = true
          cur_fb_key = ""
          cur_chunks.push(bytes)
          let ws = if bytes.length() == 1 && bytes[0] == b' ' {
            line.word_spacing
          } else {
            0.0
          }
          new_advance_local_x += (
              width_em * effective_font_size + line.character_spacing + ws
            ) *
            line.horizontal_scaling
        }
        FallbackChar(fb_key~, fb_name~, codepoint~) => {
          guard embedded_fallbacks.get(fb_key) is Some((_, fb_enc, _)) &&
            fb_enc.encode_bytes(codepoint) is Some((bytes, width_em)) else {
            raise FallbackGlyphMissing(codepoint~, basefont=fb_name)
          }
          if !cur_chunks.is_empty() && (cur_is_orig || cur_fb_key != fb_key) {
            flush_run()
          }
          cur_is_orig = false
          cur_fb_key = fb_key
          cur_chunks.push(bytes)
          new_advance_local_x += (
              width_em * effective_font_size + line.character_spacing
            ) *
            line.horizontal_scaling
        }
      }
    }
    flush_run()
    let mut old_advance_local_x = 0.0
    for a_i in slice.atom_start..<slice.atom_end {
      old_advance_local_x += line.atoms[a_i].advance_local_x
    }
    let delta_local_x = new_advance_local_x - old_advance_local_x
    let has_trailing_in_line = slice.atom_end < line.atoms.length()
    let has_later_in_flow = p_index.lines
      .iter()
      .any(other => {
        other.stream_idx == line.stream_idx &&
        other.flow_chain_id == line.flow_chain_id &&
        !other.atoms.is_empty() &&
        !line.atoms.is_empty() &&
        atom_pos_of(other.atoms[0]).compare(
          atom_pos_of(line.atoms[line.atoms.length() - 1]),
        ) >
        0
      })
    let immediate_compensate_tj = if !edit.shift_trailing_in_line &&
      (has_trailing_in_line || has_later_in_flow) {
      delta_local_x * 1000.0 / (line.horizontal_scaling * line.font_size_local)
    } else {
      0.0
    }
    if edit.shift_trailing_in_line && has_later_in_flow {
      let lkey = "\{edit.page}:\{line.stream_idx}:\{slice.line_idx}"
      let prev_d = line_flow_deltas.get(lkey).unwrap_or(0.0)
      line_flow_deltas[lkey] = prev_d + delta_local_x
    }
    let (is_insertion, insert_after, start_pos, end_pos) = if slice.atom_start ==
      slice.atom_end {
      if slice.atom_start < line.atoms.length() {
        let p = atom_pos_of(line.atoms[slice.atom_start])
        (true, false, p, p)
      } else {
        let p = atom_pos_of(line.atoms[line.atoms.length() - 1])
        (true, true, p, p)
      }
    } else {
      (
        false,
        false,
        atom_pos_of(line.atoms[slice.atom_start]),
        atom_pos_of(line.atoms[slice.atom_end - 1]),
      )
    }
    let new_bbox = compute_updated_bbox(
      line,
      slice.slice_bbox,
      new_advance_local_x,
      effective_font_size,
    )
    let report = AppliedTextEdit::{
      page: edit.page,
      line_id: line.public_line.line_id,
      old_bbox: slice.slice_bbox,
      new_bbox,
      reused_original_glyphs: reused_count,
      fallback_glyphs: fallback_count,
      embedded_fallback_fonts: used_fb_names,
    }
    reports_with_order.push((order, report))
    let ps_key = "\{edit.page}:\{line.stream_idx}"
    let list = prepared_by_page_stream.get_or_init(ps_key, () => [])
    list.push({
      start_pos,
      end_pos,
      is_insertion,
      insert_after,
      orig_font_name: line.font_res_name,
      orig_font_size: line.font_size_local,
      effective_font_size,
      orig_fill_colour: line.public_line.fill_colour,
      override_fill_colour,
      runs,
      immediate_compensate_tj,
    })
  }
  // 5. Rewrite touched streams and commit pages
  for page_num, p_index in page_indices {
    let dirty_streams : Map[Int32, Bool] = Map([])
    for stream_idx in 0..<p_index.streams.length() {
      let ps_key = "\{page_num}:\{stream_idx}"
      guard prepared_by_page_stream.get(ps_key) is Some(stream_edits) &&
        !stream_edits.is_empty() else {
        continue
      }
      let line_end_compensations : Map[Int32, (AtomPos, Double)] = Map([])
      for line_idx, line in p_index.lines {
        if line.stream_idx == stream_idx && !line.atoms.is_empty() {
          let lkey = "\{page_num}:\{stream_idx}:\{line_idx}"
          if line_flow_deltas.get(lkey) is Some(flow_dx) &&
            flow_dx.abs() > 0.000001 {
            let comp_tj = flow_dx *
              1000.0 /
              (line.horizontal_scaling * line.font_size_local)
            let last_pos = atom_pos_of(line.atoms[line.atoms.length() - 1])
            line_end_compensations[line_idx] = (last_pos, comp_tj)
          }
        }
      }
      rewrite_single_stream(
        doc,
        p_index.streams[stream_idx],
        p_index.lines,
        stream_edits,
        line_end_compensations,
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
