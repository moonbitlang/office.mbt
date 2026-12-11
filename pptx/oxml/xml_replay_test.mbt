///|
fn replay(src : String) -> String raise {
  let r = @xml.XmlReader::new(src)
  guard @oxml.next_event(r) is StartElement(name, attrs) else {
    fail("expected an element")
  }
  let el = @oxml.collect_subtree(r, name, attrs)
  let w = @xml.XmlWriter::new()
  let ctx = @oxml.WriteCtx::with_well_known_prefixes()
  w.bind_namespace("a", @oxml.drawing_ns)
  w.bind_namespace("p", @oxml.presentation_ns)
  w.bind_namespace("r", @oxml.office_relationships_ns)
  w.start_element(@xml.QName::new(@oxml.presentation_ns, "root"))
  w.namespace_attr("a", @oxml.drawing_ns)
  w.namespace_attr("p", @oxml.presentation_ns)
  w.namespace_attr("r", @oxml.office_relationships_ns)
  @oxml.write_xml_element(w, ctx, el)
  w.end_element()
  let out = w.to_string()
  // The replay must parse again.
  let check = @xml.XmlReader::new(out)
  while true {
    let ev = @oxml.next_event(check)
    if ev is EndElement(n) && n.local_name == "root" {
      break
    }
  }
  out
}

///|
test "replay keeps xml:space without declaring the xml prefix" {
  inspect(
    replay(
      "<a:t xmlns:a=\"" +
      @oxml.drawing_ns +
      "\" xml:space=\"preserve\"> x </a:t>",
    ),
    content=(
      #|<p:root xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><a:t xml:space="preserve"> x </a:t></p:root>
    ),
  )
}

///|
test "replay binds the prefixes mc:Ignorable and Requires name" {
  let src = "<p:x xmlns:p=\"" +
    @oxml.presentation_ns +
    "\" xmlns:mc=\"http://schemas.openxmlformats.org/markup-compatibility/2006\" xmlns:p14=\"http://schemas.microsoft.com/office/powerpoint/2010/main\" xmlns:v=\"urn:schemas-microsoft-com:vml\" mc:Ignorable=\"p14\">" +
    "<mc:AlternateContent><mc:Choice Requires=\"v\n\tp14\"><p:y/></mc:Choice><mc:Fallback/></mc:AlternateContent></p:x>"
  inspect(
    replay(src),
    content=(
      #|<p:root xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><p:x xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" xmlns:p14="http://schemas.microsoft.com/office/powerpoint/2010/main" mc:Ignorable="p14"><mc:AlternateContent><mc:Choice xmlns:v="urn:schemas-microsoft-com:vml" Requires="v  p14"><p:y/></mc:Choice><mc:Fallback/></mc:AlternateContent></p:x></p:root>
    ),
  )
}

///|
test "pct_attr_opt reads 1/1000 percents and the Strict % form" {
  let attrs = [
    (@xml.QName::unqualified("a"), "80000"),
    (@xml.QName::unqualified("b"), "80%"),
    (@xml.QName::unqualified("c"), "12.5%"),
    (@xml.QName::unqualified("d"), "x%"),
  ]
  debug_inspect(
    ["a", "b", "c", "d"].map(n => @oxml.pct_attr_opt(attrs, n)),
    content=(
      #|[
      #|  Some(Percentage(80)),
      #|  Some(Percentage(80)),
      #|  Some(Percentage(12.5)),
      #|  None,
      #|]
    ),
  )
}
