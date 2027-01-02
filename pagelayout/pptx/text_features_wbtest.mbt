///|
fn text_feature_slide(body : String) -> PresentationLayout raise {
  layout_presentation(
    source_package([source_slide(source_shape(body))], [0]),
    fonts=probe_fonts(),
    allow_bundled_fallbacks=true,
  )
}

///|
test "normal autofit scales runs and leading, omits outer paragraph spacing" {
  let body =
    #|<p:txBody><a:bodyPr tIns="0"><a:normAutofit fontScale="85000" lnSpcReduction="20000"/></a:bodyPr>
    #|<a:lstStyle><a:defPPr><a:spcBef><a:spcPct val="20000"/></a:spcBef>
    #|<a:defRPr sz="3200"><a:latin typeface="Probe"/></a:defRPr></a:defPPr></a:lstStyle>
    #|<a:p><a:r><a:t>A</a:t></a:r></a:p><a:p><a:r><a:t>B</a:t></a:r></a:p></p:txBody>
  let result = text_feature_slide(body)
  guard text_runs(result.model, 0) is [a, b] else { fail("lost fitted text") }
  assert_eq(a.size_pt, 27.2)
  assert_true((b.baseline_pt - a.baseline_pt - 27.2).abs() < 0.001)
  let plain = text_feature_slide(
    body.replace(old="<a:spcBef><a:spcPct val=\"20000\"/></a:spcBef>", new=""),
  )
  assert_eq(text_runs(plain.model, 0)[0].baseline_pt, a.baseline_pt)
}

///|
test "numbering levels preserve their parent, restart children and reserve marker width" {
  let text =
    #|<p:txBody><a:bodyPr/><a:lstStyle/>
    #|<a:p><a:pPr><a:buAutoNum type="arabicPeriod" startAt="3"/></a:pPr><a:r><a:t>A</a:t></a:r></a:p>
    #|<a:p><a:pPr lvl="1"><a:buAutoNum type="alphaLcParenR"/></a:pPr><a:r><a:t>B</a:t></a:r></a:p>
    #|<a:p><a:pPr lvl="1"><a:buAutoNum type="alphaLcParenR"/></a:pPr><a:r><a:t>C</a:t></a:r></a:p>
    #|<a:p><a:pPr><a:buAutoNum type="arabicPeriod"/></a:pPr><a:r><a:t>D</a:t></a:r></a:p>
    #|<a:p><a:pPr lvl="1"><a:buAutoNum type="alphaLcParenR"/></a:pPr><a:r><a:t>E</a:t></a:r></a:p>
    #|<a:p><a:r><a:t>F</a:t></a:r></a:p>
    #|<a:p><a:pPr><a:buAutoNum type="arabicPeriod"/></a:pPr><a:r><a:t>G</a:t></a:r></a:p></p:txBody>
  let runs = text_runs(text_feature_slide(text).model, 0)
  assert_eq(runs.map(r => r.text), [
    "3.", "A", "a)", "B", "b)", "C", "4.", "D", "a)", "E", "F", "1.", "G",
  ])
  assert_true(runs[1].x_pt >= runs[0].x_pt + runs[0].width_pt())
}

///|
test "fields use the visible slide order and fill an empty date-only placeholder" {
  let body =
    #|<p:txBody><a:bodyPr/><a:lstStyle/><a:p>
    #|<a:fld id="{157CDA79-22B3-42F7-B74B-071CCE259B12}" type="slidenum"><a:rPr/><a:t>77</a:t></a:fld></a:p></p:txBody>
  let date =
    #|<p:txBody><a:bodyPr wrap="none"/><a:lstStyle/><a:p>
    #|<a:fld id="{157CDA79-22B3-42F7-B74B-071CCE259B13}" type="datetime1"><a:rPr/></a:fld></a:p></p:txBody>
  let slide = source_slide(source_shape(body) + source_shape(date, id=2))
  let bytes = source_package([slide, slide], [1, 0])
  let model = layout_presentation(bytes, allow_bundled_fallbacks=true).model
  guard text_runs(model, 0) is [one, today] &&
    text_runs(model, 1) is [two, same] else {
    fail("missing field")
  }
  assert_eq((one.text, two.text), ("1", "2"))
  assert_true(today.text.contains("/") && today.text == same.text)
  let fields = FieldValues::{
    first_slide: 7L,
    today: Some(@time.date_time(2024, 2, 29).to_plain_date()),
  }
  let f = @slide.Field::{
    field_type: "datetime1",
    text: "",
    properties: @slide.RunProperties::default(),
    id: "",
    extension: [],
  }
  assert_eq(fields.text(2, f), "2024/2/29")
  assert_eq(fields.text(2, { ..f, field_type: "slidenum", }), "8")
  assert_eq(
    fields.text(2, { ..f, field_type: "unknown", text: "cache", }),
    "cache",
  )
}

///|
test "custom underline colour and thickness are independent of the face and strike" {
  let text =
    #|<p:txBody><a:bodyPr/><a:p><a:r><a:rPr u="sng" strike="sngStrike">
    #|<a:solidFill><a:srgbClr val="554F48"/></a:solidFill>
    #|<a:uLn w="15240"/><a:uFill><a:solidFill><a:srgbClr val="678979"/></a:solidFill></a:uFill>
    #|<a:latin typeface="Probe"/></a:rPr><a:t>A</a:t></a:r></a:p></p:txBody>
  let ops = graphic_ops(text_feature_slide(text).model, 0)
  let rules = ops.filter_map(op => {
    match op {
      Path(
        { stroke: Some(Solid(ink)), stroke_style: { width: Width(w), .. }, .. },
      ) => Some((ink.to_hex(), w))
      _ => None
    }
  })
  assert_eq(rules.length(), 2)
  assert_eq(rules[0], ("#678979", 1.2))
  assert_eq(rules[1].0, "#554f48")
}

///|
test "capitalisation precedes measurement, hyperlink decoration respects explicit none" {
  let text =
    $|<p:txBody xmlns:r="\{@oxml.office_relationships_ns}"><a:bodyPr/><a:p>
    $|<a:r><a:rPr cap="all"><a:hlinkClick r:id="link"/></a:rPr><a:t>Section</a:t></a:r>
    $|<a:r><a:rPr u="none"><a:hlinkClick r:id="link"/></a:rPr><a:t>A</a:t></a:r></a:p></p:txBody>
  let result = text_feature_slide(text)
  let runs = text_runs(result.model, 0)
  assert_eq(runs[0].text, "SECTION")
  assert_eq(runs[0].color.to_hex(), "#0000ff")
  assert_eq(
    graphic_ops(result.model, 0)
    .filter(op => op is Path({ stroke: Some(_), .. }))
    .length(),
    1,
  )
}

///|
test "breaks reserve their last line and nonempty lines ignore a larger paragraph mark" {
  let body =
    #|<p:txBody><a:bodyPr tIns="0" bIns="0" anchor="ctr"/><a:lstStyle><a:defPPr><a:defRPr sz="1000"><a:latin typeface="Probe"/></a:defRPr></a:defPPr></a:lstStyle>
    #|<a:p><a:r><a:t>A</a:t></a:r><a:br/><a:endParaRPr sz="1400"/></a:p>
    #|<a:p><a:r><a:t>B</a:t></a:r><a:endParaRPr sz="2400"/></a:p></p:txBody>
  guard text_runs(text_feature_slide(body).model, 0) is [a, b] else {
    fail("missing text")
  }
  assert_eq((a.baseline_pt, b.baseline_pt), (41.0, 65.0))
  let no_break = text_feature_slide(body.replace(old="<a:br/>", new=""))
  assert_eq(text_runs(no_break.model, 0).map(r => r.baseline_pt), [48.0, 58.0])
}

///|
test "baseline shifts use the original em and do not enlarge the paragraph" {
  let body =
    #|<p:txBody><a:bodyPr tIns="0"/><a:lstStyle><a:defPPr><a:defRPr sz="1000"><a:latin typeface="Probe"/></a:defRPr></a:defPPr></a:lstStyle>
    #|<a:p><a:r><a:t>A</a:t></a:r><a:r><a:rPr baseline="30000"/><a:t>B</a:t></a:r>
    #|<a:r><a:rPr baseline="-20000"/><a:t>B</a:t></a:r></a:p><a:p><a:r><a:t>A</a:t></a:r></a:p></p:txBody>
  let runs = text_runs(text_feature_slide(body).model, 0)
  assert_eq(runs.map(run => run.size_pt), [10.0, 6.5, 6.5, 10.0])
  assert_eq(runs.map(run => run.baseline_pt), [8.0, 5.0, 10.0, 18.0])
}

///|
test "Gothic letters and an unsupported geometric marker use drawable fallback faces" {
  let body =
    #|<p:txBody><a:bodyPr wrap="none"/><a:p>
    #|<a:r><a:rPr><a:latin typeface="Probe"/></a:rPr><a:t>𐌲𐌿𐍄𐌹𐍃𐌺▸</a:t></a:r></a:p></p:txBody>
  let result = text_feature_slide(body)
  let runs = text_runs(result.model, 0)
  assert_eq(runs.map(r => r.text).join(""), "𐌲𐌿𐍄𐌹𐍃𐌺▸")
  assert_eq(result.model.fonts[runs[0].font].family, GothicSymbols)
  assert_true(result.model.validate().is_empty())
  let svg = @svg.render_page(result.model, 0, fonts=result.fonts)
  assert_true(svg.contains("𐌲𐌿𐍄𐌹𐍃𐌺") && svg.contains("▸"))
}

///|
test "Gothic fallback keeps the historic advance grid between narrow and wide letters" {
  let body =
    #|<p:txBody><a:bodyPr wrap="none"/><a:p>
    #|<a:r><a:rPr sz="1000"><a:latin typeface="Probe"/></a:rPr><a:t>𐌲𐌿𐍄𐌹𐍃𐌺</a:t></a:r></a:p></p:txBody>
  let result = text_feature_slide(body)
  guard text_runs(result.model, 0) is [run] else { fail("split Gothic word") }
  // The low surrogate must not advance the cursor a second time.
  assert_eq(run.advances_pt, [
    5.75, 0, 6.875, 0, 5.875, 0, 2.5, 0, 5.125, 0, 6.0, 0,
  ])
  let svg = @svg.render_page(result.model, 0, fonts=result.fonts)
  assert_true(svg.contains("src:local('SegoeUIHistoric'),url(data:font/"))
}

///|
test "slide field uses the authored firstSlideNum even when the cached value is stale" {
  let body =
    #|<p:txBody><a:bodyPr/><a:p><a:fld id="{B8A9874E-D38D-4C11-A58E-8754A059218E}" type="slidenum"><a:rPr/><a:t>1</a:t></a:fld></a:p></p:txBody>
  let archive = @zip.read_all(
    source_package([source_slide(""), source_slide(source_shape(body))], [0, 1]),
  )
  let part = "ppt/presentation.xml"
  let xml = @utf8.decode(archive.get(part).unwrap()).replace(
    old="<p:presentation ",
    new="<p:presentation firstSlideNum=\"22\" ",
  )
  assert_true(archive.replace(part, @utf8.encode(xml)))
  let result = layout_presentation(
    @zip.write(archive),
    allow_bundled_fallbacks=true,
  )
  assert_eq(text_runs(result.model, 1)[0].text, "23")
}

///|
test "small caps shrink lowercase glyphs and keep the line box at the full em" {
  let body =
    #|<p:txBody><a:bodyPr tIns="0"/><a:lstStyle><a:defPPr><a:defRPr sz="1000"><a:latin typeface="Probe"/></a:defRPr></a:defPPr></a:lstStyle>
    #|<a:p><a:r><a:rPr cap="small"/><a:t>aB</a:t></a:r></a:p>
    #|<a:p><a:r><a:rPr cap="small"/><a:t>b</a:t></a:r></a:p></p:txBody>
  guard text_runs(text_feature_slide(body).model, 0) is [a, b, c] else {
    fail("lost small capitals")
  }
  assert_eq((a.text, b.text, c.text), ("A", "B", "B"))
  assert_eq((a.size_pt, b.size_pt, c.size_pt), (8.0, 10.0, 8.0))
  assert_eq((a.baseline_pt, b.baseline_pt, c.baseline_pt), (8.0, 8.0, 18.0))
}

///|
test "percentage and exact line spacing follow the dominant size on each line" {
  let body =
    #|<p:txBody><a:bodyPr tIns="0"/><a:lstStyle><a:defPPr><a:defRPr sz="1000"><a:latin typeface="Probe"/></a:defRPr></a:defPPr></a:lstStyle>
    #|<a:p><a:pPr><a:lnSpc><a:spcPct val="150000"/></a:lnSpc></a:pPr>
    #|<a:r><a:t>A</a:t></a:r><a:br/><a:r><a:t>B</a:t></a:r></a:p>
    #|<a:p><a:pPr><a:lnSpc><a:spcPts val="2800"/></a:lnSpc></a:pPr>
    #|<a:r><a:t>A</a:t></a:r><a:br/><a:r><a:t>B</a:t></a:r></a:p></p:txBody>
  let runs = text_runs(text_feature_slide(body).model, 0)
  assert_eq(runs[1].baseline_pt - runs[0].baseline_pt, 15.0)
  assert_eq(runs[3].baseline_pt - runs[2].baseline_pt, 28.0)
}

///|
test "fitted Calibri uses the same whole point em for wrapping and painting" {
  let body =
    #|<p:txBody><a:bodyPr lIns="0" rIns="0"><a:normAutofit fontScale="85000" lnSpcReduction="20000"/></a:bodyPr>
    #|<a:p><a:r><a:rPr sz="3200"><a:latin typeface="Calibri"/></a:rPr><a:t>Different words</a:t></a:r></a:p></p:txBody>
  let runs = text_runs(text_feature_slide(body).model, 0)
  assert_eq(runs[0].size_pt, 27)
  assert_eq(runs[0].advances_pt[0], 16.625)
  let plain = body
    .replace(old="85000", new="100000")
    .replace(old="3200", new="2720")
  assert_eq(text_runs(text_feature_slide(plain).model, 0)[0].size_pt, 27.2)
}

///|
test "small directional triangles keep the text cell and do not expand the next line" {
  let body =
    #|<p:txBody><a:bodyPr tIns="0" lIns="0" wrap="none"/><a:lstStyle><a:defPPr><a:defRPr sz="1800"><a:latin typeface="Calibri"/></a:defRPr></a:defPPr></a:lstStyle>
    #|<a:p><a:r><a:t>▸ Info</a:t></a:r><a:br/><a:r><a:t>Next</a:t></a:r></a:p></p:txBody>
  let result = text_feature_slide(body)
  guard text_runs(result.model, 0) is [marker, info, after] else {
    fail("expected marker, label and following line")
  }
  assert_eq(marker.text, "▸")
  assert_eq(marker.width_pt(), 15.5)
  assert_eq(info.x_pt + info.advances_pt[0], 19.625)
  let control = text_feature_slide(body.replace(old="▸", new="A"))
  assert_eq(
    after.baseline_pt,
    text_runs(control.model, 0).last().unwrap().baseline_pt,
  )
  assert_true(result.model.validate().is_empty())
}

///|
test "Calibri snaps cumulative baseline positions, preserving fractional leading" {
  let body =
    #|<p:txBody><a:bodyPr tIns="0" lIns="0" wrap="none"/><a:lstStyle>
    #|<a:defPPr><a:defRPr sz="1600"><a:latin typeface="Calibri"/></a:defRPr></a:defPPr></a:lstStyle>
    #|<a:p><a:pPr><a:lnSpc><a:spcPct val="150000"/></a:lnSpc></a:pPr>
    #|<a:r><a:t>A</a:t></a:r><a:br/><a:r><a:t>B</a:t></a:r></a:p>
    #|<a:p><a:pPr><a:spcBef><a:spcPts val="1800"/></a:spcBef></a:pPr><a:r><a:t>C</a:t></a:r></a:p>
    #|<a:p><a:pPr><a:lnSpc><a:spcPts val="2800"/></a:lnSpc><a:spcBef><a:spcPts val="1800"/></a:spcBef></a:pPr>
    #|<a:r><a:t>D</a:t></a:r><a:br/><a:r><a:t>E</a:t></a:r></a:p></p:txBody>
  let runs = text_runs(text_feature_slide(body).model, 0)
  // The second paragraph follows two lines of 28.8 pt. Rounding each
  // individual line height would accumulate an error on later paragraphs.
  assert_eq(runs.map(r => r.baseline_pt), [22.0, 50.0, 91.0, 134.0, 162.0])
}

///|
test "a Calibri superscript sits on the original em and uses a two-thirds script" {
  let body =
    #|<p:txBody><a:bodyPr tIns="0" lIns="0"/><a:lstStyle>
    #|<a:defPPr><a:defRPr sz="1000"><a:latin typeface="Calibri"/></a:defRPr></a:defPPr></a:lstStyle>
    #|<a:p><a:r><a:rPr baseline="30000"/><a:t>[1]</a:t></a:r><a:r><a:t> T</a:t></a:r></a:p></p:txBody>
  let runs = text_runs(text_feature_slide(body).model, 0)
  assert_eq(runs.map(r => r.baseline_pt), [6.0, 9.0])
  assert_eq(runs[0].width_pt(), 7.375)
  assert_eq(runs[1].size_pt, 10)
}

///|
test "compatible spacing keeps an em grid across blank, CJK and Gothic lines" {
  let body =
    #|<p:txBody><a:bodyPr tIns="0" wrap="none" compatLnSpc="1"/>
    #|<a:lstStyle><a:defPPr><a:defRPr sz="1100"><a:latin typeface="Calibri"/></a:defRPr></a:defPPr></a:lstStyle>
    #|<a:p><a:r><a:rPr sz="1000"><a:latin typeface="Arial"/></a:rPr><a:t>A</a:t></a:r></a:p>
    #|<a:p><a:endParaRPr sz="1000"><a:latin typeface="Arial"/></a:endParaRPr></a:p>
    #|<a:p><a:r><a:t>B</a:t></a:r></a:p>
    #|<a:p><a:r><a:t>中</a:t></a:r></a:p>
    #|<a:p><a:r><a:rPr sz="1000"><a:latin typeface="Arial"/></a:rPr><a:t>𐌲</a:t></a:r></a:p>
    #|<a:p><a:r><a:t>C</a:t></a:r></a:p></p:txBody>
  let runs = text_runs(text_feature_slide(body).model, 0)
  assert_eq(runs.map(r => r.baseline_pt), [10.0, 34.0, 48.0, 60.0, 73.0])
  let ordinary = body.replace(old=" compatLnSpc=\"1\"", new="")
  let disabled = body.replace(old="compatLnSpc=\"1\"", new="compatLnSpc=\"0\"")
  let offsets = text_runs(text_feature_slide(ordinary).model, 0).map(r => {
    r.baseline_pt
  })
  assert_eq(
    text_runs(text_feature_slide(disabled).model, 0).map(r => r.baseline_pt),
    offsets,
  )
  assert_true(offsets != runs.map(r => r.baseline_pt))
}

///|
test "a supplied symbol face contributes the marker advance without enlarging the line" {
  let fonts = @fonts.FontRegistry::new()
  for
    (name, cp) in [("Segoe UI Symbol", 0x25b8), ("Segoe UI Historic", 0x10332)] {
    let face = @fonts.FaceMetrics::new(
      family=name,
      units_per_em=1000,
      ascender=1200,
      descender=-300,
      line_gap=0,
      advances=[500, 750],
      cmap=Map([(cp, 1)]),
    )
    fonts.register_standard(name, face, standard="Helvetica") |> ignore
  }
  let body =
    #|<p:txBody><a:bodyPr tIns="0" lIns="0" wrap="none"/><a:lstStyle>
    #|<a:defPPr><a:defRPr sz="1800"><a:latin typeface="Calibri"/></a:defRPr></a:defPPr></a:lstStyle>
    #|<a:p><a:r><a:t>▸A</a:t></a:r><a:br/><a:r><a:t>B</a:t></a:r></a:p>
    #|<a:p><a:r><a:t>𐌲</a:t></a:r></a:p></p:txBody>
  let result = layout_presentation(
    source_package([source_slide(source_shape(body))], [0]),
    fonts~,
    allow_bundled_fallbacks=true,
  )
  let runs = text_runs(result.model, 0)
  assert_eq(result.model.fonts[runs[0].font].family, "Segoe UI Symbol")
  assert_eq(result.model.fonts[runs[3].font].family, "Segoe UI Historic")
  assert_eq(runs[1].x_pt, 13.5)
  assert_eq(runs[3].width_pt(), 13.5)
  assert_eq((runs[1].baseline_pt, runs[2].baseline_pt), (17.0, 38.0))
}

///|
test "PowerPoint PDF rounds the painted em and baseline without changing advances or rules" {
  let body =
    #|<p:txBody><a:bodyPr/><a:p>
    #|<a:r><a:rPr sz="1520" u="sng" strike="sngStrike" spc="-30"><a:latin typeface="Probe"/></a:rPr>
    #|<a:t>ABA</a:t></a:r>
    #|<a:r><a:rPr sz="1060"><a:latin typeface="Probe"/></a:rPr><a:t>BA</a:t></a:r></a:p></p:txBody>
  let screen = text_feature_slide(body)
  let print = layout_presentation(
    source_package([source_slide(source_shape(body))], [0]),
    fonts=probe_fonts(),
    allow_bundled_fallbacks=true,
    pdf_text_metrics=true,
  )
  let before = text_runs(screen.model, 0)
  let after = text_runs(print.model, 0)
  assert_eq(before.map(r => r.size_pt), [15.2, 10.6])
  assert_eq(after.map(r => r.size_pt), [15.0, 11.0])
  for i, run in after {
    assert_eq(
      { ..run, size_pt: before[i].size_pt, baseline_pt: before[i].baseline_pt, },
      before[i],
    )
    assert_eq(run.baseline_pt, after[0].baseline_pt)
    let steps = run.baseline_pt * 300 / 72
    assert_true((steps - steps.round()).abs() < 1.0e-7)
  }
  let paths = fn(model : @pagelayout.PageModel) {
    graphic_ops(model, 0).filter(op => op is Path(_))
  }
  let decoration = paths(screen.model)
  assert_true(decoration.length() >= 2)
  assert_eq(paths(print.model), decoration)
}

///|
test "PDF baselines use slide coordinates and preserve non-translating frames" {
  let body =
    #|<p:txBody><a:bodyPr tIns="0"/><a:p>
    #|<a:r><a:rPr sz="1520"><a:latin typeface="Probe"/></a:rPr><a:t>AB</a:t></a:r>
    #|</a:p></p:txBody>
  let shape = source_shape(body).replace(old="y=\"0\"", new="y=\"3048\"")
  fn first(shape : String, print : Bool) -> @pagelayout.GlyphRun raise {
    let result = layout_presentation(
      source_package([source_slide(shape)], [0]),
      fonts=probe_fonts(),
      pdf_text_metrics=print,
    )
    text_runs(result.model, 0)[0]
  }
  // Add a second translation by half a device pixel. The cumulative
  // baseline lands on a tie and must stay on the upper grid line.
  let group = group_of(2, shape).replace(old="y=\"0\"", new="y=\"1524\"")
  let y = first(group, true).baseline_pt
  assert_true((y + 0.12 - first(shape, true).baseline_pt).abs() < 1.0e-7)
  for
    transformed in [
      shape.replace(old="<a:xfrm>", new="<a:xfrm rot=\"2700000\">"),
      shape.replace(old="<a:xfrm>", new="<a:xfrm flipV=\"1\">"),
      group.replace(old="cy=\"1270000\"", new="cy=\"2540000\""),
    ] {
    assert_eq(first(transformed, true), first(transformed, false))
  }
}
