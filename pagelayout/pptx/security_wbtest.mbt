///|
fn malicious_picture_pptx(content_type_xml_attr : String) -> Bytes raise {
  let archive = @zip.Archive::Archive()
  archive.insert(
    "[Content_Types].xml",
    @utf8.encode(
      "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">" +
      "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" +
      "<Default Extension=\"xml\" ContentType=\"application/xml\"/>" +
      "<Override PartName=\"/ppt/media/pic.png\" ContentType=\"" +
      content_type_xml_attr +
      "\"/></Types>",
    ),
  )
  archive.insert(
    "_rels/.rels",
    @utf8.encode(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
      "<Relationship Id=\"rMain\" Type=\"" +
      @opc.rt_office_document +
      "\" Target=\"ppt/presentation.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "ppt/presentation.xml",
    @utf8.encode(
      "<p:presentation xmlns:p=\"" +
      @oxml.presentation_ns +
      "\" xmlns:r=\"" +
      @oxml.office_relationships_ns +
      "\"><p:sldIdLst><p:sldId id=\"256\" r:id=\"r0\"/></p:sldIdLst><p:sldSz cx=\"9144000\" cy=\"5143500\"/></p:presentation>",
    ),
  )
  archive.insert(
    "ppt/_rels/presentation.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
      "<Relationship Id=\"r0\" Type=\"" +
      @opc.rt_slide +
      "\" Target=\"slides/slide0.xml\"/></Relationships>",
    ),
  )
  let pic_shape = "<p:pic><p:nvPicPr><p:cNvPr id=\"2\" name=\"pic\"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr>" +
    "<p:blipFill><a:blip r:embed=\"rImg\"/><a:stretch><a:fillRect/></a:stretch></p:blipFill>" +
    "<p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1270000\"/></a:xfrm>" +
    "<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></p:spPr></p:pic>"
  archive.insert(
    "ppt/slides/slide0.xml",
    @utf8.encode(
      "<p:sld xmlns:p=\"" +
      @oxml.presentation_ns +
      "\" xmlns:a=\"" +
      @oxml.drawing_ns +
      "\" xmlns:r=\"" +
      @oxml.office_relationships_ns +
      "\"><p:cSld><p:spTree>" +
      pic_shape +
      "</p:spTree></p:cSld></p:sld>",
    ),
  )
  archive.insert(
    "ppt/slides/_rels/slide0.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
      "<Relationship Id=\"rImg\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"../media/pic.png\"/></Relationships>",
    ),
  )
  archive.insert("ppt/media/pic.png", b"\x89PNG\r\n\x1a\n")
  @zip.write(archive)
}

///|
test "pptx picture rejects crafted content type XSS payload" {
  let bytes = malicious_picture_pptx("image/png&quot; onload=&quot;alert(1)")
  let strict_failed = try {
    let _ = layout_presentation(bytes, fonts=probe_fonts())
    false
  } catch {
    Unsupported(_) => true
    _ => false
  }
  assert_true(strict_failed)
  let preview = layout_presentation(
    bytes,
    fonts=probe_fonts(),
    skip_unsupported=true,
  )
  let svg = @svg.render_page(preview.model, 0)
  assert_false(svg.contains("onload"))
  assert_false(svg.contains("<image"))
  assert_true(preview.unsupported.length() > 0)
}

///|
test "pptx cyclic theme scheme color fails cleanly without stack overflow" {
  let theme_xml = "<a:theme xmlns:a=\"" +
    @oxml.drawing_ns +
    "\" name=\"Cycle\"><a:themeElements><a:clrScheme name=\"Cycle\">" +
    "<a:dk1><a:srgbClr val=\"000000\"/></a:dk1>" +
    "<a:lt1><a:srgbClr val=\"FFFFFF\"/></a:lt1>" +
    "<a:dk2><a:srgbClr val=\"000000\"/></a:dk2>" +
    "<a:lt2><a:srgbClr val=\"FFFFFF\"/></a:lt2>" +
    "<a:accent1><a:schemeClr val=\"accent2\"/></a:accent1>" +
    "<a:accent2><a:schemeClr val=\"accent1\"/></a:accent2>" +
    "<a:accent3><a:srgbClr val=\"0000FF\"/></a:accent3>" +
    "<a:accent4><a:srgbClr val=\"0000FF\"/></a:accent4>" +
    "<a:accent5><a:srgbClr val=\"0000FF\"/></a:accent5>" +
    "<a:accent6><a:srgbClr val=\"0000FF\"/></a:accent6>" +
    "<a:hlink><a:srgbClr val=\"0000FF\"/></a:hlink>" +
    "<a:folHlink><a:srgbClr val=\"0000FF\"/></a:folHlink>" +
    "</a:clrScheme><a:fontScheme name=\"F\"><a:majorFont><a:latin typeface=\"Probe\"/><a:ea typeface=\"\"/><a:cs typeface=\"\"/></a:majorFont><a:minorFont><a:latin typeface=\"Probe\"/><a:ea typeface=\"\"/><a:cs typeface=\"\"/></a:minorFont></a:fontScheme><a:fmtScheme name=\"M\"><a:fillStyleLst><a:solidFill><a:srgbClr val=\"FFFFFF\"/></a:solidFill></a:fillStyleLst><a:lnStyleLst><a:ln w=\"9525\"><a:solidFill><a:srgbClr val=\"000000\"/></a:solidFill></a:ln></a:lnStyleLst><a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst><a:bgFillStyleLst><a:solidFill><a:srgbClr val=\"FFFFFF\"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>"
  let archive = @zip.Archive::Archive()
  archive.insert(
    "[Content_Types].xml",
    @utf8.encode(
      "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">" +
      "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" +
      "<Default Extension=\"xml\" ContentType=\"application/xml\"/></Types>",
    ),
  )
  archive.insert(
    "_rels/.rels",
    @utf8.encode(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
      "<Relationship Id=\"rMain\" Type=\"" +
      @opc.rt_office_document +
      "\" Target=\"ppt/presentation.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "ppt/presentation.xml",
    @utf8.encode(
      "<p:presentation xmlns:p=\"" +
      @oxml.presentation_ns +
      "\" xmlns:r=\"" +
      @oxml.office_relationships_ns +
      "\"><p:sldMasterIdLst><p:sldMasterId id=\"2147483648\" r:id=\"rM\"/></p:sldMasterIdLst><p:sldIdLst><p:sldId id=\"256\" r:id=\"r0\"/></p:sldIdLst><p:sldSz cx=\"9144000\" cy=\"5143500\"/></p:presentation>",
    ),
  )
  archive.insert(
    "ppt/_rels/presentation.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
      "<Relationship Id=\"rM\" Type=\"" +
      @opc.rt_slide_master +
      "\" Target=\"slideMasters/slideMaster1.xml\"/>" +
      "<Relationship Id=\"r0\" Type=\"" +
      @opc.rt_slide +
      "\" Target=\"slides/slide0.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "ppt/slideMasters/slideMaster1.xml",
    @utf8.encode(
      "<p:sldMaster xmlns:p=\"" +
      @oxml.presentation_ns +
      "\" xmlns:a=\"" +
      @oxml.drawing_ns +
      "\"><p:cSld><p:spTree/></p:cSld><p:clrMap bg1=\"lt1\" tx1=\"dk1\" bg2=\"lt2\" tx2=\"dk2\" accent1=\"accent1\" accent2=\"accent2\" accent3=\"accent3\" accent4=\"accent4\" accent5=\"accent5\" accent6=\"accent6\" hlink=\"hlink\" folHlink=\"folHlink\"/></p:sldMaster>",
    ),
  )
  archive.insert(
    "ppt/slideMasters/_rels/slideMaster1.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
      "<Relationship Id=\"rT\" Type=\"" +
      @opc.rt_theme +
      "\" Target=\"../theme/theme1.xml\"/></Relationships>",
    ),
  )
  archive.insert("ppt/theme/theme1.xml", @utf8.encode(theme_xml))
  archive.insert(
    "ppt/slides/slide0.xml",
    @utf8.encode(
      source_slide(
        source_shape(
          "",
          fill="<a:solidFill><a:schemeClr val=\"accent1\"/></a:solidFill>",
        ),
      ),
    ),
  )
  archive.insert(
    "ppt/slides/_rels/slide0.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
      "<Relationship Id=\"rL\" Type=\"" +
      @opc.rt_slide_layout +
      "\" Target=\"../slideLayouts/slideLayout1.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "ppt/slideLayouts/slideLayout1.xml",
    @utf8.encode(
      "<p:sldLayout xmlns:p=\"" +
      @oxml.presentation_ns +
      "\" xmlns:a=\"" +
      @oxml.drawing_ns +
      "\"><p:cSld><p:spTree/></p:cSld></p:sldLayout>",
    ),
  )
  archive.insert(
    "ppt/slideLayouts/_rels/slideLayout1.xml.rels",
    @utf8.encode(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
      "<Relationship Id=\"rM\" Type=\"" +
      @opc.rt_slide_master +
      "\" Target=\"../slideMasters/slideMaster1.xml\"/></Relationships>",
    ),
  )
  let bytes = @zip.write(archive)
  let failed = try {
    let _ = layout_presentation(bytes, fonts=probe_fonts())
    false
  } catch {
    InvalidPresentation(msg) => msg.contains("cyclic theme color")
    _ => false
  }
  assert_true(failed)
}

///|
test "pptx connector clamps extreme finite adjust values to keep svg coordinates finite" {
  let connector = "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"7\" name=\"c\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr>" +
    "<p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1270000\"/></a:xfrm>" +
    "<a:prstGeom prst=\"bentConnector3\"><a:avLst><a:gd name=\"adj1\" fmla=\"val 1e308\"/></a:avLst></a:prstGeom>" +
    "<a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"000000\"/></a:solidFill></a:ln></p:spPr></p:cxnSp>"
  let bytes = source_package([source_slide(connector)], [0])
  let preview = layout_presentation(bytes, fonts=probe_fonts())
  let svg = @svg.render_page(preview.model, 0)
  assert_false(svg.contains("Infinity"))
  assert_false(svg.contains("NaN"))
}

///|
test "pptx package rejects deflated zip entry exceeding 64 MiB uncompressed limit" {
  let archive = @zip.Archive::Archive()
  archive.insert(
    "[Content_Types].xml",
    @utf8.encode(
      "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"xml\" ContentType=\"application/xml\"/></Types>",
    ),
  )
  archive.insert("ppt/media/bomb.bin", Bytes::make(65 * 1024 * 1024, b'\x00'))
  let bytes = @zip.write(archive)
  let rejected = try {
    let _ = layout_presentation(bytes, fonts=probe_fonts())
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
}

///|
test "pptx clamps out-of-range color alpha and guards non-finite spacing" {
  // Non-finite Strict OOXML percentage in spcBef is rejected at parse time.
  let non_finite_body = "<p:txBody><a:bodyPr/><a:lstStyle/>" +
    "<a:p><a:pPr><a:spcBef><a:spcPct val=\"Infinity%\"/></a:spcBef></a:pPr>" +
    "<a:r><a:rPr sz=\"2000\"/><a:t>Bad</a:t></a:r></a:p></p:txBody>"
  let bad_bytes = source_package(
    [source_slide(source_shape(non_finite_body))],
    [0],
  )
  let non_finite_rejected = try {
    let _ = layout_presentation(bad_bytes, fonts=probe_fonts())
    false
  } catch {
    _ => true
  }
  assert_true(non_finite_rejected)

  // Extreme finite spcPct that overflows size * pct / 100.0, plus NaN% / out-of-range
  // integer alpha values, must stay finite and pass PageModel::validate().
  let body = "<p:txBody><a:bodyPr/><a:lstStyle/>" +
    "<a:p><a:pPr><a:spcBef><a:spcPct val=\"1e308%\"/></a:spcBef><a:spcAft><a:spcPct val=\"1e308%\"/></a:spcAft></a:pPr>" +
    "<a:r><a:rPr sz=\"2000\"><a:solidFill><a:srgbClr val=\"FF0000\"><a:alpha val=\"NaN%\"/></a:srgbClr></a:solidFill><a:latin typeface=\"Probe\"/></a:rPr><a:t>A</a:t></a:r></a:p>" +
    "<a:p><a:r><a:rPr sz=\"2000\"><a:solidFill><a:srgbClr val=\"00FF00\"><a:alpha val=\"200000\"/></a:srgbClr></a:solidFill><a:latin typeface=\"Probe\"/></a:rPr><a:t>B</a:t></a:r></a:p>" +
    "<a:p><a:r><a:rPr sz=\"2000\"><a:solidFill><a:srgbClr val=\"0000FF\"><a:alpha val=\"-50000\"/></a:srgbClr></a:solidFill><a:latin typeface=\"Probe\"/></a:rPr><a:t>AB</a:t></a:r></a:p>" +
    "</p:txBody>"
  let shape = source_shape(
    body,
    fill="<a:solidFill><a:srgbClr val=\"FF0000\"><a:alpha val=\"200000\"/></a:srgbClr></a:solidFill>",
  )
  let bytes = source_package([source_slide(shape)], [0])
  let preview = layout_presentation(bytes, fonts=probe_fonts())
  assert_eq(preview.model.validate(), [])
  let svg = @svg.render_page(preview.model, 0)
  assert_false(svg.contains("NaN"))
  assert_false(svg.contains("Infinity"))
}
