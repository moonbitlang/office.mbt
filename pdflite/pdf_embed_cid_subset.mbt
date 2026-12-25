///|
let pdf_embed_cid_flate_filter_key : @core.PdfName = pdf_text_static_name(
  "/Filter",
)

///|
let pdf_embed_cid_flate_decode_name : @core.PdfName = pdf_text_static_name(
  "/FlateDecode",
)

///|
let pdf_embed_cid_font_type0c_name : @core.PdfName = pdf_text_static_name(
  "/CIDFontType0C",
)

///|
fn pdf_embed_cid_subset_tag(
  basefont_name : String,
  gids : ArrayView[Int32],
) -> String {
  let mut hash : UInt64 = 0xcbf29ce484222325UL
  let prime : UInt64 = 0x100000001b3UL
  for byte in @ascii.encode(basefont_name) {
    hash = (hash ^ byte.to_uint64()) * prime
  }
  for gid in gids {
    hash = (hash ^ (gid & 0xFF).to_uint64()) * prime
    hash = (hash ^ ((gid >> 8) & 0xFF).to_uint64()) * prime
  }
  let sb = StringBuilder()
  let mut rem = hash
  for _ in 0..<6 {
    let letter = ('A'.to_int() + (rem % 26UL).to_int()).to_char().unwrap()
    sb.write_char(letter)
    rem = rem / 26UL
  }
  sb.to_string()
}

///|
fn pdf_embed_cid_sanitize_basefont(raw : String) -> String {
  let sb = StringBuilder()
  for ch in raw {
    let code = ch.to_int()
    if code > 32 &&
      code < 127 &&
      ch != '/' &&
      ch != '(' &&
      ch != ')' &&
      ch != '<' &&
      ch != '>' &&
      ch != '[' &&
      ch != ']' &&
      ch != '{' &&
      ch != '}' &&
      ch != '%' &&
      ch != '#' {
      sb.write_char(ch)
    }
  }
  let cleaned = sb.to_string()
  if cleaned.is_empty() {
    "EmbeddedFallback"
  } else {
    cleaned
  }
}

///|
fn pdf_embed_cid_utf16be_bytes(codepoint : Int32) -> @core.PdfBytes {
  if codepoint <= 0xFFFF {
    Bytes::from_array([
      ((codepoint >> 8) & 0xFF).to_byte(),
      (codepoint & 0xFF).to_byte(),
    ])
  } else {
    let adjusted = codepoint - 0x10000
    let high = 0xD800 + ((adjusted >> 10) & 0x3FF)
    let low = 0xDC00 + (adjusted & 0x3FF)
    Bytes::from_array([
      ((high >> 8) & 0xFF).to_byte(),
      (high & 0xFF).to_byte(),
      ((low >> 8) & 0xFF).to_byte(),
      (low & 0xFF).to_byte(),
    ])
  }
}

///|
fn pdf_embed_cid_read_postscript_name(
  font_ref : @read_fonts.FontRef,
) -> String? {
  let name_table = font_ref.name() catch { _ => return None }
  for record in name_table.name_record() {
    if record.name_id == 6 {
      let decoded = try record.string(name_table.string_data()) catch {
        _ => None
      } noraise {
        s => Some(s.to_string())
      }
      if decoded is Some(ps_name) && !ps_name.is_empty() {
        return Some(ps_name)
      }
    }
  }
  None
}

///|
/// Subset an OpenType/TrueType font or TrueType Collection face using
/// `pdflite/subsetter` and embed it into `self` as a `/Type0` (`/Identity-H`)
/// composite font with a two-byte `/ToUnicode` CMap.
///
/// Supports TrueType (`glyf`), OpenType CFF (`CFF ` -> `/CIDFontType0C`), CFF2
/// (converted to `glyf` by `subsetter`), and `.ttc` collections via
/// `face_index`. Returns `(font_object_number, verified_encoder)`.
pub fn PdfDocument::embed_cid_font_subset(
  self : PdfDocument,
  font_bytes : BytesView,
  face_index~ : Int32 = 0,
  basefont_name~ : String = "",
  codepoints : ArrayView[Int32],
) -> (Int32, PdfVerifiedFontEncoder) raise @core.PdfError {
  let owned_bytes = font_bytes.to_owned()
  let font_ref = @read_fonts.FontRef::from_index(owned_bytes, face_index) catch {
    _ => raise FontWriteUnsupported
  }
  let head = font_ref.head() catch { _ => raise FontWriteUnsupported }
  let upem_int = head.units_per_em()
  if upem_int <= 0 {
    raise FontWriteUnsupported
  }
  let upem = upem_int.to_double()
  let scale = 1000.0 / upem
  let has_glyf = font_ref.data_for_tag("glyf") is Some(_)
  let has_cff = try font_ref.cff() catch {
    _ => false
  } noraise {
    _ => true
  }
  let has_cff2 = match font_ref.data_for_tag("CFF2") {
    Some(cff2) =>
      try @ps.Cff2::read(cff2.as_bytes()) catch {
        _ => false
      } noraise {
        _ => true
      }
    None => false
  }
  if !has_glyf && !has_cff && !has_cff2 {
    raise FontWriteUnsupported
  }
  let num_glyphs = try font_ref.maxp() catch {
    _ => 0xFFFF
  } noraise {
    maxp => maxp.num_glyphs()
  }
  let glyph_metrics = @skrifa.GlyphMetrics::new(font_ref, [])
  let remapper = @subsetter.GlyphRemapper::new()
  let sorted_cps : Array[Int32] = []
  let seen_cp : Map[Int32, Bool] = Map([])
  for cp in codepoints {
    if cp > 0 && cp <= 0x10FFFF && !seen_cp.contains(cp) {
      seen_cp[cp] = true
      sorted_cps.push(cp)
    }
  }
  sorted_cps.sort()
  let cid_widths_map : Map[Int32, Double] = Map([])
  let notdef_w = glyph_metrics
    .advance_width(@font_types.GlyphId::from_int(0))
    .map(w => w.to_double() * scale)
    .unwrap_or(1000.0)
  cid_widths_map[0] = notdef_w
  let tounicode_map : Map[Int32, @core.PdfBytes] = Map([])
  let known : Map[Int32, (Int32, Double)] = Map([])
  for cp in sorted_cps {
    guard pdf_sfnt_fontref_cmap_glyph(font_ref, cp) is Some(orig_gid) &&
      orig_gid > 0 &&
      orig_gid < num_glyphs else {
      continue
    }
    let new_cid = remapper.remap(orig_gid)
    let width_1000 = glyph_metrics
      .advance_width(@font_types.GlyphId::from_int(orig_gid))
      .map(w => w.to_double() * scale)
      .unwrap_or(1000.0)
    cid_widths_map[new_cid] = width_1000
    if !tounicode_map.contains(new_cid) {
      tounicode_map[new_cid] = pdf_embed_cid_utf16be_bytes(cp)
    }
    known[cp] = (new_cid, width_1000 / 1000.0)
  }
  let subset_sfnt = @subsetter.subset(owned_bytes, face_index, remapper) catch {
    _ => raise FontWriteUnsupported
  }
  let is_cff_embed = has_cff && !has_glyf
  let raw_font_program = if is_cff_embed {
    let subset_ref = @read_fonts.FontRef::new(subset_sfnt) catch {
      _ => raise FontWriteUnsupported
    }
    match subset_ref.data_for_tag("CFF ") {
      Some(cff_data) => cff_data.as_bytes().to_owned()
      None => raise FontWriteUnsupported
    }
  } else {
    subset_sfnt
  }
  let compressed = @flate.pdf_flate_encode_view(raw_font_program)
  let stream_dict_entries : Array[(@core.PdfName, @syntax.PdfObject)] = [
    (pdf_text_length_key_name, PdfInteger(compressed.length())),
    (
      pdf_embed_cid_flate_filter_key,
      PdfNameObject(pdf_embed_cid_flate_decode_name),
    ),
  ]
  if is_cff_embed {
    stream_dict_entries.push(
      (pdf_text_subtype_key_name, PdfNameObject(pdf_embed_cid_font_type0c_name)),
    )
  } else {
    stream_dict_entries.push(
      (pdf_embed_length1_key_name, PdfInteger(raw_font_program.length())),
    )
  }
  let stream_obj_num = self.add_object(
    @syntax.pdf_stream(
      PdfDictionary(stream_dict_entries),
      StreamGot(compressed),
    ),
  )
  let fontfile_ref = if is_cff_embed {
    PdfFontFile3(stream_obj_num)
  } else {
    PdfFontFile2(stream_obj_num)
  }
  let os2 = try font_ref.os2() catch {
    _ => None
  } noraise {
    t => Some(t)
  }
  let hhea = try font_ref.hhea() catch {
    _ => None
  } noraise {
    t => Some(t)
  }
  let ascent = match (os2, hhea) {
    (Some(o), _) => o.s_typo_ascender().to_double() * scale
    (None, Some(h)) => h.ascender().to_double() * scale
    _ => 800.0
  }
  let descent = match (os2, hhea) {
    (Some(o), _) => o.s_typo_descender().to_double() * scale
    (None, Some(h)) => h.descender().to_double() * scale
    _ => -200.0
  }
  let capheight = match os2 {
    Some(o) =>
      match o.s_cap_height() {
        Some(c) => c.to_double() * scale
        None => ascent
      }
    None => ascent
  }
  let (italic_angle, is_mono) = match font_ref.data_for_tag("post") {
    Some(post) if post.len() >= 32 => {
      let raw_angle = post.read_i32(4) catch { _ => 0 }
      let fixed_pitch = post.read_u32(12) catch { _ => 0U }
      (raw_angle.to_double() / 65536.0, fixed_pitch != 0U)
    }
    _ => (0.0, false)
  }
  let weight = match os2 {
    Some(o) => o.us_weight_class().to_double()
    None => if (head.mac_style() & 1) != 0 { 700.0 } else { 400.0 }
  }
  let stemv = 10.0 + 0.244 * (weight - 50.0).max(0.0)
  let chosen_name = if !basefont_name.is_empty() {
    pdf_embed_cid_sanitize_basefont(basefont_name)
  } else {
    match pdf_embed_cid_read_postscript_name(font_ref) {
      Some(ps) => pdf_embed_cid_sanitize_basefont(ps)
      None => "EmbeddedFallback"
    }
  }
  let tag = pdf_embed_cid_subset_tag(chosen_name, remapper.remapped_gids())
  let full_basefont = pdf_text_name("/\{tag}+\{chosen_name}")
  let mut flags = 4 // Symbolic
  if is_mono {
    flags = flags | 1
  }
  if chosen_name.contains("Serif") {
    flags = flags | 2
  }
  if italic_angle != 0.0 {
    flags = flags | 64
  }
  let cid_widths : Array[(Int32, Double)] = []
  for cid in 0..<remapper.num_gids() {
    if cid_widths_map.get(cid) is Some(w) {
      cid_widths.push((cid, w))
    }
  }
  let tounicode : Array[(Int32, @core.PdfBytes)] = []
  for cid, utf16 in tounicode_map {
    tounicode.push((cid, utf16))
  }
  let descriptor = PdfFontDescriptor::{
    ascent,
    descent,
    avgwidth: notdef_w,
    maxwidth: 1000.0,
    flags,
    fontbbox: {
      min_x: head.x_min().to_double() * scale,
      min_y: head.y_min().to_double() * scale,
      max_x: head.x_max().to_double() * scale,
      max_y: head.y_max().to_double() * scale,
    },
    italicangle: italic_angle,
    capheight,
    xheight: capheight * 0.7,
    stemv,
    fontfile: Some(fontfile_ref),
    charset: None,
    tounicode: Some(tounicode),
  }
  let cid_font = PdfCIDKeyedFont::{
    basefont: full_basefont,
    composite: {
      cid_system_info: {
        registry: b"Adobe",
        ordering: b"Identity",
        supplement: 0,
      },
      cid_basefont: full_basefont,
      cid_fontdescriptor: descriptor,
      cid_widths,
      cid_widths2: [],
      cid_default_width: 1000.0,
      cid_default_width2: [880.0, -1000.0],
    },
    encoding: PdfPredefinedCMap(pdf_text_identity_h_name),
  }
  let parsed_font = PdfFontCIDKeyed(cid_font)
  let font_obj_num = self.write_font(parsed_font)
  let encoder = PdfVerifiedFontEncoder::{
    font: parsed_font,
    is_type3: false,
    known,
    unembedded_extractor: None,
    identity_sfnt: None,
  }
  (font_obj_num, encoder)
}
