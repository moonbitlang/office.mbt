///|
test "click_rid ignores an action without a relationship (r:id=\"\")" {
  let xml = "<p:sld xmlns:p=\"" +
    @oxml.presentation_ns +
    "\" xmlns:a=\"" +
    @oxml.drawing_ns +
    "\" xmlns:r=\"" +
    @oxml.office_relationships_ns +
    "\"><p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>" +
    "<p:sp><p:nvSpPr><p:cNvPr id=\"2\" name=\"Play\"><a:hlinkClick r:id=\"\" action=\"ppaction://media\"/></p:cNvPr><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr/></p:sp>" +
    "</p:spTree></p:cSld></p:sld>"
  let slide = @slide.Slide::parse(@oxml.string_to_bytes(xml))
  debug_inspect(slide.shapes[0].click_rid(), content="None")
}
