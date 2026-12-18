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

///|
test "pct_attr_opt rejects non-finite percentage strings" {
  let qn = @xml.QName::new("", "val")
  assert_true(@oxml.pct_attr_opt([(qn, "NaN%")], "val") is None)
  assert_true(@oxml.pct_attr_opt([(qn, "Infinity%")], "val") is None)
  assert_true(@oxml.pct_attr_opt([(qn, "-Infinity%")], "val") is None)
  assert_true(@oxml.pct_attr_opt([(qn, "1e309%")], "val") is None)
  assert_eq(@oxml.pct_attr_opt([(qn, "50%")], "val"), Some(Percentage(50.0)))
  assert_eq(@oxml.pct_attr_opt([(qn, "50000")], "val"), Some(Percentage(50.0)))
}
