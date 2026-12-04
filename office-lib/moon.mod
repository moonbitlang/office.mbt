name = "moonbitlang/office-lib"

version = "0.8.0"

readme = "README.mbt.md"

repository = "https://github.com/moonbitlang/office.mbt"

license = "Apache-2.0"

keywords = [ "office", "xlsx", "docx", "ooxml", "cli" ]

description = "Agent-oriented XLSX and DOCX tooling for MoonBit"

import {
  "moonbitlang/pptx@0.1.4",
  "moonbitlang/ooxml@0.1.4",
  "moonbitlang/mbtexcel@0.4.0",
  "moonbitlang/docx2html@0.8.0",
  "moonbitlang/async@0.22.9",
  "moonbitlang/x@0.5.10",
}

preferred_target = "native"

warnings = "+result_error_return+prefer_readonly_array+unnecessary_view_op+unnecessary_annotation+test_unqualified_package+implicit_impl_as_method"
