///|
#cfg(target="native")
async test "complex demos generate OpenXML-valid packages" {
  let out_dir = @async/fs.tmpdir(prefix="mbtexcel-xlsx_validate_demos-")

  let combo_path = "\{out_dir}/combo_chart.xlsx"
  @async/fs.write_binary(
    combo_path,
    @demos.demo_combo_chart_bytes(),
    create_mode=CreateOrTruncate,
    permission=0o644,
  ) catch {
    err => fail("write combo_chart.xlsx failed: \{err}")
  }
  let combo = @process.run(
    "bash",
    ["-lc", "../scripts/validate_xlsx.sh \"\{combo_path}\""],
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  if combo.exit_code != 0 {
    let out = combo.stdout_text() catch { _ => "<non-utf8 stdout>" }
    let err = combo.stderr_text() catch { _ => "<non-utf8 stderr>" }
    fail(
      "OpenXML validation failed (exit=\{combo.exit_code}) for \{combo_path}\nstdout:\n\{out}\nstderr:\n\{err}",
    )
  }
  @async/fs.remove(combo_path) catch {
    _ => ()
  }

  let controls_path = "\{out_dir}/interactive_controls.xlsx"
  @async/fs.write_binary(
    controls_path,
    @demos.demo_interactive_controls_bytes(),
    create_mode=CreateOrTruncate,
    permission=0o644,
  ) catch {
    err => fail("write interactive_controls.xlsx failed: \{err}")
  }
  let controls = @process.run(
    "bash",
    ["-lc", "../scripts/validate_xlsx.sh \"\{controls_path}\""],
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  if controls.exit_code != 0 {
    let out = controls.stdout_text() catch { _ => "<non-utf8 stdout>" }
    let err = controls.stderr_text() catch { _ => "<non-utf8 stderr>" }
    fail(
      "OpenXML validation failed (exit=\{controls.exit_code}) for \{controls_path}\nstdout:\n\{out}\nstderr:\n\{err}",
    )
  }
  @async/fs.remove(controls_path) catch {
    _ => ()
  }

  let pivot_path = "\{out_dir}/pivot_slicer.xlsx"
  @async/fs.write_binary(
    pivot_path,
    @demos.demo_pivot_slicer_bytes(),
    create_mode=CreateOrTruncate,
    permission=0o644,
  ) catch {
    err => fail("write pivot_slicer.xlsx failed: \{err}")
  }
  let pivot = @process.run(
    "bash",
    ["-lc", "../scripts/validate_xlsx.sh \"\{pivot_path}\""],
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  if pivot.exit_code != 0 {
    let out = pivot.stdout_text() catch { _ => "<non-utf8 stdout>" }
    let err = pivot.stderr_text() catch { _ => "<non-utf8 stderr>" }
    fail(
      "OpenXML validation failed (exit=\{pivot.exit_code}) for \{pivot_path}\nstdout:\n\{out}\nstderr:\n\{err}",
    )
  }
  @async/fs.remove(pivot_path) catch {
    _ => ()
  }

  let stream_path = "\{out_dir}/stream_big_3000.xlsx"
  @async/fs.write_binary(
    stream_path,
    @demos.demo_stream_big_bytes(rows=3000),
    create_mode=CreateOrTruncate,
    permission=0o644,
  ) catch {
    err => fail("write stream_big_3000.xlsx failed: \{err}")
  }
  let stream = @process.run(
    "bash",
    ["-lc", "../scripts/validate_xlsx.sh \"\{stream_path}\""],
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  if stream.exit_code != 0 {
    let out = stream.stdout_text() catch { _ => "<non-utf8 stdout>" }
    let err = stream.stderr_text() catch { _ => "<non-utf8 stderr>" }
    fail(
      "OpenXML validation failed (exit=\{stream.exit_code}) for \{stream_path}\nstdout:\n\{out}\nstderr:\n\{err}",
    )
  }
  @async/fs.remove(stream_path) catch {
    _ => ()
  }
  @async/fs.remove(out_dir, recursive=true)
}
