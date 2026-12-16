///|
fn pdf_verified_is_whitespace_codepoint(codepoint : Int32) -> Bool {
  codepoint == 0x09 ||
  codepoint == 0x20 ||
  codepoint == 0xA0 ||
  codepoint == 0x1680 ||
  (codepoint >= 0x2000 && codepoint <= 0x200B) ||
  codepoint == 0x202F ||
  codepoint == 0x205F ||
  codepoint == 0x3000
}

///|
fn pdf_verified_sfnt_gid_has_outline(
  font_ref : @read_fonts.FontRef,
  num_glyphs : Int32,
  gid : Int32,
  codepoint : Int32,
) -> Bool {
  if gid <= 0 || gid >= num_glyphs {
    return false
  }
  if pdf_verified_is_whitespace_codepoint(codepoint) {
    return true
  }
  match
    (
      try font_ref.loca(None) catch {
        _ => None
      } noraise {
        v => Some(v)
      },
      try font_ref.glyf() catch {
        _ => None
      } noraise {
        v => Some(v)
      },
    ) {
    (Some(loca), Some(glyf)) =>
      try loca.get_glyf(@font_types.GlyphId::from_int(gid), glyf) catch {
        _ => false
      } noraise {
        Some(_) => true
        None => false
      }
    _ => true
  }
}

///|
fn pdf_verified_notdef_name() -> @core.PdfName {
  @core.pdf_name_of_bytes(b"/.notdef")
}

///|
/// Verified reverse encoder mapping Unicode codepoints to character codes (or
/// CIDs) and 1.0-em advance widths for an existing PDF font resource.
///
/// Unlike unverified encoding-table reverse lookup, this encoder validates
/// embedded subset font programs so stripped glyphs (`GID == 0` or zero-byte
/// `glyf` slots) are rejected instead of rendering `.notdef` boxes.
pub struct PdfVerifiedFontEncoder {
  priv font : PdfFont
  priv is_type3 : Bool
  priv known : Map[Int32, (Int32, Double)]
  priv unembedded_extractor : PdfTextExtractor?
  priv identity_sfnt : (@read_fonts.FontRef, Int32)?
}

///|
/// Return the underlying parsed `PdfFont`.
pub fn PdfVerifiedFontEncoder::font(self : PdfVerifiedFontEncoder) -> PdfFont {
  self.font
}

///|
/// Return whether the underlying font is a Type 3 procedural font.
pub fn PdfVerifiedFontEncoder::is_type3(self : PdfVerifiedFontEncoder) -> Bool {
  self.is_type3
}

///|
fn PdfVerifiedFontEncoder::width_em_of_charcode(
  self : PdfVerifiedFontEncoder,
  charcode : Int32,
) -> Double {
  let divisor = match self.font {
    PdfFontSimple({ fonttype: PdfType3(_), .. }) => 1.0
    _ => 1000.0
  }
  self.font.content_width_of_charcode(charcode).0 / divisor
}

///|
/// Look up a verified character code (or CID) and its 1.0-em advance width for
/// `codepoint`, or `None` when the glyph is absent from this font resource.
pub fn PdfVerifiedFontEncoder::encode(
  self : PdfVerifiedFontEncoder,
  codepoint : Int32,
) -> (Int32, Double)? {
  if self.is_type3 {
    return None
  }
  if self.known.get(codepoint) is Some(entry) {
    return Some(entry)
  }
  if self.identity_sfnt is Some((font_ref, num_glyphs)) {
    if pdf_sfnt_fontref_cmap_glyph(font_ref, codepoint) is Some(gid) &&
      pdf_verified_sfnt_gid_has_outline(font_ref, num_glyphs, gid, codepoint) {
      let width_em = self.width_em_of_charcode(gid)
      let result = (gid, width_em)
      self.known[codepoint] = result
      return Some(result)
    }
  }
  if self.unembedded_extractor is Some(extractor) {
    if extractor.charcode_of_codepoint(codepoint) is Some(charcode) {
      let encodable = try self.font.encode_text_charcode(charcode) catch {
        _ => false
      } noraise {
        _ => true
      }
      if encodable {
        let width_em = self.width_em_of_charcode(charcode)
        let result = (charcode, width_em)
        self.known[codepoint] = result
        return Some(result)
      }
    }
  }
  None
}

///|
/// Encode `codepoint` directly into raw PDF string bytes and its 1.0-em advance
/// width when verified present in this font resource.
pub fn PdfVerifiedFontEncoder::encode_bytes(
  self : PdfVerifiedFontEncoder,
  codepoint : Int32,
) -> (@core.PdfBytes, Double)? {
  guard self.encode(codepoint) is Some((charcode, width_em)) else {
    return None
  }
  try self.font.encode_text_charcode(charcode) catch {
    _ => None
  } noraise {
    bytes => Some((bytes, width_em))
  }
}

///|
fn PdfDocument::pdf_verified_read_embedded_sfnt(
  self : PdfDocument,
  fontfile : PdfFontFile?,
) -> (@read_fonts.FontRef, Int32)? {
  guard fontfile is Some(ff) else { return None }
  let raw = try
    self.pdf_decode_stream(PdfIndirect(ff.object_number())).stream_bytes()
  catch {
    _ => return None
  } noraise {
    b => b
  }
  let font_ref = @read_fonts.FontRef::new(raw) catch { _ => return None }
  let num_glyphs = try font_ref.maxp() catch {
    _ => return None
  } noraise {
    maxp => maxp.num_glyphs()
  }
  if num_glyphs <= 0 {
    None
  } else {
    Some((font_ref, num_glyphs))
  }
}

///|
fn pdf_verified_populate_tounicode(
  known : Map[Int32, (Int32, Double)],
  font : PdfFont,
  tounicode : ArrayView[(Int32, @core.PdfBytes)],
  code_allowed : (Int32, Int32) -> Bool,
) -> Unit {
  let divisor = match font {
    PdfFontSimple({ fonttype: PdfType3(_), .. }) => 1.0
    _ => 1000.0
  }
  for entry in tounicode {
    let (charcode, utf16be) = entry
    let single = try pdf_codepoints_of_utf16be(utf16be) catch {
      _ => None
    } noraise {
      [cp] => Some(cp)
      _ => None
    }
    guard single is Some(cp) else { continue }
    if !code_allowed(charcode, cp) {
      continue
    }
    let encodable = try font.encode_text_charcode(charcode) catch {
      _ => false
    } noraise {
      _ => true
    }
    if encodable && !known.contains(cp) {
      let width_em = font.content_width_of_charcode(charcode).0 / divisor
      known[cp] = (charcode, width_em)
    }
  }
}

///|
/// Build a verified reverse encoder for a PDF font dictionary object.
pub fn PdfDocument::verified_font_encoder(
  self : PdfDocument,
  font_obj : @syntax.PdfObject,
) -> PdfVerifiedFontEncoder raise @core.PdfError {
  let font = self.read_font(font_obj)
  let known : Map[Int32, (Int32, Double)] = Map([])
  let notdef = pdf_verified_notdef_name()
  match font {
    PdfFontStandard(_) => {
      let extractor = font.text_extractor()
      for code in 0..<256 {
        let raw = Bytes::from_array([code.to_byte()])
        let glyphs = extractor.glyphnames_and_codepoints_of_text(raw) catch {
          _ => continue
        }
        if glyphs is [g] && g.glyphname != notdef && g.codepoints is [cp] {
          let width_em = font.content_width_of_charcode(code).0 / 1000.0
          if (width_em > 0.0 || pdf_verified_is_whitespace_codepoint(cp)) &&
            !known.contains(cp) {
            known[cp] = (code, width_em)
          }
        }
      }
      {
        font,
        is_type3: false,
        known,
        unembedded_extractor: None,
        identity_sfnt: None,
      }
    }
    PdfFontSimple({ fonttype: PdfType3(_), .. }) =>
      {
        font,
        is_type3: true,
        known,
        unembedded_extractor: None,
        identity_sfnt: None,
      }
    PdfFontSimple(simple) => {
      let fontfile = match simple.fontdescriptor {
        Some(d) => d.fontfile
        None => None
      }
      let sfnt = self.pdf_verified_read_embedded_sfnt(fontfile)
      let in_range = (code : Int32) => {
        code >= 0 &&
        code <= 255 &&
        (
          simple.widths.is_empty() ||
          (code >= simple.firstchar && code <= simple.lastchar)
        )
      }
      let sfnt_verifies_simple = (code : Int32, cp : Int32) => {
        match (fontfile, sfnt) {
          (None, _) => true
          (Some(PdfFontFile2(_)), Some((font_ref, num_glyphs))) => {
            let gid_opt = match
              pdf_sfnt_fontref_cmap_glyph(font_ref, cp, allow_symbol=true) {
              Some(gid) => Some(gid)
              None =>
                pdf_sfnt_fontref_cmap_glyph(font_ref, code, allow_symbol=true)
            }
            match gid_opt {
              Some(gid) =>
                pdf_verified_sfnt_gid_has_outline(font_ref, num_glyphs, gid, cp)
              None => false
            }
          }
          (Some(_), _) => false
        }
      }
      match simple.fontdescriptor {
        Some({ tounicode: Some(tounicode), .. }) =>
          pdf_verified_populate_tounicode(known, font, tounicode, (code, cp) => {
            if !in_range(code) {
              false
            } else if sfnt is Some((font_ref, num_glyphs)) &&
              font_ref.data_for_tag("cmap") is Some(_) {
              // When the embedded TrueType subset keeps a cmap, also check
              // that its outline was not stripped; implicit format-6 cmaps map
              // by `code` while Unicode cmaps map by `cp`.
              let by_cp = pdf_sfnt_fontref_cmap_glyph(
                font_ref,
                cp,
                allow_symbol=true,
              )
              let by_code = pdf_sfnt_fontref_cmap_glyph(
                font_ref,
                code,
                allow_symbol=true,
              )
              match (by_cp, by_code) {
                (Some(gid), _) =>
                  pdf_verified_sfnt_gid_has_outline(
                    font_ref, num_glyphs, gid, cp,
                  )
                (None, Some(gid)) =>
                  pdf_verified_sfnt_gid_has_outline(
                    font_ref, num_glyphs, gid, cp,
                  )
                (None, None) => num_glyphs > 1
              }
            } else {
              true
            }
          })
        _ => {
          let extractor = font.text_extractor()
          let charset = match simple.fontdescriptor {
            Some(d) => d.charset
            None => None
          }
          for code in 0..<256 {
            if !in_range(code) {
              continue
            }
            let raw = Bytes::from_array([code.to_byte()])
            let glyphs = extractor.glyphnames_and_codepoints_of_text(raw) catch {
              _ => continue
            }
            guard glyphs is [g] && g.glyphname != notdef && g.codepoints is [cp] else {
              continue
            }
            let width_ok = simple.widths.is_empty() ||
              simple.widths[code - simple.firstchar] > 0 ||
              pdf_verified_is_whitespace_codepoint(cp)
            if !width_ok {
              continue
            }
            let verified = match fontfile {
              None => true
              Some(PdfFontFile2(_)) => sfnt_verifies_simple(code, cp)
              Some(PdfFontFile(_)) | Some(PdfFontFile3(_)) =>
                match charset {
                  Some(names) => names.contains(g.glyphname)
                  None => false
                }
            }
            if verified && !known.contains(cp) {
              let width_em = font.content_width_of_charcode(code).0 / 1000.0
              known[cp] = (code, width_em)
            }
          }
        }
      }
      {
        font,
        is_type3: false,
        known,
        unembedded_extractor: None,
        identity_sfnt: None,
      }
    }
    PdfFontCIDKeyed(cid) => {
      let descriptor = cid.composite.cid_fontdescriptor
      let sfnt = self.pdf_verified_read_embedded_sfnt(descriptor.fontfile)
      let is_identity = cid.encoding.is_identity_h()
      match descriptor.tounicode {
        Some(tounicode) => {
          pdf_verified_populate_tounicode(known, font, tounicode, (code, cp) => {
            if code <= 0 {
              false
            } else if is_identity && sfnt is Some((font_ref, num_glyphs)) {
              pdf_verified_sfnt_gid_has_outline(font_ref, num_glyphs, code, cp)
            } else {
              true
            }
          })
          {
            font,
            is_type3: false,
            known,
            unembedded_extractor: None,
            identity_sfnt: None,
          }
        }
        None => {
          let unembedded_extractor = match descriptor.fontfile {
            None if !is_identity && !cid.encoding.is_identity_v() =>
              Some(font.text_extractor())
            _ => None
          }
          let identity_sfnt = if is_identity { sfnt } else { None }
          { font, is_type3: false, known, unembedded_extractor, identity_sfnt, }
        }
      }
    }
  }
}
