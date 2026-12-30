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
fn AtomPos::key(self : AtomPos) -> String {
  "\{self.op_index}:\{self.tj_elem_index}:\{self.start_byte}"
}

///|
fn atom_pos_opt(atom : IndexedAtom) -> AtomPos? {
  match atom.source {
    RealChar(op_index~, tj_elem_index~, start_byte~) =>
      Some({ op_index, tj_elem_index, start_byte, })
    VirtualSpace(op_index~, tj_elem_index~) =>
      Some({ op_index, tj_elem_index, start_byte: 0, })
    MergeSpace => None
  }
}

///|
priv enum PlannedChar {
  OriginalChar(
    font_res_name~ : @core.PdfName,
    bytes~ : Bytes,
    width_em~ : Double,
    intrinsic_weight~ : Int32,
  )
  FallbackChar(fb_key~ : String, fb_name~ : String, codepoint~ : Int32)
}

///|
priv struct FallbackBucket {
  data : FallbackFontData
  codepoints : Array[Int32]
  seen : Map[Int32, Bool]
}

///|
priv enum ReplacementFontTarget {
  OrigFont(@core.PdfName)
  FallbackFont(String)
}

///|
priv struct EncodedReplacementRun {
  font_target : ReplacementFontTarget
  bytes : Bytes
  synthetic_bold_width : Double?
  extra_tc_local : Double
}

///|
priv enum RichBlockOp {
  BlockSetTm(@geometry.TransformMatrix)
  BlockSetFont(ReplacementFontTarget, Double)
  BlockSetCharSpacing(Double)
  BlockSetColour(@colour.PdfContentColour)
  BlockRestoreColourSpace(@core.PdfName, Array[Double])
  BlockSetRenderingMode(Int32)
  BlockSetLineWidth(Double)
  BlockSetLineJoin(Int32)
  BlockSetStrokeColour(@colour.PdfContentColour)
  BlockSetStrokeColourSpace(@core.PdfName, Array[Double])
  BlockShowBytes(Bytes)
}

///|
priv struct PreparedEdit {
  anchor_pos : AtomPos
  insert_after : Bool
  orig_font_name : @core.PdfName
  orig_font_size : Double
  effective_font_size : Double
  orig_character_spacing : Double
  orig_fill_colour : @colour.PdfContentColour?
  orig_fill_cs_op : (@core.PdfName, Array[Double])?
  override_fill_colour : @colour.PdfContentColour?
  orig_rendering_mode : Int32
  orig_line_width : Double
  orig_line_join : Int32
  orig_stroke_colour : @colour.PdfContentColour?
  orig_stroke_cs_op : (@core.PdfName, Array[Double])?
  runs : Array[EncodedReplacementRun]
  immediate_compensate_tj : Double
  custom_ops : Array[RichBlockOp]?
}

///|
priv enum ReplacementToken {
  WordToken(Array[Int32])
  SingleToken(Int32)
}

///|
fn is_compatible_companion_run(anchor : IndexedRun, other : IndexedRun) -> Bool {
  if name_of_pdf_name(anchor.font_res_name) ==
    name_of_pdf_name(other.font_res_name) {
    return true
  }
  let ap = anchor.font_profile
  let op = other.font_profile
  if ap.is_monospace != op.is_monospace ||
    ap.is_serif != op.is_serif ||
    ap.is_italic != op.is_italic {
    return false
  }
  if (ap.font_weight() - op.font_weight()).abs() > 150 {
    return false
  }
  let max_fs = anchor.font_size_user.max(other.font_size_user)
  if max_fs > 0.0 &&
    (anchor.font_size_user - other.font_size_user).abs() > max_fs * 0.08 {
    return false
  }
  true
}

///|
fn latin_companion_profile_for_cjk(
  profile : PdfFontStyleProfile,
) -> PdfFontStyleProfile {
  if !profile.is_cjk {
    return profile
  }
  let w = profile.font_weight()
  let basefont = if profile.is_monospace {
    if w >= 600 {
      "Menlo-Bold"
    } else {
      "Menlo-Regular"
    }
  } else if profile.is_serif {
    if w >= 600 {
      "TimesNewRomanPS-BoldMT"
    } else {
      "TimesNewRomanPSMT"
    }
  } else if w >= 600 {
    "HelveticaNeue-Bold"
  } else if w >= 500 {
    "HelveticaNeue-Medium"
  } else if w <= 300 {
    "HelveticaNeue-Light"
  } else {
    "HelveticaNeue"
  }
  { ..profile, basefont, is_cjk: false, }
}

///|
fn is_word_token_codepoint(cp : Int32) -> Bool {
  (cp >= 0x30 && cp <= 0x39) ||
  (cp >= 0x41 && cp <= 0x5A) ||
  (cp >= 0x61 && cp <= 0x7A) ||
  (cp >= 0xC0 && cp <= 0x024F) ||
  cp == 0x2D ||
  cp == 0x5F
}

///|
fn tokenize_replacement_text(text : String) -> Array[ReplacementToken] {
  let tokens : Array[ReplacementToken] = []
  let word_buf : Array[Int32] = []
  let flush_word = () => {
    if !word_buf.is_empty() {
      tokens.push(WordToken(word_buf.copy()))
      word_buf.clear()
    }
  }
  for ch in text {
    let cp = ch.to_int()
    if is_word_token_codepoint(cp) {
      word_buf.push(cp)
    } else {
      flush_word()
      tokens.push(SingleToken(cp))
    }
  }
  flush_word()
  tokens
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
fn stroke_colour_to_content_op(
  colour : @colour.PdfContentColour,
) -> @content.PdfContentOp {
  match colour {
    PdfContentGrey(g) => Op_G(g)
    PdfContentRGB(r, g, b) => Op_RG(r, g, b)
    PdfContentCMYK(c, m, y, k) => Op_K(c, m, y, k)
  }
}

///|
fn same_synthetic_bold_width(a : Double?, b : Double?) -> Bool {
  match (a, b) {
    (None, None) => true
    (Some(x), Some(y)) => (x - y).abs() <= 0.0001
    _ => false
  }
}

///|
fn synthetic_bold_stroke_and_tracking(
  style_run : IndexedRun,
  anchor_run : IndexedRun,
  target_intrinsic_weight : Int32,
  is_orig_font : Bool,
  effective_font_size_user : Double,
  stream_ctm : @geometry.TransformMatrix,
) -> (Double?, Double) {
  if !style_run.font_profile.is_bold ||
    target_intrinsic_weight >= 600 ||
    effective_font_size_user <= 0.0 {
    return (None, 0.0)
  }
  if is_orig_font &&
    (style_run.rendering_mode == 2 || style_run.rendering_mode == 6) &&
    style_run.line_width > 0.0 {
    let scale = if style_run.font_size_user > 0.000001 {
      effective_font_size_user / style_run.font_size_user
    } else {
      1.0
    }
    return (Some(style_run.line_width * scale), 0.0)
  }
  // Avoid introducing new `2 Tr` fill+stroke over semi-transparent or blended
  // runs: Canvas-based renderers (such as PDF.js) composite `fillText` and
  // `strokeText` separately rather than as a knockout group, producing a dark
  // double-alpha rim on the inner half of the stroke.
  if !style_run.is_opaque {
    return (None, 0.0)
  }
  let stroke_user = if !style_run.intrinsic_is_bold &&
    (style_run.rendering_mode == 2 || style_run.rendering_mode == 6) &&
    style_run.line_width > 0.0 &&
    style_run.font_size_user > 0.000001 {
    let orig_ratio = (style_run.line_width *
    ctm_stroke_scale(style_run.ctm) /
    style_run.font_size_user).clamp(min=0.014, max=0.045)
    effective_font_size_user * orig_ratio
  } else {
    let target_w = style_run.intrinsic_weight
      .max(style_run.font_profile.font_weight())
      .max(600)
    let deficit = (target_w - target_intrinsic_weight).max(100).to_double()
    let ratio = (deficit / 300.0 * 0.025).clamp(min=0.014, max=0.035)
    effective_font_size_user * ratio
  }
  let w_stream = stroke_user / ctm_stroke_scale(stream_ctm)
  let scale_denom = anchor_run.user_scale *
    anchor_run.horizontal_scaling.max(0.01)
  let desired_tc = if scale_denom > 0.000001 {
    stroke_user / scale_denom
  } else {
    0.0
  }
  let extra_tc = if (
      anchor_run.rendering_mode == 2 || anchor_run.rendering_mode == 6
    ) &&
    anchor_run.character_spacing >= desired_tc * 0.5 {
    0.0
  } else {
    desired_tc
  }
  (Some(w_stream), extra_tc)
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
  anchor_run : IndexedRun,
  old_bbox : @geometry.PdfRectangle,
  new_advance_local_x : Double,
  effective_font_size : Double,
) -> @geometry.PdfRectangle {
  let angle = line.public_line.baseline_angle_rad
  let cos_a = @math.cos(angle)
  let sin_a = @math.sin(angle)
  let new_width_user = (new_advance_local_x * anchor_run.user_scale).max(0.0)
  let size_ratio = if anchor_run.font_size_local > 0.0 {
    effective_font_size / anchor_run.font_size_local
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
fn narrow_edit_slice(
  line : IndexedLine,
  atom_start : Int32,
  atom_end : Int32,
  replacement_text : String,
  allow_narrow : Bool,
) -> (Int32, Int32, String, Int32) {
  if !allow_narrow || atom_start >= atom_end {
    return (atom_start, atom_end, replacement_text, 0)
  }
  let mut a_lo = atom_start
  let mut rep_lo = 0
  let rep_total = replacement_text.length()
  while a_lo < atom_end {
    let atom = line.atoms[a_lo]
    let atom_str = line.public_line.text[atom.utf16_start:atom.utf16_end]
    let alen = atom_str.length()
    if rep_lo + alen <= rep_total &&
      replacement_text[rep_lo:rep_lo + alen] == atom_str {
      a_lo += 1
      rep_lo += alen
    } else {
      break
    }
  }
  let mut a_hi = atom_end
  let mut rep_hi = rep_total
  while a_hi > a_lo {
    let atom = line.atoms[a_hi - 1]
    let atom_str = line.public_line.text[atom.utf16_start:atom.utf16_end]
    let alen = atom_str.length()
    if rep_hi - alen >= rep_lo &&
      replacement_text[rep_hi - alen:rep_hi] == atom_str {
      a_hi -= 1
      rep_hi -= alen
    } else {
      break
    }
  }
  // If identical no-op, return immediately
  if a_lo == a_hi && rep_lo == rep_hi {
    let mut untouched = 0
    for i in atom_start..<atom_end {
      if line.atoms[i].source is RealChar(..) {
        untouched += 1
      }
    }
    return (a_lo, a_hi, "", untouched)
  }
  // Snap narrowed boundaries out to contiguous Latin/digit word boundaries so
  // editing inside or appending to a word evaluates font coverage for the whole
  // word as a single typographic unit instead of mixing fonts mid-word.
  let atom_is_word = (idx : Int32) => {
    let a = line.atoms[idx]
    let s = line.public_line.text[a.utf16_start:a.utf16_end]
    let mut any = false
    for ch in s {
      any = true
      if !is_word_token_codepoint(ch.to_int()) {
        return false
      }
    }
    any
  }
  while a_lo > atom_start &&
        atom_is_word(a_lo - 1) &&
        (
          (
            rep_lo < rep_hi &&
            is_word_token_codepoint(replacement_text[rep_lo].to_int())
          ) ||
          (a_lo < a_hi && atom_is_word(a_lo))
        ) {
    a_lo -= 1
    let prev = line.atoms[a_lo]
    rep_lo -= prev.utf16_end - prev.utf16_start
  }
  while a_hi < atom_end &&
        atom_is_word(a_hi) &&
        (
          (
            rep_hi > rep_lo &&
            is_word_token_codepoint(replacement_text[rep_hi - 1].to_int())
          ) ||
          (a_hi > a_lo && atom_is_word(a_hi - 1))
        ) {
    let next = line.atoms[a_hi]
    rep_hi += next.utf16_end - next.utf16_start
    a_hi += 1
  }
  // Do not leave a TJ VirtualSpace orphaned on the boundary of a split TJ op
  while a_lo > atom_start && line.atoms[a_lo - 1].source is VirtualSpace(..) {
    a_lo -= 1
    let prev = line.atoms[a_lo]
    rep_lo -= prev.utf16_end - prev.utf16_start
  }
  while a_hi < atom_end && line.atoms[a_hi].source is VirtualSpace(..) {
    let next = line.atoms[a_hi]
    rep_hi += next.utf16_end - next.utf16_start
    a_hi += 1
  }
  // Ensure narrowed boundaries never anchor solely on a synthetic MergeSpace
  while a_lo > atom_start &&
        (
          (a_lo < a_hi && line.atoms[a_lo].source is MergeSpace) ||
          (
            a_lo == a_hi &&
            (
              (
                a_lo < line.atoms.length() &&
                line.atoms[a_lo].source is MergeSpace
              ) ||
              (a_lo > 0 && line.atoms[a_lo - 1].source is MergeSpace)
            )
          )
        ) {
    a_lo -= 1
    let prev = line.atoms[a_lo]
    rep_lo -= prev.utf16_end - prev.utf16_start
  }
  while a_hi < atom_end &&
        a_lo < a_hi &&
        line.atoms[a_hi - 1].source is MergeSpace {
    let next = line.atoms[a_hi]
    rep_hi += next.utf16_end - next.utf16_start
    a_hi += 1
  }
  // If still pure insertion at the very start/end of a MergeSpace, absorb 1 adjacent real atom
  if a_lo == a_hi {
    if a_lo < atom_end && line.atoms[a_lo].source is MergeSpace {
      if a_lo + 1 <= atom_end {
        let next = line.atoms[a_lo]
        rep_hi += next.utf16_end - next.utf16_start
        a_hi += 1
        if a_hi < atom_end && line.atoms[a_hi - 1].source is MergeSpace {
          let next2 = line.atoms[a_hi]
          rep_hi += next2.utf16_end - next2.utf16_start
          a_hi += 1
        }
      }
    }
  }
  // If narrowed slice consists exclusively of synthetic MergeSpace atoms (e.g.
  // deleting the gap space between two separate Tm runs), absorb 1 adjacent
  // real stream atom so stream rewriting always has a physical anchor position.
  if a_lo < a_hi {
    let mut has_real_pos = false
    for i in a_lo..<a_hi {
      if !(line.atoms[i].source is MergeSpace) {
        has_real_pos = true
        break
      }
    }
    if !has_real_pos {
      if a_lo > 0 {
        a_lo -= 1
        let prev = line.atoms[a_lo]
        rep_lo -= prev.utf16_end - prev.utf16_start
      } else if a_hi < line.atoms.length() {
        let next = line.atoms[a_hi]
        rep_hi += next.utf16_end - next.utf16_start
        a_hi += 1
      }
    }
  }
  let mut untouched_reused = 0
  for i in atom_start..<a_lo {
    if i >= 0 && line.atoms[i].source is RealChar(..) {
      untouched_reused += 1
    }
  }
  for i in a_hi..<atom_end {
    if i < line.atoms.length() && line.atoms[i].source is RealChar(..) {
      untouched_reused += 1
    }
  }
  (a_lo, a_hi, replacement_text[rep_lo:rep_hi].to_owned(), untouched_reused)
}

///|
fn emit_prepared_edit_ops(
  out : Array[@content.PdfContentOp],
  edit : PreparedEdit,
  stream_fb_names : Map[String, @core.PdfName],
) -> Unit {
  if edit.custom_ops is Some(ops) {
    for cop in ops {
      match cop {
        BlockSetTm(m) => out.push(Op_Tm(m))
        BlockSetFont(target, size) => {
          let f_name = match target {
            OrigFont(n) => n
            FallbackFont(fb_key) =>
              stream_fb_names.get(fb_key).unwrap_or(edit.orig_font_name)
          }
          out.push(Op_Tf(f_name, size))
        }
        BlockSetCharSpacing(tc) => out.push(Op_Tc(tc))
        BlockSetColour(col) => out.push(colour_to_content_op(col))
        BlockRestoreColourSpace(cs_name, comps) => {
          out.push(Op_cs(cs_name))
          out.push(Op_scn(comps))
        }
        BlockSetRenderingMode(mode) => out.push(Op_Tr(mode))
        BlockSetLineWidth(w) => out.push(Op_w(w))
        BlockSetLineJoin(j) => out.push(Op_j(j))
        BlockSetStrokeColour(col) => out.push(stroke_colour_to_content_op(col))
        BlockSetStrokeColourSpace(cs_name, comps) => {
          out.push(Op_CS(cs_name))
          out.push(Op_SCN(comps))
        }
        BlockShowBytes(bytes) =>
          if bytes.length() > 0 {
            out.push(Op_Tj(bytes))
          }
      }
    }
    return
  }
  let colour_changed = match edit.override_fill_colour {
    Some(new_col) => edit.orig_fill_colour != Some(new_col)
    None => false
  }
  if edit.override_fill_colour is Some(new_col) && colour_changed {
    out.push(colour_to_content_op(new_col))
  }
  let active_fill_col = match edit.override_fill_colour {
    Some(c) => Some(c)
    None => edit.orig_fill_colour
  }
  let active_fill_cs_op = match edit.override_fill_colour {
    Some(_) => None
    None => edit.orig_fill_cs_op
  }
  let mut active_font = edit.orig_font_name
  let mut active_size = edit.orig_font_size
  let mut active_tc = edit.orig_character_spacing
  let mut active_tr = edit.orig_rendering_mode
  let mut active_w = edit.orig_line_width
  let mut active_j = edit.orig_line_join
  let mut stroke_synced = false
  let mut touched_stroke_colour = false
  let normal_tr = if edit.orig_rendering_mode == 2 ||
    edit.orig_rendering_mode == 6 {
    0
  } else {
    edit.orig_rendering_mode
  }
  let bold_tr = if edit.orig_rendering_mode == 6 { 6 } else { 2 }
  for run in edit.runs {
    let target_font = match run.font_target {
      OrigFont(f_name) => f_name
      FallbackFont(fb_key) =>
        stream_fb_names.get(fb_key).unwrap_or(edit.orig_font_name)
    }
    let target_size = edit.effective_font_size
    if target_font != active_font ||
      (target_size - active_size).abs() > 0.000001 {
      out.push(Op_Tf(target_font, target_size))
      active_font = target_font
      active_size = target_size
    }
    let target_tc = edit.orig_character_spacing + run.extra_tc_local
    if (target_tc - active_tc).abs() > 0.0001 {
      out.push(Op_Tc(target_tc))
      active_tc = target_tc
    }
    match run.synthetic_bold_width {
      Some(w) => {
        if !stroke_synced {
          stroke_synced = true
          if edit.orig_stroke_cs_op != active_fill_cs_op ||
            edit.orig_stroke_colour != active_fill_col {
            match active_fill_cs_op {
              Some((cs_name, comps)) => {
                out.push(Op_CS(cs_name))
                out.push(Op_SCN(comps))
              }
              None =>
                out.push(
                  stroke_colour_to_content_op(
                    active_fill_col.unwrap_or(@colour.pdf_content_black),
                  ),
                )
            }
            touched_stroke_colour = true
          }
        }
        if (w - active_w).abs() > 0.0001 {
          out.push(Op_w(w))
          active_w = w
        }
        if active_j != 1 {
          out.push(Op_j(1))
          active_j = 1
        }
        if active_tr != bold_tr {
          out.push(Op_Tr(bold_tr))
          active_tr = bold_tr
        }
      }
      None =>
        if active_tr != normal_tr {
          out.push(Op_Tr(normal_tr))
          active_tr = normal_tr
        }
    }
    if run.bytes.length() > 0 {
      out.push(Op_Tj(run.bytes))
    }
  }
  if active_tr != edit.orig_rendering_mode {
    out.push(Op_Tr(edit.orig_rendering_mode))
  }
  if (active_tc - edit.orig_character_spacing).abs() > 0.0001 {
    out.push(Op_Tc(edit.orig_character_spacing))
  }
  if active_j != edit.orig_line_join {
    out.push(Op_j(edit.orig_line_join))
  }
  if (active_w - edit.orig_line_width).abs() > 0.0001 {
    out.push(Op_w(edit.orig_line_width))
  }
  if touched_stroke_colour {
    match edit.orig_stroke_cs_op {
      Some((cs_name, comps)) => {
        out.push(Op_CS(cs_name))
        out.push(Op_SCN(comps))
      }
      None =>
        out.push(
          stroke_colour_to_content_op(
            edit.orig_stroke_colour.unwrap_or(@colour.pdf_content_black),
          ),
        )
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
  stream_idx : Int32,
  stream : IndexedStream,
  all_runs : ArrayView[IndexedRun],
  stream_edits : ArrayView[PreparedEdit],
  consumed_positions : Map[String, Int32],
  pre_adjustments : Map[String, (AtomPos, Double)],
  post_adjustments : Map[String, (AtomPos, Double)],
  embedded_fallbacks : Map[
    String,
    (Int32, @pdflite.PdfVerifiedFontEncoder, String, Int32),
  ],
) -> Unit raise @core.PdfError {
  // 1. Register any fallback fonts used by edits in this stream's /Resources
  let stream_fb_names : Map[String, @core.PdfName] = Map([])
  let ensure_stream_fb = (fb_key : String) => {
    if !stream_fb_names.contains(fb_key) {
      if embedded_fallbacks.get(fb_key) is Some((font_obj_num, _, _, _)) {
        let (res_name, next_res) = add_font_to_resources_dict(
          doc,
          stream.resources,
          "FEdit",
          font_obj_num,
        )
        stream.resources = next_res
        stream_fb_names[fb_key] = res_name
      }
    }
  }
  for edit in stream_edits {
    for run in edit.runs {
      if run.font_target is FallbackFont(fb_key) {
        ensure_stream_fb(fb_key)
      }
    }
    if edit.custom_ops is Some(ops) {
      for cop in ops {
        if cop is BlockSetFont(FallbackFont(fb_key), _) {
          ensure_stream_fb(fb_key)
        }
      }
    }
  }
  // 2. Associate each op_index in this stream with its parsed PdfFont
  let op_fonts : Map[Int32, @pdflite.PdfFont] = Map([])
  for run in all_runs {
    if run.stream_idx == stream_idx {
      for patom in run.atoms {
        match patom.source {
          RealChar(op_index~, ..) | VirtualSpace(op_index~, ..) =>
            if !op_fonts.contains(op_index) {
              op_fonts[op_index] = run.parsed_font
            }
          MergeSpace => ()
        }
      }
    }
  }
  let touched_ops : Map[Int32, Bool] = Map([])
  for edit in stream_edits {
    touched_ops[edit.anchor_pos.op_index] = true
  }
  for _, op_i in consumed_positions {
    touched_ops[op_i] = true
  }
  for _, pair in pre_adjustments {
    touched_ops[pair.0.op_index] = true
  }
  for _, pair in post_adjustments {
    touched_ops[pair.0.op_index] = true
  }
  let sorted_edits = stream_edits.to_owned()
  sorted_edits.sort_by((a, b) => a.anchor_pos.compare(b.anchor_pos))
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
      let pkey = pos.key()
      // Pre-shift adjustments for trailing runs in another flow_chain_id
      if pre_adjustments.get(pkey) is Some((_, pre_tj)) && pre_tj.abs() > 0.0001 {
        flush_untouched_parts(new_ops, as_tj_array, string_buf, tj_items)
        new_ops.push(Op_TJ(PdfArray([PdfReal(pre_tj)])))
      }
      // Pre-insertions or replacements anchored at `pos`
      for e_idx, edit in sorted_edits {
        if !emitted_edit[e_idx] &&
          !edit.insert_after &&
          pos.compare(edit.anchor_pos) == 0 {
          flush_untouched_parts(new_ops, as_tj_array, string_buf, tj_items)
          emit_prepared_edit_ops(new_ops, edit, stream_fb_names)
          emitted_edit[e_idx] = true
        }
      }
      // Skip consumed atoms
      if !consumed_positions.contains(pkey) {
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
      // Post-insertions (append after end of line) anchored at `pos`
      for e_idx, edit in sorted_edits {
        if !emitted_edit[e_idx] &&
          edit.insert_after &&
          pos.compare(edit.anchor_pos) == 0 {
          flush_untouched_parts(new_ops, as_tj_array, string_buf, tj_items)
          emit_prepared_edit_ops(new_ops, edit, stream_fb_names)
          emitted_edit[e_idx] = true
        }
      }
      // Flow-chain end compensations anchored right after `pos`
      if post_adjustments.get(pkey) is Some((_, post_tj)) &&
        post_tj.abs() > 0.0001 {
        flush_untouched_parts(new_ops, as_tj_array, string_buf, tj_items)
        new_ops.push(Op_TJ(PdfArray([PdfReal(post_tj)])))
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
  idx = page_index.streams.length() - 1
  while idx >= 0 {
    if dirty_streams.contains(idx) {
      let stream = page_index.streams[idx]
      match stream.owner {
        FormInvocation(parent_stream_idx~, do_op_index~, form_stream~) => {
          let serialized = @pdflite.pdf_content_stream_of_ops(stream.ops)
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
priv struct NarrowedEditPlan {
  order : Int32
  edit : PdfTextEdit
  slice : ResolvedLineSlice
  a_lo : Int32
  a_hi : Int32
  untouched_reused : Int32
  anchor_run_idx : Int32
  planned : Array[PlannedChar]
  reused_count : Int32
  fallback_count : Int32
  used_fb_names : Array[String]
}

///|
/// Surgically apply one or more in-place text edits to `doc`, reusing verified
/// glyphs from original font resources (with word-level font consistency so
/// contiguous words never split across subset/fallback fonts) and embedding
/// shared `/Type0` (`/Identity-H`) subsets for fallback characters.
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
  apply_indexed_text_edits(doc, pages, page_indices, edits, fonts)
}

///|
fn apply_indexed_text_edits(
  doc : @pdflite.PdfDocument,
  pages : Array[@page.PdfPage],
  page_indices : Map[Int32, PageIndex],
  edits : ArrayView[PdfTextEdit],
  fonts : FontResolver,
) -> (@pdflite.PdfDocument, Array[AppliedTextEdit]) raise PdfTextEditError {
  // 1. Resolve all targets and reject overlapping edits on the same visual line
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
  // 2. Narrow unchanged prefix/suffix, plan glyph encodings with word-level
  //    font consistency, and accumulate document-wide fallback subsets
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
  let register_fallback_cp = (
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
    FallbackChar(fb_key~, fb_name=fb_data.basefont_name, codepoint=cp)
  }
  let edit_plans : Array[NarrowedEditPlan] = Array(
    capacity=resolved_edits.length(),
  )
  for item in resolved_edits {
    let (order, edit, slice) = item
    let p_index = page_indices[edit.page]
    let line = p_index.lines[slice.line_idx]
    let (a_lo, a_hi, narrowed_rep, untouched_reused) = narrow_edit_slice(
      line,
      slice.atom_start,
      slice.atom_end,
      edit.replacement_text,
      edit.style_override is None,
    )
    let anchor_run_idx = if a_lo < a_hi {
      line.atoms[a_lo].run_idx
    } else if a_lo < line.atoms.length() {
      line.atoms[a_lo].run_idx
    } else {
      line.atoms[line.atoms.length() - 1].run_idx
    }
    let anchor_run = line.runs[anchor_run_idx]
    // Collect typographically compatible original font resources available on
    // this visual line, starting with the anchor run's own font resource.
    // Incompatible runs (e.g. a smaller 0.8em inline monospace code run inside
    // an 11pt proportional prose line) are never borrowed across styles/sizes.
    let line_fonts : Array[
      (
        @core.PdfName,
        PdfFontStyleProfile,
        @pdflite.PdfVerifiedFontEncoder,
        Int32,
      ),
    ] = []
    let seen_res : Map[String, Bool] = Map([])
    let push_line_font = (r : IndexedRun) => {
      if !is_compatible_companion_run(anchor_run, r) {
        return
      }
      let rkey = name_of_pdf_name(r.font_res_name)
      if !seen_res.contains(rkey) {
        seen_res[rkey] = true
        let enc = get_orig_encoder(
          edit.page,
          line.stream_idx,
          r.font_res_name,
          r.font_obj,
        )
        line_fonts.push(
          (r.font_res_name, r.font_profile, enc, r.intrinsic_weight),
        )
      }
    }
    push_line_font(anchor_run)
    for r in line.runs {
      push_line_font(r)
    }
    let mut non_cjk_line_profile : PdfFontStyleProfile? = None
    for entry in line_fonts {
      if !entry.1.is_cjk {
        non_cjk_line_profile = Some(entry.1)
        break
      }
    }
    let word_fallback_profile = match non_cjk_line_profile {
      Some(p) => p
      None => latin_companion_profile_for_cjk(anchor_run.font_profile)
    }
    let planned : Array[PlannedChar] = []
    let mut reused_count = 0
    let mut fallback_count = 0
    let used_fb_names : Array[String] = []
    let tokens = tokenize_replacement_text(narrowed_rep)
    for token in tokens {
      match token {
        WordToken(cps) => {
          // Check if a single original font on this visual line covers EVERY
          // character of this word token. When the anchor font is CJK and the
          // line also has a non-CJK font that covers the entire word, prefer
          // that non-CJK font so Latin words keep consistent Latin metrics.
          let mut chosen_orig : (
            @core.PdfName,
            @pdflite.PdfVerifiedFontEncoder,
            Int32,
          )? = None
          if anchor_run.font_profile.is_cjk {
            for entry in line_fonts {
              if !entry.1.is_cjk &&
                cps.iter().all(cp => entry.2.encode_bytes(cp) is Some(_)) {
                chosen_orig = Some((entry.0, entry.2, entry.3))
                break
              }
            }
          }
          if chosen_orig is None {
            for entry in line_fonts {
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
                planned.push(
                  OriginalChar(
                    font_res_name=f_name,
                    bytes=raw_b,
                    width_em~,
                    intrinsic_weight~,
                  ),
                )
                reused_count += 1
              }
            None => {
              let word_profile = word_fallback_profile
              let primary_fb = fonts.resolve(word_profile, cps[0])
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
                    planned.push(
                      register_fallback_cp(fb_data, cp, used_fb_names),
                    )
                    fallback_count += 1
                  }
                _ =>
                  for cp in cps {
                    match fonts.resolve(word_profile, cp) {
                      Some(fb_data) => {
                        planned.push(
                          register_fallback_cp(fb_data, cp, used_fb_names),
                        )
                        fallback_count += 1
                      }
                      None =>
                        raise FallbackGlyphMissing(
                          codepoint=cp,
                          basefont=word_profile.basefont,
                        )
                    }
                  }
              }
            }
          }
        }
        SingleToken(cp) => {
          let mut encoded_orig : PlannedChar? = None
          for entry in line_fonts {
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
              planned.push(pch)
              reused_count += 1
            }
            None =>
              match fonts.resolve(anchor_run.font_profile, cp) {
                Some(fb_data) => {
                  planned.push(register_fallback_cp(fb_data, cp, used_fb_names))
                  fallback_count += 1
                }
                None =>
                  raise FallbackGlyphMissing(
                    codepoint=cp,
                    basefont=anchor_run.font_profile.basefont,
                  )
              }
          }
        }
      }
    }
    edit_plans.push({
      order,
      edit,
      slice,
      a_lo,
      a_hi,
      untouched_reused,
      anchor_run_idx,
      planned,
      reused_count,
      fallback_count,
      used_fb_names,
    })
  }
  // 3. Embed each distinct fallback font subset once into `doc`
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
  // 4. Materialize EncodedReplacementRuns, consumed AtomPos sets, and flow shifts
  let prepared_by_page_stream : Map[String, Array[PreparedEdit]] = Map([])
  let consumed_by_page_stream : Map[String, Map[String, Int32]] = Map([])
  let pre_adj_by_page_stream : Map[String, Map[String, (AtomPos, Double)]] = Map([],
  )
  let post_adj_by_page_stream : Map[String, Map[String, (AtomPos, Double)]] = Map([],
  )
  let reports_with_order : Array[(Int32, AppliedTextEdit)] = Array(
    capacity=edit_plans.length(),
  )
  for plan in edit_plans {
    let {
      order,
      edit,
      slice,
      a_lo,
      a_hi,
      untouched_reused,
      anchor_run_idx,
      planned,
      reused_count,
      fallback_count,
      used_fb_names,
    } = plan
    let p_index = page_indices[edit.page]
    let line = p_index.lines[slice.line_idx]
    let anchor_run = line.runs[anchor_run_idx]
    // No-op identical replacement
    if a_lo == a_hi && planned.is_empty() {
      reports_with_order.push(
        (
          order,
          {
            page: edit.page,
            line_id: line.public_line.line_id,
            old_bbox: slice.slice_bbox,
            new_bbox: slice.slice_bbox,
            reused_original_glyphs: untouched_reused,
            fallback_glyphs: 0,
            embedded_fallback_fonts: [],
          },
        ),
      )
      continue
    }
    let effective_font_size = match edit.style_override {
      Some({ font_size_user: Some(fs_u), .. }) if fs_u > 0.0 =>
        fs_u / anchor_run.user_scale
      _ => anchor_run.font_size_local
    }
    let override_fill_colour = match edit.style_override {
      Some({ fill_colour, .. }) => fill_colour
      None => None
    }
    let effective_font_size_user = effective_font_size * anchor_run.user_scale
    let runs : Array[EncodedReplacementRun] = []
    let mut cur_target : ReplacementFontTarget = OrigFont(
      anchor_run.font_res_name,
    )
    let mut cur_synth_bold : Double? = None
    let mut cur_extra_tc = 0.0
    let cur_chunks : Array[Bytes] = []
    let mut new_advance_local_x = 0.0
    let same_target = (a : ReplacementFontTarget, b : ReplacementFontTarget) => {
      match (a, b) {
        (OrigFont(x), OrigFont(y)) => x == y
        (FallbackFont(x), FallbackFont(y)) => x == y
        _ => false
      }
    }
    let flush_run = () => {
      if !cur_chunks.is_empty() {
        runs.push({
          font_target: cur_target,
          bytes: concat_byte_chunks(cur_chunks),
          synthetic_bold_width: cur_synth_bold,
          extra_tc_local: cur_extra_tc,
        })
        cur_chunks.clear()
      }
    }
    for pch in planned {
      match pch {
        OriginalChar(font_res_name~, bytes~, width_em~, intrinsic_weight~) => {
          let next_t = OrigFont(font_res_name)
          let (next_sb, next_tc) = synthetic_bold_stroke_and_tracking(
            anchor_run,
            anchor_run,
            intrinsic_weight,
            true,
            effective_font_size_user,
            anchor_run.ctm,
          )
          if !cur_chunks.is_empty() &&
            (
              !same_target(cur_target, next_t) ||
              !same_synthetic_bold_width(cur_synth_bold, next_sb) ||
              (cur_extra_tc - next_tc).abs() > 0.0001
            ) {
            flush_run()
          }
          cur_target = next_t
          cur_synth_bold = next_sb
          cur_extra_tc = next_tc
          cur_chunks.push(bytes)
          let ws = if bytes.length() == 1 && bytes[0] == b' ' {
            anchor_run.word_spacing
          } else {
            0.0
          }
          new_advance_local_x += (
              width_em * effective_font_size +
              anchor_run.character_spacing +
              next_tc +
              ws
            ) *
            anchor_run.horizontal_scaling
        }
        FallbackChar(fb_key~, fb_name~, codepoint~) => {
          guard embedded_fallbacks.get(fb_key)
            is Some((_, fb_enc, _, fb_weight)) &&
            fb_enc.encode_bytes(codepoint) is Some((bytes, width_em)) else {
            raise FallbackGlyphMissing(codepoint~, basefont=fb_name)
          }
          let next_t = FallbackFont(fb_key)
          let (next_sb, next_tc) = synthetic_bold_stroke_and_tracking(
            anchor_run,
            anchor_run,
            fb_weight,
            false,
            effective_font_size_user,
            anchor_run.ctm,
          )
          if !cur_chunks.is_empty() &&
            (
              !same_target(cur_target, next_t) ||
              !same_synthetic_bold_width(cur_synth_bold, next_sb) ||
              (cur_extra_tc - next_tc).abs() > 0.0001
            ) {
            flush_run()
          }
          cur_target = next_t
          cur_synth_bold = next_sb
          cur_extra_tc = next_tc
          cur_chunks.push(bytes)
          new_advance_local_x += (
              width_em * effective_font_size +
              anchor_run.character_spacing +
              next_tc
            ) *
            anchor_run.horizontal_scaling
        }
      }
    }
    flush_run()
    let ps_key = "\{edit.page}:\{line.stream_idx}"
    let consumed_map = consumed_by_page_stream.get_or_init(ps_key, () => Map([]))
    let pre_map = pre_adj_by_page_stream.get_or_init(ps_key, () => Map([]))
    let post_map = post_adj_by_page_stream.get_or_init(ps_key, () => Map([]))
    // Track net local advance delta per flow_chain_id touched by this edit
    let chain_deltas : Map[Int32, Double] = Map([])
    chain_deltas[anchor_run.flow_chain_id] = new_advance_local_x
    for a_i in a_lo..<a_hi {
      let atom = line.atoms[a_i]
      if atom_pos_opt(atom) is Some(pos) {
        consumed_map[pos.key()] = pos.op_index
        let r = line.runs[atom.run_idx]
        let prev = chain_deltas.get(r.flow_chain_id).unwrap_or(0.0)
        chain_deltas[r.flow_chain_id] = prev - atom.advance_local_x
      }
    }
    // Resolve anchor AtomPos (first real atom in narrowed slice, or insertion anchor)
    let (insert_after, anchor_pos) = if a_lo == a_hi {
      if a_lo < line.atoms.length() {
        let mut p_opt : AtomPos? = None
        for look in a_lo..<line.atoms.length() {
          if atom_pos_opt(line.atoms[look]) is Some(p) {
            p_opt = Some(p)
            break
          }
        }
        match p_opt {
          Some(p) => (false, p)
          None => {
            let mut back_p : AtomPos? = None
            let mut idx = a_lo - 1
            while idx >= 0 {
              if atom_pos_opt(line.atoms[idx]) is Some(p) {
                back_p = Some(p)
                break
              }
              idx -= 1
            }
            (true, back_p.unwrap())
          }
        }
      } else {
        let mut back_p : AtomPos? = None
        let mut idx = line.atoms.length() - 1
        while idx >= 0 {
          if atom_pos_opt(line.atoms[idx]) is Some(p) {
            back_p = Some(p)
            break
          }
          idx -= 1
        }
        (true, back_p.unwrap())
      }
    } else {
      let mut first_p : AtomPos? = None
      for look in a_lo..<a_hi {
        if atom_pos_opt(line.atoms[look]) is Some(p) {
          first_p = Some(p)
          break
        }
      }
      (false, first_p.unwrap())
    }
    // Compute Page User Space horizontal shift along baseline for trailing runs
    let angle = line.public_line.baseline_angle_rad
    let cos_a = @math.cos(angle)
    let sin_a = @math.sin(angle)
    let old_span_u = if a_lo < a_hi {
      let (lo_u, _) = rect_proj_range(line.atoms[a_lo].bbox, cos_a, sin_a)
      let (_, hi_u) = rect_proj_range(
        slice_bbox_of_atoms(line, a_lo, a_hi),
        cos_a,
        sin_a,
      )
      (hi_u - lo_u).max(0.0)
    } else {
      0.0
    }
    let new_span_u = new_advance_local_x * anchor_run.user_scale
    let delta_user_u = new_span_u - old_span_u
    // Check if unconsumed trailing atoms exist on this visual line
    let has_trailing_same_chain = {
      let mut found = false
      for t_i in a_hi..<line.atoms.length() {
        let t_atom = line.atoms[t_i]
        if !(t_atom.source is MergeSpace) &&
          line.runs[t_atom.run_idx].flow_chain_id == anchor_run.flow_chain_id {
          found = true
          break
        }
      }
      found
    }
    // Pre-shift trailing unconsumed runs on the SAME visual line that sit in
    // different flow_chain_ids (e.g. separate Tm/Td blocks on the same line)
    if edit.shift_trailing_in_line &&
      delta_user_u.abs() > 0.0001 &&
      a_hi < line.atoms.length() {
      let shifted_chains : Map[Int32, Bool] = Map([])
      shifted_chains[anchor_run.flow_chain_id] = true
      for t_i in a_hi..<line.atoms.length() {
        let t_atom = line.atoms[t_i]
        if atom_pos_opt(t_atom) is Some(t_pos) {
          let t_run = line.runs[t_atom.run_idx]
          if !shifted_chains.contains(t_run.flow_chain_id) {
            shifted_chains[t_run.flow_chain_id] = true
            let shift_local = delta_user_u / t_run.user_scale
            let pre_tj = -shift_local *
              1000.0 /
              (t_run.horizontal_scaling * t_run.font_size_local)
            let pkey = t_pos.key()
            let prev_pre = pre_map.get(pkey).map(p => p.1).unwrap_or(0.0)
            pre_map[pkey] = (t_pos, prev_pre + pre_tj)
            let prev_cd = chain_deltas.get(t_run.flow_chain_id).unwrap_or(0.0)
            chain_deltas[t_run.flow_chain_id] = prev_cd + shift_local
          }
        }
      }
    }
    // Helper: check if an unmerged run later in the page shares `chain_id`
    let line_run_orders : Map[Int32, Bool] = Map([])
    for r in line.runs {
      line_run_orders[r.run_order] = true
    }
    let has_external_later_in_chain = (chain_id : Int32, max_order : Int32) => {
      p_index.all_runs
      .iter()
      .any(other => {
        other.stream_idx == line.stream_idx &&
        other.flow_chain_id == chain_id &&
        !line_run_orders.contains(other.run_order) &&
        other.run_order > max_order
      })
    }
    let anchor_chain_max_order = {
      let mut m = anchor_run.run_order
      for r in line.runs {
        if r.flow_chain_id == anchor_run.flow_chain_id && r.run_order > m {
          m = r.run_order
        }
      }
      m
    }
    let anchor_chain_delta = chain_deltas
      .get(anchor_run.flow_chain_id)
      .unwrap_or(0.0)
    let immediate_compensate_tj = if !edit.shift_trailing_in_line &&
      (
        has_trailing_same_chain ||
        has_external_later_in_chain(
          anchor_run.flow_chain_id,
          anchor_chain_max_order,
        )
      ) {
      let tj = anchor_chain_delta *
        1000.0 /
        (anchor_run.horizontal_scaling * anchor_run.font_size_local)
      chain_deltas[anchor_run.flow_chain_id] = 0.0
      tj
    } else {
      0.0
    }
    // Register line-end compensations for any touched flow_chain_id that has
    // an external unmerged column following later in the same flow_chain_id
    for chain_id, net_dx in chain_deltas {
      if net_dx.abs() <= 0.000001 {
        continue
      }
      let mut last_chain_run : IndexedRun? = None
      let mut last_chain_pos : AtomPos? = None
      for atom in line.atoms {
        if atom_pos_opt(atom) is Some(p) {
          let r = line.runs[atom.run_idx]
          if r.flow_chain_id == chain_id {
            last_chain_run = Some(r)
            last_chain_pos = Some(p)
          }
        }
      }
      if last_chain_run is Some(c_run) &&
        last_chain_pos is Some(c_pos) &&
        has_external_later_in_chain(chain_id, c_run.run_order) {
        let comp_tj = net_dx *
          1000.0 /
          (c_run.horizontal_scaling * c_run.font_size_local)
        let pkey = c_pos.key()
        let prev_post = post_map.get(pkey).map(p => p.1).unwrap_or(0.0)
        post_map[pkey] = (c_pos, prev_post + comp_tj)
      }
    }
    // Compute updated bounding box across the requested slice (including any
    // untouched prefix/suffix atoms within `slice`)
    let narrowed_old_box = if a_lo < a_hi {
      slice_bbox_of_atoms(line, a_lo, a_hi)
    } else {
      slice.slice_bbox
    }
    let mut new_bbox = compute_updated_bbox(
      line, anchor_run, narrowed_old_box, new_advance_local_x, effective_font_size,
    )
    if slice.atom_start < a_lo {
      new_bbox = rect_union(
        new_bbox,
        slice_bbox_of_atoms(line, slice.atom_start, a_lo),
      )
    }
    if a_hi < slice.atom_end {
      let suffix_box = slice_bbox_of_atoms(line, a_hi, slice.atom_end)
      let shifted_suffix = @geometry.PdfRectangle::{
        min_x: suffix_box.min_x + cos_a * delta_user_u,
        min_y: suffix_box.min_y + sin_a * delta_user_u,
        max_x: suffix_box.max_x + cos_a * delta_user_u,
        max_y: suffix_box.max_y + sin_a * delta_user_u,
      }
      new_bbox = rect_union(new_bbox, shifted_suffix)
    }
    let report = AppliedTextEdit::{
      page: edit.page,
      line_id: line.public_line.line_id,
      old_bbox: slice.slice_bbox,
      new_bbox,
      reused_original_glyphs: untouched_reused + reused_count,
      fallback_glyphs: fallback_count,
      embedded_fallback_fonts: used_fb_names,
    }
    reports_with_order.push((order, report))
    let list = prepared_by_page_stream.get_or_init(ps_key, () => [])
    list.push({
      anchor_pos,
      insert_after,
      orig_font_name: anchor_run.font_res_name,
      orig_font_size: anchor_run.font_size_local,
      effective_font_size,
      orig_character_spacing: anchor_run.character_spacing,
      orig_fill_colour: anchor_run.fill_colour,
      orig_fill_cs_op: anchor_run.fill_cs_op,
      override_fill_colour,
      orig_rendering_mode: anchor_run.rendering_mode,
      orig_line_width: anchor_run.line_width,
      orig_line_join: anchor_run.line_join,
      orig_stroke_colour: anchor_run.stroke_colour,
      orig_stroke_cs_op: anchor_run.stroke_cs_op,
      runs,
      immediate_compensate_tj,
      custom_ops: None,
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
      let consumed_map = consumed_by_page_stream.get(ps_key).unwrap_or(Map([]))
      let pre_map = pre_adj_by_page_stream.get(ps_key).unwrap_or(Map([]))
      let post_map = post_adj_by_page_stream.get(ps_key).unwrap_or(Map([]))
      rewrite_single_stream(
        doc,
        stream_idx,
        p_index.streams[stream_idx],
        p_index.all_runs,
        stream_edits,
        consumed_map,
        pre_map,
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
