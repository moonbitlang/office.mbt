///|
/// A WOFF directory is ordered by tag but the payload follows the source
/// font's physical table order. Keeping both orders and all the table bytes
/// preserves glyph IDs, variation data and OpenType shaping features.
priv struct WebTable {
  tag : UInt32
  checksum : UInt32
  start : Int32
  length : Int32
  mut offset : Int32
  mut stored : Int32
}

///|
/// Losslessly wrap a single, packed SFNT in WOFF 1.0. Fall back to the
/// source on other layouts or if compression would cost more space.
fn web_font(program : Bytes) -> Bytes? {
  guard program is [u32be(flavor), u16be(n), ..] &&
    (flavor == 0x4f54544fU || flavor == 0x10000U) else {
    return None
  }
  let count = n.reinterpret_as_int()
  let directory = 12 + count * 16
  guard count > 0 && directory <= program.length() else { return None }
  let tables : Array[WebTable] = []
  for i in 0..<count {
    guard program[12 + i * 16:]
      is [u32be(tag), u32be(checksum), i32be(start), i32be(length), ..] &&
      (i == 0 || tag > tables[i - 1].tag) &&
      start >= directory &&
      length > 0 &&
      length <= program.length() - start else {
      return None
    }
    tables.push({ tag, checksum, start, length, offset: 0, stored: 0, })
  }
  let physical = tables.copy()
  physical.sort_by((a, b) => a.start.compare(b.start))
  let mut next = directory
  for t in physical {
    guard t.start == next else { return None }
    next = t.start + t.length
    next += (4 - next % 4) % 4
  }
  guard next == program.length() else { return None }
  let payload = Buffer()
  let header = 44 + count * 20
  for t in physical {
    let data = program[t.start:t.start + t.length]
    let compressed = @flate.pdf_flate_encode_view_with_level(data, 1) catch {
      _ => return None
    }
    t.offset = header + payload.length()
    if compressed.length() < t.length {
      t.stored = compressed.length()
      payload.write_bytesview(compressed)
    } else {
      t.stored = t.length
      payload.write_bytesview(data)
    }
    while payload.length() % 4 != 0 {
      payload.write_byte(0)
    }
  }
  let size = header + payload.length()
  guard size < program.length() else { return None }
  let out = Buffer()
  out.write_bytesview(b"wOFF")
  out.write_uint_be(flavor)
  out.write_int_be(size)
  out.write_uint16_be(count.to_uint16())
  out.write_uint16_be(0)
  out.write_int_be(program.length())
  out.write_int_be(0x10000)
  for _ in 0..<5 {
    out.write_int_be(0)
  }
  for t in tables {
    out.write_uint_be(t.tag)
    out.write_int_be(t.offset)
    out.write_int_be(t.stored)
    out.write_int_be(t.length)
    out.write_uint_be(t.checksum)
  }
  out.write_bytesview(payload.contents())
  Some(out.contents())
}
