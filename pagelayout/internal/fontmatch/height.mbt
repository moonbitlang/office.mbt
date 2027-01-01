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
