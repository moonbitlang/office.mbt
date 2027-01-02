///|
/// A source or rendering failure with the missing feature named explicitly.
pub suberror RenderError {
  InvalidPresentation(String)
  Unsupported(String)
  MissingFont(String)
}

///|
pub extend RenderError with Show::{to_string, output}

///|
pub impl Show for RenderError with fn output(self, logger) {
  match self {
    InvalidPresentation(message) =>
      logger.write_string("invalid PPTX: " + message)
    Unsupported(message) =>
      logger.write_string("unsupported PPTX rendering: " + message)
    MissingFont(message) =>
      logger.write_string("PPTX font unavailable: " + message)
  }
}

///|
/// Page geometry and fonts always travel together: drawing must use the same
/// catalog that measured the glyphs, including the presentation's embedded faces.
pub struct PresentationLayout {
  model : @pagelayout.PageModel
  fonts : @fonts.FontRegistry
  slide_parts : Array[String]
  font_substitutions : Array[String]
  /// Per-slide occurrences, including repeated master artwork. These can
  /// differ from counts of distinct warnings in preview mode.
  charts_rendered : Int32
  chart_placeholders : Int32
  images_omitted : Int32
  /// What `skip_unsupported` changed, each distinct finding once, in the order
  /// it was met. Always empty in strict mode.
  unsupported : Array[PresentationFinding]
}

///|
/// How a finding changed the rendered slide.
#derive(Eq, Debug, ToJson)
pub(all) enum FindingOutcome {
  /// Drawn without the feature, or with a close substitute for it.
  Approximated
  /// The shape or background was left out.
  Omitted
}

///|
pub extend FindingOutcome with Eq::{equal, not_equal}

///|
/// Something `skip_unsupported` did instead of failing.
#derive(Eq, Debug, ToJson)
pub struct PresentationFinding {
  /// The 1-based slide, or `None` for master and layout artwork, which is
  /// reported once for every slide that shows it.
  slide : Int32?
  outcome : FindingOutcome
  /// The feature, with the part and, where known, the object it is in.
  detail : String
}

///|
pub extend PresentationFinding with Eq::{equal, not_equal}

///|
pub extend PresentationFinding with Show::{to_string, output}

///|
/// One line for a warning list, e.g. `slide 3, omitted: unimplemented table
/// in /ppt/slides/slide3.xml, object 4`.
pub impl Show for PresentationFinding with fn output(self, logger) {
  if self.slide is Some(slide) {
    logger.write_string("slide \{slide}, ")
  }
  logger.write_string(
    match self.outcome {
      Approximated => "approximated: "
      Omitted => "omitted: "
    },
  )
  logger.write_string(self.detail)
}

///|
priv struct PreviewCounts {
  mut charts_rendered : Int32
  mut chart_placeholders : Int32
  mut images_omitted : Int32
}

///|
priv struct SlideContext {
  slide_offset : (Double, Double)
  pkg : @opc.Package
  part : String
  fonts : PresentationFonts
  counts : PreviewCounts
  theme : @theme.Theme?
  table_styles : @xml.XmlElement?
  mapping : @slide_master.ColorMapping?
  model : @pagelayout.PageModel
  font_fallbacks : Map[String, Array[String]]
  kinsoku : KinsokuSettings?
  allow_bundled_fallbacks : Bool
  pdf_text_metrics : Bool
  font_substitutions : Map[String, Unit]
  slide : Int32
  fields : FieldValues
  slide_part : String
  skip_unsupported : Bool
  unsupported : Map[String, PresentationFinding]
}

///|
fn record_unsupported(
  context : SlideContext,
  outcome : FindingOutcome,
  detail : String,
) -> Unit {
  // Master and layout artwork repeats on every slide that uses it; its part
  // name already identifies it, so it is listed once.
  let finding = PresentationFinding::{
    slide: if context.part == context.slide_part {
      Some(context.slide)
    } else {
      None
    },
    outcome,
    detail,
  }
  context.unsupported[finding.to_string()] = finding
}

///|
/// A feature the renderer can approximate. In strict mode it fails exactly as
/// before; with `skip_unsupported` the slide is drawn without it and the
/// feature is recorded once.
fn approximate(context : SlideContext, feature : String) -> Unit raise {
  guard context.skip_unsupported else { raise Unsupported(feature) }
  record_unsupported(context, Approximated, feature)
}

///|
/// Commit a drawing alternative only if the entire element was supported.
/// In particular a partially drawn SVG must not bleed into its raster
/// alternate, nor a rejected chart leave labels or fonts on its placeholder.
fn draw_step(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  draw : (SlideContext) -> Bool raise,
) -> Bool raise {
  let mark = ops.length()
  // Font registration is append-only on the model. Supplemental faces
  // are added to a new catalog, so we only need a separate holder here.
  let font_mark = context.model.fonts.length()
  let step = {
    ..context,
    fonts: { ..context.fonts, catalog: context.fonts.catalog, },
    unsupported: Map([]),
    font_substitutions: Map([]),
    counts: { charts_rendered: 0, chart_placeholders: 0, images_omitted: 0, },
  }
  fn rollback() {
    ops.truncate(mark)
    context.model.fonts.truncate(font_mark)
  }
  errdefer rollback()
  if !draw(step) {
    rollback()
    return false
  }
  context.fonts.catalog = step.fonts.catalog
  context.fonts.cuts = step.fonts.cuts
  for name, _ in step.font_substitutions {
    context.font_substitutions[name] = ()
  }
  for name, finding in step.unsupported {
    context.unsupported[name] = finding
  }
  context.counts.charts_rendered += step.counts.charts_rendered
  context.counts.chart_placeholders += step.counts.chart_placeholders
  context.counts.images_omitted += step.counts.images_omitted
  true
}

///|
fn try_artwork(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  draw : (SlideContext) -> Bool raise,
) -> Bool raise {
  draw_step(context, ops, draw) catch {
    Unsupported(_) | InvalidPresentation(_) => false
    error => raise error
  }
}

///|
/// Skip malformed or unsupported shapes as a unit in preview. Missing
/// fonts are document inputs, not a property of a shape, and still raise.
fn skippable(
  context : SlideContext,
  ops : Array[@pagelayout.GraphicOp],
  draw : (SlideContext) -> Unit raise,
) -> Unit raise {
  guard context.skip_unsupported else { return draw(context) }
  ignore(
    draw_step(context, ops, step => {
      draw(step)
      true
    }) catch {
      Unsupported(feature) =>
        return record_unsupported(context, Omitted, feature)
      InvalidPresentation(_) as error =>
        return record_unsupported(
          context,
          Omitted,
          "\{error} in \{context.part}",
        )
      error => raise error
    },
  )
}

///|
priv struct KinsokuSettings {
  language : String
  no_start : String
  no_end : String
}

///|
fn related(
  pkg : @opc.Package,
  source : String,
  rel_type : String,
) -> String? raise {
  let rels = relationships(pkg, source).by_type(rel_type)
  guard rels.length() <= 1 else {
    raise InvalidPresentation("ambiguous relationship \{rel_type} in \{source}")
  }
  rels
  .get(0)
  .bind(rel => {
    if rel.target_mode == Internal {
      Some(@opc.resolve_target(source, rel.target, Internal))
    } else {
      None
    }
  })
}

///|
fn element_children(element : @xml.XmlElement) -> Array[@xml.XmlElement] {
  element.children.filter_map(node => {
    match node {
      Element(child) => Some(child)
      _ => None
    }
  })
}

///|
fn child(element : @xml.XmlElement, local_name : String) -> @xml.XmlElement? {
  element_children(element)
  .iter()
  .find_first(e => e.name.local_name == local_name)
}

///|
fn attribute(element : @xml.XmlElement, name : String) -> String? {
  element.attributes
  .iter()
  .filter_map(pair => {
    if pair.0.local_name == name {
      Some(pair.1)
    } else {
      None
    }
  })
  .next()
}

///|
fn parse_root(bytes : FixedArray[Byte]) -> @xml.XmlElement raise {
  let reader = @xml.XmlReader::new(
    @xml.decode_xml_bytes(Bytes::from_array(bytes)),
  )
  while reader.next() is Some(event) {
    if event is StartElement(name, attributes) {
      return @oxml.collect_subtree(reader, name, attributes)
    }
  }
  raise InvalidPresentation("missing XML root")
}

///|
fn emu(value : @units.Emu) -> Double {
  value.to_pt().value()
}

///|
/// Lay out every slide in presentation order. Source files are never modified.
/// Caller faces take precedence over embedded faces; absent faces fail explicitly
/// instead of silently changing the presentation's typography.
/// `font_fallbacks` supplies ordered, explicit substitutions for missing families
/// or glyphs. Use the returned catalog with `@svg.render_pages` so that the same
/// TrueType or CFF programs are measured and embedded in the output.
///
/// Use `pdf_text_metrics=true` to match PowerPoint's PDF export. It paints
/// horizontal text at whole point sizes on a 300 dpi baseline grid after
/// measuring line breaks, glyph advances and decoration geometry.
/// The default retains fractional sizes for presentation and SVG output.
///
/// By default a recognized but unsupported feature raises `Unsupported`, so no
/// incomplete slide is returned. Previews can pass `skip_unsupported=true`:
/// features with a close approximation (effects, auto-fit, text decorations,
/// line ends, pattern fills, unknown geometry, missing individual glyphs)
/// are drawn approximately. Charts and SmartArt use a cached drawing or
/// a labeled placeholder. Undrawable or malformed shapes are omitted.
/// Each is listed in `unsupported`. Package, slide XML and
/// missing font-family failures (including unsupported embedded font
/// containers) still raise in both modes.
pub fn layout_presentation(
  bytes : Bytes,
  fonts? : @fonts.FontRegistry,
  font_fallbacks~ : Map[String, Array[String]] = {},
  allow_bundled_fallbacks~ : Bool = false,
  skip_unsupported~ : Bool = false,
  pdf_text_metrics~ : Bool = false,
) -> PresentationLayout raise {
  let pkg = open_package(bytes)
  guard related(pkg, @opc.package_root, @opc.rt_office_document) is Some(main) else {
    raise InvalidPresentation("missing office-document relationship")
  }
  let root = parse_root(pkg.require_part(main).bytes())
  guard root.name.uri == @oxml.presentation_ns &&
    root.name.local_name == "presentation" else {
    raise InvalidPresentation("office-document part is not a presentation")
  }
  let catalog = fonts.unwrap_or(@fonts.FontRegistry::new()).clone()
  register_embedded_fonts(pkg, main, root, catalog)
  let fonts = PresentationFonts::new(catalog)
  let counts = PreviewCounts::{
    charts_rendered: 0,
    chart_placeholders: 0,
    images_omitted: 0,
  }
  let model = @pagelayout.PageModel::new()
  let font_substitutions : Map[String, Unit] = Map([])
  let unsupported : Map[String, PresentationFinding] = Map([])
  let kinsoku = match child(root, "kinsoku") {
    Some(settings) => {
      guard attribute(settings, "lang") is Some(language) &&
        attribute(settings, "invalStChars") is Some(no_start) &&
        attribute(settings, "invalEndChars") is Some(no_end) else {
        raise InvalidPresentation("incomplete presentation kinsoku settings")
      }
      Some(KinsokuSettings::{ language: language.to_lower(), no_start, no_end, })
    }
    None => None
  }
  let table_styles = match related(pkg, main, @opc.rt_table_styles) {
    Some(part) => pkg.part_by_name(part).map(part => parse_root(part.bytes()))
    None => None
  }
  let parts : Array[String] = []
  let rels = relationships(pkg, main)
  let ids = child(root, "sldIdLst").map(element_children).unwrap_or([])
  guard child(root, "sldSz") is Some(dimensions) else {
    raise InvalidPresentation("missing slide dimensions")
  }
  let width = @string.parse_int64(attribute(dimensions, "cx").unwrap_or("0")).to_double() /
    12700.0
  let height = @string.parse_int64(attribute(dimensions, "cy").unwrap_or("0")).to_double() /
    12700.0
  guard width > 0 && height > 0 else {
    raise InvalidPresentation("invalid slide dimensions")
  }
  let fields = FieldValues::{
    first_slide: attribute(root, "firstSlideNum")
    .bind(@oxml.parse_signed_int)
    .unwrap_or(1)
    .to_int64(),
    today: None,
  }
  for slide_index, id in ids {
    let r_id = attribute(id, "id").unwrap_or("")
    // sldId has both an unqualified numeric id and a relationship-qualified id.
    let r_id = id.attributes
      .iter()
      .filter_map(pair => {
        if pair.0.local_name == "id" &&
          pair.0.uri == @oxml.office_relationships_ns {
          Some(pair.1)
        } else {
          None
        }
      })
      .next()
      .unwrap_or(r_id)
    guard rels.by_id(r_id) is Some(rel) &&
      rel.rel_type == @opc.rt_slide &&
      rel.target_mode == Internal else {
      raise InvalidPresentation("missing slide relationship \{r_id}")
    }
    let part = @opc.resolve_target(main, rel.target, Internal)
    let slide_root = parse_root(pkg.require_part(part).bytes())
    let layout_part = related(pkg, part, @opc.rt_slide_layout)
    let master_part = match layout_part {
      Some(layout) => related(pkg, layout, @opc.rt_slide_master)
      None => None
    }
    let theme_part = match master_part {
      Some(master) => related(pkg, master, @opc.rt_theme)
      None => related(pkg, main, @opc.rt_theme)
    }
    let theme = match theme_part {
      Some(part) => Some(@theme.Theme::parse(pkg.require_part(part).bytes()))
      None => None
    }
    let mapping = match master_part {
      Some(part) =>
        Some(
          @slide_master.SlideMaster::parse(pkg.require_part(part).bytes()).color_mapping,
        )
      None => None
    }
    let layout_root = match layout_part {
      Some(part) => Some(parse_root(pkg.require_part(part).bytes()))
      None => None
    }
    let master_root = match master_part {
      Some(part) => Some(parse_root(pkg.require_part(part).bytes()))
      None => None
    }
    let slide = resolved_slide(
      slide_root,
      layout_root,
      master_root,
      child(root, "defaultTextStyle"),
    )
    let layout = match layout_root {
      Some(root) => Some(resolved_slide(root, None, master_root, None))
      None => None
    }
    let master = match master_root {
      Some(root) => Some(resolved_slide(root, None, None, None))
      None => None
    }
    let mapping = match slide.clr_map_override {
      Override(mapping) => Some(mapping)
      MasterMapping =>
        match layout.map(layout => layout.clr_map_override) {
          Some(Override(mapping)) => Some(mapping)
          _ => mapping
        }
    }
    let context = SlideContext::{
      slide_offset: (0, 0),
      pkg,
      part,
      fonts,
      counts,
      theme,
      table_styles,
      mapping,
      model,
      font_fallbacks,
      kinsoku,
      allow_bundled_fallbacks,
      pdf_text_metrics,
      font_substitutions,
      slide: slide_index + 1,
      fields,
      slide_part: part,
      skip_unsupported,
      unsupported,
    }
    let ops : Array[@pagelayout.GraphicOp] = []
    // An inherited background is reported against the part that defines it.
    let background = match slide.background {
      Some(background) => Some((background, part))
      None =>
        match (layout.bind(layout => layout.background), layout_part) {
          (Some(background), Some(layout_part)) =>
            Some((background, layout_part))
          _ =>
            match (master.bind(master => master.background), master_part) {
              (Some(background), Some(master_part)) =>
                Some((background, master_part))
              _ => None
            }
        }
    }
    if background is Some((background, background_part)) {
      skippable({ ..context, part: background_part, }, ops, context => {
        draw_background(context, background, width, height, ops)
      })
    }
    if attribute(slide_root, "showMasterSp") != Some("0") &&
      attribute(slide_root, "showMasterSp") != Some("false") &&
      layout_root.bind(root => attribute(root, "showMasterSp")) != Some("0") &&
      layout_root.bind(root => attribute(root, "showMasterSp")) != Some("false") &&
      master is Some(master) &&
      master_part is Some(part) {
      for shape in master.shapes {
        if !is_placeholder(shape) {
          draw_shape({ ..context, part, }, shape, ops)
        }
      }
    }
    if layout is Some(layout) && layout_part is Some(part) {
      for shape in layout.shapes {
        if !is_placeholder(shape) {
          draw_shape({ ..context, part, }, shape, ops)
        }
      }
    }
    for shape in slide.shapes {
      draw_shape(context, shape, ops)
    }
    model.pages.push({
      width_pt: width,
      height_pt: height,
      items: [Graphic({ x_pt: 0, y_pt: 0, ops, })],
    })
    parts.push(part)
  }
  let substitutions = font_substitutions.keys().to_array()
  substitutions.sort()
  {
    model,
    fonts: fonts.catalog,
    charts_rendered: counts.charts_rendered,
    chart_placeholders: counts.chart_placeholders,
    images_omitted: counts.images_omitted,
    slide_parts: parts,
    font_substitutions: substitutions,
    unsupported: unsupported.values().to_array(),
  }
}

///|
fn is_placeholder(shape : @slide.Shape) -> Bool {
  match shape {
    AutoShape(shape) => shape.placeholder is Some(_)
    _ => false
  }
}
