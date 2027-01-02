///|
/// Light diagonal hatches consist of a clipped grid of square dots.
/// Antialiasing adjacent dashed strokes produces gray seams even where
/// every source cell is opaque. Paint crisp square cells in the browser,
/// sharing one definition per row of the repeating tile. The page model
/// retains the compact vector strokes.
fn emit_square_hatch(
  sb : StringBuilder,
  path : @pagelayout.PathItem,
  defs : Defs,
  alpha : Double,
) -> Bool {
  guard @hatch.square_grid(path)
    is Some({ ink, cell, rows, direction, top, right, count, }) else {
    return false
  }
  let origin = rows[0]
  // Bound both definition size and expanded instances. Very large
  // hatches stay as a stroke rather than expanding in the DOM.
  let columns = ((right - origin) / (4 * cell)).ceil() + 1
  guard columns >= 2 && columns <= 1024 && columns * count.to_double() <= 262144 else {
    return false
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
