///|
test "layout placeholder geometry and master title style cascade without prompt text" {
  let placeholder = "<p:nvPr><p:ph type=\"title\" idx=\"1\"/></p:nvPr>"
  let template_body =
    #|<p:txBody><a:bodyPr lIns="12700"/><a:lstStyle/><a:p><a:r><a:t>B</a:t></a:r></a:p></p:txBody>
  let template_shape = source_shape(template_body).replace(
    old="<p:nvPr/>",
    new=placeholder,
  )
  let layout = parse_root(
    @utf8.encode(source_slide(template_shape)).to_fixedarray(),
  )
  let title_style =
    #|<p:txStyles><p:titleStyle><a:lvl1pPr><a:defRPr sz="2400" b="1"><a:latin typeface="Probe"/></a:defRPr></a:lvl1pPr></p:titleStyle></p:txStyles>
  let master = parse_root(
    @utf8.encode(
      source_slide(template_shape).replace(
        old="</p:sld>",
        new=title_style + "</p:sld>",
      ),
    ).to_fixedarray(),
  )
  let own =
    #|<p:sp><p:nvSpPr><p:cNvPr id="3" name="own"/><p:cNvSpPr/><p:nvPr><p:ph idx="1"/></p:nvPr></p:nvSpPr><p:spPr/><p:txBody><a:bodyPr lIns="0"/><a:lstStyle/><a:p><a:r><a:rPr b="0"/><a:t>A</a:t></a:r></a:p></p:txBody></p:sp>
  let root = parse_root(@utf8.encode(source_slide(own)).to_fixedarray())
  let resolved = resolved_slide(root, Some(layout), Some(master), None)
  guard resolved.shapes[0] is AutoShape(shape) &&
    shape.text_body is Some(body) &&
    body.paragraphs[0].content[0] is RunContent(run) else {
    fail("placeholder did not resolve")
  }
  assert_eq(shape.transform.unwrap().extent.cx, Emu(1270000L))
  assert_eq(run.text, "A")
  assert_eq(run.properties.font_size, Some(Pt(24)))
  assert_eq(run.properties.bold, Some(false))
  assert_eq(run.properties.latin, Some(@slide.TextFont::new("Probe")))
  assert_eq(body.body_properties.unwrap().left_inset, Some(Emu(0L)))
}

///|
test "background, master artwork and layout artwork retain their paint order" {
  let archive = @zip.read_all(source_package([source_slide("")], [0]))
  let p = @oxml.presentation_ns
  let a = @oxml.drawing_ns
  let rel_ns = "http://schemas.openxmlformats.org/package/2006/relationships"
  archive.insert(
    "ppt/slides/_rels/slide0.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"\{rel_ns}\"><Relationship Id=\"layout\" Type=\"" +
      @opc.rt_slide_layout +
      "\" Target=\"../slideLayouts/layout.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "ppt/slideLayouts/layout.xml",
    @utf8.encode(
      "<p:sldLayout xmlns:p=\"\{p}\" xmlns:a=\"\{a}\"><p:cSld><p:spTree>" +
      source_shape(
        "",
        fill="<a:solidFill><a:srgbClr val=\"00FF00\"/></a:solidFill>",
      ) +
      "</p:spTree></p:cSld></p:sldLayout>",
    ),
  )
  archive.insert(
    "ppt/slideLayouts/_rels/layout.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"\{rel_ns}\"><Relationship Id=\"master\" Type=\"" +
      @opc.rt_slide_master +
      "\" Target=\"../slideMasters/master.xml\"/></Relationships>",
    ),
  )
  let colors =
    #|<p:clrMap accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" bg1="lt1" bg2="lt2" folHlink="folHlink" hlink="hlink" tx1="dk1" tx2="dk2"/>
  archive.insert(
    "ppt/slideMasters/master.xml",
    @utf8.encode(
      "<p:sldMaster xmlns:p=\"\{p}\" xmlns:a=\"\{a}\"><p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val=\"0000FF\"/></a:solidFill></p:bgPr></p:bg><p:spTree>" +
      source_shape(
        "",
        fill="<a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill>",
      ) +
      "</p:spTree></p:cSld>" +
      colors +
      "</p:sldMaster>",
    ),
  )
  fn fills(bytes : Bytes) -> Array[String] raise {
    let layout = layout_presentation(bytes)
    guard layout.model.pages[0].items[0] is Graphic(graphic) else {
      fail("missing graphic")
    }
    graphic.ops.filter_map(op => {
      match op {
        Path(path) =>
          match path.fill {
            Some(Solid(color)) => Some(color.to_hex())
            _ => None
          }
        _ => None
      }
    })
  }
  debug_inspect(
    fills(@zip.write(archive)),
    content="[\"#0000ff\", \"#ff0000\", \"#00ff00\"]",
  )
  archive.replace(
    "ppt/slides/slide0.xml",
    @utf8.encode(
      source_slide("").replace(old="<p:sld ", new="<p:sld showMasterSp=\"0\" "),
    ),
  )
  |> ignore
  debug_inspect(
    fills(@zip.write(archive)),
    content="[\"#0000ff\", \"#00ff00\"]",
  )
}

///|
test "picture placeholder inherits only geometry from its matching layout slot" {
  let template = source_shape("", fill="<a:ln w=\"25400\"/>").replace(
    old="<p:nvPr/>",
    new="<p:nvPr><p:ph type=\"pic\" idx=\"3\"/></p:nvPr>",
  )
  let layout = parse_root(@utf8.encode(source_slide(template)).to_fixedarray())
  fn picture(index : Int32, own : String) -> @slide.Picture raise {
    let shape =
      $|<p:pic><p:nvPicPr><p:cNvPr id="7" name="image"/><p:cNvPicPr/>
      $|<p:nvPr><p:ph idx="\{index}"/></p:nvPr></p:nvPicPr>
      $|<p:blipFill><a:blip xmlns:r="\{@oxml.office_relationships_ns}" r:embed="rImg"/></p:blipFill>
      $|<p:spPr>\{own}<a:prstGeom prst="ellipse"><a:avLst/></a:prstGeom></p:spPr></p:pic>
    let root = parse_root(@utf8.encode(source_slide(shape)).to_fixedarray())
    guard resolved_slide(root, Some(layout), None, None).shapes
      is [Picture(pic)] else {
      fail("missing picture")
    }
    pic
  }
  let inherited = picture(3, "")
  assert_eq(inherited.transform.unwrap().extent.cx, Emu(1270000L))
  assert_true(inherited.geometry is Some(Preset(Ellipse, _)))
  assert_true(inherited.stroke is None)
  let own = picture(3, "<a:xfrm><a:ext cx=\"25400\" cy=\"12700\"/></a:xfrm>")
  assert_eq(own.transform.unwrap().extent.cx, Emu(25400L))
  assert_true(picture(4, "").transform is None)
}

///|
test "positionless table and chart frames can use a shape placeholder" {
  let template = source_shape("").replace(
    old="<p:nvPr/>",
    new="<p:nvPr><p:ph type=\"obj\" idx=\"5\"/></p:nvPr>",
  )
  let layout = parse_root(@utf8.encode(source_slide(template)).to_fixedarray())
  let xfrm =
    #|<p:xfrm><a:off x="0" y="0"/><a:ext cx="1270000" cy="1270000"/></p:xfrm>
  let table = table_frame(4)
    .replace(old=xfrm, new="")
    .replace(old="<p:nvPr/>", new="<p:nvPr><p:ph idx=\"5\"/></p:nvPr>")
  let chart = test_frame(
      5,
      @oxml.graphic_data_chart_uri,
      "<c:chart xmlns:c=\"\{@oxml.chart_ns}\" xmlns:r=\"\{@oxml.office_relationships_ns}\" r:id=\"r1\"/>",
    )
    .replace(old="<p:nvPr/>", new="<p:nvPr><p:ph idx=\"5\"/></p:nvPr>")
    .replace(old=xfrm, new="<p:xfrm><a:off x=\"12700\" y=\"25400\"/></p:xfrm>")
  let root = parse_root(
    @utf8.encode(source_slide(table + chart)).to_fixedarray(),
  )
  let slide = resolved_slide(root, Some(layout), None, None)
  guard slide.shapes is [GraphicFrame(a), GraphicFrame(b)] else {
    fail("frames missing")
  }
  assert_eq(a.transform.unwrap().extent.cx, Emu(1270000L))
  assert_eq(b.transform.unwrap().extent.cy, Emu(1270000L))
  assert_eq(b.transform.unwrap().offset.x, Emu(12700L))
}

///|
test "title slide slots specialise master title and body, own insets still win" {
  for
    (slot, master_type) in [
      ("ctrTitle", "title"),
      ("subTitle", "body"),
      ("obj", "body"),
    ] {
    fn slot_shape(kind : String, body : String) -> String {
      source_shape(body).replace(
        old="<p:nvPr/>",
        new="<p:nvPr><p:ph type=\"\{kind}\" idx=\"1\"/></p:nvPr>",
      )
    }
    fn root(shape : String) -> @xml.XmlElement raise {
      parse_root(@utf8.encode(source_slide(shape)).to_fixedarray())
    }
    let master = root(
      slot_shape(
        master_type, "<p:txBody><a:bodyPr lIns=\"12700\" tIns=\"25400\"/><a:p/></p:txBody>",
      ),
    )
    let layout = root(slot_shape(slot, ""))
    let slide = root(
      slot_shape(
        slot, "<p:txBody><a:bodyPr lIns=\"0\"/><a:p><a:r><a:t>A</a:t></a:r></a:p></p:txBody>",
      ),
    )
    let resolved = resolved_slide(slide, Some(layout), Some(master), None)
    guard resolved.shapes[0] is AutoShape({ text_body: Some(body), .. }) &&
      body.body_properties is Some(properties) else {
      fail("missing child text")
    }
    assert_eq(properties.left_inset, Some(Emu(0L)))
    assert_eq(properties.top_inset, Some(Emu(25400L)))
  }
}

///|
test "layout slots with geometry alone keep the default Office face and wrap" {
  let slot = "<p:nvPr><p:ph type=\"body\" idx=\"1\"/></p:nvPr>"
  let shape =
    $|<p:sp><p:nvSpPr><p:cNvPr id="2" name="body"/><p:cNvSpPr/>\{slot}</p:nvSpPr>
    $|<p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr/>
    $|<a:t>Accessing a placeholder the layout lacks is a compile error, not a runtime check</a:t>
    $|</a:r></a:p></p:txBody></p:sp>
  let layout = source_slide(
    source_shape("")
    .replace(old="<p:nvPr/>", new=slot)
    .replace(old="cx=\"1270000\"", new="cx=\"7467600\""),
  )
  let slide = source_slide(shape)
  let resolved = resolved_slide(
    parse_root(@utf8.encode(slide).to_fixedarray()),
    Some(parse_root(@utf8.encode(layout).to_fixedarray())),
    None,
    None,
  )
  guard resolved.shapes[0] is AutoShape({ text_body: Some(body), .. }) &&
    body.paragraphs[0].content[0] is RunContent(run) else {
    fail("missing run")
  }
  assert_eq(run.properties.latin, Some(@slide.TextFont::new("Arial")))
  let archive = @zip.read_all(source_package([slide], [0]))
  archive.insert(
    "ppt/slides/_rels/slide0.xml.rels",
    preview_rels(
      "<Relationship Id=\"layout\" Type=\"\{@opc.rt_slide_layout}\" Target=\"../slideLayouts/layout.xml\"/>",
    ),
  )
  archive.insert("ppt/slideLayouts/layout.xml", @utf8.encode(layout))
  let result = layout_presentation(
    @zip.write(archive),
    allow_bundled_fallbacks=true,
  )
  guard text_runs(result.model, 0) is [first, second] else {
    fail("expected two lines")
  }
  assert_eq(second.text, "runtime check")
  assert_true((second.baseline_pt - first.baseline_pt - 20.88).abs() < 0.01)
}

///|
test "a master's title and body styles supply their own kerning threshold" {
  let defaults = parse_root(
    @utf8.encode(
      "<p:defaultTextStyle xmlns:p=\"\{@oxml.presentation_ns}\" xmlns:a=\"\{@oxml.drawing_ns}\"><a:lvl1pPr><a:defRPr lang=\"en-US\" kern=\"1200\"/></a:lvl1pPr></p:defaultTextStyle>",
    ).to_fixedarray(),
  )
  for (kind, tag) in [("title", "titleStyle"), ("body", "bodyStyle")] {
    fn threshold(style : String, override_run : String) -> @units.Pt? raise {
      let body =
        $|<p:txBody><a:bodyPr/><a:p><a:r><a:rPr \{override_run}/><a:t>Te</a:t></a:r></a:p></p:txBody>
      let slot = source_shape(body).replace(
        old="<p:nvPr/>",
        new="<p:nvPr><p:ph type=\"\{kind}\"/></p:nvPr>",
      )
      let text_style =
        $|<p:txStyles><p:\{tag}><a:lvl1pPr><a:defRPr sz="4400" \{style}><a:latin typeface="Calibri"/></a:defRPr></a:lvl1pPr></p:\{tag}></p:txStyles>
      let master = parse_root(
        @utf8.encode(
          source_slide(slot).replace(
            old="</p:sld>",
            new=text_style + "</p:sld>",
          ),
        ).to_fixedarray(),
      )
      let root = parse_root(@utf8.encode(source_slide(slot)).to_fixedarray())
      let slide = resolved_slide(root, None, Some(master), Some(defaults))
      guard slide.shapes[0] is AutoShape({ text_body: Some(body), .. }) &&
        body.paragraphs[0].content[0] is RunContent(run) else {
        fail("missing run")
      }
      assert_eq(run.properties.lang, "en-US")
      run.properties.kerning
    }
    assert_eq(threshold("", ""), Some(Pt(0)))
    assert_eq(threshold("kern=\"1800\"", ""), Some(Pt(18)))
    assert_eq(threshold("", "kern=\"900\""), Some(Pt(9)))
  }
}
