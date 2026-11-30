///|
fn count_occurrences(text : StringView, needle : StringView) -> Int32 {
  let mut count = 0
  let mut rest = text.to_owned()
  let target = needle.to_owned()
  if target == "" {
    return 0
  }
  while true {
    match rest.find(target) {
      Some(pos) => {
        count = count + 1
        let next = pos + target.length()
        rest = rest[next:].to_owned()
      }
      None => break
    }
  }
  count
}

///|
test "formula opts array writes typed formula" {
  let workbook = @xlsx.Workbook::new()
  let sheet = workbook.add_sheet("Sheet1")
  sheet.set_cell_formula_opts(
    "A1",
    "{1,2;3,4}",
    opts=@xlsx.FormulaOpts::array("A1:B2"),
  )
  let bytes = @xlsx.write(workbook)
  let archive = @zip.read_all(bytes) catch {
    ZipError(_, message) => fail("zip read failed: \{message}")
  }
  let sheet_xml = match archive.get("xl/worksheets/sheet1.xml") {
    Some(value) =>
      @encoding/utf8.decode(value) catch {
        _ => fail("sheet1.xml utf8 decode failed")
      }
    None => fail("missing sheet1.xml")
  }
  inspect(sheet_xml.contains("t=\"array\""), content="true")
  inspect(sheet_xml.contains("ref=\"A1:B2\""), content="true")
  inspect(count_occurrences(sheet_xml, "t=\"array\""), content="4")
  let calc_xml = match archive.get("xl/calcChain.xml") {
    Some(value) =>
      @encoding/utf8.decode(value) catch {
        _ => fail("calcChain.xml utf8 decode failed")
      }
    None => fail("missing calcChain.xml")
  }
  inspect(calc_xml.contains("<c r=\"A1\" i=\"1\"/>"), content="true")
  inspect(calc_xml.contains("r=\"B2\""), content="false")
  let parsed = @xlsx.read(bytes)
  debug_inspect(
    parsed.get_cell_formula("Sheet1", "A1"),
    content="Some(\"{1,2;3,4}\")",
  )
  debug_inspect(parsed.get_cell_formula("Sheet1", "B2"), content="None")
}

///|
test "formula opts shared writes typed formula" {
  let workbook = @xlsx.Workbook::new()
  let sheet = workbook.add_sheet("Sheet1")
  sheet.set_cell_formula_opts(
    "C1",
    "A1+B1",
    opts=@xlsx.FormulaOpts::shared("C1:C3"),
  )
  let bytes = @xlsx.write(workbook)
  let archive = @zip.read_all(bytes) catch {
    ZipError(_, message) => fail("zip read failed: \{message}")
  }
  let sheet_xml = match archive.get("xl/worksheets/sheet1.xml") {
    Some(value) =>
      @encoding/utf8.decode(value) catch {
        _ => fail("sheet1.xml utf8 decode failed")
      }
    None => fail("missing sheet1.xml")
  }
  inspect(sheet_xml.contains("t=\"shared\""), content="true")
  inspect(sheet_xml.contains("ref=\"C1:C3\""), content="true")
  inspect(sheet_xml.contains("si=\"0\""), content="true")
  inspect(count_occurrences(sheet_xml, "t=\"shared\""), content="3")
  let calc_xml = match archive.get("xl/calcChain.xml") {
    Some(value) =>
      @encoding/utf8.decode(value) catch {
        _ => fail("calcChain.xml utf8 decode failed")
      }
    None => fail("missing calcChain.xml")
  }
  inspect(calc_xml.contains("<c r=\"C1\" i=\"1\"/>"), content="true")
  inspect(calc_xml.contains("r=\"C2\""), content="false")
  let parsed = @xlsx.read(bytes)
  debug_inspect(
    parsed.get_cell_formula("Sheet1", "C1"),
    content="Some(\"A1+B1\")",
  )
  debug_inspect(parsed.get_cell_formula("Sheet1", "C2"), content="None")
  guard parsed.sheet("Sheet1") is Some(parsed_sheet) else {
    fail("missing parsed worksheet")
  }
  guard parsed_sheet.get_cell_formula_info_rc(1, 3) is Some(master) else {
    fail("missing shared-formula master metadata")
  }
  assert_eq(master.formula, "A1+B1")
  assert_true(master.formula_type is Some(Shared))
  assert_eq(master.range_ref, Some("C1:C3"))
  assert_eq(master.shared_index, Some(0))
  guard parsed_sheet.get_cell_formula_info_rc(2, 3) is Some(follower) else {
    fail("missing shared-formula follower metadata")
  }
  assert_eq(follower.formula, "")
  assert_true(follower.formula_type is Some(Shared))
  assert_eq(follower.range_ref, None)
  assert_eq(follower.shared_index, Some(0))
  guard parsed_sheet.shared_formula_masters().get(0) is Some(shared_master) else {
    fail("missing indexed shared-formula master")
  }
  assert_eq(shared_master.translate_to(1, 3), "A1+B1")
  assert_eq(shared_master.translate_to(2, 3), "A2+B2")
}

///|
test "formula opts dataTable behaves like normal formula" {
  let workbook = @xlsx.Workbook::new()
  let sheet = workbook.add_sheet("Sheet1")
  sheet.set_cell_formula_opts(
    "A1",
    "SUM(1,2)",
    opts=@xlsx.FormulaOpts::with_values(formula_type=DataTable),
  )
  let bytes = @xlsx.write(workbook)
  let archive = @zip.read_all(bytes) catch {
    ZipError(_, message) => fail("zip read failed: \{message}")
  }
  let sheet_xml = match archive.get("xl/worksheets/sheet1.xml") {
    Some(value) =>
      @encoding/utf8.decode(value) catch {
        _ => fail("sheet1.xml utf8 decode failed")
      }
    None => fail("missing sheet1.xml")
  }
  inspect(sheet_xml.contains("t=\"dataTable\""), content="false")
  let parsed = @xlsx.read(bytes)
  debug_inspect(
    parsed.get_cell_formula("Sheet1", "A1"),
    content="Some(\"SUM(1,2)\")",
  )
}

///|
test "formula opts: worksheet edge cases" {
  let workbook = @xlsx.Workbook::new()
  let sheet = workbook.add_sheet("Sheet1")

  // formula_type = None (default).
  sheet.set_cell_formula_opts("A1", "1+1")

  // formula_type = Normal.
  sheet.set_cell_formula_opts(
    "A2",
    "1+2",
    opts=@xlsx.FormulaOpts::with_values(formula_type=Normal),
  )

  // Array: missing range_ref.
  let missing_array_ref : Result[Unit, Error] = Ok(
    sheet.set_cell_formula_opts(
      "B1",
      "{1}",
      opts=@xlsx.FormulaOpts::with_values(formula_type=Array),
    ),
  ) catch {
    e => Err(e)
  }
  debug_inspect(
    missing_array_ref,
    content=(
      #|Err(InvalidSheetOperation(msg="array formula ref missing"))
    ),
  )

  // Array: master must be top-left.
  let bad_array_master : Result[Unit, Error] = Ok(
    sheet.set_cell_formula_opts(
      "A1",
      "{1,2}",
      opts=@xlsx.FormulaOpts::array("B1:C1"),
    ),
  ) catch {
    e => Err(e)
  }
  debug_inspect(
    bad_array_master,
    content=(
      #|Err(InvalidSheetOperation(msg="array formula master must be top-left of ref"))
    ),
  )

  // Array: update existing cells.
  sheet.set_cell("C1", "x")
  sheet.set_cell_formula_opts(
    "C1",
    "{1,2}",
    opts=@xlsx.FormulaOpts::array("C1:D1"),
  )
  debug_inspect(sheet.get_cell_formula("C1"), content="Some(\"{1,2}\")")

  // Shared: missing range_ref.
  let missing_shared_ref : Result[Unit, Error] = Ok(
    sheet.set_cell_formula_opts(
      "E1",
      "A1",
      opts=@xlsx.FormulaOpts::with_values(formula_type=Shared),
    ),
  ) catch {
    e => Err(e)
  }
  debug_inspect(
    missing_shared_ref,
    content=(
      #|Err(InvalidSheetOperation(msg="shared formula ref missing"))
    ),
  )

  // Shared: master must be top-left.
  let bad_shared_master : Result[Unit, Error] = Ok(
    sheet.set_cell_formula_opts(
      "F1",
      "A1+B1",
      opts=@xlsx.FormulaOpts::shared("F2:F3"),
    ),
  ) catch {
    e => Err(e)
  }
  debug_inspect(
    bad_shared_master,
    content=(
      #|Err(InvalidSheetOperation(msg="shared formula master must be top-left of ref"))
    ),
  )

  // Shared: update existing cells + max shared index scan.
  sheet.set_cell("G1", "x")
  sheet.set_cell_formula_opts(
    "G1",
    "A1+B1",
    opts=@xlsx.FormulaOpts::shared("G1:G2"),
  )
  sheet.set_cell_formula_opts(
    "H1",
    "A1+B1",
    opts=@xlsx.FormulaOpts::shared("H1:H2"),
  )
  debug_inspect(sheet.get_cell_formula("G2"), content="None")
  debug_inspect(sheet.get_cell_formula("H2"), content="None")
}
