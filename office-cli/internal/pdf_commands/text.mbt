///|
let pdflite_cmd_system_font_candidates : ReadOnlyArray[(String, String, Int32)] = [
  // macOS system fonts
  ("ArialUnicodeMS", "/System/Library/Fonts/Supplemental/Arial Unicode.ttf", 0),
  ("Helvetica", "/System/Library/Fonts/Helvetica.ttc", 0),
  ("Times-Roman", "/System/Library/Fonts/Times.ttc", 0),
  ("Courier", "/System/Library/Fonts/Courier.ttc", 0),
  ("ArialMT", "/System/Library/Fonts/Supplemental/Arial.ttf", 0),
  ("Arial-BoldMT", "/System/Library/Fonts/Supplemental/Arial Bold.ttf", 0),
  ("HiraginoSansGB-W3", "/System/Library/Fonts/Hiragino Sans GB.ttc", 0),
  ("STHeitiSC-Medium", "/System/Library/Fonts/STHeiti Medium.ttc", 0),
  ("SongtiSC-Regular", "/System/Library/Fonts/Supplemental/Songti.ttc", 0),
  ("STHeitiSC-Light", "/System/Library/Fonts/STHeiti Light.ttc", 0),
  // Linux common fonts
  (
    "LiberationSans", "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
    0,
  ),
  (
    "LiberationSans-Bold", "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
    0,
  ),
  (
    "LiberationSerif", "/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf",
    0,
  ),
  (
    "LiberationMono", "/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf",
    0,
  ),
  ("DejaVuSans", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 0),
  ("DejaVuSerif", "/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf", 0),
  (
    "NotoSansCJKsc-Regular", "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
    2,
  ),
  (
    "NotoSerifCJKsc-Regular", "/usr/share/fonts/opentype/noto/NotoSerifCJK-Regular.ttc",
    2,
  ),
  // Windows system fonts
  ("ArialMT", "C:/Windows/Fonts/arial.ttf", 0),
  ("Calibri", "C:/Windows/Fonts/calibri.ttf", 0),
  ("TimesNewRomanPSMT", "C:/Windows/Fonts/times.ttf", 0),
  ("CourierNewPSMT", "C:/Windows/Fonts/cour.ttf", 0),
  ("MicrosoftYaHei", "C:/Windows/Fonts/msyh.ttc", 0),
  ("SimSun", "C:/Windows/Fonts/simsun.ttc", 0),
]

///|
fn pdflite_cmd_text_command() -> @argparse.Command {
  Command(
    "text",
    about="Inspect editable text lines or rewrite PDF text in place.",
    subcommand_required=true,
    subcommands=[
      Command(
        "inspect",
        about="List extracted text lines, editability, fonts, and bounding boxes.",
        positionals=[pdflite_cmd_path("input")],
        options=[
          OptionArg(
            "pages",
            long="pages",
            default_values=["all"],
            about="1-based page selection.",
          ),
          OptionArg(
            "output",
            long="output",
            about="Output file; defaults to stdout.",
          ),
        ],
      ),
      Command(
        "edit",
        about="Surgically replace text on a PDF page while preserving layout.",
        positionals=[pdflite_cmd_path("input"), pdflite_cmd_path("output")],
        options=[
          OptionArg(
            "page",
            long="page",
            required=true,
            about="1-based physical page number.",
          ),
          OptionArg(
            "line",
            long="line",
            conflicts_with=["bbox"],
            about="Target line_id from `office pdf text inspect`.",
          ),
          OptionArg(
            "char-range",
            long="char-range",
            conflicts_with=["bbox"],
            about="Optional UTF-16 START,END slice within --line.",
          ),
          OptionArg(
            "bbox",
            long="bbox",
            conflicts_with=["line", "char-range"],
            about="Target Page User Space rectangle MIN_X,MIN_Y,MAX_X,MAX_Y.",
          ),
          OptionArg(
            "iou",
            long="iou",
            default_values=["0.25"],
            about="Minimum IoU overlap threshold for --bbox (0.05..=1.0).",
          ),
          OptionArg(
            "expect",
            long="expect",
            required=true,
            about="Expected existing text at the target span.",
          ),
          OptionArg(
            "replace",
            long="replace",
            required=true,
            about="Replacement text to write in place.",
          ),
          OptionArg(
            "font",
            long="font",
            action=Append,
            about="Fallback TTF/OTF/TTC font path (optional #FACE_INDEX suffix); repeatable.",
          ),
        ],
        flags=[
          FlagArg(
            "no-system-fonts",
            about="Do not probe host system fonts for missing fallback glyphs.",
          ),
          FlagArg(
            "no-shift-trailing",
            about="Do not shift trailing characters in the same text line.",
          ),
        ],
      ),
    ],
  )
}

///|
fn pdflite_cmd_editability_label(
  status : @textedit.EditabilityStatus,
) -> String {
  match status {
    Editable => "Editable"
    ReadOnlyType3Font => "ReadOnlyType3Font"
    ReadOnlyVerticalOrDegenerateMatrix => "ReadOnlyVerticalOrDegenerateMatrix"
    ReadOnlyUnmappedEncoding => "ReadOnlyUnmappedEncoding"
  }
}

///|
fn pdflite_cmd_hex_codepoint(cp : Int32) -> String {
  let digits : ReadOnlyArray[Char] = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'A', 'B', 'C', 'D', 'E', 'F',
  ]
  if cp <= 0 {
    return "0000"
  }
  let rev : Array[Char] = []
  let mut v = cp
  while v > 0 {
    rev.push(digits[v & 0xF])
    v = v >> 4
  }
  while rev.length() < 4 {
    rev.push('0')
  }
  let buf = StringBuilder()
  let mut idx = rev.length() - 1
  while idx >= 0 {
    buf.write_char(rev[idx])
    idx -= 1
  }
  buf.to_string()
}

///|
fn pdflite_cmd_text_error_message(err : @textedit.PdfTextEditError) -> String {
  match err {
    Pdf(e) => @core.pdf_error_summary(e)
    PageOutOfRange(p) => "page \{p} is out of range"
    InvalidCharRange(start~, end~, length~) =>
      "character range \{start},\{end} is out of bounds for line length \{length}"
    OverlappingEditsOnLine(page~, line_id~) =>
      "overlapping edits on page \{page} line \{line_id}"
    TargetNotFound(page~, expected~) =>
      "target text '\{expected}' not found on page \{page}"
    AmbiguousTarget(page~, candidates~) =>
      "ambiguous target on page \{page} (\{candidates} matching spans); tighten --bbox or specify --line"
    TextMismatch(expected~, actual~) =>
      "text mismatch: expected '\{expected}', found '\{actual}'"
    NotEditable(status) =>
      "target line is not editable (\{pdflite_cmd_editability_label(status)})"
    FallbackGlyphMissing(codepoint~, basefont~) =>
      "missing glyph U+\{pdflite_cmd_hex_codepoint(codepoint)} for font '\{basefont}'; supply a covering font via --font"
  }
}

///|
fn pdflite_cmd_find_utf16_occurrences(
  haystack : String,
  needle : String,
) -> Array[Int32] {
  let out : Array[Int32] = []
  let nlen = needle.length()
  if nlen == 0 || nlen > haystack.length() {
    return out
  }
  let mut view : StringView = haystack
  let mut base = 0
  while view.find(needle) is Some(rel) {
    let pos = base + rel
    out.push(pos)
    let rest = view[rel:]
    let step = match rest.iter().next() {
      Some(ch) if ch.to_int() > 0xFFFF => 2
      Some(_) => 1
      None => break
    }
    view = rest[step:]
    base = pos + step
  }
  out
}

///|
fn pdflite_cmd_parse_page_arg(
  document : @pdf.PdfDocument,
  raw : String,
) -> Int32 raise {
  let total = document.endpage()
  let page = @string.parse_int(raw.trim()) catch {
    _ => raise Usage("invalid --page '\{raw}'; expected 1..\{total}")
  }
  guard page >= 1 && page <= total else {
    raise Usage(
      "--page \{page} is out of bounds (document has \{total} page(s))",
    )
  }
  page
}

///|
fn pdflite_cmd_parse_char_range(raw : String) -> (Int32, Int32) raise {
  let parts : Array[StringView] = [ for p in raw.split(",") => p.trim() ]
  guard parts.length() == 2 else {
    raise Usage("--char-range must be START,END")
  }
  let start = @string.parse_int(parts[0]) catch {
    _ => raise Usage("--char-range START must be a non-negative integer")
  }
  let end = @string.parse_int(parts[1]) catch {
    _ => raise Usage("--char-range END must be a non-negative integer")
  }
  guard start >= 0 && start <= end else {
    raise Usage("--char-range requires 0 <= START <= END")
  }
  (start, end)
}

///|
fn pdflite_cmd_parse_bbox(raw : String) -> @geometry.PdfRectangle raise {
  let parts : Array[StringView] = [ for p in raw.split(",") => p.trim() ]
  guard parts.length() == 4 else {
    raise Usage("--bbox must be MIN_X,MIN_Y,MAX_X,MAX_Y")
  }
  let nums : Array[Double] = []
  for part in parts {
    let v = @string.parse_double(part) catch {
      _ => raise Usage("invalid coordinate '\{part}' in --bbox")
    }
    guard !v.is_nan() && !v.is_inf() else {
      raise Usage("--bbox coordinates must be finite numbers")
    }
    nums.push(v)
  }
  guard nums[0] <= nums[2] && nums[1] <= nums[3] else {
    raise Usage("--bbox requires MIN_X <= MAX_X and MIN_Y <= MAX_Y")
  }
  { min_x: nums[0], min_y: nums[1], max_x: nums[2], max_y: nums[3], }
}

///|
fn pdflite_cmd_parse_iou(raw : String) -> Double raise {
  let v = @string.parse_double(raw.trim()) catch {
    _ => raise Usage("--iou must be a number between 0.05 and 1.0")
  }
  guard !v.is_nan() && !v.is_inf() && v >= 0.05 && v <= 1.0 else {
    raise Usage("--iou must be between 0.05 and 1.0")
  }
  v
}

///|
fn pdflite_cmd_font_basefont_from_path(path : String) -> String {
  let mut last_sep = -1
  for i in 0..<path.length() {
    let c = path[i]
    if c == '/' || c == '\\' {
      last_sep = i
    }
  }
  let filename = if last_sep >= 0 && last_sep + 1 < path.length() {
    path[last_sep + 1:].to_owned()
  } else {
    path
  }
  let lower = filename.to_lower()
  let stem = if lower.has_suffix(".ttf") ||
    lower.has_suffix(".otf") ||
    lower.has_suffix(".ttc") {
    filename[:filename.length() - 4].to_owned()
  } else {
    filename
  }
  let buf = StringBuilder()
  for ch in stem {
    if (ch >= 'A' && ch <= 'Z') ||
      (ch >= 'a' && ch <= 'z') ||
      (ch >= '0' && ch <= '9') ||
      ch == '-' ||
      ch == '_' {
      buf.write_char(ch)
    }
  }
  let cleaned = buf.to_string()
  if cleaned.is_empty() {
    "CustomFallbackFont"
  } else {
    cleaned
  }
}

///|
fn pdflite_cmd_parse_font_spec(raw : String) -> (String, String, Int32) raise {
  let trimmed = raw.trim().to_owned()
  guard !trimmed.is_empty() else {
    raise Usage("--font path must not be empty")
  }
  let mut last_sep = -1
  let mut last_hash = -1
  for i in 0..<trimmed.length() {
    let c = trimmed[i]
    if c == '/' || c == '\\' {
      last_sep = i
    } else if c == '#' {
      last_hash = i
    }
  }
  let (path, face_index) = if last_hash > last_sep {
    let file_part = trimmed[:last_hash].to_owned()
    let idx_part = trimmed[last_hash + 1:].to_owned()
    guard !file_part.is_empty() && !idx_part.is_empty() else {
      raise Usage("invalid --font '\{raw}'; expected PATH or PATH#FACE_INDEX")
    }
    let idx = @string.parse_int(idx_part) catch {
      _ => raise Usage("invalid --font face index '\{idx_part}' in '\{raw}'")
    }
    guard idx >= 0 else {
      raise Usage("--font face index must be non-negative")
    }
    (file_part, idx)
  } else {
    (trimmed, 0)
  }
  (pdflite_cmd_font_basefont_from_path(path), path, face_index)
}

///|
async fn pdflite_cmd_load_explicit_fonts(
  args : @argparse.Matches,
) -> Array[@textedit.FallbackFontData] {
  let out : Array[@textedit.FallbackFontData] = []
  guard args.values.get("font") is Some(specs) else { return out }
  for spec in specs {
    let (basefont_name, path, face_index) = pdflite_cmd_parse_font_spec(spec)
    let bytes = @fs.read_binary(path) catch {
      error => raise Runtime("cannot read font '\{path}': \{error}")
    }
    out.push({ basefont_name, bytes, face_index, })
  }
  out
}

///|
async fn pdflite_cmd_load_system_fonts() -> Array[@textedit.FallbackFontData] {
  let out : Array[@textedit.FallbackFontData] = []
  for item in pdflite_cmd_system_font_candidates {
    let (basefont_name, path, face_index) = item
    let exists = @fs.exists(path) catch { _ => false }
    if !exists {
      continue
    }
    let bytes = @fs.read_binary(path) catch { _ => continue }
    out.push({ basefont_name, bytes, face_index, })
  }
  out
}

///|
fn pdflite_cmd_format_inspect_text(
  lines : ArrayView[@textedit.EditableTextLine],
) -> Bytes {
  if lines.is_empty() {
    return @utf8.encode("(no text lines)\n")
  }
  let buf = StringBuilder()
  for line in lines {
    let status = pdflite_cmd_editability_label(line.status)
    buf.write_string(
      "page \{line.page} \{line.line_id} \{status} \{line.font_profile.basefont} \{line.font_size_user}pt [\{line.bbox.min_x}, \{line.bbox.min_y}, \{line.bbox.max_x}, \{line.bbox.max_y}] \{line.text.escape()}\n",
    )
  }
  @utf8.encode(buf.to_string())
}

///|
fn pdflite_cmd_resolve_cli_edit_target(
  document : @pdf.PdfDocument,
  page : Int32,
  args : @argparse.Matches,
  expected : String,
) -> @textedit.TextEditTarget raise {
  let line_opt = pdflite_cmd_optional_value(args, "line")
  let range_opt = pdflite_cmd_optional_value(args, "char-range")
  let bbox_opt = pdflite_cmd_optional_value(args, "bbox")
  if bbox_opt is Some(raw_bbox) {
    let bbox = pdflite_cmd_parse_bbox(raw_bbox)
    let iou = pdflite_cmd_parse_iou(pdflite_cmd_single_value(args, "iou"))
    return ByGeometry(bbox~, iou_threshold=iou)
  }
  if line_opt is Some(line_id) {
    if range_opt is Some(raw_range) {
      let range = pdflite_cmd_parse_char_range(raw_range)
      return ByLineId(line_id~, char_range=Some(range))
    }
    let lines = @textedit.inspect_page_text_lines(document, page) catch {
      err => raise Runtime(pdflite_cmd_text_error_message(err))
    }
    for line in lines {
      if line.line_id == line_id {
        if line.text == expected {
          return ByLineId(line_id~, char_range=None)
        }
        if !expected.is_empty() {
          let offsets = pdflite_cmd_find_utf16_occurrences(line.text, expected)
          if offsets.length() == 1 {
            let pos = offsets[0]
            return ByLineId(
              line_id~,
              char_range=Some((pos, pos + expected.length())),
            )
          }
          if offsets.length() > 1 {
            raise Runtime(
              "expected text '\{expected}' occurs \{offsets.length()} times in line \{line_id}; disambiguate with --char-range START,END or --bbox",
            )
          }
        }
        return ByLineId(line_id~, char_range=None)
      }
    }
    return ByLineId(line_id~, char_range=None)
  }
  if range_opt is Some(_) {
    raise Usage("--char-range requires --line")
  }
  guard !expected.is_empty() else {
    raise Usage("--expect must not be empty when --line and --bbox are omitted")
  }
  let lines = @textedit.inspect_page_text_lines(document, page) catch {
    err => raise Runtime(pdflite_cmd_text_error_message(err))
  }
  let matches : Array[(String, (Int32, Int32)?)] = []
  for line in lines {
    if line.text == expected {
      matches.push((line.line_id, None))
    } else {
      let offsets = pdflite_cmd_find_utf16_occurrences(line.text, expected)
      for pos in offsets {
        matches.push((line.line_id, Some((pos, pos + expected.length()))))
      }
    }
  }
  if matches.is_empty() {
    raise Runtime("target text '\{expected}' not found on page \{page}")
  }
  if matches.length() > 1 {
    raise Runtime(
      "target text '\{expected}' matched \{matches.length()} spans on page \{page}; disambiguate with --line or --bbox",
    )
  }
  ByLineId(line_id=matches[0].0, char_range=matches[0].1)
}

///|
async fn pdflite_cmd_text_execute(
  options : @argparse.Matches,
  root_options : @argparse.Matches,
  passwords~ : PdflitePasswords = { user: None, owner: None, },
) -> PdfResult {
  let (action, args) = pdflite_cmd_action(options)
  let input = pdflite_cmd_single_value(args, "input")
  let document = pdflite_cmd_load(input, passwords~)
  match action {
    "inspect" => {
      let pages = pdflite_cmd_select_pages(
        document,
        pdflite_cmd_single_value(args, "pages"),
      )
      let all_lines : Array[@textedit.EditableTextLine] = []
      for page in pages {
        let page_lines = @textedit.inspect_page_text_lines(document, page) catch {
          err => raise Runtime(pdflite_cmd_text_error_message(err))
        }
        for line in page_lines {
          all_lines.push(line)
        }
      }
      let json_items : Array[Json] = [
        for line in all_lines => @json.ToJson::to_json(line)
      ]
      let json_data = Json::array(json_items)
      let json_bytes = @utf8.encode(json_data.stringify(indent=2) + "\n")
      let output_opt = pdflite_cmd_optional_value(args, "output")
      if pdf_json_mode(root_options) {
        {
          data: json_data,
          text: json_bytes,
          artifact: output_opt.map(path => { path, bytes: json_bytes, }),
        }
      } else {
        let text_bytes = pdflite_cmd_format_inspect_text(all_lines)
        {
          data: json_data,
          text: text_bytes,
          artifact: output_opt.map(path => { path, bytes: text_bytes, }),
        }
      }
    }
    "edit" => {
      let output = pdflite_cmd_single_value(args, "output")
      let page = pdflite_cmd_parse_page_arg(
        document,
        pdflite_cmd_single_value(args, "page"),
      )
      let expected = pdflite_cmd_single_value(args, "expect")
      let replacement = pdflite_cmd_single_value(args, "replace")
      let shift_trailing = !pdflite_cmd_flag_value(args, "no-shift-trailing")
      let no_system_fonts = pdflite_cmd_flag_value(args, "no-system-fonts")
      let explicit_fonts = pdflite_cmd_load_explicit_fonts(args)
      let target = pdflite_cmd_resolve_cli_edit_target(
        document, page, args, expected,
      )
      let edit_req = @textedit.PdfTextEdit::{
        page,
        target,
        expected_text: expected,
        replacement_text: replacement,
        style_override: None,
        shift_trailing_in_line: shift_trailing,
      }
      let (updated_doc, reports) = try
        @textedit.apply_text_edits(
          document.copy(),
          [edit_req],
          fonts=@textedit.FontResolver::from_fonts(explicit_fonts),
        )
      catch {
        FallbackGlyphMissing(..) as missing_err =>
          if no_system_fonts {
            raise Runtime(pdflite_cmd_text_error_message(missing_err))
          } else {
            let combined : Array[@textedit.FallbackFontData] = []
            for f in explicit_fonts {
              combined.push(f)
            }
            for f in pdflite_cmd_load_system_fonts() {
              combined.push(f)
            }
            @textedit.apply_text_edits(
              document,
              [edit_req],
              fonts=@textedit.FontResolver::from_fonts(combined),
            ) catch {
              err => raise Runtime(pdflite_cmd_text_error_message(err))
            }
          }
        err => raise Runtime(pdflite_cmd_text_error_message(err))
      } noraise {
        ok => ok
      }
      let expected_pages = updated_doc.endpage()
      let bytes = @pdf.pdf_write_document(updated_doc)
      pdf_verify(bytes, expected_pages)
      let report_jsons : Array[Json] = [
        for r in reports => @json.ToJson::to_json(r)
      ]
      pdf_artifact(
        output,
        bytes,
        Json::object({
          "pages": Json::number(expected_pages.to_double()),
          "edits": Json::array(report_jsons),
        }),
      )
    }
    _ => raise Usage("unknown text action: \{action}")
  }
}
