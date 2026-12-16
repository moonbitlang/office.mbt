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
fn fallback_style_score(
  profile : PdfFontStyleProfile,
  candidate : FallbackFontData,
) -> Int32 {
  let lower = candidate.basefont_name.to_lower()
  let cand_mono = lower.contains("mono") ||
    lower.contains("courier") ||
    lower.contains("code") ||
    lower.contains("consolas")
  let cand_serif = !cand_mono &&
    (
      lower.contains("serif") ||
      lower.contains("times") ||
      lower.contains("song") ||
      lower.contains("mincho") ||
      lower.contains("ming")
    )
  let cand_bold = lower.contains("bold") ||
    lower.contains("semibold") ||
    lower.contains("heavy") ||
    lower.contains("black")
  let cand_italic = lower.contains("italic") || lower.contains("oblique")
  let mut score = 0
  if profile.is_monospace == cand_mono {
    score += 8
  }
  if profile.is_serif == cand_serif {
    score += 4
  }
  if profile.is_bold == cand_bold {
    score += 2
  }
  if profile.is_italic == cand_italic {
    score += 1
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
