///|
fn pdf_sfnt_cmap_u16(bytes : BytesView, at : Int32) -> Int32? {
  if at < 0 || at > bytes.length() - 2 {
    None
  } else {
    Some((bytes[at].to_int() << 8) | bytes[at + 1].to_int())
  }
}

///|
fn pdf_sfnt_cmap_u32_int(bytes : BytesView, at : Int32) -> Int32? {
  if at < 0 || at > bytes.length() - 4 {
    None
  } else {
    let hi = (bytes[at].to_int() << 8) | bytes[at + 1].to_int()
    let lo = (bytes[at + 2].to_int() << 8) | bytes[at + 3].to_int()
    let val = (hi << 16) | lo
    if val < 0 {
      None
    } else {
      Some(val)
    }
  }
}

///|
fn pdf_sfnt_cmap_subtable_priority(
  platform_id : Int32,
  encoding_id : Int32,
) -> Int32 {
  match (platform_id, encoding_id) {
    (3, 10) | (0, 4) | (0, 6) => 100
    (3, 1) | (0, 3) | (0, 2) | (0, 1) | (0, 0) => 80
    (3, 0) => 40
    (1, 0) => 20
    _ => 10
  }
}

///|
fn pdf_sfnt_cmap_lookup_format4(
  bytes : BytesView,
  subtable : Int32,
  codepoint : Int32,
) -> Int32? {
  if codepoint < 0 || codepoint > 0xFFFF {
    return None
  }
  guard pdf_sfnt_cmap_u16(bytes, subtable + 6) is Some(seg_count_x2) &&
    seg_count_x2 >= 2 &&
    seg_count_x2 % 2 == 0 else {
    return None
  }
  let seg_count = seg_count_x2 / 2
  let end_codes = subtable + 14
  let start_codes = end_codes + seg_count_x2 + 2
  let id_deltas = start_codes + seg_count_x2
  let id_range_offsets = id_deltas + seg_count_x2
  if id_range_offsets + seg_count_x2 > bytes.length() {
    return None
  }
  let mut lo = 0
  let mut hi = seg_count
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    guard pdf_sfnt_cmap_u16(bytes, end_codes + mid * 2) is Some(end_code) else {
      return None
    }
    if end_code < codepoint {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  if lo >= seg_count {
    return None
  }
  guard pdf_sfnt_cmap_u16(bytes, end_codes + lo * 2) is Some(end_code) &&
    pdf_sfnt_cmap_u16(bytes, start_codes + lo * 2) is Some(start_code) &&
    pdf_sfnt_cmap_u16(bytes, id_deltas + lo * 2) is Some(id_delta) &&
    pdf_sfnt_cmap_u16(bytes, id_range_offsets + lo * 2) is Some(id_range_offset) else {
    return None
  }
  if codepoint < start_code || codepoint > end_code {
    return None
  }
  let gid = if id_range_offset == 0 {
    (codepoint + id_delta) & 0xFFFF
  } else {
    let glyph_addr = id_range_offsets +
      lo * 2 +
      id_range_offset +
      (codepoint - start_code) * 2
    guard pdf_sfnt_cmap_u16(bytes, glyph_addr) is Some(raw_gid) else {
      return None
    }
    if raw_gid == 0 {
      0
    } else {
      (raw_gid + id_delta) & 0xFFFF
    }
  }
  if gid > 0 {
    Some(gid)
  } else {
    None
  }
}

///|
fn pdf_sfnt_cmap_lookup_format12_or_13(
  bytes : BytesView,
  subtable : Int32,
  codepoint : Int32,
  many_to_one~ : Bool,
) -> Int32? {
  if codepoint < 0 || codepoint > 0x10FFFF {
    return None
  }
  guard pdf_sfnt_cmap_u32_int(bytes, subtable + 12) is Some(num_groups) &&
    num_groups > 0 else {
    return None
  }
  let groups_start = subtable + 16
  let max_groups = (bytes.length() - groups_start) / 12
  let count = num_groups.min(max_groups)
  if count <= 0 {
    return None
  }
  let mut lo = 0
  let mut hi = count
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let at = groups_start + mid * 12
    guard pdf_sfnt_cmap_u32_int(bytes, at + 4) is Some(end_char) else {
      return None
    }
    if end_char < codepoint {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  if lo >= count {
    return None
  }
  let at = groups_start + lo * 12
  guard pdf_sfnt_cmap_u32_int(bytes, at) is Some(start_char) &&
    pdf_sfnt_cmap_u32_int(bytes, at + 4) is Some(end_char) &&
    pdf_sfnt_cmap_u32_int(bytes, at + 8) is Some(start_gid) else {
    return None
  }
  if codepoint < start_char || codepoint > end_char {
    return None
  }
  let gid = if many_to_one {
    start_gid
  } else {
    start_gid + (codepoint - start_char)
  }
  if gid > 0 && gid <= 0xFFFF {
    Some(gid)
  } else {
    None
  }
}

///|
fn pdf_sfnt_cmap_lookup_subtable(
  bytes : BytesView,
  subtable : Int32,
  codepoint : Int32,
) -> Int32? {
  match pdf_sfnt_cmap_u16(bytes, subtable) {
    Some(0) =>
      if codepoint >= 0 &&
        codepoint < 256 &&
        subtable + 6 + codepoint < bytes.length() {
        let gid = bytes[subtable + 6 + codepoint].to_int()
        if gid > 0 {
          Some(gid)
        } else {
          None
        }
      } else {
        None
      }
    Some(4) => pdf_sfnt_cmap_lookup_format4(bytes, subtable, codepoint)
    Some(6) => {
      guard pdf_sfnt_cmap_u16(bytes, subtable + 6) is Some(first_code) &&
        pdf_sfnt_cmap_u16(bytes, subtable + 8) is Some(entry_count) else {
        return None
      }
      if codepoint >= first_code && codepoint < first_code + entry_count {
        match
          pdf_sfnt_cmap_u16(bytes, subtable + 10 + (codepoint - first_code) * 2) {
          Some(gid) if gid > 0 => Some(gid)
          _ => None
        }
      } else {
        None
      }
    }
    Some(10) => {
      guard pdf_sfnt_cmap_u32_int(bytes, subtable + 12) is Some(first_code) &&
        pdf_sfnt_cmap_u32_int(bytes, subtable + 16) is Some(entry_count) else {
        return None
      }
      if codepoint >= first_code && codepoint < first_code + entry_count {
        match
          pdf_sfnt_cmap_u16(bytes, subtable + 20 + (codepoint - first_code) * 2) {
          Some(gid) if gid > 0 => Some(gid)
          _ => None
        }
      } else {
        None
      }
    }
    Some(12) =>
      pdf_sfnt_cmap_lookup_format12_or_13(
        bytes,
        subtable,
        codepoint,
        many_to_one=false,
      )
    Some(13) =>
      pdf_sfnt_cmap_lookup_format12_or_13(
        bytes,
        subtable,
        codepoint,
        many_to_one=true,
      )
    _ => None
  }
}

///|
fn pdf_sfnt_fontref_cmap_glyph(
  font_ref : @read_fonts.FontRef,
  codepoint : Int32,
  allow_symbol~ : Bool = false,
) -> Int32? {
  guard font_ref.data_for_tag("cmap") is Some(cmap_data) else { return None }
  let bytes = cmap_data.as_bytes()
  guard pdf_sfnt_cmap_u16(bytes, 2) is Some(num_tables) && num_tables > 0 else {
    return None
  }
  let records : Array[(Int32, Int32, Int32, Int32)] = Array(capacity=num_tables)
  for i in 0..<num_tables {
    let rec = 4 + i * 8
    guard pdf_sfnt_cmap_u16(bytes, rec) is Some(platform_id) &&
      pdf_sfnt_cmap_u16(bytes, rec + 2) is Some(encoding_id) &&
      pdf_sfnt_cmap_u32_int(bytes, rec + 4) is Some(sub_offset) else {
      continue
    }
    let priority = pdf_sfnt_cmap_subtable_priority(platform_id, encoding_id)
    records.push((priority, platform_id, encoding_id, sub_offset))
  }
  records.sort_by((a, b) => b.0.compare(a.0))
  for record in records {
    let (_, platform_id, encoding_id, sub_offset) = record
    if platform_id == 3 && encoding_id == 0 {
      if !allow_symbol {
        continue
      }
      if codepoint >= 0 && codepoint <= 0xFF {
        if pdf_sfnt_cmap_lookup_subtable(bytes, sub_offset, 0xF000 + codepoint)
          is Some(gid) {
          return Some(gid)
        }
      }
      if pdf_sfnt_cmap_lookup_subtable(bytes, sub_offset, codepoint)
        is Some(gid) {
        return Some(gid)
      }
    } else if pdf_sfnt_cmap_lookup_subtable(bytes, sub_offset, codepoint)
      is Some(gid) {
      return Some(gid)
    }
  }
  None
}

///|
/// Return whether an OpenType/TrueType font or TrueType Collection face maps
/// `codepoint` to a non-`.notdef` (`GID > 0`) glyph in its `cmap` table.
pub fn pdf_sfnt_has_glyph(
  font_bytes : BytesView,
  codepoint : Int32,
  face_index~ : Int32 = 0,
) -> Bool {
  let font_ref = @read_fonts.FontRef::from_index(font_bytes, face_index) catch {
    _ => return false
  }
  let num_glyphs = try font_ref.maxp() catch {
    _ => 0xFFFF
  } noraise {
    maxp => maxp.num_glyphs()
  }
  match pdf_sfnt_fontref_cmap_glyph(font_ref, codepoint) {
    Some(gid) => gid > 0 && gid < num_glyphs
    None => false
  }
}
