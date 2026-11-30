///|
test "workbook protection roundtrip" {
  let workbook = @xlsx.Workbook::new()
  let opts = @xlsx.WorkbookProtectionOptions::with_values(
    password="secret",
    lock_structure=true,
    lock_windows=true,
  )
  workbook.protect_workbook(options=opts)
  let bytes = @xlsx.write(workbook)
  let archive = @zip.read_all(bytes) catch {
    ZipError(_, message) => fail("zip read failed: \{message}")
  }
  let workbook_xml = match archive.get("xl/workbook.xml") {
    Some(value) =>
      @encoding/utf8.decode(value) catch {
        _ => fail("workbook.xml utf8 decode failed")
      }
    None => fail("missing workbook.xml")
  }
  inspect(workbook_xml.contains("<workbookProtection"), content="true")
  inspect(workbook_xml.contains("lockStructure=\"1\""), content="true")
  inspect(workbook_xml.contains("lockWindows=\"1\""), content="true")
  inspect(
    workbook_xml.contains("workbookAlgorithmName=\"SHA-512\""),
    content="true",
  )
  let parsed = @xlsx.read(bytes)
  let bad = Ok(parsed.unprotect_workbook(password="bad")) catch { e => Err(e) }
  debug_inspect(
    bad,
    content="Err(InvalidWorkbookProtection(msg=\"workbook protection password mismatch\"))",
  )
  let ok = Ok(parsed.unprotect_workbook(password="secret")) catch {
    e => Err(e)
  }
  debug_inspect(ok, content="Ok(())")
}

///|
test "workbook protection mismatched password on no-hash protection" {
  let workbook = @xlsx.Workbook::new()
  workbook.protect_workbook()
  let bad : Result[Unit, Error] = Ok(
    workbook.unprotect_workbook(password="secret"),
  ) catch {
    e => Err(e)
  }
  inspect(
    bad is Err(@xlsx.XlsxError::InvalidWorkbookProtection(_)),
    content="true",
  )
}

///|
test "workbook protection with explicit algorithm option" {
  let workbook = @xlsx.Workbook::new()
  let opts = @xlsx.WorkbookProtectionOptions::with_values(
    password="secret",
    algorithm_name="SHA-512",
    lock_structure=true,
  )
  workbook.protect_workbook(options=opts)
  let bytes = @xlsx.write(workbook)
  let archive = @zip.read_all(bytes) catch {
    ZipError(_, message) => fail("zip read failed: \{message}")
  }
  let workbook_xml = match archive.get("xl/workbook.xml") {
    Some(value) =>
      @encoding/utf8.decode(value) catch {
        _ => fail("workbook.xml utf8 decode failed")
      }
    None => fail("missing workbook.xml")
  }
  inspect(
    workbook_xml.contains("workbookAlgorithmName=\"SHA-512\""),
    content="true",
  )
  let parsed = @xlsx.read(bytes)
  let ok = Ok(parsed.unprotect_workbook(password="secret")) catch {
    e => Err(e)
  }
  debug_inspect(ok, content="Ok(())")
}
