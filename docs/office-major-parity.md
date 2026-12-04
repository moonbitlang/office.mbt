# Office major-parity ledger

Tracking epic: [#139](https://github.com/moonbitlang/office.mbt/issues/139).
Last updated: 2026-07-26 (Asia/Shanghai).

Comparison baseline: `.repos/OfficeCLI` at commit
`b8669389dbe1f8a5fd0927a51b5ccf91b1dfe3e6`. Re-audit and update this pin
before changing the parity denominator or declaring the ledger complete.

## Goal

Provide one agent-oriented `office` command that can discover, create,
inspect, query, mutate, validate, preview, dump/replay, and template-merge
common XLSX and DOCX content.

Quality, preservation, and review evidence take precedence over delivery
speed. Each implementation issue maps to a scoped PR with logical buildable
commits, native, Wasm, and JS gates, OpenXML validation, and a fresh ephemeral
Codex review that never runs below `xhigh`, normally uses `max`, and uses
`ultra` for final, security-sensitive, or uncertain reviews. After the initial
acceptance baseline, the same rules govern the incremental plan for closing the
remaining agent-relevant OfficeCLI gaps without copying its generic DOM
surface.

## Initial baseline delivery order

1. Shared module, protocol, help, validation, transactions, and raw fallback.
2. Preservation-safe editing of existing DOCX documents.
3. Agent-facing exposure of the existing XLSX engine.
4. Deterministic static HTML/SVG previews and issue reporting.
5. Replayable dump and XLSX/DOCX template merge.

## Current work

| Milestone | Issue | Status |
| --- | --- | --- |
| A1: umbrella module, CLI skeleton, format detection | [#140](https://github.com/moonbitlang/office.mbt/issues/140) | Complete |
| A2: versioned agent protocol and schema-driven help | [#142](https://github.com/moonbitlang/office.mbt/issues/142) | Complete |
| A3: bounded cross-format selectors and canonical paths | [#143](https://github.com/moonbitlang/office.mbt/issues/143) | Complete |
| A4: atomic validated document transactions | [#144](https://github.com/moonbitlang/office.mbt/issues/144) | Complete |
| A5: validated raw OOXML fallback | [#145](https://github.com/moonbitlang/office.mbt/issues/145) | Complete |
| D1: preservation-safe DOCX edit sessions | [#146](https://github.com/moonbitlang/office.mbt/issues/146) | Complete |
| D2: bounded DOCX outline, get, text, and query | [#147](https://github.com/moonbitlang/office.mbt/issues/147) | Complete |
| X1: provenance-checked bounded XLSX archive reads | [#160](https://github.com/moonbitlang/office.mbt/issues/160) | Complete |
| Coordinate validation hardening | [#138](https://github.com/moonbitlang/office.mbt/issues/138) | Complete |
| X2: unified bounded XLSX outline, get, text, and query | [#161](https://github.com/moonbitlang/office.mbt/issues/161) | Complete |
| X3: transactional XLSX create and batch | [#162](https://github.com/moonbitlang/office.mbt/issues/162) | Complete |
| D3: fresh DOCX create and batch | [#163](https://github.com/moonbitlang/office.mbt/issues/163) | Complete via #217 |
| D4: preservation-safe DOCX annotation mutations | [#164](https://github.com/moonbitlang/office.mbt/issues/164) | Complete via #216 |
| V1: cross-format validate and issues | [#165](https://github.com/moonbitlang/office.mbt/issues/165) | Complete |
| P1: deterministic static HTML/SVG preview | [#166](https://github.com/moonbitlang/office.mbt/issues/166) | Complete |
| R1: replayable semantic XLSX/DOCX dump | [#167](https://github.com/moonbitlang/office.mbt/issues/167) | Complete via #192, #193, #195, and #197-#204; #194 and #196 were superseded |
| T1: scalar XLSX/DOCX template merge | [#168](https://github.com/moonbitlang/office.mbt/issues/168) | Complete via #205, #206, and #208 |
| T1-R: bounded XLSX/DOCX row repetition | [#207](https://github.com/moonbitlang/office.mbt/issues/207) | Complete via #210-#214 |
| F1b: installed-command baseline acceptance | [#169](https://github.com/moonbitlang/office.mbt/issues/169) | Open and unblocked; task matrix landed via [#218](https://github.com/moonbitlang/office.mbt/pull/218) and installed contracts via [#228](https://github.com/moonbitlang/office.mbt/pull/228); the constrained protocol-driven probe does not close #139 |
| F1a: unified agent entrypoint | [#220](https://github.com/moonbitlang/office.mbt/issues/220) | Complete via [#225](https://github.com/moonbitlang/office.mbt/pull/225) |
| F1 help input contracts | [#223](https://github.com/moonbitlang/office.mbt/issues/223) | Complete via [#228](https://github.com/moonbitlang/office.mbt/pull/228) |
| N0a: exact DOCX lexical token map | [#219](https://github.com/moonbitlang/office.mbt/issues/219) | Complete via [#224](https://github.com/moonbitlang/office.mbt/pull/224); first foundation only |
| N0b1: bounded DOCX source-tree identity | [#231](https://github.com/moonbitlang/office.mbt/issues/231) | Complete via [#235](https://github.com/moonbitlang/office.mbt/pull/235); physical identity foundation only |
| N0b2: DOCX reader-order projection | [#232](https://github.com/moonbitlang/office.mbt/issues/232) | Complete via [#247](https://github.com/moonbitlang/office.mbt/pull/247); provisional reader-order foundation only |
| N0b3: story-wide complex-field classification | [#233](https://github.com/moonbitlang/office.mbt/issues/233) | Complete via [#251](https://github.com/moonbitlang/office.mbt/pull/251); classification foundation only |
| X4a1: version-aware XLSX mutation registry | [#226](https://github.com/moonbitlang/office.mbt/issues/226) | Complete via [#242](https://github.com/moonbitlang/office.mbt/pull/242) |
| X4b1: bounded XLSX hyperlink engine | [#252](https://github.com/moonbitlang/office.mbt/issues/252) | Complete via [#253](https://github.com/moonbitlang/office.mbt/pull/253); facade exposure remains X4b2 |
| X4d1a: no-loss XLSX comment validation | [#254](https://github.com/moonbitlang/office.mbt/issues/254) | Complete via [#258](https://github.com/moonbitlang/office.mbt/pull/258) |
| X4d1b: retained note-VML reconciliation | [#255](https://github.com/moonbitlang/office.mbt/issues/255) | Complete via [#259](https://github.com/moonbitlang/office.mbt/pull/259); X4d1c/X4d1d remain [#256](https://github.com/moonbitlang/office.mbt/issues/256)/[#257](https://github.com/moonbitlang/office.mbt/issues/257) |
| S1: scheduler-cooperative Office parsing | [#174](https://github.com/moonbitlang/office.mbt/issues/174) | Open; independent of F1 |

## Dependency-ordered incremental PR ledger

This ledger is the proposed non-PPT gap-closing sequence after the initial
acceptance baseline. Each row is one PR-sized acceptance boundary, not permission
to combine adjacent rows. File or reuse one issue per row before implementation.
Rows at the same dependency level may proceed in separate worktrees, but no PR
may stack on an unmerged sibling. Split earlier than the repository's roughly
1,000 hand-written-line or 15-production-file review trigger.

At this pinned baseline the reproducible full-delivery denominator contains 384
unique acceptance rows: 371 parity/QA/export rows and 13 explicitly labeled
beyond-parity/delivery rows. The incremental ledger below contains 366 of those
rows (353 parity/QA/export plus 13 beyond-parity/delivery); the other 18 are the
landed initial-foundation milestones in Current work that are not repeated
below. Table headers and Current work rows already represented below are not
double-counted. S1 remains an independent status item rather than a parity row.

### Baseline acceptance

| Slice | Acceptance boundary | Depends on |
| --- | --- | --- |
| F1 matrix | [PR #218](https://github.com/moonbitlang/office.mbt/pull/218) supplies checked-in native/Wasm task acceptance without claiming the constrained installed-command result. | Landed on `main` |
| F1a: unified agent entrypoint | [#220](https://github.com/moonbitlang/office.mbt/issues/220) makes the repository skill lead with `office help all --json`; [PR #225](https://github.com/moonbitlang/office.mbt/pull/225) is landed. | F1 matrix |
| F1 help input contracts | [#223](https://github.com/moonbitlang/office.mbt/issues/223) exposes the exact consumed JSON schemas and bounded examples through installed `office help`; [PR #228](https://github.com/moonbitlang/office.mbt/pull/228) is landed. | A2; landed on `main` |
| F1b: installed-command baseline ([#169](https://github.com/moonbitlang/office.mbt/issues/169)) | A brand-new agent completes the documented workflows from installed help under the checked-in coverage/evidence protocol. The prompt prescribes the matrix and evidence grammar but provides no repository-only schema docs or JSON examples. Exact-head gates and an `ultra` review pass. Record the initial baseline result without closing #139 or claiming completion of the major ledger. | F1a, #223 |

### Existing-DOCX targeted editing

The contracts and adversarial matrices for N0-N4, including the N3c-N3e
move/copy/swap integrity rules, are reviewed in
[docx-agent-roadmap.md](docx-agent-roadmap.md#phase-3--targeted-edits-of-existing-documents-reviewed-plan).
N0 is deliberately split into seven review-sized private foundations: N0a,
four N0b projection slices, and two N0c surgery slices. Merged
[PR #224](https://github.com/moonbitlang/office.mbt/pull/224) covers N0a;
[PR #235](https://github.com/moonbitlang/office.mbt/pull/235),
[PR #247](https://github.com/moonbitlang/office.mbt/pull/247), and
[PR #251](https://github.com/moonbitlang/office.mbt/pull/251) cover N0b1-N0b3.
These foundations do not satisfy the whole gate. Issue
[#221](https://github.com/moonbitlang/office.mbt/issues/221) is now the N0b
umbrella rather than a single oversized implementation PR.

| Slice | Acceptance boundary | Depends on |
| --- | --- | --- |
| N0a: lexical map ([#219](https://github.com/moonbitlang/office.mbt/issues/219)) | Map supported `w:t` lexical content to exact UTF-8 source and UTF-16 text boundaries under cumulative budgets; [PR #224](https://github.com/moonbitlang/office.mbt/pull/224) is landed. | D4 |
| N0b1: source-tree identity ([#231](https://github.com/moonbitlang/office.mbt/issues/231)) | Retain a bounded namespace-resolved source tree with identity-bearing physical paragraph/run nodes and canonical physical ancestry, without changing non-retaining scanner behavior; [PR #235](https://github.com/moonbitlang/office.mbt/pull/235) is landed. | N0a; landed on `main` |
| N0b2: reader-order mapping ([#232](https://github.com/moonbitlang/office.mbt/issues/232)) | Mirror BodyReader normal-flow/text-box order and deleted-paragraph joins as provisional ordered contributors mapped to N0b1 identities; do not assign final logical paths or UTF-16 intervals before later reader transforms. [PR #247](https://github.com/moonbitlang/office.mbt/pull/247) is landed. | N0b1; landed on `main` |
| N0b3: field classification ([#233](https://github.com/moonbitlang/office.mbt/issues/233)) | Advance nested complex-field state at carrier boundaries across each story under explicit depth/work limits, with deterministic restriction/refusal provenance. [PR #251](https://github.com/moonbitlang/office.mbt/pull/251) is landed. | N0b2; landed on `main` |
| N0b4: reader transforms and oracle ([#234](https://github.com/moonbitlang/office.mbt/issues/234)) | Match first-direct SDT/checkbox and Markup Compatibility transforms, then assign final logical paragraph/run paths and UTF-16 intervals, complete suppression/barrier classification, and pass the full hostile reader oracle. | N0b3 |
| N0c1: private whole-run surgery ([#222](https://github.com/moonbitlang/office.mbt/issues/222)) | Replace one indexed run's complete projecting content through source-pinned splice/synthesis, including atom-only and atomless-run `w:t` synthesis, `xml:space`, preservation, and fail-closed refusal without a public mutation API. | N0b1-N0b4 |
| N0c2: private partial-boundary surgery ([#236](https://github.com/moonbitlang/office.mbt/issues/236)) | Prove partial intra-run and cross-run surgery for every permitted token-boundary pair plus multiple non-overlapping edits, with exact projection, byte-union, and refusal witnesses. | N0c1 |
| N1a: transaction SDK | Add transaction-backed, globally preflighted run-scoped `set-text` while preserving every byte outside the declared footprint. | N0c1 |
| N1b: unified CLI | Expose N1a as the bounded `office edit set-text` command with deterministic receipts and native/Wasm acceptance. | N1a |
| N2a: read-only `find` | Emit bounded, path-addressed actionable and restricted hits with stable ordinals, directly from the locator/classification foundation. | N0b4 |
| N2b: guarded `replace` | Support `--nth`, `--expect`, `--allow-zero`, and identical-pipeline `--dry-run`; prove the foreign-document typo-fix footprint through N0c2's partial and cross-run primitive. | N0c2, N1a, N2a |
| N3a: insert paragraph | Insert one resource-free paragraph before/after a body paragraph using the dedicated strict payload. | N1b |
| N3b: delete paragraph | Delete one body paragraph only after section, field, range-marker, revision, reference, and comment-anchor checks pass. | N1b |
| N3c: move paragraph | Move one addressed direct body paragraph before/after another source-pinned body block, with overlap, section-boundary, revision, range-marker, reference, and comment-anchor checks plus an exact footprint receipt. | N3a, N3b |
| N3d: copy paragraph | Clone one addressed direct body paragraph to a source-pinned body-block destination; admit only dependency-closed content whose styles/numbering/relationships already resolve in the target package, mint collision-free local identities, and otherwise refuse without mutation. | N3a, N0c2 |
| N3e: swap paragraphs | Swap two addressed direct body paragraphs under the N3b integrity gates without normalizing either paragraph or changing intervening bytes. | N3b, N3c |
| N4: edit-loop capstone | Fresh agent performs find → dry-run → replace with `--expect` → verify, plus set/insert/delete/move/copy/swap Wasm smoke and per-verb preservation proofs. | N2b, N3a, N3b, N3c, N3d, N3e |

### Existing-DOCX table editing

OfficeCLI treats table structure as an ordinary editing workflow. These slices
close that gap through the same source-pinned transaction boundary instead of
round-tripping an existing document through the fresh-authoring model.

| Slice | Acceptance boundary | Depends on |
| --- | --- | --- |
| N5a: addressed cell editing | Read and replace bounded existing-cell content by a canonical snapshot-relative table/row/cell path pinned to the source hash/version and guarded by expected cell text or an equivalent structural precondition; preserve unrelated paragraphs, cell properties, merges, and package bytes. | N0c2, N1a |
| N5b1: row insertion | Insert one addressed row from an explicit payload with fail-closed checks for vertical merges, grid spans, revisions, range markers, and references. | N5a |
| N5b2: row deletion | Delete one addressed row with explicit vertical-merge, grid-span, revision, range-marker, reference, and last-row rules. | N5a |
| N5b3: row move | Move one addressed row within a table, or between tables only when grid/property compatibility is proven, with merge/revision/marker/reference guards and exact source/destination receipts. | N5b1, N5b2 |
| N5b4: row copy | Clone one addressed row with collision-safe identities and dependency-closed content; admit cross-table copies only after grid/property compatibility is proven and refuse unresolved styles, numbering, relationships, or merges. | N5b1, N5a |
| N5b5: row swap | Swap two addressed rows in the same table under complete vertical-merge, grid-span, revision, marker, and reference checks without rewriting intervening rows. | N5b2, N5b3 |
| N5c1: column insertion | Insert one addressed column while updating `tblGrid`, cell spans, widths, and every affected row atomically; refuse ambiguous or unsupported merge geometry. | N5a |
| N5c2: column deletion | Delete one addressed column with complete `tblGrid`/cell-span cleanup and fail-closed rules for merges, revisions, markers, and references. | N5a |
| N5c3: column move | Move one virtual column within the same table by relocating its grid definition and per-row cells in lockstep; refuse every ambiguous grid-span/vertical-merge geometry and prove unrelated-cell preservation. | N5c1, N5c2 |
| N5c4: column copy | Clone one virtual column within the same table with collision-safe cell identities, exact grid-width semantics, and dependency-closed content; reject ambiguous spans/merges rather than targeting cell ordinals as grid slots. | N5c1, N5a |
| N5c5: column swap | Swap two virtual columns within the same table by moving grid definitions and per-row cells atomically, with span/merge refusal and exact source/destination receipts. | N5c2, N5c3 |
| N5d1: table/row/cell property inventory | Inventory the pinned common OfficeCLI table, row, and cell properties plus unknown residuals by stable N5a identity: table style binding, layout/direction/alignment/width/column widths/indent/cell spacing/default padding/borders/caption/description/row and column band sizes/tblLook; row height/header/split/alignment, gridBefore/gridAfter with wBefore/wAfter, and conditional-style state; and cell width/shading/all borders including diagonals/padding/vertical alignment/text direction/no-wrap/run-level and cell-level fit-text/hide-mark/grid span/legacy horizontal and vertical merge. Define explicit/inherited/cleared readback without mutating the package. | N5a |
| N5d2a: table geometry/property mutation | Preservation-safely update or clear bounded table layout, direction, alignment, width, authoritative `colWidths`, indent, and cell-spacing properties; retain unknown properties and refuse conflicting merge/layout geometry. | A4, D1, N0c2, N5d1 |
| N5d2b: table appearance/metadata mutation | Preservation-safely update or clear bounded default cell padding, borders, caption, and description without rewriting cell content or unknown table properties. | A4, D1, N0c2, N5d1 |
| N5d2c: table style/conditional mutation | Preservation-safely bind or clear one proven table style and update row/column band sizes plus `tblLook` conditional flags with style-kind/dependency validation, explicit inherited readback, and no rewrite of unrelated style or table state. | A4, D1, N0c2, N5d1, WST1 |
| N5d3a: row base-property mutation | Preservation-safely update or clear bounded row height, header-repeat, split, and alignment properties; retain unknown row properties and refuse revision/merge conflicts. | A4, D1, N0c2, N5d1 |
| N5d3b: row grid/conditional-property mutation | Preservation-safely update or clear gridBefore/gridAfter with their paired wBefore/wAfter preferred widths and bounded conditional-style state, with exact virtual-grid validation and no implicit cell insertion or deletion. | A4, D1, N0c2, N5d1, N5d3a |
| N5d4a: cell geometry/appearance mutation | Preservation-safely update or clear bounded cell width, shading, all side and diagonal borders, vertical alignment, and text-direction properties; retain unknown cell properties and refuse conflicting span/merge geometry. | A4, D1, N0c2, N5d1 |
| N5d4b: cell padding/flow mutation | Preservation-safely update or clear per-side cell padding, no-wrap, run-level fit-text, cell-level `tcFitText`, and `hideMark` state with typed inherited/explicit readback and no unrelated table-property normalization. | A4, D1, N0c2, N5d1, N5d4a |
| N5d4c: cell span/merge lifecycle | Read, set, or clear grid spans plus legacy horizontal/vertical merge restart/continue state through a virtual-grid model with complete rectangularity, continuation, revision, and row/column-structure validation; refuse ambiguous topology rather than rewriting adjacent cells implicitly. | A4, D1, N0c2, N5c1, N5c2, N5d1 |
| N5e1: table insertion | Insert one explicitly authored table before or after an addressed body block while preserving surrounding section and paragraph structure. | N3a, N5a |
| N5e2: table deletion | Delete one addressed table under last-block, section, revision, range-marker, reference, and comment-anchor checks. | N3b, N5a |
| N5e3: table move | Move one addressed table to a source-pinned body-block destination with overlap and section-boundary checks and an exact footprint receipt. | N5e1, N5e2 |
| N5e4: table copy | Clone one addressed table to a source-pinned body-block destination with collision-safe local identities and dependency-closed styles, numbering, relationships, and embedded resources; refuse unresolved or ambiguous dependencies. | N5e1, N5a |
| N5e5: table swap | Swap two addressed body tables under section, revision, marker, reference, and comment-anchor guards without rewriting table contents or intervening blocks. | N5e2, N5e3 |
| N5f: table-edit exposure and capstone | Expose every N5 content, row, column, table, and property lifecycle through installed get/query/edit help, typed preconditions/readback, exact footprint receipts, validation, and native/Wasm acceptance. A fresh agent then edits cell content, changes every proven table/row/cell family, exercises insert/delete/move/copy/swap, and proves byte preservation outside each footprint. | A2, R1, N5b1, N5b2, N5b3, N5b4, N5b5, N5c1, N5c2, N5c3, N5c4, N5c5, N5d2a, N5d2b, N5d2c, N5d3a, N5d3b, N5d4a, N5d4b, N5d4c, N5e1, N5e2, N5e3, N5e4, N5e5 |

### DOCX authoring and structure depth

| Slice | Acceptance boundary | Depends on |
| --- | --- | --- |
| WL1: locale/language foundation | Add deterministic BCP-47 validation plus a bounded locale-to-Latin/East-Asian/complex-script default-font and RTL classification registry; an omitted locale remains neutral rather than inheriting host process state. | D3 |
| W1: style definitions | Author and validate custom paragraph/character styles, including the proven script-language and paragraph/run-direction subset, without changing the existing fixed-style defaults. | D3, WL1 |
| W1a: table-style definitions | Author and validate a bounded custom table-style subset with stable identity, based-on/link constraints, whole-table and conditional-region properties, and truthful residuals for unsupported style features. | D3, W1 |
| W2: numbering definitions | Author verified numbering definitions and explicit list references without grafting implicit ids. | D3 |
| W1b: numbering-style definitions | Author and validate custom numbering styles with stable identity and explicit links to proven W2 numbering definitions, without synthesizing or renumbering list resources. | D3, W1, W2 |
| W3: fresh sections and page setup | Author bounded section properties, page size, orientation, margins, section bidi direction, and RTL gutter state in fresh documents. | D3 |
| W3a: fresh advanced section layout | Author bounded text-column count/spacing, page-number format/start, and line-number mode/count/distance/start properties with typed readback and OpenXML validation. | D3, W3 |
| W3b: fresh header-selection controls | Author section `titlePage` and document `evenAndOddHeaders` state with explicit first/even/default selection semantics and deterministic readback. | D3, W3 |
| W3c: fresh page-border and paper-source controls | Author bounded per-side page borders plus offset/display/z-order and first/other paper-source settings, with complete clear semantics, typed readback, and OpenXML validation. | D3, W3 |
| W3d: fresh section text orientation | Author bounded section vertical alignment and text-direction/writing-orientation values independently of bidi paragraph direction, with typed readback and validation. | D3, W3 |
| W3e: fresh section note controls | Author section-scoped footnote/endnote numbering format, restart, start, and placement controls with typed readback and validation against the note parts. | D3, W3 |
| W4: headers and footers ([#95](https://github.com/moonbitlang/office.mbt/issues/95)) | Author section-linked first/even/default headers/footers with preservation and relationship validation. | W3, W3a, W3b |
| WL2: locale-aware DOCX creation | Expose an explicit locale in installed create/batch help and author matching `themeFontLang`, script-specific `docDefaults`, and section/default-paragraph bidi state with typed readback, OpenXML validation, and RTL preview evidence. | A2, D3, W1, W3, WL1 |
| WSET1: document settings/defaults inventory | Inventory styles.xml document defaults, settings.xml root state, and final-section document-grid state with typed explicit/defaulted provenance, stable package identity, and residuals for unsupported compatibility settings. | D2, N0b4 |
| WSET2a: fresh document-default authoring | Author the bounded common run/paragraph docDefaults subset—script fonts, size, color, bold/italic, RTL, alignment, spacing, and line spacing—without conflating it with named styles. | D3, W1, WL1 |
| WSET2b: fresh typography/compatibility settings | Author bounded document-grid, compatibility-mode, character-spacing/CJK auto-spacing and line-breaking, default-tab-stop, and auto-hyphenation state with units/range validation and typed readback. | D3, W3, WL1 |
| WSET2c: fresh revision/field automation settings | Author trackRevisions and updateFields flags, and route explicit recalcFields requests through the bounded field-refresh contract with backend/provenance and truthful layout-dependent residuals. | D3, W5b7, W5r1 |
| WSET2d: fresh print/privacy/font settings | Author bounded mirror-margin, gutter-at-top, book-fold, background-display, personal-information/date-removal, and font-embedding/subsetting flags; validate cross-property invariants without claiming that merely setting a flag embeds unavailable fonts. | D3, W3 |
| WSET2e: fresh document page background | Author document-root `w:background` color with a closed canonical RGB/`auto` contract, explicit clear/default state, typed readback, and OpenXML validation; select WSET2d's `w:displayBackgroundShape` state explicitly and report the two states separately. | D3, WSET2d |
| WSET3a: existing document-default mutation | Preservation-safely update or clear the WSET2a docDefaults subset while retaining unknown styles.xml defaults, named styles, and unrelated bytes. | A4, D1, N0c2, WSET1, WSET2a |
| WSET3b: existing typography/compatibility mutation | Preservation-safely update or clear the WSET2b grid/compatibility/CJK/default-tab/hyphenation subset with exact settings/section footprints and unknown-setting preservation. | A4, D1, N0c2, WSET1, WSET2b |
| WSET3c: existing revision/field automation mutation | Preservation-safely update or clear trackRevisions/updateFields and execute requested bounded recalculation through W5r, never disguising an unsupported pagination-derived field as refreshed. | A4, D1, N0c2, W5r2, WSET1, WSET2c |
| WSET3d: existing print/privacy/font mutation | Preservation-safely update or clear the WSET2d layout/privacy/font flags with cross-setting validation, font-resource residuals, and no unrelated settings normalization. | A4, D1, N0c2, WSET1, WSET2d |
| WSET3e: existing document page-background lifecycle | Inventory and source-pinned add/update/clear one document-root `w:background`, preserving unknown attributes and unrelated package bytes while emitting exact footprint and typed before/after state. | A4, D1, N0c2, WSET2e |
| WSET4: document settings/defaults exposure | Expose WSET1-WSET3e through document/settings get/query, fresh create/batch, source-pinned edit, help, dump/replay, typed receipts, OpenXML validation, and native/Wasm acceptance, including page background as a document-root property rather than a settings flag. | A2, R1, WSET3a, WSET3b, WSET3c, WSET3d, WSET3e |
| WST1: existing-style inventory | Inventory paragraph, character, table, and numbering styles, based-on/next/link/list dependencies, typed property state, use sites, and unsupported residuals with stable package/source identity. | D2, N0b4 |
| WST2: existing-style addition | Add one bounded paragraph, character, table, or numbering style definition with unique identity, a validated type-specific dependency graph, and no rewrite of unrelated definitions or use sites. | A4, D1, N0c2, W1, W1a, W1b, WST1 |
| WST3: existing paragraph/character-style update | Update the proven W1 property/dependency subset of one paragraph or character style while preserving its identity, unknown properties, dependents, and unrelated bytes. | A4, D1, N0c2, WST1 |
| WST3a: existing table/numbering-style update | Update the proven W1a/W1b property and dependency subset of one table or numbering style while preserving identity, conditional regions or list links, unknown properties, dependents, and unrelated bytes. | A4, D1, N0c2, W1a, W1b, WST1 |
| WST4: existing-style removal | Remove one unreferenced WST1 style, or fail closed with every use/dependency that prevents removal; never silently restyle content. | A4, D1, N0c2, WST1 |
| WST5: existing-style exposure | Expose WST1-WST4 through shared get/query/edit help, typed readback, exact footprint/dependency receipts, validation, dump/replay where lossless, and native/Wasm acceptance. | A2, R1, WST2, WST3, WST3a, WST4 |
| WNUM1: existing-numbering inventory | Inventory abstract definitions, concrete list instances, levels, style links, paragraph use sites, and unsupported residuals with stable package/source identity. | D2, N0b4 |
| WNUM2: existing-numbering addition | Add one validated abstract definition or concrete instance using collision-free ids and explicit level/reference rules without renumbering existing resources. | A4, D1, N0c2, W2, WNUM1 |
| WNUM3: existing-numbering update | Update the proven W2 definition/instance subset while preserving ids, unknown level properties, use sites, and unrelated bytes. | A4, D1, N0c2, W2, WNUM1 |
| WNUM4: existing-numbering removal | Remove one unused definition or instance with complete dependency checks and explicit cleanup; refuse referenced or ambiguous resources. | A4, D1, N0c2, WNUM1 |
| WNUM5: existing-numbering exposure | Expose WNUM1-WNUM4 through shared get/query/edit help, typed readback, exact dependency/footprint receipts, validation, dump/replay where lossless, and native/Wasm acceptance. | A2, R1, WNUM2, WNUM3, WNUM4 |
| WSEC1: existing-section inventory | Inventory final and paragraph-carried section properties with stable source-pinned identities, body ranges, break/layout state, header/footer references, and typed unsupported residuals. | D2, N0b4 |
| WSEC2: existing-section property mutation | Update the proven W3 property subset on one WSEC1 section without normalizing unknown properties, changing unrelated references, or bypassing protection/revision checks. | A4, D1, N0c2, W3, WSEC1 |
| WSEC2a: existing advanced section-layout mutation | Update the proven W3a columns, page-number, and line-number subset on one WSEC1 section while preserving unknown layout properties and unrelated section/header references. | A4, D1, N0c2, W3a, WSEC1 |
| WHF1: existing header/footer inventory | Inventory every header/footer part, section/type link, body content, relationship identity, shared-link state, and unsupported residual with stable source-pinned identities. | D2, N0b4, WSEC1 |
| WSEC2b: existing header-selection controls | Update one section's `titlePage` and the document-level `evenAndOddHeaders` setting with shared-section impact reporting, exact footprints, and no implicit header/footer relinking. | A4, D1, N0c2, W3b, WSEC1, WHF1 |
| WSEC2c: existing page-border and paper-source mutation | Update or clear the proven W3c page-border and paper-source subset on one WSEC1 section while preserving unknown border extensions and unrelated section properties. | A4, D1, N0c2, W3c, WSEC1 |
| WSEC2d: existing section text-orientation mutation | Update or clear the proven W3d vertical-alignment and text-direction subset on one WSEC1 section without conflating it with paragraph/run bidi state. | A4, D1, N0c2, W3d, WSEC1 |
| WSEC2e: existing section note-control mutation | Update or clear the proven W3e footnote/endnote numbering and placement subset on one WSEC1 section while validating note-part compatibility and preserving unknown note properties. | A4, D1, N0c2, W3e, WSEC1 |
| WHF2: existing header/footer update | Update supported content or properties in one WHF1 story while preserving part/relationship identity, shared consumers, unknown content, and unrelated bytes. | A4, D1, N0c2, WHF1 |
| WHF3: existing header/footer add/link | Create or link one typed section header/footer with collision-free part/relationship ids, explicit first/even/default semantics backed by WSEC2b selection controls, and no implicit unlinking. | A4, D1, N0c2, W4, WSEC1, WSEC2b, WHF1 |
| WHF4: existing header/footer unlink/delete | Unlink one section reference and delete an orphaned part only under explicit shared-link and relationship/media cleanup rules. | A4, D1, N0c2, WSEC1, WHF1 |
| WHF5: existing header/footer exposure | Expose WHF1-WHF4 through shared get/query/edit help, typed readback, exact link/cleanup/footprint receipts, validation, dump/replay where lossless, and native/Wasm acceptance. | A2, R1, WHF2, WHF3, WHF4 |
| WSEC3a: existing-section insertion | Insert one mid-document section boundary under explicit content-range, header/footer inheritance, final-section, revision, and protection rules. | A4, D1, N0c2, W4, WSEC1, WHF1 |
| WSEC3b: existing-section removal | Remove one mid-document section boundary under explicit content-range, header/footer inheritance, reference-cleanup, final-section, revision, and protection rules. | A4, D1, N0c2, W4, WSEC1, WHF1 |
| WSEC4: existing-section exposure and QA | Expose WSEC1-WSEC3b through shared get/query/edit help, dump/replay where lossless, exact footprint receipts, readback, OpenXML validation, and native/Wasm acceptance. | A2, R1, WSEC2, WSEC2a, WSEC2b, WSEC2c, WSEC2d, WSEC2e, WSEC3a, WSEC3b |
| W5a: field/bookmark inventory | Inventory simple and complex fields, instructions/results, dirty/locked state, bookmarks, dependencies, and layout-dependent residuals with stable source-pinned identity. | D2, N0b4 |
| W5b1: basic field/bookmark authoring | Add PAGE/NUMPAGES/DATE/MERGEFIELD fields and bounded bookmarks with typed readback; do not imply that authored results have been refreshed. | D3 |
| W5b2: cross-reference field authoring | Add bounded REF, PAGEREF, and NOTEREF authoring with typed target/switch validation, bookmark or note identity readback, and explicit stale cached-result state. | W5a, W5b1 |
| W5b3: document-metadata field authoring | Add bounded AUTHOR, TITLE, SUBJECT, FILENAME, TEMPLATE, KEYWORDS, LASTSAVEDBY, COMMENTS, and DOCCOMMENTS fields with typed aliases/readback and explicit stale cached-result state. | D3, W5b1 |
| W5b4: lifecycle-time and statistics field authoring | Add bounded TIME, CREATEDATE, SAVEDATE, PRINTDATE, EDITTIME, REVNUM, NUMWORDS, and NUMCHARS fields with type-appropriate format validation and explicit layout/application-derived residuals. | D3, W5b1 |
| W5b5: section/sequence/style/property field authoring | Add bounded SECTION, SECTIONPAGES, SEQ, STYLEREF, and DOCPROPERTY fields with identifier/target/format validation, dependency readback, and explicit stale cached-result state. | W1, W2, W3, W5a, W5b1 |
| W5b6: conditional field authoring | Add bounded IF fields with a strict expression/branch payload, instruction escaping, nesting/work limits, dependency readback, and explicit stale cached-result state. | W5a, W5b1, W5b3 |
| W5b7: typed field-authoring exposure | Expose W5b1-W5b6 through fresh create/batch, shared schema help, typed readback, validation, dump/replay where lossless, stale-cache receipts, and native/Wasm acceptance. | A2, R1, W5b2, W5b3, W5b4, W5b5, W5b6 |
| W5c: TOC authoring | Author a bounded TOC contract over explicit heading/style inputs with field instructions and stale-state readback, without fabricating page-number results. | W1, W3, W5b1 |
| W5d0: existing-field addition | Insert one supported W5b/W5c simple or balanced complex field at a source-pinned paragraph/run boundary with typed target/switch validation, collision-safe identities, explicit stale-cache state, and no unrelated run normalization. | A4, D1, N0c2, W5a, W5b7, W5c |
| W5d1: existing-field update | Update the supported instruction, switch, dirty/locked, and cached-result policy of one W5a simple or balanced complex field through source-pinned surgery; reject malformed or shared structures. | A4, D1, N0c2, W5a |
| W5d2: existing-field removal | Remove one W5a simple or balanced complex field under an explicit delete-versus-unwrap-result policy, preserving unrelated runs and refusing ambiguous nesting or cross-structure markers. | A4, D1, N0c2, W5a, W5d1 |
| W5e0: existing-bookmark addition | Add one uniquely named, collision-safe paired bookmark around a source-pinned bounded content range with crossing-range, field-reference, revision, and protection checks. | A4, D1, N0c2, W5a, W5b1 |
| W5e1: existing-bookmark rename | Rename one W5a bookmark by its paired markers with name/id uniqueness, range-integrity, field-reference impact, and malformed/orphan refusal rules. | A4, D1, N0c2, W5a |
| W5e2: existing-bookmark removal | Remove one W5a bookmark's paired markers under explicit field-reference impact, range-integrity, and malformed/orphan refusal rules without deleting its content. | A4, D1, N0c2, W5a |
| W5e3: existing field/bookmark exposure | Expose W5d0-W5e2 through installed help, typed readback, source-pinned add/update/remove commands, exact footprint/dependency receipts, validation, and native/Wasm acceptance. | A2, W5d0, W5d1, W5d2, W5e0, W5e1, W5e2 |
| W5r1: existing-field refresh contract | Define a bounded refresh-backend protocol over W5a's existing-document inventory, including dependency/stale-state reporting and explicit unsupported layout-dependent values. | W5a |
| W5r2: existing-field refresh exposure | Add explicit `office refresh` into a separate output with backend/provenance reporting, deterministic receipts, stale-field readback, and backend-specific QA for TOC page numbers, PAGE/NUMPAGES, and cross-references. | A4, D1, N0c2, W5r1 |
| WC1a: fresh embedded-chart engine | Add one bounded DOCX embedded-chart authoring subset with stable typed readback, explicit workbook/data limits, and truthful unsupported-variant residuals. | D3, W3 |
| WC1b: existing-chart lifecycle engine | Inventory existing embedded charts with source-pinned identity, then update or delete one chart atomically while preserving unrelated chart, relationship, embedded-workbook, and media identities. | A4, D1, N0c2, WC1a |
| WC1c: existing-chart addition | Insert one WC1a-compatible embedded chart at a source-pinned body/header/footer location with collision-free part/relationship/drawing ids, bounded embedded-workbook resources, and exact package-footprint receipts. | A4, D1, N0c2, WC1a, WC1b |
| WC2a: fresh embedded-chart command | Expose WC1a through the shared registry/help/validation and fresh batch authoring with a feature-specific deterministic receipt. | A2, A4, WC1a |
| WC2b: embedded-chart dump/replay | Add the WC1a subset to semantic dump/replay with typed residuals for every unsupported chart option or dependent resource. | R1, WC1a, WC2a |
| WC2c: existing-chart lifecycle command | Expose WC1b/WC1c inventory/add/update/delete as source-pinned existing-document commands with readback and exact relationship/resource cleanup receipts. | WC1b, WC1c, WC2a |
| WC3: embedded-chart QA capstone | Prove OpenXML validity, round-trip readback, update/delete cleanup, unsupported-feature residuals, and preview coverage/degradation for authored and edited embedded charts. | WC2b, WC2c, Q4 |
| W6a: existing paragraph direct formatting | Inventory and preservation-safely apply or clear exactly this pPr subset: alignment; first-line/hanging/start/end indents and their character-unit forms; before/after/automatic/contextual spacing plus line spacing/rule; keep-next, keep-lines, page-break-before, widow-control, and word-wrap; outline level; bidi direction; shading; and top/bottom/start/end/between/bar paragraph borders. Emit typed residuals for tabs, style/numbering bindings, paragraph-mark rPr, revisions, and every other pPr child instead of silently accepting them. | A4, D1, N0c2, WL1 |
| W6b: existing run direct formatting | Inventory and preservation-safely apply or clear exactly this rPr subset: Latin/hAnsi/East-Asian/complex-script font slots and language slots; size and complex-script size; bold/italic and complex-script variants; underline plus color; strike/double-strike; caps/small-caps; color/highlight; subscript/superscript/baseline position; character spacing/kern; RTL; outline/shadow/emboss/imprint/vanish/no-proof; and shading. Emit typed residuals for w14 effects, text fill/outline, dirty flags, embedded objects, and every unknown rPr child. | A4, D1, N0c2, WL1 |
| W6c: existing style/numbering bindings | Change addressed paragraph/run style, listStyle, or numId bindings only after WST1/WNUM1 resolve the target and dependency graph; preserve direct formatting and refuse missing, wrong-kind, cyclic, or ambiguous references. | A4, D1, N0c2, WST1, WNUM1 |
| W6d: existing-formatting exposure | Expose W6a-W6c through typed get/query/edit help, explicit clear/inherit semantics, exact footprint/dependency receipts, validation, dump/replay where lossless, and native/Wasm acceptance. | A2, R1, W6a, W6b, W6c |
| W7a: content/move revision inventory | Surface run/paragraph insertions and deletions, paragraph-mark changes, and paired moveFrom/moveTo content with author/date/id/type, source-pinned addressed provenance, malformed-pair residuals, and stable query order. | D2, N0b4 |
| W7b: property revision inventory | Surface rPr/pPr/sectPr/tblPr/trPr/tcPr change records with author/date/id, host identity, preserved before-snapshot or explicit beforeLost residual, and stable source-pinned provenance. | D2, N0b4, N5d1, WSEC1 |
| W8a: accept/reject content revisions | Preview and atomically accept or reject selected insertion/deletion and paragraph-mark revisions with exact affected paths, join/split semantics, and marker/reference integrity checks. | A4, D1, N0c2, W7a |
| W8b: accept/reject move revisions | Preview and atomically accept or reject a complete paired moveFrom/moveTo identity with overlap, orphan, ordering, range-marker, and reference checks; never act on only one half. | A4, D1, N0c2, W7a, W8a |
| W8c: accept/reject run/paragraph property revisions | Accept or reject selected rPr/pPr change records only when the before snapshot is complete enough to apply the chosen direction; otherwise emit a typed refusal without mutation. | A4, D1, N0c2, W6a, W6b, W7b |
| W8d: accept/reject structural property revisions | Accept or reject selected sectPr/tblPr/trPr/tcPr changes with section/table identity, merge/layout, protection, and complete-before-snapshot validation. | A4, D1, N0c2, N5d1, WSEC1, W7b |
| W9a: attributed insertion/deletion authoring | Author attributed run/paragraph insertions, deletions, and paragraph-mark changes with validated author/date/collision-free ids after W8a's topology rules are proven. | A4, D1, N0c2, W8a |
| W9b: attributed move authoring | Author paired moveFrom/moveTo revisions with one stable id, explicit source/destination preconditions, overlap/integrity checks, and exact source-pinned receipts. | A4, D1, N0c2, W8b |
| W9c: attributed run/paragraph format authoring | Wrap real W6a/W6b changes in rPr/pPr revisions with a preserved before snapshot; reject bare attribution that would fabricate an empty or lossy change. | A4, D1, N0c2, W6a, W6b, W8c |
| W9d: attributed structural-property authoring | Author sectPr/tblPr/trPr/tcPr changes for real WSEC/N5d mutations with author/date/id and a complete before snapshot, under merge/layout/protection validation. | A4, D1, N0c2, N5d2a, N5d2b, N5d2c, N5d3a, N5d3b, N5d4a, N5d4b, N5d4c, WSEC2, W8d |
| W9e: revision exposure and QA capstone | Expose W7-W9 inventory, preview, accept/reject, and attributed authoring through installed get/query/revision/edit help, typed selection and footprint receipts, validation, and dump/replay where lossless. Prove every content, move, paragraph-mark, run/paragraph-property, and structural-property class under native/Wasm/OpenXML acceptance, malformed-pair refusal, and preservation checks. | A2, R1, W7a, W7b, W8a, W8b, W8c, W8d, W9a, W9b, W9c, W9d |
| W10: form read and identity | Inventory SDTs, legacy form fields, document-protection state, and section-level `formProt` carriers with stable paths, aliases/tags, types, options, and editability. MERGEFIELD parity remains owned by W5a/W5b1, not the forms inventory. | D2, N0b4 |
| W11a: text/rich-text SDTs | Author text and rich-text controls with required stable identity, aliases/tags, content constraints, and typed readback. | D3, W1, W10 |
| W11b: choice/date SDTs | Add checkbox state, dropdown, combobox, and date controls with bounded options/formats and typed readback. | W11a |
| W11c: picture/group SDTs | Add bounded picture and group controls with media/relationship limits, nesting rules, lifecycle cleanup, and typed readback. | W11a |
| W12: legacy form fields | Author and read back real legacy text, checkbox, and dropdown fields under Word's name/item limits, including enabled state, type-specific default/current value, checkbox state/size, and bounded dropdown entries/selection, without pretending visual blanks are fields. | W5b1, W10 |
| W11d: existing SDT addition | Insert one W11-compatible SDT at a source-pinned body/header/footer/table location with collision-safe identity, nesting/content-model checks, and exact media/relationship receipts where applicable. | A4, D1, N0c2, W10, W11c |
| W11e: existing SDT update | Update one W10 SDT's supported alias/tag/content/state/options/date/picture subset while preserving its stable identity, unknown properties, nested controls, and unrelated bytes. | A4, D1, N0c2, W10, W11c |
| W11f: existing SDT removal | Remove or unwrap one W10 SDT under an explicit content policy with nesting, range-marker, revision, protection, and media/relationship cleanup checks. | A4, D1, N0c2, W10, W11e |
| W12a: existing legacy-form addition | Insert one real W12-compatible text, checkbox, or dropdown field at a source-pinned run boundary with collision-safe field name/id, bounded type-specific FFData and result text, and no simulated visual-blank fallback. | A4, D1, N0c2, W10, W12 |
| W12b: existing legacy-form update | Update one W10 legacy field's supported name/enabled/default/current text, checkbox state/size, or dropdown entries/selection while preserving its balanced field topology, unknown FFData, and unrelated runs. | A4, D1, N0c2, W10, W12 |
| W12c: existing legacy-form removal | Remove one complete W10 legacy field under an explicit delete-versus-unwrap-result policy with balanced-field, revision, and protection checks. | A4, D1, N0c2, W10, W12b |
| W13: forms protection | Enforce, inspect, clear, and verify forms-only document and section formProt protection through a source-pinned transaction; allow validated W11/W12 field edits while refusing protected static-content edits unless an explicit override is supported. | A4, D1, N0c2, W11d, W11e, W11f, W12a, W12b, W12c |
| W14: form exposure, QA, and integration capstone | Expose fresh and existing W11 SDT controls plus W12 legacy fields through installed get/query/create/edit help, typed receipts, validation, and dump/replay where lossless; separately cross-check W5b1 MERGEFIELD output without classifying or counting it as a form. A fresh agent creates, updates, and removes controls in a protected intake form and verifies aliases/tags, SDT list/date/picture state, legacy text/checkbox/dropdown defaults and current values, editability, cleanup, and zero simulated underscore fields. | A2, R1, W5b7, W13 |
| WPERM1: editing-permission range inventory | Inventory paired `permStart`/`permEnd` ranges with stable ids, body/paragraph/table-column scope, editing group or user, source-pinned boundaries, protection context, and malformed/orphan residuals. | D2, N0b4 |
| WPERM2: fresh editing-permission authoring | Author bounded, uniquely identified permission ranges for a validated editing group or user, including optional table-column scope and typed readback; reject crossing or orphan marker topology. | D3, WPERM1 |
| WPERM3: existing editing-permission lifecycle | Add or remove one complete WPERM1 range through source-pinned surgery with protection-impact reporting, marker-topology checks, and preservation of unrelated content and ranges. | A4, D1, N0c2, WPERM1 |
| WPERM4: editing-permission exposure | Expose permission-range get/query/add/remove through shared help, fresh/existing commands, validation, dump/replay where lossless, exact range/footprint receipts, and native/Wasm acceptance. | A2, R1, WPERM2, WPERM3 |
| WCM1: existing-comment inventory | Inventory comment ids, body content, author/initials/date, resolution/thread state, and every range/reference anchor with stable source-pinned identities and orphan/unsupported residuals. | D2, D4, N0b4 |
| WCM2: existing-comment update | Update one WCM1 comment's body or supported metadata atomically while preserving its id, anchors, replies, unrelated comments, and package bytes. | A4, D1, N0c2, WCM1 |
| WCM3: existing-comment deletion | Delete one WCM1 comment with explicit thread policy and complete cross-story range/reference cleanup; refuse ambiguous, shared, malformed, or protected anchors. | A4, D1, N0c2, WCM1 |
| WCM4: comment lifecycle exposure | Extend `office annotate` with typed comment inventory/update/delete, installed help, readback, and exact footprint/cleanup receipts. | A2, WCM2, WCM3 |
| WN1: existing-note inventory | Inventory existing footnotes/endnotes and every reference with stable part/id/source identity, typed content readback, and plumbing-note/unsupported residuals. | D2, N0b4 |
| WN2a: existing-note addition | Add one footnote or endnote plus a source-pinned reference with collision-free id, bounded supported content, section note-control compatibility, and no renumbering of unrelated notes. | A4, D1, N0c2, WN1, W3e |
| WN2: existing-note update | Replace supported content in one WN1 note through source-pinned surgery while preserving its id, references, unrelated notes, and package bytes. | A4, D1, N0c2, WN1 |
| WN3: existing-note deletion | Delete one WN1 note and its references under explicit orphan/shared-reference rules, without renumbering unrelated note identities. | A4, D1, N0c2, WN1 |
| WN4: note lifecycle exposure | Expose note inventory/add/update/delete through typed get/query and mutation commands with installed help, readback, and exact footprint/cleanup receipts. | A2, WN2a, WN2, WN3 |
| WDP1: document-property inventory | Inventory exactly the OfficeCLI-addressable core keys `title`, `author` (`creator` alias), `subject`, `description`, `keywords`, `category`, `lastModifiedBy`, and `revisionNumber`, with `created`/`modified` as read-only timestamps. Also inventory the mutable extended keys `extended.template`, `extended.manager`, and `extended.company`, plus read-only `extended.application`, `extended.applicationVersion`, `extended.pages`, `extended.words`, `extended.characters`, `extended.lines`, `extended.paragraphs`, and `extended.totalTime`. Preserve package provenance and emit typed residuals for every other core, extended, or custom form. | D2 |
| WDP2: core/extended-property lifecycle | Author, update, or clear exactly the eight mutable WDP1 core keys and three mutable extended keys in fresh and existing documents, canonicalizing `creator` to `author`; `created`, `modified`, and the eight application-derived extended values remain read-only, and no application-derived value is fabricated. | A4, D1, D3, WDP1 |
| WDP3: document-property raw preservation | Preserve unrelated and unsupported `/docProps/core.xml`, `/docProps/app.xml`, and `/docProps/custom.xml` content across existing-document edits, and provide an explicit A5 whole-part carrier for lossless reconstruction without pretending that user custom properties have an OfficeCLI typed lifecycle. | A4, A5, D1, WDP1 |
| WDP4: document-property exposure | Expose WDP1-WDP3 through shared help, create/batch, typed readback, and feature-specific receipts. Typed semantic dump/replay carries `title`, `author`, `subject`, `description`, `keywords`, `category`, `revisionNumber`, `extended.template`, `extended.manager`, and `extended.company`; `lastModifiedBy`, `created`, `modified`, and the eight read-only extended values are reported as save/application-managed residuals. Exact whole-part reconstruction uses WDP3 as one source of truth rather than double-applying typed values. | A2, R1, WDP2, WDP3 |
| WH1: existing hyperlink inventory | Inventory external and bookmark hyperlinks with stable source-pinned identity, strict target/anchor readback, and unsupported residuals. | D2, N0b4, W5a |
| WH2: existing hyperlink lifecycle | Add, update text/target, or remove one WH1 link with strict relationship/anchor validation, atomic failure, and unrelated-byte preservation. | A4, D1, N0c2, WH1 |
| WH3: hyperlink exposure | Expose WH1/WH2 through typed get/query and mutation commands with installed help, validation, readback, and exact footprint receipts. | A2, WH2 |
| WP1: existing picture inventory | Inventory inline and a bounded anchored-picture subset with stable media/relationship identity, geometry/alt-text readback, content limits, and unsupported residuals. | D2, N0b4 |
| WP2a: existing picture addition | Insert one bounded inline or proven anchored picture at a source-pinned story location with verified media bytes/type, collision-free relationship/drawing ids, geometry/alt text, and content-addressed reuse rules. | A4, D1, N0c2, WP1 |
| WP2: picture replace/properties | Replace one WP1 asset or update a bounded size/crop/alt-text subset with content-addressed inputs, source-pinned preservation, and no relationship/id churn. | A4, D1, N0c2, WP1 |
| WP3: picture removal/cleanup | Remove one WP1 picture and prove relationship/media orphan cleanup without deleting shared or unrelated resources. | A4, D1, N0c2, WP1 |
| WP4: picture exposure | Expose WP1-WP3 through typed get/query and add/replace/update/remove commands with installed help, validation, readback, and exact footprint/cleanup receipts. | A2, WP2a, WP2, WP3 |
| WT1: fresh paragraph tab-stop engine | Author bounded tab stops and typed readback for position, alignment, and leader without conflating stops with inline tab characters. | D3 |
| WT2: paragraph tab-stop exposure | Expose WT1 through shared help, batch/dump/replay, validation, and feature-specific receipts. | A2, A4, R1, WT1 |
| WTE1: existing tab-stop inventory | Inventory paragraph tab stops, direct-versus-style provenance, position/alignment/leader state, and unsupported residuals with stable source-pinned paragraph identity. | D2, N0b4, WT1 |
| WTE2: existing tab-stop lifecycle | Add, update, or remove one direct paragraph tab stop through source-pinned surgery while preserving style-inherited and unknown properties. | A4, D1, N0c2, WTE1 |
| WTE3: existing tab-stop exposure | Expose WTE1/WTE2 through shared get/query/edit help, typed readback, exact footprint receipts, validation, dump/replay where lossless, and native/Wasm acceptance. | A2, R1, WTE2 |
| WPT1: fresh positional-tab authoring | Author inline `w:ptab` runs in bounded body/header/footer stories with validated alignment, relative-to, and leader state plus exact run identity and typed readback. | D3, W4 |
| WPT2: existing positional-tab inventory | Inventory inline positional tabs in body/header/footer stories with stable source-pinned run identity, alignment/relative-to/leader state, and unsupported residuals. | D2, N0b4, WPT1 |
| WPT3: existing positional-tab lifecycle | Add, update, or remove one WPT2 positional tab through source-pinned surgery without conflating it with paragraph tab stops or ordinary tab characters. | A4, D1, N0c2, WPT2 |
| WPT4: positional-tab exposure | Expose WPT1-WPT3 through shared get/query/edit help, batch/dump/replay, exact footprint receipts, validation, and native/Wasm acceptance. | A2, R1, WPT3 |
| WB1: fresh page/column-break engine | Add typed page, column, and line-break authoring/readback in fresh body/header/footer stories with exact inline-run identity. | D3, W4 |
| WB2: page/column-break exposure | Expose WB1 through shared help, batch/dump/replay, validation, and feature-specific receipts. | A2, A4, R1, WB1 |
| WBE1: existing break inventory | Inventory page, column, and line breaks with exact story/run/source identity, neighboring text provenance, and unsupported residuals. | D2, N0b4, WB1 |
| WBE2: existing break lifecycle | Insert, update, or remove one WBE1-compatible inline break through source-pinned surgery without collapsing its run or changing unrelated content. | A4, D1, N0c2, WBE1 |
| WBE3: existing break exposure | Expose WBE1/WBE2 through shared get/query/edit help, typed readback, exact footprint receipts, validation, dump/replay where lossless, and native/Wasm acceptance. | A2, R1, WBE2 |
| WEQ1: equation inventory | Inventory existing OMML equations with stable source-pinned identity, a bounded typed semantic subset, and explicit residuals for unsupported constructs. | D2, N0b4 |
| WEQ2: equation authoring | Author the proven WEQ1 subset from a strict typed payload with OpenXML and round-trip semantic validation. | D3, WEQ1 |
| WEQ3a: existing-equation addition | Insert one WEQ2-compatible equation at a source-pinned run/paragraph boundary with content-model, revision, and protection checks plus exact footprint readback. | A4, D1, N0c2, WEQ1, WEQ2 |
| WEQ3: existing-equation update/removal | Replace or remove one WEQ1 equation atomically while preserving unrelated runs, relationships, and package bytes. | A4, D1, N0c2, WEQ1 |
| WEQ4: equation exposure | Expose inventory, fresh and existing addition, update/removal, and dump/replay with typed residuals and feature-specific receipts. | A2, R1, WEQ2, WEQ3a, WEQ3 |
| WWM1: watermark inventory | Inventory text and picture watermarks across header stories with stable section/header, drawing, media, and relationship identity. | D2, N0b4, W4 |
| WWM2: watermark authoring | Author a bounded text/picture watermark subset with explicit section/header linkage, geometry, opacity, and media limits. | D3, W4, WWM1 |
| WWM3a: existing-watermark addition | Add one WWM2-compatible watermark to an existing section/header through source-pinned linkage, with collision-safe drawing/media/relationship ids and shared-header impact reporting. | A4, D1, N0c2, WWM1, WWM2 |
| WWM3: existing-watermark update/removal | Update or remove one WWM1 watermark with source-pinned cleanup and no unrelated header or relationship churn. | A4, D1, N0c2, WWM1 |
| WWM4: watermark exposure | Expose inventory, fresh/existing addition, update/removal, and dump/replay with deterministic receipts and unsupported-variant residuals. | A2, R1, WWM2, WWM3a, WWM3 |
| WTB1: text-box inventory | Inventory VML and DrawingML text boxes with stable physical/story identity, geometry, contained logical content, and unsupported residuals. | D2, N0b4 |
| WTB2: text-box authoring | Author a bounded DrawingML text-box subset with explicit geometry, wrapping, style, and contained-document limits. | D3, W3, WTB1 |
| WTB3a: existing-text-box addition | Insert one WTB2-compatible DrawingML text box at a source-pinned story location with collision-safe drawing/relationship identity, bounded contained content, and exact footprint receipts. | A4, D1, N0c2, WTB1, WTB2 |
| WTB3: existing-text-box update/removal | Update text/properties or remove one WTB1 text box atomically while preserving unrelated drawing and relationship identity. | A4, D1, N0c2, WTB1 |
| WTB4: text-box exposure | Expose inventory, fresh/existing addition, update/removal, and dump/replay with exact footprint receipts. | A2, R1, WTB2, WTB3a, WTB3 |
| WSH1: shape inventory | Inventory a bounded Word shape subset with stable drawing identity, geometry/style/text readback, and explicit residuals for unsupported geometry. | D2, N0b4 |
| WSH2: shape authoring | Author the proven WSH1 subset with bounded geometry, fill/line/text, anchoring, and z-order. | D3, W3, WSH1 |
| WSH3a: existing-shape addition | Insert one WSH2-compatible shape at a source-pinned story location with collision-safe drawing identity, anchoring/z-order checks, and bounded fill/line/text resources. | A4, D1, N0c2, WSH1, WSH2 |
| WSH3: existing-shape update/removal | Update properties/text or remove one WSH1 shape atomically with relationship/id preservation and cleanup. | A4, D1, N0c2, WSH1 |
| WSH4: shape exposure | Expose inventory, fresh/existing addition, update/removal, and dump/replay with deterministic receipts and truthful residuals. | A2, R1, WSH2, WSH3a, WSH3 |

Fillable forms are a separate major capability, not a synonym for W5 fields.
Their acceptance is data-plumbing and protection correctness, not merely visual
DOCX rendering.

### XLSX engine hardening and exposure through `office`

These are not all facade-only adapters over ready workbook APIs. Every exposed
feature first needs proven bounds, stable identity/lifecycle rules, typed
readback, and round-trip fidelity in the XLSX engine. Known hardening is split
explicitly below. If discovery finds another non-trivial predecessor, file and
land it instead of hiding it in the exposure PR. All exposure still uses one
shared schema catalog for help, validation, batch execution, dump, and replay;
it must not duplicate the engine.

| Slice | Acceptance boundary | Depends on |
| --- | --- | --- |
| X2q1: bounded boolean and row-query engine | Extend the existing XLSX query engine with an explicit bounded `and`/`or` grammar over declared predicates plus row-by-column-name comparisons against an addressed table/header range; define precedence, duplicate/missing-header refusal, typed numeric/string comparison, deterministic order, and aggregate scan/work ceilings without importing OfficeCLI's generic DOM selector surface. | A3, X2 |
| X2q2: extended XLSX query exposure and QA | Expose X2q1 through installed `office query` help and versioned human/JSON output, preserving pagination and canonical paths; prove native/Wasm behavior for compound filters, row filters, ambiguous headers, malformed expressions, and work-limit failures. | A2, X2q1 |
| X4a1: version-aware registry ([#226](https://github.com/moonbitlang/office.mbt/issues/226)) | Add `xlsx.batch/2` and retain the exact `xlsx.batch/1` parser and behavior. [PR #242](https://github.com/moonbitlang/office.mbt/pull/242) is landed. | X3, R1; landed on `main` |
| X4a2: common receipt envelope | Add the bounded deterministic receipt envelope, stable operation indexes, status/error semantics, and extension point used by every mutation. Each feature exposure PR owns and tests its feature-specific typed identity/readback payload. | X4a1 |
| X4o1a: worksheet-reference rename kernel | Add a bounded syntax-aware sheet-name rewrite kernel for quoted/unquoted references across ordinary/shared/array formulas, defined names, chart series, print areas/titles, validations, conditional formats, and every other supported reference-bearing carrier, with deterministic residuals for unsupported syntax. | X3, X4c1, X4m1, X6a1 |
| X4o1b: cascade-safe worksheet rename | Replace the current non-cascading rename with a source-pinned atomic integration over X4o1a; inventory the entire workbook first and fail closed if any affected reference carrier cannot be rewritten, then prove stable sheet identity and no stale old-name references. | X3, X4o1a |
| X4o1c: cascade-safe worksheet rename exposure | Expose X4o1b through shared get/batch/help/dump/replay with typed old/new identity, rewritten/residual reference receipts, and native/Wasm acceptance independently of the other worksheet-lifecycle verbs. | X4a2, X4o1b |
| X4o1: worksheet tab-color hardening | Add stable typed tab-color readback, bounded theme/RGB/indexed color validation, explicit clear semantics, and round-trip preservation for unsupported color metadata. | X3 |
| X4o2: worksheet reorder engine | Move one stably identified worksheet to a validated position while preserving workbook/sheet identity, active-tab/first-sheet state, defined names, relationships, and unrelated package bytes. | X3 |
| X4o4: worksheet lifecycle exposure | Expose tab-color update and reorder through shared get/batch/help/dump/replay with typed identities, deterministic receipts, and native/Wasm acceptance. | X4a2, X4o1, X4o2 |
| X4o5: worksheet visibility-state engine | Inventory and mutate the explicit `visible`/`hidden`/`veryHidden` lifecycle for a stably identified sheet, preserving unsupported workbook metadata and enforcing at least one visible sheet plus valid active-tab/first-sheet reconciliation with atomic failure. | X3 |
| X4o6: worksheet visibility exposure | Expose X4o5 through get/create/batch/help/dump/replay with typed visibility readback, deterministic before/after receipts, clear/unhide semantics, and native/Wasm acceptance. | X4a2, X4o5 |
| X4p1: worksheet pane-state engine | Inventory and mutate a bounded freeze/split-pane subset with stable view identity, explicit freeze/unfreeze/clear semantics, valid anchors, and preserved unsupported selection extensions. | X3 |
| X4p2: worksheet pane-state exposure | Expose freeze/unfreeze and the proven split-pane subset through shared get/create/batch/help/dump/replay with typed readback and deterministic receipts. | X4a2, X4p1 |
| X4q1: cell/range formatting state | Add complete typed readback and stable style identity for the common OfficeCLI subset: number format, font, fill, borders, alignment, and protection, including explicit inherited/cleared state and bounded residuals. | X3 |
| X4q2: cell/range formatting mutation | Apply or clear the X4q1 subset across bounded cells/ranges with shared-style deduplication, merged-cell rules, grid/work limits, round-trip fidelity, and atomic failure. | X3, X4q1 |
| X4q3: cell/range formatting exposure | Expose X4q1/X4q2 through shared get/batch/help/dump/replay with typed range readback, style/footprint receipts, and native/Wasm acceptance. | X4a2, X4q2 |
| X4r1: row dimension/outline/autofit engine | Inventory and mutate bounded row height, hidden, outline/collapsed state, and deterministic autofit under explicit text-measurement, merged-cell, and maximum-size rules. | X3 |
| X4r2: column dimension/outline/autofit engine | Inventory and mutate bounded column width, hidden, outline/collapsed state, and deterministic autofit under explicit text-measurement, merged-cell, and maximum-size rules. | X3 |
| X4r3: row/column dimension exposure | Expose X4r1/X4r2 through shared get/batch/help/dump/replay with typed dimension readback, deterministic receipts, and native/Wasm acceptance. | X4a2, X4r1, X4r2 |
| X4b1: hyperlink engine hardening ([#252](https://github.com/moonbitlang/office.mbt/issues/252)) | Fix link-count boundaries, reject empty/unsafe targets, define merged-anchor identity, and add typed enumeration. [PR #253](https://github.com/moonbitlang/office.mbt/pull/253) is landed. | X3; landed on `main` |
| X4b2: hyperlink exposure | Expose hyperlinks through batch/help/dump/replay with strict targets and receipts; this is the first user-visible X4 slice. | X4a2, X4b1 |
| X4c1: defined-name hardening | Enforce scope, case-insensitive uniqueness, reference syntax, and reserved-name collisions. | X3 |
| X4c2: defined-name exposure | Expose bounded workbook/sheet-scoped name identity, lifecycle, typed readback, and replay. | X4a2, X4c1 |
| X4d1: comment hardening ([#254](https://github.com/moonbitlang/office.mbt/issues/254), [#255](https://github.com/moonbitlang/office.mbt/issues/255)) | Replace silent author/text/run truncation with bounded no-loss validation and explicit lifecycle semantics, then reconcile only matched retained note VML without destroying unrelated shapes. [PR #258](https://github.com/moonbitlang/office.mbt/pull/258) and [PR #259](https://github.com/moonbitlang/office.mbt/pull/259) are landed; adversarial VML scanning and form-control provenance remain [#256](https://github.com/moonbitlang/office.mbt/issues/256) and [#257](https://github.com/moonbitlang/office.mbt/issues/257). | X3; validation and retained-VML foundations landed on `main` |
| X4d2: comment exposure | Expose bounded cell-comment add/replace/remove, typed readback, and replay. | X4a2, X4d1 |
| X4e1: rich-text hardening | Add run-count and text limits plus typed readback and round-trip evidence. | X3 |
| X4e2: rich-text exposure | Expose bounded cell rich-text runs through the shared registry and replay surface. | X4a2, X4e1 |
| X4f1: picture asset contract | Verify media bytes/types, add count/byte ceilings, stable identity, and single-object deletion. | X3 |
| X4f2: picture exposure | Expose content-addressed picture assets with relationship/id preservation and replay. | X4a2, X4f1 |
| X4g1: shape hardening | Define the supported geometry subset plus stable identity and update/delete lifecycle. | X3 |
| X4g2: shape exposure | Expose supported shapes and report unsupported geometry truthfully. | X4a2, X4g1 |
| X4h1: pivot hardening | Prove range parsing, header identity, output fit/overlap, stable ids, and dependent cleanup. | X3 |
| X4h2: pivot exposure | Expose bounded pivot creation/configuration, typed readback, lifecycle, and replay. | X4a2, X4h1 |
| X4i1: sparkline hardening | Preserve cross-sheet source qualifiers and add bounded update/remove lifecycle. | X3 |
| X4i2: sparkline exposure | Expose bounded sparkline groups and replay independently of pivots. | X4a2, X4i1 |
| X4j1: pivot-slicer hardening | Replace XML substring identity and enforce cleanup/guard rules against hardened pivots. | X4h1 |
| X4j2: pivot-slicer exposure | Expose bounded pivot-backed slicer lifecycle and replay. | X4a2, X4h2, X4j1 |
| X4k1: protection-state API | Add safe typed workbook/sheet protection readback and verified clear semantics, explicitly including OfficeCLI's workbook `lockStructure`, `lockWindows`, and legacy-password state; preserve unsupported hash metadata and distinguish worksheet/workbook locks from package encryption. | X3 |
| X4k2: protection exposure | Expose the proven sheet flags and workbook lock/password lifecycle through get, batch, help, receipts, and guarded dump/replay without conflating protection with encryption or promising ordinary dump fixpoints. | X4a2, X4k1 |
| X4l1: print-layout hardening | Inventory and validate orientation, paper size, fit/scale, print area, per-side margins, worksheet header/footer controls, and sheet-local repeating print-title rows/columns; define bounded ranges, quoted-sheet handling, `_xlnm.Print_Titles` row/column coexistence, clear semantics, typed readback, and unsupported residuals. | X3, X4c1 |
| X4l2: print-layout exposure | Expose the complete X4l1 subset, including independent print-title row/column set/clear and readback, through registry, create/batch/help, receipts, dump/replay, and native/Wasm acceptance. | X4a2, X4l1 |
| X4m1: chart read/limit hardening | Add typed option readback, explicit bounds, and truthful residuals for the supported chart subset. | X3 |
| X4m1a: chart create/update lifecycle | Harden bounded chart creation and add stable-identity update for supported chart type, series, axes, title, legend, style, placement, and source-range state without replacing unrelated drawings. | X3, X4m1 |
| X4m1b: chart removal/cleanup lifecycle | Remove one stably identified chart and clean only orphaned drawing, chart, relationship, and dependent parts; preserve shared drawings/resources and refuse ambiguous ownership. | X3, X4m1, X4m1a |
| X4m2: richer chart lifecycle exposure | Expose chart enumerate/create/update/remove and supported options through shared help, batch, dump/replay, typed lifecycle/cleanup receipts, and separate preview-versus-authoring support reporting. | X4a2, X4m1, X4m1a, X4m1b |
| X4n: dashboard capstone | A fresh agent creates, recalculates, validates, dumps/replays, and previews a dashboard containing a picture, pivot, slicer, sparkline, and chart. | X4f2, X4h2, X4i2, X4j2, X4m2, X5h |

Engine hardening may proceed beside X4a1/X4a2. Only the corresponding exposure
waits for both the hardened engine slice and common façade receipt envelope.
Each exposure slice supplies its own typed receipt payload. Sorting,
structured import, and formula verification follow the same layering.

The workbook engine already has row/column insertion and deletion, defined-name
adjustment, merge/unmerge, AutoFilter creation/removal, and several sidecar
relocations. Structural insertion currently materializes shared formulas but
copies ordinary cell-formula text unchanged, so X6a1 owns a new syntax-aware
cell-formula rewrite kernel while X6a1n separately audits the existing
defined-name adjustment path. The remaining X6 and X7 slices audit and harden
existing code rather than replacing it wholesale. The axis-specific rows make
partial coverage and review scope visible. AutoFilter structural relocation
belongs only to X7d2a-X7d2e: until the matching integration slice lands, X6
operations fail closed when an affected filter would need relocation.

| Slice | Acceptance boundary | Depends on |
| --- | --- | --- |
| X5a: bounded row-sort engine | Add a deterministic public workbook sort operation with formula/reference and cancellation tests. | X3 |
| X5b: row-sort exposure | Expose X5a through the shared registry, dump/replay, capability help, and CLI acceptance. | X4a2, X5a |
| X5c: CSV/TSV import engine | Add bounded UTF-8 CSV/TSV decoding, delimiter selection, start-cell placement, deterministic type inference, and atomic grid-limit failure behind a typed import API; keep host file/stdin I/O outside the engine. | X3 |
| X5d1: CSV/TSV base import exposure | Accept exactly one file or stdin source, select CSV/TSV explicitly or by a deterministic default, and expose start-cell and inference controls with help, validation, CLI acceptance, and replayable resulting workbook state. | X4a2, X5c |
| X5d2: CSV/TSV header enhancement | Add explicit `--header` by applying the proven AutoFilter lifecycle plus freeze-header behavior, without delaying the independently useful base import command. | X4p2, X5d1, X7e1 |
| X5e0a: array-formula authoring engine | Add bounded create/update/readback for one array-formula master and its exact rectangular range with overlap, shared-formula, merged-cell, grid, cache, and atomic-clear semantics; never write independent formulas into array slaves. | X3 |
| X5e0b: array-formula authoring exposure | Expose array-formula add/set/readback through cell/range get, shared help, create/batch, dump/replay, and typed master/range/cache receipts with native/Wasm acceptance. | X4a2, X5e0a |
| X5e: formula verification engine | Reuse the typed evaluator for bounded one-cell calculation and workbook formula-master scans with cancellation, deterministic findings, and explicit shared/array-slave residuals. | X3 |
| X5f1: calc/lint read-result schemas | Define and test bounded typed calculation values, lint findings, source/cache provenance, and unsupported/shared/array residuals; distinguish a missing cache from an empty result. | X5e |
| X5f2: calc/lint exposure | Add read-only `office calc` and `office lint` using X5f1's schemas; these read-only commands do not depend on mutation receipts. | X5f1 |
| X5g: cache-refresh transaction | Define and implement source-pinned cache refresh into a separate output, preserving formula text/metadata, writing only proven master results, and reporting every unrefreshed shared/array slave. | X5e |
| X5h: cache-refresh exposure | Expose explicit recalculation/cache refresh with dry-run, deterministic receipts, validation, and readback rather than silently recalculating unrelated mutations. | X4a2, X5g |
| X8a1: table lifecycle audit and hardening | Audit ordinary worksheet-table creation and add bounded typed update/remove with stable identity, reference cleanup, and round-trip validation. | X3 |
| X8a2: table lifecycle exposure | Expose table enumerate/create/update/remove through shared help, batch, dump/replay, and feature-specific receipts. | X4a2, X8a1 |
| X8b1: data-validation lifecycle audit and hardening | Audit existing validation creation and add bounded enumerate/update/remove with formula, range, identity, and overlap rules. | X3 |
| X8b2: data-validation lifecycle exposure | Expose validation enumerate/create/update/remove through shared help, batch, dump/replay, and feature-specific receipts. | X4a2, X8b1 |
| X8c1: conditional-format lifecycle audit and hardening | Audit existing conditional-format creation and add bounded enumerate/update/remove with rule identity, priority, formula, and differential-style cleanup. | X3 |
| X8c2: conditional-format lifecycle exposure | Expose conditional-format enumerate/create/update/remove through shared help, batch, dump/replay, and feature-specific receipts. | X4a2, X8c1 |
| X8d1: worksheet page-break lifecycle audit and hardening | Audit row/column page-break support and complete bounded enumerate/create/remove with valid ids, limits, and round-trip fidelity. | X3 |
| X8d2: worksheet page-break exposure | Expose row/column page-break enumerate/create/remove through shared help, batch, dump/replay, and feature-specific receipts. | X4a2, X8d1 |
| X9a1: workbook document-property engine | Inventory and add lifecycle for exactly the OfficeCLI-addressable core keys `title`, `author` (`creator` alias), `subject`, `description`, `keywords`, `category`, `lastModifiedBy`, and `revisionNumber`, with `created`/`modified` read-only, plus mutable `extended.template`, `extended.manager`, and `extended.company`. Read back `extended.application`, `extended.applicationVersion`, `extended.pages`, `extended.words`, `extended.characters`, `extended.lines`, `extended.paragraphs`, and `extended.totalTime` without making them mutable. Preserve unrelated core/app/custom content and report every unsupported or application-derived form. | A5, X3 |
| X9a2: workbook document-property exposure | Expose X9a1 through workbook get/query, create/batch, shared help, and property-specific receipts. Typed semantic dump/replay carries `title`, `author`, `subject`, `description`, `keywords`, `category`, `revisionNumber`, `extended.template`, `extended.manager`, and `extended.company`; it reports `lastModifiedBy`, `created`, `modified`, and the eight read-only extended values as save/application-managed residuals. Exact whole-part raw replay remains available without claiming a typed user-custom-property surface. | A5, X4a2, X9a1 |
| X9b1: workbook date-system hardening | Preserve and surface `date1904`; define fresh-workbook selection and a fail-closed existing-workbook switch policy that distinguishes serial-preserving from interpreted-date-preserving conversion and reports formula/ambiguous-numeric residuals. | X3, X5e |
| X9b2: workbook date-system exposure | Expose X9b1 through typed readback, create/batch, help, dump/replay, and receipts that state the selected conversion policy and every unconverted residual. | X4a2, X9b1 |
| X9c1: calculation-settings state | Inventory and author the bounded workbook calculation-property subset (mode/id/iteration/full-calc flags) without claiming that formula caches were evaluated or refreshed. | X3, X5f1 |
| X9c2: calculation-settings exposure | Expose X9c1 through typed get/create/batch/help/dump/replay while keeping settings provenance separate from X5h evaluator/cache-refresh evidence. | X4a2, X9c1 |
| X9d1: workbook active/first-sheet state hardening | Add stable identity-based readback and mutation for OfficeCLI's `activeTab` and `firstSheet` workbook-view state, with index, visibility, reorder, and at-least-one-visible-sheet invariants. | X3, X4o2, X4o5 |
| X9d2: workbook active/first-sheet exposure | Expose `activeTab` and `firstSheet` through shared get/create/batch/help/dump/replay with deterministic identity-based receipts that distinguish view reconciliation from X4o6 visibility mutation. | X4a2, X4o6, X9d1 |
| X9e1: worksheet-view state hardening | Inventory and mutate a bounded view subset covering RTL, zoom, normal/page-break/page-layout mode, gridlines, and headings; consume X4p1 for pane state while preserving unsupported selection extensions. | X3, X4p1 |
| X9e2: worksheet-view state exposure | Expose X9e1 per stable sheet/view identity through get/create/batch/help/dump/replay and feature-specific receipts. | X4a2, X9e1 |
| X9f1: workbook behavior-property hardening | Inventory and reconcile OfficeCLI's remaining `workbookPr` behavior surface: typed readback for `backupFile`, `codeName`, `dateCompatibility`, `filterPrivacy`, and `showObjects`; bounded set/clear only where the installed contract proves it; preservation of unknown attributes; and explicit separation of object-display policy from worksheet view state or drawing deletion. | X3, X9b1 |
| X9f2: workbook behavior-property exposure | Expose the proven X9f1 subset through workbook get/query, create/batch where mutable, shared help, receipts, and guarded dump/replay with truthful per-field mutability and native/Wasm acceptance. | X4a2, X9f1 |
| X6a1: cell-formula relocation kernel | Add a bounded syntax-aware rewrite kernel for ordinary, shared-master, and array-master cell formulas with relative/absolute A1 semantics, sheet qualification, deterministic residuals, and proof that structural edits no longer copy affected formula text unchanged. | X3, X5e0a |
| X6a1n: defined-name relocation audit | Audit and harden the existing workbook/sheet defined-name adjustment path with scope-aware syntax evidence, bounds, and typed residuals for every unsupported expression. | X3, X4c1 |
| X6a2: structured/chart reference rewrite | Extend X6a1/X6a1n to table structured references and supported chart-series ranges with stable table identity and typed unsupported residuals. | X6a1, X6a1n, X4m1, X8a1 |
| X6a3: validation/format reference rewrite | Extend X6a1/X6a1n to data-validation and conditional-format formulas plus the remaining explicitly supported A1-bearing records. | X6a1, X6a1n, X8b1, X8c1 |
| X6b1a: row grid-sidecar audit | Inventory and harden existing row relocation for merges, row dimensions, styles, hidden/outline state, and row page breaks under explicit overlap/refusal rules. | X4q1, X4r1, X6a1, X6a1n, X8d1 |
| X6b1b: column grid-sidecar audit | Inventory and harden existing column relocation for merges, column dimensions, styles, hidden/outline state, and column page breaks under explicit overlap/refusal rules. | X4q1, X4r2, X6a1, X6a1n, X8d1 |
| X6b2a: row structured-sidecar relocation | Relocate or reject affected tables, validations, and conditional formats under stable identity, cleanup, and collision rules; AutoFilters are explicitly excluded. | X6a2, X6a3, X6b1a, X8a1, X8b1, X8c1 |
| X6b2b: column structured-sidecar relocation | Relocate or reject affected tables, validations, and conditional formats under stable identity, cleanup, and collision rules; AutoFilters are explicitly excluded. | X6a2, X6a3, X6b1b, X8a1, X8b1, X8c1 |
| X6b3a: row linked-sidecar relocation | Audit and harden row relocation for hyperlinks and comments under stable object identity and bounded copy/cleanup rules. | X6b1a, X4b1, X4d1 |
| X6b3b: column linked-sidecar relocation | Audit and harden column relocation for hyperlinks and comments under stable object identity and bounded copy/cleanup rules. | X6b1b, X4b1, X4d1 |
| X6b4a: row drawing-sidecar relocation | Audit and harden row relocation for pictures, shapes, and other supported drawings under stable relationship/object identity and bounded copy rules. | X6b1a, X4f1, X4g1 |
| X6b4b: column drawing-sidecar relocation | Audit and harden column relocation for pictures, shapes, and other supported drawings under stable relationship/object identity and bounded copy rules. | X6b1b, X4f1, X4g1 |
| X6c1: row-insertion hardening | Prove and harden the existing bounded row insertion path with all applicable rewrites/sidecars, grid-limit and overlap checks, typed readback, and atomic failure. | X6a2, X6a3, X6b2a, X6b3a, X6b4a |
| X6c2: column-insertion hardening | Prove and harden the existing bounded column insertion path with all applicable rewrites/sidecars, grid-limit and overlap checks, typed readback, and atomic failure. | X6a2, X6a3, X6b2b, X6b3b, X6b4b |
| X6d1: row-deletion hardening | Prove and harden the existing bounded row deletion path with explicit dangling-reference policy, applicable cleanup/relocation, typed readback, and atomic failure. | X6a2, X6a3, X6b2a, X6b3a, X6b4a |
| X6d2: column-deletion hardening | Prove and harden the existing bounded column deletion path with explicit dangling-reference policy, applicable cleanup/relocation, typed readback, and atomic failure. | X6a2, X6a3, X6b2b, X6b3b, X6b4b |
| X6e1: row-move engine | Move addressed row ranges with source/destination preconditions, overlap rules, formula/reference rewriting, sidecar relocation, and preservation evidence. | X6c1, X6d1 |
| X6e2: column-move engine | Move addressed column ranges with source/destination preconditions, overlap rules, formula/reference rewriting, sidecar relocation, and preservation evidence. | X6c2, X6d2 |
| X6f1: row-clone engine | Clone addressed row ranges with explicit relative/absolute-reference semantics, collision-safe sidecar identity, bounded resource copying, and preservation evidence. | X6c1, X6d1 |
| X6f2: column-clone engine | Clone addressed column ranges with explicit relative/absolute-reference semantics, collision-safe sidecar identity, bounded resource copying, and preservation evidence. | X6c2, X6d2 |
| X6h1: partial-grid shift contract/kernel | Define and prove a bounded rectangular cell-shift kernel with source/destination and overlap rules, grid-edge failure, formula/name rewrite semantics, sidecar intersection policy, stable identity, and typed residuals; do not inherit OfficeCLI's known unadjusted-formula/sidecar behavior. | X6a2, X6a3, X6b2a, X6b2b, X6b3a, X6b3b, X6b4a, X6b4b |
| X6h2: shift-right insertion engine | Insert an addressed blank rectangle by shifting affected row segments right through X6h1, with collision/grid limits, atomic failure, and round-trip preservation evidence. | X6c2, X6h1 |
| X6h3: shift-down insertion engine | Insert an addressed blank rectangle by shifting affected column segments down through X6h1, with collision/grid limits, atomic failure, and round-trip preservation evidence. | X6c1, X6h1 |
| X6h4: shift-left deletion engine | Delete an addressed rectangle and shift the remaining row segments left, applying explicit dangling-reference/sidecar cleanup rules and preserving unaffected cells. | X6d2, X6h1 |
| X6h5: shift-up deletion engine | Delete an addressed rectangle and shift the remaining column segments up, applying explicit dangling-reference/sidecar cleanup rules and preserving unaffected cells. | X6d1, X6h1 |
| X6h6: cell-insert shift exposure | Expose shift-right and shift-down insertion through shared help, batch, dump/replay, typed readback, and footprint/residual receipts. | X4a2, X6h2, X6h3 |
| X6h7: cell-delete shift exposure | Expose shift-left and shift-up deletion independently with cleanup/readback receipts, deterministic replay, and native/Wasm acceptance. | X4a2, X6h4, X6h5 |
| X6g1: row-insert exposure | Expose row insertion through the shared registry, help, dump/replay, and feature-specific receipts with native/Wasm acceptance. | X4a2, X6c1 |
| X6g2: column-insert exposure | Expose column insertion independently with typed readback, footprint receipts, and deterministic replay. | X4a2, X6c2 |
| X6g3: row-delete exposure | Expose row deletion independently with dangling-reference/readback receipts and deterministic replay. | X4a2, X6d1 |
| X6g4: column-delete exposure | Expose column deletion independently with dangling-reference/readback receipts and deterministic replay. | X4a2, X6d2 |
| X6g5: row-move exposure | Expose row move independently with source/destination preconditions, footprint receipts, and deterministic replay. | X4a2, X6e1 |
| X6g6: column-move exposure | Expose column move independently with source/destination preconditions, footprint receipts, and deterministic replay. | X4a2, X6e2 |
| X6g7: row-clone exposure | Expose row clone independently with copy/resource receipts, collision reporting, and deterministic replay. | X4a2, X6f1 |
| X6g8: column-clone exposure | Expose column clone independently with copy/resource receipts, collision reporting, and deterministic replay. | X4a2, X6f2 |
| X7a: unmerge audit and hardening | Audit the existing merge/unmerge implementation, add stable merged-range enumeration, and prove bounded unmerge with explicit retained-cell/value/style semantics and round-trip validation. | X3 |
| X7b: merge/unmerge exposure | Expose merge and unmerge lifecycle through the shared registry, help, dump/replay, and feature-specific receipts. | X4a2, X7a |
| X7c: AutoFilter criteria/readback | Define a bounded typed criteria grammar and enumerate filter range, per-column criteria, sort/filter state, and unsupported residuals without evaluating hidden rows implicitly. | X3 |
| X7d1: AutoFilter lifecycle audit and hardening | Audit the existing create/remove path and complete validated create/update/clear with stable identity, cleanup, round-trip fidelity, and atomic failure, excluding structural row/column relocation. | X7c |
| X7d2a: AutoFilter relocation kernel | Define and prove the bounded filter-range/criteria relocation kernel, overlap/collision policy, stable identity, and typed residuals independently of any one structural operation. | X7d1 |
| X7d2b: row insert/delete integration | Integrate X7d2a with row insertion and deletion, replacing the matching fail-closed path and proving round-trip range/criteria results. | X6c1, X6d1, X7d2a |
| X7d2c: column insert/delete integration | Integrate X7d2a with column insertion and deletion, replacing the matching fail-closed path and proving round-trip range/criteria results. | X6c2, X6d2, X7d2a |
| X7d2d: row move/clone integration | Integrate X7d2a with row move and clone under explicit source/destination, overlap, and copied-filter identity rules. | X6e1, X6f1, X7d2a |
| X7d2e: column move/clone integration | Integrate X7d2a with column move and clone under explicit source/destination, overlap, and copied-filter identity rules. | X6e2, X6f2, X7d2a |
| X7e1: AutoFilter lifecycle exposure | Expose X7c/X7d1 create/update/clear through shared help, batch, dump/replay, and feature-specific receipts. | X4a2, X7d1 |
| X7e2a: row insert/delete relocation exposure | Extend row insert/delete receipts and replay with X7d2b filter-relocation results and residuals. | X6g1, X6g3, X7d2b, X7e1 |
| X7e2b: column insert/delete relocation exposure | Extend column insert/delete receipts and replay with X7d2c filter-relocation results and residuals. | X6g2, X6g4, X7d2c, X7e1 |
| X7e2c: row move/clone relocation exposure | Extend row move/clone receipts and replay with X7d2d filter-relocation results and residuals. | X6g5, X6g7, X7d2d, X7e1 |
| X7e2d: column move/clone relocation exposure | Extend column move/clone receipts and replay with X7d2e filter-relocation results and residuals. | X6g6, X6g8, X7d2e, X7e1 |

### Path-scoped dump parity

OfficeCLI already accepts a subtree path when producing replayable scripts, so
selection itself is parity work. Dependency-closed, standalone extraction is a
separate differentiator below.

| Slice | Acceptance boundary | Depends on |
| --- | --- | --- |
| R2a: scoped-dump contract | Define supported canonical selectors, ordering, provenance, sibling-omission rules, and residuals without weakening R1's whole-document fixpoint. | A3, R1 |
| R2b: DOCX subtree dump | Support body, paragraph, table, theme, settings, numbering, and styles scopes with explicit dependent-resource and unsupported-content residuals. | R2a |
| R2c: XLSX sheet dump | Support workbook and sheet scopes while disclosing workbook-global dependencies and every omitted sibling resource. | R2a |
| R2d: scoped-dump capstone | Prove deterministic selected dump, replay into a compatible destination, help discovery, and no accidental sibling capture for both formats. | R2b, R2c |

### Visual and semantic QA

| Slice | Acceptance boundary | Depends on |
| --- | --- | --- |
| Q1: addressed issue contract | Add stable paths, severity, rule ids, and repair hints without changing validator truth. | V1 |
| Q2: DOCX semantic findings | Detect missing alt text, leaked placeholders, and invalid heading hierarchy with bounded scans. | Q1 |
| Q3: XLSX semantic findings | Detect missing cached formula values, empty sheets, and bounded overflow heuristics; reuse X5f2 formula findings and existing `office.xlsx.formula_error_value` records instead of duplicating evaluation. | Q1, X5f2 |
| Q4: preview coverage manifest | Report which document/chart features rendered, degraded, or became placeholders. | P1 |
| Q5: static preview depth | Expand chart SVG coverage and DOCX print CSS while retaining deterministic self-contained HTML. | Q4 |
| Q6: optional screenshot adapter | Add PNG/contact-sheet production as a separate host adapter; keep the portable core free of browser dependencies. | Q4 |
| Q7: QA capstone | Fresh agent previews, consumes addressed findings, repairs missing alt text, heading hierarchy, leaked placeholders, and formula caches through the same advertised operations, then verifies the repaired output. | Q2, Q3, Q5, N2b, W6d, WP4, X5h |

### Office-to-PDF export parity

OfficeCLI already exposes PDF view/export through an exporter backend. Command
parity for both in-scope formats therefore belongs in the main ledger; only a
portable host-free backend is a differentiator.

| Slice | Acceptance boundary | Depends on |
| --- | --- | --- |
| E1a: PDF backend contract | Define one bounded export/view adapter contract with atomic publication, backend availability/version/provenance, cancellation, output/page limits, and typed layout/degradation residuals shared by DOCX and XLSX. | A4, P1, Q4 |
| E1b: DOCX-to-PDF export | Add explicit DOCX `office export ... --format pdf` and the corresponding view workflow through E1a; report unsupported content and never claim Word-identical pagination from a weaker backend. | E1a, Q5 |
| E1c: XLSX-to-PDF export | Add workbook/sheet/range PDF export and view through E1a with explicit print-area, page-layout, hidden-sheet, scaling, and multi-sheet ordering semantics plus backend-specific fidelity evidence. | E1a, X4l1, X4o6, X9e1 |
| E1d: cross-format PDF capstone | Prove installed-help discovery, deterministic selection, atomic failure, provenance, resource ceilings, and truthful preview-versus-PDF differences for both DOCX and XLSX. | E1b, E1c |

### Beyond-parity differentiators and delivery

| Slice | Acceptance boundary | Depends on |
| --- | --- | --- |
| B1: semantic `office diff` | Report a bounded typed read-only comparison of path-addressed before/after content plus changed/added/removed/untouched package impact; it consumes no mutation receipt contract. | N4, X3 |
| B2: `office plan`/`apply` | Bind planned operations to the source SHA-256 and expected hits; dry-run and conflict detection share the apply pipeline. | B1 |
| B3: dependency-closed subtree bundle | Extend R2 into a self-contained replay unit that carries every referenced style, numbering definition, media asset, and relationship—or reports a typed residual—and prove replay into an empty package. | R2d |
| B4: portable host-free DOCX-to-PDF backend | Give E1b a deterministic MoonBit-only sandbox/backend under explicit rendering/resource limits, so DOCX PDF export no longer depends on Word, a browser, or another host renderer. | E1b, Q5, B5 |
| B5: publish the hostile-file contract ([#76](https://github.com/moonbitlang/office.mbt/issues/76)) | Document and test one user-facing resource/sandbox policy across both formats and targets. | S1 may proceed independently |
| B6: worksheet clone engine | Go beyond OfficeCLI's explicit whole-sheet copy refusal: clone one stably identified worksheet with collision-free name/part/relationship ids, explicit formula/name/drawing-sidecar policy, bounded size, and atomic failure. | X3, X4o2 |
| B7: worksheet clone exposure | Expose B6 through shared get/batch/help/dump/replay with typed source/clone identities, copied/resource/residual receipts, and native/Wasm acceptance without presenting clone as OfficeCLI parity. | X4a2, B6 |
| B8: selected-sheet state engine | Go beyond OfficeCLI's `activeTab`/`firstSheet` surface with stable typed multi-sheet selection state, integrating X4o5 visibility, X9d1 workbook-view identity, reorder/clone effects, and at-least-one-visible-sheet rules. | B6, X4o5, X9d1 |
| B9: selected-sheet exposure | Expose B8 through get/create/batch/help/dump/replay with deterministic identity-based selection receipts and native/Wasm acceptance, explicitly labeled as a differentiator. | B8, X4a2, X9d2 |
| B10: typed custom-property engine | Go beyond OfficeCLI, which has no typed user-defined custom-property lifecycle and relies on whole-part raw carriage where available, with one shared DOCX/XLSX engine that inventories, adds, updates, and removes bounded `string`, `bool`, signed-32-bit integer, finite-double, and UTC-date values; enforce case-insensitive name uniqueness plus format-id/pid uniqueness, preserve unsupported VT forms, and never coerce residuals. | A4, D1, WDP3, X3, X9a1 |
| B11: typed custom-property exposure | Expose B10 through shared help, create/batch, typed readback, feature-specific receipts, and lossless semantic dump/replay while preserving unrelated properties and clearly labeling the surface as a differentiator rather than OfficeCLI parity. | A2, R1, WDP4, X4a2, X9a2, B10 |
| L1: prebuilt distribution | Publish reproducible native and Wasm artifacts plus a one-line installer after the task-level capability gates are stable. | F1b |
| L2: thin language wrappers | Generate Python/Node wrappers from the same capability schemas; do not fork command semantics. | L1 |

MCP, resident mode, and live watch/selection remain optional adoption work after
these task-level gaps close. OLE, SmartArt, and diagrams require demonstrated
workflow demand and their own reviewed plans; they are not numerical-parity
targets.

## D1 preservation contract

`moonbitlang/office-lib/docx` promotes the existing byte-span DOCX machinery into the
bounded A4 transaction boundary:

- sessions have no public constructor: only `transact_docx` can combine its
  private bounded archive with the opaque transaction budget, and annotation
  planners reuse that archive without inflating the ZIP again;
- transaction identifiers, validators, and mutation callbacks receive
  independently mutable archive forks, but entry payloads are visible only as
  read-only views over immutable archive-owned bytes;
- every offset-bearing plan pins the exact immutable source-part bytes, so
  plans built for a stale document fail before candidate allocation;
- plan adoption is atomic and rejects unpinned sources, conflicting pins,
  overlaps, invalid ranges, unsupported encodings, malformed XML, duplicate
  entries, and missing parts;
- all span coordinates remain relative to the original source parts, and
  composable plans expose the exact sorted preservation manifest;
- every plan receives an overflow-safe preflight for archive/manifest/name and
  expanded-size limits, XML-token cardinality, and the combined replacement,
  added-part, and edited-payload working-memory ceiling before materialization;
  added-part names are bounded before canonical-path parsing or diagnostic
  construction, and final edited-part XML validation charges one aggregate
  parser budget across the complete composed plan rather than resetting a
  per-part allowance; strict source normalization and strict/tolerant entity
  decoding operate over borrowed ranges and allocate one exactly sized retained
  token, while the annotation scanner skips irrelevant attributes and bounds
  the values it consumes before decoding, keeping transient buffers inside the
  transaction working reserve;
- strict OPC validation and the archive-backed annotation index each charge one
  cumulative XML budget across package parts before UTF-8 decode and DOM
  allocation, including inherited namespace bindings before scope snapshots;
  this bounds sibling-dense, namespace-heavy, and many-part inputs rather than
  granting every part a fresh parser allowance; annotation verification,
  scanner paths, anchors, and degraded fallbacks additionally share one bounded
  derived-path counter, charged before allocation and against the cumulative XML
  character budget; OPC maps reject duplicate normalized content-type keys and
  every relationship scope rejects missing or duplicate ids; the unique root
  `officeDocument` relationship and the unique comments/commentsExtended and
  footnotes/endnotes relationships are authoritative for both Transitional and
  Strict namespaces, so conventional-path decoys cannot be validated in place
  of relocated parts;
- reply and resolution paraId collision scans reuse the session's cumulative
  XML budget across the main relationship graph, including wired but
  section-unreferenced header, footer, and note stories; the candidate gate
  separately requires every reachable story paragraph id to be globally unique,
  and relationship-reachable stories that have no public projection path still
  participate in comment-marker identity validation without producing public
  anchors;
- comment bodies are structurally preflighted before derived trees or reply
  paragraph ids are allocated, then serialized only after an escape-aware exact
  UTF-8 sizing pass; the transaction grants a fragment at most one eighth of
  its splice allowance;
- a session permits either one semantic comment operation or composable generic
  pinned plans because identities, threading, and byte spans resolve against
  its immutable source snapshot; mixing the modes in either order fails before
  adoption, and a bounded candidate annotation gate rejects duplicate, empty,
  or ambiguous identities by inspecting parsed definitions, markers, paraIds,
  and commentEx records rather than diagnostic prose;
- annotation construction buckets each story's markers and projection spans
  once, pairs ranges with an indexed FIFO, and attaches references with a
  monotonic scan; open-range ordinals and rollback checkpoints are maintained
  during that scan, while fixed-width anchor merges avoid comparison sorting;
  parsed projection paths are preindexed, and story-level marker locations use
  monotonic sweeps instead of repeated tree/path searches, keeping annotation
  indexing linear in scanned XML plus emitted annotations; diagnostics are
  set-deduplicated and capped at 256 messages of 512 characters, including an
  explicit omission notice;
- a true no-op explicitly reuses the transaction's exact input buffer, while a
  real edit serializes through the transaction's candidate-size ceiling;
- untouched ZIP local records and producer metadata flow through the
  preservation-aware writer, while the A4 preservation report independently
  enforces that only declared part payloads changed; and
- source and candidate packages first pass the `office-docx-bounded` identifier,
  whose cumulative XML limits cover every part inspected by the generic Office
  detector; candidates then pass independent portable Office detection and the
  strict archive-backed DOCX package validator before atomic publication;
  validator findings and messages are bounded as they are produced, and
  attacker-derived XML diagnostics are truncated before joining.

D1 is an SDK foundation, not a newly advertised CLI command. No partial command
record is added to the A2 registry: its existing raw mutation records already
advertise `office.transaction/2`, whose `preservation` member is the
authoritative changed/added/removed/untouched report used by D1.

## D2 DOCX read contract

The unified CLI now advertises `outline`, `get`, `text`, and `query` only after
their end-to-end implementations are present:

- one async bounded file read and one limited ZIP snapshot feed a cumulative
  XML budget and a single annotated DOCX projection;
- body, headers, footers, footnotes, endnotes, comments, nested tables,
  hyperlinks, and images share canonical `/docx/...` paths in deterministic
  story/document order;
- unique note/comment ids produce stable selector paths; all positional
  descendants are explicitly snapshot-relative, and duplicate/missing ids
  degrade with bounded diagnostics rather than false stability; annotation
  metadata paths are rewritten through the same emitted-root index so they
  resolve when fed back to the CLI;
- `text` and `query` expose exact bounded-scan totals plus deterministic
  offset/limit pagination; query accepts only declared literal predicates and
  never interprets regular expressions or arbitrary expressions;
- package bytes, ZIP entries and expansion, XML source/tokens/materialization,
  projection nodes, scanned text, result counts, and successful command output all
  have explicit ceilings and stable resource-limit failures; OPC parser guards
  retain typed status independently of attacker-controlled diagnostic text;
  and
- every machine result is wrapped in `office.output/1` and carries one of
  `office.docx.outline/1`, `office.docx.element/1`, `office.docx.text/1`, or
  `office.docx.query/1`, while the capability registry declares every required
  and optional field those payloads emit.

See [office-docx-read.md](office-docx-read.md) for the command and schema
contract.

## X1 XLSX read boundary

The XLSX SDK now has one fail-closed policy for every package ingestion path:

- opaque `ReadLimits` values jointly bound compressed package bytes, entry
  count, each inflated entry, aggregate inflation, preserved source records,
  each logically decoded OOXML XML part regardless of its filename suffix,
  aggregate decoded XML, markup tokens, concrete worksheet cells, retained
  row/column dimensions, and encrypted-package password-KDF iterations;
- byte reads inflate only through `zip.read_limited`, while the public
  archive-backed path accepts only pristine non-forgeable bounded provenance
  at least as strict as its declared policy; compatibility reads, constructed
  archives, mutations, and more loosely bounded archives fail before parsing;
- parser logic consumes the already-inflated archive directly, so callers that
  hold a qualified bounded archive do not pay for a second decompression pass;
  every entry's inflated bytes must also match its declared ZIP CRC before
  parsing;
- async readers stop at the compressed package ceiling, file reads verify a
  regular file and size before allocation and reject size changes, and
  cancellation remains observable rather than being rewritten as an XLSX
  parse failure;
- encrypted packages apply the same ceiling before CFB processing and again to
  the decrypted ZIP; physical-sector-derived limits, cycle detection, and
  validated AES/KDF parameters bound CFB and password work, and the verified
  password result lets the read path perform exactly one bounded ZIP inflation;
  resource exhaustion remains distinct from wrong passwords and malformed
  workbook structure;
- OOXML package validation reuses the same archive boundary, returning a stable
  finding for an unreadable ZIP while retaining typed resource failures; and
- native and Wasm adversarial coverage includes package, entry-count,
  per-entry, aggregate, preserved-source, XML-part, forged-declaration,
  relationship-relocated XML, CRC corruption, CFB cycles, KDF work,
  provenance, mutation, async-reader, and encrypted-package cases.

X1 changes the SDK boundary only and introduces no C stubs.

## X2 XLSX read contract

The unified CLI now advertises XLSX support for `outline`, `get`, `text`, and
`query` only after their end-to-end implementations are present:

- one `moonbitlang/core/async` bounded file read, validated format dispatch, and one
  limited ZIP snapshot feed the provenance-checked archive-backed XLSX parser;
- workbook, name-keyed sheet, cell, and normalized range selectors resolve to
  canonical `/xlsx/...` paths; positional sheet input is canonicalized to a
  stable name path, while coordinate paths remain explicitly
  snapshot-relative;
- outline reports tab order, active sheet, worksheet/chart-sheet state, used
  ranges, feature counts, defined names, and effective limits; `get` returns
  typed raw/formatted/formula values plus effective styles;
- `text` and `query` scan in tab/row/column order and expose exact bounded-scan
  totals plus deterministic pagination; formulas without cached display values
  remain visible through an `=FORMULA` text fallback;
- query accepts only declared `cell[...]` predicates for type, formula,
  literal string, and finite numeric comparisons; substring predicates compile
  once to linear KMP matchers under an explicit command-wide work ceiling;
- package bytes, ZIP entries and expansion, XML parts, scan rectangles and
  visited cells, per-value and aggregate strings, metadata, predicates,
  predicate work, retained results, and successful output all have explicit
  ceilings with stable XLSX resource failures; and
- every machine result is wrapped in `office.output/1` and carries one of
  `office.xlsx.outline/1`, `office.xlsx.element/1`, `office.xlsx.text/1`, or
  `office.xlsx.query/1`; capability records expose separate DOCX and XLSX
  variants with the exact result schemas.

Native and Wasm tests exercise the same async filesystem and package dispatch
paths, with Cram coverage for the public schema, canonical selectors,
pagination, query predicates, and cross-format mismatch failures. See
[office-xlsx-read.md](office-xlsx-read.md) for the complete contract.

## X3 XLSX creation and batch contract

The unified CLI now exposes `office create xlsx` and `office batch` on one
strict spreadsheet mutation engine:

- fresh workbooks and updates both serialize under the Office transaction's
  candidate-package and live-materialization ceilings, pass portable OPC plus
  bounded XLSX validation, and publish atomically through async filesystem I/O;
- creation is no-replace by default, supports explicit overwrite and dry-run,
  and reports a null source plus explicit overwrite-baseline evidence in
  `office.transaction/2`;
- encoded `xlsx.batch/1` scripts are bounded before UTF-8 and JSON parsing,
  retain one opaque plan with operation/resource statistics, and normalize
  application failures with the exact zero-based operation index and name;
- operation count, touched cells, expanded style cells, materialized style
  records, row/column work, decoded XML, parser objects, generated archive
  bytes, package bytes, and output bytes all have explicit ceilings;
- a zero-op in-place plan reuses the exact input bytes, while a changed plan
  declares its full-rewrite behavior and exposes authoritative part-level
  preservation evidence; and
- native, Wasm, Cram, cancellation/fault, and Microsoft OpenXML SDK tests cover
  creation, mutation, dry-run, no-replace/overwrite, and failure cleanup.

The legacy `xlsx batch` command now delegates parsing and ordered application
to the same `BatchPlan`; its older command-owned atomic publisher remains at
the standalone module boundary, avoiding a dependency cycle with the unified
Office module. See [office-xlsx-mutations.md](office-xlsx-mutations.md) for the
complete command, schema, resource, and SDK contract.

## Deferred beyond major parity

- PowerPoint
- MCP and resident mode
- live browser watch/selection
- plugins and language SDK wrappers
- Word-identical portable DOCX pagination
- OLE, SmartArt, diagrams, and other low-frequency features that first require
  demonstrated workflow demand and a reviewed issue sequence
