///|
/// The graphic starts at (10, 20). Row zero has its first dot at page
/// x = 8 (descending) or 7 (ascending).
fn square_rows(
  up : Bool,
  opacity~ : Double = 1.0,
  shifted_clip~ : Bool = false,
  phase~ : Double = 0.0,
) -> Array[@pagelayout.GraphicOp] {
  let box = [@pagelayout.PathSegment::Rectangle(0, 0, 17.5, 8)]
  let rows = []
  for i in 0..<8 {
    let x = (if up { -3 - i % 4 } else { -2 + i % 4 }).to_double()
    let y = i.to_double() + 0.5
    rows.push(@pagelayout.PathSegment::MoveTo(x, y))
    rows.push(LineTo(17.5, y))
  }
  [
    Save,
    Alpha(1, opacity),
    red_path(box),
    Clip(if shifted_clip { [Rectangle(1, 0, 17.5, 8)] } else { box }, NonZero),
    Path({
      segments: rows,
      fill: None,
      fill_rule: NonZero,
      stroke: Some(Solid(@pagelayout.Color::rgb(0, 0, 255))),
      stroke_style: {
        ..@pagelayout.StrokeStyle::default(),
        dash: [1, 3],
        dash_phase: phase,
      },
    }),
    Restore,
  ]
}

///|
test "opaque square hatches share interpolated tiles with the correct slope and phase" {
  for up in [false, true] {
    let ops = square_rows(up)
    ops.append(square_rows(up))
    ops.push(Transform({ ..@pagelayout.identity, e: 16, f: 8, }))
    ops.append(square_rows(up))
    let model = graphic_model(ops)
    assert_true(model.validate().is_empty())
    let bytes = @pdf.render_pdf(model)
    let text = as_decoded_text(bytes)
    assert_false(text.contains("[1 3] 0 d"))
    assert_eq(text.split("/Pattern cs").count(), 4)
    assert_true(text.contains("17.5 -8 re W n"))
    let file = as_text(bytes)
    assert_eq(file.split("/PatternType 1").count(), 3)
    assert_eq(file.split("/Subtype /Image").count(), 2)
    assert_true(file.contains("/Interpolate true"))
    let doc = @pdflite.pdf_decompress_pdf(
      @pdflite.pdf_read_document_from_bytes(bytes),
    )
    let tiles = []
    doc.iter_stream(stream => {
      let rgb = stream.stream_bytes()
      if rgb.length() == 64 * 64 * 3 {
        tiles.push(rgb)
      }
    })
    assert_eq(tiles.length(), 1)
    for y in 0..<8 {
      for x in 0..<8 {
        let offset = (y * 8 * 64 + x * 8) * 3
        let dot = if up { (x + y) % 4 == 3 } else { x % 4 == y % 4 }
        assert_eq(tiles[0][offset], if dot { b'\x00' } else { b'\xff' })
        assert_eq(tiles[0][offset + 2], if dot { b'\xff' } else { b'\x00' })
      }
    }
  }
}

///|
test "transparent dots, partial backgrounds and shifted dashes retain vector compositing" {
  fn under(m : @pagelayout.Matrix) -> Array[@pagelayout.GraphicOp] {
    let ops : Array[@pagelayout.GraphicOp] = [Transform(m)]
    ops.append(square_rows(false))
    ops
  }
  for
    ops in [
      under({ ..@pagelayout.identity, e: 1, }),
      under({ ..@pagelayout.identity, f: 0.5, }),
      under({ a: 0, b: 1, c: -1, d: 0, e: 10, f: 0, }),
      square_rows(false, opacity=0.5),
      square_rows(false, shifted_clip=true),
      square_rows(true, phase=0.25),
    ] {
    let bytes = @pdf.render_pdf(graphic_model(ops))
    assert_false(as_text(bytes).contains("/PatternType 1"))
    assert_true(as_decoded_text(bytes).contains("[1 3]"))
  }
}
