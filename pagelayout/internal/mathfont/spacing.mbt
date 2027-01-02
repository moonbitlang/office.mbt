///|
fn signed(b : BytesView, offset : Int32) -> Int32 raise {
  let n = u16(b, offset)
  if n >= 0x8000 {
    n - 0x10000
  } else {
    n
  }
}

///|
/// MathItalicsCorrectionInfo and MathKernInfo both index records by coverage.
fn glyph_record(
  math : BytesView,
  glyph : Int32,
  info_offset : Int32,
  stride : Int32,
) -> (Int32, Int32)? raise {
  let info = u16(math, 6)
  guard info != 0 && u16(math, info + info_offset) != 0 else { return None }
  let base = info + u16(math, info + info_offset)
  guard u16(math, base) != 0 &&
    coverage(math, base + u16(math, base), glyph) is Some(index) &&
    index < u16(math, base + 2) else {
    return None
  }
  Some((base, base + 4 + index * stride))
}

///|
/// Side bearing at the end of a mathematical identifier, or the horizontal
/// separation of the upper and lower hooks on a slanted large operator.
pub fn Variants::italic_correction(
  self : Variants,
  glyph : Int32,
  em : Double,
) -> Double {
  let record = glyph_record(self.math, glyph, 0, 4) catch { _ => return 0 }
  guard record is Some((_, at)) else { return 0 }
  let units = signed(self.math, at) catch { _ => return 0 }
  units.to_double() * em / self.metrics.units_per_em.to_double()
}

///|
fn top_right(math : BytesView, glyph : Int32, height : Double) -> Int32 raise {
  guard glyph_record(math, glyph, 6, 8) is Some((base, at)) &&
    u16(math, at) != 0 else {
    return 0
  }
  let kern = base + u16(math, at)
  let n = u16(math, kern)
  let mut lo = 0
  let mut hi = n
  while lo < hi {
    let i = (lo + hi) / 2
    if height > signed(math, kern + 2 + 4 * i).to_double() {
      lo = i + 1
    } else {
      hi = i
    }
  }
  signed(math, kern + 2 + 4 * (n + lo))
}

///|
/// Return the superscript rise, spacing to its left and trailing clearance
/// in points. Each value uses the base's em, even inside a nested power.
pub fn Variants::superscript(
  self : Variants,
  glyph : Int32,
  em : Double,
  cramped~ : Bool,
) -> (Double, Double, Double)? {
  let base = u16(self.math, 4) catch { _ => return None }
  guard base != 0 else { return None }
  let rise = signed(self.math, base + (if cramped { 40 } else { 36 })) catch {
    _ => return None
  }
  let after = signed(self.math, base + 60) catch { _ => return None }
  guard rise > 0 && after >= 0 else { return None }
  let kern = top_right(self.math, glyph, rise.to_double()) catch { _ => 0 }
  let scale = em / self.metrics.units_per_em.to_double()
  Some(
    (
      rise.to_double() * scale,
      kern.to_double() * scale,
      after.to_double() * scale,
    ),
  )
}

///|
/// A variant glyph can extend well past the nominal ascender and
/// descender of ordinary text. Keep its actual outline bounds in font units.
fn outline_bounds(
  data : Bytes,
  vertical : Map[Int32, Array[(Int32, Int32)]],
) -> Map[Int32, (Int32, Int32)] raise {
  let offsets = Map([])
  let glyphs = table(data, "glyf")
  let loca = @pdflite.pdf_truetype_loca_offsets(data)
  for _, cuts in vertical {
    for (id, _) in cuts {
      guard id + 1 < loca.length() &&
        loca[id] >= 0 &&
        loca[id + 1] <= glyphs.length() &&
        loca[id + 1] - loca[id] >= 10 else {
        continue
      }
      let top = signed(glyphs, loca[id] + 8)
      let bottom = signed(glyphs, loca[id] + 4)
      if top > bottom {
        offsets[id] = (top, -bottom)
      }
    }
  }
  offsets
}

///|
/// Ascent and descent of an operator or a fence in points.
pub fn Variants::extents(
  self : Variants,
  glyph : Int32,
  em : Double,
) -> (Double, Double)? {
  let scale = em / self.metrics.units_per_em.to_double()
  self.bounds
  .get(glyph)
  .map(p => (p.0.to_double() * scale, p.1.to_double() * scale))
}

///|
/// Side limits use SuperscriptBaselineDropMax from the upper hook and
/// SubscriptBaselineDropMin from the lower hook of the selected integral.
pub fn Variants::limits(
  self : Variants,
  glyph : Int32,
  em : Double,
) -> (Double, Double)? {
  guard self.bounds.get(glyph) is Some((ascent, descent)) else { return None }
  let base = u16(self.math, 4) catch { _ => return None }
  guard base != 0 else { return None }
  let above = signed(self.math, base + 48) catch { _ => return None }
  let below = signed(self.math, base + 32) catch { _ => return None }
  let scale = em / self.metrics.units_per_em.to_double()
  guard ascent > above && descent + below > 0 else { return None }
  Some(
    (
      (ascent - above).to_double() * scale,
      (descent + below).to_double() * scale,
    ),
  )
}

///|
/// OpenType MathLeading is the extra vertical space of a display line.
pub fn Variants::leading(self : Variants, em : Double) -> Double? {
  let base = u16(self.math, 4) catch { _ => return None }
  guard base != 0 else { return None }
  let units = signed(self.math, base + 8) catch { _ => return None }
  guard units >= 0 else { return None }
  Some(em * units.to_double() / self.metrics.units_per_em.to_double())
}
