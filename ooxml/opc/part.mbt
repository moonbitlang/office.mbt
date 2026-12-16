// OPC Part — one named blob inside a Package.
//
// Per OPC (ISO/IEC 29500-2), part names start with `/` and are case-sensitive
// path-style identifiers (e.g. `/ppt/presentation.xml`). The leading `/` is
// part of the OPC name but is NOT stored in the underlying ZIP entry name —
// helpers below convert between the two forms.

///|
/// One part inside an OPC package.
///
/// `name` is the OPC-style part name (always starts with `/`).
/// `content_type` is the MIME-like content type from `[Content_Types].xml`;
/// `Package::open` populates it via the ContentTypes resolver.
/// Read the raw payload through `bytes()` or `text()`. The part owns its
/// storage; changing an input or returned buffer does not change the part.
#derive(Debug)
pub struct Part {
  name : String
  mut content_type : String
  priv bytes : FixedArray[Byte]
}

///|
pub extend Part with @debug.Debug::{to_repr}

///|
pub extend Part with Show::{to_string, output}

///|
/// Construct a part with explicit fields. Name is validated.
pub fn Part::new(
  name : String,
  content_type : String,
  bytes : FixedArray[Byte],
) -> Part raise OpcError {
  validate_part_name(name)
  { name, content_type, bytes: copy_bytes(bytes), }
}

///|
/// Return a copy of the payload. Use `Package::replace_part` to publish edits.
pub fn Part::bytes(self : Part) -> FixedArray[Byte] {
  copy_bytes(self.bytes)
}

///|
/// Compare the payload without copying it or exposing the part's storage.
///
/// ```mbt check
/// test {
///   let part = @opc.Part::new("/a.bin", "application/octet-stream", [b'a'])
///   assert_true(part.payload_equals([b'a']))
///   assert_false(part.payload_equals([]))
/// }
/// ```
pub fn Part::payload_equals(self : Part, bytes : FixedArray[Byte]) -> Bool {
  self.bytes == bytes
}

///|
/// Decode the payload as UTF-8 text. Raises `MalformedPackage` if the bytes
/// are not valid UTF-8. Convenience for the many OPC parts that hold XML.
pub fn Part::text(self : Part) -> String raise OpcError {
  decode_part_text(self.bytes)
}

// --- name helpers (shared with Package) ---

///|
/// Convert an OPC part name (`/ppt/presentation.xml`) to its ZIP entry name
/// (`ppt/presentation.xml`).
fn opc_name_to_zip(name : String) -> String {
  match name {
    ['/', .. rest] => rest.to_owned()
    _ => name
  }
}

///|
/// Convert a ZIP entry name (`ppt/presentation.xml`) to an OPC part name
/// (`/ppt/presentation.xml`).
fn zip_name_to_opc(zip_name : String) -> String {
  if zip_name is ['/', ..] {
    zip_name
  } else {
    "/" + zip_name
  }
}

///|
/// Validate that an OPC part name conforms to the basic shape required by
/// the spec: non-empty, starts with `/`, no trailing `/`, no empty segments.
fn validate_part_name(name : String) -> Unit raise OpcError {
  guard name is ['/', .. rest] else {
    if name.is_empty() {
      raise MalformedPackage("part name is empty")
    }
    raise MalformedPackage("part name must start with `/`: " + name)
  }
  if rest is [.., '/'] {
    raise MalformedPackage("part name must not end with `/`: " + name)
  }
  let mut prev_slash = false
  for c in rest {
    if c == '/' && prev_slash {
      raise MalformedPackage("part name has empty segment (`//`): " + name)
    }
    prev_slash = c == '/'
  }
}

///|
pub impl Show for Part with fn output(self, logger) {
  logger.write_string("Part(")
  logger.write_object(self.name)
  if !self.content_type.is_empty() {
    logger.write_string(", ")
    logger.write_object(self.content_type)
  }
  logger.write_string(", ")
  logger.write_object(self.bytes.length())
  logger.write_string(" bytes)")
}

///|
fn decode_part_text(bytes : FixedArray[Byte]) -> String raise OpcError {
  @xml.decode_xml_bytes(Bytes::from_array(bytes)) catch {
    _ => raise MalformedPackage("part contains invalid UTF-8 or UTF-16 XML")
  }
}
