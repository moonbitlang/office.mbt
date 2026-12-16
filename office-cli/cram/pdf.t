Existing-PDF operations share Office output and publication on native/Wasm.
The same acceptance driver is also run against the Wasm binary in CI.

  $ python3 "$TESTDIR/../tests/pdf_cli.py" office.exe
  office pdf: 111 CLI checks passed

Direct in-place PDF text inspection and surgical editing on a real CJK fixture:

  $ office.exe pdf text inspect "$TESTDIR/../../pdflite/markdown/fixtures/pandoc_cjk.pdf" --pages 1 --json | jq -c '[.data.result[] | {line_id,status,font:.font_profile.basefont,text}]'
  [{"line_id":"p1:s0:o13-13:l0","status":"Editable","font":"ArialUnicodeMS","text":"Pandoc CJK Fixture"},{"line_id":"p1:s0:o18-18:l1","status":"Editable","font":"ArialUnicodeMS","text":"中文测试。"},{"line_id":"p1:s0:o20-20:l2","status":"Editable","font":"ArialUnicodeMS","text":"日本語テスト。"},{"line_id":"p1:s0:o22-22:l3","status":"Editable","font":"ArialUnicodeMS","text":"한국어 테스트."},{"line_id":"p1:s0:o29-29:l4","status":"Editable","font":"ArialUnicodeMS","text":"1"}]

  $ office.exe pdf text edit "$TESTDIR/../../pdflite/markdown/fixtures/pandoc_cjk.pdf" cjk-reordered.pdf --page 1 --expect "中文测试。" --replace "测试中文。" --no-system-fonts --json | jq -c '{op:.data.operation,committed:.data.committed,reused:.data.result.edits[0].reused_original_glyphs,fallback:.data.result.edits[0].fallback_glyphs}'
  {"op":"text edit","committed":true,"reused":5,"fallback":0}

  $ office.exe pdf text inspect cjk-reordered.pdf --pages 1 --json | jq -c '[.data.result[].text]'
  ["Pandoc CJK Fixture","测试中文。","日本語テスト。","한국어 테스트.","1"]
