///|
/// PowerPoint exports slide text on a 300 dpi baseline grid. Halfway
/// positions go towards the top of the slide. Allow for a few ulps when
/// adding a fractional frame origin to the local baseline.
fn SlideContext::pdf_baseline(self : SlideContext, y : Double) -> Double {
  guard self.pdf_text_metrics else { return y }
  let origin = self.slide_offset.1
  let steps = (origin + y) * 300 / 72
  (steps - 0.5 - 1.0e-8).ceil() * 72 / 300 - origin
}

///|
/// Text effects are painted in the same local coordinates as the text.
fn draw_measured_run(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  run : MeasuredRun,
  x : Double,
  baseline : Double,
  preserve_size~ : Bool = false,
) -> Unit raise {
  let style = run.style
  let source = style.source
  // PowerPoint's PDF text matrix uses a whole point em. Snap only the
  // displayed size, after line breaks, script offsets and advances are
  // known. A sub-point size must never round to an invisible glyph.
  let size_pt = if context.pdf_text_metrics && !preserve_size && style.size >= 1 {
    style.size.round()
  } else {
    style.size
  }
  let glyphs = @pagelayout.GlyphRun::{
    font: context.model.add_font(style.font),
    size_pt,
    x_pt: x,
    baseline_pt: baseline,
    text: run.text,
    advances_pt: run.advances,
    color: style.color,
  }
  let mut outline = None
  if source.outline is Some(stroke) &&
    stroke.fill is Some(fill) &&
    fill_color(context, fill) is Some((ink, opacity)) {
    outline = Some((ink, opacity, stroke.width.map(emu).unwrap_or(1.0)))
  }
  if source.text_effects.bind(e => e.glow) is Some(glow) && emu(glow.rad) > 0.0 {
    let (ink, opacity) = color(context, glow.color)
    let radius = emu(glow.rad)
    let plain = outline is None &&
      !(source.fill is Some(GradientFill(_) | PatternFill(_)))
    ops.push(Alpha(if plain { style.alpha } else { 0 }, opacity))
    ops.push(GlowingText(glyphs, ink, radius))
    if plain {
      ops.push(Alpha(style.alpha, style.alpha))
      return
    }
  }
  let mut clipped = false
  if source.fill is Some(GradientFill(_) | PatternFill(_) as fill) &&
    (!is_link(source) || source.hyperlink_color == Some(HlinkColorText)) &&
    glyphs.width_pt() > 0.0 {
    // Include the overhang of italic letters and descenders in the mask.
    let ascent = style.face.ascent_pt(style.size)
    let height = ascent - style.face.typographic_descent_pt(style.size)
    let pad = style.size
    let box = PaintBox::{ width: glyphs.width_pt(), height, rotated: false, }
    ops.push(Save)
    ops.push(ClipText(glyphs))
    ops.push(Transform({ ..@pagelayout.identity, e: x, f: baseline - ascent, }))
    paint_path(
      context.translated(x, baseline - ascent),
      ops,
      box,
      [Rectangle(-pad, -pad, box.width + pad * 2, height + pad * 2)],
      Some(fill),
      None,
    )
    ops.push(Restore)
    clipped = true
  }
  match outline {
    Some((ink, opacity, width)) => {
      ops.push(Alpha(style.alpha, opacity))
      ops.push(
        PaintedText(glyphs, {
          fill: !clipped && style.alpha > 0,
          stroke: Some(ink),
          stroke_style: {
            ..@pagelayout.StrokeStyle::default(),
            width: if width > 0 {
              Width(width)
            } else {
              Hairline
            },
            join: RoundJoin,
          },
        }),
      )
    }
    None if !clipped => {
      ops.push(Alpha(style.alpha, style.alpha))
      ops.push(Text(glyphs))
    }
    None => ()
  }
  if clipped || outline is Some(_) {
    ops.push(Alpha(style.alpha, style.alpha))
  }
}
