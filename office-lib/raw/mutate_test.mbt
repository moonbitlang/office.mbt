///|
let word_namespace = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"

///|
let sheet_namespace = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"

///|
fn[T] raw_error_code(run : () -> T raise @raw.RawError) -> String raise {
  try run() catch {
    RawError(code~, ..) => code
  } noraise {
    _ => fail("expected a raw OOXML error")
  }
}

///|
fn archive_payload_differences(
  before : BytesView,
  after : BytesView,
) -> Array[String] raise {
  let left = @zip.read_all(before)
  let right = @zip.read_all(after)
  let changed : Array[String] = []
  for entry in left.entries() {
    match right.get(entry.name()) {
      Some(bytes) if bytes == entry.data() => ()
      _ => changed.push(entry.name())
    }
  }
  for entry in right.entries() {
    if left.get(entry.name()) is None {
      changed.push(entry.name())
    }
  }
  changed.sort()
  changed
}

///|
fn assert_archive_metadata_preserved(
  before : BytesView,
  after : BytesView,
  changed_part : String,
) -> Unit raise {
  let left = @zip.read_all(before)
  let right = @zip.read_all(after)
  let left_descriptors = raw_test_data_descriptors(before)
  let right_descriptors = raw_test_data_descriptors(after)
  @test.assert_eq(left.entries().length(), right.entries().length())
  for index in 0..<left.entries().length() {
    let original = left.entries()[index]
    let candidate = right.entries()[index]
    @test.assert_eq(original.name(), candidate.name())
    @test.assert_eq(original.compression(), candidate.compression())
    @test.assert_eq(left_descriptors[index], right_descriptors[index])
    if original.name() == changed_part {
      assert_false(original.data() == candidate.data())
    } else {
      assert_true(original.data() == candidate.data())
    }
  }
}

///|
fn raw_test_mixed_zip_policies(source : BytesView) -> Bytes raise {
  let parsed = @zip.read_all(source)
  let output : Array[Byte] = []
  let writer = @zip.Writer(chunk => chunk.iter().each(byte => output.push(byte)))
  let expected_descriptors : Array[Bool] = []
  for entry in parsed.entries() {
    // Exercise all four combinations without depending on ZIP entry order.
    let (compression, use_descriptor) : (@zip.Compression, Bool) = match
      entry.name() {
      "word/document.xml" => (Deflate, true)
      "word/styles.xml" => (Store, false)
      "_rels/.rels" => (Store, true)
      _ => (Deflate, false)
    }
    expected_descriptors.push(use_descriptor)
    if use_descriptor {
      writer.begin_entry(
        entry.name(),
        compression~,
        size=entry.data().length().to_uint64(),
      )
      writer.write(entry.data())
      writer.end_entry()
    } else {
      writer.insert(entry.name(), entry.data(), compression~)
    }
  }
  writer.finish()
  let bytes = Bytes::from_array(output)
  @test.assert_eq(raw_test_data_descriptors(bytes), expected_descriptors)
  bytes
}

///|
// Inspect the serialized flag because descriptor layout is no longer part of
// flate's in-memory entry API. Fixtures here use classic central records.
fn raw_test_data_descriptors(data : BytesView) -> Array[Bool] raise {
  let count = @zip.read_all(data).entries().length()
  let result : Array[Bool] = []
  let mut offset = @zip_fixture.classic_central_directory_offset(data)
  for _ in 0..<count {
    @test.assert_eq(data.unsafe_read_uint32_le(offset), 0x02014b50U)
    result.push((data.unsafe_read_uint16_le(offset + 8).to_int() & 8) != 0)
    offset += 46 +
      data.unsafe_read_uint16_le(offset + 28).to_int() +
      data.unsafe_read_uint16_le(offset + 30).to_int() +
      data.unsafe_read_uint16_le(offset + 32).to_int()
  }
  result
}

///|
fn word_paragraph(text : String) -> String {
  "<w:p xmlns:w=\"\{word_namespace}\"><w:r><w:t>\{text}</w:t></w:r></w:p>"
}

///|
fn raw_occurrences(text : String, needle : String) -> Int32 {
  text.split(needle).count() - 1
}

///|
test "raw capability action matrix matches request validation" {
  let part = "/document"
  let path = "/w:document/w:body"
  let element_actions : Array[@raw.RawAction] = [
    Append,
    Prepend,
    InsertBefore,
    InsertAfter,
    Replace,
  ]
  for action in element_actions {
    ignore(@raw.raw_edit_request(part, path, action, xml="<x/>"))
    assert_eq(
      raw_error_code(() => @raw.raw_edit_request(part, path, action)),
      "office.raw.invalid_request",
    )
    assert_eq(
      raw_error_code(() => {
        @raw.raw_edit_request(
          part,
          path,
          action,
          xml="<x/>",
          attribute="a",
          value="b",
        )
      }),
      "office.raw.invalid_request",
    )
  }
  ignore(@raw.raw_edit_request(part, path, Remove))
  assert_eq(
    raw_error_code(() => @raw.raw_edit_request(part, path, Remove, xml="<x/>")),
    "office.raw.invalid_request",
  )
  ignore(
    @raw.raw_edit_request(part, path, SetAttribute, attribute="a", value="b"),
  )
  assert_eq(
    raw_error_code(() => {
      @raw.raw_edit_request(part, path, SetAttribute, attribute="a")
    }),
    "office.raw.invalid_request",
  )
  assert_eq(
    raw_error_code(() => {
      @raw.raw_edit_request(
        part,
        path,
        SetAttribute,
        xml="<x/>",
        attribute="a",
        value="b",
      )
    }),
    "office.raw.invalid_request",
  )
  let original = @word.new_blank_docx()
  let root_forbidden : Array[@raw.RawAction] = [
    InsertBefore,
    InsertAfter,
    Remove,
  ]
  for action in root_forbidden {
    let request = if action is Remove {
      @raw.raw_edit_request(part, "/w:document", action)
    } else {
      @raw.raw_edit_request(part, "/w:document", action, xml="<x/>")
    }
    assert_eq(
      raw_error_code(() => @raw.raw_edit(Docx, original, request)),
      "office.raw.invalid_action",
    )
  }
}

///|
test "raw emitted schemas share the capability registry constants" {
  let original = @word.new_blank_docx()
  guard @raw.raw_inventory("schema.docx", original).to_json()
    is Object(inventory) else {
    fail("raw inventory must be an object")
  }
  assert_eq(
    inventory.get("schema"),
    Some(Json::string(@office.SCHEMA_RAW_INVENTORY)),
  )
  let mutation = @raw.raw_edit(
    Docx,
    original,
    @raw.raw_edit_request(
      "/document",
      "/w:document/w:body",
      SetAttribute,
      attribute="test",
      value="true",
    ),
  )
  guard mutation.to_json() is Object(change) else {
    fail("raw change must be an object")
  }
  assert_eq(change.get("schema"), Some(Json::string(@office.SCHEMA_RAW_CHANGE)))
}

///|
test "archive-backed raw APIs match byte-backed mutation without reinflation" {
  let original = @word.new_blank_docx()
  let request = @raw.raw_edit_request(
    "/document",
    "/w:document/w:body",
    Append,
    xml=word_paragraph("archive path"),
  )
  let from_bytes = @raw.raw_edit(Docx, original, request)
  let archive = @zip.read_all(
    original,
    limits=ReadLimits(
      max_package_bytes=original.length(),
      max_entries=8192,
      max_entry_uncompressed_bytes=64 * 1024 * 1024,
      max_total_uncompressed_bytes=256 * 1024 * 1024,
    ),
  )
  assert_eq(@raw.raw_identify_archive("input.docx", archive.copy()), Docx)
  let from_archive = @raw.raw_edit_archive(
    Docx,
    archive,
    request,
    max_package_bytes=128 * 1024 * 1024,
  )
  assert_false(from_bytes.reuses_original())
  assert_false(from_archive.reuses_original())
  assert_eq(
    from_archive.result_bytes(original),
    from_bytes.result_bytes(original),
  )
  assert_eq(from_archive.part_name(), from_bytes.part_name())
  assert_eq(from_archive.selected_count(), from_bytes.selected_count())
}

///|
test "archive-backed raw serialization applies caller budget before output" {
  let original = @word.new_blank_docx()
  let archive = @zip.read_all(
    original,
    limits=ReadLimits(
      max_package_bytes=original.length(),
      max_entries=8192,
      max_entry_uncompressed_bytes=64 * 1024 * 1024,
      max_total_uncompressed_bytes=256 * 1024 * 1024,
    ),
  )
  let request = @raw.raw_edit_request(
    "/document",
    "/w:document/w:body",
    Append,
    xml=word_paragraph("budgeted archive path"),
  )
  try @raw.raw_edit_archive(Docx, archive, request, max_package_bytes=1) catch {
    RawError(code~, details~, ..) => {
      assert_eq(code, "office.raw.resource_limit")
      guard details is Some(Object(fields)) else {
        fail("expected structured raw package-limit details")
      }
      assert_eq(fields.get("kind"), Some(Json::string("package_bytes")))
      assert_eq(fields.get("limit"), Some(Json::number(1.0)))
    }
  } noraise {
    _ => fail("expected transaction-supplied package limit rejection")
  }
}

///|
test "archive-backed identical replacement reuses source before ZIP planning" {
  let original = @word.new_blank_docx()
  let archive = @zip.read_all(
    original,
    limits=ReadLimits(
      max_package_bytes=original.length(),
      max_entries=8192,
      max_entry_uncompressed_bytes=64 * 1024 * 1024,
      max_total_uncompressed_bytes=256 * 1024 * 1024,
    ),
  )
  let document = @raw.raw_read("input.docx", original, "/document").xml_text()
  let mutation = @raw.raw_replace_part_archive(
    Docx,
    archive,
    "/document",
    document,
    // Any package serialization would fail this bound. Success therefore
    // proves the no-op returns before ZIP sizing or output allocation.
    max_package_bytes=0,
  )
  assert_true(mutation.reuses_original())
  assert_eq(mutation.result_bytes(original), original)
  assert_eq(
    raw_error_code(() => {
      @raw.raw_replace_part_archive(
        Docx,
        archive,
        "/document",
        document,
        max_package_bytes=-1,
      )
    }),
    "office.raw.invalid_request",
  )
}

///|
test "raw edit splices DOCX elements and preserves every other part payload" {
  let original = raw_test_mixed_zip_policies(@word.new_blank_docx())
  let add_first = @raw.raw_edit_request(
    "/document",
    "/w:document/w:body/w:sectPr",
    InsertBefore,
    xml=word_paragraph("First"),
  )
  let first = @raw.raw_edit(Docx, original, add_first)
  let first_bytes = first.result_bytes(original)
  inspect(first.part_name(), content="word/document.xml")
  inspect(first.selected_count(), content="1")
  debug_inspect(
    archive_payload_differences(original, first_bytes),
    content="[\"word/document.xml\"]",
  )
  assert_archive_metadata_preserved(original, first_bytes, "word/document.xml")
  let add_second = @raw.raw_edit_request(
    "/document",
    "/w:document/w:body/w:p[2]",
    InsertAfter,
    xml=word_paragraph("Second"),
  )
  let second = @raw.raw_edit(Docx, first_bytes, add_second)
  let second_bytes = second.result_bytes(first_bytes)
  let text = @raw.raw_read("result.docx", second_bytes, "/document").xml_text()
  inspect(text.contains("First"), content="true")
  inspect(text.contains("Second"), content="true")
  inspect(
    text.find("First").unwrap() < text.find("Second").unwrap(),
    content="true",
  )
}

///|
test "raw edit requires explicit all and applies namespace-aware attributes" {
  let original = @word.new_blank_docx()
  let first = @raw.raw_edit(
    Docx,
    original,
    @raw.raw_edit_request(
      "/document",
      "/w:document/w:body/w:sectPr",
      InsertBefore,
      xml=word_paragraph("One") + "",
    ),
  )
  let first_bytes = first.result_bytes(original)
  let second = @raw.raw_edit(
    Docx,
    first_bytes,
    @raw.raw_edit_request(
      "/document",
      "/w:document/w:body/w:p[1]",
      InsertAfter,
      xml=word_paragraph("Two"),
    ),
  )
  let second_bytes = second.result_bytes(first_bytes)
  let ambiguous = @raw.raw_edit_request(
    "/document",
    "/w:document/w:body/w:p",
    SetAttribute,
    attribute="w:rsidR",
    value="A&B\"C",
  )
  inspect(
    raw_error_code(() => @raw.raw_edit(Docx, second_bytes, ambiguous)),
    content="office.raw.ambiguous_path",
  )
  let all = @raw.raw_edit_request(
    "/document",
    "/w:document/w:body/w:p",
    SetAttribute,
    attribute="w:rsidR",
    value="A&B\"C",
    all=true,
  )
  let edited = @raw.raw_edit(Docx, second_bytes, all)
  inspect(edited.selected_count(), content="3")
  let text = @raw.raw_read(
    "edited.docx",
    edited.result_bytes(second_bytes),
    "/document",
  ).xml_text()
  inspect(raw_occurrences(text, "w:rsidR=\"A&amp;B&quot;C\""), content="3")
}

///|
test "raw edit supports attribute predicates replace and remove" {
  let workbook = @excel.new_file()
  workbook.set_cell_str("Sheet1", "A1", "before")
  let original = @excel.write(workbook)
  let replace = @raw.raw_edit_request(
    "/Sheet1",
    "/x:worksheet/x:sheetData/x:row[@r=\"1\"]/x:c[@r=\"A1\"]",
    Replace,
    xml="<c xmlns=\"\{sheet_namespace}\" r=\"A1\" t=\"inlineStr\"><is><t>after</t></is></c>",
  )
  let replaced = @raw.raw_edit(Xlsx, original, replace)
  let replaced_bytes = replaced.result_bytes(original)
  let text = @raw.raw_read("edited.xlsx", replaced_bytes, "/sheet[1]").xml_text()
  inspect(text.contains(">after<"), content="true")
  inspect(text.contains(">before<"), content="false")
  let remove = @raw.raw_edit_request(
    "/sheet[1]",
    "/x:worksheet/x:sheetData/x:row[@r=\"1\"]",
    Remove,
  )
  let removed = @raw.raw_edit(Xlsx, replaced_bytes, remove)
  let removed_text = @raw.raw_read(
    "edited.xlsx",
    removed.result_bytes(replaced_bytes),
    "/Sheet1",
  ).xml_text()
  inspect(removed_text.contains("<row"), content="false")
}

///|
test "raw edit expands self-closing elements" {
  let original = @excel.write(@excel.new_file())
  let append = @raw.raw_edit_request(
    "/sheet[1]",
    "/x:worksheet/x:sheetData",
    Append,
    xml="<row xmlns=\"\{sheet_namespace}\" r=\"1\"/>",
  )
  let edited = @raw.raw_edit(Xlsx, original, append)
  let text = @raw.raw_read(
    "edited.xlsx",
    edited.result_bytes(original),
    "/sheet[1]",
  ).xml_text()
  inspect(
    text.contains("<row xmlns=\"\{sheet_namespace}\" r=\"1\"/>"),
    content="true",
  )
  inspect(text.contains("<sheetData/>"), content="false")
}

///|
test "raw fragment insertion preserves standalone default namespace semantics" {
  let original = @excel.write(@excel.new_file())
  let append = @raw.raw_edit_request(
    "/sheet[1]",
    "/x:worksheet/x:sheetData",
    Append,
    xml="<row/>",
  )
  let edited = @raw.raw_edit(Xlsx, original, append)
  let edited_bytes = edited.result_bytes(original)
  let text = @raw.raw_read(
    "namespace-preserved.xlsx", edited_bytes, "/sheet[1]",
  ).xml_text()
  assert_true(text.contains("<row xmlns=\"\"/>"))
  let namespaced_remove = @raw.raw_edit_request(
    "/sheet[1]",
    "/x:worksheet/x:sheetData/x:row",
    Remove,
  )
  assert_eq(
    raw_error_code(() => @raw.raw_edit(Xlsx, edited_bytes, namespaced_remove)),
    "office.raw.path_not_found",
  )
}

///|
test "raw candidate validation includes relationship field budgets" {
  let original = @word.new_blank_docx()
  let oversized_id = "r".repeat(257)
  let replacement = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"\{oversized_id}\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink\" Target=\"https://example.invalid\" TargetMode=\"External\"/></Relationships>"
  assert_eq(
    raw_error_code(() => {
      @raw.raw_replace_part(
        Docx,
        original,
        "/document/relationships",
        replacement,
      )
    }),
    "office.raw.validation_failed",
  )

  let incomplete = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"missing-fields\"/></Relationships>"
  assert_eq(
    raw_error_code(() => {
      @raw.raw_replace_part(
        Docx,
        original,
        "/document/relationships",
        incomplete,
      )
    }),
    "office.raw.validation_failed",
  )

  let unexpected = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Unexpected/></Relationships>"
  assert_eq(
    raw_error_code(() => {
      @raw.raw_replace_part(
        Docx,
        original,
        "/document/relationships",
        unexpected,
      )
    }),
    "office.raw.validation_failed",
  )
}

///|
test "raw mutation rejects unsafe grammar fragments and validation regressions" {
  let original = @word.new_blank_docx()
  inspect(
    raw_error_code(() => {
      let request = @raw.raw_edit_request("/document", "//w:p", Remove)
      @raw.raw_edit(Docx, original, request)
    }),
    content="office.raw.invalid_path",
  )
  inspect(
    raw_error_code(() => {
      let request = @raw.raw_edit_request(
        "/document",
        "/w:document/w:body",
        Append,
        xml="<w:p/>",
      )
      @raw.raw_edit(Docx, original, request)
    }),
    content="office.raw.invalid_xml",
  )
  inspect(
    raw_error_code(() => {
      let request = @raw.raw_edit_request(
        "/document",
        "/w:document/w:body",
        Append,
        xml="<!DOCTYPE p [<!ENTITY x SYSTEM 'file:///etc/passwd'>]><p>&x;</p>",
      )
      @raw.raw_edit(Docx, original, request)
    }),
    content="office.raw.invalid_xml",
  )
  inspect(
    raw_error_code(() => {
      @raw.raw_replace_part(
        Docx,
        original,
        "/document",
        "<wrong xmlns=\"\{word_namespace}\"/>",
      )
    }),
    content="office.raw.validation_failed",
  )
}

///|
test "raw all selection is capped before edits are materialized" {
  let original = @word.new_blank_docx()
  let document = StringBuilder()
  ignore(
    document.write_string("<w:document xmlns:w=\"\{word_namespace}\"><w:body>"),
  )
  for index in 1..<=257 {
    document.write_string(word_paragraph(index.to_string())) |> ignore
  }
  document.write_string("<w:sectPr/></w:body></w:document>") |> ignore
  let populated = @raw.raw_replace_part(
    Docx,
    original,
    "/document",
    document.to_string(),
  )
  let populated_bytes = populated.result_bytes(original)
  let remove_all = @raw.raw_edit_request(
    "/document",
    "/w:document/w:body/w:p",
    Remove,
    all=true,
  )
  inspect(
    raw_error_code(() => @raw.raw_edit(Docx, populated_bytes, remove_all)),
    content="office.raw.too_many_matches",
  )
}

///|
test "raw edit rejects aggregate output amplification before splicing" {
  let original = @word.new_blank_docx()
  let document = StringBuilder()
  document.write_string("<w:document xmlns:w=\"\{word_namespace}\"><w:body>")
  |> ignore
  for _ in 0..<256 {
    document.write_string("<w:p/>") |> ignore
  }
  document.write_string("<w:sectPr/></w:body></w:document>") |> ignore
  let populated = @raw.raw_replace_part(
    Docx,
    original,
    "/document",
    document.to_string(),
  )
  let populated_bytes = populated.result_bytes(original)
  let request = @raw.raw_edit_request(
    "/document",
    "/w:document/w:body/w:p",
    SetAttribute,
    attribute="amplified",
    value="x".repeat(1024 * 1024),
    all=true,
  )
  assert_eq(
    raw_error_code(() => @raw.raw_edit(Docx, populated_bytes, request)),
    "office.raw.resource_limit",
  )
  assert_eq(
    raw_error_code(() => {
      @raw.raw_edit_request(
        "/document",
        "/w:document",
        SetAttribute,
        attribute="too-large",
        value="x".repeat(1024 * 1024 + 1),
      )
    }),
    "office.raw.resource_limit",
  )
}

///|
test "raw attribute splices preserve XML whitespace values exactly" {
  let original = @word.new_blank_docx()
  let value = "a\tb\nc\rd"
  let first_request = @raw.raw_edit_request(
    "/document",
    "/w:document/w:body",
    SetAttribute,
    attribute="test",
    value~,
  )
  let first = @raw.raw_edit(Docx, original, first_request)
  let first_bytes = first.result_bytes(original)
  let first_xml = @raw.raw_read("whitespace.docx", first_bytes, "/document").xml_text()
  assert_true(first_xml.contains("test=\"a&#x9;b&#xA;c&#xD;d\""))
  let second_request = @raw.raw_edit_request(
    "/document",
    "/w:document/w:body[@test=\"a\\tb\\nc\\rd\"]",
    SetAttribute,
    attribute="matched",
    value="true",
  )
  let second = @raw.raw_edit(Docx, first_bytes, second_request)
  assert_true(
    @raw.raw_read(
      "whitespace.docx",
      second.result_bytes(first_bytes),
      "/document",
    )
    .xml_text()
    .contains("matched=\"true\""),
  )
}

///|
test "raw XML scanner distinguishes declarations from xml-stylesheet PIs" {
  let original = @word.new_blank_docx()
  let replacement = "<?xml-stylesheet type=\"text/xsl\" href=\"style.xsl\"?><w:document xmlns:w=\"\{word_namespace}\"><w:body><w:sectPr/></w:body></w:document>"
  let replaced = @raw.raw_replace_part(Docx, original, "/document", replacement)
  let replaced_bytes = replaced.result_bytes(original)
  assert_true(
    @raw.raw_read("pi.docx", replaced_bytes, "/document")
    .xml_text()
    .has_prefix("<?xml-stylesheet"),
  )
  let append = @raw.raw_edit_request(
    "/document",
    "/w:document/w:body",
    Append,
    xml="<w:p xmlns:w=\"\{word_namespace}\"><?xml-stylesheet type=\"text/xsl\"?></w:p>",
  )
  let edited = @raw.raw_edit(Docx, replaced_bytes, append)
  assert_true(
    @raw.raw_read("pi.docx", edited.result_bytes(replaced_bytes), "/document")
    .xml_text()
    .contains("<?xml-stylesheet type=\"text/xsl\"?>"),
  )
}
