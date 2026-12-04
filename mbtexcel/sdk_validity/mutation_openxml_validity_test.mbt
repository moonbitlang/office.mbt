///|
#cfg(target="native")
async test "mbtexcel mutation-heavy workbook remains OpenXML-valid" {
  let workbook = @mbtexcel.new_workbook()
  ignore(workbook.add_sheet("Sheet1"))
  ignore(workbook.add_sheet("Data"))

  workbook.set_cell("Sheet1", "A1", "Name")
  workbook.set_cell("Sheet1", "B1", "Qty")
  workbook.set_cell("Sheet1", "C1", "Link")
  workbook.set_cell("Sheet1", "A2", "alpha")
  workbook.set_cell_int("Sheet1", "B2", 11)
  workbook.set_cell("Sheet1", "C2", "alpha link")
  workbook.set_cell("Sheet1", "A3", "beta")
  workbook.set_cell_int("Sheet1", "B3", 22)
  workbook.set_cell("Sheet1", "C3", "beta link")
  workbook.set_cell("Sheet1", "A4", "gamma")
  workbook.set_cell_int("Sheet1", "B4", 33)
  workbook.set_cell("Sheet1", "C4", "gamma link")
  ignore(
    workbook.add_table_with_columns("Sheet1", "A1:C4", "TableMut", [
      "Name", "Qty", "Link",
    ]),
  )
  workbook.set_cell_hyperlink(
    "Sheet1",
    "C2",
    "https://example.com/a",
    External,
    display="alpha",
  )
  workbook.set_cell_hyperlink(
    "Sheet1",
    "C3",
    "https://example.com/b",
    External,
    display="beta",
  )
  workbook.merge_cell("Sheet1", "A5", "B5")
  workbook.set_cell("Sheet1", "A5", "merged-total")
  let cf = @xlsx.ConditionalFormatOptions::new("cell")
  cf.criteria = ">"
  cf.value = "20"
  workbook.set_conditional_format("Sheet1", "B2:B4", [cf])

  workbook.insert_rows("Sheet1", 2, 2)
  workbook.insert_cols("Sheet1", 2, 1)
  workbook.remove_rows("Sheet1", 4, 1)
  workbook.remove_cols("Sheet1", 3, 1)
  workbook.duplicate_row_to("Sheet1", 3, 8)

  workbook.set_cell("Data", "A1", "ref")
  workbook.set_defined_name(@xlsx.DefinedName::new("MutRef", "Data!$A$1"))

  let bytes = @mbtexcel.write(workbook)
  let parsed = @mbtexcel.read(bytes)
  debug_inspect(parsed.get_cell("Data", "A1"), content="Some(\"ref\")")

  let out_dir = @async/fs.tmpdir(prefix="mbtexcel-xlsx_validate_mutations-")
  let path = "\{out_dir}/mutations_openxml_valid.xlsx"
  @async/fs.write_binary(
    path,
    bytes,
    create_mode=CreateOrTruncate,
    permission=0o644,
  ) catch {
    err => fail("write xlsx failed: \{err}")
  }
  let result = @process.run(
    "bash",
    ["-lc", "../scripts/validate_xlsx.sh \"\{path}\""],
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  if result.exit_code != 0 {
    let out = result.stdout_text() catch { _ => "<non-utf8 stdout>" }
    let err = result.stderr_text() catch { _ => "<non-utf8 stderr>" }
    fail(
      "OpenXML validation failed (exit=\{result.exit_code}) for \{path}\nstdout:\n\{out}\nstderr:\n\{err}",
    )
  }
  @async/fs.remove(path) catch {
    _ => ()
  }
  @async/fs.remove(out_dir, recursive=true)
}
