///|
let max_form_xobject_depth : Int32 = 16

///|
let tj_word_space_min_thousandths : Double = -180.0

///|
let tj_column_break_thousandths : Double = -1500.0

///|
priv enum StreamOwner {
  PageRoot
  FormInvocation(
    parent_stream_idx~ : Int32,
    do_op_index~ : Int32,
    form_stream~ : @syntax.PdfStream,
  )
}

///|
priv struct IndexedStream {
  owner : StreamOwner
  mut resources : @syntax.PdfObject
  mut ops : Array[@content.PdfContentOp]
}

///|
priv struct StreamFont {
  name : @core.PdfName
  obj : @syntax.PdfObject
  parsed : @pdflite.PdfFont
  embedded_weight : Int32?
  decode : (BytesView) -> Array[Int32] raise @core.PdfError
}

///|
priv enum AtomSource {
  RealChar(op_index~ : Int32, tj_elem_index~ : Int32, start_byte~ : Int32)
  VirtualSpace(op_index~ : Int32, tj_elem_index~ : Int32)
  MergeSpace
}

///|
priv struct IndexedAtom {
  source : AtomSource
  run_idx : Int32
  utf16_start : Int32
  utf16_end : Int32
  bbox : @geometry.PdfRectangle
  advance_local_x : Double
}

///|
priv struct PendingAtom {
  source : AtomSource
  text : String
  bbox : @geometry.PdfRectangle
  baseline_pt : @geometry.Point2
  advance_local_x : Double
}

///|
priv struct IndexedRun {
  run_order : Int32
  stream_idx : Int32
  in_form : Bool
  flow_chain_id : Int32
  font_res_name : @core.PdfName
  font_obj : @syntax.PdfObject
  parsed_font : @pdflite.PdfFont
  font_profile : PdfFontStyleProfile
  intrinsic_is_bold : Bool
  intrinsic_weight : Int32
  font_size_local : Double
  user_scale : Double
  font_size_user : Double
  horizontal_scaling : Double
  character_spacing : Double
  word_spacing : Double
  rendering_mode : Int32
  line_width : Double
  line_join : Int32
  is_opaque : Bool
  fill_colour : @colour.PdfContentColour?
  fill_cs_op : (@core.PdfName, Array[Double])?
  stroke_colour : @colour.PdfContentColour?
  stroke_cs_op : (@core.PdfName, Array[Double])?
  ctm : @geometry.TransformMatrix
  start_tm : @geometry.TransformMatrix
  start_tlm : @geometry.TransformMatrix
  bbox : @geometry.PdfRectangle
  baseline_origin : @geometry.Point2
  baseline_angle_rad : Double
  status : EditabilityStatus
  text : String
  first_op : Int32
  last_op : Int32
  atoms : Array[PendingAtom]
}

///|
priv struct IndexedLine {
  public_line : EditableTextLine
  stream_idx : Int32
  runs : Array[IndexedRun]
  atoms : Array[IndexedAtom]
}

///|
priv struct PageIndex {
  page_number : Int32
  page : @page.PdfPage
  streams : Array[IndexedStream]
  all_runs : Array[IndexedRun]
  lines : Array[IndexedLine]
}

///|
priv struct GraphicsFrame {
  ctm : @geometry.TransformMatrix
  fill_cs : @pdflite.PdfColourSpace
  fill_colour : @colour.PdfContentColour?
  fill_cs_name : @core.PdfName?
  fill_cs_comps : Array[Double]
  stroke_cs : @pdflite.PdfColourSpace
  stroke_colour : @colour.PdfContentColour?
  stroke_cs_name : @core.PdfName?
  stroke_cs_comps : Array[Double]
  line_width : Double
  line_join : Int32
  is_opaque : Bool
}

///|
fn ctm_stroke_scale(ctm : @geometry.TransformMatrix) -> Double {
  let sy = @math.hypot(ctm.c, ctm.d)
  if sy > 0.000001 {
    sy
  } else {
    let sx = @math.hypot(ctm.a, ctm.b)
    if sx > 0.000001 {
      sx
    } else {
      1.0
    }
  }
}

///|
fn colour_to_approx_rgb(
  colour : @colour.PdfContentColour,
) -> (Double, Double, Double) {
  match colour {
    PdfContentGrey(g) => (g, g, g)
    PdfContentRGB(r, g, b) => (r, g, b)
    PdfContentCMYK(c, m, y, k) =>
      ((1.0 - c) * (1.0 - k), (1.0 - m) * (1.0 - k), (1.0 - y) * (1.0 - k))
  }
}

///|
fn colours_visually_similar(
  a : @colour.PdfContentColour?,
  b : @colour.PdfContentColour?,
) -> Bool {
  match (a, b) {
    (Some(ca), Some(cb)) => {
      let (ra, ga, ba) = colour_to_approx_rgb(ca)
      let (rb, gb, bb) = colour_to_approx_rgb(cb)
      (ra - rb).abs() <= 0.18 &&
      (ga - gb).abs() <= 0.18 &&
      (ba - bb).abs() <= 0.18
    }
    (None, None) => true
    _ => false
  }
}

///|
fn pdf_key(text : String) -> @core.PdfName {
  @core.pdf_name_of_bytes(@ascii.encode(text))
}

///|
fn rect_of_quad(box : @pdflite.PdfContentBoundingBox) -> @geometry.PdfRectangle {
  let min_x = box.x0.min(box.x1).min(box.x2).min(box.x3)
  let max_x = box.x0.max(box.x1).max(box.x2).max(box.x3)
  let min_y = box.y0.min(box.y1).min(box.y2).min(box.y3)
  let max_y = box.y0.max(box.y1).max(box.y2).max(box.y3)
  { min_x, min_y, max_x, max_y, }
}

///|
fn rect_union(
  a : @geometry.PdfRectangle,
  b : @geometry.PdfRectangle,
) -> @geometry.PdfRectangle {
  {
    min_x: a.min_x.min(b.min_x),
    min_y: a.min_y.min(b.min_y),
    max_x: a.max_x.max(b.max_x),
    max_y: a.max_y.max(b.max_y),
  }
}

///|
fn rect_area(r : @geometry.PdfRectangle) -> Double {
  let w = (r.max_x - r.min_x).max(0.0)
  let h = (r.max_y - r.min_y).max(0.0)
  w * h
}

///|
fn rect_iou(a : @geometry.PdfRectangle, b : @geometry.PdfRectangle) -> Double {
  let ix0 = a.min_x.max(b.min_x)
  let iy0 = a.min_y.max(b.min_y)
  let ix1 = a.max_x.min(b.max_x)
  let iy1 = a.max_y.min(b.max_y)
  let iw = (ix1 - ix0).max(0.0)
  let ih = (iy1 - iy0).max(0.0)
  let inter = iw * ih
  if inter <= 0.0 {
    return 0.0
  }
  let union_area = rect_area(a) + rect_area(b) - inter
  if union_area <= 0.0 {
    0.0
  } else {
    inter / union_area
  }
}

///|
fn rect_proj_range(
  r : @geometry.PdfRectangle,
  cos_a : Double,
  sin_a : Double,
) -> (Double, Double) {
  let p0 = r.min_x * cos_a + r.min_y * sin_a
  let p1 = r.max_x * cos_a + r.min_y * sin_a
  let p2 = r.max_x * cos_a + r.max_y * sin_a
  let p3 = r.min_x * cos_a + r.max_y * sin_a
  let lo = p0.min(p1).min(p2).min(p3)
  let hi = p0.max(p1).max(p2).max(p3)
  (lo, hi)
}

///|
fn angle_abs_diff(a : Double, b : Double) -> Double {
  let pi = 3.141592653589793
  let two_pi = 6.283185307179586
  let mut d = (a - b).abs()
  while d > two_pi {
    d -= two_pi
  }
  if d > pi {
    two_pi - d
  } else {
    d
  }
}

///|
fn codepoints_to_string(codepoints : ArrayView[Int32]) -> (String, Bool) {
  let sb = StringBuilder()
  let mut valid = true
  for cp in codepoints {
    if cp <= 0 {
      valid = false
    } else {
      match cp.to_char() {
        Some(ch) => sb.write_char(ch)
        None => {
          valid = false
          sb.write_char('\uFFFD')
        }
      }
    }
  }
  (sb.to_string(), valid)
}

///|
fn is_cjk_codepoint(cp : Int32) -> Bool {
  (cp >= 0x2E80 && cp <= 0x30FF) ||
  (cp >= 0x31C0 && cp <= 0x31FF) ||
  (cp >= 0x3400 && cp <= 0x9FFF) ||
  (cp >= 0xF900 && cp <= 0xFAFF) ||
  (cp >= 0xFF00 && cp <= 0xFFEF) ||
  (cp >= 0x20000 && cp <= 0x2FA1F)
}

///|
fn is_cjk_joinable_str(s : String) -> Bool {
  for ch in s {
    if is_cjk_codepoint(ch.to_int()) {
      return true
    }
  }
  false
}

///|
fn string_ends_with_space(s : String) -> Bool {
  let mut last : Char? = None
  for ch in s {
    last = Some(ch)
  }
  match last {
    Some(' ' | '\t' | '\u3000' | '\u00A0') => true
    _ => false
  }
}

///|
fn string_starts_with_space(s : String) -> Bool {
  for ch in s {
    return ch == ' ' || ch == '\t' || ch == '\u3000' || ch == '\u00A0'
  }
  false
}

///|
fn string_last_char_is_cjk(s : String) -> Bool {
  let mut last : Char? = None
  for ch in s {
    last = Some(ch)
  }
  match last {
    Some(ch) => is_cjk_codepoint(ch.to_int())
    None => false
  }
}

///|
fn string_first_char_is_cjk(s : String) -> Bool {
  for ch in s {
    return is_cjk_codepoint(ch.to_int())
  }
  false
}

///|
fn non_space_char_count(s : String) -> Int32 {
  let mut n = 0
  for ch in s {
    if ch != ' ' && ch != '\t' {
      n += 1
    }
  }
  n
}

///|
fn lookup_font_in_resources(
  doc : @pdflite.PdfDocument,
  resources : @syntax.PdfObject,
  font_name : @core.PdfName,
) -> @syntax.PdfObject? {
  guard doc.lookup_direct(pdf_key("/Font"), resources) is Some(fonts_dict) else {
    return None
  }
  match fonts_dict {
    PdfDictionary(_) =>
      match fonts_dict.lookup_immediate(font_name) {
        Some(raw) => Some(raw)
        None => doc.lookup_direct(font_name, fonts_dict)
      }
    _ => None
  }
}

///|
fn lookup_extgstate_opacity(
  doc : @pdflite.PdfDocument,
  resources : @syntax.PdfObject,
  gs_name : @core.PdfName,
  current_opaque : Bool,
) -> Bool {
  guard doc.lookup_direct(pdf_key("/ExtGState"), resources) is Some(gs_dict) &&
    doc.lookup_direct(gs_name, gs_dict) is Some(gs_obj) else {
    return current_opaque
  }
  let number_of = (key : String) => {
    match doc.lookup_direct(pdf_key(key), gs_obj) {
      Some(PdfInteger(i)) => Some(i.to_double())
      Some(PdfReal(r) | PdfExactReal(r)) => Some(r)
      _ => None
    }
  }
  let mut is_opaque_state = current_opaque
  if number_of("/ca") is Some(ca) {
    is_opaque_state = ca >= 0.99
  }
  if is_opaque_state && number_of("/CA") is Some(stroke_ca) && stroke_ca < 0.99 {
    is_opaque_state = false
  }
  if is_opaque_state {
    match doc.lookup_direct(pdf_key("/BM"), gs_obj) {
      Some(PdfNameObject(bm)) => {
        let bm_str = name_of_pdf_name(bm)
        if bm_str != "/Normal" && bm_str != "/Compatible" {
          is_opaque_state = false
        }
      }
      _ => ()
    }
  }
  is_opaque_state
}

///|
fn lookup_form_xobject(
  doc : @pdflite.PdfDocument,
  resources : @syntax.PdfObject,
  xobj_name : @core.PdfName,
) -> (Int32, @syntax.PdfStream, @syntax.PdfObject, @geometry.TransformMatrix)? {
  guard doc.lookup_direct(pdf_key("/XObject"), resources) is Some(xobjs_dict) else {
    return None
  }
  guard xobjs_dict is PdfDictionary(_) &&
    xobjs_dict.lookup_immediate(xobj_name) is Some(PdfIndirect(obj_num)) else {
    return None
  }
  guard doc.direct(PdfIndirect(obj_num)) is PdfStreamObject(stream) else {
    return None
  }
  guard doc.lookup_direct(pdf_key("/Subtype"), stream.dictionary)
    is Some(PdfNameObject(subtype)) &&
    subtype == pdf_key("/Form") else {
    return None
  }
  let form_resources = match
    doc.lookup_direct(pdf_key("/Resources"), stream.dictionary) {
    Some(res) => res
    None => resources
  }
  let number_of = (obj : @syntax.PdfObject) => {
    match doc.direct(obj) {
      PdfInteger(i) => Some(i.to_double())
      PdfReal(r) | PdfExactReal(r) => Some(r)
      _ => None
    }
  }
  let form_matrix = match
    doc.lookup_direct(pdf_key("/Matrix"), stream.dictionary) {
    Some(PdfArray([a, b, c, d, e, f])) =>
      match
        (
          number_of(a),
          number_of(b),
          number_of(c),
          number_of(d),
          number_of(e),
          number_of(f),
        ) {
        (Some(a), Some(b), Some(c), Some(d), Some(e), Some(f)) =>
          @geometry.TransformMatrix::{ a, b, c, d, e, f, }
        _ => @geometry.transform_identity_matrix
      }
    _ => @geometry.transform_identity_matrix
  }
  Some((obj_num, stream, form_resources, form_matrix))
}

///|
fn place_single_char(
  font : @pdflite.PdfFont,
  charcode : Int32,
  byte_len : Int32,
  ctm : @geometry.TransformMatrix,
  text_matrix : @geometry.TransformMatrix,
  font_size : Double,
  horizontal_scaling : Double,
  character_spacing : Double,
  word_spacing : Double,
  rise : Double,
) -> (
  @geometry.PdfRectangle,
  @geometry.Point2,
  Double,
  @geometry.TransformMatrix,
) {
  let divisor = match font {
    PdfFontSimple({ fonttype: PdfType3(_), .. }) => 1.0
    _ => 1000.0
  }
  let extra = font.content_extra_metrics()
  let ascent = extra.0 / divisor
  let descent = extra.1 / divisor
  let vertical = font.content_is_vertical()
  let w_triple = font.content_width_of_charcode(charcode)
  let width_em = w_triple.0 / divisor
  let pvx = w_triple.1 / divisor
  let pvy = w_triple.2 / divisor
  let params = @geometry.TransformMatrix::{
    a: font_size * horizontal_scaling,
    b: 0.0,
    c: 0.0,
    d: font_size,
    e: 0.0,
    f: rise,
  }
  let render_m = @geometry.transform_matrix_compose(
    ctm,
    @geometry.transform_matrix_compose(text_matrix, params),
  )
  let p0 = render_m.apply(@geometry.point2(pvx, descent - pvy))
  let p1 = render_m.apply(@geometry.point2(pvx, ascent - pvy))
  let p2 = render_m.apply(@geometry.point2(width_em + pvx, ascent - pvy))
  let p3 = render_m.apply(@geometry.point2(width_em + pvx, descent - pvy))
  let bbox = rect_of_quad({
    x0: p0.x,
    y0: p0.y,
    x1: p1.x,
    y1: p1.y,
    x2: p2.x,
    y2: p2.y,
    x3: p3.x,
    y3: p3.y,
  })
  let baseline_pt = render_m.apply(@geometry.point2(0.0, 0.0))
  let (adv_x, adv_y) = if vertical {
    (0.0, width_em * font_size + character_spacing + word_spacing)
  } else {
    let ws = if byte_len == 1 && charcode == 32 { word_spacing } else { 0.0 }
    ((width_em * font_size + character_spacing + ws) * horizontal_scaling, 0.0)
  }
  let next_tm = @geometry.transform_matrix_compose(
    text_matrix,
    @geometry.transform_translate(adv_x, adv_y),
  )
  (bbox, baseline_pt, adv_x, next_tm)
}

///|
fn flush_pending_run(
  runs : Array[IndexedRun],
  stream_idx : Int32,
  in_form : Bool,
  flow_chain_id : Int32,
  active_font : StreamFont?,
  font_size_local : Double,
  horizontal_scaling : Double,
  character_spacing : Double,
  word_spacing : Double,
  rendering_mode : Int32,
  line_width : Double,
  line_join : Int32,
  is_opaque : Bool,
  fill_colour : @colour.PdfContentColour?,
  fill_cs_op : (@core.PdfName, Array[Double])?,
  stroke_colour : @colour.PdfContentColour?,
  stroke_cs_op : (@core.PdfName, Array[Double])?,
  ctm : @geometry.TransformMatrix,
  line_start_tm : @geometry.TransformMatrix,
  line_start_tlm : @geometry.TransformMatrix,
  unmapped_seen : Bool,
  pending : Array[PendingAtom],
) -> Unit {
  if pending.is_empty() {
    return
  }
  guard active_font
    is Some({ name: f_name, obj: f_obj, parsed: font, embedded_weight, .. }) else {
    pending.clear()
    return
  }
  let sb = StringBuilder()
  let mut bbox = pending[0].bbox
  for item in pending {
    sb.write_string(item.text)
    bbox = rect_union(bbox, item.bbox)
  }
  let full_text = sb.to_string()
  if full_text.is_empty() {
    pending.clear()
    return
  }
  let combined = @geometry.transform_matrix_compose(ctm, line_start_tm)
  let det = combined.a * combined.d - combined.b * combined.c
  let unit_x = @math.hypot(combined.a, combined.b)
  let unit_y = @math.hypot(combined.c, combined.d)
  let user_scale = if unit_y > 0.000001 { unit_y } else { unit_x.max(1.0) }
  let font_size_user = font_size_local.abs() * user_scale
  let baseline_angle_rad = @math.atan2(combined.b, combined.a)
  let status = match font {
    PdfFontSimple({ fonttype: PdfType3(_), .. }) => ReadOnlyType3Font
    _ =>
      if font.content_is_vertical() ||
        det.abs() < 0.000001 ||
        font_size_local <= 0.0 ||
        horizontal_scaling <= 0.0 {
        ReadOnlyVerticalOrDegenerateMatrix
      } else if unmapped_seen {
        ReadOnlyUnmappedEncoding
      } else {
        Editable
      }
  }
  let first_op = match pending[0].source {
    RealChar(op_index~, ..) | VirtualSpace(op_index~, ..) => op_index
    MergeSpace => 0
  }
  let last_op = match pending[pending.length() - 1].source {
    RealChar(op_index~, ..) | VirtualSpace(op_index~, ..) => op_index
    MergeSpace => first_op
  }
  let intrinsic_profile = build_font_style_profile(
    font,
    full_text,
    embedded_weight~,
  )
  let base_name_weight = intrinsic_profile.font_weight()
  let intrinsic_weight = match embedded_weight {
    Some(w) =>
      if base_name_weight >= 600 || w >= 600 {
        base_name_weight.max(w)
      } else if base_name_weight != 400 {
        base_name_weight
      } else {
        w
      }
    None => base_name_weight
  }
  let stroke_user = line_width * ctm_stroke_scale(ctm)
  let run_synthetic_bold = (rendering_mode == 2 || rendering_mode == 6) &&
    line_width > 0.0 &&
    stroke_user <= font_size_user * 0.25 &&
    colours_visually_similar(fill_colour, stroke_colour)
  let font_profile = if run_synthetic_bold && !intrinsic_profile.is_bold {
    { ..intrinsic_profile, is_bold: true, }
  } else {
    intrinsic_profile
  }
  let run_order = runs.length()
  runs.push({
    run_order,
    stream_idx,
    in_form,
    flow_chain_id,
    font_res_name: f_name,
    font_obj: f_obj,
    parsed_font: font,
    font_profile,
    intrinsic_is_bold: intrinsic_profile.is_bold,
    intrinsic_weight,
    font_size_local,
    user_scale,
    font_size_user,
    horizontal_scaling,
    character_spacing,
    word_spacing,
    rendering_mode,
    line_width,
    line_join,
    is_opaque,
    fill_colour,
    fill_cs_op,
    stroke_colour,
    stroke_cs_op,
    ctm,
    start_tm: line_start_tm,
    start_tlm: line_start_tlm,
    bbox,
    baseline_origin: pending[0].baseline_pt,
    baseline_angle_rad,
    status,
    text: full_text,
    first_op,
    last_op,
    atoms: pending.copy(),
  })
  pending.clear()
}

///|
fn index_stream_recursive(
  doc : @pdflite.PdfDocument,
  streams : Array[IndexedStream],
  runs : Array[IndexedRun],
  owner : StreamOwner,
  resources : @syntax.PdfObject,
  raw_stream_objs : ArrayView[@syntax.PdfObject],
  initial_ctm : @geometry.TransformMatrix,
  initial_cs : @pdflite.PdfColourSpace,
  initial_fill : @colour.PdfContentColour?,
  initial_cs_name : @core.PdfName?,
  initial_cs_comps : Array[Double],
  initial_stroke_cs : @pdflite.PdfColourSpace,
  initial_stroke : @colour.PdfContentColour?,
  initial_stroke_cs_name : @core.PdfName?,
  initial_stroke_cs_comps : Array[Double],
  initial_line_width : Double,
  initial_line_join : Int32,
  initial_is_opaque : Bool,
  depth : Int32,
  flow_counter : Ref[Int32],
  window? : (Int32, Int32, Int32),
) -> Unit raise @core.PdfError {
  let ops = doc.parse_content_ops_with_resources(resources, raw_stream_objs)
  // Keep the serialized precision used by renderers. If serialization changed
  // operator boundaries, index the whole page instead.
  let (first, stop) = match window {
    Some((start, tail, count)) if ops.length() == count => (start, count - tail)
    _ => (0, ops.length())
  }
  let stream_idx = streams.length()
  let in_form = !(owner is PageRoot)
  streams.push({ owner, resources, ops, })
  let gstack : Array[GraphicsFrame] = []
  let mut ctm = initial_ctm
  let mut fill_cs = initial_cs
  let mut fill_colour = initial_fill
  let mut fill_cs_name = initial_cs_name
  let mut fill_cs_comps = initial_cs_comps
  let mut stroke_cs = initial_stroke_cs
  let mut stroke_colour = initial_stroke
  let mut stroke_cs_name = initial_stroke_cs_name
  let mut stroke_cs_comps = initial_stroke_cs_comps
  let mut line_width = initial_line_width
  let mut line_join = initial_line_join
  let mut is_opaque = initial_is_opaque
  let mut text_state = @pdflite.pdf_content_initial_operator_state(
      0.0, 0.0, 1000.0, 1000.0,
    ).text_state
  let mut active_font : StreamFont? = None
  let font_cache : Map[Bytes, StreamFont?] = Map([])
  let pending : Array[PendingAtom] = []
  let mut line_start_tm = @geometry.transform_identity_matrix
  let mut line_start_tlm = @geometry.transform_identity_matrix
  let mut line_unmapped = false
  let mut current_flow_id = flow_counter.val
  let flush = () => {
    let cs_op = match fill_cs_name {
      Some(n) if !fill_cs_comps.is_empty() => Some((n, fill_cs_comps.copy()))
      _ => None
    }
    let stroke_op = match stroke_cs_name {
      Some(n) if !stroke_cs_comps.is_empty() =>
        Some((n, stroke_cs_comps.copy()))
      _ => None
    }
    flush_pending_run(
      runs,
      stream_idx,
      in_form,
      current_flow_id,
      active_font,
      text_state.font_size,
      text_state.horizontal_scaling,
      text_state.character_spacing,
      text_state.word_spacing,
      text_state.rendering_mode,
      line_width,
      line_join,
      is_opaque,
      fill_colour,
      cs_op,
      stroke_colour,
      stroke_op,
      ctm,
      line_start_tm,
      line_start_tlm,
      line_unmapped,
      pending,
    )
    line_unmapped = false
  }
  let break_flow = () => {
    flush()
    flow_counter.val += 1
    current_flow_id = flow_counter.val
  }
  let push_string_bytes = (
    op_index : Int32,
    tj_elem_index : Int32,
    bytes : Bytes,
  ) => {
    guard active_font is Some({ parsed: font, decode, .. }) else { return }
    let spans = font.text_charcode_spans(bytes) catch {
      _ => {
        if pending.is_empty() {
          line_start_tm = text_state.text_matrix
          line_start_tlm = text_state.line_matrix
        }
        line_unmapped = true
        return
      }
    }
    for span in spans {
      if pending.is_empty() {
        line_start_tm = text_state.text_matrix
        line_start_tlm = text_state.line_matrix
      }
      let slice = bytes[span.start_byte:span.end_byte]
      let (decoded, ok) = try decode(slice) catch {
        _ => ("", false)
      } noraise {
        cps =>
          if cps.is_empty() && slice.length() > 0 {
            ("\uFFFD", false)
          } else {
            codepoints_to_string(cps)
          }
      }
      if !ok {
        line_unmapped = true
      }
      let (bbox, baseline_pt, adv_x, next_tm) = place_single_char(
        font,
        span.charcode,
        span.end_byte - span.start_byte,
        ctm,
        text_state.text_matrix,
        text_state.font_size,
        text_state.horizontal_scaling,
        text_state.character_spacing,
        text_state.word_spacing,
        text_state.rise,
      )
      text_state = { ..text_state, text_matrix: next_tm, }
      pending.push({
        source: RealChar(op_index~, tj_elem_index~, start_byte=span.start_byte),
        text: decoded,
        bbox,
        baseline_pt,
        advance_local_x: adv_x,
      })
    }
  }
  let apply_tj_adjustment = (
    font : StreamFont,
    vertical : Bool,
    op_index : Int32,
    elem_idx : Int32,
    elements : ArrayView[@syntax.PdfObject],
    adj : Double,
  ) => {
    let (dx, dy) = if vertical {
      (0.0, -adj / 1000.0 * text_state.font_size)
    } else {
      (
        -adj / 1000.0 * text_state.horizontal_scaling * text_state.font_size,
        0.0,
      )
    }
    if !vertical && adj < tj_column_break_thousandths {
      // Large horizontal jump (> 1.5em): split column without breaking flow_chain_id
      flush()
      text_state = {
        ..text_state,
        text_matrix: @geometry.transform_matrix_compose(
          text_state.text_matrix,
          @geometry.transform_translate(dx, dy),
        ),
      }
    } else if !vertical &&
      adj <= tj_word_space_min_thousandths &&
      !pending.is_empty() {
      let mut next_str : Bytes? = None
      for look in (elem_idx + 1)..<elements.length() {
        match elements[look] {
          PdfString(b) if b.length() > 0 => {
            next_str = Some(b)
            break
          }
          PdfReal(a) | PdfExactReal(a) if a < tj_column_break_thousandths =>
            break
          PdfInteger(a) if a.to_double() < tj_column_break_thousandths => break
          _ => ()
        }
      }
      if next_str is None {
        flush()
        text_state = {
          ..text_state,
          text_matrix: @geometry.transform_matrix_compose(
            text_state.text_matrix,
            @geometry.transform_translate(dx, dy),
          ),
        }
      } else {
        let prev_text = pending[pending.length() - 1].text
        let next_cjk = match next_str {
          Some(nb) =>
            try (font.decode)(nb) catch {
              _ => false
            } noraise {
              cps => is_cjk_joinable_str(codepoints_to_string(cps).0)
            }
          None => false
        }
        let emit_virtual_space = !(is_cjk_joinable_str(prev_text) && next_cjk)
        let before_pt = @geometry.transform_matrix_compose(
          ctm,
          text_state.text_matrix,
        ).apply(@geometry.point2(0.0, 0.0))
        let next_tm = @geometry.transform_matrix_compose(
          text_state.text_matrix,
          @geometry.transform_translate(dx, dy),
        )
        let after_pt = @geometry.transform_matrix_compose(ctm, next_tm).apply(
          @geometry.point2(0.0, 0.0),
        )
        text_state = { ..text_state, text_matrix: next_tm, }
        if emit_virtual_space {
          let last_box = pending[pending.length() - 1].bbox
          let sp_box = @geometry.PdfRectangle::{
            min_x: before_pt.x.min(after_pt.x),
            min_y: last_box.min_y,
            max_x: before_pt.x.max(after_pt.x),
            max_y: last_box.max_y,
          }
          pending.push({
            source: VirtualSpace(op_index~, tj_elem_index=elem_idx),
            text: " ",
            bbox: sp_box,
            baseline_pt: before_pt,
            advance_local_x: dx,
          })
        }
      }
    } else {
      text_state = {
        ..text_state,
        text_matrix: @geometry.transform_matrix_compose(
          text_state.text_matrix,
          @geometry.transform_translate(dx, dy),
        ),
      }
    }
  }
  for op_index, op in ops {
    if op_index >= stop {
      break
    }
    // Replay state changes before the block, without decoding unrelated glyphs.
    if op_index < first && op is (Op_Tj(_) | Op_TJ(_)) {
      continue
    }
    match op {
      Op_q => {
        flush()
        gstack.push({
          ctm,
          fill_cs,
          fill_colour,
          fill_cs_name,
          fill_cs_comps: fill_cs_comps.copy(),
          stroke_cs,
          stroke_colour,
          stroke_cs_name,
          stroke_cs_comps: stroke_cs_comps.copy(),
          line_width,
          line_join,
          is_opaque,
        })
      }
      Op_Q => {
        flush()
        if gstack.pop() is Some(saved) {
          ctm = saved.ctm
          fill_cs = saved.fill_cs
          fill_colour = saved.fill_colour
          fill_cs_name = saved.fill_cs_name
          fill_cs_comps = saved.fill_cs_comps
          stroke_cs = saved.stroke_cs
          stroke_colour = saved.stroke_colour
          stroke_cs_name = saved.stroke_cs_name
          stroke_cs_comps = saved.stroke_cs_comps
          line_width = saved.line_width
          line_join = saved.line_join
          is_opaque = saved.is_opaque
        }
      }
      Op_gs(gs_name) => {
        flush()
        is_opaque = lookup_extgstate_opacity(doc, resources, gs_name, is_opaque)
      }
      Op_w(w) => {
        flush()
        line_width = w.max(0.0)
      }
      Op_j(j) => {
        flush()
        line_join = j
      }
      Op_cm(m) => {
        break_flow()
        ctm = @geometry.transform_matrix_compose(ctm, m)
      }
      Op_G(grey) => {
        flush()
        stroke_cs = lookup_default_device_cs(
          doc,
          resources,
          "/DefaultGray",
          PdfDeviceGray,
        )
        stroke_colour = eval_colour_in_space(doc, stroke_cs, [grey], 0)
        stroke_cs_name = None
        stroke_cs_comps = []
      }
      Op_RG(r, g, b) => {
        flush()
        stroke_cs = lookup_default_device_cs(
          doc,
          resources,
          "/DefaultRGB",
          PdfDeviceRGB,
        )
        stroke_colour = eval_colour_in_space(doc, stroke_cs, [r, g, b], 0)
        stroke_cs_name = None
        stroke_cs_comps = []
      }
      Op_K(c, m, y, k) => {
        flush()
        stroke_cs = lookup_default_device_cs(
          doc,
          resources,
          "/DefaultCMYK",
          PdfDeviceCMYK,
        )
        stroke_colour = eval_colour_in_space(doc, stroke_cs, [c, m, y, k], 0)
        stroke_cs_name = None
        stroke_cs_comps = []
      }
      Op_CS(cs_name) => {
        flush()
        stroke_cs = resolve_named_colourspace(doc, resources, cs_name)
        stroke_colour = initial_colour_of_space(doc, stroke_cs)
        stroke_cs_name = Some(cs_name)
        stroke_cs_comps = []
      }
      Op_SC(comps) | Op_SCN(comps) => {
        flush()
        stroke_colour = eval_colour_in_space(doc, stroke_cs, comps, 0)
        stroke_cs_comps = comps.copy()
      }
      Op_SCNName(_, comps) => {
        flush()
        stroke_colour = eval_pattern_colour_in_space(doc, stroke_cs, comps)
        stroke_cs_comps = []
      }
      Op_g(grey) => {
        flush()
        fill_cs = lookup_default_device_cs(
          doc,
          resources,
          "/DefaultGray",
          PdfDeviceGray,
        )
        fill_colour = eval_colour_in_space(doc, fill_cs, [grey], 0)
        fill_cs_name = None
        fill_cs_comps = []
      }
      Op_rg(r, g, b) => {
        flush()
        fill_cs = lookup_default_device_cs(
          doc,
          resources,
          "/DefaultRGB",
          PdfDeviceRGB,
        )
        fill_colour = eval_colour_in_space(doc, fill_cs, [r, g, b], 0)
        fill_cs_name = None
        fill_cs_comps = []
      }
      Op_k(c, m, y, k) => {
        flush()
        fill_cs = lookup_default_device_cs(
          doc,
          resources,
          "/DefaultCMYK",
          PdfDeviceCMYK,
        )
        fill_colour = eval_colour_in_space(doc, fill_cs, [c, m, y, k], 0)
        fill_cs_name = None
        fill_cs_comps = []
      }
      Op_cs(cs_name) => {
        flush()
        fill_cs = resolve_named_colourspace(doc, resources, cs_name)
        fill_colour = initial_colour_of_space(doc, fill_cs)
        fill_cs_name = Some(cs_name)
        fill_cs_comps = []
      }
      Op_sc(comps) | Op_scn(comps) => {
        flush()
        fill_colour = eval_colour_in_space(doc, fill_cs, comps, 0)
        fill_cs_comps = comps.copy()
      }
      Op_scnName(_, comps) => {
        flush()
        fill_colour = eval_pattern_colour_in_space(doc, fill_cs, comps)
        fill_cs_comps = []
      }
      Op_BT | Op_ET | Op_Tm(_) | Op_Td(_, _) | Op_TD(_, _) | Op_Tstar => {
        break_flow()
        text_state = text_state.content_apply_text_state_op(op)
      }
      Op_Tc(_) | Op_Tw(_) | Op_Tz(_) | Op_TL(_) | Op_Tr(_) | Op_Ts(_) => {
        flush()
        text_state = text_state.content_apply_text_state_op(op)
      }
      Op_Tf(font_name, _) => {
        flush()
        text_state = text_state.content_apply_text_state_op(op)
        active_font = font_cache.get_or_init(font_name.bytes(), () => {
          guard lookup_font_in_resources(doc, resources, font_name) is Some(obj) else {
            return None
          }
          let parsed = doc.read_font(obj) catch { _ => return None }
          Some({
            name: font_name,
            obj,
            parsed,
            embedded_weight: doc.read_font_weight(obj),
            decode: parsed.text_extractor().codepoint_decoder(),
          })
        })
      }
      Op_Tj(bytes) => push_string_bytes(op_index, -1, bytes)
      Op_quote(bytes) => {
        break_flow()
        text_state = text_state.content_apply_text_state_op(Op_Tstar)
        push_string_bytes(op_index, -1, bytes)
      }
      Op_double_quote(aw, ac, bytes) => {
        break_flow()
        text_state = text_state
          .content_apply_text_state_op(Op_Tw(aw))
          .content_apply_text_state_op(Op_Tc(ac))
          .content_apply_text_state_op(Op_Tstar)
        push_string_bytes(op_index, -1, bytes)
      }
      Op_TJ(PdfArray(elements)) => {
        guard active_font is Some(font) else { continue }
        let vertical = font.parsed.content_is_vertical()
        for elem_idx, elem in elements {
          match elem {
            PdfString(bytes) => push_string_bytes(op_index, elem_idx, bytes)
            PdfReal(adj) | PdfExactReal(adj) =>
              apply_tj_adjustment(
                font, vertical, op_index, elem_idx, elements, adj,
              )
            PdfInteger(int_adj) =>
              apply_tj_adjustment(
                font,
                vertical,
                op_index,
                elem_idx,
                elements,
                int_adj.to_double(),
              )
            _ => ()
          }
        }
      }
      Op_Do(xobj_name) => {
        flush()
        if depth < max_form_xobject_depth {
          if lookup_form_xobject(doc, resources, xobj_name)
            is Some((obj_num, form_stream, form_resources, form_matrix)) {
            let form_ctm = @geometry.transform_matrix_compose(ctm, form_matrix)
            flow_counter.val += 1
            index_stream_recursive(
              doc,
              streams,
              runs,
              FormInvocation(
                parent_stream_idx=stream_idx,
                do_op_index=op_index,
                form_stream~,
              ),
              form_resources,
              [PdfIndirect(obj_num)],
              form_ctm,
              fill_cs,
              fill_colour,
              fill_cs_name,
              fill_cs_comps.copy(),
              stroke_cs,
              stroke_colour,
              stroke_cs_name,
              stroke_cs_comps.copy(),
              line_width,
              line_join,
              is_opaque,
              depth + 1,
              flow_counter,
            )
            flow_counter.val += 1
            current_flow_id = flow_counter.val
          }
        }
      }
      _ => ()
    }
  }
  flush()
}

///|
priv struct BaselineBand {
  anchor : IndexedRun
  runs : Array[IndexedRun]
}

///|
fn materialize_visual_line_group(
  page_number : Int32,
  group : Array[IndexedRun],
) -> (Int32, IndexedLine) {
  let first_run = group[0]
  let cos_a = @math.cos(first_run.baseline_angle_rad)
  let sin_a = @math.sin(first_run.baseline_angle_rad)
  let atoms : Array[IndexedAtom] = []
  let sb = StringBuilder()
  let mut utf16_pos = 0
  let mut bbox = first_run.bbox
  let mut first_op = first_run.first_op
  let mut last_op = first_run.last_op
  let score_dom = (r : IndexedRun) => {
    let c = non_space_char_count(r.text)
    if c > 0 && !r.font_profile.is_monospace {
      c + 1000
    } else {
      c
    }
  }
  let mut dominant_idx = 0
  let mut dominant_score = score_dom(first_run)
  for r_idx, run in group {
    if r_idx > 0 {
      let prev = group[r_idx - 1]
      let (_, prev_max_u) = rect_proj_range(prev.bbox, cos_a, sin_a)
      let (next_min_u, _) = rect_proj_range(run.bbox, cos_a, sin_a)
      let gap = next_min_u - prev_max_u
      let max_fs = prev.font_size_user.max(run.font_size_user)
      if !string_ends_with_space(prev.text) &&
        !string_starts_with_space(run.text) {
        let prev_cjk = string_last_char_is_cjk(prev.text)
        let next_cjk = string_first_char_is_cjk(run.text)
        let sp_threshold = if prev_cjk && next_cjk {
          max_fs * 0.45
        } else if prev_cjk || next_cjk {
          max_fs * 0.35
        } else {
          max_fs * 0.16
        }
        if gap >= sp_threshold {
          let sp_start = utf16_pos
          let sp_end = sp_start + 1
          utf16_pos = sp_end
          sb.write_string(" ")
          let sp_box = @geometry.PdfRectangle::{
            min_x: prev.bbox.max_x.min(run.bbox.min_x),
            min_y: prev.bbox.min_y.min(run.bbox.min_y),
            max_x: prev.bbox.max_x.max(run.bbox.min_x),
            max_y: prev.bbox.max_y.max(run.bbox.max_y),
          }
          bbox = rect_union(bbox, sp_box)
          let sp_run_idx = if prev.font_profile.is_monospace &&
            !run.font_profile.is_monospace {
            r_idx
          } else {
            r_idx - 1
          }
          atoms.push({
            source: MergeSpace,
            run_idx: sp_run_idx,
            utf16_start: sp_start,
            utf16_end: sp_end,
            bbox: sp_box,
            advance_local_x: 0.0,
          })
        }
      }
      let sc = score_dom(run)
      if sc > dominant_score {
        dominant_score = sc
        dominant_idx = r_idx
      }
    }
    bbox = rect_union(bbox, run.bbox)
    if run.first_op < first_op {
      first_op = run.first_op
    }
    if run.last_op > last_op {
      last_op = run.last_op
    }
    for patom in run.atoms {
      let start = utf16_pos
      let end = start + patom.text.length()
      utf16_pos = end
      sb.write_string(patom.text)
      atoms.push({
        source: patom.source,
        run_idx: r_idx,
        utf16_start: start,
        utf16_end: end,
        bbox: patom.bbox,
        advance_local_x: patom.advance_local_x,
      })
    }
  }
  let full_text = sb.to_string()
  let dom = group[dominant_idx]
  // Combined font profile reflects CJK presence across the whole merged visual line
  let merged_profile = if string_has_cjk_codepoint(full_text) &&
    !dom.font_profile.is_cjk {
    { ..dom.font_profile, is_cjk: true, }
  } else {
    dom.font_profile
  }
  let placeholder_line = EditableTextLine::{
    page: page_number,
    line_id: "",
    bbox,
    baseline_origin: first_run.baseline_origin,
    baseline_angle_rad: first_run.baseline_angle_rad,
    text: full_text,
    font_size_user: dom.font_size_user,
    font_profile: merged_profile,
    fill_colour: dom.fill_colour,
    in_form_xobject: first_run.in_form,
    status: first_run.status,
  }
  (
    first_run.run_order,
    {
      public_line: placeholder_line,
      stream_idx: first_run.stream_idx,
      runs: group,
      atoms,
    },
  )
}

///|
fn merge_runs_into_visual_lines(
  page_number : Int32,
  raw_runs : Array[IndexedRun],
) -> Array[IndexedLine] {
  if raw_runs.is_empty() {
    return []
  }
  let ordered_groups : Array[(Int32, IndexedLine)] = []
  let bands : Array[BaselineBand] = []
  let angle_tolerance = 0.035
  for run in raw_runs {
    if !(run.status is Editable) {
      ordered_groups.push(materialize_visual_line_group(page_number, [run]))
      continue
    }
    let mut matched_band : Int32? = None
    for b_idx, band in bands {
      let anchor = band.anchor
      if anchor.stream_idx != run.stream_idx || anchor.in_form != run.in_form {
        continue
      }
      if angle_abs_diff(anchor.baseline_angle_rad, run.baseline_angle_rad) >
        angle_tolerance {
        continue
      }
      // Group runs by shared baseline only (as pdfminer and MuPDF do): a font
      // size, family, or colour change starts a new styled span, never a new
      // line. The tolerance scales with the SMALLER run so baseline-shifted
      // superscripts and subscripts stay out of the line instead of being
      // flattened onto the prose baseline when the line is rewritten.
      let min_fs = anchor.font_size_user.min(run.font_size_user)
      if min_fs <= 0.0 {
        continue
      }
      let cos_a = @math.cos(anchor.baseline_angle_rad)
      let sin_a = @math.sin(anchor.baseline_angle_rad)
      let dx = run.baseline_origin.x - anchor.baseline_origin.x
      let dy = run.baseline_origin.y - anchor.baseline_origin.y
      let perp = (-dx * sin_a + dy * cos_a).abs()
      if perp <= min_fs * 0.25 {
        matched_band = Some(b_idx)
        break
      }
    }
    match matched_band {
      Some(b_idx) => bands[b_idx].runs.push(run)
      None => bands.push({ anchor: run, runs: [run], })
    }
  }
  for band in bands {
    let angle = band.anchor.baseline_angle_rad
    let cos_a = @math.cos(angle)
    let sin_a = @math.sin(angle)
    let band_orders : Map[Int32, Bool] = Map([])
    for r in band.runs {
      band_orders[r.run_order] = true
    }
    let sorted = band.runs.copy()
    sorted.sort_by((a, b) => {
      let (a_lo, _) = rect_proj_range(a.bbox, cos_a, sin_a)
      let (b_lo, _) = rect_proj_range(b.bbox, cos_a, sin_a)
      let c = a_lo - b_lo
      if c < -0.01 {
        -1
      } else if c > 0.01 {
        1
      } else {
        a.run_order.compare(b.run_order)
      }
    })
    let mut cur_group : Array[IndexedRun] = [sorted[0]]
    let (first_lo, first_hi) = rect_proj_range(sorted[0].bbox, cos_a, sin_a)
    let mut prev_min_u = first_lo
    let mut prev_max_u = first_hi
    let mut group_max_u = first_hi
    for idx in 1..<sorted.length() {
      let cand = sorted[idx]
      let prev = cur_group[cur_group.length() - 1]
      let (cand_min_u, cand_max_u) = rect_proj_range(cand.bbox, cos_a, sin_a)
      let max_fs = prev.font_size_user.max(cand.font_size_user)
      let min_fs = prev.font_size_user.min(cand.font_size_user)
      let prev_span = (prev_max_u - prev_min_u).max(0.0)
      let not_overstrike = prev_span <= 0.01 ||
        cand_min_u >= prev_min_u + prev_span * 0.45
      let gap = cand_min_u - group_max_u
      let y_lo = prev.bbox.min_y.min(cand.bbox.min_y)
      let y_hi = prev.bbox.max_y.max(cand.bbox.max_y)
      let has_intervening = raw_runs
        .iter()
        .any(other => {
          !band_orders.contains(other.run_order) &&
          other.stream_idx == prev.stream_idx &&
          other.in_form == prev.in_form &&
          other.bbox.max_y > y_lo + 0.5 &&
          other.bbox.min_y < y_hi - 0.5 &&
          ({
            let (o_lo, o_hi) = rect_proj_range(other.bbox, cos_a, sin_a)
            // Font bounds can overlap across rows. Ignore parallel text a
            // full em away, but keep shifted scripts and crossing text.
            let dx = other.baseline_origin.x - prev.baseline_origin.x
            let dy = other.baseline_origin.y - prev.baseline_origin.y
            let distance = (dy * cos_a - dx * sin_a).abs()
            o_hi > group_max_u - 0.5 &&
            o_lo < cand_min_u + 0.5 &&
            (
              distance < max_fs.max(other.font_size_user) ||
              angle_abs_diff(angle, other.baseline_angle_rad) > angle_tolerance
            )
          })
        })
      if not_overstrike &&
        !has_intervening &&
        gap >= -max_fs * 0.30 &&
        gap <= min_fs * 1.40 {
        cur_group.push(cand)
        prev_min_u = cand_min_u
        prev_max_u = cand_max_u
        if cand_max_u > group_max_u {
          group_max_u = cand_max_u
        }
      } else {
        ordered_groups.push(
          materialize_visual_line_group(page_number, cur_group),
        )
        cur_group = [cand]
        prev_min_u = cand_min_u
        prev_max_u = cand_max_u
        group_max_u = cand_max_u
      }
    }
    ordered_groups.push(materialize_visual_line_group(page_number, cur_group))
  }
  ordered_groups.sort_by((a, b) => a.0.compare(b.0))
  let out : Array[IndexedLine] = Array(capacity=ordered_groups.length())
  for line_index, pair in ordered_groups {
    let raw_line = pair.1
    let mut first_op = raw_line.runs[0].first_op
    let mut last_op = raw_line.runs[0].last_op
    for run in raw_line.runs {
      if run.first_op < first_op {
        first_op = run.first_op
      }
      if run.last_op > last_op {
        last_op = run.last_op
      }
    }
    let line_id = "p\{page_number}:s\{raw_line.stream_idx}:o\{first_op}-\{last_op}:l\{line_index}"
    out.push({ ..raw_line, public_line: { ..raw_line.public_line, line_id, }, })
  }
  out
}

///|
fn build_page_index(
  doc : @pdflite.PdfDocument,
  pages : ArrayView[@page.PdfPage],
  page_number : Int32,
) -> PageIndex raise PdfTextEditError {
  if page_number < 1 || page_number > pages.length() {
    raise PageOutOfRange(page_number)
  }
  index_page(doc, pages[page_number - 1], page_number)
}

///|
fn index_page(
  doc : @pdflite.PdfDocument,
  page : @page.PdfPage,
  page_number : Int32,
  window? : (Int32, Int32, Int32),
) -> PageIndex raise PdfTextEditError {
  let streams : Array[IndexedStream] = []
  let all_runs : Array[IndexedRun] = []
  let flow_counter = Ref::{ val: 1, }
  let root_cs = lookup_default_device_cs(
    doc,
    page.resources,
    "/DefaultGray",
    PdfDeviceGray,
  )
  let root_fill = initial_colour_of_space(doc, root_cs)
  index_stream_recursive(
    doc,
    streams,
    all_runs,
    PageRoot,
    page.resources,
    page.content,
    @geometry.transform_identity_matrix,
    root_cs,
    root_fill,
    None,
    [],
    root_cs,
    root_fill,
    None,
    [],
    1.0,
    0,
    true,
    0,
    flow_counter,
    window?,
  ) catch {
    err => raise Pdf(err)
  }
  let lines = merge_runs_into_visual_lines(page_number, all_runs)
  { page_number, page, streams, all_runs, lines, }
}

///|
priv struct ResolvedLineSlice {
  line_idx : Int32
  atom_start : Int32
  atom_end : Int32
  slice_bbox : @geometry.PdfRectangle
}

///|
fn slice_bbox_of_atoms(
  line : IndexedLine,
  atom_start : Int32,
  atom_end : Int32,
) -> @geometry.PdfRectangle {
  if atom_start >= atom_end || atom_start >= line.atoms.length() {
    return line.public_line.bbox
  }
  let mut b = line.atoms[atom_start].bbox
  for i in (atom_start + 1)..<atom_end {
    b = rect_union(b, line.atoms[i].bbox)
  }
  b
}

///|
fn atom_range_for_utf16(
  line : IndexedLine,
  utf16_start : Int32,
  utf16_end : Int32,
) -> (Int32, Int32)? {
  let total_len = line.public_line.text.length()
  if utf16_start < 0 || utf16_end < utf16_start || utf16_end > total_len {
    return None
  }
  if utf16_start == utf16_end {
    for i, atom in line.atoms {
      if atom.utf16_start == utf16_start {
        return Some((i, i))
      }
    }
    if utf16_start == total_len {
      return Some((line.atoms.length(), line.atoms.length()))
    }
    return None
  }
  let mut start_atom : Int32? = None
  let mut end_atom : Int32? = None
  for i, atom in line.atoms {
    if atom.utf16_start == utf16_start && start_atom is None {
      start_atom = Some(i)
    }
    if atom.utf16_end == utf16_end {
      end_atom = Some(i + 1)
    }
  }
  match (start_atom, end_atom) {
    (Some(s), Some(e)) if s <= e => Some((s, e))
    _ => None
  }
}

///|
fn find_substring_utf16_offsets(
  haystack : String,
  needle : String,
) -> Array[(Int32, Int32)] {
  let matches : Array[(Int32, Int32)] = []
  let hlen = haystack.length()
  let nlen = needle.length()
  if nlen == 0 || nlen > hlen {
    return matches
  }
  for start in 0..<=(hlen - nlen) {
    let mut ok = true
    for j in 0..<nlen {
      if haystack[start + j] != needle[j] {
        ok = false
        break
      }
    }
    if ok {
      matches.push((start, start + nlen))
    }
  }
  matches
}

///|
fn resolve_slice_in_page(
  index : PageIndex,
  target : TextEditTarget,
  expected_text : String,
) -> ResolvedLineSlice raise PdfTextEditError {
  match target {
    ByLineId(line_id~, char_range~) => {
      let mut found_idx : Int32? = None
      for i, line in index.lines {
        if line.public_line.line_id == line_id {
          found_idx = Some(i)
          break
        }
      }
      guard found_idx is Some(line_idx) else {
        raise TargetNotFound(page=index.page_number, expected=expected_text)
      }
      let line = index.lines[line_idx]
      let text_len = line.public_line.text.length()
      let (u_start, u_end) = match char_range {
        Some((s, e)) => {
          if s < 0 || e < s || e > text_len {
            raise InvalidCharRange(start=s, end=e, length=text_len)
          }
          (s, e)
        }
        None => (0, text_len)
      }
      let actual = line.public_line.text[u_start:u_end].to_owned()
      if actual != expected_text {
        raise TextMismatch(expected=expected_text, actual~)
      }
      if !(line.public_line.status is Editable) {
        raise NotEditable(line.public_line.status)
      }
      guard atom_range_for_utf16(line, u_start, u_end) is Some((a_start, a_end)) else {
        raise InvalidCharRange(start=u_start, end=u_end, length=text_len)
      }
      {
        line_idx,
        atom_start: a_start,
        atom_end: a_end,
        slice_bbox: slice_bbox_of_atoms(line, a_start, a_end),
      }
    }
    ByGeometry(bbox~, iou_threshold~) => {
      let threshold = iou_threshold.max(0.05).min(1.0)
      let candidates : Array[(Double, ResolvedLineSlice, EditabilityStatus)] = []
      let mut best_overlap_other_text : (Double, String)? = None
      for line_idx, line in index.lines {
        let line_text = line.public_line.text
        let line_iou = rect_iou(line.public_line.bbox, bbox)
        if line_text == expected_text {
          if line_iou >= threshold {
            candidates.push(
              (
                line_iou,
                {
                  line_idx,
                  atom_start: 0,
                  atom_end: line.atoms.length(),
                  slice_bbox: line.public_line.bbox,
                },
                line.public_line.status,
              ),
            )
          }
        } else {
          let sub_offsets = find_substring_utf16_offsets(
            line_text, expected_text,
          )
          let mut matched_sub = false
          for pair in sub_offsets {
            if atom_range_for_utf16(line, pair.0, pair.1)
              is Some((a_start, a_end)) {
              let sub_box = slice_bbox_of_atoms(line, a_start, a_end)
              let sub_iou = rect_iou(sub_box, bbox)
              if sub_iou >= threshold {
                matched_sub = true
                candidates.push(
                  (
                    sub_iou,
                    {
                      line_idx,
                      atom_start: a_start,
                      atom_end: a_end,
                      slice_bbox: sub_box,
                    },
                    line.public_line.status,
                  ),
                )
              }
            }
          }
          if !matched_sub && line_iou >= threshold {
            match best_overlap_other_text {
              Some((best_iou, _)) if best_iou >= line_iou => ()
              _ => best_overlap_other_text = Some((line_iou, line_text))
            }
          }
        }
      }
      if candidates.is_empty() {
        match best_overlap_other_text {
          Some((_, actual)) =>
            raise TextMismatch(expected=expected_text, actual~)
          None =>
            raise TargetNotFound(page=index.page_number, expected=expected_text)
        }
      }
      candidates.sort_by((a, b) => b.0.compare(a.0))
      let top_iou = candidates[0].0
      let mut tied_count = 0
      for cand in candidates {
        if top_iou - cand.0 <= 0.05 {
          tied_count += 1
        }
      }
      if tied_count > 1 {
        raise AmbiguousTarget(page=index.page_number, candidates=tied_count)
      }
      let (_, winner, status) = candidates[0]
      if !(status is Editable) {
        raise NotEditable(status)
      }
      winner
    }
  }
}

///|
/// Inspect a 1-based physical `page` of `doc` and return all visual text lines
/// in Page User Space coordinates along with their editability status and font
/// style profiles.
pub fn inspect_page_text_lines(
  doc : @pdflite.PdfDocument,
  page : Int32,
) -> Array[EditableTextLine] raise PdfTextEditError {
  let pages = doc.pages_of_pagetree() catch { err => raise Pdf(err) }
  let index = build_page_index(doc, pages, page)
  [
    for line in index.lines => line.public_line
  ]
}

///|
/// Resolve and validate a `TextEditTarget` on `page` against `expected_text`
/// without mutating `doc`. Returns the matched `EditableTextLine` (with `bbox`
/// narrowed to the matched substring slice when addressing part of a line).
pub fn resolve_text_edit_target(
  doc : @pdflite.PdfDocument,
  page : Int32,
  target : TextEditTarget,
  expected_text~ : String,
) -> EditableTextLine raise PdfTextEditError {
  let pages = doc.pages_of_pagetree() catch { err => raise Pdf(err) }
  let index = build_page_index(doc, pages, page)
  let resolved = resolve_slice_in_page(index, target, expected_text)
  let line = index.lines[resolved.line_idx]
  { ..line.public_line, bbox: resolved.slice_bbox, text: expected_text, }
}
