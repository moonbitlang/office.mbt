///|
let sdk_word_namespace = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"

///|
let sdk_sheet_namespace = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"

///|
fn sdk_raw_transaction_mutation(
  mutation : @raw.RawMutation,
  original : Bytes,
) -> @transaction.TransactionMutation raise @transaction.TransactionError {
  let declared_parts = [mutation.part_name()]
  if mutation.reuses_original() {
    @transaction.transaction_reuse_original_with_manifest(declared_parts)
  } else {
    @transaction.transaction_mutation_with_manifest(
      mutation.result_bytes(original),
      declared_parts,
    )
  }
}

///|
async fn sdk_write_raw(path : String, bytes : Bytes) -> Unit {
  @afs.write_binary(path, bytes, create_mode=CreateNew, permission=0o600)
}

///|
async fn validate_raw_with_sdk(script : String, path : String) -> Unit {
  let command = "../scripts/\{script} \"\{path}\""
  let result = @process.run(
    "bash",
    ["-lc", command],
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  if result.exit_code != 0 {
    let out = result.stdout_text() catch { _ => "<non-UTF-8 stdout>" }
    let err = result.stderr_text() catch { _ => "<non-UTF-8 stderr>" }
    fail(
      "OpenXML SDK validation failed (exit=\{result.exit_code}) for \{path}\nstdout:\n\{out}\nstderr:\n\{err}",
    )
  }
}

///|
async test "raw transaction outputs pass Microsoft OpenXML validation" {
  @async.with_task_group() <| group => {
    let directory = @afs.tmpdir(prefix="office-raw-sdk-")
    group.add_defer() <| () => {
      @async.protect_from_cancel(() => @afs.remove(directory, recursive=true))
    }

    let docx_input = "\{directory}/input.docx"
    let docx_output = "\{directory}/output.docx"
    sdk_write_raw(docx_input, @word.new_blank_docx())
    let docx_request = @raw.raw_edit_request(
      "/document",
      "/w:document/w:body",
      Prepend,
      xml="<w:p xmlns:w=\"\{sdk_word_namespace}\"><w:r><w:t>raw sdk docx</w:t></w:r></w:p>",
    )
    let identifier = @transaction.transaction_identifier("raw-sdk-bounded", (
      path,
      _bytes,
      archive,
    ) => @raw.raw_identify_archive(path, archive))
    let docx_report = @transaction.transact(
      @transaction.transaction_options(docx_input, output_path=docx_output),
      (_format, original, archive, budget) => {
        let mutation = @raw.raw_edit_archive(
          Docx,
          archive,
          docx_request,
          max_package_bytes=budget.max_candidate_package_bytes(),
        )
        sdk_raw_transaction_mutation(mutation, original)
      },
      identifier~,
    )
    assert_true(docx_report.committed)
    assert_true(
      @raw.raw_read(docx_output, @afs.read_binary(docx_output), "/document")
      .xml_text()
      .contains("raw sdk docx"),
    )
    validate_raw_with_sdk("validate_docx.sh", docx_output)

    let xlsx_input = "\{directory}/input.xlsx"
    let xlsx_output = "\{directory}/output.xlsx"
    sdk_write_raw(xlsx_input, @excel.write(@excel.new_file()))
    let xlsx_request = @raw.raw_edit_request(
      "/sheet[1]",
      "/x:worksheet/x:sheetData",
      Append,
      xml="<row xmlns=\"\{sdk_sheet_namespace}\" r=\"1\"><c r=\"A1\" t=\"inlineStr\"><is><t>raw sdk xlsx</t></is></c></row>",
    )
    let xlsx_report = @transaction.transact(
      @transaction.transaction_options(xlsx_input, output_path=xlsx_output),
      (_format, original, archive, budget) => {
        let mutation = @raw.raw_edit_archive(
          Xlsx,
          archive,
          xlsx_request,
          max_package_bytes=budget.max_candidate_package_bytes(),
        )
        sdk_raw_transaction_mutation(mutation, original)
      },
      identifier~,
    )
    assert_true(xlsx_report.committed)
    assert_true(
      @raw.raw_read(xlsx_output, @afs.read_binary(xlsx_output), "/sheet[1]")
      .xml_text()
      .contains("raw sdk xlsx"),
    )
    validate_raw_with_sdk("validate_xlsx.sh", xlsx_output)
  }
}
