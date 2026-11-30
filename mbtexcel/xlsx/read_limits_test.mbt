///|
fn bounded_workbook_fixture() -> Bytes raise @xlsx.XlsxError {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Data"))
  workbook.set_cell("Data", "A1", "bounded")
  workbook.set_cell_float("Data", "B2", 42.0)
  @xlsx.write(workbook)
}

///|
fn bounded_fixture_archive(
  bytes : BytesView,
  max_entries~ : Int32 = 8192,
  max_entry_uncompressed_bytes~ : Int32 = 64 * 1024 * 1024,
  max_total_uncompressed_bytes~ : Int32 = 256 * 1024 * 1024,
) -> @zip.Archive raise @zip.ZipError {
  @zip.read_all(
    bytes,
    limits=ReadLimits(
      max_package_bytes=128 * 1024 * 1024,
      max_entries~,
      max_entry_uncompressed_bytes~,
      max_total_uncompressed_bytes~,
    ),
  )
}

///|
fn replace_xlsx_part(
  source : BytesView,
  path : String,
  content : String,
) -> Bytes raise {
  let archive = @zip.read_all(source)
  if !archive.replace(path, @encoding/utf8.encode(content)) {
    fail("missing XLSX fixture part: \{path}")
  }
  @zip.write(archive, preserve=true)
}

///|
fn add_unused_relationship_part(
  source : BytesView,
  content : String,
) -> Bytes raise {
  let archive = @zip.read_all(source)
  archive.insert("custom/_rels/unused.rels", @encoding/utf8.encode(content))
  @zip.write(archive, preserve=true)
}

///|
fn lying_deflate_package() -> Bytes raise {
  let archive = @zip.Archive()
  let data = Array::make(4096, b'A')
  archive.insert("bomb.xml", Bytes::from_array(data), compression=Deflate)
  let raw = @zip.write(archive, preserve=true).to_array()
  let mut central = -1
  for index in 0..<(raw.length() - 3) {
    if raw[index] == b'P' &&
      raw[index + 1] == b'K' &&
      raw[index + 2] == 0x01 &&
      raw[index + 3] == 0x02 {
      central = index
      break
    }
  }
  if central < 0 {
    fail("missing central directory")
  }
  // Lie in both the local and central uncompressed-size declarations. The
  // ZIP reader must still reject the observed 4 KiB output before
  // materializing the entry payload, despite the smaller declared size.
  for offset in [22, central + 24] {
    raw[offset] = 16
    raw[offset + 1] = 0
    raw[offset + 2] = 0
    raw[offset + 3] = 0
  }
  Bytes::from_array(raw)
}

///|
test "bounded archive and byte reads produce equivalent workbooks" {
  let bytes = bounded_workbook_fixture()
  let from_bytes = @xlsx.read(bytes)
  let from_archive = @xlsx.read_bounded_archive(bounded_fixture_archive(bytes))
  debug_inspect(
    from_bytes.get_cell_value("Data", "A1"),
    content="Some(\"bounded\")",
  )
  debug_inspect(
    from_archive.get_cell_value("Data", "A1"),
    content="Some(\"bounded\")",
  )
  inspect(@xlsx.write(from_archive) == @xlsx.write(from_bytes), content="true")
}

///|
test "direct XLSX reads reject OPC-derivable part names" {
  for
    entries in [
      ["custom/a.xml", "custom/a.xml/child.xml"],
      ["custom/a.xml/child.xml", "custom/a.xml"],
    ] {
    let archive = @zip.read_all(bounded_workbook_fixture())
    for name in entries {
      archive.insert(name, b"part")
    }
    let result : Result[@xlsx.Workbook, Error] = Ok(
      @xlsx.read(@zip.write(archive, preserve=true)),
    ) catch {
      error => Err(error)
    }
    match result {
      Err(@xlsx.InvalidPackage(msg~)) =>
        assert_true(msg.contains("OPC part names are derivable"))
      _ => fail("expected direct XLSX derivable-part rejection")
    }
  }
}

///|
test "bounded reads cap materialized cells across worksheets" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("One"))
  ignore(workbook.add_sheet("Two"))
  workbook.set_cell("One", "A1", "first")
  workbook.set_cell("Two", "A1", "second")
  let bytes = @xlsx.write(workbook)
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(
      bytes,
      limits=@xlsx.ReadLimits::with_values(max_materialized_cells=1),
    ),
  ) catch {
    error => Err(error)
  }
  match result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="materialized_cells")
      assert_eq(limit, 1)
      assert_eq(actual, 2)
    }
    _ => fail("expected aggregate materialized-cell limit")
  }
}

///|
test "bounded reads cap retained row and column dimensions across worksheets" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("One"))
  ignore(workbook.add_sheet("Two"))
  workbook.set_row_height("One", 1, 20.0)
  workbook.set_col_width("Two", 1, 12.0)
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(
      @xlsx.write(workbook),
      limits=@xlsx.ReadLimits::with_values(
        max_materialized_row_column_dimensions=1,
      ),
    ),
  ) catch {
    error => Err(error)
  }
  match result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="materialized_row_column_dimensions")
      assert_eq(limit, 1)
      assert_eq(actual, 2)
    }
    _ => fail("expected aggregate row/column-dimension limit")
  }
}

///|
test "bounded reads cap overlapping row and column dimension expansion work" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Data"))
  let archive = @zip.read_all(@xlsx.write(workbook))
  let path = "xl/worksheets/sheet1.xml"
  let sheet_xml = match archive.get(path) {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing worksheet XML")
  }
  let dimensions =
    #|<cols><col min="1" max="3" width="10" customWidth="1"/><col min="1" max="3" width="11" customWidth="1"/></cols><sheetData>
  assert_true(
    archive.replace(
      path,
      @encoding/utf8.encode(
        sheet_xml.replace(old="<sheetData>", new=dimensions),
      ),
    ),
  )
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(
      @zip.write(archive, preserve=true),
      limits=@xlsx.ReadLimits::with_values(max_row_column_dimension_work=5),
    ),
  ) catch {
    error => Err(error)
  }
  match result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="row_column_dimension_work")
      assert_eq(limit, 5)
      assert_true(actual > limit)
    }
    _ => fail("expected row/column dimension work limit")
  }
}

///|
test "archive read accepts compatibility and constructed archives" {
  let bytes = bounded_workbook_fixture()
  // A compatibility-read (unbounded) archive of a small workbook now reads
  // fine: ZIP provenance is not tracked, only content limits are re-checked.
  let compat_result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read_bounded_archive(@zip.read_all(bytes)),
  ) catch {
    error => Err(error)
  }
  match compat_result {
    Ok(workbook) =>
      debug_inspect(
        workbook.get_cell_value("Data", "A1"),
        content="Some(\"bounded\")",
      )
    Err(_) => fail("expected a compatibility-read archive to succeed")
  }
  // A constructed empty archive is a well-formed ZIP but lacks required parts.
  let constructed_result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read_bounded_archive(Archive()),
  ) catch {
    error => Err(error)
  }
  inspect(constructed_result is Err(_), content="true")
}

///|
test "archive read rechecks content limits regardless of read provenance" {
  let bytes = bounded_workbook_fixture()
  let archive = bounded_fixture_archive(bytes, max_entries=8193)
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read_bounded_archive(archive),
  ) catch {
    error => Err(error)
  }
  match result {
    Ok(workbook) =>
      debug_inspect(
        workbook.get_cell_value("Data", "A1"),
        content="Some(\"bounded\")",
      )
    Err(_) => fail("expected a bounded archive read to succeed")
  }
}

///|
test "archive mutation reads back as an invalid package without corrupting its source" {
  let bytes = bounded_workbook_fixture()
  let source = bounded_fixture_archive(bytes)
  let changed = source.copy()
  assert_true(changed.replace("xl/workbook.xml", b"<workbook/>"))
  let changed_result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read_bounded_archive(changed),
  ) catch {
    error => Err(error)
  }
  // The mutated archive is re-encoded under the same content limits and reads
  // as an invalid package (empty-workbook XML) rather than an unbounded source.
  inspect(changed_result is Err(@xlsx.InvalidXml(_)), content="true")
  debug_inspect(
    @xlsx.read_bounded_archive(source).get_cell_value("Data", "A1"),
    content="Some(\"bounded\")",
  )
}

///|
test "byte read classifies package and inflation resource limits" {
  let bytes = bounded_workbook_fixture()
  let package_limits = @xlsx.ReadLimits::with_values(
    max_package_bytes=bytes.length() - 1,
  )
  let package_result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(bytes, limits=package_limits),
  ) catch {
    error => Err(error)
  }
  match package_result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="package_bytes")
      assert_eq(limit, bytes.length() - 1)
      assert_eq(actual, bytes.length())
    }
    _ => fail("expected package byte limit")
  }

  let inflation_limits = @xlsx.ReadLimits::with_values(
    max_entry_uncompressed_bytes=1,
    max_total_uncompressed_bytes=1,
    max_xml_part_bytes=1,
  )
  let inflation_result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(bytes, limits=inflation_limits),
  ) catch {
    error => Err(error)
  }
  match inflation_result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="entry_uncompressed_bytes")
      assert_eq(limit, 1)
      assert_true(actual > limit)
    }
    _ => fail("expected inflation limit")
  }
}

///|
test "byte read classifies entry-count, aggregate, and source-copy limits" {
  let bytes = bounded_workbook_fixture()
  let archive = @zip.read_all(bytes)
  let entries = archive.entries()
  let mut largest_entry = 0
  let mut aggregate = 0
  for entry in entries {
    let size = entry.data().length()
    if size > largest_entry {
      largest_entry = size
    }
    aggregate += size
  }
  assert_true(entries.length() > 1)
  assert_true(largest_entry > 0)
  assert_true(aggregate > largest_entry)

  let entry_count_limit = entries.length() - 1
  let entry_count_result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(
      bytes,
      limits=@xlsx.ReadLimits::with_values(
        max_archive_entries=entry_count_limit,
      ),
    ),
  ) catch {
    error => Err(error)
  }
  match entry_count_result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="entry_count")
      assert_eq(limit, entry_count_limit)
      assert_true(actual > limit)
    }
    _ => fail("expected entry-count limit")
  }

  let aggregate_limit = aggregate - 1
  let aggregate_result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(
      bytes,
      limits=@xlsx.ReadLimits::with_values(
        max_entry_uncompressed_bytes=largest_entry,
        max_total_uncompressed_bytes=aggregate_limit,
        max_xml_part_bytes=largest_entry,
      ),
    ),
  ) catch {
    error => Err(error)
  }
  match aggregate_result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="total_uncompressed_bytes")
      assert_eq(limit, aggregate_limit)
      assert_true(actual > limit)
    }
    _ => fail("expected aggregate inflation limit")
  }

  let source_copy_result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(
      bytes,
      limits=@xlsx.ReadLimits::with_values(max_total_preserved_source_bytes=1),
    ),
  ) catch {
    error => Err(error)
  }
  match source_copy_result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="total_preserved_source_bytes")
      assert_eq(limit, 1)
      assert_true(actual > limit)
    }
    _ => fail("expected preserved source-copy limit")
  }
}

///|
test "XLSX reads stop a deflate stream whose declarations lie" {
  let bytes = lying_deflate_package()
  let limits = @xlsx.ReadLimits::with_values(
    max_entry_uncompressed_bytes=32,
    max_total_uncompressed_bytes=32,
    max_xml_part_bytes=32,
  )
  let result : Result[@xlsx.Workbook, Error] = Ok(@xlsx.read(bytes, limits~)) catch {
    error => Err(error)
  }
  match result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="entry_uncompressed_bytes")
      @test.assert_eq(limit, 32)
      // flate 0.10 reports the output observed in its bounded scratch buffer.
      @test.assert_eq(actual, 4096)
    }
    _ => fail("expected streaming deflate limit")
  }
}

///|
test "archive read enforces XML limits after provenance verification" {
  let bytes = bounded_workbook_fixture()
  let limits = @xlsx.ReadLimits::with_values(max_xml_part_bytes=1)
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read_bounded_archive(bounded_fixture_archive(bytes), limits~),
  ) catch {
    error => Err(error)
  }
  match result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="xml_part_bytes")
      assert_eq(limit, 1)
      assert_true(actual > limit)
    }
    _ => fail("expected XML part limit")
  }
}

///|
test "semantic read limits reject XML items and derived column expansion" {
  let bytes = bounded_workbook_fixture()
  let worksheet =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
    #|  <cols><col min="1" max="16384" width="12"/></cols>
    #|  <sheetData/>
    #|</worksheet>
    #|
  let expanded = replace_xlsx_part(bytes, "xl/worksheets/sheet1.xml", worksheet)
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(
      expanded,
      limits=@xlsx.ReadLimits::with_values(max_parser_items=1000),
    ),
  ) catch {
    error => Err(error)
  }
  match result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="parser_items")
      assert_eq(limit, 1000)
      assert_true(actual > limit)
    }
    _ => fail("expected parser item limit")
  }
}

///|
test "comments and CDATA cannot inject worksheet cells or column expansion" {
  let bytes = bounded_workbook_fixture()
  let fake_columns = "<col min=\"1\" max=\"16384\" width=\"12\"/>".repeat(8)
  let fake_cell =
    #|<row r="99"><c r="Z99" t="str"><v>phantom</v></c></row>
  let worksheet = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" +
    "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">\n" +
    "  <!-- " +
    fake_columns +
    " " +
    fake_cell +
    " -->\n" +
    "  <![CDATA[" +
    fake_columns +
    " " +
    fake_cell +
    "]]>\n" +
    "  <sheetData><row r=\"1\"><c r=\"A1\" t=\"str\"><v>real</v></c>" +
    "<c r=\"B1\" t=\"str\"><v><![CDATA[<literal>&value]]></v></c></row></sheetData>\n" +
    "</worksheet>\n"
  let parsed = @xlsx.read(
    replace_xlsx_part(bytes, "xl/worksheets/sheet1.xml", worksheet),
    limits=@xlsx.ReadLimits::with_values(max_parser_items=1000),
  )
  debug_inspect(parsed.get_cell_value("Data", "A1"), content="Some(\"real\")")
  debug_inspect(
    parsed.get_cell_value("Data", "B1"),
    content="Some(\"<literal>&value\")",
  )
  debug_inspect(parsed.get_cell_value("Data", "Z99"), content="None")
}

///|
test "semantic read limits charge sqref token materialization" {
  let bytes = bounded_workbook_fixture()
  let refs : Array[String] = []
  for _ in 0..<1200 {
    refs.push("A1")
  }
  let joined_refs = refs.join(" ")
  let worksheet = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" +
    "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">\n" +
    "  <sheetViews><sheetView workbookViewId=\"0\"><selection sqref=\"" +
    joined_refs +
    "\"/></sheetView></sheetViews>\n" +
    "  <sheetData/>\n" +
    "</worksheet>\n"
  let expanded = replace_xlsx_part(bytes, "xl/worksheets/sheet1.xml", worksheet)
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(
      expanded,
      limits=@xlsx.ReadLimits::with_values(max_parser_items=1000),
    ),
  ) catch {
    error => Err(error)
  }
  match result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="parser_items")
      assert_eq(limit, 1000)
      assert_true(actual > limit)
    }
    _ => fail("expected sqref parser item limit")
  }
}

///|
test "semantic read limits bound cumulative parser work" {
  let bytes = bounded_workbook_fixture()
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(
      bytes,
      limits=@xlsx.ReadLimits::with_values(max_parser_work_units=1),
    ),
  ) catch {
    error => Err(error)
  }
  match result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="parser_work_units")
      assert_eq(limit, 1)
      assert_true(actual > limit)
    }
    _ => fail("expected parser work limit")
  }
}

///|
test "semantic read preflight charges unused relationship XML" {
  let source = bounded_workbook_fixture()
  let large_relationships = add_unused_relationship_part(
    source,
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    " ".repeat(2 * 1024 * 1024) +
    "</Relationships>",
  )
  let markup_relationships = add_unused_relationship_part(
    source,
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<x/>".repeat(8192) +
    "</Relationships>",
  )
  let aggregate_limit = 1024 * 1024
  let markup_limit = 4096
  let aggregate_limits = @xlsx.ReadLimits::with_values(
    max_total_xml_bytes=aggregate_limit,
  )
  let work_limits = @xlsx.ReadLimits::with_values(
    max_parser_work_units=aggregate_limit,
  )
  let markup_limits = @xlsx.ReadLimits::with_values(
    max_xml_markup_tokens=markup_limit,
  )
  // Each policy accepts the ordinary workbook; only the unused relationship
  // part pushes the corresponding shared budget over its ceiling.
  for limits in [aggregate_limits, work_limits, markup_limits] {
    ignore(@xlsx.read(source, limits~))
  }
  for
    entry in [
      (
        large_relationships, aggregate_limits, "total_xml_bytes", aggregate_limit,
      ),
      (large_relationships, work_limits, "parser_work_units", aggregate_limit),
      (markup_relationships, markup_limits, "xml_markup_tokens", markup_limit),
    ] {
    let (bytes, limits, expected_kind, expected_limit) = entry
    let result : Result[@xlsx.Workbook, Error] = Ok(@xlsx.read(bytes, limits~)) catch {
      error => Err(error)
    }
    match result {
      Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
        assert_eq(kind, expected_kind)
        assert_eq(limit, expected_limit)
        assert_true(actual > limit)
      }
      _ => fail("expected unused relationship XML limit")
    }
  }
}

///|
test "semantic read limits bound sheet fan-out before worksheet parsing" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("One"))
  ignore(workbook.add_sheet("Two"))
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(
      @xlsx.write(workbook),
      limits=@xlsx.ReadLimits::with_values(max_workbook_sheets=1),
    ),
  ) catch {
    error => Err(error)
  }
  match result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="workbook_sheets")
      assert_eq(limit, 1)
      assert_eq(actual, 2)
    }
    _ => fail("expected workbook sheet limit")
  }
}

///|
test "duplicate logical sheets cannot reparse one worksheet part" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("One"))
  ignore(workbook.add_sheet("Two"))
  let bytes = @xlsx.write(workbook)
  let archive = @zip.read_all(bytes)
  let rels_path = "xl/_rels/workbook.xml.rels"
  let rels = match archive.get(rels_path) {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing workbook relationships")
  }
  let duplicated = rels.replace_all(
    old="worksheets/sheet2.xml",
    new="worksheets/sheet1.xml",
  )
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(replace_xlsx_part(bytes, rels_path, duplicated)),
  ) catch {
    error => Err(error)
  }
  inspect(
    result is Err(@xlsx.InvalidXml(msg="sheet part referenced more than once")),
    content="true",
  )
}

///|
test "read cancellation callback stops semantic preflight" {
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(bounded_workbook_fixture(), cancelled=() => true),
  ) catch {
    error => Err(error)
  }
  inspect(result is Err(@xlsx.ReadCancelled), content="true")
}

///|
test "bounded archive CRC verification polls cancellation inside an entry" {
  let source = @zip.read_all(bounded_workbook_fixture())
  let padded = @zip.Archive()
  // Keep this first so the sixth callback is the 4 KiB checkpoint inside its
  // CRC loop, after the archive and entry boundary checks.
  padded.insert("padding.bin", Bytes::make(16 * 1024, b'x'))
  for entry in source.entries() {
    padded.insert(entry.name(), entry.data())
  }
  let bounded = bounded_fixture_archive(@zip.write(padded, preserve=true))
  let checks = [0]
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read_bounded_archive(bounded, cancelled=() => {
      checks[0] += 1
      checks[0] >= 6
    }),
  ) catch {
    error => Err(error)
  }
  assert_eq(checks[0], 6)
  assert_true(result is Err(@xlsx.ReadCancelled))
}

///|
test "read completion observes cancellation at its final checkpoint" {
  let bytes = bounded_workbook_fixture()
  let baseline_checks = [0]
  ignore(
    @xlsx.read(bytes, cancelled=() => {
      baseline_checks[0] += 1
      false
    }),
  )
  let checks = [0]
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(bytes, cancelled=() => {
      checks[0] += 1
      checks[0] >= baseline_checks[0]
    }),
  ) catch {
    error => Err(error)
  }
  assert_true(baseline_checks[0] > 1)
  assert_eq(checks[0], baseline_checks[0])
  assert_true(result is Err(@xlsx.ReadCancelled))
}

///|
test "logical XML limit follows a worksheet relationship with a non-XML suffix" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Data"))
  workbook.set_cell("Data", "A1", "logical XML")
  let source = @zip.read_all(@xlsx.write(workbook))
  let sheet_path = "xl/worksheets/sheet1.xml"
  let moved_sheet_path = "xl/worksheets/sheet1.dat"
  let sheet_bytes = match source.get(sheet_path) {
    Some(value) => value
    None => fail("missing source worksheet")
  }
  let sheet_xml = @encoding/utf8.decode(sheet_bytes) catch {
    _ => fail("worksheet is not UTF-8")
  }
  let mut xml_limit = 0
  for entry in source.entries() {
    if entry.name() != sheet_path && entry.data().length() > xml_limit {
      xml_limit = entry.data().length()
    }
  }
  xml_limit += 1
  let padded_sheet_xml = sheet_xml.replace_all(
    old="</worksheet>",
    new=" ".repeat(xml_limit + 1024) + "</worksheet>",
  )
  let padded_sheet = @encoding/utf8.encode(padded_sheet_xml)
  assert_true(padded_sheet.length() > xml_limit)
  let updated = @zip.Archive()
  for entry in source.entries() {
    if entry.name() == sheet_path ||
      entry.name() == "xl/_rels/workbook.xml.rels" ||
      entry.name() == "[Content_Types].xml" {
      continue
    }
    updated.insert(entry.name(), entry.data())
  }
  let workbook_rels = match source.get("xl/_rels/workbook.xml.rels") {
    Some(value) =>
      @encoding/utf8.decode(value) catch {
        _ => fail("workbook relationships are not UTF-8")
      }
    None => fail("missing workbook relationships")
  }
  let content_types = match source.get("[Content_Types].xml") {
    Some(value) =>
      @encoding/utf8.decode(value) catch {
        _ => fail("content types are not UTF-8")
      }
    None => fail("missing content types")
  }
  updated.insert(moved_sheet_path, padded_sheet)
  updated.insert(
    "xl/_rels/workbook.xml.rels",
    @encoding/utf8.encode(
      workbook_rels.replace_all(
        old="worksheets/sheet1.xml",
        new="worksheets/sheet1.dat",
      ),
    ),
  )
  updated.insert(
    "[Content_Types].xml",
    @encoding/utf8.encode(
      content_types.replace_all(
        old="/xl/worksheets/sheet1.xml",
        new="/xl/worksheets/sheet1.dat",
      ),
    ),
  )
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(
      @zip.write(updated, preserve=true),
      limits=@xlsx.ReadLimits::with_values(max_xml_part_bytes=xml_limit),
    ),
  ) catch {
    error => Err(error)
  }
  match result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="xml_part_bytes")
      assert_eq(limit, xml_limit)
      assert_eq(actual, padded_sheet.length())
    }
    _ => fail("expected logical XML part limit")
  }
}

///|
test "logical XML limit follows a drawing chart relationship" {
  let workbook = @xlsx.Workbook::new()
  let sheet = workbook.add_sheet("Data")
  let chart_xml =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<c:chartSpace xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart">
    #|  <c:chart/>
    #|</c:chartSpace>
  sheet.add_chart("C3", chart_xml)
  let source = @zip.read_all(@xlsx.write(workbook))
  let chart_path = "xl/charts/chart1.xml"
  let moved_chart_path = "xl/charts/chart1.dat"
  let chart_bytes = match source.get(chart_path) {
    Some(value) => value
    None => fail("missing source chart")
  }
  let mut xml_limit = 0
  for entry in source.entries() {
    if entry.name() != chart_path && entry.data().length() > xml_limit {
      xml_limit = entry.data().length()
    }
  }
  xml_limit += 1
  let padded_chart : Array[Byte] = chart_bytes.to_array()
  padded_chart.append(
    @encoding/utf8.encode(" ".repeat(xml_limit + 1024)).to_array(),
  )
  let padded_chart = Bytes::from_array(padded_chart)
  assert_true(padded_chart.length() > xml_limit)
  let drawing_rels_path = "xl/drawings/_rels/drawing1.xml.rels"
  let drawing_rels = match source.get(drawing_rels_path) {
    Some(value) =>
      @encoding/utf8.decode(value) catch {
        _ => fail("drawing relationships are not UTF-8")
      }
    None => fail("missing drawing relationships")
  }
  let content_types = match source.get("[Content_Types].xml") {
    Some(value) =>
      @encoding/utf8.decode(value) catch {
        _ => fail("content types are not UTF-8")
      }
    None => fail("missing content types")
  }
  let updated = @zip.Archive()
  for entry in source.entries() {
    if entry.name() == chart_path ||
      entry.name() == drawing_rels_path ||
      entry.name() == "[Content_Types].xml" {
      continue
    }
    updated.insert(entry.name(), entry.data())
  }
  updated.insert(moved_chart_path, padded_chart)
  updated.insert(
    drawing_rels_path,
    @encoding/utf8.encode(
      drawing_rels.replace_all(
        old="../charts/chart1.xml",
        new="../charts/chart1.dat",
      ),
    ),
  )
  updated.insert(
    "[Content_Types].xml",
    @encoding/utf8.encode(
      content_types.replace_all(
        old="/xl/charts/chart1.xml",
        new="/xl/charts/chart1.dat",
      ),
    ),
  )
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(
      @zip.write(updated, preserve=true),
      limits=@xlsx.ReadLimits::with_values(max_xml_part_bytes=xml_limit),
    ),
  ) catch {
    error => Err(error)
  }
  match result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="xml_part_bytes")
      assert_eq(limit, xml_limit)
      assert_eq(actual, padded_chart.length())
    }
    _ => fail("expected drawing chart XML part limit")
  }
}

///|
test "bounded XLSX reads reject a stored entry with a mismatched CRC" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Data"))
  workbook.set_cell("Data", "A1", "alpha")
  let source = @zip.read_all(@xlsx.write(workbook))
  let stored = @zip.Archive()
  for entry in source.entries() {
    stored.insert(entry.name(), entry.data(), compression=Store)
  }
  let stored_bytes = @zip.write(stored, preserve=true)
  let bytes = stored_bytes.to_array()
  let original : Bytes = b"alpha"
  let replacement : Bytes = b"bravo"
  let mut payload_at = -1
  for index in 0..<(bytes.length() - original.length()) {
    if Bytes::from_array(bytes[index:index + original.length()]) == original {
      payload_at = index
      break
    }
  }
  assert_true(payload_at >= 0)
  for index in 0..<replacement.length() {
    bytes[payload_at + index] = replacement[index]
  }
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(Bytes::from_array(bytes)),
  ) catch {
    error => Err(error)
  }
  inspect(
    result is Err(@xlsx.InvalidPackage(msg="ZIP entry CRC mismatch")),
    content="true",
  )
}

///|
test "malformed ZIPs have a stable package classification" {
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.read(b"not a ZIP package"),
  ) catch {
    error => Err(error)
  }
  match result {
    Err(@xlsx.InvalidPackage(msg~)) =>
      inspect(msg, content="unreadable ZIP package")
    _ => fail("expected stable invalid package error")
  }
}
