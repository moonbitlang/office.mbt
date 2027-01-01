///|
fn vector_deck(
  children : String,
  external~ : Bool = false,
  dimensions~ : String = "",
) -> Bytes raise {
  let shape =
    $|<p:pic xmlns:r="\{@oxml.office_relationships_ns}" xmlns:asvg="\{@oxml.svg_ns}">
    $|<p:nvPicPr><p:cNvPr id="2" name="vector"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr>
    $|<p:blipFill><a:blip r:embed="rPng"><a:extLst><a:ext uri="\{@oxml.svg_blip_ext_uri}">
    $|<asvg:svgBlip r:embed="rSvg"/></a:ext></a:extLst></a:blip><a:stretch><a:fillRect/></a:stretch></p:blipFill>
    $|<p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="1270000" cy="1270000"/></a:xfrm>
    $|<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr></p:pic>
  let archive = @zip.read_all(source_package([source_slide(shape)], [0]))
  let part = "[Content_Types].xml"
  let types = @utf8.decode(archive.get(part).unwrap()).replace(
    old="</Types>",
    new="<Default Extension=\"svg\" ContentType=\"image/svg+xml\"/></Types>",
  )
  assert_true(archive.replace(part, @utf8.encode(types)))
  let target = if external {
    "TargetMode=\"External\" Target=\"https://example.invalid/icon.svg\""
  } else {
    "Target=\"../media/icon.svg\""
  }
  archive.insert(
    "ppt/slides/_rels/slide0.xml.rels",
    preview_rels(
      "<Relationship Id=\"rPng\" Type=\"\{@opc.rt_image}\" Target=\"../media/fallback.png\"/>" +
      "<Relationship Id=\"rSvg\" Type=\"\{@opc.rt_image}\" \{target}/>",
    ),
  )
  archive.insert("ppt/media/fallback.png", b"raster")
  archive.insert(
    "ppt/media/icon.svg",
    @utf8.encode(
      "<svg xmlns=\"http://www.w3.org/2000/svg\" \{dimensions} viewBox=\"10 20 200 100\">\{children}</svg>",
    ),
  )
  @zip.write(archive)
}

///|
test "an SVG alternate is fitted to the picture, painted as vectors and never pasted as markup" {
  let svg =
    #|<rect x="10" y="20" width="200" height="100" fill="#2161EE"/>
    #|<circle cx="57" cy="70" r="4" fill="black"/><line x1="10" y1="20" x2="40" y2="20" stroke="white"/>
    #|<text x="110" y="70" fill="white" font-size="24" text-anchor="middle">SVG</text>
  let result = layout_presentation(
    vector_deck(svg),
    allow_bundled_fallbacks=true,
  )
  let ops = graphic_ops(result.model, 0)
  assert_true(balanced(ops))
  assert_true(
    ops.any(op => op is Transform({ a: 0.5, d: 0.5, e: -5, f: 15, .. })),
  )
  assert_eq(path_fills(ops), ["33,97,238", "0,0,0"])
  assert_false(ops.any(op => op is Image(_)))
  assert_eq(text_runs(result.model, 0).map(run => run.text), ["SVG"])
  let rendered = @svg.render_page(result.model, 0)
  assert_false(rendered.contains("<circle") || rendered.contains("data:image"))
}

///|
test "SVG uses its own viewport before stretching to a nonsquare picture transform" {
  let picture = vector_deck(
    "<rect x=\"10\" y=\"20\" width=\"200\" height=\"100\"/>",
    dimensions="width=\"200px\" height=\"100\"",
  )
  let result = layout_presentation(picture)
  assert_true(
    graphic_ops(result.model, 0).any(op => {
      op is Transform({ a: 0.5, d: 1.0, e: -5, f: -20, .. })
    }),
  )
}

///|
test "unusable SVG alternates roll back paths, labels and substitutions before the raster" {
  let partial =
    #|<rect width="80" height="80" fill="#00ABCD"/><text x="20" y="40">discard</text>
  for
    bytes in [
      vector_deck(partial + "<g><path/></g>"),
      vector_deck(partial + "<text x=\"0\" y=\"0\">𐌰</text><g/>"),
      vector_deck(partial + "<script>unhandled</script>"),
      vector_deck(partial + "<rect width=\"12px\" height=\"15\"/>"),
      vector_deck(partial, external=true),
      vector_deck(partial, dimensions="height=\"0\""),
    ] {
    let result = layout_presentation(
      bytes,
      allow_bundled_fallbacks=true,
      skip_unsupported=true,
    )
    let ops = graphic_ops(result.model, 0)
    assert_true(balanced(ops))
    assert_eq(ops.filter(op => op is Image(_)).length(), 1)
    assert_true(path_fills(ops).is_empty() && result.model.fonts.is_empty())
    assert_true(result.font_substitutions.is_empty())
    assert_false(result.fonts.is_registered(GothicSymbols))
    assert_eq(result.images_omitted, 0)
    assert_true(
      result.unsupported is [{ outcome: Approximated, detail, .. }] &&
      detail.contains("raster fallback"),
    )
    try layout_presentation(bytes, allow_bundled_fallbacks=true) catch {
      Unsupported(message) => assert_true(message.contains("SVG"))
      error => raise error
    } noraise {
      _ => fail("strict rendering silently replaced the SVG")
    }
  }
}

///|
test "gradient and hatch text paint within a run clip, leaving following text unmasked" {
  let body =
    #|<p:txBody><a:bodyPr wrap="none"/><a:lstStyle><a:defPPr><a:defRPr sz="1000"><a:latin typeface="Probe"/></a:defRPr></a:defPPr></a:lstStyle>
    #|<a:p><a:r><a:rPr><a:gradFill><a:gsLst>
    #|<a:gs pos="0"><a:srgbClr val="FF0000"/></a:gs><a:gs pos="100000"><a:srgbClr val="0000FF"/></a:gs>
    #|</a:gsLst><a:lin ang="0" scaled="0"/></a:gradFill></a:rPr><a:t>AB</a:t></a:r>
    #|<a:r><a:rPr><a:pattFill prst="ltDnDiag"><a:fgClr><a:srgbClr val="123456"/></a:fgClr>
    #|<a:bgClr><a:srgbClr val="FFFFFF"/></a:bgClr></a:pattFill></a:rPr><a:t>BA</a:t></a:r>
    #|<a:r><a:t>A</a:t></a:r></a:p></p:txBody>
  let layout = text_feature_slide(body)
  let ops = graphic_ops(layout.model, 0)
  assert_true(balanced(ops) && layout.model.validate().is_empty())
  assert_eq(
    ops.filter_map(op => {
      match op {
        ClipText(r) => Some(r.text)
        _ => None
      }
    }),
    ["AB", "BA"],
  )
  assert_eq(text_runs(layout.model, 0).map(r => r.text), ["A"])
  assert_true(
    ops.any(op => {
      op is Path({ stroke: Some(Solid(c)), .. }) && c.to_hex() == "#123456"
    }),
  )
  let svg = @svg.render_page(layout.model, 0)
  assert_true(svg.contains("<linearGradient") && svg.contains("clip-path="))
  assert_true(svg.contains(">AB</text>") && svg.contains(">BA</text>"))
}

///|
test "arrowheads use the outward direction of the first and last nonzero tangents" {
  let line =
    #|<a:ln w="12700"><a:solidFill><a:srgbClr val="0000FF"/></a:solidFill>
    #|<a:headEnd type="arrow"/><a:tailEnd type="triangle" len="lg"/></a:ln>
  let shape = source_shape("", fill=line).replace(
    old="prst=\"rect\"",
    new="prst=\"line\"",
  )
  let result = layout_presentation(source_package([source_slide(shape)], [0]))
  let ops = graphic_ops(result.model, 0)
  assert_true(
    ops.any(op => {
      op
      is Path(
        {
          segments: [MoveTo(x, y), LineTo(0, 0), LineTo(x2, y2)],
          fill: None,
          stroke: Some(_),
          ..
        },
      ) &&
      x > 0 &&
      y > 0 &&
      x2 > 0 &&
      y2 > 0
    }),
  )
  assert_true(
    ops.any(op => {
      op
      is Path(
        {
          segments: [MoveTo(100, 100), LineTo(x, y), LineTo(u, v), Close],
          fill: Some(Solid(c)),
          ..
        },
      ) &&
      x < 100 &&
      y < 100 &&
      u < 100 &&
      v < 100 &&
      c.to_hex() == "#0000ff"
    }),
  )
}

///|
test "a glow uses one selectable run, its own opacity and the original colour" {
  let body =
    #|<p:txBody><a:bodyPr/><a:p><a:r><a:rPr sz="1600">
    #|<a:solidFill><a:srgbClr val="1F4E79"/></a:solidFill>
    #|<a:effectLst><a:glow rad="63500"><a:srgbClr val="4C8CE6"><a:alpha val="75000"/></a:srgbClr></a:glow></a:effectLst>
    #|<a:latin typeface="Probe"/></a:rPr><a:t>AB</a:t></a:r></a:p></p:txBody>
  let result = text_feature_slide(body)
  let ops = graphic_ops(result.model, 0)
  assert_true(
    ops.any(op => {
      op is GlowingText({ text: "AB", color: ink, .. }, glow, 5) &&
      ink.to_hex() == "#1f4e79" &&
      glow.to_hex() == "#4c8ce6"
    }),
  )
  assert_true(ops.any(op => op is Alpha(1, 0.75)))
  assert_true(result.model.validate().is_empty())
  let svg = @svg.render_page(result.model, 0)
  assert_true(
    svg.contains("<feGaussianBlur") && svg.contains("flood-opacity=\"0.75\""),
  )
  assert_eq(svg.split(">AB</text>").count(), 2)
}

///|
test "light diagonals keep their slide grid across fractional shape offsets" {
  fn pattern(id : Int32, preset : String, x : Int32, y : Int32) -> String {
    let fill =
      $|<a:pattFill prst="\{preset}"><a:fgClr><a:srgbClr val="00FFFF"><a:alpha val="75000"/></a:srgbClr></a:fgClr>
      $|<a:bgClr><a:srgbClr val="0000FF"><a:alpha val="25000"/></a:srgbClr></a:bgClr></a:pattFill>
    source_shape("", id~, fill~).replace(
      old="<a:off x=\"0\" y=\"0\"",
      new="<a:off x=\"\{x}\" y=\"\{y}\"",
    )
  }
  let shapes = pattern(1, "ltDnDiag", 0, 0) +
    pattern(2, "ltDnDiag", 19050, 28575) +
    pattern(3, "ltUpDiag", 19050, 28575)
  let layout = layout_presentation(source_package([source_slide(shapes)], [0]))
  let ops = graphic_ops(layout.model, 0)
  assert_true(balanced(ops) && layout.model.validate().is_empty())
  assert_eq(ops.filter(op => op is Alpha(0.25, 0.75)).length(), 3)
  let tiles = ops.filter_map(op => {
    match op {
      Path({ stroke: Some(Solid(c)), segments, stroke_style, .. }) if c.to_hex() ==
        "#00ffff" => Some((segments, stroke_style))
      _ => None
    }
  })
  assert_eq(tiles.length(), 3)
  for i, tile in tiles {
    let (segments, style) = tile
    assert_eq(style.dash, [1.0, 3.0])
    assert_true(style.width is Width(1))
    let (x, y) = if i == 0 { (0.0, 0.0) } else { (1.5, 2.25) }
    let mut rows = 0
    for j in 0..<(segments.length() / 2) {
      guard segments[j * 2] is MoveTo(left, yc) &&
        segments[j * 2 + 1] is LineTo(right, end_y) else {
        fail("each row must be one horizontal line")
      }
      assert_true(yc == end_y && left <= 0 && right >= 100)
      let row = yc + y - 0.5
      if row >= 3 && row < 100 {
        assert_eq(row, row.floor())
        let phase = if i == 2 { -1.0 - row } else { row }
        let period = (left + x - phase) / 4
        assert_eq(period, period.floor())
        rows += 1
      }
    }
    assert_eq(rows, 97)
  }
  let svg = @svg.render_page(layout.model, 0)
  assert_true(svg.contains("shape-rendering=\"crispEdges\""))
  assert_true(svg.contains("opacity=\"0.75\""))
  assert_false(svg.contains("stroke-dasharray=\"1 3\""))
  let (tall, _) = light_diagonal_rows((0, 0), 10, 100000, false)
  assert_true(tall.length() <= 2 * (4096 + 17))
}

///|
test "alternate SVG labels preserve Arial cap height and the authored anchor only for the implicit substitute" {
  let source =
    #|<text x="110" y="70" fill="white" font-family="sans-serif" font-size="24" text-anchor="middle">AB</text>
  let deck = vector_deck(source)
  let implicit = layout_presentation(deck, allow_bundled_fallbacks=true)
  let run = text_runs(implicit.model, 0)[0]
  assert_eq(run.x_pt, -run.width_pt() / 2)
  assert_true(
    graphic_ops(implicit.model, 0).any(op => {
      op is Transform({ a: 1.0, d, e: 110.0, f: 70.0, .. }) &&
      (d * 1409 - 1467).abs() < 0.0001
    }),
  )
  let fonts = @fonts.FontRegistry::new()
  fonts.register("Arial", @testfonts.probe_ttf()) |> ignore
  let custom = layout_presentation(deck, fonts~, allow_bundled_fallbacks=true)
  let chain = layout_presentation(
    deck,
    font_fallbacks={ "Arial": ["Liberation Sans"] },
    allow_bundled_fallbacks=true,
  )
  for result in [custom, chain] {
    assert_true(
      graphic_ops(result.model, 0).any(op => {
        op is Transform({ a: 1.0, d: 1.0, e: 110.0, f: 70.0, .. })
      }),
    )
  }
}
