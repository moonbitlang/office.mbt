///|
/// All dynamic fields in a presentation use one instant. Defer reading the
/// host clock until a slide actually requests the date.
priv struct FieldValues {
  first_slide : Int64
  mut today : @time.PlainDate?
}

///|
fn FieldValues::text(
  self : FieldValues,
  slide : Int32,
  field : @slide.Field,
) -> String raise {
  match field.field_type.to_lower() {
    "slidenum" => (self.first_slide + slide.to_int64() - 1).to_string()
    "datetime1" => {
      let date = match self.today {
        Some(d) => d
        None => {
          let zone = @time.local_zone() catch { _ => @time.utc_zone }
          let d = @time.unix(
            (@env.now() / 1000UL).reinterpret_as_int64(),
            zone~,
          ).to_plain_date()
          self.today = Some(d)
          d
        }
      }
      let y = date.year()
      let m = date.month()
      let d = date.day()
      match field.properties.lang.to_lower() {
        "en-us" => "\{m}/\{d}/\{y}"
        "en-gb" | "fr-fr" => "\{d}/\{m}/\{y}"
        "de-de" => "\{d}.\{m}.\{y}"
        _ => "\{y}/\{m}/\{d}"
      }
    }
    _ => field.text
  }
}

///|
/// List state is local to a text body. Subordinate lists restart when the
/// containing item changes, and continuing a parent preserves its count.
priv struct ListCounter {
  levels : Array[(@slide.AutoNumType, Int32, Int32)?]
}

///|
fn ListCounter::marker(
  self : ListCounter,
  context : SlideContext,
  paragraph : @slide.ParagraphProperties,
) -> String? raise {
  let level = paragraph.level
  guard level >= 0 && level < self.levels.length() else {
    raise InvalidPresentation("invalid list level in \{context.part}")
  }
  for i in (level + 1)..<self.levels.length() {
    self.levels[i] = None
  }
  let old = self.levels[level]
  self.levels[level] = None
  match paragraph.bullet {
    Some(Char(marker)) => Some(marker)
    Some(AutoNum(kind, start)) => {
      guard start > 0 && start <= 32767 else {
        raise InvalidPresentation("invalid list start in \{context.part}")
      }
      let value = match old {
        Some((previous, initial, count)) if previous == kind &&
          (start == initial || start == 1) => count + 1
        _ => start
      }
      self.levels[level] = Some((kind, start, value))
      let formatted = match kind {
        RomanUcPeriod | RomanUcParenR | RomanUcParenBoth =>
          @numbering.format_counter(value, UpperRoman)
        RomanLcPeriod | RomanLcParenR | RomanLcParenBoth =>
          @numbering.format_counter(value, LowerRoman)
        AlphaUcPeriod | AlphaUcParenR | AlphaUcParenBoth =>
          @numbering.format_counter(value, UpperLetter)
        AlphaLcPeriod | AlphaLcParenR | AlphaLcParenBoth =>
          @numbering.format_counter(value, LowerLetter)
        ArabicPlain | ArabicPeriod | ArabicParenR | ArabicParenBoth =>
          value.to_string()
        _ => {
          approximate(context, "automatic numbering format in \{context.part}")
          value.to_string()
        }
      }
      Some(
        match kind {
          ArabicPlain => formatted
          ArabicParenR
          | RomanUcParenR
          | RomanLcParenR
          | AlphaUcParenR
          | AlphaLcParenR => formatted + ")"
          ArabicParenBoth
          | RomanUcParenBoth
          | RomanLcParenBoth
          | AlphaUcParenBoth
          | AlphaLcParenBoth => "(" + formatted + ")"
          _ => formatted + "."
        },
      )
    }
    Some(Picture(_)) => {
      approximate(context, "picture bullet in \{context.part}")
      None
    }
    _ => None
  }
}
