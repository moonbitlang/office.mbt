///|
let pdf_font_weight_key_name : @core.PdfName = pdf_text_static_name(
  "/FontWeight",
)

///|
let pdf_descendant_fonts_key_name : @core.PdfName = pdf_text_static_name(
  "/DescendantFonts",
)

///|
let pdf_descriptor_force_bold_flag : Int32 = 0x40000

///|
let pdf_os2_selection_bold : Int32 = 0x0020

///|
fn pdf_normalize_weight_class(raw : Int32) -> Int32? {
  if raw >= 1 && raw <= 9 {
    Some(raw * 100)
  } else if raw >= 100 && raw <= 1000 {
    Some(raw)
  } else {
    None
  }
}

///|
fn pdf_infer_weight_from_style_label(label : String) -> Int32? {
  let lower = label.to_lower()
  if lower.contains("heavy") ||
    lower.contains("black") ||
    lower.contains("extrabold") ||
    lower.contains("extra bold") ||
    lower.contains("ultrabold") ||
    lower.contains("ultra bold") ||
    lower.contains("-w8") ||
    lower.contains("-w9") {
    Some(800)
  } else if lower.contains("semibold") ||
    lower.contains("semi bold") ||
    lower.contains("demibold") ||
    lower.contains("demi bold") ||
    lower.contains("demi") ||
    lower.contains("-w6") {
    Some(600)
  } else if lower.contains("bold") ||
    lower.contains("-w7") ||
    lower.has_prefix("cmbx") {
    Some(700)
  } else if lower.contains("medium") || lower.contains("-w5") {
    Some(500)
  } else if lower.contains("thin") ||
    lower.contains("hairline") ||
    lower.contains("ultralight") ||
    lower.contains("ultra light") ||
    lower.contains("extralight") ||
    lower.contains("extra light") ||
    lower.contains("-w0") ||
    lower.contains("-w1") {
    Some(200)
  } else if lower.contains("light") || lower.contains("-w2") {
    Some(300)
  } else if lower.contains("regular") ||
    lower.contains("normal") ||
    lower.contains("roman") ||
    lower.contains("book") ||
    lower.contains("-w3") ||
    lower.contains("-w4") {
    Some(400)
  } else {
    None
  }
}

///|
fn pdf_combine_font_weights(primary : Int32?, secondary : Int32?) -> Int32? {
  match (primary, secondary) {
    (Some(a), Some(b)) =>
      if a >= 600 || b >= 600 {
        Some(a.max(b))
      } else if a != 400 {
        Some(a)
      } else {
        Some(b)
      }
    (Some(a), None) => Some(a)
    (None, Some(b)) => Some(b)
    (None, None) => None
  }
}

///|
fn pdf_cff_private_dict_force_bold(
  cff_bytes : BytesView,
  offset : UInt64,
  size : UInt64,
) -> Bool {
  if size == 0UL || offset > cff_bytes.length().to_uint64() {
    return false
  }
  let start = offset.to_int()
  let len = size.to_int()
  if start < 0 || len <= 0 || start > cff_bytes.length() - len {
    return false
  }
  for entry in @ps.ok_entries(cff_bytes[start:start + len]) {
    if entry is ForceBold(true) {
      return true
    }
  }
  false
}

///|
fn pdf_cff_font_weight(cff_bytes : BytesView) -> Int32? {
  let cff = @ps.Cff::read(cff_bytes) catch { _ => return None }
  let top_dict = cff.top_dicts().get(0) catch { _ => return None }
  let mut weight : Int32? = None
  for entry in @ps.ok_entries(top_dict) {
    match entry {
      ForceBold(true) => weight = pdf_combine_font_weights(weight, Some(700))
      Weight(sid) | FullName(sid) | FontName(sid) =>
        if cff.string(sid) is Some(str_bytes) {
          let text = @ascii.decode_lossy(str_bytes)
          weight = pdf_combine_font_weights(
            weight,
            pdf_infer_weight_from_style_label(text),
          )
        }
      PrivateDictRange(off, len) =>
        if pdf_cff_private_dict_force_bold(cff_bytes, off, len) {
          weight = pdf_combine_font_weights(weight, Some(700))
        }
      FdArrayOffset(fd_off) =>
        if fd_off >= 0 && fd_off < cff_bytes.length() {
          if (try @ps.Index::new(cff_bytes[fd_off:], false) catch {
              _ => None
            } noraise {
              idx => Some(idx)
            })
            is Some(fd_index) {
            for i in 0..<fd_index.count() {
              let sub_dict = fd_index.get(i) catch { _ => continue }
              for sub_entry in @ps.ok_entries(sub_dict) {
                match sub_entry {
                  ForceBold(true) =>
                    weight = pdf_combine_font_weights(weight, Some(700))
                  PrivateDictRange(off, len) =>
                    if pdf_cff_private_dict_force_bold(cff_bytes, off, len) {
                      weight = pdf_combine_font_weights(weight, Some(700))
                    }
                  _ => ()
                }
              }
            }
          }
        }
      _ => ()
    }
  }
  weight
}

///|
fn pdf_ascii_contains_at(
  haystack : BytesView,
  at : Int32,
  needle : BytesView,
) -> Bool {
  if at < 0 || at > haystack.length() - needle.length() {
    return false
  }
  for i in 0..<needle.length() {
    if haystack[at + i] != needle[i] {
      return false
    }
  }
  true
}

///|
fn pdf_type1_font_weight(raw : BytesView) -> Int32? {
  let scan_len = raw.length().min(16384)
  let prefix = raw[:scan_len]
  let force_key : BytesView = b"/ForceBold"
  let weight_key : BytesView = b"/Weight"
  let mut weight : Int32? = None
  for i in 0..<prefix.length() {
    if prefix[i] != b'/' {
      continue
    }
    if pdf_ascii_contains_at(prefix, i, force_key) {
      let mut p = i + force_key.length()
      while p < prefix.length() &&
            (
              prefix[p] == b' ' ||
              prefix[p] == b'\t' ||
              prefix[p] == b'\n' ||
              prefix[p] == b'\r'
            ) {
        p += 1
      }
      if pdf_ascii_contains_at(prefix, p, b"true") {
        weight = pdf_combine_font_weights(weight, Some(700))
      }
    } else if pdf_ascii_contains_at(prefix, i, weight_key) {
      let mut p = i + weight_key.length()
      while p < prefix.length() &&
            (
              prefix[p] == b' ' ||
              prefix[p] == b'\t' ||
              prefix[p] == b'\n' ||
              prefix[p] == b'\r'
            ) {
        p += 1
      }
      if p < prefix.length() && prefix[p] == b'(' {
        let start = p + 1
        let mut end = start
        while end < prefix.length() && end - start < 64 && prefix[end] != b')' {
          end += 1
        }
        if end > start {
          let label = @ascii.decode_lossy(prefix[start:end])
          weight = pdf_combine_font_weights(
            weight,
            pdf_infer_weight_from_style_label(label),
          )
        }
      }
    }
  }
  weight
}

///|
fn pdf_sfnt_name_table_weight(font_ref : @read_fonts.FontRef) -> Int32? {
  let name_table = font_ref.name() catch { _ => return None }
  let string_data = name_table.string_data()
  let mut weight : Int32? = None
  for record in name_table.name_record() {
    // Name IDs: 17 = Typographic Subfamily, 2 = Font Subfamily, 6 = PostScript Name
    if record.name_id == 17 || record.name_id == 2 || record.name_id == 6 {
      let decoded = try record.string(string_data) catch {
        _ => None
      } noraise {
        s => Some(s.to_string())
      }
      if decoded is Some(label) && !label.is_empty() {
        weight = pdf_combine_font_weights(
          weight,
          pdf_infer_weight_from_style_label(label),
        )
      }
    }
  }
  weight
}

///|
/// Inspect an OpenType/TrueType font, TrueType Collection face, bare CFF
/// program, or Type 1 font stream and return its CSS-compatible numeric font
/// weight (`100..1000`) when available.
pub fn pdf_sfnt_font_weight(
  font_bytes : BytesView,
  face_index~ : Int32 = 0,
) -> Int32? {
  match
    (try @read_fonts.FontRef::from_index(font_bytes, face_index) catch {
      _ => None
    } noraise {
      f => Some(f)
    }) {
    Some(font_ref) => {
      let mut weight : Int32? = None
      let mut has_os2 = false
      if (try font_ref.os2() catch {
          _ => None
        } noraise {
          t => Some(t)
        })
        is Some(os2) {
        has_os2 = true
        weight = pdf_normalize_weight_class(os2.us_weight_class())
        if (os2.fs_selection() & pdf_os2_selection_bold) != 0 {
          weight = pdf_combine_font_weights(weight, Some(700))
        }
      }
      if (try font_ref.head() catch {
          _ => None
        } noraise {
          t => Some(t)
        })
        is Some(head) {
        if (head.mac_style() & @read_fonts.MAC_STYLE_BOLD) != 0 {
          weight = pdf_combine_font_weights(weight, Some(700))
        }
      }
      weight = pdf_combine_font_weights(
        weight,
        pdf_sfnt_name_table_weight(font_ref),
      )
      if font_ref.data_for_tag("CFF ") is Some(cff_data) {
        weight = pdf_combine_font_weights(
          weight,
          pdf_cff_font_weight(cff_data.as_bytes()),
        )
      }
      // Variable-font subsets often strip OS/2 while retaining default-master
      // Regular/Thin names and macStyle=0. Fall back to physical glyph stem
      // thickness when OS/2 is absent and metadata did not resolve >= 600.
      if !has_os2 && weight.map_or(true, w => w < 600) {
        weight = pdf_combine_font_weights(
          weight,
          pdf_sfnt_estimate_weight_from_outlines(font_ref),
        )
      }
      weight
    }
    None =>
      match pdf_cff_font_weight(font_bytes) {
        Some(w) => Some(w)
        None => pdf_type1_font_weight(font_bytes)
      }
  }
}

///|
fn PdfDocument::pdf_locate_font_descriptor_object(
  self : PdfDocument,
  font_obj : @syntax.PdfObject,
) -> @syntax.PdfObject? {
  if self.lookup_direct(pdf_text_font_descriptor_key_name, font_obj)
    is Some(direct_desc) {
    return Some(direct_desc)
  }
  if self.lookup_direct(pdf_descendant_fonts_key_name, font_obj)
    is Some(PdfArray(items)) &&
    !items.is_empty() {
    return self.lookup_direct(pdf_text_font_descriptor_key_name, items[0])
  }
  None
}

///|
/// Inspect a PDF `/Font` dictionary (including its `/FontDescriptor` and any
/// embedded `/FontFile`, `/FontFile2`, or `/FontFile3` program) and return its
/// CSS-compatible numeric weight (`100..1000`) when determinable.
pub fn PdfDocument::read_font_weight(
  self : PdfDocument,
  font_obj : @syntax.PdfObject,
) -> Int32? {
  guard self.pdf_locate_font_descriptor_object(font_obj) is Some(descriptor) else {
    return None
  }
  let mut weight : Int32? = None
  let raw_fw = try
    self.pdf_text_optional_integer(pdf_font_weight_key_name, descriptor)
  catch {
    _ => 0
  } noraise {
    v => v
  }
  if pdf_normalize_weight_class(raw_fw) is Some(fw) {
    weight = pdf_combine_font_weights(weight, Some(fw))
  }
  let flags = try
    self.pdf_text_optional_integer(pdf_text_flags_key_name, descriptor)
  catch {
    _ => 0
  } noraise {
    v => v
  }
  if (flags & pdf_descriptor_force_bold_flag) != 0 {
    weight = pdf_combine_font_weights(weight, Some(700))
  }
  let stemv = try
    self.pdf_text_optional_number(pdf_text_stemv_key_name, descriptor)
  catch {
    _ => 0.0
  } noraise {
    v => v
  }
  if stemv >= 115.0 {
    weight = pdf_combine_font_weights(weight, Some(700))
  }
  if pdf_text_fontfile_of_descriptor(descriptor) is Some(ff) {
    let stream_bytes = try
      self.pdf_decode_stream(PdfIndirect(ff.object_number())).stream_bytes()
    catch {
      _ => None
    } noraise {
      b => Some(b)
    }
    if stream_bytes is Some(raw) {
      weight = pdf_combine_font_weights(weight, pdf_sfnt_font_weight(raw))
    }
  }
  weight
}
