///|
/// One region of a table style, applied from whole table through banding,
/// edge rows/columns and corners. Direct cell properties take precedence.
priv struct TableRegion {
  fill : @oxml.Fill?
  borders : Map[String, @oxml.Stroke]
  text : @slide.RunProperties
}

///|
fn empty_region() -> TableRegion {
  { fill: None, borders: Map([]), text: @slide.RunProperties::default(), }
}

///|
fn table_region(
  context : SlideContext,
  region : @xml.XmlElement,
) -> TableRegion raise {
  let mut text = @slide.RunProperties::default()
  if child(region, "tcTxStyle") is Some(tx) {
    fn toggle(name : String) -> Bool? {
      match attribute(tx, name) {
        Some("on" | "true" | "1") => Some(true)
        Some("off" | "false" | "0") => Some(false)
        _ => None
      }
    }
    text = { ..text, bold: toggle("b"), italic: toggle("i"), }
    for item in element_children(tx) {
      match item.name.local_name {
        "fontRef" => {
          let family = match attribute(item, "idx") {
            Some("major") => "+mj-lt"
            Some("minor") => "+mn-lt"
            _ => continue
          }
          text = text.with_font(family)
        }
        "srgbClr"
        | "schemeClr"
        | "sysClr"
        | "prstClr"
        | "scrgbClr"
        | "hslClr" =>
          text = text.with_text_fill(SolidFill(read_style_color(item)))
        _ => ()
      }
    }
  }
  let mut fill = None
  let borders : Map[String, @oxml.Stroke] = Map([])
  if child(region, "tcStyle") is Some(style) {
    if child(style, "fill").bind(e => element_children(e).get(0))
      is Some(element) {
      fill = Some(read_style_fill(element))
    } else if child(style, "fillRef") is Some(reference) &&
      read_style_reference(reference) is Some((index, placeholder)) {
      fill = theme_fill(context, index, placeholder)
    }
    if child(style, "tcBdr") is Some(lines) {
      for side in element_children(lines) {
        if child(side, "ln") is Some(line) {
          borders[side.name.local_name] = read_style_line(line)
        } else if child(side, "lnRef") is Some(reference) &&
          read_style_reference(reference) is Some((index, placeholder)) {
          borders[side.name.local_name] = read_style_line(
            theme_style(context, "lnStyleLst", index, placeholder),
          )
        }
      }
    }
  }
  { fill, borders, text, }
}

///|
fn solid_line(color : @oxml.Color, width : Int64) -> @oxml.Stroke {
  {
    width: Some(Emu(width)),
    fill: Some(SolidFill(color)),
    cap: None,
    compound: None,
    alignment: None,
    dash: None,
    join: None,
    head_end: None,
    tail_end: None,
    extension: [],
  }
}

///|
/// A built-in style may be referenced solely by ID, with an empty
/// tableStyles part. Prefer any definitions actually supplied in the deck.
fn table_regions(
  context : SlideContext,
  props : @slide.TableProperties,
) -> Map[String, TableRegion] raise {
  let result : Map[String, TableRegion] = Map([])
  let id = merge_option(
    props.table_style_id,
    context.table_styles.bind(root => attribute(root, "def")),
  ).map(s => s.to_upper())
  if context.table_styles is Some(root) &&
    id is Some(name) &&
    element_children(root)
    .iter()
    .find_first(t => {
      t.name.local_name == "tblStyle" &&
      attribute(t, "styleId").map(s => s.to_upper()) == Some(name)
    })
    is Some(style) {
    for region in element_children(style) {
      result[region.name.local_name] = table_region(context, region)
    }
    return result
  }
  if id == Some(@slide.TableStylePreset::NoStyleNoGrid.guid()) {
    return result
  }
  let presets : Array[@slide.TableStylePreset] = [
    MediumStyle2Accent1,
    MediumStyle2Accent2,
    MediumStyle2Accent3,
    MediumStyle2Accent4,
    MediumStyle2Accent5,
    MediumStyle2Accent6,
  ]
  let white = @oxml.Color::srgb(@units.RgbColor::new(255, 255, 255))
  let black = @oxml.Color::srgb(@units.RgbColor::new(0, 0, 0))
  let mut line = black
  let mut whole = empty_region()
  let mut accent_index = None
  for index, preset in presets {
    if Some(preset.guid()) == id {
      accent_index = Some(index)
    }
  }
  // A default style ID with no definition describes the preset for
  // new tables. Do not inject it into an unstyled imported plain grid.
  if props.table_style_id is None {
    accent_index = None
  }
  if accent_index is Some(index) && context.theme is Some(_) {
    let accent = @oxml.Color::scheme(
      @units.ThemeColor::from_xml("accent\{index + 1}"),
    )
    line = white
    whole = {
      ..whole,
      fill: Some(SolidFill(accent.with_transform(Tint(Percentage(20))))),
    }
    let band = {
      ..empty_region(),
      fill: Some(SolidFill(accent.with_transform(Tint(Percentage(40))))),
    }
    result["band1H"] = band
    result["band1V"] = band
    let header = {
      ..empty_region(),
      fill: Some(SolidFill(accent)),
      text: @slide.RunProperties::default()
      .with_bold()
      .with_text_fill(SolidFill(white)),
    }
    result["firstRow"] = {
      ..header,
      borders: { "bottom": solid_line(white, 38100L) },
    }
    result["firstCol"] = header
    result["lastCol"] = header
    result["lastRow"] = {
      ..empty_region(),
      text: @slide.RunProperties::default().with_bold(),
      borders: { "top": solid_line(white, 38100L) },
    }
  } else if props.table_style_id is Some(_) &&
    id is Some(name) &&
    name != @slide.TableStylePreset::NoStyleTableGrid.guid() {
    approximate(context, "table style \{name} in \{context.part}")
  }
  for side in ["left", "right", "top", "bottom", "insideH", "insideV"] {
    whole.borders[side] = solid_line(line, 12700L)
  }
  result["wholeTbl"] = whole
  result
}

///|
#derive(Eq, Compare)
priv enum BorderSource {
  Continued
  WholeTable
  RowBand
  ColumnBand
  EdgeColumn
  EdgeRow
  Corner
  Direct
}

///|
fn table_cell_regions(
  regions : Map[String, TableRegion],
  props : @slide.TableProperties,
  row : Int32,
  col : Int32,
  rows : Int32,
  cols : Int32,
) -> Array[(BorderSource, TableRegion)] {
  let parts = []
  fn add(source : BorderSource, name : String) {
    if regions.get(name) is Some(style) {
      parts.push((source, style))
    }
  }
  add(WholeTable, "wholeTbl")
  let first_row = props.first_row == Some(true)
  let first_col = props.first_col == Some(true)
  let top = first_row && row == 0
  let left = first_col && col == 0
  let bottom = props.last_row == Some(true) && row == rows - 1
  let right = props.last_col == Some(true) && col == cols - 1
  if props.band_row == Some(true) && !top && !bottom {
    add(RowBand, if (row % 2 == 1) == first_row { "band1H" } else { "band2H" })
  }
  if props.band_col == Some(true) && !left && !right {
    add(
      ColumnBand,
      if (col % 2 == 1) == first_col {
        "band1V"
      } else {
        "band2V"
      },
    )
  }
  if left {
    add(EdgeColumn, "firstCol")
  }
  if right {
    add(EdgeColumn, "lastCol")
  }
  if top {
    add(EdgeRow, "firstRow")
  }
  if bottom {
    add(EdgeRow, "lastRow")
  }
  if top && left {
    add(Corner, "nwCell")
  }
  if top && right {
    add(Corner, "neCell")
  }
  if bottom && left {
    add(Corner, "swCell")
  }
  if bottom && right {
    add(Corner, "seCell")
  }
  parts
}
