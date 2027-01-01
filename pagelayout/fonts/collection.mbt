///|
/// A TTC/OTC directory uses absolute offsets from the start of the
/// collection. Rebuild a standalone sfnt so the same selected face is
/// measured and embedded, without shipping sibling faces to the viewer.
fn collection_face(
  data : Bytes,
  index : Int32?,
  bold : Bool,
  italic : Bool,
) -> Bytes raise {
  if !data.has_prefix(b"ttcf") {
    guard index.unwrap_or(0) == 0 else { fail("face index on a single font") }
    return data
  }
  fn i32(at : Int32) -> Int32 raise {
    guard has_table_slice(data, at, 4) else {
      fail("truncated font collection")
    }
    (data[at].to_int() << 24) |
    (data[at + 1].to_int() << 16) |
    (data[at + 2].to_int() << 8) |
    data[at + 3].to_int()
  }
  let count = i32(8)
  guard i32(4) is (0x00010000 | 0x00020000) &&
    count > 0 &&
    count <= 4096 &&
    has_table_slice(data, 12, count * 4) else {
    fail("invalid font collection header")
  }
  fn directory(i : Int32) -> (Int32, Int32) raise {
    guard i >= 0 && i < count else {
      fail("font collection index out of range")
    }
    let at = i32(12 + 4 * i)
    guard has_table_slice(data, at, 12) &&
      i32(at) is (0x00010000 | 0x4f54544f | 0x74727565) else {
      fail("invalid collection face")
    }
    let tables = read_i16(data, at + 4)
    guard tables > 0 &&
      tables < 4096 &&
      has_table_slice(data, at + 12, tables * 16) else {
      fail("invalid collection table directory")
    }
    (at, tables)
  }
  // For single-family collections choose the nearest matching style.
  // A manifest may supply an index for mixed families or tied weights.
  let face = match index {
    Some(index) => index
    None => {
      let mut best = 0
      let mut distance = 3000
      for i in 0..<count {
        let (at, tables) = directory(i)
        for n in 0..<tables {
          let row = at + 12 + n * 16
          if i32(row) != 0x4f532f32 {
            continue
          } // OS/2
          let os2 = i32(row + 8)
          guard i32(row + 12) >= 64 && has_table_slice(data, os2, 64) else {
            break
          }
          let weight = read_i16(data, os2 + 4)
          let slanted = (read_i16(data, os2 + 62) & 0x201) != 0
          let score = (weight - (if bold { 700 } else { 400 })).abs() +
            (if italic == slanted { 0 } else { 1000 })
          if score < distance {
            distance = score
            best = i
          }
          break
        }
        if distance == 0 {
          break
        }
      }
      best
    }
  }
  let (at, tables) = directory(face)
  let header = 12 + tables * 16
  let mut length = header
  let records = []
  let tags : Map[Int32, Unit] = Map([])
  let mut adjust = None
  for i in 0..<tables {
    let row = at + 12 + i * 16
    let tag = i32(row)
    let offset = i32(row + 8)
    let size = i32(row + 12)
    guard !tags.contains(tag) &&
      has_table_slice(data, offset, size) &&
      size <= data.length() - length &&
      length + size <= 0x7ffffffc else {
      fail("invalid font collection table")
    }
    tags[tag] = ()
    if tag == 0x68656164 { // head
      guard size >= 12 else { fail("truncated collection font head") }
      adjust = Some(length + 8)
    }
    records.push((offset, length, size))
    length += (size + 3) & -4
  }
  guard adjust is Some(adjust) else { fail("missing collection font head") }
  let out : FixedArray[Byte] = FixedArray::make(length, 0)
  out.blit_from_bytes(0, data, at, header)
  fn put(at : Int32, word : UInt32) {
    for i in 0..<4 {
      out[at + i] = (word >> (24 - i * 8)).to_byte()
    }
  }
  for i, (source, dest, size) in records {
    put(12 + 16 * i + 8, dest.reinterpret_as_uint())
    out.blit_from_bytes(dest, data, source, size)
  }
  // Keep the original table checksums. The global adjustment changes
  // because the offsets in the standalone table directory have changed.
  put(adjust, 0)
  let mut sum = 0U
  for i = 0; i < length; i = i + 4 {
    sum += (out[i].to_uint() << 24) |
      (out[i + 1].to_uint() << 16) |
      (out[i + 2].to_uint() << 8) |
      out[i + 3].to_uint()
  }
  put(adjust, 0xb1b0afbaU - sum)
  Bytes::from_array(out)
}
