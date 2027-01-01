///|
/// OS/2 sCapHeight in em for authored families with a metric fallback.
/// Calibri and Carlito share advances, but Carlito's capitals are taller.
/// Keep this target independent of the fallback program and its units.
pub fn cap_height(spec : @pagelayout.FontSpec) -> Double? {
  match spec.family.to_lower() {
    "calibri" if spec.italic && !spec.bold => Some(1297.0 / 2048)
    "calibri" | "calibri light" => Some(1294.0 / 2048)
    _ => None
  }
}

///|
/// Klee leaves more space around its ideographs than the sans substitute.
/// Use its OS/2 x-height to size the ink, centring each glyph in the
/// original em. Proportional and half-width runs have no such common cell.
pub fn ideograph_x_height(
  spec : @pagelayout.FontSpec,
  text : String,
) -> Double? {
  guard spec.family.to_lower() == "klee" else { return None }
  let face = @fonts.cjk_fallback()
  for ch in text {
    let code = ch.to_int()
    if !@linebreak.is_cjk(code) || face.advance_pt(code, 1) != 1 {
      return None
    }
  }
  Some(if spec.bold { 0.484 } else { 0.482 })
}
