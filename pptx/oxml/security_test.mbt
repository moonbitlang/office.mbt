///|
test "collect_subtree rejects deeply nested XML without stack overflow" {
  let sb = StringBuilder()
  let depth = 200
  for _ in 0..<depth {
    sb.write_string("<a>")
  }
  for _ in 0..<depth {
    sb.write_string("</a>")
  }
  let r = @xml.XmlReader::new(sb.to_string())
  let ev = @oxml.next_event(r)
  let rejected = match ev {
    StartElement(name, attrs) =>
      try {
        let _ = @oxml.collect_subtree(r, name, attrs)
        false
      } catch {
        XmlReadError(msg) => msg.contains("nesting depth")
      }
    _ => false
  }
  assert_true(rejected)
}
