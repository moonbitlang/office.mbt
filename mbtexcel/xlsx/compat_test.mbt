///|
test "compat sheet aliases and row or col setters" {
  let workbook = @xlsx.Workbook::new()
  let sheet = workbook.new_sheet("Sheet1")
  workbook.set_sheet_row("Sheet1", "B2", ["x", "y"])
  workbook.set_sheet_col("Sheet1", "A1", ["1", "2"])
  debug_inspect(sheet.get_cell("B2"), content="Some(\"x\")")
  debug_inspect(sheet.get_cell("C2"), content="Some(\"y\")")
  debug_inspect(sheet.get_cell("A1"), content="Some(\"1\")")
  debug_inspect(sheet.get_cell("A2"), content="Some(\"2\")")
  inspect(workbook.get_sheet_index("Sheet1"), content="0")
  debug_inspect(workbook.get_sheet_name(0), content="Some(\"Sheet1\")")
  inspect(workbook.get_active_sheet_index(), content="0")
  inspect(workbook.get_sheet_visible("Sheet1"), content="true")
  workbook.set_defined_name(@xlsx.DefinedName::new("Total", "Sheet1!$A$1"))
  inspect(workbook.get_defined_name().length(), content="1")
}

///|
test "compat get_sheet_index missing returns -1" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  inspect(workbook.get_sheet_index("SheetN"), content="-1")
  let invalid : Result[Int32, Error] = Ok(workbook.get_sheet_index("Sheet:1")) catch {
    e => Err(e)
  }
  inspect(invalid is Err(@xlsx.XlsxError::InvalidSheetName(_)), content="true")
}

///|
test "compat auto filter and background bytes" {
  let workbook = @xlsx.Workbook::new()
  let sheet = workbook.add_sheet("Sheet1")
  workbook.auto_filter("Sheet1", "A1:B2", [])
  inspect(sheet.auto_filter() is Some(_), content="true")
  let data = Bytes::from_array([0x89, 0x50, 0x4e, 0x47])
  workbook.set_sheet_background_from_bytes("Sheet1", ".png", data)
  let background = match sheet.sheet_background() {
    Some(value) => value
    None => fail("missing background")
  }
  inspect(background.extension, content="png")
}

///|
test "compat get_sheet_visible/get_sheet_name missing behave like excelize" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  inspect(workbook.get_sheet_visible("SheetN"), content="false")
  debug_inspect(workbook.get_sheet_name(99), content="Some(\"\")")
}

///|
test "search sheet exact and regex" {
  let workbook = @xlsx.Workbook::new()
  let sheet = workbook.add_sheet("Sheet1")
  sheet.set_cell("A1", "100")
  sheet.set_cell("B2", "abc")
  sheet.set_cell("C3", "500")
  debug_inspect(workbook.search_sheet("Sheet1", "100"), content="[\"A1\"]")
  debug_inspect(
    workbook.search_sheet("Sheet1", "[0-9]", reg=true),
    content="[\"A1\", \"C3\"]",
  )
}

///|
test "update linked value clears formula cache" {
  let workbook = @xlsx.Workbook::new()
  let sheet = workbook.add_sheet("Sheet1")
  workbook.set_cell_formula("Sheet1", "A1", "SUM(1,2)", value="3")
  workbook.set_cell("Sheet1", "B1", "keep")
  workbook.set_calc_props(
    Some(@xlsx.CalcPropsOptions::with_values(calc_mode="manual")),
  )
  guard sheet.get_cell_formula_info_rc(1, 1) is Some(before) else {
    fail("expected formula metadata before cache invalidation")
  }
  assert_true(before.cached_value_present)
  workbook.update_linked_value()
  debug_inspect(sheet.get_cell("A1"), content="Some(\"\")")
  debug_inspect(sheet.get_cell("B1"), content="Some(\"keep\")")
  guard sheet.get_cell_formula_info_rc(1, 1) is Some(after) else {
    fail("expected formula metadata after cache invalidation")
  }
  assert_false(after.cached_value_present)
  let archive = @zip.read_all(@xlsx.write(workbook))
  guard archive.get("xl/worksheets/sheet1.xml") is Some(sheet_bytes) else {
    fail("expected formula worksheet")
  }
  let sheet_xml = @encoding/utf8.decode(sheet_bytes)
  assert_false(sheet_xml.contains("<f>SUM(1,2)</f><v"))
  let props = workbook.get_calc_props()
  debug_inspect(props.calc_mode, content="None")
}

///|
test "update linked value removes an explicit empty formula cache" {
  let source = @xlsx.Workbook::new()
  ignore(source.add_sheet("Sheet1"))
  source.set_cell_formula("Sheet1", "A1", "SUM(1,2)")
  let archive = @zip.read_all(@xlsx.write(source))
  guard archive.get("xl/worksheets/sheet1.xml") is Some(sheet_bytes) else {
    fail("expected source formula worksheet")
  }
  let sheet_xml = @encoding/utf8.decode(sheet_bytes)
  assert_true(
    archive.replace(
      "xl/worksheets/sheet1.xml",
      @encoding/utf8.encode(
        sheet_xml.replace(
          old="<f>SUM(1,2)</f></c>",
          new="<f>SUM(1,2)</f><v/></c>",
        ),
      ),
    ),
  )
  let workbook = @xlsx.read(@zip.write(archive, preserve=true))
  guard workbook.sheet("Sheet1") is Some(sheet) &&
    sheet.get_cell_formula_info_rc(1, 1) is Some(before) else {
    fail("expected explicit empty formula cache")
  }
  assert_true(before.cached_value_present)
  workbook.update_linked_value()
  guard sheet.get_cell_formula_info_rc(1, 1) is Some(after) else {
    fail("expected formula metadata after cache invalidation")
  }
  assert_false(after.cached_value_present)
  let output = @zip.read_all(@xlsx.write(workbook))
  guard output.get("xl/worksheets/sheet1.xml") is Some(output_bytes) else {
    fail("expected output formula worksheet")
  }
  let output_xml = @encoding/utf8.decode(output_bytes)
  assert_false(output_xml.contains("<v"))
}
