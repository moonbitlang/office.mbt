///|
/// Optional TrueType math cuts. All offsets are relative to their own table.
/// A missing construction or an unsupported lookup leaves the base face
/// available. Never use an alternate's glyph ID as a Unicode character.
struct Variants {
  source : Bytes
  math : BytesView
  metrics : @fonts.FaceMetrics
  vertical : Map[Int32, Array[(Int32, Int32)]]
  scripts : Map[Int32, (Int32, Int32)]
  bounds : Map[Int32, (Int32, Int32)]
}

///|
fn table(data : Bytes, name : String) -> BytesView raise {
  guard @pdflite.pdf_truetype_table(data, name) is Some(t) &&
    t.offset >= 0 &&
    t.length >= 0 &&
    t.offset <= data.length() - t.length else {
    fail("missing or incomplete \{name} table")
  }
  data[t.offset:t.offset + t.length]
}

///|
fn u16(b : BytesView, p : Int32) -> Int32 raise {
  guard p >= 0 && p <= b.length() - 2 else { fail("short math table") }
  (b[p].to_int() << 8) | b[p + 1].to_int()
}

///|
fn coverage(b : BytesView, offset : Int32, glyph : Int32) -> Int32? raise {
  let kind = u16(b, offset)
  let stride = match kind {
    1 => 2
    2 => 6
    _ => return None
  }
  let mut lo = 0
  let mut hi = u16(b, offset + 2)
  while lo < hi {
    let mid = (lo + hi) / 2
    let entry = offset + 4 + stride * mid
    let start = u16(b, entry)
    if glyph < start {
      hi = mid
    } else if kind == 1 && glyph == start {
      return Some(mid)
    } else if kind == 2 && glyph <= u16(b, entry + 2) {
      return Some(u16(b, entry + 4) + glyph - start)
    } else {
      lo = mid + 1
    }
  }
  None
}

///|
/// Collect vertical variants for fences and integrals. Keep a bounded
/// set of sizes per character. Larger fences still use the normal scalable
/// fallback if the face requires assembling a glyph from parts.
fn vertical_cuts(
  b : BytesView,
  face : @fonts.FaceMetrics,
) -> Map[Int32, Array[(Int32, Int32)]] raise {
  let result : Map[Int32, Array[(Int32, Int32)]] = Map([])
  let base = u16(b, 8)
  guard base != 0 && u16(b, base + 2) != 0 else { return result }
  let cov = base + u16(b, base + 2)
  for ch in "∫∬∭∮∯∰()[]{}⟨⟩⌈⌉⌊⌋|‖" {
    let cp = ch.to_int()
    guard face.glyph_id(cp) is Some(original) &&
      coverage(b, cov, original) is Some(index) &&
      index < u16(b, base + 6) else {
      continue
    }
    let offset = u16(b, base + 10 + index * 2)
    guard offset > 0 else { continue }
    let part = base + offset
    let items = []
    let count = u16(b, part + 2)
    for i in 0..<(if count > 16 { 16 } else { count }) {
      let glyph = u16(b, part + 4 + i * 4)
      let height = u16(b, part + 6 + i * 4)
      if glyph > 0 && glyph != original && height > 0 {
        items.push((glyph, height))
      }
    }
    if !items.is_empty() {
      result[cp] = items
    }
  }
  result
}

///|
/// Use the first vertical variant fitting a scalable fence. A small
/// shortfall is fine for the empty space at a line box's outer edges.
pub fn Variants::fence(
  self : Variants,
  cp : Int32,
  height_em : Double,
) -> Int32? {
  guard self.vertical.get(cp) is Some(items) else { return None }
  let target = 0.9 * height_em * self.metrics.units_per_em.to_double()
  for i, (_, height) in items {
    if height.to_double() >= target {
      return Some(i)
    }
  }
  None
}

///|
/// Locate 'ssty' alternate substitution, including GSUB extension lookups.
/// Only select one subtable for each glyph. Unrelated shaping features do
/// not apply to these individually positioned equation runs.
fn script_lookup(b : BytesView) -> Array[Int32] raise {
  let features = u16(b, 6)
  let lookups = u16(b, 8)
  for i in 0..<u16(b, features) {
    let rec = features + 2 + i * 6
    if u16(b, rec) != 0x7373 || u16(b, rec + 2) != 0x7479 {
      continue
    }
    let feature = features + u16(b, rec + 4)
    for j in 0..<u16(b, feature + 2) {
      let idx = u16(b, feature + 4 + j * 2)
      guard idx < u16(b, lookups) else { continue }
      let lookup = lookups + u16(b, lookups + 2 + idx * 2)
      let kind = u16(b, lookup)
      guard kind == 3 || kind == 7 else { continue }
      let parts = []
      let count = u16(b, lookup + 4)
      guard count <= 64 else { return [] }
      for k in 0..<count {
        let mut sub = lookup + u16(b, lookup + 6 + k * 2)
        if kind == 7 {
          guard u16(b, sub) == 1 && u16(b, sub + 2) == 3 else { continue }
          let extra = u16(b, sub + 4).to_int64() * 65536L +
            u16(b, sub + 6).to_int64()
          guard extra > 0 && extra <= (b.length() - sub).to_int64() else {
            continue
          }
          sub += extra.to_int()
        }
        if u16(b, sub) == 1 {
          parts.push(sub)
        }
      }
      if !parts.is_empty() {
        return parts
      }
    }
    break
  }
  []
}

///|
fn scripts(
  b : BytesView,
  face : @fonts.FaceMetrics,
) -> Map[Int32, (Int32, Int32)] raise {
  let parts = script_lookup(b)
  let result : Map[Int32, (Int32, Int32)] = Map([])
  guard !parts.is_empty() else { return result }
  for cp, glyph in face.cmap_entries() {
    if !(cp
      is (0x20..<=0x7e | 0x370..<=0x3ff | 0x2000..<=0x22ff | 0x1d400..<=0x1d7ff)) {
      continue
    }
    for base in parts {
      guard coverage(b, base + u16(b, base + 2), glyph) is Some(index) &&
        index < u16(b, base + 4) else {
        continue
      }
      let at = base + u16(b, base + 6 + index * 2)
      let n = u16(b, at)
      guard n > 0 else { continue }
      let first = u16(b, at + 2)
      let second = if n >= 2 { u16(b, at + 4) } else { first }
      result[glyph] = (first, second)
      break
    }
  }
  result
}

///|
/// Read optional display and script information from a supplied math face.
pub fn read(registered : @fonts.RegisteredFace) -> Variants? {
  guard registered.program is Some(source) else { return None }
  let metrics = registered.metrics
  let math = table(source, "MATH") catch { _ => return None }
  let flags = u16(table(source, "OS/2"), 8) catch { _ => return None }
  let version = u16(math, 0) catch { _ => return None }
  // Do not produce a subset for a face forbidding subsetting, restricted
  // embedding or allowing bitmap data only.
  guard (flags & 0x302) == 0 && version == 1 else { return None }
  let vertical = vertical_cuts(math, metrics) catch { _ => Map([]) }
  let scripts = scripts(table(source, "GSUB"), metrics) catch { _ => Map([]) }
  let bounds = outline_bounds(source, vertical) catch { _ => Map([]) }
  Some({ source, math, metrics, vertical, scripts, bounds, })
}

///|
/// Mathematical italic has a hole at U+1D455. An italic h is U+210E.
fn variable(code : Int32) -> Int32? {
  match code {
    0x68 => Some(0x210e)
    0x41..<=0x5a => Some(code - 0x41 + 0x1d434)
    0x61..<=0x7a => Some(code - 0x61 + 0x1d44e)
    0x391..<=0x3a9 if code != 0x3a2 => Some(code - 0x391 + 0x1d6e2)
    0x3b1..<=0x3c9 => Some(code - 0x3b1 + 0x1d6fc)
    _ => None
  }
}

///|
/// The source characters that receive a distinct glyph in an equation.
#derive(Eq, Hash)
pub(all) enum Cut {
  Display
  Fence(Int32)
  Text(depth~ : Int32, italic~ : Bool)
}

///|
fn Variants::select(self : Variants, cut : Cut, cp : Int32) -> Int32? {
  match cut {
    Display => {
      // Prefer a two-em display operator to a magnified text cut.
      guard cp is (0x222b..<=0x2230) && self.vertical.get(cp) is Some(items) else {
        return None
      }
      for (glyph, height) in items {
        if height >= self.metrics.units_per_em * 2 {
          return Some(glyph)
        }
      }
      items.last().map(t => t.0)
    }
    Fence(level) =>
      if cp is (0x222b..<=0x2230) {
        None
      } else {
        self.vertical.get(cp).bind(items => items.get(level)).map(t => t.0)
      }
    Text(depth~, italic~) => {
      let ch = if italic {
        guard variable(cp) is Some(letter) else { return None }
        letter
      } else {
        cp
      }
      guard self.metrics.glyph_id(ch) is Some(glyph) && glyph != 0 else {
        return None
      }
      if depth > 0 && self.scripts.get(glyph) is Some((first, second)) {
        return Some(if depth == 1 { first } else { second })
      }
      if italic {
        Some(glyph)
      } else {
        None
      }
    }
  }
}

///|
/// Check a character before materializing a complete alternate font.
pub fn Variants::covers(self : Variants, cut : Cut, code : Int32) -> Bool {
  self.select(cut, code) is Some(glyph) && glyph > 0
}

///|
/// Map just the variant characters back to their original text. Both the
/// PDF Unicode map and SVG selection then preserve the source string.
pub fn Variants::program(self : Variants, cut : Cut) -> Bytes? {
  let mapping = Map([])
  for cp, _ in self.metrics.cmap_entries() {
    if self.select(cut, cp) is Some(id) && id > 0 {
      mapping[cp] = id
    }
  }
  guard !mapping.is_empty() else { return None }
  let program = subset(self.source, mapping) catch { _ => return None }
  Some(program)
}
