// A deck that uses the APIs an editable exporter (such as typst.mbt's pptx
// backend) relies on: text boxes with exact insets, styled bullets,
// equations, tables with equations and links, custom dashes, path
// gradients, a master background and multi-paragraph notes. The OpenXML
// SDK gate validates it.

///|
fn omml(name : String, children : Array[@xml.XmlNode]) -> @xml.XmlNode {
  Element(
    @xml.XmlElement::new(@xml.QName::new(@oxml.math_ns, name), [], children),
  )
}

///|
fn omml_run(text : String) -> @xml.XmlNode {
  omml("r", [omml("t", [Text(text)])])
}

///|
/// `E = mc²` as `<m:oMath>`, or wrapped in `<m:oMathPara>` for display.
fn energy_equation(display~ : Bool) -> @xml.XmlElement {
  let math = omml("oMath", [
    omml_run("E=m"),
    omml("sSup", [omml("e", [omml_run("c")]), omml("sup", [omml_run("2")])]),
  ])
  let node = if display { omml("oMathPara", [math]) } else { math }
  guard node is Element(el) else { abort("unreachable") }
  el
}

///|
/// Build the editable-export sample deck.
pub fn build_editable_export_deck() -> FixedArray[Byte] raise @presentation.PptxError {
  let prs = @presentation.Presentation::new()
  prs.set_theme_fonts_mut(
    major=@theme.FontCollection::of_typefaces("Inter"),
    minor=@theme.FontCollection::of_typefaces("Inter"),
  )
  prs.set_master_background_mut(
    0,
    Properties(
      @slide.BackgroundProperties::of_fill(
        SolidFill(@oxml.Color::srgb(@units.RgbColor::new(0xFA, 0xFA, 0xF7))),
      ),
    ),
  )
  let _ = prs.add_slide_mut(0)
  let _ = prs.add_slide_mut(0)
  // Slide 1: a text box with exact insets, styled bullets and an inline
  // equation, a display equation, a dashed path-gradient shape.
  let bullet : @slide.ParagraphProperties = {
    ..@slide.ParagraphProperties::default(),
    margin_left: Some(Emu(285_750L)),
    indent: Some(Emu(-285_750L)),
    bullet_color: Some(
      BulletColorOf(@oxml.Color::srgb(@units.RgbColor::new(0x23, 0x9D, 0xAD))),
    ),
    bullet_size: Some(BulletSizePercent(Percentage(80.0))),
    bullet_font: Some(BulletFontTypeface(@slide.TextFont::new("Arial"))),
    bullet: Some(Char("•")),
  }
  let inline_equation : @slide.Paragraph = {
    ..@slide.Paragraph::of_text("Energy: "),
    properties: bullet,
  }
  let inline_equation = {
    ..inline_equation,
    content: [
      ..inline_equation.content,
      MathContent(
        @slide.MathZone::new(energy_equation(display=false), "E = mc^2"),
      ),
    ],
  }
  // A run in fonts with substitution hints, as an exporter that knows the
  // fonts writes them.
  let hinted : @slide.RunProperties = {
    ..@slide.RunProperties::default(),
    latin: Some({
      typeface: "Georgia",
      panose: Some("02040502050405020303"),
      pitch_family: Some(18),
      charset: Some(0),
    }),
    east_asian: Some({
      typeface: "MS Mincho",
      panose: Some("02020609040205080304"),
      pitch_family: Some(49),
      charset: Some(-128),
    }),
    complex_script: Some({
      typeface: "Courier New",
      panose: Some("02070309020205020404"),
      pitch_family: Some(49),
      charset: Some(0),
    }),
  }
  let first_point = @slide.Paragraph::of_text("First point").with_properties(
    bullet,
  )
  let first_point = {
    ..first_point,
    content: first_point.content.map(content => {
      match content {
        RunContent(run) => RunContent({ ..run, properties: hinted, })
        other => other
      }
    }),
  }
  let body = @slide.TextBody::of_paragraphs([first_point, inline_equation]).with_body_properties(
    @slide.BodyProperties::default()
    .with_insets(left=Emu(0L), top=Emu(0L), right=Emu(0L), bottom=Emu(0L))
    .with_wrap(WrapSquare)
    .with_anchor(AnchorTop)
    .with_auto_fit(NoAutoFit),
  )
  let text_box = {
    ..@slide.AutoShape::textbox(
      id=2,
      name="Body",
      x=Emu(914_400L),
      y=Emu(914_400L),
      cx=Emu(6_000_000L),
      cy=Emu(1_200_000L),
      "",
    ),
    text_body: Some(body),
  }
  let display_equation = {
    ..@slide.AutoShape::textbox(
      id=3,
      name="Equation",
      x=Emu(914_400L),
      y=Emu(2_400_000L),
      cx=Emu(6_000_000L),
      cy=Emu(600_000L),
      "",
    ),
    text_body: Some(
      @slide.TextBody::of_paragraphs([
        {
          ..@slide.Paragraph::of_text(""),
          content: [
            MathContent(
              @slide.MathZone::new(energy_equation(display=true), "E = mc^2"),
            ),
          ],
        },
      ]),
    ),
  }
  let dashed : @oxml.Stroke = {
    width: Some(Emu(19_050L)),
    cap: None,
    compound: None,
    alignment: None,
    fill: Some(SolidFill(@oxml.Color::srgb(@units.RgbColor::new(0, 0, 0)))),
    dash: Some(
      DashCustom([
        { dash: Percentage(300.0), space: Percentage(100.0), },
        { dash: Percentage(100.0), space: Percentage(100.0), },
      ]),
    ),
    join: None,
    head_end: None,
    tail_end: None,
    extension: [],
  }
  let gradient : @oxml.Gradient = {
    stops: [
      {
        position: Percentage(0.0),
        color: @oxml.Color::srgb(@units.RgbColor::new(0xFF, 0xFF, 0xFF)),
      },
      {
        position: Percentage(100.0),
        color: @oxml.Color::srgb(@units.RgbColor::new(0x23, 0x9D, 0xAD)).with_alpha(
          Percentage(60.0),
        ),
      },
    ],
    direction: PathCircle(
      Some({
        left: Percentage(50.0),
        top: Percentage(50.0),
        right: Percentage(50.0),
        bottom: Percentage(50.0),
      }),
    ),
    rotate_with_shape: Some(true),
    flip: None,
    extension: [],
  }
  let ellipse = @slide.AutoShape::of_preset(
      id=4,
      name="Ellipse",
      Ellipse,
      x=Emu(7_200_000L),
      y=Emu(914_400L),
      cx=Emu(1_200_000L),
      cy=Emu(1_200_000L),
    )
    .with_fill(GradientFill(gradient))
    .with_stroke(dashed)
  prs.update_slide_mut(
    0,
    prs.slides()[0]
    .with_shape(AutoShape(text_box))
    .with_shape(AutoShape(display_equation))
    .with_shape(AutoShape(ellipse)),
  )
  // Slide 2: a table whose cells hold a link to slide 1 and an equation.
  let link_cell = {
    ..@slide.TableCell::of_text(""),
    text_body: Some(
      @slide.TextBody::of_styled_text(
        "Back to the start",
        // Drawn in its own colour, not the theme's hyperlink colour, and
        // without the underline PowerPoint gives a hyperlink.
        @slide.RunProperties::default()
        .with_hyperlink_to_slide(0)
        .with_hyperlink_color(HlinkColorText)
        .with_underline_fill(UnderlineFillOf(NoFill)),
      ),
    ),
  }
  let equation_cell = {
    ..@slide.TableCell::of_text(""),
    text_body: Some(
      @slide.TextBody::of_paragraphs([
        {
          ..@slide.Paragraph::of_text(""),
          content: [
            MathContent(
              @slide.MathZone::new(energy_equation(display=false), "E = mc^2"),
            ),
          ],
        },
      ]),
    ),
  }
  let table = @slide.Table::of_rows(
    [
      @slide.TableRow::of_cells(
        [link_cell, equation_cell],
        height=Emu(457_200L),
      ),
    ],
    col_widths=[Emu(3_000_000L), Emu(3_000_000L)],
  )
  let frame = @slide.GraphicFrame::of_table(
    id=2,
    name="Table",
    x=Emu(914_400L),
    y=Emu(914_400L),
    cx=Emu(6_000_000L),
    cy=Emu(457_200L),
    table,
  )
  prs.update_slide_mut(1, prs.slides()[1].with_shape(GraphicFrame(frame)))
  prs.set_notes_mut(0, "Say this first.\nThen this.")
  prs.set_notes_paragraphs_mut(1, [
    @slide.Paragraph::of_text("Table notes"),
    @slide.Paragraph::of_text("A bulleted note").with_properties(bullet),
  ])
  prs.save()
}
