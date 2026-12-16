///|
/// Byte span and decoded character code of one character in a PDF text string.
#derive(Debug, Eq, ToJson)
pub(all) struct PdfTextCharcodeSpan {
  charcode : Int32
  start_byte : Int32
  end_byte : Int32
}

///|
fn pdf_text_predefined_mixed_byte_charcode_spans(
  name : @core.PdfName,
  text : BytesView,
) -> Array[PdfTextCharcodeSpan] raise @core.PdfError {
  let spans : Array[PdfTextCharcodeSpan] = Array(capacity=text.length())
  let codes : Array[Int32] = []
  let shift_jis = pdf_text_predefined_cmap_uses_shift_jis_charcodes(name)
  let b5pc = pdf_text_predefined_cmap_uses_b5pc_charcodes(name)
  let cns1_b5 = pdf_text_predefined_cmap_uses_cns1_b5_charcodes(name)
  let cns_euc = pdf_text_predefined_cmap_uses_cns_euc_charcodes(name)
  let hkscs = pdf_text_predefined_cmap_uses_hkscs_charcodes(name)
  let gbpc_euc = pdf_text_predefined_cmap_uses_gbpc_euc_charcodes(name)
  let hojo_euc = pdf_text_predefined_cmap_uses_hojo_euc_charcodes(name)
  let ksc_euc = pdf_text_predefined_cmap_uses_ksc_euc_charcodes(name)
  let kscpc_euc = pdf_text_predefined_cmap_uses_kscpc_euc_charcodes(name)
  let gbk2k = pdf_text_predefined_cmap_uses_gbk2k_charcodes(name)
  let gbk = pdf_text_predefined_cmap_uses_gbk_charcodes(name)
  let mut index = 0
  while index < text.length() {
    let start_byte = index
    let first = text[index].to_int()
    if shift_jis {
      if pdf_text_shift_jis_lead_byte(first) {
        index = pdf_text_push_two_byte_charcode(codes, text, index)
      } else {
        codes.push(first)
        index += 1
      }
    } else if hojo_euc {
      index = pdf_text_push_three_byte_charcode(codes, text, index)
    } else if gbk2k &&
      index + 1 < text.length() &&
      pdf_text_gbk2k_four_byte_prefix(first, text[index + 1].to_int()) {
      index = pdf_text_push_four_byte_charcode(codes, text, index)
    } else if cns_euc && first == 0x8E {
      index = pdf_text_push_four_byte_charcode(codes, text, index)
    } else if first < 0x80 ||
      (cns_euc && first == 0x80) ||
      (
        b5pc &&
        (
          first == 0x80 ||
          (first >= 0x83 && first <= 0xA0) ||
          (first >= 0xFD && first <= 0xFF)
        )
      ) ||
      (
        gbpc_euc &&
        (
          first == 0x80 ||
          (first >= 0x83 && first <= 0xA0) ||
          (first >= 0xFD && first <= 0xFF)
        )
      ) ||
      (ksc_euc && first == 0x80) ||
      (
        kscpc_euc &&
        ((first >= 0x80 && first <= 0x9F) || first == 0xFE || first == 0xFF)
      ) ||
      (cns1_b5 && first == 0x80) ||
      (hkscs && first == 0x80) ||
      (gbk && (first == 0x80 || first == 0xFF)) {
      codes.push(first)
      index += 1
    } else {
      index = pdf_text_push_two_byte_charcode(codes, text, index)
    }
    spans.push({
      charcode: codes[codes.length() - 1],
      start_byte,
      end_byte: index,
    })
  }
  spans
}

///|
fn pdf_text_predefined_cmap_charcode_spans(
  name : @core.PdfName,
  text : BytesView,
) -> Array[PdfTextCharcodeSpan] raise @core.PdfError {
  if pdf_text_predefined_cmap_uses_utf8_charcodes(name) {
    let spans : Array[PdfTextCharcodeSpan] = Array(capacity=text.length())
    let codes : Array[Int32] = []
    let mut index = 0
    while index < text.length() {
      let start_byte = index
      index = pdf_text_push_utf8_charcode(codes, text, index)
      spans.push({
        charcode: codes[codes.length() - 1],
        start_byte,
        end_byte: index,
      })
    }
    spans
  } else if pdf_text_predefined_cmap_uses_utf16_charcodes(name) {
    guard text.length() % 2 == 0 else { raise BadText }
    let spans : Array[PdfTextCharcodeSpan] = Array(capacity=text.length() / 2)
    let codes : Array[Int32] = []
    let mut index = 0
    while index < text.length() {
      let start_byte = index
      index = pdf_text_push_utf16_charcode(codes, text, index)
      spans.push({
        charcode: codes[codes.length() - 1],
        start_byte,
        end_byte: index,
      })
    }
    spans
  } else if pdf_text_predefined_cmap_uses_utf32_charcodes(name) {
    guard text.length() % 4 == 0 else { raise BadText }
    let spans : Array[PdfTextCharcodeSpan] = Array(capacity=text.length() / 4)
    let codes : Array[Int32] = []
    let mut index = 0
    while index < text.length() {
      let start_byte = index
      index = pdf_text_push_utf32_charcode(codes, text, index)
      spans.push({
        charcode: codes[codes.length() - 1],
        start_byte,
        end_byte: index,
      })
    }
    spans
  } else if pdf_text_predefined_cmap_uses_mixed_byte_charcodes(name) {
    pdf_text_predefined_mixed_byte_charcode_spans(name, text)
  } else if name == pdf_text_identity_h_name ||
    name == pdf_text_identity_v_name ||
    pdf_text_predefined_cmap_uses_two_byte_charcodes(name) {
    guard text.length() % 2 == 0 else { raise BadText }
    let spans : Array[PdfTextCharcodeSpan] = Array(capacity=text.length() / 2)
    let codes : Array[Int32] = []
    let mut index = 0
    while index < text.length() {
      let start_byte = index
      index = pdf_text_push_two_byte_charcode(codes, text, index)
      spans.push({
        charcode: codes[codes.length() - 1],
        start_byte,
        end_byte: index,
      })
    }
    spans
  } else {
    [
      for i, byte in text => {
        { charcode: byte.to_int(), start_byte: i, end_byte: i + 1, }
      }
    ]
  }
}

///|
fn pdf_text_parsed_cmap_charcode_spans(
  parsed : PdfParsedCMap,
  text : BytesView,
) -> Array[PdfTextCharcodeSpan] raise @core.PdfError {
  guard parsed.codespaces.length() > 0 ||
    pdf_text_parsed_cmap_has_identity_base(parsed) else {
    match pdf_text_parsed_cmap_predefined_base(parsed) {
      Some(name) => return pdf_text_predefined_cmap_charcode_spans(name, text)
      None =>
        return [
          for i, byte in text => {
            { charcode: byte.to_int(), start_byte: i, end_byte: i + 1, }
          }
        ]
    }
  }
  let spans : Array[PdfTextCharcodeSpan] = Array(capacity=text.length())
  let mut index = 0
  while index < text.length() {
    let next = match pdf_text_parsed_cmap_next_charcode(parsed, text, index) {
      Some((local_code, length)) =>
        match pdf_text_parsed_cmap_identity_charcode(parsed, text, index) {
          Some((identity_code, identity_length)) if identity_length > length =>
            Some((identity_code, identity_length))
          _ => Some((local_code, length))
        }
      None => pdf_text_parsed_cmap_identity_charcode(parsed, text, index)
    }
    match next {
      Some((charcode, length)) => {
        spans.push({ charcode, start_byte: index, end_byte: index + length, })
        index += length
      }
      None => raise BadText
    }
  }
  spans
}

///|
fn PdfFont::pdf_text_fixed_or_single_byte_charcode_spans(
  self : PdfFont,
  text : BytesView,
) -> Array[PdfTextCharcodeSpan] raise @core.PdfError {
  if self.uses_two_byte_codes() {
    guard text.length() % 2 == 0 else { raise BadText }
    let spans : Array[PdfTextCharcodeSpan] = Array(capacity=text.length() / 2)
    let codes : Array[Int32] = []
    let mut index = 0
    while index < text.length() {
      let start_byte = index
      index = pdf_text_push_two_byte_charcode(codes, text, index)
      spans.push({
        charcode: codes[codes.length() - 1],
        start_byte,
        end_byte: index,
      })
    }
    spans
  } else {
    [
      for i, byte in text => {
        { charcode: byte.to_int(), start_byte: i, end_byte: i + 1, }
      }
    ]
  }
}

///|
/// Segment raw PDF text string bytes into character codes paired with their
/// `[start_byte, end_byte)` byte offsets in `text`.
///
/// Handles single-byte simple/standard fonts, fixed two-byte composite fonts,
/// variable-width predefined CJK/UTF CMaps, and parsed external CMaps.
pub fn PdfFont::text_charcode_spans(
  self : PdfFont,
  text : BytesView,
) -> Array[PdfTextCharcodeSpan] raise @core.PdfError {
  match self {
    PdfFontCIDKeyed(font) =>
      match font.encoding {
        PdfPredefinedCMap(name) =>
          pdf_text_predefined_cmap_charcode_spans(name, text)
        PdfExternalCMap(_, parsed) =>
          pdf_text_parsed_cmap_charcode_spans(parsed, text)
        _ => self.pdf_text_fixed_or_single_byte_charcode_spans(text)
      }
    _ => self.pdf_text_fixed_or_single_byte_charcode_spans(text)
  }
}

///|
/// Encode one font character code back into raw PDF text string bytes
/// compatible with `self`'s encoding and CMap codespace rules.
pub fn PdfFont::encode_text_charcode(
  self : PdfFont,
  charcode : Int32,
) -> @core.PdfBytes raise @core.PdfError {
  match self {
    PdfFontStandard(_) | PdfFontSimple(_) =>
      Bytes::from_array([@core.pdf_byte_of_int(charcode)])
    PdfFontCIDKeyed(font) => {
      let fixed_two = match font.encoding {
        PdfPredefinedCMap(name) =>
          name == pdf_text_identity_h_name ||
          name == pdf_text_identity_v_name ||
          (
            !pdf_text_predefined_cmap_uses_utf8_charcodes(name) &&
            !pdf_text_predefined_cmap_uses_utf16_charcodes(name) &&
            !pdf_text_predefined_cmap_uses_utf32_charcodes(name) &&
            !pdf_text_predefined_cmap_uses_mixed_byte_charcodes(name) &&
            pdf_text_predefined_cmap_uses_two_byte_charcodes(name)
          )
        PdfCMap(_) => self.uses_two_byte_codes()
        PdfExternalCMap(_, _) => false
      }
      if fixed_two {
        guard charcode >= 0 && charcode <= 0xFFFF else {
          raise InvalidByte(charcode)
        }
        return Bytes::from_array([
          (charcode >> 8).to_byte(),
          (charcode & 0xFF).to_byte(),
        ])
      }
      let candidates : Array[Bytes] = []
      if charcode >= 0 && charcode <= 0xFF {
        candidates.push(Bytes::from_array([charcode.to_byte()]))
        candidates.push(Bytes::from_array([b'\x00', charcode.to_byte()]))
      } else if charcode >= 0 && charcode <= 0xFFFF {
        candidates.push(
          Bytes::from_array([
            (charcode >> 8).to_byte(),
            (charcode & 0xFF).to_byte(),
          ]),
        )
      } else if charcode >= 0 && charcode <= 0xFFFFFF {
        candidates.push(
          Bytes::from_array([
            ((charcode >> 16) & 0xFF).to_byte(),
            ((charcode >> 8) & 0xFF).to_byte(),
            (charcode & 0xFF).to_byte(),
          ]),
        )
      } else {
        candidates.push(
          Bytes::from_array([
            ((charcode >> 24) & 0xFF).to_byte(),
            ((charcode >> 16) & 0xFF).to_byte(),
            ((charcode >> 8) & 0xFF).to_byte(),
            (charcode & 0xFF).to_byte(),
          ]),
        )
      }
      if charcode >= 0 && charcode <= 0xFFFFFF {
        candidates.push(
          Bytes::from_array([
            b'\x00',
            ((charcode >> 16) & 0xFF).to_byte(),
            ((charcode >> 8) & 0xFF).to_byte(),
            (charcode & 0xFF).to_byte(),
          ]),
        )
      }
      for candidate in candidates {
        let matched = try self.pdf_text_charcodes_of_text(candidate) catch {
          _ => false
        } noraise {
          decoded => decoded.length() == 1 && decoded[0] == charcode
        }
        if matched {
          return candidate
        }
      }
      raise BadText
    }
  }
}
