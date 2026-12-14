// Modified for office.mbt: follow the workspace warning conventions.
// Tests for the run-level hyperlink builder: `RunProperties::with_hyperlink` /
// `with_hyperlink_to_slide` + the resolver hooked into `update_slide_mut`.

///|
/// Build a slide carrying one textbox with a single styled run that
/// has `target` attached. Returns the freshly-built (resolved) prs.
fn build_with_hyperlink(
  target : @slide.HyperlinkTarget,
  tooltip~ : String = "",
) -> @presentation.Presentation raise @presentation.PptxError {
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  // If the target is InternalSlide(_), make sure there are enough slides.
  match target {
    InternalSlide(idx) =>
      while prs.slides().length() <= idx {
        let _ = prs.add_slide_mut(0)
      }
    _ => ()
  }
  let rp = @slide.RunProperties::default()
    .with_font_size(Pt(24.0))
    .with_color(@units.RgbColor::new(0x33, 0x66, 0xCC))
  let rp = match target {
    ExternalUrl(url) => rp.with_hyperlink(url, tooltip~)
    InternalSlide(idx) => rp.with_hyperlink_to_slide(idx, tooltip~)
  }
  let tb = @slide.TextBody::of_styled_text("click me", rp)
  let box = @slide.AutoShape::textbox(
    id=2,
    name="tb",
    x=Emu(914_400L),
    y=Emu(914_400L),
    cx=Emu(4_572_000L),
    cy=Emu(914_400L),
    "",
  ).with_text_body(tb)
  let s = prs.slides()[0]
  prs.update_slide_mut(0, s.with_shape(AutoShape(box)))
  prs
}

///|
test "with_hyperlink: external URL registers a TargetMode::External rel" {
  let prs = build_with_hyperlink(ExternalUrl("https://example.com"))
  // The slide rels should now carry exactly one new hyperlink rel.
  let slide_name = prs
    .opc_package()
    .parts()
    .iter()
    .filter(p => p.name.has_prefix("/ppt/slides/") && p.name.has_suffix(".xml"))
    .head()
    .unwrap().name
  let rels = prs.opc_package().relationships_for(slide_name)
  let hl = rels.by_type(@opc.rt_hyperlink)[0]
  debug_inspect(hl.target, content="\"https://example.com\"")
  debug_inspect(hl.target_mode is External, content="true")
}

///|
test "with_hyperlink: rId surfaces in re-parsed run's hyperlink_click" {
  let prs = build_with_hyperlink(ExternalUrl("https://example.com"))
  let slide = prs.slides()[0]
  let auto = match slide.shapes[0] {
    AutoShape(a) => a
    _ => fail("expected AutoShape")
  }
  let tb = auto.text_body.unwrap()
  let p0 = tb.paragraphs[0]
  let r0 = match p0.content[0] {
    RunContent(r) => r
    _ => fail("expected RunContent")
  }
  // hyperlink_click is set (rId) and hyperlink_target is gone after
  // a parse cycle — the parser doesn't reconstruct unresolved targets.
  debug_inspect(r0.properties.hyperlink_click is Some(_), content="true")
  debug_inspect(r0.properties.hyperlink_target is None, content="true")
}

///|
test "with_hyperlink: tooltip survives round-trip" {
  let prs = build_with_hyperlink(
    ExternalUrl("https://example.com"),
    tooltip="See more",
  )
  let slide = prs.slides()[0]
  let auto = match slide.shapes[0] {
    AutoShape(a) => a
    _ => fail("expected AutoShape")
  }
  let r0 = match auto.text_body.unwrap().paragraphs[0].content[0] {
    RunContent(r) => r
    _ => fail("expected RunContent")
  }
  debug_inspect(
    r0.properties.hyperlink_tooltip is Some("See more"),
    content="true",
  )
}

///|
test "with_hyperlink_to_slide: registers Internal rel pointing at target slide" {
  let prs = build_with_hyperlink(InternalSlide(1))
  // Find the slide part that carries our new rt_slide rel. (We
  // updated slide_idx=0 → its part's `.rels` must own one rt_slide
  // entry, no matter the package's part-storage order.)
  let mut to_slide : @opc.Relationship? = None
  for p in prs.opc_package().parts() {
    if p.name.has_prefix("/ppt/slides/") && p.name.has_suffix(".xml") {
      let arr = prs
        .opc_package()
        .relationships_for(p.name)
        .by_type(@opc.rt_slide)
      if !arr.is_empty() {
        to_slide = Some(arr[0])
        break
      }
    }
  }
  let to_slide = to_slide.unwrap()
  debug_inspect(to_slide.target_mode is Internal, content="true")
  // Target is the other slide's filename (relative-target math).
  debug_inspect(to_slide.target.has_suffix("slide2.xml"), content="true")
}

///|
test "no hyperlinks → no rels mutation, no extra relationship lookups" {
  // Build a slide with a plain text run. update_slide_mut should
  // short-circuit; the rels should match the freshly-added-slide state.
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  let slide_name = prs
    .opc_package()
    .parts()
    .iter()
    .filter(p => p.name.has_prefix("/ppt/slides/") && p.name.has_suffix(".xml"))
    .head()
    .unwrap().name
  let before = prs.opc_package().relationships_for(slide_name).items().length()
  let rp = @slide.RunProperties::default().with_font_size(Pt(20.0))
  let tb = @slide.TextBody::of_styled_text("hello", rp)
  let box = @slide.AutoShape::textbox(
    id=2,
    name="tb",
    x=Emu(0L),
    y=Emu(0L),
    cx=Emu(1L),
    cy=Emu(1L),
    "",
  ).with_text_body(tb)
  prs.update_slide_mut(0, prs.slides()[0].with_shape(AutoShape(box)))
  let after = prs.opc_package().relationships_for(slide_name).items().length()
  debug_inspect(before == after, content="true")
}

///|
test "with_hyperlink_to_slide: out-of-range raises Malformed" {
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  let rp = @slide.RunProperties::default().with_hyperlink_to_slide(99)
  let tb = @slide.TextBody::of_styled_text("oops", rp)
  let box = @slide.AutoShape::textbox(
    id=2,
    name="tb",
    x=Emu(0L),
    y=Emu(0L),
    cx=Emu(1L),
    cy=Emu(1L),
    "",
  ).with_text_body(tb)
  try
    prs.update_slide_mut(0, prs.slides()[0].with_shape(AutoShape(box)))
  catch {
    Malformed(_) => ()
    _ => fail("expected Malformed")
  } noraise {
    _ => fail("expected Malformed")
  }
}

///|
test "with_hyperlink: full save → reopen → rels survive" {
  let prs = build_with_hyperlink(
    ExternalUrl("https://moonbitlang.com"),
    tooltip="docs",
  )
  let bytes = prs.save()
  let prs2 = @presentation.Presentation::open(bytes)
  let slide_name = prs2
    .opc_package()
    .parts()
    .iter()
    .filter(p => p.name.has_prefix("/ppt/slides/") && p.name.has_suffix(".xml"))
    .head()
    .unwrap().name
  let rels = prs2.opc_package().relationships_for(slide_name)
  let hl = rels.by_type(@opc.rt_hyperlink)[0]
  debug_inspect(hl.target, content="\"https://moonbitlang.com\"")
  // Tooltip on `<a:hlinkClick tooltip="…">` round-trips.
  let r0 = match prs2.slides()[0].shapes[0] {
    AutoShape(a) =>
      match a.text_body.unwrap().paragraphs[0].content[0] {
        RunContent(r) => r
        _ => fail("expected RunContent")
      }
    _ => fail("expected AutoShape")
  }
  debug_inspect(r0.properties.hyperlink_tooltip is Some("docs"), content="true")
}

///|
/// The `<a:hlinkClick>…</a:hlinkClick>` (or empty `<a:hlinkClick …/>`)
/// element of the first slide.
fn first_hlink_click(prs : @presentation.Presentation) -> String {
  let name = prs
    .opc_package()
    .parts()
    .iter()
    .filter(p => p.name.has_prefix("/ppt/slides/") && p.name.has_suffix(".xml"))
    .head()
    .unwrap().name
  let xml = @oxml.bytes_to_string(
    prs.opc_package().part_by_name(name).unwrap().bytes(),
  ) catch {
    _ => abort("slide part is not valid UTF-8")
  }
  let start = xml.find("<a:hlinkClick").unwrap()
  let rest = xml.exact_view(start~)
  let end = match rest.find("</a:hlinkClick>") {
    Some(i) => i + "</a:hlinkClick>".length()
    None => rest.find("/>").unwrap() + 2
  }
  rest.exact_view(end~).to_owned()
}

///|
test "with_hyperlink_color: writes ahyp:hlinkClr in the hlinkClick" {
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  let _ = prs.add_slide_mut(0)
  let rp = @slide.RunProperties::default()
    .with_color(@units.RgbColor::new(0x33, 0x66, 0xCC))
    .with_hyperlink_to_slide(1)
    .with_hyperlink_color(HlinkColorText)
  let box = @slide.AutoShape::textbox(
    id=2,
    name="tb",
    x=Emu(914_400L),
    y=Emu(914_400L),
    cx=Emu(4_572_000L),
    cy=Emu(914_400L),
    "",
  ).with_text_body(@slide.TextBody::of_styled_text("next", rp))
  prs.update_slide_mut(0, prs.slides()[0].with_shape(AutoShape(box)))
  inspect(
    first_hlink_click(prs),
    content=(
      #|<a:hlinkClick r:id="rId2" action="ppaction://hlinksldjump"><a:extLst><a:ext uri="{A12FA001-AC4F-418D-AE19-62706E023703}"><ahyp:hlinkClr xmlns:ahyp="http://schemas.microsoft.com/office/drawing/2018/hyperlinkcolor" val="tx"/></a:ext></a:extLst></a:hlinkClick>
    ),
  )
  // Saved and reopened, the colour is read back.
  let prs2 = @presentation.Presentation::open(prs.save())
  let r0 = match prs2.slides()[0].shapes[0] {
    AutoShape(a) =>
      match a.text_body.unwrap().paragraphs[0].content[0] {
        RunContent(r) => r
        _ => fail("expected RunContent")
      }
    _ => fail("expected AutoShape")
  }
  debug_inspect(r0.properties.hyperlink_color, content="Some(HlinkColorText)")
  // Written again, the reopened run keeps it.
  prs2.update_slide_mut(0, prs2.slides()[0])
  debug_inspect(first_hlink_click(prs2).contains("val=\"tx\""), content="true")
}

///|
test "without with_hyperlink_color the hlinkClick has no extension" {
  let prs = build_with_hyperlink(ExternalUrl("https://example.com"))
  inspect(first_hlink_click(prs), content="<a:hlinkClick r:id=\"rId2\"/>")
}

///|
test "with_underline_fill: uFill is written before the typefaces" {
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  let rp = @slide.RunProperties::default()
    .with_font("Aptos")
    .with_hyperlink("https://example.com")
    .with_hyperlink_color(HlinkColorText)
    .with_underline_fill(UnderlineFillOf(NoFill))
  let box = @slide.AutoShape::textbox(
    id=2,
    name="tb",
    x=Emu(914_400L),
    y=Emu(914_400L),
    cx=Emu(4_572_000L),
    cy=Emu(914_400L),
    "",
  ).with_text_body(@slide.TextBody::of_styled_text("link", rp))
  prs.update_slide_mut(0, prs.slides()[0].with_shape(AutoShape(box)))
  let name = prs
    .opc_package()
    .parts()
    .iter()
    .filter(p => p.name.has_prefix("/ppt/slides/") && p.name.has_suffix(".xml"))
    .head()
    .unwrap().name
  let xml = @oxml.bytes_to_string(
    prs.opc_package().part_by_name(name).unwrap().bytes(),
  ) catch {
    _ => abort("slide part is not valid UTF-8")
  }
  let start = xml.find("<a:rPr").unwrap()
  let rest = xml.exact_view(start~)
  let end = rest.find("</a:rPr>").unwrap() + "</a:rPr>".length()
  inspect(
    rest.exact_view(end~).to_owned(),
    content=(
      #|<a:rPr><a:uFill><a:noFill/></a:uFill><a:latin typeface="Aptos"/><a:hlinkClick r:id="rId2"><a:extLst><a:ext uri="{A12FA001-AC4F-418D-AE19-62706E023703}"><ahyp:hlinkClr xmlns:ahyp="http://schemas.microsoft.com/office/drawing/2018/hyperlinkcolor" val="tx"/></a:ext></a:extLst></a:hlinkClick></a:rPr>
    ),
  )
  let prs2 = @presentation.Presentation::open(prs.save())
  let r0 = match prs2.slides()[0].shapes[0] {
    AutoShape(a) =>
      match a.text_body.unwrap().paragraphs[0].content[0] {
        RunContent(r) => r
        _ => fail("expected RunContent")
      }
    _ => fail("expected AutoShape")
  }
  debug_inspect(
    r0.properties.underline_fill,
    content="Some(UnderlineFillOf(NoFill))",
  )
}
