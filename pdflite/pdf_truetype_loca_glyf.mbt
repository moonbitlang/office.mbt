///|
/// Return decoded `loca` offsets from a TrueType font.
///
/// This ports `read_loca_table`: short offsets are doubled, long offsets are
/// read directly, and unknown `indexToLocFormat` values raise the source error.
pub fn pdf_truetype_loca_offsets(
  data : BytesView,
) -> Array[Int32] raise @core.PdfError {
  let head = pdf_truetype_required_table(data, "head")
  let maxp = pdf_truetype_required_table(data, "maxp")
  let loca = pdf_truetype_required_table(data, "loca")
  let index_to_loc_format = pdf_truetype_table_i16(data, head, 50, "head table")
  let num_glyphs = pdf_truetype_table_u16(data, maxp, 4, "maxp table")
  let offsets : Array[Int32] = []
  match index_to_loc_format {
    0 => {
      if (num_glyphs.to_int64() + 1L) * 2L > loca.length.to_int64() {
        raise SoftError("Truncated TrueType loca table")
      }
      for index in 0..<(num_glyphs + 1) {
        offsets.push(
          pdf_truetype_table_u16(data, loca, index * 2, "loca table") * 2,
        )
      }
    }
    1 => {
      if (num_glyphs.to_int64() + 1L) * 4L > loca.length.to_int64() {
        raise SoftError("Truncated TrueType loca table")
      }
      for index in 0..<(num_glyphs + 1) {
        offsets.push(
          pdf_truetype_table_u32_as_int(data, loca, index * 4, "loca table"),
        )
      }
    }
    _ => raise SoftError("Unknown indexToLocFormat in read_loca_table")
  }
  offsets
}

///|
fn pdf_truetype_index_to_loc_format(
  data : BytesView,
) -> Int32 raise @core.PdfError {
  let head = pdf_truetype_required_table(data, "head")
  pdf_truetype_table_i16(data, head, 50, "head table")
}

///|
fn pdf_truetype_validate_glyph_index(
  loca_offsets : ArrayView[Int32],
  glyph_index : Int32,
) -> Unit raise @core.PdfError {
  if glyph_index < 0 || glyph_index + 1 >= loca_offsets.length() {
    raise SoftError("Invalid TrueType glyph index")
  }
}

///|
fn pdf_truetype_validate_loca_range(
  loca_offsets : ArrayView[Int32],
  glyph_index : Int32,
) -> Unit raise @core.PdfError {
  pdf_truetype_validate_glyph_index(loca_offsets, glyph_index)
  if loca_offsets[glyph_index + 1] < loca_offsets[glyph_index] {
    raise SoftError("Invalid TrueType loca offsets")
  }
}

///|
fn pdf_truetype_composite_component_glyphs(
  data : BytesView,
  component_offset : Int32,
  glyph_end : Int32,
) -> Array[Int32] raise @core.PdfError {
  let components : Array[Int32] = []
  let mut offset = component_offset
  let mut more_components = true
  while more_components {
    if offset < 0 || offset.to_int64() + 4L > glyph_end.to_int64() {
      raise SoftError("Truncated TrueType glyf table")
    }
    let flags = pdf_truetype_required_u16(data, offset, "glyf table")
    let glyph_index = pdf_truetype_required_u16(data, offset + 2, "glyf table")
    components.push(glyph_index)
    let mut step = 4 + (if (flags & 0x0001) > 0 { 4 } else { 2 })
    if (flags & 0x0008) > 0 {
      step += 2
    } else if (flags & 0x0040) > 0 {
      step += 4
    } else if (flags & 0x0080) > 0 {
      step += 8
    }
    if offset.to_int64() + step.to_int64() > glyph_end.to_int64() {
      raise SoftError("Truncated TrueType glyf table")
    }
    offset += step
    more_components = (flags & 0x0020) > 0
  }
  components
}

///|
/// Expand glyph indices to include nested TrueType composite glyph components.
///
/// This ports the `expand_composites` helper used by `Cpdftruetype` before
/// writing subset `loca` and `glyf` tables. Returned indices are sorted and
/// deduplicated, matching the source `setify`/`sort` behavior.
pub fn pdf_truetype_expand_composite_glyphs(
  data : BytesView,
  glyph_indices : ArrayView[Int32],
) -> Array[Int32] raise @core.PdfError {
  let glyf = pdf_truetype_required_table(data, "glyf")
  let loca_offsets = pdf_truetype_loca_offsets(data)
  let pending : Array[Int32] = []
  let visited : Set[Int32] = Set([])
  let expanded : Array[Int32] = []
  for glyph_index in glyph_indices {
    if !visited.contains(glyph_index) {
      visited.insert(glyph_index)
      pending.push(glyph_index)
    }
  }
  let mut head = 0
  while head < pending.length() {
    let glyph_index = pending[head]
    head += 1
    pdf_truetype_validate_loca_range(loca_offsets, glyph_index)
    let start_offset = loca_offsets[glyph_index]
    let end_offset = loca_offsets[glyph_index + 1]
    if start_offset < 0 || end_offset.to_int64() > glyf.length.to_int64() {
      raise SoftError("Truncated TrueType glyf table")
    }
    expanded.push(glyph_index)
    if start_offset == end_offset {
      continue
    }
    let glyph_offset = pdf_truetype_table_required_span(
      glyf, start_offset, 2, "glyf table",
    )
    let number_of_contours = pdf_truetype_required_i16(
      data, glyph_offset, "glyf table",
    )
    if number_of_contours < 0 {
      let header_offset = pdf_truetype_table_required_span(
        glyf, start_offset, 10, "glyf table",
      )
      for
        component in pdf_truetype_composite_component_glyphs(
          data,
          header_offset + 10,
          glyf.offset + end_offset,
        ) {
        if !visited.contains(component) {
          visited.insert(component)
          pending.push(component)
        }
      }
    }
  }
  expanded.sort()
  expanded
}

///|
/// Return `glyf` byte ranges for glyphs after composite expansion.
///
/// Ranges are relative to the start of the `glyf` table, matching the source
/// byterange calculation immediately before subset `glyf` table writing.
pub fn pdf_truetype_glyph_byte_ranges(
  data : BytesView,
  glyph_indices : ArrayView[Int32],
) -> Array[@truetype.PdfTrueTypeGlyphByteRange] raise @core.PdfError {
  let loca_offsets = pdf_truetype_loca_offsets(data)
  let expanded = pdf_truetype_expand_composite_glyphs(data, glyph_indices)
  let ranges : Array[@truetype.PdfTrueTypeGlyphByteRange] = []
  for glyph_index in expanded {
    pdf_truetype_validate_loca_range(loca_offsets, glyph_index)
    ranges.push({
      glyph_index,
      start_offset: loca_offsets[glyph_index],
      end_offset: loca_offsets[glyph_index + 1],
    })
  }
  ranges
}

///|
fn pdf_truetype_base_subset_glyph_indices(
  data : BytesView,
  subset_codepoints : ArrayView[Int32],
) -> Array[Int32] {
  let cmap_entries = pdf_truetype_cmap_glyphs(data)
  let glyph_indices : Array[Int32] = [0]
  for codepoint in subset_codepoints {
    match pdf_truetype_cmap_glyph_from_entries(cmap_entries, codepoint) {
      Some(glyph_index) => glyph_indices.push(glyph_index)
      None => ()
    }
  }
  pdf_truetype_sorted_unique(glyph_indices)
}

///|
/// Return the glyph indices used by a TrueType Unicode subset.
///
/// This mirrors the glyph collection inside the source `write_loca_table` and
/// `write_glyf_table` helpers: `.notdef` glyph `0` is always included, missing
/// Unicode mappings are ignored, and composite glyph components are expanded
/// recursively before the sorted/deduplicated glyph-index set is returned.
pub fn pdf_truetype_subset_glyph_indices(
  data : BytesView,
  subset_codepoints : ArrayView[Int32],
) -> Array[Int32] raise @core.PdfError {
  pdf_truetype_expand_composite_glyphs(
    data,
    pdf_truetype_base_subset_glyph_indices(data, subset_codepoints),
  )
}

///|
fn pdf_truetype_subset_loca_write_entry(
  output : Array[Byte],
  output_position : Int32,
  index_to_loc_format : Int32,
  position : Int32,
) -> Int32 raise @core.PdfError {
  match index_to_loc_format {
    0 => pdf_truetype_write_u16_at(output, output_position, position / 2)
    1 => pdf_truetype_write_u32_at(output, output_position, position)
    _ => raise SoftError("Unknown indexToLocFormat in write_loca_table")
  }
}

///|
fn pdf_truetype_subset_loca_entry_width(
  index_to_loc_format : Int32,
) -> Int32 raise @core.PdfError {
  match index_to_loc_format {
    0 => 2
    1 => 4
    _ => raise SoftError("Unknown indexToLocFormat in write_loca_table")
  }
}

///|
fn pdf_truetype_subset_loca_table_with_length(
  data : BytesView,
  subset_codepoints : ArrayView[Int32],
) -> @truetype.PdfTrueTypeSubsetTable raise @core.PdfError {
  let glyf = pdf_truetype_required_table(data, "glyf")
  let index_to_loc_format = pdf_truetype_index_to_loc_format(data)
  let loca_offsets = pdf_truetype_loca_offsets(data)
  let glyph_indices = pdf_truetype_subset_glyph_indices(data, subset_codepoints)
  let pairs : Array[(Int32, Int32)] = []
  let mut position : Int64 = 0L
  for glyph_index in glyph_indices {
    pdf_truetype_validate_loca_range(loca_offsets, glyph_index)
    let start_offset = loca_offsets[glyph_index]
    let end_offset = loca_offsets[glyph_index + 1]
    if start_offset < 0 || end_offset.to_int64() > glyf.length.to_int64() {
      raise SoftError("Truncated TrueType glyf table")
    }
    let span = end_offset.to_int64() - start_offset.to_int64()
    if position + span > glyf.length.to_int64() {
      raise SoftError("Invalid TrueType loca offsets")
    }
    pairs.push((glyph_index, position.to_int()))
    position += span
  }
  pairs.push((loca_offsets.length() - 1, position.to_int()))
  let unpadded_length_i64 = loca_offsets.length().to_int64() *
    pdf_truetype_subset_loca_entry_width(index_to_loc_format).to_int64()
  let padding_i64 = pdf_truetype_table_padding(unpadded_length_i64.to_int()).to_int64()
  if unpadded_length_i64 + padding_i64 > 2147483647L {
    raise SoftError("Truncated TrueType loca table")
  }
  let output = Array::make(
    (unpadded_length_i64 + padding_i64).to_int(),
    b'\x00',
  )
  let mut output_position = 0
  for index in 0..<pairs.length() {
    let (glyph_index, offset) = pairs[index]
    if index != pairs.length() - 1 {
      output_position = pdf_truetype_subset_loca_write_entry(
        output, output_position, index_to_loc_format, offset,
      )
      let (next_glyph_index, next_offset) = pairs[index + 1]
      for _ in 0..<(next_glyph_index - glyph_index - 1) {
        output_position = pdf_truetype_subset_loca_write_entry(
          output, output_position, index_to_loc_format, next_offset,
        )
      }
    } else {
      output_position = pdf_truetype_subset_loca_write_entry(
        output, output_position, index_to_loc_format, offset,
      )
    }
  }
  { length: unpadded_length_i64.to_int(), bytes: Bytes::from_array(output), }
}

///|
/// Write a padded subset `loca` table for the given Unicode subset.
///
/// The original glyph indices are preserved: entries for skipped glyph IDs are
/// written as zero-length ranges pointing at the next selected glyph offset,
/// matching `Cpdftruetype.write_loca_table`.
pub fn pdf_truetype_subset_loca_table(
  data : BytesView,
  subset_codepoints : ArrayView[Int32],
) -> @core.PdfBytes raise @core.PdfError {
  pdf_truetype_subset_loca_table_with_length(data, subset_codepoints).bytes
}

///|
/// Write a padded subset `glyf` table for the given Unicode subset.
///
/// The returned `length` is the unpadded table length for the TrueType table
/// directory; `bytes` contains the padded table payload actually written to the
/// font file.
pub fn pdf_truetype_subset_glyf_table(
  data : BytesView,
  subset_codepoints : ArrayView[Int32],
) -> @truetype.PdfTrueTypeSubsetTable raise @core.PdfError {
  let glyf = pdf_truetype_required_table(data, "glyf")
  let ranges = pdf_truetype_glyph_byte_ranges(
    data,
    pdf_truetype_base_subset_glyph_indices(data, subset_codepoints),
  )
  let mut total_length : Int64 = 0L
  for range in ranges {
    if range.start_offset < 0 ||
      range.end_offset < range.start_offset ||
      range.end_offset.to_int64() > glyf.length.to_int64() ||
      glyf.offset.to_int64() + range.end_offset.to_int64() >
      data.length().to_int64() {
      raise SoftError("Truncated TrueType glyf table")
    }
    total_length += range.end_offset.to_int64() - range.start_offset.to_int64()
    if total_length > glyf.length.to_int64() {
      raise SoftError("Invalid TrueType loca offsets")
    }
  }
  let length = total_length.to_int()
  let padded_length = total_length +
    pdf_truetype_table_padding(length).to_int64()
  if padded_length > 2147483647L {
    raise SoftError("Truncated TrueType glyf table")
  }
  let output = Array::make(padded_length.to_int(), b'\x00')
  let mut position = 0
  for range in ranges {
    for offset in range.start_offset..<range.end_offset {
      output[position] = data[glyf.offset + offset]
      position += 1
    }
  }
  { length, bytes: Bytes::from_array(output), }
}
