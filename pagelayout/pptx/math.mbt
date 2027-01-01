///|
/// Keep PowerPoint equations as one inline object in the paragraph. In OMML
/// the integral sign, fences and fraction rule are properties or structure,
/// not text nodes, so the text extraction API cannot represent the layout.
fn layout_equation(
  context : SlideContext,
  math : @slide.MathZone,
  paragraph : @slide.Paragraph,
  fit : Double,
) -> MathBox raise {
  let mut properties = paragraph.end_run_properties.unwrap_or(
    math.fallback.properties,
  )
  for prop in paragraph.properties.extension {
    if prop.name.uri == @oxml.drawing_ns && prop.name.local_name == "defRPr" {
      properties = math_drawing_style(properties, prop)
    }
  }
  let style = MathStyle::{
    properties,
    scale: 1,
    script_depth: 0,
    cramped: false,
    fit,
    display: math.omml.name.local_name == "oMathPara",
  }
  let box = math_node(context, math.omml, style)
  if box.pieces.is_empty() && !math.fallback.text.is_empty() {
    return math_text(context, style, math.fallback.text)
  }
  // Extra leading enters above the display baseline. The bottom of the
  // equation already determines where the following paragraph starts.
  if style.display && box.ascent > style.em() {
    let em = style.em()
    box.ascent += if box.first_style() is Some(first) &&
      first.math_role != Ordinary &&
      context.fonts.cambria is Some(info) &&
      info.leading(em) is Some(leading) {
      leading / 2
    } else if box.first_style() is Some(first) &&
      (first.face.family == MathDisplay || first.uses_math_substitute()) {
      // Half the reference MathLeading applies to tall powers as well
      // as operators. A font change must not shift a whole display.
      em * 150 / 2048
    } else {
      em / 11
    }
  }
  box
}

///|
fn math_node(
  context : SlideContext,
  node : @xml.XmlElement,
  style : MathStyle,
) -> MathBox raise {
  fn argument(name : String, style : MathStyle) -> MathBox raise {
    match math_child(node, name) {
      Some(element) => math_node(context, element, style)
      None => MathBox::empty()
    }
  }
  let name = node.name.local_name
  match name {
    "t" => {
      let text = StringBuilder()
      for item in node.children {
        match item {
          Text(s) | CData(s) => text.write_string(s)
          _ => ()
        }
      }
      return math_text(context, style, text.to_string())
    }
    "sSub" | "sSup" | "sSubSup" => {
      let script = style.script()
      return math_scripts(
        context,
        argument("e", style),
        argument("sub", { ..script, cramped: true, }),
        argument("sup", script),
        style.em(),
        cramped=style.cramped,
        nested=style.script_depth > 0,
      )
    }
    "nary" => {
      let props = math_child(node, "naryPr")
      let control = style.control(props)
      let symbol = math_value(props, "chr").unwrap_or("∫")
      let integral = symbol is ("∫" | "∬" | "∭" | "∮" | "∯" | "∰")
      let stacked = match math_value(props, "limLoc") {
        Some(location) => location == "undOvr"
        None => style.display && !integral
      }
      let grow = style.display && math_flag(props, "grow", default=true)
      // A display cut has its own silhouette and line metrics. Scale
      // the inline glyph only when the font has no usable variant.
      let glyph = math_glyphs(
        context,
        control,
        symbol,
        display_integral=grow && integral,
      )
      let display_integral = glyph.is_display_integral()
      let op = if display_integral {
        glyph
      } else if grow {
        math_center_on_axis(
          math_glyphs(context, control.scaled(1.8), symbol),
          control.em(),
        )
      } else {
        math_center_on_axis(glyph, control.em())
      }
      let script = style.script()
      let lower = if math_flag(props, "subHide") {
        MathBox::empty()
      } else {
        argument("sub", { ..script, cramped: true, })
      }
      let upper = if math_flag(props, "supHide") {
        MathBox::empty()
      } else {
        argument("sup", script)
      }
      // The shallower open integral cut has a smaller distance between
      // hooks. Contour integrals retain the original STIX display cut.
      let correction = if display_integral &&
        glyph.registered_atom(context) is Some((info, glyph_id)) {
        math_adjustment(info.italic_correction(glyph_id, control.em()))
      } else if display_integral && glyph.substitute_integral() is Some(_) {
        math_adjustment(control.em() * 755 / 2048)
      } else if display_integral {
        (match symbol {
          "∫" => 0.37
          "∬" | "∭" => 0.34
          _ => 0.54
        }) *
        control.em()
      } else {
        0.0
      }
      let upper_shift = if integral && !display_integral {
        0.16 * control.em()
      } else {
        0.0
      }
      let result = math_scripts(
        context,
        op,
        lower,
        upper,
        control.em(),
        stacked~,
        upper_shift~,
        lower_shift=correction,
        display_integral~,
      )
      let body = argument("e", style)
      // Separate consecutive large operators, even if their side limits
      // already clear the baseline. Keep normal spacing for bare signs.
      if !display_integral ||
        stacked ||
        (lower.pieces.is_empty() && upper.pieces.is_empty()) ||
        body.is_display_integral() {
        result.width += math_adjustment(control.em() / 6)
      }
      result.append(body)
      return result
    }
    "f" => {
      let props = math_child(node, "fPr")
      let kind = math_value(props, "type").unwrap_or("bar")
      let part = if style.display || kind == "lin" {
        style.scaled(1)
      } else {
        style.scaled(0.75)
      }
      return math_fraction(
        context,
        style.control(props),
        argument("num", part),
        argument("den", { ..part, cramped: true, }),
        kind,
      )
    }
    "d" => return math_delimited(context, node, style)
    "rad" => {
      let props = math_child(node, "radPr")
      let degree = if math_flag(props, "degHide") {
        MathBox::empty()
      } else {
        argument("deg", style.scaled(0.55))
      }
      return math_radical(
        context,
        style.control(props),
        degree,
        argument("e", style),
      )
    }
    "limLow" | "limUpp" => {
      let limit = argument("lim", style.script())
      let (lower, upper) = if name == "limLow" {
        (limit, MathBox::empty())
      } else {
        (MathBox::empty(), limit)
      }
      return math_scripts(
        context,
        argument("e", style),
        lower,
        upper,
        style.em(),
        stacked=true,
      )
    }
    "oMathPara"
    | "oMath"
    | "e"
    | "sub"
    | "sup"
    | "num"
    | "den"
    | "deg"
    | "lim"
    | "r"
    | "func"
    | "fName"
    | "box" => ()
    _ => approximate(context, "equation element m:\{name} in \{context.part}")
  }
  let style = if name == "r" { style.at(node) } else { style }
  let box = MathBox::empty()
  for element in element_children(node) {
    if element.name.uri == @oxml.math_ns &&
      !element.name.local_name.has_suffix("Pr") {
      box.append(math_node(context, element, style))
    }
  }
  box
}

///|
fn math_delimited(
  context : SlideContext,
  node : @xml.XmlElement,
  style : MathStyle,
) -> MathBox raise {
  let props = math_child(node, "dPr")
  let control = style.control(props)
  let parts : Array[MathBox] = []
  let mut height = 0.0
  for element in element_children(node) {
    if element.name.uri == @oxml.math_ns && element.name.local_name == "e" {
      let part = math_node(context, element, style)
      height = @cmp.maximum(height, part.ascent + part.descent)
      parts.push(part)
    }
  }
  let em = control.em()
  let grow = math_flag(props, "grow", default=true) && height > 1.15 * em
  fn fence(name : String, default : String) -> MathBox raise {
    // An absent property uses the default character. An explicit property
    // with an empty or absent value suppresses that fence.
    let text = match props.bind(p => math_child(p, name)) {
      Some(prop) => attribute(prop, "val").unwrap_or("")
      None => default
    }
    if text.is_empty() {
      return MathBox::empty()
    }
    if grow &&
      control.properties.latin is Some({ typeface: "Cambria Math", .. }) &&
      context.fonts.cambria is Some(info) &&
      text.length() == 1 &&
      info.fence(text[0].to_int(), height / em) is Some(level) {
      let glyph = math_glyphs(context, control, text, fence=level)
      if glyph.first_style() is Some({ math_role: EquationFence(_), .. }) {
        return glyph
      }
    }
    if grow {
      let scaled = math_glyphs(context, control.scaled(height / em), text)
      if scaled.single_glyph() is Some((run, '(' | ')')) &&
        run.style.face.family == MathSymbols &&
        run.style.uses_math_substitute() {
        // The scaled outline is a fence, even inside a script. Retain
        // fractional bearings just as for a registered MATH variant.
        scaled.width = math_adjustment(0.366 * height)
        run.advances[0] = scaled.width
      }
      math_center_on_axis(scaled, em)
    } else {
      math_glyphs(context, control, text)
    }
  }
  let result = MathBox::empty()
  result.append(fence("begChr", "("))
  let separator = if parts.length() > 1 {
    fence("sepChr", "│")
  } else {
    MathBox::empty()
  }
  for index, part in parts {
    if index > 0 {
      result.append(separator)
    }
    result.append(part)
  }
  result.append(fence("endChr", ")"))
  result
}

///|
fn math_radical(
  context : SlideContext,
  control : MathStyle,
  degree : MathBox,
  body : MathBox,
) -> MathBox raise {
  let result = MathBox::empty()
  let em = control.em()
  let top = -body.ascent - 0.08 * em
  let scale = @cmp.maximum(1.0, (body.descent - top) / em)
  let radical = math_glyphs(context, control.scaled(scale), "√")
  result.place(degree, 0, top / 2)
  result.place(
    radical,
    @cmp.maximum(0.0, degree.width - 0.18 * em),
    body.descent - radical.descent,
  )
  let ink = text_paint(context, control.properties)
  result.pieces.push((result.width, top, Rule(ink, body.width, em * 0.05)))
  result.ascent = @cmp.maximum(result.ascent, -top + em * 0.025)
  result.append(body)
  result
}
