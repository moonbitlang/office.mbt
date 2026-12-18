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
pub struct FontResolver {
  priv resolve_fn : (PdfFontStyleProfile, Int32) -> FallbackFontData?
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
      buf.write_char(Int32::unsafe_to_char(ch.to_int() + 32))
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
fn fallback_style_score(
  profile : PdfFontStyleProfile,
  candidate : FallbackFontData,
) -> Int32 {
  let orig_lower = profile.basefont.to_lower()
  let lower = candidate.basefont_name.to_lower()
  let orig_norm = normalize_font_family_token(profile.basefont)
  let cand_norm = normalize_font_family_token(candidate.basefont_name)
  let mut score = 0
  if !orig_norm.is_empty() && orig_norm == cand_norm {
    score += 100
  } else {
    let shorter_len = orig_norm.length().min(cand_norm.length())
    if shorter_len >= 4 &&
      (orig_norm.contains(cand_norm) || cand_norm.contains(orig_norm)) {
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
  let cand_bold = lower.contains("bold") ||
    lower.contains("semibold") ||
    lower.contains("demi") ||
    lower.contains("heavy") ||
    lower.contains("black") ||
    lower.contains("-w6") ||
    lower.contains("-w7") ||
    lower.contains("-w8")
  let cand_italic = lower.contains("italic") || lower.contains("oblique")
  if profile.is_monospace == cand_mono {
    score += 16
  }
  if profile.is_serif == cand_serif {
    score += 8
  }
  if profile.is_bold == cand_bold {
    score += 4
  }
  if profile.is_italic == cand_italic {
    score += 2
  }
  if is_light_weight_name(orig_lower) != is_light_weight_name(lower) {
    score -= 6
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
  let catalog = fonts.to_owned()
  {
    resolve_fn: (profile, codepoint) => {
      let mut best : (Int32, FallbackFontData)? = None
      for candidate in catalog {
        if !@pdflite.pdf_sfnt_has_glyph(
            candidate.bytes,
            codepoint,
            face_index=candidate.face_index,
          ) {
          continue
        }
        let score = fallback_style_score(profile, candidate)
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
