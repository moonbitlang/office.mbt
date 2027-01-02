///|
fn table_deck(rows : String, properties~ : String = "") -> Bytes raise {
  let table =
    $|<a:tbl><a:tblPr>\{properties}</a:tblPr>
    $|<a:tblGrid><a:gridCol w="254000"/><a:gridCol w="381000"/></a:tblGrid>
    $|\{rows}</a:tbl>
  let frame = table_frame(2).replace(old="<a:tbl/>", new=table)
  source_package([source_slide(frame)], [0])
}

///|
test "PPTX table scales the grid, skips covered text and keeps a merged header readable" {
  let rows =
    #|<a:tr h="0"><a:tc gridSpan="2"><a:txBody><a:bodyPr/><a:p><a:r>
    #|<a:rPr sz="1000"><a:latin typeface="Probe"/></a:rPr><a:t>A</a:t>
    #|</a:r></a:p></a:txBody><a:tcPr marL="12700" anchor="ctr">
    #|<a:solidFill><a:srgbClr val="000000"><a:lumMod val="20000"/><a:lumOff val="80000"/></a:srgbClr></a:solidFill>
    #|</a:tcPr></a:tc>
    #|<a:tc hMerge="1"><a:txBody><a:p><a:r><a:t>covered</a:t></a:r></a:p></a:txBody></a:tc></a:tr>
    #|<a:tr h="0"><a:tc/><a:tc><a:txBody><a:bodyPr/><a:p><a:r>
    #|<a:rPr sz="1000"><a:latin typeface="Probe"/></a:rPr><a:t>B</a:t>
    #|</a:r></a:p></a:txBody></a:tc></a:tr>
  let layout = layout_presentation(table_deck(rows), fonts=probe_fonts())
  let ops = graphic_ops(layout.model, 0)
  assert_true(balanced(ops))
  assert_true(layout.model.validate().is_empty())
  assert_eq(path_fills(ops), ["204,204,204"])
  guard text_runs(layout.model, 0) is [a, b] else { fail("expected two cells") }
  assert_eq((a.text, b.text), ("A", "B"))
  assert_eq(a.x_pt, 1.0)
  assert_true(a.baseline_pt > b.baseline_pt)
  assert_true(ops.any(op => op is Clip([Rectangle(0, 0, 100, 50)], _)))
  assert_true(ops.any(op => op is Transform({ e: 40, f: 50, .. })))
  let vertical = ops.filter_map(op => {
    match op {
      Path({ segments: [MoveTo(40, y), LineTo(40, end)], .. }) => Some((y, end))
      _ => None
    }
  })
  assert_eq(vertical, [(50.0, 100.0)])
}

///|
test "PPTX table row spans retain the exterior edge and explicit noFill" {
  let rows =
    #|<a:tr h="317500"><a:tc rowSpan="2">
    #|<a:tcPr><a:lnR><a:noFill/></a:lnR></a:tcPr></a:tc><a:tc/></a:tr>
    #|<a:tr h="0"><a:tc vMerge="1"/><a:tc/></a:tr>
  let layout = layout_presentation(table_deck(rows))
  let ops = graphic_ops(layout.model, 0)
  assert_true(
    ops.any(op => {
      op is Path({ segments: [MoveTo(40, 25), LineTo(100, 25)], .. })
    }),
  )
  assert_false(
    ops.any(op => op is Path({ segments: [MoveTo(0, 25), LineTo(40, 25)], .. })),
  )
  assert_false(
    ops.any(op => op is Path({ segments: [MoveTo(40, _), LineTo(40, _)], .. })),
  )
}

///|
test "PPTX malformed table grid rolls back just that frame in preview" {
  let bytes = table_deck(
    "<a:tr h=\"127000\"><a:tc/><a:tc/></a:tr><a:tr h=\"127000\"><a:tc gridSpan=\"9999999\"/><a:tc/></a:tr>",
  )
  try layout_presentation(bytes) catch {
    InvalidPresentation(message) => assert_true(message.contains("table merge"))
    error => raise error
  } noraise {
    _ => fail("outside table grid")
  }
  let preview = layout_presentation(bytes, skip_unsupported=true)
  assert_true(preview.unsupported is [{ outcome: Omitted, .. }])
  assert_true(graphic_ops(preview.model, 0).is_empty())
}

///|
test "PPTX embedded table style applies band, heading and local run overrides" {
  let table =
    #|<a:tbl><a:tblPr firstRow="1" bandRow="1"/>
    #|<a:tblGrid><a:gridCol w="1"/><a:gridCol w="1"/></a:tblGrid>
    #|<a:tr h="1"><a:tc><a:txBody><a:bodyPr/><a:p>
    #|<a:pPr><a:defRPr sz="1200"><a:latin typeface="Probe"/></a:defRPr></a:pPr>
    #|<a:r><a:t>A</a:t></a:r><a:r><a:rPr b="0"><a:solidFill><a:srgbClr val="112233"/></a:solidFill></a:rPr><a:t>B</a:t></a:r>
    #|</a:p></a:txBody></a:tc><a:tc><a:tcPr><a:noFill/></a:tcPr></a:tc></a:tr>
    #|<a:tr h="1"><a:tc/><a:tc><a:tcPr><a:solidFill><a:srgbClr val="004400"/></a:solidFill></a:tcPr></a:tc></a:tr>
    #|<a:tr h="1"><a:tc/><a:tc/></a:tr></a:tbl>
  let frame = test_frame(7, @oxml.graphic_data_table_uri, table)
  let links =
    $|<Relationship Id="styles" Type="\{@opc.rt_table_styles}" Target="themes/styles.xml"/>
  let archive = @zip.read_all(
    source_package([source_slide(frame)], [0], extra_rels=links),
  )
  let styles =
    $|<a:tblStyleLst xmlns:a="\{@oxml.drawing_ns}" def="example">
    $|<a:tblStyle styleId="EXAMPLE"><a:wholeTbl><a:tcStyle>
    $|<a:fill><a:solidFill><a:srgbClr val="EEEEEE"/></a:solidFill></a:fill></a:tcStyle></a:wholeTbl>
    $|<a:band1H><a:tcStyle><a:fill><a:solidFill><a:srgbClr val="DDDDDD"/></a:solidFill></a:fill></a:tcStyle></a:band1H>
    $|<a:firstRow><a:tcTxStyle b="on"><a:srgbClr val="FFFFFF"/></a:tcTxStyle>
    $|<a:tcStyle><a:tcBdr><a:bottom><a:ln w="25400"><a:solidFill><a:srgbClr val="333333"/></a:solidFill></a:ln></a:bottom></a:tcBdr>
    $|<a:fill><a:solidFill><a:srgbClr val="0000CC"/></a:solidFill></a:fill></a:tcStyle></a:firstRow>
    $|</a:tblStyle></a:tblStyleLst>
  archive.insert("ppt/themes/styles.xml", @utf8.encode(styles))
  let layout = layout_presentation(@zip.write(archive), fonts=probe_fonts())
  let ops = graphic_ops(layout.model, 0)
  assert_eq(path_fills(ops), [
    "0,0,204", "221,221,221", "0,68,0", "238,238,238", "238,238,238",
  ])
  guard text_runs(layout.model, 0) is [a, b] else { fail("missing heading") }
  assert_true(layout.model.fonts[a.font].bold)
  assert_false(layout.model.fonts[b.font].bold)
  assert_eq((a.size_pt, b.size_pt), (12.0, 12.0))
  assert_eq((a.color.to_hex(), b.color.to_hex()), ("#ffffff", "#112233"))
  assert_eq(ops.filter(op => op is Path({ stroke: Some(_), .. })).length(), 2)
}

///|
test "PPTX built-in table styles use the theme when a style definition is absent" {
  let table =
    $|<a:tbl><a:tblPr firstRow="1" bandRow="1" rtl="1">
    $|<a:tableStyleId>\{@slide.TableStylePreset::MediumStyle2Accent1.guid()}</a:tableStyleId>
    $|</a:tblPr><a:tblGrid><a:gridCol w="1"/><a:gridCol w="3"/></a:tblGrid>
    $|<a:tr h="1"><a:tc/><a:tc/></a:tr><a:tr h="1"><a:tc/><a:tc/></a:tr></a:tbl>
  let frame = test_frame(7, @oxml.graphic_data_table_uri, table)
  let layout = layout_presentation(styled_deck(frame))
  let ops = graphic_ops(layout.model, 0)
  guard path_fills(ops) is [first, second, band, last] else {
    fail("expected a two-row table")
  }
  assert_eq((first, second), ("236,72,153", "236,72,153"))
  assert_true(band == last && band != first)
  assert_true(ops.any(op => op is Transform({ e: 75, f: 0, .. })))
  let none = frame.replace(
    old=@slide.TableStylePreset::MediumStyle2Accent1.guid(),
    new=@slide.TableStylePreset::NoStyleNoGrid.guid(),
  )
  let plain = layout_presentation(styled_deck(none))
  assert_false(graphic_ops(plain.model, 0).any(op => op is Path(_)))
}

///|
test "fixed row heights override a taller frame and light tints mix in linear light" {
  let rows =
    #|<a:tr h="457200"><a:tc><a:tcPr><a:solidFill><a:srgbClr val="5B9BD5">
    #|<a:tint val="40000"/></a:srgbClr></a:solidFill></a:tcPr></a:tc><a:tc/></a:tr>
    #|<a:tr h="457200"><a:tc><a:tcPr><a:solidFill><a:srgbClr val="5B9BD5">
    #|<a:tint val="20000"/></a:srgbClr></a:solidFill></a:tcPr></a:tc><a:tc/></a:tr>
  let layout = layout_presentation(table_deck(rows))
  let ops = graphic_ops(layout.model, 0)
  assert_eq(path_fills(ops), ["210,222,239", "234,239,247"])
  assert_true(
    ops.any(op => op is Path({ segments: [MoveTo(_, 72), LineTo(_, 72)], .. })),
  )
  assert_false(
    ops.any(op => op is Path({ segments: [MoveTo(_, 100), LineTo(_, 100)], .. })),
  )
}

///|
test "merged borders extend along the perimeter and resolve shared segments individually" {
  let rows =
    #|<a:tr h="0"><a:tc gridSpan="2"><a:tcPr>
    #|<a:lnT w="19050"><a:solidFill><a:srgbClr val="C0392B"/></a:solidFill></a:lnT>
    #|<a:lnB w="19050"><a:solidFill><a:srgbClr val="C0392B"/></a:solidFill></a:lnB>
    #|</a:tcPr></a:tc><a:tc hMerge="1"/></a:tr>
    #|<a:tr h="0"><a:tc/><a:tc/></a:tr>
  fn edge_colors(source : String) -> Array[String] raise {
    let layout = layout_presentation(table_deck(source))
    graphic_ops(layout.model, 0).filter_map(op => {
      match op {
        Path(
          {
            segments: [MoveTo(_, y), LineTo(_, end)],
            stroke: Some(Solid(ink)),
            ..
          },
        ) if y == end && y <= 50 => Some(ink.to_hex())
        _ => None
      }
    })
  }
  assert_eq(edge_colors(rows), ["#c0392b", "#c0392b", "#c0392b", "#000000"])
  let custom =
    #|<a:tc hMerge="1"><a:tcPr><a:lnB><a:solidFill><a:srgbClr val="336699"/></a:solidFill></a:lnB></a:tcPr></a:tc>
  assert_eq(
    edge_colors(rows.replace(old="<a:tc hMerge=\"1\"/>", new=custom))[3],
    "#336699",
  )
}

///|
test "automatic rows measure wrapped text without trailing interline space" {
  fn layout(height : Int32, first : String) -> PresentationLayout raise {
    fn row(height : Int32, source : String) -> String {
      let xml =
        $|<a:tr h="\{height}"><a:tc><a:txBody><a:bodyPr/><a:p>
        $|<a:pPr><a:lnSpc><a:spcPct val="115000"/></a:lnSpc>
        $|<a:defRPr sz="1100"><a:latin typeface="Calibri"/></a:defRPr></a:pPr>
        $|\{source}</a:p></a:txBody><a:tcPr marT="0" marB="0"/></a:tc></a:tr>
      xml
    }
    let table =
      $|<a:tbl><a:tblGrid><a:gridCol w="1270000"/></a:tblGrid>
      $|\{row(height, first)}
      $|\{row(height, "<a:r><a:t>B</a:t></a:r>")}</a:tbl>
    let frame = test_frame(2, @oxml.graphic_data_table_uri, table).replace(
      old="cy=\"1270000\"",
      new="cy=\"385572\"",
    )
    layout_presentation(
      source_package([source_slide(frame)], [0]),
      allow_bundled_fallbacks=true,
    )
  }
  let single = "<a:r><a:t>A</a:t></a:r>"
  let automatic = layout(0, single)
  let ops = graphic_ops(automatic.model, 0)
  assert_true(automatic.model.validate().is_empty() && balanced(ops))
  assert_eq(text_runs(automatic.model, 0).map(r => r.baseline_pt), [11.0, 11.0])
  // 115% of a 13.2 pt line, from the baseline to the natural descent.
  assert_true(
    ops.any(op => op is Transform({ f, .. }) && (f - 14.29).abs() < 0.01),
  )
  let multi = layout(0, single + "<a:br/>" + single)
  assert_true(
    graphic_ops(multi.model, 0).any(op => {
      op is Transform({ f, .. }) && (f - 29.47).abs() < 0.01
    }),
  )
  let fixed = layout(192786, single)
  assert_true(
    graphic_ops(fixed.model, 0).any(op => {
      op is Transform({ f, .. }) && (f - 15.18).abs() < 0.001
    }),
  )
}
