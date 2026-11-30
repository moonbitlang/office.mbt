// Modified for office.mbt: update deprecated array constructors.
// Test fixtures: build minimal valid OPC packages in memory via flate.

///|
let ct_ns : String = "http://schemas.openxmlformats.org/package/2006/content-types"

///|
/// A minimal `[Content_Types].xml` that registers `xml` and `rels`
/// extensions and overrides the presentation part.
fn minimal_content_types_xml() -> String {
  "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
  "<Types xmlns=\"" +
  ct_ns +
  "\">" +
  "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" +
  "<Default Extension=\"xml\" ContentType=\"application/xml\"/>" +
  "<Override PartName=\"/ppt/presentation.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml\"/>" +
  "</Types>"
}

///|
/// Pack a list of `(zip-name, text)` entries; always inserts a valid
/// `[Content_Types].xml` first unless the caller already supplied one.
fn make_pkg_bytes(entries : Array[(String, String)]) -> FixedArray[Byte] raise {
  let raw : Array[(String, FixedArray[Byte])] = Array(
    capacity=entries.length() + 1,
  )
  let mut has_ct = false
  for kv in entries {
    if kv.0 == "[Content_Types].xml" {
      has_ct = true
    }
    raw.push((kv.0, utf8_bytes(kv.1)))
  }
  if !has_ct {
    raw.insert(
      0,
      ("[Content_Types].xml", utf8_bytes(minimal_content_types_xml())),
    )
  }
  fixture_zip(raw)
}

///|
test "Package::open round-trips a tiny zip" {
  let bytes = make_pkg_bytes([("ppt/presentation.xml", "<presentation/>")])
  let pkg = @opc.Package::open(bytes)
  debug_inspect(pkg.parts().length(), content="2")
  let p1 = pkg.require_part("/[Content_Types].xml")
  debug_inspect(!p1.text().is_empty(), content="true")
  let p2 = pkg.require_part("/ppt/presentation.xml")
  debug_inspect(p2.text(), content="\"<presentation/>\"")
}

///|
test "open populates content_type from [Content_Types].xml" {
  let bytes = make_pkg_bytes([("ppt/presentation.xml", "<presentation/>")])
  let pkg = @opc.Package::open(bytes)
  let p = pkg.require_part("/ppt/presentation.xml")
  debug_inspect(
    p.content_type,
    content="\"application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml\"",
  )
}

///|
test "open falls back to Default extension for content type" {
  let bytes = make_pkg_bytes([("ppt/slides/slide1.xml", "<sld/>")])
  let pkg = @opc.Package::open(bytes)
  // No Override for slide1.xml — falls back to Default Extension="xml".
  let p = pkg.require_part("/ppt/slides/slide1.xml")
  debug_inspect(p.content_type, content="\"application/xml\"")
}

///|
test "round trip: open -> to_bytes -> open" {
  let original = make_pkg_bytes([
    ("ppt/presentation.xml", "<presentation/>"),
    ("ppt/slides/slide1.xml", "<sld/>"),
  ])
  let pkg1 = @opc.Package::open(original)
  let repacked = pkg1.to_bytes()
  let pkg2 = @opc.Package::open(repacked)
  debug_inspect(pkg2.parts().length() == pkg1.parts().length(), content="true")
  for p in pkg1.parts() {
    let other = pkg2.require_part(p.name)
    debug_inspect(other.bytes().length() == p.bytes().length(), content="true")
  }
}

///|
test "part_by_name returns None for missing parts" {
  let bytes = make_pkg_bytes([("a.xml", "<a/>")])
  let pkg = @opc.Package::open(bytes)
  debug_inspect(pkg.part_by_name("/missing") is None, content="true")
  debug_inspect(!(pkg.part_by_name("/a.xml") is None), content="true")
}

///|
test "open raises when [Content_Types].xml is missing" {
  let bytes = fixture_zip([("foo.xml", utf8_bytes("<foo/>"))])
  try @opc.Package::open(bytes) catch {
    MalformedPackage(_) => ()
    _ => fail("expected MalformedPackage")
  } noraise {
    _ => fail("expected MalformedPackage")
  }
}

///|
test "require_part raises PartNotFound" {
  let pkg = @opc.Package::new()
  try pkg.require_part("/missing") catch {
    PartNotFound(_) => ()
    _ => fail("expected PartNotFound")
  } noraise {
    _ => fail("expected PartNotFound")
  }
}

///|
test "add_part / remove_part" {
  let pkg = @opc.Package::new()
  let p = @opc.Part::new("/a.xml", "application/xml", utf8_bytes("<a/>"))
  pkg.add_part(p)
  debug_inspect(pkg.parts().length(), content="1")
  let removed = pkg.remove_part("/a.xml")
  debug_inspect(removed, content="true")
  debug_inspect(pkg.parts().length(), content="0")
  debug_inspect(!pkg.remove_part("/a.xml"), content="true")
}

///|
test "add_part rejects duplicate names" {
  let pkg = @opc.Package::new()
  let p1 = @opc.Part::new("/x.xml", "", utf8_bytes("<x/>"))
  let p2 = @opc.Part::new("/x.xml", "", utf8_bytes("<x2/>"))
  pkg.add_part(p1)
  try pkg.add_part(p2) catch {
    MalformedPackage(_) => ()
    _ => fail("expected MalformedPackage")
  } noraise {
    _ => fail("expected MalformedPackage")
  }
}

///|
test "Part::new validates names" {
  let bytes = utf8_bytes("x")
  for bad in ["", "foo.xml", "/foo/", "/a//b.xml"] {
    try @opc.Part::new(bad, "", bytes) catch {
      MalformedPackage(_) => ()
      _ => fail("expected MalformedPackage")
    } noraise {
      _ => fail("expected MalformedPackage")
    }
  }
}

///|
test "package round trip converts ZIP names to OPC names" {
  let pkg = @opc.Package::open(
    make_pkg_bytes([("ppt/slides/slide1.xml", "<slide/>")]),
  )
  debug_inspect(
    pkg.require_part("/ppt/slides/slide1.xml").name,
    content="\"/ppt/slides/slide1.xml\"",
  )
  let entries = @zip.read_all(Bytes::from_array(pkg.to_bytes())).entries()
  debug_inspect(
    entries
    .to_owned()
    .map(entry => entry.name())
    .contains("ppt/slides/slide1.xml"),
    content="true",
  )
}

///|
test "open propagates ZIP failures as ZipFailure" {
  let bytes : FixedArray[Byte] = FixedArray::make(8, b'\xFF')
  try @opc.Package::open(bytes) catch {
    ZipFailure(_, _) => ()
    _ => fail("expected ZipFailure")
  } noraise {
    _ => fail("expected ZipFailure")
  }
}

///|
test "regenerate_content_types_part replaces in-place" {
  let pkg = @opc.Package::open(make_pkg_bytes([("a.xml", "<a/>")]))
  let new_ct = @opc.ContentTypes::new()
    .with_default("xml", "application/xml")
    .with_override("/a.xml", "application/custom+xml")
  pkg.set_content_types(new_ct)
  pkg.regenerate_content_types_part()
  // Round trip and verify the new content_type is resolved on reopen.
  let pkg2 = @opc.Package::open(pkg.to_bytes())
  let p = pkg2.require_part("/a.xml")
  debug_inspect(p.content_type, content="\"application/custom+xml\"")
}

///|
test "Part::new accepts canonical names and rejects malformed names" {
  // Valid OPC part names pass silently.
  ignore(@opc.Part::new("/ppt/slides/slide1.xml", "", []))
  ignore(@opc.Part::new("/[Content_Types].xml", "", []))
  // Empty, missing leading slash, and trailing slash all raise.
  for bad in ["", "ppt/slides/slide1.xml", "/ppt/slides/"] {
    try @opc.Part::new(bad, "", []) catch {
      MalformedPackage(_) => ()
      _ => fail("expected MalformedPackage for " + bad)
    } noraise {
      _ => fail("expected " + bad + " to raise")
    }
  }
}

///|
test "Package::replace_part swaps bytes in place and keeps the order" {
  let pkg = @opc.Package::new()
  for name in ["/a.xml", "/b.xml", "/c.xml"] {
    pkg.add_part(
      @opc.Part::new(name, "application/xml", FixedArray::make(4, b'x')),
    )
  }
  let replaced = pkg.replace_part(
    @opc.Part::new("/b.xml", "application/xml", FixedArray::make(9, b'y')),
  )
  debug_inspect(replaced, content="true")
  // Position is preserved — remove-then-add used to move the part last.
  let names = []
  for p in pkg.parts() {
    names.push(p.name)
  }
  debug_inspect(names, content="[\"/a.xml\", \"/b.xml\", \"/c.xml\"]")
  // The replacement's bytes, not the original's.
  debug_inspect(
    pkg.part_by_name("/b.xml").unwrap().bytes().length(),
    content="9",
  )
}

///|
test "Package::replace_part reports a missing part and changes nothing" {
  let pkg = @opc.Package::new()
  pkg.add_part(
    @opc.Part::new("/a.xml", "application/xml", FixedArray::make(4, b'x')),
  )
  let replaced = pkg.replace_part(
    @opc.Part::new("/gone.xml", "application/xml", FixedArray::make(9, b'y')),
  )
  debug_inspect(replaced, content="false")
  debug_inspect(pkg.parts().length(), content="1")
}

///|
test "Package::part_by_name still resolves after a removal shifts positions" {
  let pkg = @opc.Package::new()
  for name in ["/a.xml", "/b.xml", "/c.xml"] {
    pkg.add_part(
      @opc.Part::new(name, "application/xml", FixedArray::make(4, b'x')),
    )
  }
  debug_inspect(pkg.remove_part("/a.xml"), content="true")
  // The name index is rebuilt on removal; a stale one would point at /c.
  debug_inspect(pkg.part_by_name("/b.xml").unwrap().name, content="\"/b.xml\"")
  debug_inspect(pkg.part_by_name("/c.xml").unwrap().name, content="\"/c.xml\"")
  debug_inspect(pkg.part_by_name("/a.xml") is None, content="true")
}
