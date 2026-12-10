name = "moonbitlang/pagelayout"

version = "0.8.5"

readme = "README.mbt.md"

repository = "https://github.com/moonbitlang/office.mbt"

license = "Apache-2.0 AND MPL-2.0"

keywords = [ "layout", "pagination", "docx", "svg", "pdf", "typesetting" ]

description = "Paginated document layout engine: format-neutral page-model IR with SVG/PDF backends."

import {
  "moonbitlang/pptx@0.1.5",
  "moonbitlang/ooxml@0.1.5",
  "moonbitlang/x@0.5.10",
  "moonbitlang/docx2html@0.8.1",
  "moonbitlang/pdflite@0.4.5",
}

warnings = "+a-unused_optional_argument-unused_default_value-missing_invariant-missing_reasoning"
