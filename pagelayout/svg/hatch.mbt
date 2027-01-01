///|
/// Light diagonal hatches consist of a clipped grid of square dots.
/// Antialiasing adjacent dashed strokes produces gray seams even where
/// every source cell is opaque. Paint crisp square cells in the browser,
/// sharing one definition per row of the repeating tile. The page model
/// and the PDF writer retain the compact vector strokes.
fn emit_square_hatch(
  sb : StringBuilder,
  path : @pagelayout.PathItem,
  defs : Defs,
  alpha : Double,
) -> Bool {
  guard path.fill is None &&
    path.stroke is Some(Solid(ink)) &&
    path.stroke_style
    is { cap: ButtCap, width: Width(cell), dash: [on, off], dash_phase: 0, .. } &&
    cell == on &&
    off == cell * 3 &&
    cell >= 1 &&
    !cell.is_inf() else {
    return false
  }
  let segments = path.segments
  let count = segments.length() / 2
  guard count >= 4 &&
    count <= 4096 &&
    count * 2 == segments.length() &&
    segments[0] is MoveTo(origin, top) &&
    segments[1] is LineTo(right, _) &&
    segments[2] is MoveTo(second, _) else {
    return false
  }
  // Bound both definition size and expanded instances. Very large
  // hatches stay as a stroke rather than expanding in the DOM.
  let columns = ((right - origin) / (4 * cell)).ceil() + 1
  guard columns >= 2 && columns <= 1024 && columns * count.to_double() <= 262144 else {
    return false
  }
  let step = (second - origin) / cell
  let up = (step + 1).abs() < 1.0e-7 || (step - 3).abs() < 1.0e-7
  let direction = if up { -1.0 } else { 1.0 }
  let rows = []
  for index in 0..<count {
    guard segments[index * 2] is MoveTo(x, y) &&
      segments[index * 2 + 1] is LineTo(end, tail) &&
      y == tail &&
      end == right &&
      end > x &&
      ((y - top) / cell - index.to_double()).abs() < 1.0e-7 else {
      return false
    }
    let phase = index % 4
    if index < 4 {
      let offset = (x - origin) / cell
      let periods = (offset - direction * index.to_double()) / 4
      guard offset.abs() < 4 && (periods - periods.round()).abs() < 1.0e-7 else {
        return false
      }
      rows.push(x)
    } else if (x - rows[phase]).abs() > cell * 1.0e-7 {
      return false
    }
  }
  // Sample a quarter cell along the diagonal, mirroring the horizontal
  // origin when the slope reverses. This preserves the diagonal's intercept
  // and keeps adjacent fills on the same slide-wide square lattice.
  let id = defs.next("dots")
  let size = num(cell)
  sb.write_string("  <defs>")
  for i, x in rows {
    sb.write_string(
      "<g id=\"\{id}-\{i}\" fill=\"\{ink.to_hex()}\" shape-rendering=\"crispEdges\">",
    )
    let width = right - x
    for k in 0..<(width / (4 * cell)).ceil().to_int() {
      let pos = k.to_double() * 4 * cell
      let w = if width - pos < cell { num(width - pos) } else { size }
      sb.write_string(
        "<rect x=\"\{num(pos)}\" width=\"\{w}\" height=\"\{size}\"/>",
      )
    }
    sb.write_string("</g>")
  }
  sb.write_string("</defs>\n  <g opacity=\"\{num(alpha)}\">")
  for i in 0..<count {
    let phase = i % 4
    let x = rows[phase] + direction * cell / 4
    let y = top + (i.to_double() - 0.25) * cell
    sb.write_string(
      "<use href=\"#\{id}-\{phase}\" x=\"\{num(x)}\" y=\"\{num(y)}\"/>",
    )
  }
  sb.write_string("</g>\n")
  true
}
