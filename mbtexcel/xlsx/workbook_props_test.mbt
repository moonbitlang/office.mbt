///|
test "workbook and calc props roundtrip" {
  let workbook = @xlsx.Workbook::new()
  let wb_opts = @xlsx.WorkbookPropsOptions::with_values(
    date_1904=true,
    filter_privacy=true,
    code_name="CodeName",
  )
  workbook.set_workbook_props(Some(wb_opts))
  let calc_opts = @xlsx.CalcPropsOptions::with_values(
    calc_id=1,
    calc_mode="manual",
    full_calc_on_load=true,
    ref_mode="A1",
    iterate=true,
    iterate_count=2,
    iterate_delta=0.01,
    full_precision=true,
    calc_completed=true,
    calc_on_save=true,
    concurrent_calc=true,
    concurrent_manual_count=3,
    force_full_calc=true,
  )
  workbook.set_calc_props(Some(calc_opts))
  let bytes = @xlsx.write(workbook)
  let parsed = @xlsx.read(bytes)
  let parsed_wb = parsed.get_workbook_props()
  debug_inspect(parsed_wb.date_1904, content="Some(true)")
  debug_inspect(parsed_wb.filter_privacy, content="Some(true)")
  debug_inspect(parsed_wb.code_name, content="Some(\"CodeName\")")
  let parsed_calc = parsed.get_calc_props()
  debug_inspect(parsed_calc.calc_id, content="Some(1)")
  debug_inspect(parsed_calc.calc_mode, content="Some(\"manual\")")
  debug_inspect(parsed_calc.ref_mode, content="Some(\"A1\")")
  debug_inspect(parsed_calc.iterate, content="Some(true)")
  debug_inspect(parsed_calc.iterate_count, content="Some(2)")
  debug_inspect(parsed_calc.iterate_delta, content="Some(0.01)")
  debug_inspect(parsed_calc.force_full_calc, content="Some(true)")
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
  inspect(workbook_xml.contains("<workbookPr"), content="true")
  inspect(workbook_xml.contains("date1904=\"1\""), content="true")
  inspect(workbook_xml.contains("calcMode=\"manual\""), content="true")
}

///|
test "invalid calc props" {
  let workbook = @xlsx.Workbook::new()
  let bad = @xlsx.CalcPropsOptions::with_values(calc_mode="bad")
  let result = Ok(workbook.set_calc_props(Some(bad))) catch { e => Err(e) }
  debug_inspect(
    result,
    content="Err(InvalidWorkbookProperty(msg=\"invalid calc mode\"))",
  )
}

///|
test "calc props normalize auto + r1c1 variants" {
  let workbook = @xlsx.Workbook::new()
  let calc_opts = @xlsx.CalcPropsOptions::with_values(
    calc_mode="AUTO",
    ref_mode="r1c1",
  )
  workbook.set_calc_props(Some(calc_opts))
  let bytes = @xlsx.write(workbook)
  let parsed = @xlsx.read(bytes)
  let props = parsed.get_calc_props()
  debug_inspect(props.calc_mode, content="Some(\"auto\")")
  debug_inspect(props.ref_mode, content="Some(\"R1C1\")")
}

///|
test "calc props normalize autonotable variant" {
  let workbook = @xlsx.Workbook::new()
  let calc_opts = @xlsx.CalcPropsOptions::with_values(calc_mode="AUTONOTABLE")
  workbook.set_calc_props(Some(calc_opts))
  let bytes = @xlsx.write(workbook)
  let parsed = @xlsx.read(bytes)
  let props = parsed.get_calc_props()
  debug_inspect(props.calc_mode, content="Some(\"autoNoTable\")")
}
