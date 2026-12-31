///|
/// The whole shape in its local space, shared by every custom subpath.
/// The shape's transform is already on the graphics stack.
priv struct PaintBox {
  width : Double
  height : Double
  rotated : Bool
}

///|
/// DrawingML scales the direction before projection when a:lin requests
/// it. Project the box on that direction to find both ends of the ramp.
fn linear_gradient(
  box : PaintBox,
  angle : @units.Angle,
  scaled : Bool,
) -> @pagelayout.GradientShape {
  let radians = angle.degrees() * @math.PI / 180.0
  let cos = @math.cos(radians)
  let sin = @math.sin(radians)
  // Avoid a spurious, nearly zero projection on a horizontal or vertical line.
  let dx = if cos.abs() < 1.0e-12 {
    0.0
  } else if scaled {
    box.width * cos
  } else {
    cos
  }
  let dy = if sin.abs() < 1.0e-12 {
    0.0
  } else if scaled {
    box.height * sin
  } else {
    sin
  }
  let norm2 = dx * dx + dy * dy
  let scale = if norm2 == 0.0 {
    0.0
  } else {
    (box.width * dx.abs() + box.height * dy.abs()) / norm2
  }
  Linear(
    x1=(box.width - dx * scale) / 2.0,
    y1=(box.height - dy * scale) / 2.0,
    x2=(box.width + dx * scale) / 2.0,
    y2=(box.height + dy * scale) / 2.0,
  )
}

///|
/// Circular shading starts at the focus and reaches the farthest corner
/// of the tile. A focus rectangle with area needs a different shading.
fn gradient_shape(
  box : PaintBox,
  gradient : @oxml.Gradient,
) -> @pagelayout.GradientShape? {
  if (box.rotated && gradient.rotate_with_shape == Some(false)) ||
    gradient.extension
    .iter()
    .any(e => {
      e.name.local_name == "tileRect" &&
      e.attributes.iter().any(a => a.1 != "0")
    }) {
    return None
  }
  match gradient.direction {
    Linear(angle, scaled) => Some(linear_gradient(box, angle, scaled))
    PathCircle(focus) => {
      let (x, y) = match focus {
        None => (box.width / 2.0, box.height / 2.0)
        Some(rect) => {
          guard (rect.left.value() + rect.right.value() - 100.0).abs() < 1.0e-8 &&
            (rect.top.value() + rect.bottom.value() - 100.0).abs() < 1.0e-8 else {
            return None
          }
          (
            box.width * rect.left.value() / 100.0,
            box.height * rect.top.value() / 100.0,
          )
        }
      }
      let dx = @cmp.maximum(x, box.width - x)
      let dy = @cmp.maximum(y, box.height - y)
      let radius = (dx * dx + dy * dy).sqrt()
      Some(Radial(x1=x, y1=y, r1=0.0, x2=x, y2=y, r2=radius))
    }
    PathRect(_) | PathShape(_) => None
  }
}

///|
/// Preserve sharp transitions and pad missing endpoints with both the
/// colour and opacity of the nearest stop. Keep uniform opacity in Alpha
/// so ordinary gradients need no transparency mask.
fn path_paint(
  context : SlideContext,
  box : PaintBox,
  fill : @oxml.Fill,
) -> (@pagelayout.Paint, Double)? raise {
  guard fill is GradientFill(source) &&
    gradient_shape(box, source) is Some(shape) else {
    return fill_color(context, fill).map(pair => (Solid(pair.0), pair.1))
  }
  if source.stops is [only] {
    let (rgb, alpha) = color(context, only.color)
    return Some((Solid(rgb), alpha))
  }
  let sorted = source.stops.copy()
  sorted
  .mut_view()
  .stable_sort_by((a, b) => a.position.value().compare(b.position.value()))
  let stops : Array[@pagelayout.GradientStop] = []
  let alphas = []
  for stop in sorted {
    let (rgb, alpha) = color(context, stop.color)
    let offset = stop.position.to_ooxml().clamp(min=0, max=100000).to_double() /
      100000.0
    if stops.is_empty() && offset > 0.0 {
      stops.push({ offset: 0.0, color: rgb, })
      alphas.push(alpha)
    }
    stops.push({ offset, color: rgb, })
    alphas.push(alpha)
  }
  guard stops.last() is Some(last) else { return None }
  if last.offset < 1.0 {
    stops.push({ ..last, offset: 1.0, })
    alphas.push(alphas[alphas.length() - 1])
  }
  let gradient = @pagelayout.Gradient::{
    shape,
    stops,
    transform: @pagelayout.identity,
  }
  if alphas.iter().all(a => a == alphas[0]) {
    Some((GradientPaint(gradient), alphas[0]))
  } else {
    Some((GradientWithAlpha(gradient, alphas), 1.0))
  }
}
