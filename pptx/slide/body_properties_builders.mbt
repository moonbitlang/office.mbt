// Fluent setters for `BodyProperties` (`<a:bodyPr>`).
//
// `BodyProperties` keeps its fields read-only for callers outside this
// package; these setters let them build text frames with explicit insets,
// wrapping, anchoring and autofit, e.g. a free text box that wraps at its
// width with no padding:
//
//   BodyProperties::default()
//   .with_insets(left=Emu(0L), top=Emu(0L), right=Emu(0L), bottom=Emu(0L))
//   .with_wrap(WrapSquare)
//   .with_anchor(AnchorTop)
//   .with_auto_fit(NoAutoFit)

///|
/// Return a copy with the given text-frame insets (`lIns` / `tIns` /
/// `rIns` / `bIns`). An omitted inset is left as it is.
pub fn BodyProperties::with_insets(
  self : BodyProperties,
  left? : @units.Emu,
  top? : @units.Emu,
  right? : @units.Emu,
  bottom? : @units.Emu,
) -> BodyProperties {
  {
    ..self,
    left_inset: if left is Some(_) {
      left
    } else {
      self.left_inset
    },
    top_inset: if top is Some(_) {
      top
    } else {
      self.top_inset
    },
    right_inset: if right is Some(_) {
      right
    } else {
      self.right_inset
    },
    bottom_inset: if bottom is Some(_) {
      bottom
    } else {
      self.bottom_inset
    },
  }
}

///|
/// Return a copy with the wrap mode (`wrap`).
pub fn BodyProperties::with_wrap(
  self : BodyProperties,
  wrap : WrapKind,
) -> BodyProperties {
  { ..self, wrap: Some(wrap), }
}

///|
/// Return a copy with the vertical anchor (`anchor`).
pub fn BodyProperties::with_anchor(
  self : BodyProperties,
  anchor : Anchor,
) -> BodyProperties {
  { ..self, anchor: Some(anchor), }
}

///|
/// Use the compatible line-spacing calculation for this frame.
pub fn BodyProperties::with_compatible_line_spacing(
  self : BodyProperties,
  value : Bool,
) -> BodyProperties {
  { ..self, compatible_line_spacing: Some(value), }
}

///|
/// Return a copy with the autofit behaviour (`<a:noAutofit/>`,
/// `<a:normAutofit/>` or `<a:spAutoFit/>`).
pub fn BodyProperties::with_auto_fit(
  self : BodyProperties,
  auto_fit : AutoFit,
) -> BodyProperties {
  { ..self, auto_fit: Some(auto_fit), }
}

///|
/// Return a copy with the text rotation (`rot`).
pub fn BodyProperties::with_rotation(
  self : BodyProperties,
  rotation : @units.Angle,
) -> BodyProperties {
  { ..self, rotation: Some(rotation), }
}

///|
/// Return a copy with the vertical text mode (`vert`).
pub fn BodyProperties::with_vertical_text(
  self : BodyProperties,
  vertical_text : VerticalText,
) -> BodyProperties {
  { ..self, vertical_text: Some(vertical_text), }
}

///|
/// Return a copy of the text body with the given `<a:bodyPr>`.
pub fn TextBody::with_body_properties(
  self : TextBody,
  body_properties : BodyProperties,
) -> TextBody {
  { ..self, body_properties: Some(body_properties), }
}
