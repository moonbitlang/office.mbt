///|
/// A format 12 cmap can handle supplementary-plane math characters too.
/// Keep the glyph indices, including those reached by composite outlines.
fn cmap(mapping : Map[Int32, Int32]) -> Bytes {
  let out = Buffer()
  out.write_bytesview(b"\x00\x00\x00\x01\x00\x03\x00\x0a\x00\x00\x00\x0c")
  out.write_int_be(12 << 16)
  out.write_int_be(16 + mapping.length() * 12)
  out.write_int_be(0)
  out.write_int_be(mapping.length())
  let chars = mapping.keys().to_array()
  chars.sort()
  for cp in chars {
    out.write_int_be(cp)
    out.write_int_be(cp)
    out.write_int_be(mapping[cp])
  }
  out.to_bytes()
}

///|
fn sum_words(data : BytesView) -> UInt32 {
  let mut sum = 0U
  for i = 0; i < data.length(); i = i + 4 {
    let mut word = 0U
    for j in 0..<4 {
      word = word << 8
      if i + j < data.length() {
        word = word | data[i + j].to_uint()
      }
    }
    sum += word
  }
  sum
}

///|
/// Assemble an SFNT with a Unicode cmap, the original metadata and hinting
/// tables, and only the selected outlines. A PDF-only subset lacks the
/// name, OS/2 and post tables required by browser font loaders.
fn subset(data : Bytes, mapping : Map[Int32, Int32]) -> Bytes raise {
  let glyphs = mapping.values().to_array()
  glyphs.push(0)
  let keep = @pdflite.pdf_truetype_expand_composite_glyphs(data, glyphs)
  let offsets = @pdflite.pdf_truetype_loca_offsets(data)
  let original = table(data, "glyf")
  let head = table(data, "head")
  let long = u16(head, 50) == 1
  let glyf = Buffer()
  let loca = Buffer()
  let mut next = 0
  for id, start in offsets {
    if long {
      loca.write_int_be(glyf.length())
    } else {
      loca.write_uint16_be((glyf.length() / 2).to_uint16())
    }
    if keep.get(next) == Some(id) {
      let end = offsets[id + 1]
      guard start >= 0 &&
        start <= end &&
        end <= original.length() &&
        glyf.length() <= original.length() - (end - start) else {
        fail("invalid math glyph range")
      }
      glyf.write_bytesview(original[start:end])
      next += 1
    }
  }
  let header = head.to_fixedarray()
  for i in 8..<12 {
    header[i] = 0
  }
  let tables : Map[String, Bytes] = {
    "head": Bytes::from_array(header),
    "cmap": cmap(mapping),
    "loca": loca.to_bytes(),
    "glyf": glyf.to_bytes(),
  }
  // An SFNT may alias table ranges. Retaining the source tables must
  // never require more space than the whole source program.
  let mut remaining = data.length() - head.length() - original.length()
  for
    name in [
      "hhea", "hmtx", "maxp", "name", "OS/2", "post", "cvt ", "fpgm", "prep", "gasp",
    ] {
    let value = table(data, name) catch { _ => continue }
    guard value.length() <= remaining else {
      fail("overlapping math font tables")
    }
    remaining -= value.length()
    tables[name] = value.to_owned()
  }
  let tags = tables.keys().to_array()
  tags.sort()
  let directory = Buffer()
  let payload = Buffer()
  let mut bits = 0
  while 2 << bits <= tags.length() {
    bits += 1
  }
  let search = 16 << bits
  directory.write_int_be(0x10000)
  for field in [tags.length(), search, bits, tags.length() * 16 - search] {
    directory.write_uint16_be(field.to_uint16())
  }
  let mut adjustment = 0
  for tag in tags {
    let bytes = tables[tag]
    let offset = 12 + tags.length() * 16 + payload.length()
    if tag == "head" {
      adjustment = offset + 8
    }
    directory.write_string_utf8(tag)
    directory.write_uint_be(sum_words(bytes))
    directory.write_int_be(offset)
    directory.write_int_be(bytes.length())
    payload.write_bytesview(bytes)
    while payload.length() % 4 != 0 {
      payload.write_byte(0)
    }
  }
  directory.write_bytesview(payload.to_bytes())
  let file = directory.to_bytes()
  let total = 0xb1b0afbaU - sum_words(file)
  let out = file.to_fixedarray()
  for i in 0..<4 {
    out[adjustment + i] = (total >> (24 - 8 * i)).to_byte()
  }
  Bytes::from_array(out)
}
