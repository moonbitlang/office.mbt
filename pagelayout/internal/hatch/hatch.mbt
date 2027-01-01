///|
/// A repeating grid of butt-capped square dashes, as used by light
/// diagonal fills. The first four rows describe every subsequent phase.
pub struct SquareGrid {
  ink : @pagelayout.Color
  cell : Double
  rows : Array[Double]
  direction : Double
  top : Double
  right : Double
  count : Int32
}

///|
/// Check the entire path before either writer substitutes a tile. Other
/// dashed strokes must keep their own geometry and dash phase.
pub fn square_grid(path : @pagelayout.PathItem) -> SquareGrid? {
  guard path.fill is None &&
    path.stroke is Some(Solid(ink)) &&
    path.stroke_style
    is { cap: ButtCap, width: Width(cell), dash: [on, off], dash_phase: 0, .. } &&
    cell == on &&
    off == cell * 3 &&
    cell >= 1 &&
    !cell.is_inf() else {
    return None
  }
  let segments = path.segments
  let count = segments.length() / 2
  guard count >= 4 &&
    count <= 4096 &&
    count * 2 == segments.length() &&
    segments[0] is MoveTo(origin, top) &&
    segments[1] is LineTo(right, _) &&
    segments[2] is MoveTo(second, _) else {
    return None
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
      return None
    }
    let phase = index % 4
    if index < 4 {
      let offset = (x - origin) / cell
      let periods = (offset - direction * index.to_double()) / 4
      guard offset.abs() < 4 && (periods - periods.round()).abs() < 1.0e-7 else {
        return None
      }
      rows.push(x)
    } else if (x - rows[phase]).abs() > cell * 1.0e-7 {
      return None
    }
  }
  Some({ ink, cell, rows, direction, top, right, count, })
}
