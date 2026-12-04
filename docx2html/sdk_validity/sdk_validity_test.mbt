///|
/// Writes `bytes` to a temp file and validates it with the Microsoft
/// DocumentFormat.OpenXml SDK (via scripts/validate_docx.sh in the
/// workspace root — docx2html tests run with the member directory as cwd),
/// failing with the validator output when the package is not schema-valid.
async fn validate_docx_via_sdk(
  dir : String,
  name : String,
  bytes : Bytes,
) -> Unit {
  let path = "\{dir}/\{name}.docx"
  @afs.write_binary(path, bytes, create_mode=CreateOrTruncate) catch {
    err => fail("write \{name} failed: \{err}")
  }
  let result = @process.run(
    "bash",
    ["-lc", "../scripts/validate_docx.sh \"\{path}\""],
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  if result.exit_code != 0 {
    let out = result.stdout_text() catch { _ => "<non-utf8 stdout>" }
    let err = result.stderr_text() catch { _ => "<non-utf8 stderr>" }
    fail(
      "OpenXML SDK validation failed for \{name} (exit=\{result.exit_code})\nstdout:\n\{out}\nstderr:\n\{err}",
    )
  }
  @afs.remove(path) catch {
    _ => ()
  }
}

///|
/// Creates a fresh scratch directory. The millisecond stamp alone can
/// collide when two workspaces run this test simultaneously, so an
/// exclusive (non-recursive) mkdir retries with a suffix instead of
/// failing on EEXIST.
async fn fresh_scratch_dir() -> String {
  @afs.mkdir("_build") catch {
    _ => ()
  }
  @afs.mkdir("_build/docx_sdk_validity") catch {
    _ => ()
  }
  let stamp = @env.now()
    .to_string()
    .replace(old=":", new="_")
    .replace(old=" ", new="_")
  for attempt in 0..<100 {
    let candidate = "_build/docx_sdk_validity/\{stamp}_\{attempt}"
    let created = try {
      @afs.mkdir(candidate)
      true
    } catch {
      _ => false
    }
    if created {
      return candidate
    }
  }
  fail("could not create a fresh scratch directory")
}

///|
/// Schema-validates representative docx bytes through the real Microsoft
/// OpenXML SDK — the authoritative complement to the portable structural
/// tier behind `docx validate`. Covers the committed reader fixtures and
/// the repo's one write path (`embed_style_map`), so any packaging
/// regression in the re-zip surfaces here.
async test "docx fixtures and embed_style_map output are Microsoft OpenXML schema-valid" {
  let dir = fresh_scratch_dir()
  let single_paragraph = @afs.read_binary(
    "tests/cram/fixtures/single-paragraph.docx",
  )
  let tiny_picture = @afs.read_binary("tests/cram/fixtures/tiny-picture.docx")
  let header_footer = @afs.read_binary("tests/cram/fixtures/header-footer.docx")
  validate_docx_via_sdk(dir, "single_paragraph", single_paragraph)
  validate_docx_via_sdk(dir, "tiny_picture", tiny_picture)
  validate_docx_via_sdk(dir, "header_footer", header_footer)
  validate_docx_via_sdk(dir, "blank_document", @docx2html.new_blank_docx())
  let written = @docx2html.write_docx([
    @docx2html.paragraph(
      [@docx2html.run([@docx2html.text("Written heading")])],
      properties=@docx2html.paragraph_properties(style_id=Some("Heading2")),
    ),
    @docx2html.paragraph([
      @docx2html.run(
        [@docx2html.text("Body "), @docx2html.text("text")],
        properties=@docx2html.run_properties(is_bold=true, font_size=Some(12)),
      ),
    ]),
  ])
  validate_docx_via_sdk(dir, "written_paragraphs", written)
  // Every rPr property at once + heading + alignment: CT_RPr is an enforced
  // child sequence, and this all-flags body is what exposes ordering
  // regressions the structural tier cannot see (review finding on F1).
  let all_flags = @docx2html.write_docx([
    @docx2html.paragraph(
      [
        @docx2html.run(
          [@docx2html.text("Every flag at once")],
          properties=@docx2html.run_properties(
            is_bold=true,
            is_italic=true,
            is_underline=true,
            is_strikethrough=true,
            is_all_caps=true,
            is_small_caps=true,
            vertical_alignment=Superscript,
            font=Some("Arial"),
            font_size=Some(11),
            highlight=Some("yellow"),
          ),
        ),
      ],
      properties=@docx2html.paragraph_properties(
        style_id=Some("Heading1"),
        alignment=Some("center"),
      ),
    ),
    @docx2html.paragraph(
      [
        @docx2html.run(
          [@docx2html.text("italic with font and size")],
          properties=@docx2html.run_properties(
            is_italic=true,
            font=Some("Arial"),
            font_size=Some(14),
          ),
        ),
      ],
      properties=@docx2html.paragraph_properties(alignment=Some("distribute")),
    ),
  ])
  validate_docx_via_sdk(dir, "written_all_flags", all_flags)
  // F2: a span-heavy table (header row, gridSpan, vMerge restart +
  // synthesized continuations) through the real schema validator — CT_Tbl,
  // CT_TrPr, and CT_TcPr are enforced sequences like CT_RPr was.
  let table = @docx2html.write_docx([
    @docx2html.table([
      @docx2html.table_row(
        [
          @docx2html.table_cell([
            @docx2html.paragraph([@docx2html.run([@docx2html.text("H1")])]),
          ]),
          @docx2html.table_cell([
            @docx2html.paragraph([@docx2html.run([@docx2html.text("H2")])]),
          ]),
        ],
        is_header=true,
      ),
      @docx2html.table_row([
        @docx2html.table_cell(
          [@docx2html.paragraph([@docx2html.run([@docx2html.text("tall")])])],
          row_span=2,
        ),
        @docx2html.table_cell([
          @docx2html.paragraph([@docx2html.run([@docx2html.text("r1")])]),
        ]),
      ]),
      @docx2html.table_row([
        @docx2html.table_cell([
          @docx2html.paragraph([@docx2html.run([@docx2html.text("r2")])]),
        ]),
      ]),
      @docx2html.table_row([
        @docx2html.table_cell(
          [@docx2html.paragraph([@docx2html.run([@docx2html.text("wide")])])],
          col_span=2,
        ),
      ]),
    ]),
  ])
  validate_docx_via_sdk(dir, "written_table", table)
  // F3: ordered + unordered lists at several levels — CT_Numbering/CT_Lvl
  // are enforced sequences like CT_RPr was.
  let lists = @docx2html.write_docx([
    @docx2html.paragraph(
      [@docx2html.run([@docx2html.text("one")])],
      properties=@docx2html.paragraph_properties(
        numbering=Some(@docx2html.numbering(true, 1)),
      ),
    ),
    @docx2html.paragraph(
      [@docx2html.run([@docx2html.text("bullet")])],
      properties=@docx2html.paragraph_properties(
        numbering=Some(@docx2html.numbering(false, 3)),
      ),
    ),
    @docx2html.paragraph(
      [@docx2html.run([@docx2html.text("deep")])],
      properties=@docx2html.paragraph_properties(
        numbering=Some(@docx2html.numbering(true, 9)),
      ),
    ),
  ])
  validate_docx_via_sdk(dir, "written_lists", lists)
  // F4: hyperlinks (external rel + anchor) and an inline DrawingML picture
  // — wp:inline/pic:pic are enforced sequences and the media part, its
  // content-type default, and the r:embed relationship must all line up.
  let tiny_png = @afs.read_binary("tests/cram/fixtures/tiny-picture.docx")
  let png = @docx2html.read_docx_package(tiny_png)
  let mut image_bytes : Bytes = b""
  fn find_image(element : @docx2html.DocumentElement) -> Unit {
    match element {
      Image(image) => image_bytes = image.data
      Document(children~, ..) | Paragraph(children~, ..) | Run(children~, ..) =>
        for child in children {
          find_image(child)
        }
      _ => ()
    }
  }
  find_image(png.document)
  let media = @docx2html.write_docx([
    @docx2html.paragraph([
      @docx2html.hyperlink(
        [@docx2html.run([@docx2html.text("site")])],
        href=Some("https://example.com/x?y=1&z=2"),
      ),
      @docx2html.hyperlink(
        [@docx2html.run([@docx2html.text("go")])],
        anchor=Some("top"),
      ),
    ]),
    @docx2html.paragraph([
      @docx2html.run([
        @docx2html.image("image/png", image_bytes, alt_text=Some("dot")),
      ]),
    ]),
  ])
  validate_docx_via_sdk(dir, "written_media", media)
  let restyled = @docx2html.embed_style_map(single_paragraph, "p => h1:fresh")
  validate_docx_via_sdk(dir, "embedded_style_map", restyled)
}

///|
/// End-to-end gate for the `docx batch` surface: a script exercising every
/// batch op and run spec (styles, flags, link, list levels, spanned table,
/// inline image) must build a package the Microsoft SDK accepts. The batch
/// package's own tests pin parsing; this pins that the surface COMPOSES
/// into schema-valid OOXML (enforced-sequence regressions surface here).
async test "a full-surface docx.batch/1 script is Microsoft OpenXML schema-valid" {
  let dir = fresh_scratch_dir()
  let tiny_png = @afs.read_binary("tests/cram/fixtures/tiny-picture.docx")
  let png = @docx2html.read_docx_package(tiny_png)
  let mut image_bytes : Bytes = b""
  fn find_image(element : @docx2html.DocumentElement) -> Unit {
    match element {
      Image(image) => image_bytes = image.data
      Document(children~, ..) | Paragraph(children~, ..) | Run(children~, ..) =>
        for child in children {
          find_image(child)
        }
      _ => ()
    }
  }
  find_image(png.document)
  let script = @batch.parse_batch(
    @json.parse(
      (
        #|{
        #|  "schema": "docx.batch/1",
        #|  "ops": [
        #|    {"op": "paragraph", "params": {"text": "Title", "style": "Heading1"}},
        #|    {"op": "paragraph", "params": {"align": "center", "runs": [
        #|      {"text": "flags", "bold": true, "italic": true, "underline": true,
        #|       "strike": true, "all_caps": true, "font": "Arial", "size": 14,
        #|       "highlight": "yellow"},
        #|      {"text": "small", "small_caps": true},
        #|      {"text": "sup", "vertical": "superscript"},
        #|      {"text": "sub", "vertical": "subscript"},
        #|      {"link": {"href": "https://example.com/a?b=1&c=2", "text": "site"}},
        #|      {"link": {"anchor": "top", "target_frame": "_blank", "runs": [{"text": "up", "bold": true}]}},
        #|      {"image": {"path": "dot.png", "content_type": "image/png", "alt": "a dot"}}
        #|    ]}},
        #|    {"op": "paragraph", "params": {"text": "one", "list": {"ordered": true}}},
        #|    {"op": "paragraph", "params": {"text": "deep", "list": {"ordered": false, "level": 9}}},
        #|    {"op": "table", "params": {"header_rows": 1, "rows": [
        #|      [{"text": "H1"}, {"text": "H2"}],
        #|      [{"text": "wide", "col_span": 2}],
        #|      [{"text": "tall", "row_span": 2}, {"paragraphs": [{"text": "a"}, {"text": "b"}]}],
        #|      [{"text": "x"}]
        #|    ]}}
        #|  ]
        #|}
      ),
    ),
  )
  let body = script.build_body({ "dot.png": image_bytes })
  validate_docx_via_sdk(dir, "batch_full_surface", @docx2html.write_docx(body))
}

///|
/// D3 (#163): the office fresh-authoring path (`author_docx_bytes`) folds a
/// docx.batch/2 script — headings, styled runs, a list, a table, a footnote,
/// and a threaded comment — into a package that must be Microsoft-schema-valid,
/// not just structurally valid. Exercises the batch->writer assembly plus the
/// comment/note parts through the SDK, the authoritative oracle.
async test "office authored document is schema-valid" {
  let dir = fresh_scratch_dir()
  let script = @batch.parse_batch(
    @json.parse(
      (
        #|{"schema": "docx.batch/2", "ops": [
        #|  {"op": "paragraph", "params": {"text": "Report", "style": "Heading1"}},
        #|  {"op": "paragraph", "params": {"runs": [
        #|    {"text": "bold ", "bold": true}, {"text": "italic", "italic": true}
        #|  ]}},
        #|  {"op": "paragraph", "params": {"text": "item", "list": {"ordered": true, "level": 1}}},
        #|  {"op": "table", "params": {"rows": [[{"text": "A"}, {"text": "B"}]]}},
        #|  {"op": "paragraph", "params": {"runs": [
        #|    {"text": "cite"}, {"footnote": {"text": "a footnote"}}
        #|  ]}},
        #|  {"op": "comment", "params": {"on": 0, "text": "please revise", "author": "Ada"}}
        #|]}
      ),
    ),
  )
  let authored = @docx_impl.author_docx_bytes(script, Map([]))
  validate_docx_via_sdk(dir, "office_authored_document", authored)
}

///|
/// #95: the NEW part combinations — header/footer parts with their content
/// types, relationships and `sectPr` references, the `titlePg` and
/// `evenAndOddHeaders` flags that make the first/even variants take effect,
/// and the complex `PAGE`/`NUMPAGES` field run sequence — must be
/// Microsoft-schema-valid. `w:sectPr` and `w:rPr` are ENFORCED sequences, so
/// a misordered reference or field run is exactly the kind of defect only the
/// SDK catches; our structural validator would pass it.
async test "an authored document with header/footer stories and page fields is schema-valid" {
  let dir = fresh_scratch_dir()
  let script = @batch.parse_batch(
    @json.parse(
      (
        #|{"schema": "docx.batch/2", "ops": [
        #|  {"op": "paragraph", "params": {"text": "Report", "style": "Heading1"}},
        #|  {"op": "paragraph", "params": {"text": "body"}},
        #|  {"op": "header", "params": {"variant": "default", "text": "ACME quarterly"}},
        #|  {"op": "header", "params": {"variant": "first", "text": "Cover"}},
        #|  {"op": "header", "params": {"variant": "even", "paragraphs": [
        #|    {"align": "left", "runs": [{"text": "ACME", "bold": true}]}
        #|  ]}},
        #|  {"op": "footer", "params": {"variant": "default", "paragraphs": [
        #|    {"align": "center", "runs": [
        #|      {"text": "Page "},
        #|      {"field": {"type": "PAGE"}},
        #|      {"text": " of "},
        #|      {"field": {"type": "NUMPAGES"}}
        #|    ]}
        #|  ]}},
        #|  {"op": "comment", "params": {"on": 0, "text": "please revise", "author": "Ada"}}
        #|]}
      ),
    ),
  )
  let authored = @docx_impl.author_docx_bytes(script, Map([]))
  validate_docx_via_sdk(dir, "office_authored_stories", authored)
}

///|
/// #95 NEGATIVE CONTROL: the SDK oracle must REJECT a deliberately corrupted
/// package, otherwise a green run above proves nothing. Same document as the
/// test before, with the `sectPr` child sequence broken — the header
/// reference moved AFTER `pgSz`, which CT_SectPr's enforced order forbids and
/// which our own structural validator happily accepts.
async test "the SDK oracle rejects a misordered sectPr the structural tier accepts" {
  let dir = fresh_scratch_dir()
  let script = @batch.parse_batch(
    @json.parse(
      (
        #|{"schema": "docx.batch/2", "ops": [
        #|  {"op": "paragraph", "params": {"text": "body"}},
        #|  {"op": "header", "params": {"variant": "default", "text": "ACME quarterly"}}
        #|]}
      ),
    ),
  )
  let authored = @docx_impl.author_docx_bytes(script, Map([]))
  let archive = @mbtzip.read_all(authored)
  guard archive.get("word/document.xml") is Some(part) else {
    fail("expected document.xml")
  }
  let document = @utf8.decode(part, ignore_bom=true)
  let reference =
    #|<w:headerReference r:id="rId3" w:type="default"/>
  guard document.find(reference) is Some(_) else {
    fail("expected a header reference to corrupt; got: \{document}")
  }
  let corrupted = document
    .replace(old=reference, new="")
    .replace(
      old="<w:pgSz w:h=\"15840\" w:w=\"12240\"/>",
      new="<w:pgSz w:h=\"15840\" w:w=\"12240\"/>" + reference,
    )
  // Prove the corruption actually landed: a document that merely LOST its
  // reference would still be schema-valid, and the negative control would then
  // be vacuous.
  guard corrupted.find("/><w:headerReference") is Some(_) else {
    fail("the sectPr corruption did not apply; got: \{corrupted}")
  }
  let rebuilt = @mbtzip.Archive()
  for entry in archive.entries() {
    let name = entry.name()
    if name == "word/document.xml" {
      rebuilt.insert(name, @utf8.encode(corrupted))
    } else {
      rebuilt.insert(name, archive.get(name).unwrap())
    }
  }
  let broken = @mbtzip.write(rebuilt, preserve=true)
  // Our structural tier still accepts it: ordering inside sectPr is a SCHEMA
  // rule, not an OPC rule. That is precisely why the SDK gate exists.
  assert_eq(@opc.validate_docx_package(broken).length(), 0)
  let rejected = try {
    validate_docx_via_sdk(dir, "office_authored_stories_corrupt", broken)
    false
  } catch {
    _ => true
  }
  if !rejected {
    fail(
      "the OpenXML SDK accepted a misordered sectPr; the positive gates above prove nothing",
    )
  }
}

///|
/// Phase-2 J1: the annotated-comments CONFORMANCE fixture must be
/// Microsoft-schema-valid AND the annotation index must read it back with
/// the plan's semantics. (The tolerant-reader NEGATIVE fixtures live in
/// docx/annotation_index_wbtest.mbt and are deliberately not SDK-green.)
async test "a commented document is schema-valid and the annotation index reads it back" {
  let dir = fresh_scratch_dir()
  let document =
    #|<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    #|<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
    #|<w:body>
    #|<w:p><w:r><w:t>plain</w:t></w:r></w:p>
    #|<w:p><w:commentRangeStart w:id="0"/><w:r><w:t>first half</w:t></w:r></w:p>
    #|<w:p><w:r><w:t>second half</w:t></w:r><w:commentRangeEnd w:id="0"/><w:r><w:rPr><w:rStyle w:val="CommentReference"/></w:rPr><w:commentReference w:id="0"/></w:r></w:p>
    #|<w:p><w:r><w:commentReference w:id="1"/></w:r><w:r><w:footnoteReference w:id="2"/></w:r></w:p>
    #|<w:tbl><w:tblPr><w:tblW w:w="0" w:type="auto"/></w:tblPr><w:tblGrid><w:gridCol/></w:tblGrid><w:tr><w:tc><w:tcPr><w:tcW w:w="0" w:type="auto"/></w:tcPr><w:p><w:commentRangeStart w:id="5"/><w:r><w:t>cell</w:t></w:r><w:commentRangeEnd w:id="5"/><w:r><w:commentReference w:id="5"/></w:r></w:p></w:tc></w:tr></w:tbl>
    #|<w:sectPr><w:pgSz w:w="12240" w:h="15840"/></w:sectPr>
    #|</w:body>
    #|</w:document>
  let styles =
    #|<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
    #|<w:style w:type="paragraph" w:styleId="Normal" w:default="1"><w:name w:val="Normal"/></w:style>
    #|<w:style w:type="character" w:styleId="CommentReference"><w:name w:val="annotation reference"/></w:style>
    #|</w:styles>
  let comments =
    #|<w:comments xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml" xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" mc:Ignorable="w14">
    #|<w:comment w:id="0" w:author="Ada" w:initials="A" w:date="2026-07-11T01:00:00Z"><w:p w14:paraId="1AAA0001"><w:r><w:t>range note</w:t></w:r></w:p><w:p w14:paraId="1AAA0002"><w:r><w:t>more</w:t></w:r></w:p></w:comment>
    #|<w:comment w:id="1" w:author="Bob"><w:p w14:paraId="1BBB0001"><w:r><w:t>point note</w:t></w:r></w:p></w:comment>
    #|<w:comment w:id="3" w:author="Cid"><w:p w14:paraId="1CCC0001"><w:r><w:t>reply</w:t></w:r></w:p></w:comment>
    #|<w:comment w:id="5" w:author="Dee"><w:p><w:r><w:t>about the cell</w:t></w:r></w:p></w:comment>
    #|</w:comments>
  let extended =
    #|<w15:commentsEx xmlns:w15="http://schemas.microsoft.com/office/word/2012/wordml" xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" mc:Ignorable="w15">
    #|<w15:commentEx w15:paraId="1AAA0002" w15:done="0"/>
    #|<w15:commentEx w15:paraId="1CCC0001" w15:paraIdParent="1AAA0002" w15:done="1"/>
    #|</w15:commentsEx>
  let footnotes =
    #|<w:footnotes xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
    #|<w:footnote w:type="separator" w:id="-1"><w:p><w:r><w:separator/></w:r></w:p></w:footnote>
    #|<w:footnote w:type="continuationSeparator" w:id="0"><w:p><w:r><w:continuationSeparator/></w:r></w:p></w:footnote>
    #|<w:footnote w:id="2"><w:p><w:r><w:t>the footnote</w:t></w:r></w:p></w:footnote>
    #|</w:footnotes>
  let builder = @opc.PackageBuilder::new()
  builder.add_default(
    "rels", "application/vnd.openxmlformats-package.relationships+xml",
  )
  builder.add_default("xml", "application/xml")
  builder.add_override(
    "/word/document.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml",
  )
  builder.add_override(
    "/word/styles.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml",
  )
  builder.add_override(
    "/word/comments.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml",
  )
  builder.add_override(
    "/word/commentsExtended.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.commentsExtended+xml",
  )
  builder.add_override(
    "/word/footnotes.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.footnotes+xml",
  )
  builder.add_relationship(
    "rId1", "http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument",
    "word/document.xml",
  )
  builder.add_relationship(
    "rId1",
    "http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles",
    "styles.xml",
    source="word/document.xml",
  )
  builder.add_relationship(
    "rId2",
    "http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments",
    "comments.xml",
    source="word/document.xml",
  )
  builder.add_relationship(
    "rId3",
    "http://schemas.microsoft.com/office/2011/relationships/commentsExtended",
    "commentsExtended.xml",
    source="word/document.xml",
  )
  builder.add_relationship(
    "rId4",
    "http://schemas.openxmlformats.org/officeDocument/2006/relationships/footnotes",
    "footnotes.xml",
    source="word/document.xml",
  )
  builder.add_part("word/document.xml", @utf8.encode(document))
  builder.add_part("word/styles.xml", @utf8.encode(styles))
  builder.add_part("word/comments.xml", @utf8.encode(comments))
  builder.add_part("word/commentsExtended.xml", @utf8.encode(extended))
  builder.add_part("word/footnotes.xml", @utf8.encode(footnotes))
  let bytes = builder.build()
  validate_docx_via_sdk(dir, "commented_conformance", bytes)
  let annotated = @docx2html.read_docx_annotated(bytes)
  let index = annotated.annotations()
  debug_inspect(index.warnings(), content="[]")
  debug_inspect(index.comments().length(), content="4")
  let first = index.comments()[0]
  debug_inspect(
    first.id(),
    content=(
      #|"0"
    ),
  )
  debug_inspect(first.anchors().length(), content="1")
  debug_inspect(
    first.anchors()[0].start(),
    content=(
      #|Some("/body/p[2]")
    ),
  )
  debug_inspect(
    first.anchors()[0].references(),
    content=(
      #|["/body/p[3]/r[2]"]
    ),
  )
  // Comment 1 is a TRUE point (reference only) covering its paragraph;
  // comment 3 ranges a TABLE CELL paragraph.
  let point = index.comments()[1]
  debug_inspect(point.anchors().length(), content="1")
  debug_inspect(point.anchors()[0].start(), content="None")
  let cell_comment = index.comments()[3]
  debug_inspect(
    cell_comment.id(),
    content=(
      #|"5"
    ),
  )
  debug_inspect(
    index.covering_comment_ids("/body/tbl[1]/tr[1]/tc[1]/p[1]"),
    content=(
      #|["5"]
    ),
  )
  debug_inspect(index.footnotes().length(), content="1")
  debug_inspect(
    index.footnotes()[0].references(),
    content=(
      #|["/body/p[4]/r[2]"]
    ),
  )
  let reply = index.comments()[2]
  debug_inspect(
    reply.parent_id(),
    content=(
      #|Some("0")
    ),
  )
  debug_inspect(reply.done(), content="Some(true)")
  debug_inspect(
    index.covering_comment_ids("/body/p[2]"),
    content=(
      #|["0"]
    ),
  )
}

///|
/// Phase-2 J2: the committed cram fixture for the annotation read
/// surface. This test IS the fixture's generator: it rebuilds the bytes
/// from the reviewed XML and byte-compares against the committed file
/// (bootstrap-writing it only when absent), so the fixture can never
/// drift from what the SDK gate validated.
async test "the committed commented.docx cram fixture matches its generator" {
  let document =
    #|<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    #|<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
    #|<w:body>
    #|<w:p><w:r><w:t>plain first paragraph</w:t></w:r></w:p>
    #|<w:p><w:commentRangeStart w:id="0"/><w:r><w:t>the annotated sentence</w:t></w:r><w:commentRangeEnd w:id="0"/><w:r><w:rPr><w:rStyle w:val="CommentReference"/></w:rPr><w:commentReference w:id="0"/></w:r></w:p>
    #|<w:p><w:r><w:t>closing paragraph</w:t></w:r><w:r><w:footnoteReference w:id="2"/></w:r></w:p>
    #|<w:sectPr><w:pgSz w:w="12240" w:h="15840"/></w:sectPr>
    #|</w:body>
    #|</w:document>
  let styles =
    #|<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
    #|<w:style w:type="paragraph" w:styleId="Normal" w:default="1"><w:name w:val="Normal"/></w:style>
    #|<w:style w:type="character" w:styleId="CommentReference"><w:name w:val="annotation reference"/></w:style>
    #|</w:styles>
  let comments =
    #|<w:comments xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml" xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" mc:Ignorable="w14">
    #|<w:comment w:id="0" w:author="Ada Lovelace" w:initials="AL" w:date="2026-07-11T09:00:00Z"><w:p w14:paraId="3AAA0001"><w:r><w:t>Please cite a source here.</w:t></w:r></w:p></w:comment>
    #|<w:comment w:id="1" w:author="Grace Hopper"><w:p w14:paraId="3BBB0001"><w:r><w:t>Agreed, fixed in the next draft.</w:t></w:r></w:p></w:comment>
    #|</w:comments>
  let extended =
    #|<w15:commentsEx xmlns:w15="http://schemas.microsoft.com/office/word/2012/wordml" xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" mc:Ignorable="w15">
    #|<w15:commentEx w15:paraId="3AAA0001" w15:done="0"/>
    #|<w15:commentEx w15:paraId="3BBB0001" w15:paraIdParent="3AAA0001" w15:done="1"/>
    #|</w15:commentsEx>
  let footnotes =
    #|<w:footnotes xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
    #|<w:footnote w:type="separator" w:id="-1"><w:p><w:r><w:separator/></w:r></w:p></w:footnote>
    #|<w:footnote w:type="continuationSeparator" w:id="0"><w:p><w:r><w:continuationSeparator/></w:r></w:p></w:footnote>
    #|<w:footnote w:id="2"><w:p><w:r><w:t>See the appendix for details.</w:t></w:r></w:p></w:footnote>
    #|</w:footnotes>
  let builder = @opc.PackageBuilder::new()
  builder.add_default(
    "rels", "application/vnd.openxmlformats-package.relationships+xml",
  )
  builder.add_default("xml", "application/xml")
  builder.add_override(
    "/word/document.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml",
  )
  builder.add_override(
    "/word/styles.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml",
  )
  builder.add_override(
    "/word/comments.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml",
  )
  builder.add_override(
    "/word/commentsExtended.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.commentsExtended+xml",
  )
  builder.add_override(
    "/word/footnotes.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.footnotes+xml",
  )
  builder.add_relationship(
    "rId1", "http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument",
    "word/document.xml",
  )
  builder.add_relationship(
    "rId1",
    "http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles",
    "styles.xml",
    source="word/document.xml",
  )
  builder.add_relationship(
    "rId2",
    "http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments",
    "comments.xml",
    source="word/document.xml",
  )
  builder.add_relationship(
    "rId3",
    "http://schemas.microsoft.com/office/2011/relationships/commentsExtended",
    "commentsExtended.xml",
    source="word/document.xml",
  )
  builder.add_relationship(
    "rId4",
    "http://schemas.openxmlformats.org/officeDocument/2006/relationships/footnotes",
    "footnotes.xml",
    source="word/document.xml",
  )
  builder.add_part("word/document.xml", @utf8.encode(document))
  builder.add_part("word/styles.xml", @utf8.encode(styles))
  builder.add_part("word/comments.xml", @utf8.encode(comments))
  builder.add_part("word/commentsExtended.xml", @utf8.encode(extended))
  builder.add_part("word/footnotes.xml", @utf8.encode(footnotes))
  let bytes = builder.build()
  let dir = fresh_scratch_dir()
  validate_docx_via_sdk(dir, "commented_cram_fixture", bytes)
  let fixture_path = "tests/cram/fixtures/commented.docx"
  if @afs.exists(fixture_path) {
    let committed = @afs.read_binary(fixture_path)
    debug_inspect(committed == bytes, content="true")
  } else if @env.get_env_var("REGENERATE_FIXTURES") is Some(_) {
    // Explicit regeneration only (REGENERATE_FIXTURES=1 moon test ...).
    @afs.write_binary(fixture_path, bytes, create_mode=CreateNew)
    println("regenerated \{fixture_path}; commit it")
  } else {
    // A missing committed fixture is a FAILURE, never a silent
    // bootstrap: CI runs this test before cram, and quietly recreating
    // the file would mask its deletion (J2 review round 1).
    fail(
      "tests/cram/fixtures/commented.docx is missing; regenerate with REGENERATE_FIXTURES=1 and commit",
    )
  }
}

///|
/// Phase-2 K1: a full-surface docx.batch/2 script — a point comment on a
/// styled paragraph plus a range comment passing OVER a table, with
/// styled/formatted/listed body paragraphs — must be Microsoft-schema-
/// valid, and the annotation index must read back exactly what the
/// writer anchored (the author->read loop closed by our own reader).
async test "a docx.batch/2 script with comments is schema-valid and round-trips" {
  let dir = fresh_scratch_dir()
  let script = @batch.parse_batch(
    @json.parse(
      (
        #|{
        #|  "schema": "docx.batch/2",
        #|  "ops": [
        #|    {"op": "paragraph", "params": {"text": "Title", "style": "Heading1"}},
        #|    {"op": "comment", "params": {"on": 0, "author": "Reviewer", "initials": "R",
        #|     "date": "2026-07-11T09:30:00Z", "text": "Point note on the title"}},
        #|    {"op": "paragraph", "params": {"text": "Body paragraph"}},
        #|    {"op": "table", "params": {"rows": [[{"text": "cell"}]]}},
        #|    {"op": "paragraph", "params": {"text": "After the table"}},
        #|    {"op": "comment", "params": {"on": {"from": 2, "to": 4}, "author": "Second",
        #|     "paragraphs": [
        #|       {"text": "Range over the table", "style": "Heading2"},
        #|       {"runs": [{"text": "formatted", "bold": true, "highlight": "yellow"},
        #|                 {"text": " tail", "italic": true}]},
        #|       {"text": "a listed point", "list": {"ordered": true}}
        #|     ]}}
        #|  ]
        #|}
      ),
    ),
  )
  let body = script.build_body(Map([]))
  let comments = []
  for comment in script.build_comments() {
    guard (comment.from_block(), comment.to_block()) is (Some(from), Some(to)) else {
      fail("expected block")
    }
    comments.push(
      @docx2html.comment_spec(
        author=comment.author(),
        initials?=comment.initials(),
        date?=comment.date(),
        from~,
        to~,
        comment.body(),
      ),
    )
  }
  let bytes = @docx2html.write_docx_with_comments(body, comments)
  validate_docx_via_sdk(dir, "batch2_commented", bytes)
  let annotated = @docx2html.read_docx_annotated(bytes)
  let index = annotated.annotations()
  debug_inspect(index.warnings(), content="[]")
  debug_inspect(index.comments().length(), content="2")
  let point = index.comments()[0]
  debug_inspect(
    point.id(),
    content=(
      #|"0"
    ),
  )
  debug_inspect(
    point.author(),
    content=(
      #|Some("Reviewer")
    ),
  )
  debug_inspect(
    point.date(),
    content=(
      #|Some("2026-07-11T09:30:00Z")
    ),
  )
  debug_inspect(point.anchors().length(), content="1")
  debug_inspect(
    point.anchors()[0].start(),
    content=(
      #|Some("/body/p[1]")
    ),
  )
  debug_inspect(
    point.anchors()[0].end(),
    content=(
      #|Some("/body/p[1]")
    ),
  )
  // Blocks: op0 -> p[1], op2 -> p[2], op3 -> tbl[1], op4 -> p[3]. The
  // range comment anchors p[2]..p[3], passing over the table, and its
  // reference run lands at the end of the closing paragraph.
  let range = index.comments()[1]
  debug_inspect(
    range.anchors()[0].start(),
    content=(
      #|Some("/body/p[2]")
    ),
  )
  debug_inspect(
    range.anchors()[0].end(),
    content=(
      #|Some("/body/p[3]")
    ),
  )
  debug_inspect(
    range.anchors()[0].references(),
    content=(
      #|["/body/p[3]/r[2]"]
    ),
  )
  debug_inspect(range.body_paragraphs(), content="3")
  // The table BETWEEN the endpoints is covered by the range.
  debug_inspect(
    index.covering_comment_ids("/body/tbl[1]/tr[1]/tc[1]/p[1]"),
    content=(
      #|["1"]
    ),
  )
  debug_inspect(
    index.covering_comment_ids("/body/p[1]"),
    content=(
      #|["0"]
    ),
  )
}

///|
/// Phase-2 K2: a WRITER-authored thread — multi-paragraph parent, a
/// resolved reply, a chained reply — must be Microsoft-schema-valid
/// (comments + commentsExtended parts, w14/w15 + mc:Ignorable) and the
/// index must read the thread back: parent_id chain, done flags, and
/// the reply's anchorlessness.
async test "a written comment thread is schema-valid and reads back threaded" {
  let dir = fresh_scratch_dir()
  let body = [
    @docx2html.paragraph([@docx2html.run([@docx2html.text("Claim")])]),
  ]
  let bytes = @docx2html.write_docx_with_comments(body, [
    @docx2html.comment_spec(
      author="Ada",
      initials="A",
      date="2026-07-11T16:00:00Z",
      from=0,
      to=0,
      [
        @docx2html.paragraph([@docx2html.run([@docx2html.text("First,")])]),
        @docx2html.paragraph([@docx2html.run([@docx2html.text("second.")])]),
      ],
    ),
    @docx2html.comment_reply(author="Bob", reply_to=0, done=true, [
      @docx2html.paragraph([@docx2html.run([@docx2html.text("Resolved.")])]),
    ]),
    @docx2html.comment_reply(author="Cid", reply_to=1, [
      @docx2html.paragraph([@docx2html.run([@docx2html.text("Agreed.")])]),
    ]),
  ])
  validate_docx_via_sdk(dir, "k2_thread", bytes)
  let annotated = @docx2html.read_docx_annotated(bytes)
  let index = annotated.annotations()
  debug_inspect(index.warnings(), content="[]")
  debug_inspect(index.comments().length(), content="3")
  let parent = index.comments()[0]
  debug_inspect(parent.done(), content="Some(false)")
  debug_inspect(parent.parent_id(), content="None")
  debug_inspect(parent.body_paragraphs(), content="2")
  let reply = index.comments()[1]
  debug_inspect(
    reply.parent_id(),
    content=(
      #|Some("0")
    ),
  )
  debug_inspect(reply.done(), content="Some(true)")
  debug_inspect(reply.anchors().length(), content="0")
  let chained = index.comments()[2]
  debug_inspect(
    chained.parent_id(),
    content=(
      #|Some("1")
    ),
  )
  debug_inspect(chained.done(), content="Some(false)")
}

///|
/// Phase-2 K3: writer-authored footnotes and endnotes — plumbing notes,
/// in-note mark runs, positive id allocation — must be Microsoft-schema-
/// valid and read back through the index with per-run reference paths.
async test "written footnotes and endnotes are schema-valid and read back" {
  let dir = fresh_scratch_dir()
  let bytes = @docx2html.write_docx_with_annotations(
    [
      @docx2html.paragraph([
        @docx2html.run([
          @docx2html.text("Cited"),
          @docx2html.note_reference("footnote", "0"),
        ]),
        @docx2html.run([
          @docx2html.text(" twice"),
          @docx2html.note_reference("footnote", "1"),
        ]),
      ]),
      @docx2html.paragraph([
        @docx2html.run([
          @docx2html.text("Closing"),
          @docx2html.note_reference("endnote", "0"),
        ]),
      ]),
    ],
    footnotes=[
      @docx2html.note_spec([
        @docx2html.paragraph([@docx2html.run([@docx2html.text("Source A.")])]),
      ]),
      @docx2html.note_spec([
        @docx2html.paragraph([@docx2html.run([@docx2html.text("Source B,")])]),
        @docx2html.paragraph([@docx2html.run([@docx2html.text("continued.")])]),
      ]),
    ],
    endnotes=[
      @docx2html.note_spec([
        @docx2html.paragraph([@docx2html.run([@docx2html.text("An endnote.")])]),
      ]),
    ],
  )
  validate_docx_via_sdk(dir, "k3_notes", bytes)
  let annotated = @docx2html.read_docx_annotated(bytes)
  let index = annotated.annotations()
  debug_inspect(index.warnings(), content="[]")
  debug_inspect(index.footnotes().length(), content="2")
  debug_inspect(index.endnotes().length(), content="1")
  debug_inspect(
    index.footnotes()[1].references(),
    content=(
      #|["/body/p[1]/r[2]"]
    ),
  )
  debug_inspect(
    index.endnotes()[0].references(),
    content=(
      #|["/body/p[2]/r[1]"]
    ),
  )
}

///|
/// Phase-2 L0 — THE SPIKE PROOF: add a comment to an EXISTING document
/// by byte-span surgery alone (no reserialization), then hold it to
/// every gate at once: Microsoft schema validity, annotation-index
/// read-back, and the fidelity oracle — mutated parts byte-identical
/// outside the declared spans, untouched parts payload-identical, and
/// nothing mutated beyond the operation's row in the roadmap's
/// mutated-part matrix (document.xml, its .rels, [Content_Types].xml,
/// the new comments.xml — and NOTHING else).
async test "L0 spike: a comment splices into an existing document byte-preservingly" {
  let dir = fresh_scratch_dir()
  // The "existing" document: written normally, treated as opaque bytes
  // from here on. A styled paragraph guarantees a pPr to insert AFTER.
  let original = @docx2html.write_docx([
    @docx2html.paragraph(
      [@docx2html.run([@docx2html.text("Heading text")])],
      properties=@docx2html.paragraph_properties(style_id=Some("Heading1")),
    ),
    @docx2html.paragraph([
      @docx2html.run([@docx2html.text("The sentence under review.")]),
    ]),
  ])
  let annotated = @docx2html.read_docx_annotated(original)
  let main_part = annotated.main_story_part()
  inspect(main_part, content="word/document.xml")
  guard annotated.body_paragraph_span("p[2]") is Some(span) else {
    fail("expected span")
  }
  guard span.content_start() is Some(content_start) else {
    fail("expected content_start")
  }
  guard span.close_tag_start() is Some(close_start) else {
    fail("expected close_start")
  }
  // Fragments are namespace-SELF-CONTAINED: every spliced element
  // declares the WML binding for its own prefix, so correctness does
  // not depend on what the surrounding document happened to bind (the
  // namespace-correctness criterion; the hostile-binding test below
  // proves the independence).
  let wml = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
  let start_fragment = "<w:commentRangeStart xmlns:w=\"\{wml}\" w:id=\"0\"/>"
  let end_fragment = "<w:commentRangeEnd xmlns:w=\"\{wml}\" w:id=\"0\"/>" +
    "<w:r xmlns:w=\"\{wml}\"><w:commentReference w:id=\"0\"/></w:r>"
  let plan = @splice.SplicePlan::new()
  plan.edit_part(
    main_part,
    @splice.span_edit(
      start=content_start,
      end=content_start,
      @utf8.encode(start_fragment),
    ),
  )
  plan.edit_part(
    main_part,
    @splice.span_edit(
      start=close_start,
      end=close_start,
      @utf8.encode(end_fragment),
    ),
  )
  plan.add_part(
    "word/comments.xml",
    @utf8.encode(
      (
        #|<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:comments xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:comment w:id="0" w:author="Surgeon" w:date="2026-07-11T18:00:00Z"><w:p><w:r><w:t>Spliced in, not rewritten.</w:t></w:r></w:p></w:comment></w:comments>
      ),
    ),
  )
  // Wire the new part: a relationship in the main part's .rels and an
  // Override in [Content_Types].xml — themselves span edits.
  let archive = @mbtzip.read_all(original)
  guard archive.get("word/_rels/document.xml.rels") is Some(rels_bytes) else {
    fail("expected rels")
  }
  let rels_text = @utf8.decode(rels_bytes, ignore_bom=true)
  guard rels_text.find("</Relationships>") is Some(rels_at) else {
    fail("expected </Relationships>")
  }
  plan.edit_part(
    "word/_rels/document.xml.rels",
    @splice.span_edit(
      start=rels_at,
      end=rels_at,
      @utf8.encode(
        "<Relationship Id=\"rIdSplice1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments\" Target=\"comments.xml\"/>",
      ),
    ),
  )
  guard archive.get("[Content_Types].xml") is Some(types_bytes) else {
    fail("expected content types")
  }
  let types_text = @utf8.decode(types_bytes, ignore_bom=true)
  guard types_text.find("</Types>") is Some(types_at) else {
    fail("expected </Types>")
  }
  plan.edit_part(
    "[Content_Types].xml",
    @splice.span_edit(
      start=types_at,
      end=types_at,
      @utf8.encode(
        "<Override PartName=\"/word/comments.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml\"/>",
      ),
    ),
  )
  let spliced = @splice.splice_docx(original, plan)
  // Gate 1: Microsoft schema validity of the SURGICAL result.
  validate_docx_via_sdk(dir, "l0_spliced_comment", spliced)
  // Gate 2: the annotation surface reads the spliced comment back.
  let after = @docx2html.read_docx_annotated(spliced)
  let index = after.annotations()
  debug_inspect(index.warnings(), content="[]")
  debug_inspect(index.comments().length(), content="1")
  let comment = index.comments()[0]
  debug_inspect(
    comment.author(),
    content=(
      #|Some("Surgeon")
    ),
  )
  debug_inspect(
    comment.anchors()[0].start(),
    content=(
      #|Some("/body/p[2]")
    ),
  )
  debug_inspect(
    comment.anchors()[0].references(),
    content=(
      #|["/body/p[2]/r[2]"]
    ),
  )
  // Gate 3: the fidelity oracle. The mutated main part must be the
  // MANUAL splice of the original bytes — byte-identical outside the
  // two declared spans.
  let out = @mbtzip.read_all(spliced)
  guard archive.get(main_part) is Some(original_doc) else {
    fail("expected main_part")
  }
  guard out.get(main_part) is Some(spliced_doc) else {
    fail("expected main_part")
  }
  let expected = Buffer()
  expected.write_bytesview(original_doc[0:content_start])
  expected.write_bytesview(@utf8.encode(start_fragment))
  expected.write_bytesview(original_doc[content_start:close_start])
  expected.write_bytesview(@utf8.encode(end_fragment))
  expected.write_bytesview(original_doc[close_start:])
  inspect(spliced_doc == expected.contents(), content="true")
  // ...and BOTH other edited parts reconstruct the same way — a
  // regression that canonicalizes unrelated bytes inside an allowed
  // part would otherwise hide inside the matrix.
  guard out.get("word/_rels/document.xml.rels") is Some(spliced_rels) else {
    fail("expected rels")
  }
  let expected_rels = Buffer()
  expected_rels.write_bytesview(rels_bytes[0:rels_at])
  expected_rels.write_bytesview(
    @utf8.encode(
      "<Relationship Id=\"rIdSplice1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments\" Target=\"comments.xml\"/>",
    ),
  )
  expected_rels.write_bytesview(rels_bytes[rels_at:])
  inspect(spliced_rels == expected_rels.contents(), content="true")
  guard out.get("[Content_Types].xml") is Some(spliced_types) else {
    fail("expected content types")
  }
  let expected_types = Buffer()
  expected_types.write_bytesview(types_bytes[0:types_at])
  expected_types.write_bytesview(
    @utf8.encode(
      "<Override PartName=\"/word/comments.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml\"/>",
    ),
  )
  expected_types.write_bytesview(types_bytes[types_at:])
  inspect(spliced_types == expected_types.contents(), content="true")
  // The mutated-part matrix: ONLY the operation's row may differ.
  let changed : Array[String] = []
  for entry in archive.entries() {
    guard out.get(entry.name()) is Some(new_bytes) else {
      fail("expected entry")
    }
    if new_bytes != entry.data() {
      changed.push(entry.name())
    }
  }
  // (Entry order — the walk follows the archive's original order.)
  debug_inspect(
    changed,
    content=(
      #|[
      #|  "[Content_Types].xml",
      #|  "word/_rels/document.xml.rels",
      #|  "word/document.xml",
      #|]
    ),
  )
  inspect(out.get("word/comments.xml") is Some(_), content="true")
  // The output's entry set is EXACTLY the original's plus the one new
  // part — nothing dropped, nothing else invented.
  let original_names : Array[String] = []
  for entry in archive.entries() {
    original_names.push(entry.name())
  }
  let output_names : Array[String] = []
  for entry in out.entries() {
    output_names.push(entry.name())
  }
  original_names.push("word/comments.xml")
  assert_eq(output_names, original_names)
}

///|
/// L0 review round 1 (High): fragment namespace correctness must not
/// depend on the document's own bindings. This document binds the WML
/// namespace to `x:` and deliberately binds `w:` to a FOREIGN URI —
/// context-relying fragments would silently attach to the wrong
/// namespace. Self-contained fragments (each element declaring its own
/// xmlns:w, which locally SHADOWS the hostile binding) splice
/// correctly: the SDK validates the result and the index anchors it.
async test "L0: self-contained fragments survive hostile prefix bindings" {
  let dir = fresh_scratch_dir()
  let document =
    #|<?xml version="1.0" encoding="UTF-8" standalone="yes"?><x:document xmlns:x="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:w="urn:not-wml"><x:body><x:p><x:r><x:t>hostile ground</x:t></x:r></x:p><x:sectPr><x:pgSz x:w="12240" x:h="15840"/></x:sectPr></x:body></x:document>
  let styles =
    #|<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:style w:type="paragraph" w:styleId="Normal" w:default="1"><w:name w:val="Normal"/></w:style></w:styles>
  let builder = @opc.PackageBuilder::new()
  builder.add_default(
    "rels", "application/vnd.openxmlformats-package.relationships+xml",
  )
  builder.add_default("xml", "application/xml")
  builder.add_override(
    "/word/document.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml",
  )
  builder.add_override(
    "/word/styles.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml",
  )
  builder.add_override(
    "/word/comments.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml",
  )
  builder.add_relationship(
    "rId1", "http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument",
    "word/document.xml",
  )
  builder.add_relationship(
    "rId1",
    "http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles",
    "styles.xml",
    source="word/document.xml",
  )
  builder.add_relationship(
    "rId2",
    "http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments",
    "comments.xml",
    source="word/document.xml",
  )
  builder.add_part("word/document.xml", @utf8.encode(document))
  builder.add_part("word/styles.xml", @utf8.encode(styles))
  builder.add_part(
    "word/comments.xml",
    @utf8.encode(
      (
        #|<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:comments xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:comment w:id="0" w:author="Hostile"><w:p><w:r><w:t>note</w:t></w:r></w:p></w:comment></w:comments>
      ),
    ),
  )
  let original = builder.build()
  let annotated = @docx2html.read_docx_annotated(original)
  guard annotated.body_paragraph_span("p[1]") is Some(span) else {
    fail("expected span")
  }
  guard span.content_start() is Some(content_start) else {
    fail("expected content_start")
  }
  guard span.close_tag_start() is Some(close_start) else {
    fail("expected close_start")
  }
  let wml = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
  let plan = @splice.SplicePlan::new()
  plan.edit_part(
    "word/document.xml",
    @splice.span_edit(
      start=content_start,
      end=content_start,
      @utf8.encode("<w:commentRangeStart xmlns:w=\"\{wml}\" w:id=\"0\"/>"),
    ),
  )
  plan.edit_part(
    "word/document.xml",
    @splice.span_edit(
      start=close_start,
      end=close_start,
      @utf8.encode(
        "<w:commentRangeEnd xmlns:w=\"\{wml}\" w:id=\"0\"/><w:r xmlns:w=\"\{wml}\"><w:commentReference w:id=\"0\"/></w:r>",
      ),
    ),
  )
  let spliced = @splice.splice_docx(original, plan)
  validate_docx_via_sdk(dir, "l0_hostile_prefix", spliced)
  let after = @docx2html.read_docx_annotated(spliced)
  let index = after.annotations()
  debug_inspect(index.warnings(), content="[]")
  debug_inspect(index.comments().length(), content="1")
  debug_inspect(
    index.comments()[0].anchors()[0].start(),
    content=(
      #|Some("/body/p[1]")
    ),
  )
}

///|
/// L0 review round 1 (Medium): two insertions at the SAME offset (an
/// EMPTY open paragraph: content_start == close_tag_start) must splice
/// in plan order — start marker first — under the deterministic
/// (start, consuming, ordinal) key.
async test "L0: equal-offset insertions splice in plan order" {
  let dir = fresh_scratch_dir()
  // An EMPTY OPEN paragraph (<w:p></w:p>) — our writer never emits one
  // (empty elements serialize self-closing), so build the package by
  // hand; content_start == close_tag_start is exactly the tie the
  // deterministic sort key must break in plan order.
  let document =
    #|<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p></w:p><w:p><w:r><w:t>anchor next</w:t></w:r></w:p><w:sectPr><w:pgSz w:w="12240" w:h="15840"/></w:sectPr></w:body></w:document>
  let styles =
    #|<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:style w:type="paragraph" w:styleId="Normal" w:default="1"><w:name w:val="Normal"/></w:style></w:styles>
  let builder = @opc.PackageBuilder::new()
  builder.add_default(
    "rels", "application/vnd.openxmlformats-package.relationships+xml",
  )
  builder.add_default("xml", "application/xml")
  builder.add_override(
    "/word/document.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml",
  )
  builder.add_override(
    "/word/styles.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml",
  )
  builder.add_relationship(
    "rId1", "http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument",
    "word/document.xml",
  )
  builder.add_relationship(
    "rId1",
    "http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles",
    "styles.xml",
    source="word/document.xml",
  )
  builder.add_part("word/document.xml", @utf8.encode(document))
  builder.add_part("word/styles.xml", @utf8.encode(styles))
  let original = builder.build()
  let annotated = @docx2html.read_docx_annotated(original)
  guard annotated.body_paragraph_span("p[1]") is Some(span) else {
    fail("expected span")
  }
  guard span.content_start() is Some(content_start) else {
    fail("expected content_start")
  }
  guard span.close_tag_start() is Some(close_start) else {
    fail("expected close_start")
  }
  inspect(content_start == close_start, content="true")
  let wml = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
  let plan = @splice.SplicePlan::new()
  plan.edit_part(
    "word/document.xml",
    @splice.span_edit(
      start=content_start,
      end=content_start,
      @utf8.encode("<w:commentRangeStart xmlns:w=\"\{wml}\" w:id=\"0\"/>"),
    ),
  )
  plan.edit_part(
    "word/document.xml",
    @splice.span_edit(
      start=close_start,
      end=close_start,
      @utf8.encode(
        "<w:commentRangeEnd xmlns:w=\"\{wml}\" w:id=\"0\"/><w:r xmlns:w=\"\{wml}\"><w:commentReference w:id=\"0\"/></w:r>",
      ),
    ),
  )
  plan.add_part(
    "word/comments.xml",
    @utf8.encode(
      (
        #|<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:comments xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:comment w:id="0" w:author="Orderly"><w:p><w:r><w:t>on empty</w:t></w:r></w:p></w:comment></w:comments>
      ),
    ),
  )
  let archive = @mbtzip.read_all(original)
  guard archive.get("word/_rels/document.xml.rels") is Some(rels_bytes) else {
    fail("expected rels")
  }
  guard @utf8.decode(rels_bytes, ignore_bom=true).find("</Relationships>")
    is Some(rels_at) else {
    fail("expected </Relationships>")
  }
  plan.edit_part(
    "word/_rels/document.xml.rels",
    @splice.span_edit(
      start=rels_at,
      end=rels_at,
      @utf8.encode(
        "<Relationship Id=\"rIdSplice1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments\" Target=\"comments.xml\"/>",
      ),
    ),
  )
  guard archive.get("[Content_Types].xml") is Some(types_bytes) else {
    fail("expected content types")
  }
  guard @utf8.decode(types_bytes, ignore_bom=true).find("</Types>")
    is Some(types_at) else {
    fail("expected </Types>")
  }
  plan.edit_part(
    "[Content_Types].xml",
    @splice.span_edit(
      start=types_at,
      end=types_at,
      @utf8.encode(
        "<Override PartName=\"/word/comments.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml\"/>",
      ),
    ),
  )
  let spliced = @splice.splice_docx(original, plan)
  validate_docx_via_sdk(dir, "l0_equal_offset", spliced)
  // Order proof at the byte level: start marker precedes the end marker.
  let out = @mbtzip.read_all(spliced)
  guard out.get("word/document.xml") is Some(doc) else {
    fail("expected document.xml")
  }
  let text = @utf8.decode(doc, ignore_bom=true)
  guard text.find("commentRangeStart") is Some(start_at) else {
    fail("expected commentRangeStart")
  }
  guard text.find("commentRangeEnd") is Some(end_at) else {
    fail("expected commentRangeEnd")
  }
  inspect(start_at < end_at, content="true")
  let after = @docx2html.read_docx_annotated(spliced)
  debug_inspect(after.annotations().warnings(), content="[]")
  debug_inspect(after.annotations().comments().length(), content="1")
}

///|
/// Phase-2 L1: plan_comment_addition — THE SAME WIRING THE CLI SHIPS —
/// drives the splice. SDK-valid, index-anchored, fidelity-held (review
/// round 1: gates must exercise the real implementation).
async test "L1: plan_comment_addition splices a comment into an existing document" {
  let dir = fresh_scratch_dir()
  let original = @docx2html.write_docx([
    @docx2html.paragraph(
      [@docx2html.run([@docx2html.text("Heading")])],
      properties=@docx2html.paragraph_properties(style_id=Some("Heading1")),
    ),
    @docx2html.paragraph([
      @docx2html.run([@docx2html.text("Sentence under review.")]),
    ]),
  ])
  let annotated = @docx2html.read_docx_annotated(original)
  let spec = @docx2html.comment_spec(
    author="Builder",
    initials="B",
    date="2026-07-11T21:30:00Z",
    from=0,
    to=0,
    [
      @docx2html.paragraph([@docx2html.run([@docx2html.text("First,")])]),
      @docx2html.paragraph([
        @docx2html.run(
          [@docx2html.text("bold tail.")],
          properties=@docx2html.run_properties(is_bold=true),
        ),
      ]),
    ],
  )
  let (plan, new_id) = @docx_impl.plan_comment_addition(
    annotated,
    original,
    at_relative="p[2]",
    to_relative="p[2]",
    spec,
  )
  inspect(new_id, content="0")
  let spliced = @splice.splice_docx(original, plan)
  validate_docx_via_sdk(dir, "l1_plan_wiring", spliced)
  let after = @docx2html.read_docx_annotated(spliced)
  let index = after.annotations()
  debug_inspect(index.warnings(), content="[]")
  debug_inspect(index.comments().length(), content="1")
  let comment = index.comments()[0]
  debug_inspect(
    comment.author(),
    content=(
      #|Some("Builder")
    ),
  )
  debug_inspect(comment.body_paragraphs(), content="2")
  debug_inspect(
    comment.anchors()[0].start(),
    content=(
      #|Some("/body/p[2]")
    ),
  )
  // Fidelity: the mutated main part is the manual splice of the
  // original bytes with the (deterministic) builder fragments.
  guard annotated.body_paragraph_span("p[2]") is Some(span) else {
    fail("expected span")
  }
  guard span.content_start() is Some(content_start) else {
    fail("expected content_start")
  }
  guard span.close_tag_start() is Some(close_start) else {
    fail("expected close_start")
  }
  let (start_fragment, end_fragment) = @docx_impl.comment_anchor_fragments(
    id="0",
  )
  let archive = @mbtzip.read_all(original)
  let out = @mbtzip.read_all(spliced)
  guard archive.get("word/document.xml") is Some(original_doc) else {
    fail("expected document.xml")
  }
  guard out.get("word/document.xml") is Some(spliced_doc) else {
    fail("expected document.xml")
  }
  let expected = Buffer()
  expected.write_bytesview(original_doc[0:content_start])
  expected.write_bytesview(@utf8.encode(start_fragment))
  expected.write_bytesview(original_doc[content_start:close_start])
  expected.write_bytesview(@utf8.encode(end_fragment))
  expected.write_bytesview(original_doc[close_start:])
  inspect(spliced_doc == expected.contents(), content="true")
}

///|
/// A true Strict package uses the Strict WML namespace and Strict office
/// relationship types together. Add and reply must not introduce Transitional
/// WML or a Transitional comments relationship at either stage.
async test "L1 and L2 preserve true Strict OOXML comment dialect end to end" {
  let dir = fresh_scratch_dir()
  let strict_wml = "http://purl.oclc.org/ooxml/wordprocessingml/main"
  let strict_office = "http://purl.oclc.org/ooxml/officeDocument/relationships/"
  let transitional_wml = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
  let transitional_comments = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments"
  let builder = @opc.PackageBuilder::new()
  builder.add_default(
    "rels", "application/vnd.openxmlformats-package.relationships+xml",
  )
  builder.add_default("xml", "application/xml")
  builder.add_override(
    "/word/document.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml",
  )
  builder.add_relationship(
    "rIdMain",
    strict_office + "officeDocument",
    "word/document.xml",
  )
  builder.add_part(
    "word/document.xml",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document xmlns:w=\"\{strict_wml}\"><w:body><w:p><w:r><w:t>Strict source</w:t></w:r></w:p><w:sectPr><w:pgSz w:w=\"12240\" w:h=\"15840\"/></w:sectPr></w:body></w:document>",
    ),
  )
  let original = builder.build()
  let annotated = @docx2html.read_docx_annotated(original)
  let root_spec = @docx2html.comment_spec(author="Strict root", from=0, to=0, [
    @docx2html.paragraph([@docx2html.run([@docx2html.text("Root comment")])]),
  ])
  let (add_plan, root_id) = @docx_impl.plan_comment_addition(
    annotated,
    original,
    at_relative="p[1]",
    to_relative="p[1]",
    root_spec,
  )
  inspect(root_id, content="0")
  let added = @splice.splice_docx(original, add_plan)
  validate_docx_via_sdk(dir, "strict_comment_added", added)
  let added_archive = @mbtzip.read_all(added)
  guard added_archive.get("word/document.xml") is Some(document_bytes) else {
    fail("expected document.xml")
  }
  guard added_archive.get("word/comments.xml") is Some(comments_bytes) else {
    fail("expected comments.xml")
  }
  guard added_archive.get("word/_rels/document.xml.rels") is Some(rels_bytes) else {
    fail("expected rels")
  }
  let document_text = @utf8.decode(document_bytes, ignore_bom=true)
  let comments_text = @utf8.decode(comments_bytes, ignore_bom=true)
  let rels_text = @utf8.decode(rels_bytes, ignore_bom=true)
  assert_true(document_text.contains(strict_wml))
  assert_true(comments_text.contains(strict_wml))
  assert_false(document_text.contains(transitional_wml))
  assert_false(comments_text.contains(transitional_wml))
  assert_true(rels_text.contains(strict_office + "comments"))
  assert_false(rels_text.contains(transitional_comments))
  let added_annotated = @docx2html.read_docx_annotated(added)
  let reply_spec = @docx2html.comment_spec(
    author="Strict reply",
    from=0,
    to=0,
    [@docx2html.paragraph([@docx2html.run([@docx2html.text("Reply body")])])],
  )
  let (reply_plan, reply_id) = @docx_impl.plan_comment_reply(
    added_annotated,
    added,
    parent_id="0",
    reply_spec,
  )
  inspect(reply_id, content="1")
  let replied = @splice.splice_docx(added, reply_plan)
  validate_docx_via_sdk(dir, "strict_comment_replied", replied)
  let replied_archive = @mbtzip.read_all(replied)
  guard replied_archive.get("word/comments.xml") is Some(replied_comments) else {
    fail("expected comments.xml")
  }
  let replied_text = @utf8.decode(replied_comments, ignore_bom=true)
  assert_true(replied_text.contains(strict_wml))
  assert_false(replied_text.contains(transitional_wml))
  let verified = @docx2html.read_docx_annotated(replied)
  assert_eq(verified.annotations().comments().length(), 2)
  debug_inspect(
    verified.annotations().comments()[1].parent_id(),
    content=(
      #|Some("0")
    ),
  )
}

///|
/// L1 review round 1 — the adversarial matrix, all through the real
/// wiring: single-quoted relationship ids (parse, don't probe),
/// numeric id identity (10-digit ids fail closed), empty-id
/// definitions, self-closing comments roots (rewritten), orphan
/// comments parts (fail closed on the name collision), content-type
/// sidecars (refused), and a main part with NO rels part (created).
async test "L1 round 1: the plan survives hostile packages or fails closed" {
  let dir = fresh_scratch_dir()
  let wml = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
  fn base_package(
    rels : String,
    extra_parts : Array[(String, String)],
    types_extra : String,
  ) -> Bytes raise {
    // Raw zip assembly: the crafted rels variants (single quotes,
    // non-ASCII ids) are exactly what PackageBuilder refuses to emit.
    let archive = @mbtzip.Archive()
    let mut overrides = "<Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/>"
    for entry in extra_parts {
      let (name, _) = entry
      if name == "word/comments.xml" {
        overrides += "<Override PartName=\"/word/comments.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml\"/>"
      }
      if name == "word/styles.xml" {
        overrides += "<Override PartName=\"/word/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml\"/>"
      }
    }
    archive.insert(
      "[Content_Types].xml",
      @utf8.encode(
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/>" +
        overrides +
        types_extra +
        "</Types>",
      ),
    )
    archive.insert(
      "_rels/.rels",
      @utf8.encode(
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>",
      ),
    )
    let document =
      #|<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>target</w:t></w:r></w:p><w:sectPr><w:pgSz w:w="12240" w:h="15840"/></w:sectPr></w:body></w:document>
    archive.insert("word/document.xml", @utf8.encode(document))
    if rels != "" {
      archive.insert("word/_rels/document.xml.rels", @utf8.encode(rels))
    }
    for entry in extra_parts {
      let (name, text) = entry
      archive.insert(name, @utf8.encode(text))
    }
    @mbtzip.write(archive, preserve=true)
  }
  fn note_spec_for() -> @docx_impl.CommentSpec raise {
    @docx2html.comment_spec(author="Matrix", from=0, to=0, [
      @docx2html.paragraph([@docx2html.run([@docx2html.text("note")])]),
    ])
  }
  fn expect_plan_failure(bytes : Bytes, prefix : String) -> Unit raise {
    let annotated = @docx2html.read_docx_annotated(bytes)
    let spec = note_spec_for()
    let attempt : () -> (@splice.SplicePlan, String) raise @core.DocxError = () => {
      @docx_impl.plan_comment_addition(
        annotated,
        bytes,
        at_relative="p[1]",
        to_relative="p[1]",
        spec,
      )
    }
    try {
      let _ = attempt()
    } catch {
      Unsupported(message~) =>
        if !message.has_prefix(prefix) {
          fail("unexpected message: \{message}")
        }
      err => fail("expected Unsupported, got \{repr(err)}")
    } noraise {
      _ => fail("expected the plan to fail closed (\{prefix})")
    }
  }
  // 1. Single-quoted relationship ids: allocation must PARSE. The rels
  // part already uses Id='rIdAnnotate1'; the new relationship must not
  // collide with it.
  let single_quoted = base_package(
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<Relationship Id='rIdAnnotate1' Type='http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles' Target='styles.xml'/>" +
    "</Relationships>",
    [
      (
        "word/styles.xml",
        "<w:styles xmlns:w=\"" +
        wml +
        "\"><w:style w:type=\"paragraph\" w:styleId=\"Normal\" w:default=\"1\"><w:name w:val=\"Normal\"/></w:style></w:styles>",
      ),
    ],
    "",
  )
  // The styles override is not declared by base_package; declare via a
  // fresh builder is overkill — the structural validator tolerates the
  // xml default. Plan + splice + read back:
  let annotated_sq = @docx2html.read_docx_annotated(single_quoted)
  let (plan_sq, _) = @docx_impl.plan_comment_addition(
    annotated_sq,
    single_quoted,
    at_relative="p[1]",
    to_relative="p[1]",
    note_spec_for(),
  )
  let spliced_sq = @splice.splice_docx(single_quoted, plan_sq)
  let out_sq = @mbtzip.read_all(spliced_sq)
  guard out_sq.get("word/_rels/document.xml.rels") is Some(rels_after) else {
    fail("expected rels")
  }
  let rels_after_text = @utf8.decode(rels_after, ignore_bom=true)
  inspect(
    rels_after_text.find("Id=\"rIdAnnotate2\"") is Some(_),
    content="true",
  )
  let verify_sq = @docx2html.read_docx_annotated(spliced_sq)
  debug_inspect(verify_sq.annotations().comments().length(), content="1")
  // 2. Non-ASCII bytes BEFORE the close tags: byte-located edits stay
  // sound (the old UTF-16 find offsets would land inside the markup).
  let non_ascii = base_package(
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<Relationship Id=\"r\u{00E9}sum\u{00E9}\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>" +
    "</Relationships>",
    [
      (
        "word/styles.xml",
        "<w:styles xmlns:w=\"" +
        wml +
        "\"><w:style w:type=\"paragraph\" w:styleId=\"Normal\" w:default=\"1\"><w:name w:val=\"Normal\"/></w:style></w:styles>",
      ),
    ],
    "",
  )
  let annotated_na = @docx2html.read_docx_annotated(non_ascii)
  let (plan_na, _) = @docx_impl.plan_comment_addition(
    annotated_na,
    non_ascii,
    at_relative="p[1]",
    to_relative="p[1]",
    note_spec_for(),
  )
  let spliced_na = @splice.splice_docx(non_ascii, plan_na)
  validate_docx_via_sdk(dir, "l1_non_ascii_rels", spliced_na)
  let verify_na = @docx2html.read_docx_annotated(spliced_na)
  debug_inspect(verify_na.annotations().warnings(), content="[]")
  debug_inspect(verify_na.annotations().comments().length(), content="1")
  // 3. A main part with NO rels part at all: the plan CREATES it.
  let no_rels = base_package("", [], "")
  let annotated_nr = @docx2html.read_docx_annotated(no_rels)
  let (plan_nr, _) = @docx_impl.plan_comment_addition(
    annotated_nr,
    no_rels,
    at_relative="p[1]",
    to_relative="p[1]",
    note_spec_for(),
  )
  let spliced_nr = @splice.splice_docx(no_rels, plan_nr)
  validate_docx_via_sdk(dir, "l1_created_rels", spliced_nr)
  let verify_nr = @docx2html.read_docx_annotated(spliced_nr)
  debug_inspect(verify_nr.annotations().comments().length(), content="1")
  // 4. A ten-digit comment id fails closed (numeric identity).
  let big_id = base_package(
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<Relationship Id=\"rIdC\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments\" Target=\"comments.xml\"/>" +
    "</Relationships>",
    [
      (
        "word/comments.xml",
        "<w:comments xmlns:w=\"" +
        wml +
        "\"><w:comment w:id=\"0000000000\" w:author=\"A\"><w:p><w:r><w:t>x</w:t></w:r></w:p></w:comment></w:comments>",
      ),
    ],
    "",
  )
  // Canonicalization makes "0000000000" NUMERICALLY 0: the plan
  // allocates 1 (no collision in either spelling) rather than "0".
  let annotated_big = @docx2html.read_docx_annotated(big_id)
  let (_, big_new_id) = @docx_impl.plan_comment_addition(
    annotated_big,
    big_id,
    at_relative="p[1]",
    to_relative="p[1]",
    note_spec_for(),
  )
  inspect(big_new_id, content="1")
  // Ids whose CANONICAL form exceeds nine digits are outside the range
  // the allocator reasons about and fail closed.
  let huge_id = base_package(
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<Relationship Id=\"rIdC\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments\" Target=\"comments.xml\"/>" +
    "</Relationships>",
    [
      (
        "word/comments.xml",
        "<w:comments xmlns:w=\"" +
        wml +
        "\"><w:comment w:id=\"9999999999\" w:author=\"A\"><w:p><w:r><w:t>x</w:t></w:r></w:p></w:comment></w:comments>",
      ),
    ],
    "",
  )
  expect_plan_failure(
    huge_id, "the document holds a comment definition whose w:id is outside the supported numeric range",
  )
  // 5. An EMPTY-id definition fails closed structurally.
  let empty_id = base_package(
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<Relationship Id=\"rIdC\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments\" Target=\"comments.xml\"/>" +
    "</Relationships>",
    [
      (
        "word/comments.xml",
        "<w:comments xmlns:w=\"" +
        wml +
        "\"><w:comment w:author=\"A\"><w:p><w:r><w:t>x</w:t></w:r></w:p></w:comment></w:comments>",
      ),
    ],
    "",
  )
  expect_plan_failure(
    empty_id, "the document holds a comment definition whose w:id is not a supported ST_DecimalNumber",
  )
  // 6. A wired, EMPTY, self-closing comments root is rewritten.
  let empty_root = base_package(
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<Relationship Id=\"rIdC\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments\" Target=\"comments.xml\"/>" +
    "</Relationships>",
    [("word/comments.xml", "<w:comments xmlns:w=\"" + wml + "\"/>")],
    "",
  )
  let annotated_er = @docx2html.read_docx_annotated(empty_root)
  let (plan_er, _) = @docx_impl.plan_comment_addition(
    annotated_er,
    empty_root,
    at_relative="p[1]",
    to_relative="p[1]",
    note_spec_for(),
  )
  let spliced_er = @splice.splice_docx(empty_root, plan_er)
  validate_docx_via_sdk(dir, "l1_selfclosing_root", spliced_er)
  let verify_er = @docx2html.read_docx_annotated(spliced_er)
  debug_inspect(verify_er.annotations().comments().length(), content="1")
  // 7. An ORPHAN word/comments.xml (present, unwired) is not mistaken
  // for a wired part: the plan takes the create path and fails closed
  // on the name collision rather than splicing unwired definitions.
  let orphan = base_package(
    "",
    [("word/comments.xml", "<w:comments xmlns:w=\"" + wml + "\"/>")],
    "",
  )
  expect_plan_failure(
    orphan, "'word/comments.xml' exists but is not wired as the comments part",
  )
  // 8. An XML COMMENT holding the close tag cannot fool the byte
  // locator: wiring lands at the REAL close, and the result validates.
  let commented_rels = base_package(
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<!-- decoy: </Relationships> -->" +
    "<Relationship Id=\"rIdS\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>" +
    "</Relationships>",
    [
      (
        "word/styles.xml",
        "<w:styles xmlns:w=\"" +
        wml +
        "\"><w:style w:type=\"paragraph\" w:styleId=\"Normal\" w:default=\"1\"><w:name w:val=\"Normal\"/></w:style></w:styles>",
      ),
    ],
    "",
  )
  let annotated_cr = @docx2html.read_docx_annotated(commented_rels)
  let (plan_cr, _) = @docx_impl.plan_comment_addition(
    annotated_cr,
    commented_rels,
    at_relative="p[1]",
    to_relative="p[1]",
    note_spec_for(),
  )
  let spliced_cr = @splice.splice_docx(commented_rels, plan_cr)
  validate_docx_via_sdk(dir, "l1_commented_rels", spliced_cr)
  debug_inspect(
    @docx2html.read_docx_annotated(spliced_cr).annotations().comments().length(),
    content="1",
  )
  // 9. A content-type SIDECAR declared only via an Override refuses
  // mutation (parsed comparison, incl. character-reference spellings).
  let ct_sidecar = base_package(
    "",
    [],
    "<Override PartName=\"/word/commentsIds.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.comments&#73;ds+xml\"/>",
  )
  expect_plan_failure(
    ct_sidecar, "the document carries annotation sidecar parts",
  )
  // 10. Allocation never publishes an id it would refuse to read back:
  // the maximum supported id fails closed instead of emitting a
  // ten-digit successor.
  let ceiling = base_package(
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<Relationship Id=\"rIdC\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments\" Target=\"comments.xml\"/>" +
    "</Relationships>",
    [
      (
        "word/comments.xml",
        "<w:comments xmlns:w=\"" +
        wml +
        "\"><w:comment w:id=\"999999999\" w:author=\"A\"><w:p><w:r><w:t>x</w:t></w:r></w:p></w:comment></w:comments>",
      ),
    ],
    "",
  )
  expect_plan_failure(
    ceiling, "cannot allocate a comment id: the document already uses the maximum supported id",
  )
  // 11. A PROCESSING INSTRUCTION holding the close tag cannot attract
  // the wiring either.
  let pi_rels = base_package(
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<?decoy </Relationships>?>" +
    "<Relationship Id=\"rIdS\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>" +
    "</Relationships>",
    [
      (
        "word/styles.xml",
        "<w:styles xmlns:w=\"" +
        wml +
        "\"><w:style w:type=\"paragraph\" w:styleId=\"Normal\" w:default=\"1\"><w:name w:val=\"Normal\"/></w:style></w:styles>",
      ),
    ],
    "",
  )
  let annotated_pi = @docx2html.read_docx_annotated(pi_rels)
  let (plan_pi, _) = @docx_impl.plan_comment_addition(
    annotated_pi,
    pi_rels,
    at_relative="p[1]",
    to_relative="p[1]",
    note_spec_for(),
  )
  let spliced_pi = @splice.splice_docx(pi_rels, plan_pi)
  debug_inspect(
    @docx2html.read_docx_annotated(spliced_pi).annotations().comments().length(),
    content="1",
  )
  // 12. An UNPARSEABLE [Content_Types].xml makes sidecar detection
  // impossible: mutation fails closed on the sentinel. (The raw-zip
  // package is readable enough for the tolerant reader; only the
  // mutation gate refuses.)
  let broken_types = @mbtzip.Archive()
  broken_types.insert(
    "[Content_Types].xml",
    @utf8.encode(
      "<?xml version=\"1.0\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/><unclosed></Types>",
    ),
  )
  broken_types.insert(
    "_rels/.rels",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>",
    ),
  )
  broken_types.insert(
    "word/document.xml",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document xmlns:w=\"" +
      wml +
      "\"><w:body><w:p><w:r><w:t>target</w:t></w:r></w:p><w:sectPr><w:pgSz w:w=\"12240\" w:h=\"15840\"/></w:sectPr></w:body></w:document>",
    ),
  )
  let broken_bytes = @mbtzip.write(broken_types, preserve=true)
  // The READER refuses the package outright — fail-closed one layer
  // earlier than the plan's sentinel (which stays as a belt for any
  // future tolerant-read path).
  try @docx2html.read_docx_annotated(broken_bytes) |> ignore catch {
    _ => ()
  } noraise {
    _ => fail("the reader must refuse a package with broken content types")
  }
}

///|
/// Phase-2 L2: reply + resolve through the REAL plan layer on a
/// K1-era document (no paraIds, no commentsExtended) — the full
/// retrofit chain, SDK-validated at every step, with the fidelity
/// oracle on the retrofitted comments part.
async test "L2: reply and resolve retrofit a K1-era document" {
  let dir = fresh_scratch_dir()
  // The K1-era original: an anchored comment, no w14 anywhere.
  let original = @docx2html.write_docx_with_comments(
    [
      @docx2html.paragraph([
        @docx2html.run([@docx2html.text("Claim under debate.")]),
      ]),
    ],
    [
      @docx2html.comment_spec(author="Ada", initials="A", from=0, to=0, [
        @docx2html.paragraph([@docx2html.run([@docx2html.text("Prove it,")])]),
        @docx2html.paragraph([@docx2html.run([@docx2html.text("please.")])]),
      ]),
    ],
  )
  let annotated = @docx2html.read_docx_annotated(original)
  // Pre-conditions: unstamped parent, no commentsExtended part.
  debug_inspect(
    annotated.annotations().comments()[0].last_para_id(),
    content="None",
  )
  debug_inspect(annotated.comments_extended_part(), content="None")
  let reply_spec = @docx2html.comment_spec(author="Bob", from=0, to=0, [
    @docx2html.paragraph([@docx2html.run([@docx2html.text("Proof attached.")])]),
  ])
  let (reply_plan, reply_id) = @docx_impl.plan_comment_reply(
    annotated,
    original,
    parent_id="0",
    reply_spec,
  )
  inspect(reply_id, content="1")
  let replied = @splice.splice_docx(original, reply_plan)
  validate_docx_via_sdk(dir, "l2_reply_retrofit", replied)
  let after_reply = @docx2html.read_docx_annotated(replied)
  let index = after_reply.annotations()
  debug_inspect(index.warnings(), content="[]")
  debug_inspect(index.comments().length(), content="2")
  // The thread: the reply is anchorless, threaded under the parent,
  // and the parent's LAST paragraph got the retrofitted key.
  let parent = index.comments()[0]
  debug_inspect(parent.done(), content="Some(false)")
  inspect(parent.last_para_id() is Some(_), content="true")
  let reply = index.comments()[1]
  debug_inspect(
    reply.parent_id(),
    content=(
      #|Some("0")
    ),
  )
  debug_inspect(reply.anchors().length(), content="0")
  // Fidelity on the retrofitted comments part: the ONLY byte changes
  // are the root's w14/mc declarations, the parent's last-paragraph
  // paraId attribute, and the appended reply definition — everything
  // else identical. (Checked structurally: the original body text of
  // BOTH parent paragraphs still reads back verbatim.)
  guard after_reply.comment_bodies()[0] is (_, parent_body)
  guard parent_body[1] is Paragraph(children=tail_children, ..) else {
    fail("expected Paragraph")
  }
  guard tail_children is [Run(children=tail_runs, ..)] else {
    fail("expected Run")
  }
  debug_inspect(
    tail_runs,
    content=(
      #|[Text("please.")]
    ),
  )
  // Resolve, then unresolve, each SDK-validated.
  let resolve_plan = @docx_impl.plan_comment_resolution(
    after_reply,
    replied,
    comment_id="0",
    done=true,
  )
  let resolved = @splice.splice_docx(replied, resolve_plan)
  validate_docx_via_sdk(dir, "l2_resolved", resolved)
  let after_resolve = @docx2html.read_docx_annotated(resolved)
  debug_inspect(
    after_resolve.annotations().comments()[0].done(),
    content="Some(true)",
  )
  debug_inspect(
    after_resolve.annotations().comments()[1].done(),
    content="Some(false)",
  )
  let unresolve_plan = @docx_impl.plan_comment_resolution(
    after_resolve,
    resolved,
    comment_id="0",
    done=false,
  )
  let unresolved = @splice.splice_docx(resolved, unresolve_plan)
  validate_docx_via_sdk(dir, "l2_unresolved", unresolved)
  debug_inspect(
    @docx2html.read_docx_annotated(unresolved).annotations().comments()[0].done(),
    content="Some(false)",
  )
}

///|
/// L2 on a K2-era document (paraIds and commentsExtended present): the
/// existing keys are REUSED (no retrofit), the reply chains under a
/// reply, and hostile thread state fails closed.
async test "L2: K2-era documents reuse keys; hostile thread state fails closed" {
  let dir = fresh_scratch_dir()
  let original = @docx2html.write_docx_with_annotations(
    [@docx2html.paragraph([@docx2html.run([@docx2html.text("Threaded.")])])],
    comments=[
      @docx2html.comment_spec(author="Ada", from=0, to=0, [
        @docx2html.paragraph([@docx2html.run([@docx2html.text("Root note.")])]),
      ]),
      @docx2html.comment_reply(author="Bob", reply_to=0, done=true, [
        @docx2html.paragraph([@docx2html.run([@docx2html.text("First reply.")])]),
      ]),
    ],
  )
  let annotated = @docx2html.read_docx_annotated(original)
  inspect(
    annotated.annotations().comments()[1].last_para_id() is Some(_),
    content="true",
  )
  // Reply UNDER THE REPLY (a chain) — existing paraIds reused, no root
  // retrofit needed (w14 already declared).
  let spec = @docx2html.comment_spec(author="Cid", from=0, to=0, [
    @docx2html.paragraph([@docx2html.run([@docx2html.text("Chained.")])]),
  ])
  let (plan, new_id) = @docx_impl.plan_comment_reply(
    annotated,
    original,
    parent_id="1",
    spec,
  )
  inspect(new_id, content="2")
  let spliced = @splice.splice_docx(original, plan)
  validate_docx_via_sdk(dir, "l2_chain", spliced)
  let after = @docx2html.read_docx_annotated(spliced)
  debug_inspect(
    after.annotations().comments()[2].parent_id(),
    content=(
      #|Some("1")
    ),
  )
  // The pre-existing resolution state survived untouched.
  debug_inspect(after.annotations().comments()[1].done(), content="Some(true)")
}

///|
/// L2 review round 1 — the hostile-thread matrix through the real plan
/// layer: foreign commentsExtended content preserved VERBATIM,
/// ST_OnOff spellings survive untouched, hex-case paraId identity,
/// duplicate-paraId refusal without retrofit, OPC '../' target
/// resolution in the collision scope, and the order-independent w14/mc
/// root retrofit.
async test "L2 round 1: entry-level splicing preserves foreign thread content" {
  let dir = fresh_scratch_dir()
  let wml = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
  let w15 = "http://schemas.microsoft.com/office/word/2012/wordml"
  let w14 = "http://schemas.microsoft.com/office/word/2010/wordml"
  let mc = "http://schemas.openxmlformats.org/markup-compatibility/2006"
  fn threaded_package(
    comments_xml : String,
    extended_xml : String,
  ) -> Bytes raise {
    let archive = @mbtzip.Archive()
    archive.insert(
      "[Content_Types].xml",
      @utf8.encode(
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/><Override PartName=\"/word/comments.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml\"/><Override PartName=\"/word/commentsExtended.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.commentsExtended+xml\"/></Types>",
      ),
    )
    archive.insert(
      "_rels/.rels",
      @utf8.encode(
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>",
      ),
    )
    archive.insert(
      "word/_rels/document.xml.rels",
      @utf8.encode(
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rIdC\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments\" Target=\"comments.xml\"/><Relationship Id=\"rIdX\" Type=\"http://schemas.microsoft.com/office/2011/relationships/commentsExtended\" Target=\"commentsExtended.xml\"/></Relationships>",
      ),
    )
    archive.insert(
      "word/document.xml",
      @utf8.encode(
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document xmlns:w=\"" +
        wml +
        "\"><w:body><w:p><w:commentRangeStart w:id=\"0\"/><w:r><w:t>target</w:t></w:r><w:commentRangeEnd w:id=\"0\"/><w:r><w:commentReference w:id=\"0\"/></w:r></w:p><w:sectPr><w:pgSz w:w=\"12240\" w:h=\"15840\"/></w:sectPr></w:body></w:document>",
      ),
    )
    archive.insert("word/comments.xml", @utf8.encode(comments_xml))
    archive.insert("word/commentsExtended.xml", @utf8.encode(extended_xml))
    @mbtzip.write(archive, preserve=true)
  }
  // 1+2. Foreign content (vendor attribute + element + Ignorable
  // tokens) and a done="on" spelling: resolving ANOTHER comment's
  // entry must leave every one of those bytes verbatim.
  let vendor_extended = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<w15:commentsEx xmlns:w15=\"" +
    w15 +
    "\" xmlns:vx=\"urn:vendor\" xmlns:mc=\"" +
    mc +
    "\" mc:Ignorable=\"w15 vx\">" +
    "<w15:commentEx w15:paraId=\"7AAA0001\" w15:done=\"on\" vx:durableId=\"abc\"/>" +
    "<vx:threadMetadata value=\"keep-me\"/>" +
    "<![CDATA[ decoy <w15:commentEx w15:paraId=\"7EEE0009\"/> ]]>" +
    "<w15:commentEx w15:paraId=\"7BBB0002\" w15:done=\"0\"/>" +
    "</w15:commentsEx>"
  let vendor_comments = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<w:comments xmlns:w=\"" +
    wml +
    "\" xmlns:w14=\"" +
    w14 +
    "\" xmlns:mc=\"" +
    mc +
    "\" mc:Ignorable=\"w14\">" +
    "<w:comment w:id=\"0\" w:author=\"Ada\"><w:p w14:paraId=\"7AAA0001\"><w:r><w:t>resolved-on</w:t></w:r></w:p></w:comment>" +
    "<w:comment w:id=\"1\" w:author=\"Bea\"><w:p w14:paraId=\"7BBB0002\"><w:r><w:t>other</w:t></w:r></w:p></w:comment>" +
    "</w:comments>"
  let vendor_package = threaded_package(vendor_comments, vendor_extended)
  let annotated_v = @docx2html.read_docx_annotated(vendor_package)
  let plan_v = @docx_impl.plan_comment_resolution(
    annotated_v,
    vendor_package,
    comment_id="1",
    done=true,
  )
  let resolved_v = @splice.splice_docx(vendor_package, plan_v)
  validate_docx_via_sdk(dir, "l2r1_vendor_preserved", resolved_v)
  let out_v = @mbtzip.read_all(resolved_v)
  guard out_v.get("word/commentsExtended.xml") is Some(extended_after) else {
    fail("expected commentsExtended.xml")
  }
  let extended_text = @utf8.decode(extended_after, ignore_bom=true)
  // Vendor bytes, the "on" spelling, and Ignorable tokens all intact;
  // only comment 1's done value flipped.
  inspect(extended_text.find("vx:durableId=\"abc\"") is Some(_), content="true")
  inspect(
    extended_text.find("<vx:threadMetadata value=\"keep-me\"/>") is Some(_),
    content="true",
  )
  inspect(extended_text.find("w15:done=\"on\"") is Some(_), content="true")
  inspect(
    extended_text.find("mc:Ignorable=\"w15 vx\"") is Some(_),
    content="true",
  )
  inspect(
    extended_text.find(
      "<![CDATA[ decoy <w15:commentEx w15:paraId=\"7EEE0009\"/> ]]>",
    )
    is Some(_),
    content="true",
  )
  inspect(
    extended_text.find("w15:paraId=\"7BBB0002\" w15:done=\"1\"") is Some(_),
    content="true",
  )
  let verify_v = @docx2html.read_docx_annotated(resolved_v)
  debug_inspect(
    verify_v.annotations().comments()[0].done(),
    content="Some(true)",
  )
  debug_inspect(
    verify_v.annotations().comments()[1].done(),
    content="Some(true)",
  )
  // 4. Hex-case identity: the definition stamps lowercase, the entry
  // uppercase — resolving flips the EXISTING entry (no duplicate).
  let case_extended = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<w15:commentsEx xmlns:w15=\"" +
    w15 +
    "\" xmlns:mc=\"" +
    mc +
    "\" mc:Ignorable=\"w15\">" +
    "<w15:commentEx w15:paraId=\"7BCDEF01\" w15:done=\"0\"/>" +
    "</w15:commentsEx>"
  let case_comments = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<w:comments xmlns:w=\"" +
    wml +
    "\" xmlns:w14=\"" +
    w14 +
    "\" xmlns:mc=\"" +
    mc +
    "\" mc:Ignorable=\"w14\">" +
    "<w:comment w:id=\"0\" w:author=\"Ada\"><w:p w14:paraId=\"7bcdef01\"><w:r><w:t>case</w:t></w:r></w:p></w:comment>" +
    "</w:comments>"
  let case_package = threaded_package(case_comments, case_extended)
  let annotated_c = @docx2html.read_docx_annotated(case_package)
  let plan_c = @docx_impl.plan_comment_resolution(
    annotated_c,
    case_package,
    comment_id="0",
    done=true,
  )
  let resolved_c = @splice.splice_docx(case_package, plan_c)
  guard @mbtzip.read_all(resolved_c).get("word/commentsExtended.xml")
    is Some(case_after) else {
    fail("expected commentsExtended.xml")
  }
  let case_text = @utf8.decode(case_after, ignore_bom=true)
  inspect(
    case_text.find("w15:paraId=\"7BCDEF01\" w15:done=\"1\"") is Some(_),
    content="true",
  )
  // Exactly ONE commentEx (no case-duplicate appended).
  guard case_text.find("commentEx") is Some(first_ex) else {
    fail("expected commentEx")
  }
  inspect(
    case_text.exact_view(start=first_ex + 9).to_owned().find("<w15:commentEx")
    is Some(_),
    content="false",
  )
  // ...and the READ-BACK resolves across the case difference too
  // (round 2: the index canonicalizes paraId identity).
  let verify_case = @docx2html.read_docx_annotated(resolved_c)
  debug_inspect(
    verify_case.annotations().comments()[0].done(),
    content="Some(true)",
  )
  // 3. A duplicate paraId across parts refuses resolution EVEN when
  // the key already exists (the gate is unconditional now).
  let dup_comments = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<w:comments xmlns:w=\"" +
    wml +
    "\" xmlns:w14=\"" +
    w14 +
    "\" xmlns:mc=\"" +
    mc +
    "\" mc:Ignorable=\"w14\">" +
    "<w:comment w:id=\"0\" w:author=\"Ada\"><w:p w14:paraId=\"7CCC0003\"><w:r><w:t>a</w:t></w:r></w:p></w:comment>" +
    "<w:comment w:id=\"1\" w:author=\"Bea\"><w:p w14:paraId=\"7CCC0003\"><w:r><w:t>b</w:t></w:r></w:p></w:comment>" +
    "</w:comments>"
  let dup_extended = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
    "<w15:commentsEx xmlns:w15=\"" +
    w15 +
    "\" xmlns:mc=\"" +
    mc +
    "\" mc:Ignorable=\"w15\"><w15:commentEx w15:paraId=\"7CCC0003\" w15:done=\"0\"/></w15:commentsEx>"
  let dup_package = threaded_package(dup_comments, dup_extended)
  let annotated_d = @docx2html.read_docx_annotated(dup_package)
  let dup_attempt : () -> @splice.SplicePlan raise @core.DocxError = () => {
    @docx_impl.plan_comment_resolution(
      annotated_d,
      dup_package,
      comment_id="0",
      done=true,
    )
  }
  try {
    let _ = dup_attempt()
  } catch {
    Unsupported(message~) =>
      inspect(
        message.has_prefix(
          "the document holds multiple comments with last-paragraph paraId 7CCC0003",
        ),
        content="true",
      )
    err => fail("expected Unsupported, got \{repr(err)}")
  } noraise {
    _ => fail("expected the duplicate paraId to fail closed")
  }
}

///|
/// L2 round 1, continued: '../'-relative story targets join the paraId
/// collision scope, and the w14/mc root retrofit is attribute-order
/// independent and reuses foreign prefixes.
async test "L2 round 1: OPC targets and root retrofit adversaries" {
  let dir = fresh_scratch_dir()
  let wml = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
  let w14 = "http://schemas.microsoft.com/office/word/2010/wordml"
  let mc = "http://schemas.openxmlformats.org/markup-compatibility/2006"
  // A header at stories/header1.xml (reached via ../stories/) holds
  // paraId 00000001 — the retrofit must not allocate it.
  let archive = @mbtzip.Archive()
  archive.insert(
    "[Content_Types].xml",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/><Override PartName=\"/word/comments.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml\"/><Override PartName=\"/stories/header1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml\"/></Types>",
    ),
  )
  archive.insert(
    "_rels/.rels",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "word/_rels/document.xml.rels",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rIdC\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments\" Target=\"comments.xml\"/><Relationship Id=\"rIdH\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/header\" Target=\"../stories/header1.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "word/document.xml",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document xmlns:w=\"" +
      wml +
      "\"><w:body><w:p><w:commentRangeStart w:id=\"0\"/><w:r><w:t>x</w:t></w:r><w:commentRangeEnd w:id=\"0\"/><w:r><w:commentReference w:id=\"0\"/></w:r></w:p><w:sectPr><w:headerReference w:type=\"default\" r:id=\"rIdH\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"/><w:pgSz w:w=\"12240\" w:h=\"15840\"/></w:sectPr></w:body></w:document>",
    ),
  )
  archive.insert(
    "stories/header1.xml",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:hdr xmlns:w=\"" +
      wml +
      "\" xmlns:w14=\"" +
      w14 +
      "\" xmlns:mc=\"" +
      mc +
      "\" mc:Ignorable=\"w14\"><w:p w14:paraId=\"00000001\"><w:r><w:t>h</w:t></w:r></w:p></w:hdr>",
    ),
  )
  // The comments ROOT is the order-adversary: mc:Ignorable BEFORE its
  // xmlns:mc declaration, and the w14 URI bound to prefix q.
  archive.insert(
    "word/comments.xml",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:comments mc:Ignorable=\"q\" xmlns:mc=\"" +
      mc +
      "\" xmlns:q=\"" +
      w14 +
      "\" xmlns:w=\"" +
      wml +
      "\"><w:comment w:id=\"0\" w:author=\"Ada\"><w:p><w:r><w:t>unstamped</w:t></w:r></w:p></w:comment></w:comments>",
    ),
  )
  let hostile_package = @mbtzip.write(archive, preserve=true)
  let annotated = @docx2html.read_docx_annotated(hostile_package)
  // Resolve comment 0: the retrofit stamps the parent's paragraph with
  // the q: prefix (the existing w14-URI binding), skips the header's
  // 00000001, and leaves mc:Ignorable alone (q already listed).
  let plan = @docx_impl.plan_comment_resolution(
    annotated,
    hostile_package,
    comment_id="0",
    done=true,
  )
  let resolved = @splice.splice_docx(hostile_package, plan)
  validate_docx_via_sdk(dir, "l2r1_retrofit_adversaries", resolved)
  let out = @mbtzip.read_all(resolved)
  guard out.get("word/comments.xml") is Some(comments_after) else {
    fail("expected comments.xml")
  }
  let comments_text = @utf8.decode(comments_after, ignore_bom=true)
  // Stamped with the FOREIGN prefix; the header's id was avoided.
  inspect(
    comments_text.find("q:paraId=\"00000002\"") is Some(_),
    content="true",
  )
  inspect(
    comments_text.find("q:paraId=\"00000001\"") is Some(_),
    content="false",
  )
  // No duplicate mc:Ignorable was inserted (order independence).
  guard comments_text.find("mc:Ignorable") is Some(first_ignorable) else {
    fail("expected mc:Ignorable")
  }
  inspect(
    comments_text
    .exact_view(start=first_ignorable + 1)
    .to_owned()
    .find("mc:Ignorable")
    is Some(_),
    content="false",
  )
  let verify = @docx2html.read_docx_annotated(resolved)
  debug_inspect(verify.annotations().comments()[0].done(), content="Some(true)")
}

///|
/// L2 round 2: a STRICT-typed, '../'-targeted comments part must be
/// fully usable — definitions indexed, resolution working end to end
/// (the index readers now normalize targets and accept Strict types).
async test "L2 round 2: Strict dot-dot comments parts resolve end to end" {
  let wml = "http://purl.oclc.org/ooxml/wordprocessingml/main"
  let w14 = "http://schemas.microsoft.com/office/word/2010/wordml"
  let mc = "http://schemas.openxmlformats.org/markup-compatibility/2006"
  let archive = @mbtzip.Archive()
  archive.insert(
    "[Content_Types].xml",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/><Override PartName=\"/annotations/comments.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml\"/></Types>",
    ),
  )
  archive.insert(
    "_rels/.rels",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://purl.oclc.org/ooxml/officeDocument/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "word/_rels/document.xml.rels",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rIdC\" Type=\"http://purl.oclc.org/ooxml/officeDocument/relationships/comments\" Target=\"../annotations/comments.xml\"/></Relationships>",
    ),
  )
  archive.insert(
    "word/document.xml",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document xmlns:w=\"" +
      wml +
      "\"><w:body><w:p><w:commentRangeStart w:id=\"0\"/><w:r><w:t>strict</w:t></w:r><w:commentRangeEnd w:id=\"0\"/><w:r><w:commentReference w:id=\"0\"/></w:r></w:p><w:sectPr><w:pgSz w:w=\"12240\" w:h=\"15840\"/></w:sectPr></w:body></w:document>",
    ),
  )
  archive.insert(
    "annotations/comments.xml",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:comments xmlns:w=\"" +
      wml +
      "\" xmlns:w14=\"" +
      w14 +
      "\" xmlns:mc=\"" +
      mc +
      "\" mc:Ignorable=\"w14\"><w:comment w:id=\"0\" w:author=\"Ada\"><w:p w14:paraId=\"7DDD0004\"><w:r><w:t>strictly noted</w:t></w:r></w:p></w:comment></w:comments>",
    ),
  )
  // An ORPHAN word/comments.xml rides along: it must be rejected even though
  // the Strict relationship authoritatively resolves a relocated part.
  archive.insert(
    "word/comments.xml",
    @utf8.encode(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:comments xmlns:w=\"" +
      wml +
      "\"><w:comment w:id=\"0\" w:author=\"Orphan\"><w:p><w:r><w:t>decoy</w:t></w:r></w:p></w:comment></w:comments>",
    ),
  )
  let hostile_package = @mbtzip.write(archive, preserve=true)
  let hostile = @docx2html.read_docx_annotated(hostile_package)
  try
    @docx_impl.plan_comment_resolution(
      hostile,
      hostile_package,
      comment_id="0",
      done=true,
    )
  catch {
    Unsupported(message~) =>
      inspect(
        message,
        content="'word/comments.xml' exists but is not wired as the comments part (an orphan); refusing to annotate",
      )
    error => fail("expected Unsupported, received \{repr(error)}")
  } noraise {
    _ => fail("expected the conventional comments decoy to be rejected")
  }
  let clean_archive = @mbtzip.Archive()
  for entry in @mbtzip.read_all(hostile_package).entries() {
    if entry.name() != "word/comments.xml" {
      clean_archive.insert(
        entry.name(),
        entry.data(),
        compression=entry.compression(),
      )
    }
  }
  let clean_package = @mbtzip.write(clean_archive, preserve=true)
  let annotated = @docx2html.read_docx_annotated(clean_package)
  inspect(annotated.annotations().comments()[0].defined(), content="true")
  debug_inspect(
    annotated.annotations().comments()[0].author(),
    content="Some(\"Ada\")",
  )
  debug_inspect(
    annotated.comments_part(),
    content="Some(\"annotations/comments.xml\")",
  )
  let plan = @docx_impl.plan_comment_resolution(
    annotated,
    clean_package,
    comment_id="0",
    done=true,
  )
  let resolved = @splice.splice_docx(clean_package, plan)
  let verify = @docx2html.read_docx_annotated(resolved)
  debug_inspect(verify.annotations().comments()[0].done(), content="Some(true)")
}
