///|
struct MemWriter {
  data : Array[Byte]
  controller : @async/io.BinaryWriterController
}

///|
impl @async/io.BinaryWriterImpl for MemWriter with fn name(_) {
  "MemWriter"
}

///|
impl @async/io.BinaryWriterImpl for MemWriter with fn get_controller(self) {
  self.controller
}

///|
impl @async/io.BinaryWriterImpl for MemWriter with fn raw_write_impl(
  self,
  bytes,
  offset~,
  len~,
) {
  for byte in bytes[offset:offset + len] {
    self.data.push(byte)
  }
  len
}

///|
impl @async/io.BinaryWriterImpl for MemWriter with fn flush_partial_data(_) {
  ()
}

///|
impl @async/io.BinaryWriter for MemWriter

///|
#cfg(target="native")
async test "open file save and save_as" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  workbook.set_cell("Sheet1", "A1", "alpha")
  let stamp = @env.now().to_string()
  let path = "mbtexcel_io_\{stamp}.xlsx"
  workbook.save_as(path)
  let parsed = @xlsx.open_file(path)
  debug_inspect(parsed.get_cell("Sheet1", "A1"), content="Some(\"alpha\")")
  parsed.set_cell("Sheet1", "A1", "beta")
  parsed.save()
  let parsed2 = @xlsx.open_file(path)
  debug_inspect(parsed2.get_cell("Sheet1", "A1"), content="Some(\"beta\")")
  @async/fs.remove(path) catch {
    err => fail("remove file failed: \{err}")
  }
}

///|
#cfg(target="native")
async test "save_as rejects unsupported extension" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  let result : Result[Unit, Error] = Ok(workbook.save_as("bad.foo")) catch {
    e => Err(e)
  }
  match result {
    Err(@xlsx.XlsxError::InvalidSheetOperation(msg~)) =>
      inspect(msg, content="unsupported workbook file format")
    _ => fail("expected unsupported workbook file format error")
  }
}

///|
#cfg(target="native")
async test "save_as sets workbook content type by extension" {
  let stamp = @env.now().to_string()
  let path_xltx = "mbtexcel_type_\{stamp}.xltx"
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  workbook.save_as(path_xltx)
  let types_xml = {
    let data = @async/fs.read_binary(path_xltx) catch {
      err => fail("read file failed: \{err}")
    }
    let archive = @zip.read_all(data) catch {
      ZipError(_, message) => fail("zip read failed: \{message}")
    }
    match archive.get("[Content_Types].xml") {
      Some(value) =>
        @encoding/utf8.decode(value) catch {
          _ => fail("content types utf8 decode failed")
        }
      None => fail("missing content types")
    }
  }
  inspect(
    types_xml.contains(
      "application/vnd.openxmlformats-officedocument.spreadsheetml.template.main+xml",
    ),
    content="true",
  )
  inspect(
    types_xml.contains("application/vnd.ms-office.vbaProject"),
    content="true",
  )
  @async/fs.remove(path_xltx) catch {
    err => fail("remove file failed: \{err}")
  }
  let path_xlam = "mbtexcel_type_\{stamp}.xlam"
  let workbook2 = @xlsx.Workbook::new()
  ignore(workbook2.add_sheet("Sheet1"))
  workbook2.save_as(path_xlam)
  let types_xml2 = {
    let data = @async/fs.read_binary(path_xlam) catch {
      err => fail("read file failed: \{err}")
    }
    let archive = @zip.read_all(data) catch {
      ZipError(_, message) => fail("zip read failed: \{message}")
    }
    match archive.get("[Content_Types].xml") {
      Some(value) =>
        @encoding/utf8.decode(value) catch {
          _ => fail("content types utf8 decode failed")
        }
      None => fail("missing content types")
    }
  }
  inspect(
    types_xml2.contains("application/vnd.ms-excel.addin.macroEnabled.main+xml"),
    content="true",
  )
  @async/fs.remove(path_xlam) catch {
    err => fail("remove file failed: \{err}")
  }
  let path_xltm = "mbtexcel_type_\{stamp}.xltm"
  let workbook3 = @xlsx.Workbook::new()
  ignore(workbook3.add_sheet("Sheet1"))
  workbook3.save_as(path_xltm)
  let types_xml3 = {
    let data = @async/fs.read_binary(path_xltm) catch {
      err => fail("read file failed: \{err}")
    }
    let archive = @zip.read_all(data) catch {
      ZipError(_, message) => fail("zip read failed: \{message}")
    }
    match archive.get("[Content_Types].xml") {
      Some(value) =>
        @encoding/utf8.decode(value) catch {
          _ => fail("content types utf8 decode failed")
        }
      None => fail("missing content types")
    }
  }
  inspect(
    types_xml3.contains(
      "application/vnd.ms-excel.template.macroEnabled.main+xml",
    ),
    content="true",
  )
  @async/fs.remove(path_xltm) catch {
    err => fail("remove file failed: \{err}")
  }
  let path_vba_xlsx = "mbtexcel_type_\{stamp}_vba.xlsx"
  let workbook4 = @xlsx.Workbook::new()
  ignore(workbook4.add_sheet("Sheet1"))
  let vba_header : Array[Byte] = [
    0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1,
  ]
  workbook4.add_vba_project(Bytes::from_array(vba_header))
  workbook4.save_as(path_vba_xlsx)
  let types_xml4 = {
    let data = @async/fs.read_binary(path_vba_xlsx) catch {
      err => fail("read file failed: \{err}")
    }
    let archive = @zip.read_all(data) catch {
      ZipError(_, message) => fail("zip read failed: \{message}")
    }
    match archive.get("[Content_Types].xml") {
      Some(value) =>
        @encoding/utf8.decode(value) catch {
          _ => fail("content types utf8 decode failed")
        }
      None => fail("missing content types")
    }
  }
  inspect(
    types_xml4.contains("application/vnd.ms-excel.sheet.macroEnabled.main+xml"),
    content="false",
  )
  @async/fs.remove(path_vba_xlsx) catch {
    err => fail("remove file failed: \{err}")
  }
}

///|
async test "open_reader from pipe" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  workbook.set_cell("Sheet1", "B2", "gamma")
  let bytes = workbook.write_to_buffer()
  let (reader, writer) = @async/io.memory_pipe()
  @async.with_task_group(group => {
    group.spawn_bg(() => {
      defer writer.close()
      writer.write(bytes)
    })
    let parsed = @xlsx.open_reader(reader)
    debug_inspect(parsed.get_cell("Sheet1", "B2"), content="Some(\"gamma\")")
  })
}

///|
async test "read_zip_reader from pipe" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  workbook.set_cell("Sheet1", "E5", "reader")
  let bytes = workbook.write_to_buffer()
  let (reader, writer) = @async/io.memory_pipe()
  @async.with_task_group(group => {
    group.spawn_bg(() => {
      defer writer.close()
      writer.write(bytes)
    })
    let parsed = @xlsx.read_zip_reader(reader)
    debug_inspect(parsed.get_cell("Sheet1", "E5"), content="Some(\"reader\")")
  })
}

///|
async test "open_reader stops at the package byte limit" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  let bytes = workbook.write_to_buffer()
  let limits = @xlsx.ReadLimits::with_values(max_package_bytes=1)
  let (reader, writer) = @async/io.memory_pipe()
  @async.with_task_group(group => {
    group.spawn_bg(() => {
      defer writer.close()
      writer.write(bytes)
    })
    try ignore(@xlsx.open_reader(reader, limits~)) catch {
      @xlsx.ResourceLimitExceeded(kind~, limit~, actual~) => {
        inspect(kind, content="package_bytes")
        assert_eq(limit, 1)
        assert_eq(actual, 2)
      }
      error => raise error
    } noraise {
      _ => fail("expected reader package limit")
    }
  })
}

///|
#cfg(target="native")
async test "open_file checks size before reading" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  let bytes = workbook.write_to_buffer()
  let stamp = @env.now().to_string()
  let path = "mbtexcel_bounded_open_\{stamp}.xlsx"
  @async/fs.write_binary(
    path,
    bytes,
    create_mode=CreateOrTruncate,
    permission=0o644,
  )
  let limits = @xlsx.ReadLimits::with_values(max_package_bytes=1)
  let result : Result[@xlsx.Workbook, Error] = Ok(
    @xlsx.open_file(path, limits~),
  ) catch {
    error => Err(error)
  }
  @async/fs.remove(path)
  match result {
    Err(@xlsx.ResourceLimitExceeded(kind~, limit~, actual~)) => {
      inspect(kind, content="package_bytes")
      assert_eq(limit, 1)
      assert_eq(actual, bytes.length())
    }
    _ => fail("expected file package limit")
  }
}

///|
test "write_to_buffer roundtrip" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  workbook.set_cell("Sheet1", "C3", "pipe")
  let bytes = workbook.write_to_buffer()
  let parsed = @xlsx.read(bytes)
  debug_inspect(parsed.get_cell("Sheet1", "C3"), content="Some(\"pipe\")")
}

///|
test "custom zip writer used" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  workbook.set_cell("Sheet1", "A1", "alpha")
  let called = Ref(false)
  workbook.set_zip_writer(archive => {
    called.val = true
    @zip.write(archive, preserve=true)
  })
  let bytes = workbook.write_to_buffer()
  guard called.val else { fail("zip writer was not called") }
  let parsed = @xlsx.read(bytes)
  debug_inspect(parsed.get_cell("Sheet1", "A1"), content="Some(\"alpha\")")
}

///|
async test "write wrapper" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  workbook.set_cell("Sheet1", "A1", "alpha")
  let writer = MemWriter::{ data: [], controller: BinaryWriterController(), }
  workbook.write(writer)
  let bytes = Bytes::from_array(writer.data)
  let parsed = @xlsx.read(bytes)
  debug_inspect(parsed.get_cell("Sheet1", "A1"), content="Some(\"alpha\")")
}

///|
async test "write_to returns byte length" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  workbook.set_cell("Sheet1", "D4", "delta")
  let bytes = workbook.write_to_buffer()
  let writer = MemWriter::{ data: [], controller: BinaryWriterController(), }
  let size = workbook.write_to(writer)
  let written = Bytes::from_array(writer.data)
  inspect(size == bytes.length(), content="true")
  inspect(written == bytes, content="true")
}
