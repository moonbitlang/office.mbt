///|
test "degenerate negative content box is normalized to avoid page explosion" {
  let bad_section = @paginate.SectionProps::{
    page_width_pt: 100.0,
    page_height_pt: 100.0,
    margin_top_pt: 80.0,
    margin_right_pt: 80.0,
    margin_bottom_pt: 80.0,
    margin_left_pt: 80.0,
    header_pt: 18.0,
    footer_pt: 18.0,
  }
  let model = @paginate.paginate(
    [@paginate.Block::paragraph(body(long_text(20)))],
    section=bad_section,
  )
  // Normalized content box leaves >= 36pt width & height instead of exploding into hundreds of pages.
  assert_true(model.pages.length() >= 1 && model.pages.length() <= 10)
}
