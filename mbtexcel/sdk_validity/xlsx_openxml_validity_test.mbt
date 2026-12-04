///|
#cfg(target="native")
async test "xlsx writer generates OpenXML-valid package" {
  let workbook = @mbtexcel.new_workbook()
  ignore(workbook.add_sheet("Sheet1"))
  workbook.set_cell("Sheet1", "A1", "Hello")
  workbook.set_cell_int("Sheet1", "B1", 123)
  workbook.set_cell_float("Sheet1", "C1", 3.14)
  workbook.set_cell_bool("Sheet1", "D1", true)
  workbook.set_cell_formula("Sheet1", "E1", "SUM(B1,1)", value="124")
  workbook.merge_cell("Sheet1", "A2", "B2")
  workbook.set_cell("Sheet1", "A2", "Merged")
  let style_id = workbook.add_style(@xlsx.Style::number_format("0.00"))
  workbook.set_cell_style("Sheet1", "C1", style_id)
  workbook.set_cell_hyperlink(
    "Sheet1",
    "A1",
    "https://example.com",
    External,
    display="Example",
  )
  let bytes = @mbtexcel.write(workbook)
  let out_dir = @async/fs.tmpdir(prefix="mbtexcel-xlsx_validate-")
  let path = "\{out_dir}/openxml_valid.xlsx"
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
