///|
/// Normalized typographic style traits extracted from a PDF font resource,
/// used to match fallback fonts when an edited character is missing from the
/// original subset font.
#derive(Debug, Eq, ToJson)
pub(all) struct PdfFontStyleProfile {
  basefont : String
  is_serif : Bool
  is_monospace : Bool
  is_bold : Bool
  is_italic : Bool
  is_cjk : Bool
  cap_height_ratio : Double?
}

///|
/// Infer CSS-compatible numeric font weight (`200..800`) from a normalized
/// font name and `is_bold` flag.
pub fn infer_font_weight_from_name(name : String, is_bold : Bool) -> Int32 {
  let lower = name.to_lower()
  if lower.contains("heavy") ||
    lower.contains("black") ||
    lower.contains("extrabold") ||
    lower.contains("ultrabold") ||
    lower.contains("-w8") ||
    lower.contains("-w9") {
    800
  } else if lower.contains("semibold") ||
    lower.contains("demibold") ||
    lower.contains("demi") ||
    lower.contains("-w6") {
    600
  } else if lower.contains("bold") ||
    lower.contains("-w7") ||
    lower.has_prefix("cmbx") ||
    is_bold {
    700
  } else if lower.contains("thin") ||
    lower.contains("hairline") ||
    lower.contains("ultralight") ||
    lower.contains("extralight") ||
    lower.contains("-w0") ||
    lower.contains("-w1") {
    200
  } else if lower.contains("light") || lower.contains("-w2") {
    300
  } else if lower.contains("medium") || lower.contains("-w5") {
    500
  } else {
    400
  }
}

///|
/// Return the CSS-compatible numeric font weight (`200..800`) of `self`.
pub fn PdfFontStyleProfile::font_weight(self : PdfFontStyleProfile) -> Int32 {
  infer_font_weight_from_name(self.basefont, self.is_bold)
}

///|
/// One styled run span within an `EditableTextBlock`, preserving exact per-run
/// font size, font family/weight, fill colour, and bounding box for rich
/// multi-style in-place editing (e.g. inline `0.8em` code spans or syntax-
/// highlighted code tokens).
#derive(Debug, Eq, ToJson)
pub(all) struct EditableTextSpan {
  span_index : Int32
  line_index : Int32
  utf16_start : Int32
  utf16_end : Int32
  text : String
  bbox : @geometry.PdfRectangle
  baseline_origin : @geometry.Point2
  font_size_user : Double
  font_weight : Int32
  font_profile : PdfFontStyleProfile
  fill_colour : @colour.PdfContentColour?
}

///|
/// Editable visual text block in Page User Space: either a single visual line
/// (headings, standalone labels, code lines) or a multi-line wrapped prose
/// paragraph supporting automatic word-wrap reflow within `wrap_width_user`.
#derive(Debug, Eq, ToJson)
pub(all) struct EditableTextBlock {
  page : Int32
  block_id : String
  line_ids : Array[String]
  bbox : @geometry.PdfRectangle
  trimmed_bbox : @geometry.PdfRectangle
  baseline_origin : @geometry.Point2
  baseline_angle_rad : Double
  text : String
  spans : Array[EditableTextSpan]
  is_multiline_paragraph : Bool
  wrap_width_user : Double
  line_leading_user : Double
  first_line_indent_user : Double
  in_form_xobject : Bool
  status : EditabilityStatus
}

///|
/// Replacement text segment tied to an optional `span_index` from the inspected
/// `EditableTextBlock.spans` array so per-span font, size, weight, and colour
/// are preserved across edits.
#derive(Debug, Eq, ToJson)
pub(all) struct PdfRichSegment {
  span_index : Int32?
  text : String
}

///|
/// Rich multi-span / multi-line paragraph block edit operation.
#derive(Debug, Eq, ToJson)
pub(all) struct PdfRichBlockEdit {
  page : Int32
  line_ids : Array[String]
  expected_line_texts : Array[String]
  segments : Array[PdfRichSegment]
  wrap_width_user : Double?
  line_leading_user : Double?
}

///|
/// Whether an extracted text line can be rewritten in place.
#derive(Debug, Eq, ToJson)
pub(all) enum EditabilityStatus {
  Editable
  ReadOnlyType3Font
  ReadOnlyVerticalOrDegenerateMatrix
  ReadOnlyUnmappedEncoding
}

///|
/// Snapshot of one logical text line on a PDF page in Page User Space
/// coordinates (origin at page user-space `(0, 0)`, independent of viewer zoom
/// or rotation).
#derive(Debug, Eq, ToJson)
pub(all) struct EditableTextLine {
  page : Int32
  line_id : String
  bbox : @geometry.PdfRectangle
  baseline_origin : @geometry.Point2
  baseline_angle_rad : Double
  text : String
  font_size_user : Double
  font_profile : PdfFontStyleProfile
  fill_colour : @colour.PdfContentColour?
  in_form_xobject : Bool
  status : EditabilityStatus
}

///|
/// Selector addressing either a full/partial `EditableTextLine` by its snapshot
/// `line_id` (UTF-16 code-unit `char_range`) or a text span by Page User Space
/// bounding-box overlap (`iou_threshold` in `0.0..=1.0`).
#derive(Debug, Eq, ToJson)
pub(all) enum TextEditTarget {
  ByLineId(line_id~ : String, char_range~ : (Int32, Int32)?)
  ByGeometry(bbox~ : @geometry.PdfRectangle, iou_threshold~ : Double)
}

///|
/// Optional visual overrides applied to the replacement run. `None` fields
/// inherit the original text span's size or fill colour.
#derive(Debug, Eq, ToJson)
pub(all) struct TextStyleOverride {
  font_size_user : Double?
  fill_colour : @colour.PdfContentColour?
}

///|
/// One surgical text-replacement operation on a PDF page.
#derive(Debug, Eq, ToJson)
pub(all) struct PdfTextEdit {
  page : Int32
  target : TextEditTarget
  expected_text : String
  replacement_text : String
  style_override : TextStyleOverride?
  shift_trailing_in_line : Bool
}

///|
/// Raw OpenType/TrueType/TTC font bytes supplied as a fallback candidate for
/// characters missing from the original subset font.
#derive(Debug, Eq)
pub(all) struct FallbackFontData {
  basefont_name : String
  bytes : Bytes
  face_index : Int32
}

///|
/// Pluggable fallback font resolver decoupling `pdflite/textedit` from host
/// filesystem or bundled asset storage.
struct FontResolver {
  resolve_fn : (PdfFontStyleProfile, Int32) -> FallbackFontData?
}

///|
/// Resolver that provides no fallback fonts; edits can still reuse any glyphs
/// verified present in the original PDF font resource.
pub fn FontResolver::none() -> FontResolver {
  { resolve_fn: (_, _) => None, }
}

///|
/// Construct a custom `FontResolver` from a `(profile, codepoint)` callback.
pub fn FontResolver::custom(
  resolve : (PdfFontStyleProfile, Int32) -> FallbackFontData?,
) -> FontResolver {
  { resolve_fn: resolve, }
}

///|
fn normalize_font_family_token(name : String) -> String {
  let buf = StringBuilder()
  for ch in name {
    if ch >= 'A' && ch <= 'Z' {
      buf.write_char(ch.to_ascii_lowercase())
    } else if (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn is_light_weight_name(lower : String) -> Bool {
  lower.contains("light") ||
  lower.contains("thin") ||
  lower.contains("hairline")
}

///|
fn font_family_bucket(norm : String) -> Int32 {
  if norm.contains("calibri") || norm.contains("carlito") {
    1
  } else if norm.contains("arial") ||
    norm.contains("helvetica") ||
    norm.contains("liberationsans") ||
    norm.contains("arimo") {
    2
  } else if norm.contains("times") ||
    norm.contains("liberationserif") ||
    norm.contains("tinos") ||
    norm.contains("libertinus") ||
    norm.contains("newcm") ||
    norm.contains("lmroman") ||
    norm.contains("georgia") ||
    norm.contains("cambria") ||
    norm.contains("garamond") ||
    norm.contains("palatino") {
    3
  } else if norm.contains("courier") ||
    norm.contains("liberationmono") ||
    norm.contains("cousine") ||
    norm.contains("menlo") ||
    norm.contains("monaco") ||
    norm.contains("consolas") ||
    norm.contains("dejavusansmono") ||
    norm.contains("firamono") ||
    norm.contains("firacode") ||
    norm.contains("jetbrainsmono") {
    4
  } else if norm.contains("simsun") ||
    norm.contains("fangsong") ||
    norm.contains("stsong") ||
    norm.contains("songti") ||
    norm.contains("fandolsong") ||
    norm.contains("notoserif") ||
    norm.contains("sourcehanserif") {
    5
  } else if norm.contains("yahei") ||
    norm.contains("simhei") ||
    norm.contains("dengxian") ||
    norm.contains("pingfang") ||
    norm.contains("hiraginosans") ||
    norm.contains("stheiti") ||
    norm.contains("heiti") ||
    norm.contains("fandolhei") ||
    norm.contains("notosans") ||
    norm.contains("sourcehansans") {
    6
  } else if norm.contains("kaiti") ||
    norm.contains("stkaiti") ||
    norm.contains("fandolkai") {
    7
  } else {
    0
  }
}

///|
fn strip_vendor_suffix(seg : String) -> String {
  if seg.length() >= 7 && seg.has_suffix("psmt") {
    seg[:seg.length() - 4].to_owned()
  } else if seg.length() >= 5 && seg.has_suffix("mt") {
    seg[:seg.length() - 2].to_owned()
  } else if seg.length() >= 6 && seg.has_suffix("ps") {
    seg[:seg.length() - 2].to_owned()
  } else {
    seg
  }
}

///|
fn is_style_suffix_token(seg : String) -> Bool {
  match seg {
    "bold"
    | "semibold"
    | "demibold"
    | "demi"
    | "extrabold"
    | "ultrabold"
    | "heavy"
    | "black"
    | "italic"
    | "oblique"
    | "bolditalic"
    | "boldoblique"
    | "semibolditalic"
    | "demibolditalic"
    | "regular"
    | "roman"
    | "normal"
    | "book"
    | "medium"
    | "mediumitalic"
    | "light"
    | "lightitalic"
    | "thin"
    | "thinitalic"
    | "hairline"
    | "ultralight"
    | "extralight"
    | "w0"
    | "w1"
    | "w2"
    | "w3"
    | "w4"
    | "w5"
    | "w6"
    | "w7"
    | "w8"
    | "w9" => true
    _ => false
  }
}

///|
fn strip_trailing_style_word(stem : String) -> String {
  for
    suffix in [
      "bolditalic", "boldoblique", "extrabold", "ultrabold", "semibold", "demibold",
      "ultralight", "extralight", "bold", "italic", "oblique", "regular", "medium",
      "light", "heavy", "black",
    ] {
    if stem.length() >= suffix.length() + 3 && stem.has_suffix(suffix) {
      return stem[:stem.length() - suffix.length()].to_owned()
    }
  }
  stem
}

///|
fn normalize_font_family_stem(name : String) -> String {
  let raw_segments : Array[String] = []
  let cur = StringBuilder()
  for ch in name {
    if ch >= 'A' && ch <= 'Z' {
      cur.write_char(ch.to_ascii_lowercase())
    } else if (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') {
      cur.write_char(ch)
    } else if !cur.is_empty() {
      raw_segments.push(cur.to_string())
      cur.reset()
    }
  }
  if !cur.is_empty() {
    raw_segments.push(cur.to_string())
  }
  if raw_segments.is_empty() {
    return ""
  }
  let out = StringBuilder()
  for idx, raw_seg in raw_segments {
    let seg = strip_vendor_suffix(raw_seg)
    if idx > 0 && is_style_suffix_token(seg) {
      continue
    }
    let cleaned = if idx == 0 && raw_segments.length() == 1 {
      strip_trailing_style_word(seg)
    } else {
      seg
    }
    out.write_string(cleaned)
  }
  let res = out.to_string()
  if res.is_empty() {
    normalize_font_family_token(name)
  } else {
    res
  }
}

///|
fn is_bold_style_name(lower : String) -> Bool {
  lower.contains("bold") ||
  lower.contains("semibold") ||
  lower.contains("demi") ||
  lower.contains("heavy") ||
  lower.contains("black") ||
  lower.contains("-w6") ||
  lower.contains("-w7") ||
  lower.contains("-w8") ||
  lower.contains("-w9") ||
  lower.has_prefix("cmbx")
}

///|
fn is_cjk_style_name(lower : String) -> Bool {
  lower.contains("cjk") ||
  lower.contains("song") ||
  lower.contains("hei") ||
  lower.contains("kai") ||
  lower.contains("fang") ||
  lower.contains("yahei") ||
  lower.contains("dengxian") ||
  lower.contains("pingfang") ||
  lower.contains("hiragino") ||
  lower.contains("gothic") ||
  lower.contains("mincho") ||
  lower.contains("ming") ||
  lower.contains("unicode")
}

///|
fn fallback_effective_weight(candidate : FallbackFontData) -> Int32 {
  let lower = candidate.basefont_name.to_lower()
  let name_bold = is_bold_style_name(lower)
  let name_weight = infer_font_weight_from_name(
    candidate.basefont_name,
    name_bold,
  )
  match
    @pdflite.pdf_sfnt_font_weight(
      candidate.bytes,
      face_index=candidate.face_index,
    ) {
    Some(sfnt_weight) =>
      if name_weight >= 600 || sfnt_weight >= 600 {
        name_weight.max(sfnt_weight)
      } else if name_weight != 400 {
        name_weight
      } else {
        sfnt_weight
      }
    None => name_weight
  }
}

///|
/// Return whether `candidate_basefont` belongs to the same normalized typeface
/// family as `self.basefont` after stripping PDF subset tags (`ABCDEF+`),
/// vendor suffixes (`MT`, `PSMT`), and weight/style suffixes (`-Bold`, `-W6`).
pub fn PdfFontStyleProfile::same_family(
  self : PdfFontStyleProfile,
  candidate_basefont : String,
) -> Bool {
  let orig_stem = normalize_font_family_stem(strip_subset_prefix(self.basefont))
  let cand_stem = normalize_font_family_stem(
    strip_subset_prefix(candidate_basefont),
  )
  !orig_stem.is_empty() && orig_stem == cand_stem
}

///|
/// Score how closely `candidate_basefont` (and optional pre-inspected numeric
/// `candidate_weight`) matches `self` for fallback font selection.
pub fn PdfFontStyleProfile::fallback_match_score(
  self : PdfFontStyleProfile,
  candidate_basefont : String,
  candidate_weight? : Int32,
) -> Int32 {
  let orig_clean = strip_subset_prefix(self.basefont)
  let cand_clean = strip_subset_prefix(candidate_basefont)
  let orig_lower = orig_clean.to_lower()
  let lower = cand_clean.to_lower()
  let orig_norm = normalize_font_family_token(orig_clean)
  let cand_norm = normalize_font_family_token(cand_clean)
  let orig_stem = normalize_font_family_stem(orig_clean)
  let cand_stem = normalize_font_family_stem(cand_clean)
  let mut score = 0
  if !orig_stem.is_empty() && orig_stem == cand_stem {
    score += 95
    if !orig_norm.is_empty() && orig_norm == cand_norm {
      score += 4
    }
  } else {
    let shorter_len = orig_stem.length().min(cand_stem.length())
    if shorter_len >= 4 &&
      (orig_stem.contains(cand_stem) || cand_stem.contains(orig_stem)) {
      score += 50 + shorter_len.min(25)
    } else {
      let orig_bucket = font_family_bucket(orig_norm)
      if orig_bucket > 0 && orig_bucket == font_family_bucket(cand_norm) {
        score += 40
      }
    }
  }
  let cand_mono = lower.contains("mono") ||
    lower.contains("courier") ||
    lower.contains("code") ||
    lower.contains("consolas") ||
    lower.contains("menlo") ||
    lower.contains("monaco")
  let cand_serif = !cand_mono &&
    (
      lower.contains("serif") ||
      lower.contains("times") ||
      lower.contains("song") ||
      lower.contains("mincho") ||
      lower.contains("ming") ||
      lower.contains("georgia") ||
      lower.contains("cambria") ||
      lower.contains("garamond") ||
      lower.contains("palatino") ||
      lower.contains("libertinus")
    )
  let name_bold = is_bold_style_name(lower)
  let cand_weight = match candidate_weight {
    Some(w) => w
    None => infer_font_weight_from_name(candidate_basefont, name_bold)
  }
  let cand_bold = name_bold || cand_weight >= 600
  let cand_italic = lower.contains("italic") || lower.contains("oblique")
  if self.is_monospace == cand_mono {
    score += 18
  }
  if self.is_serif == cand_serif {
    score += 10
  }
  if self.is_cjk == is_cjk_style_name(lower) {
    score += 6
  }
  let orig_weight = self.font_weight()
  let weight_diff = (orig_weight - cand_weight).abs()
  if weight_diff == 0 {
    score += 24
  } else if weight_diff <= 100 {
    score += 16
  } else if weight_diff <= 150 {
    score += 4
  } else {
    score -= 20
  }
  if self.is_bold == cand_bold {
    score += 12
  } else {
    score -= 12
  }
  if self.is_italic == cand_italic {
    score += 4
  }
  let orig_light = !self.is_bold && is_light_weight_name(orig_lower)
  let cand_light = !cand_bold &&
    (is_light_weight_name(lower) || cand_weight <= 300)
  if orig_light != cand_light {
    score -= 8
  }
  score
}

///|
/// Build a `FontResolver` from an in-memory catalog of fallback fonts.
///
/// For each missing `codepoint`, selects the highest-scoring style match whose
/// OpenType/TrueType `cmap` covers `codepoint` with a non-`.notdef` glyph.
pub fn FontResolver::from_fonts(
  fonts : ArrayView[FallbackFontData],
) -> FontResolver {
  let catalog : Array[(FallbackFontData, Int32)] = [
    for f in fonts => (f, fallback_effective_weight(f))
  ]
  {
    resolve_fn: (profile, codepoint) => {
      let mut best : (Int32, FallbackFontData)? = None
      for entry in catalog {
        let (candidate, cand_weight) = entry
        if !@pdflite.pdf_sfnt_has_glyph(
            candidate.bytes,
            codepoint,
            face_index=candidate.face_index,
          ) {
          continue
        }
        let score = profile.fallback_match_score(
          candidate.basefont_name,
          candidate_weight=cand_weight,
        )
        match best {
          Some((best_score, _)) if best_score >= score => ()
          _ => best = Some((score, candidate))
        }
      }
      best.map(pair => pair.1)
    },
  }
}

///|
/// Resolve a fallback font covering `codepoint` for `profile`.
pub fn FontResolver::resolve(
  self : FontResolver,
  profile : PdfFontStyleProfile,
  codepoint : Int32,
) -> FallbackFontData? {
  (self.resolve_fn)(profile, codepoint)
}

///|
/// Diagnostic summary emitted for each applied text edit.
#derive(Debug, Eq, ToJson)
pub(all) struct AppliedTextEdit {
  page : Int32
  line_id : String
  old_bbox : @geometry.PdfRectangle
  new_bbox : @geometry.PdfRectangle
  reused_original_glyphs : Int32
  fallback_glyphs : Int32
  embedded_fallback_fonts : Array[String]
}

///|
/// Typed errors raised by `pdflite/textedit` inspection, target resolution,
/// and surgical rewrite operations.
#derive(Debug, Eq, ToJson)
pub(all) suberror PdfTextEditError {
  Pdf(@core.PdfError)
  PageOutOfRange(Int32)
  InvalidCharRange(start~ : Int32, end~ : Int32, length~ : Int32)
  OverlappingEditsOnLine(page~ : Int32, line_id~ : String)
  TargetNotFound(page~ : Int32, expected~ : String)
  AmbiguousTarget(page~ : Int32, candidates~ : Int32)
  TextMismatch(expected~ : String, actual~ : String)
  NotEditable(EditabilityStatus)
  FallbackGlyphMissing(codepoint~ : Int32, basefont~ : String)
}
