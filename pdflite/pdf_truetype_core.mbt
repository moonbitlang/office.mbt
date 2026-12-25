///|
fn pdf_truetype_read_u16(data : BytesView, offset : Int32) -> Int32? {
  if offset >= 0 &&
    offset <= data.length() &&
    data[offset:] is [u16be(value), ..] {
    Some(value.reinterpret_as_int())
  } else {
    None
  }
}

///|
fn pdf_truetype_read_i16(data : BytesView, offset : Int32) -> Int32? {
  match pdf_truetype_read_u16(data, offset) {
    Some(value) if value >= 0x8000 => Some(value - 0x10000)
    other => other
  }
}

///|
fn pdf_truetype_read_tag(data : BytesView, offset : Int32) -> String? {
  if offset < 0 || offset > data.length() - 4 {
    None
  } else {
    Some(@ascii.decode_lossy(data[offset:offset + 4]))
  }
}

///|
fn pdf_truetype_read_u32(data : BytesView, offset : Int32) -> UInt32? {
  if offset >= 0 &&
    offset <= data.length() &&
    data[offset:] is [u32be(value), ..] {
    Some(value)
  } else {
    None
  }
}

///|
fn pdf_truetype_read_u32_as_int(data : BytesView, offset : Int32) -> Int32? {
  match pdf_truetype_read_u32(data, offset) {
    Some(value) if value <= 0x7FFFFFFF => Some(value.reinterpret_as_int())
    _ => None
  }
}

///|
fn pdf_truetype_normalize_u16(value : Int32) -> Int32 {
  let mut result = value % 0x10000
  if result < 0 {
    result += 0x10000
  }
  result
}

///|
fn pdf_truetype_pdf_unit(units_per_em : Int32, value : Int32) -> Int32 {
  if units_per_em == 0 {
    0
  } else {
    (value.to_double() * 1000.0 / units_per_em.to_double()).round().to_int()
  }
}

///|
fn pdf_truetype_sorted_unique(values : ArrayView[Int32]) -> Array[Int32] {
  let output : Array[Int32] = []
  for value in values {
    output.push(value)
  }
  output.sort()
  let unique : Array[Int32] = []
  for value in output {
    if unique.length() == 0 || unique[unique.length() - 1] != value {
      unique.push(value)
    }
  }
  unique
}

///|
fn pdf_truetype_table_padding(length : Int32) -> Int32 {
  if length % 4 == 0 {
    0
  } else {
    4 - length % 4
  }
}

///|
fn pdf_truetype_write_u16_at(
  output : Array[Byte],
  position : Int32,
  value : Int32,
) -> Int32 raise @core.PdfError {
  if value < 0 || value > 0xFFFF {
    raise SoftError("TrueType unsigned 16-bit value out of range")
  }
  output[position] = @core.pdf_byte_of_int((value >> 8) & 0xFF)
  output[position + 1] = @core.pdf_byte_of_int(value & 0xFF)
  position + 2
}

///|
fn pdf_truetype_write_u32_at(
  output : Array[Byte],
  position : Int32,
  value : Int32,
) -> Int32 raise @core.PdfError {
  if value < 0 {
    raise SoftError("TrueType unsigned 32-bit value out of range")
  }
  output[position] = @core.pdf_byte_of_int((value >> 24) & 0xFF)
  output[position + 1] = @core.pdf_byte_of_int((value >> 16) & 0xFF)
  output[position + 2] = @core.pdf_byte_of_int((value >> 8) & 0xFF)
  output[position + 3] = @core.pdf_byte_of_int(value & 0xFF)
  position + 4
}

///|
fn pdf_truetype_write_u32_uint_at(
  output : Array[Byte],
  position : Int32,
  value : UInt32,
) -> Int32 raise @core.PdfError {
  output[position] = @core.pdf_byte_of_int((value >> 24).reinterpret_as_int())
  output[position + 1] = @core.pdf_byte_of_int(
    ((value >> 16) & 0xFFU).reinterpret_as_int(),
  )
  output[position + 2] = @core.pdf_byte_of_int(
    ((value >> 8) & 0xFFU).reinterpret_as_int(),
  )
  output[position + 3] = @core.pdf_byte_of_int(
    (value & 0xFFU).reinterpret_as_int(),
  )
  position + 4
}

///|
fn pdf_truetype_write_tag_at(
  output : Array[Byte],
  position : Int32,
  tag : String,
) -> Int32 raise @core.PdfError {
  let bytes = @ascii.encode(tag)
  for index in 0..<4 {
    output[position + index] = @core.pdf_byte_of_int(
      if index < bytes.length() {
        bytes[index].to_int()
      } else {
        32
      },
    )
  }
  position + 4
}

///|
fn pdf_truetype_write_view_at(
  output : Array[Byte],
  position : Int32,
  bytes : BytesView,
) -> Int32 {
  let mut position = position
  for byte in bytes {
    output[position] = byte
    position += 1
  }
  position
}

///|
/// The binary-search fields of an sfnt table directory header for
/// `table_count` tables, as `(searchRange, entrySelector, rangeShift)`
/// (OpenType "Table Directory"): with `p = floor(log2(table_count))`,
/// `searchRange = 2^p * 16`, `entrySelector = p` and
/// `rangeShift = table_count * 16 - searchRange`. A count below one is
/// treated as one.
fn pdf_truetype_table_directory_search_fields(
  table_count : Int32,
) -> (Int32, Int32, Int32) {
  for power = 1, log2 = 0; power * 2 <= table_count; {
    continue power * 2, log2 + 1
  } nobreak {
    let search_range = power * 16
    (search_range, log2, (table_count * 16 - search_range).max(0))
  }
}
