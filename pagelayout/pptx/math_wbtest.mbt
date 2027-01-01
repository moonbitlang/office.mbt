///|
/// Exercise the real DrawingML 2010 choice, including the non-math fallback
/// emitted by exporters. A preview must paint only one version of the shape.
fn equation_deck(
  expression : String,
  before~ : String = "",
  after~ : String = "",
  wrap~ : String = "none",
  fit~ : String = "",
  next_paragraph~ : String = "",
  end_properties~ : String = "<a:endParaRPr sz=\"1600\"><a:latin typeface=\"Liberation Serif\"/></a:endParaRPr>",
) -> Bytes raise {
  let body =
    $|<p:txBody><a:bodyPr wrap="\{wrap}" lIns="0" tIns="0" rIns="0" bIns="0">\{fit}</a:bodyPr>
    $|<a:p>\{before}<a14:m xmlns:m="\{@oxml.math_ns}">\{expression}</a14:m>\{after}
    $|\{end_properties}</a:p>\{next_paragraph}</p:txBody>
  let choice = source_shape(body)
  let fallback = source_shape(probe_body("fallback"))
  let shapes =
    $|<mc:AlternateContent xmlns:mc="\{@oxml.markup_compatibility_ns}">
    $|<mc:Choice xmlns:a14="\{@oxml.drawing_2010_ns}" Requires="a14">\{choice}</mc:Choice>
    $|<mc:Fallback>\{fallback}</mc:Fallback></mc:AlternateContent>
  source_package([source_slide(shapes)], [0])
}

///|
test "PPTX equations preserve integral limits, powers and the fraction bar" {
  // ∫₀¹ x² dx = 1/3 used to reach the renderer as "01x2 dx=13".
  let expression =
    #|<m:oMathPara><m:oMath>
    #|  <m:nary><m:naryPr><m:chr m:val="∫"/><m:limLoc m:val="subSup"/></m:naryPr>
    #|    <m:sub><m:r><m:t>0</m:t></m:r></m:sub>
    #|    <m:sup><m:r><m:t>1</m:t></m:r></m:sup>
    #|    <m:e><m:sSup><m:e><m:r><m:t>x</m:t></m:r></m:e>
    #|      <m:sup><m:r><m:t>2</m:t></m:r></m:sup></m:sSup>
    #|      <m:r><m:t> dx</m:t></m:r></m:e>
    #|  </m:nary><m:r><m:t>=</m:t></m:r>
    #|  <m:f><m:num><m:r><m:t>1</m:t></m:r></m:num>
    #|       <m:den><m:r><m:t>3</m:t></m:r></m:den></m:f>
    #|</m:oMath></m:oMathPara>
  let layout = layout_presentation(
    equation_deck(expression),
    allow_bundled_fallbacks=true,
  )
  debug_inspect(layout.model.validate(), content="[]")
  let runs = text_runs(layout.model, 0)
  guard runs is [op, lower, upper, x, power, dx, eq, num, den] else {
    fail("expected separate operator, limits, integrand and fraction runs")
  }
  debug_inspect(
    runs.map(r => r.text),
    content=(
      #|["∫", "0", "1", "x", "2", " dx", "=", "1", "3"]
    ),
  )
  assert_true(
    lower.baseline_pt > x.baseline_pt && upper.baseline_pt < x.baseline_pt,
  )
  assert_true(lower.x_pt >= op.x_pt && upper.x_pt < x.x_pt)
  assert_true(power.baseline_pt < x.baseline_pt && power.size_pt < x.size_pt)
  assert_true(dx.x_pt > power.x_pt && dx.baseline_pt == x.baseline_pt)
  assert_true(
    num.baseline_pt < eq.baseline_pt && den.baseline_pt > eq.baseline_pt,
  )
  assert_true(num.x_pt == den.x_pt && den.x_pt > eq.x_pt)
  assert_true(
    graphic_ops(layout.model, 0)
    .iter()
    .any(op => {
      match op {
        Path(
          { segments: [MoveTo(x0, y0), LineTo(x1, y1)], stroke: Some(_), .. },
        ) =>
          x0 <= num.x_pt &&
          x1 > num.x_pt &&
          y0 == y1 &&
          y0 > num.baseline_pt &&
          y0 < den.baseline_pt
        _ => false
      }
    }),
  )
  let svg = @svg.render_page(layout.model, 0, fonts=layout.fonts)
  assert_true(svg.contains("∫") && !svg.contains("fallback"))
}

///|
test "PPTX fraction bars use control paint without requesting another font" {
  let expression =
    #|<m:oMath><m:f><m:fPr><m:ctrlPr><a:rPr>
    #|  <a:solidFill><a:srgbClr val="A49C93"/></a:solidFill>
    #|</a:rPr></m:ctrlPr></m:fPr>
    #|<m:num><m:r><a:rPr><a:latin typeface="Probe"/></a:rPr><m:t>A</m:t></m:r></m:num>
    #|<m:den><m:r><a:rPr><a:latin typeface="Probe"/></a:rPr><m:t>B</m:t></m:r></m:den>
    #|</m:f></m:oMath>
  let layout = layout_presentation(
    equation_deck(expression, end_properties=""),
    fonts=probe_fonts(),
  )
  assert_true(layout.font_substitutions.is_empty())
  assert_true(
    graphic_ops(layout.model, 0)
    .iter()
    .any(op => {
      match op {
        Path({ stroke: Some(Solid(color)), .. }) => color.to_hex() == "#a49c93"
        _ => false
      }
    }),
  )
}

///|
test "PPTX equations retain inline delimiters, size and run color" {
  let expression =
    #|<m:oMath><m:d><m:dPr>
    #|  <m:ctrlPr><a:rPr sz="1060"><a:solidFill><a:srgbClr val="A49C93"/></a:solidFill></a:rPr></m:ctrlPr>
    #|</m:dPr><m:e><m:r>
    #|  <m:rPr><m:sty m:val="p"/></m:rPr>
    #|  <a:rPr sz="1060" i="0"><a:solidFill><a:srgbClr val="B6634B"/></a:solidFill>
    #|    <a:latin typeface="Liberation Serif"/></a:rPr>
    #|  <m:t>0,0</m:t></m:r></m:e></m:d></m:oMath>
  let layout = layout_presentation(
    equation_deck(
      expression,
      before="<a:r><a:t>A</a:t></a:r>",
      after="<a:r><a:t>B</a:t></a:r>",
    ),
    allow_bundled_fallbacks=true,
  )
  let runs = text_runs(layout.model, 0)
  inspect(runs.map(r => r.text).join(""), content="A(0,0)B")
  guard runs is [a, left, coords, right, b] else {
    fail("missing delimiter or adjacent text")
  }
  inspect(coords.size_pt, content="10.6")
  inspect(coords.color.to_hex(), content="#b6634b")
  inspect(left.color.to_hex(), content="#a49c93")
  assert_true(a.x_pt < left.x_pt && right.x_pt < b.x_pt)
  assert_true(
    a.baseline_pt == coords.baseline_pt && a.baseline_pt == b.baseline_pt,
  )
}

///|
/// A reduced version of the editable display equation in office-viewer#22.
/// The exporter repeats the full size on nested runs and puts the operator
/// in a property. Neither that property nor the delimiters have m:t nodes.
test "PPTX Typst double integral keeps nested scripts and hidden limits" {
  let expression =
    #|<m:oMathPara><m:oMath>
    #|  <m:nary><m:naryPr><m:chr m:val="∬"/><m:limLoc m:val="subSup"/>
    #|    <m:supHide m:val="1"/><m:ctrlPr><a:rPr sz="1520">
    #|    <a:latin typeface="Cambria Math"/></a:rPr></m:ctrlPr></m:naryPr>
    #|    <m:sub><m:sSup><m:e><m:r><a:rPr sz="1520"/><m:t>ℝ</m:t></m:r></m:e>
    #|      <m:sup><m:r><a:rPr sz="1520"/><m:t>2</m:t></m:r></m:sup></m:sSup></m:sub>
    #|    <m:sup><m:r><m:t>hidden</m:t></m:r></m:sup>
    #|    <m:e><m:sSup><m:e><m:r><a:rPr sz="1520"/><m:t>e</m:t></m:r></m:e>
    #|      <m:sup><m:r><m:t>−</m:t></m:r><m:d><m:e>
    #|        <m:sSup><m:e><m:r><a:rPr sz="1520"/><m:t>x</m:t></m:r></m:e>
    #|        <m:sup><m:r><a:rPr sz="1520"/><m:t>2</m:t></m:r></m:sup></m:sSup>
    #|      </m:e></m:d></m:sup>
    #|    </m:sSup></m:e>
    #|  </m:nary>
    #|</m:oMath></m:oMathPara>
  let layout = layout_presentation(
    equation_deck(expression),
    allow_bundled_fallbacks=true,
  )
  debug_inspect(layout.model.validate(), content="[]")
  let runs = text_runs(layout.model, 0)
  inspect(runs.map(r => r.text).join(""), content="∬ℝ2e−(x2)")
  // These cuts include a stretched fence and a second script level.
  // Their measured extents must survive the PDF body-text size policy.
  let pdf = layout_presentation(
    equation_deck(expression),
    allow_bundled_fallbacks=true,
    pdf_text_metrics=true,
  )
  let printed = text_runs(pdf.model, 0)
  assert_eq(printed.length(), runs.length())
  for i, run in printed {
    assert_true((run.baseline_pt - runs[i].baseline_pt).abs() <= 0.120001)
    assert_eq({ ..run, baseline_pt: runs[i].baseline_pt, }, runs[i])
  }
  guard runs is [op, domain, dim, base, _, _, x, power, _] else {
    fail("missing double integral or nested superscripts")
  }
  assert_true(layout.unsupported.is_empty())
  // Display integrals use a taller variant at the original point size.
  assert_eq(layout.model.fonts[op.font].family, MathDisplay)
  assert_eq(layout.model.fonts[domain.font].family, MathSymbols)
  assert_true(
    layout.fonts.face(MathDisplay).ascent_pt(op.size_pt) > base.size_pt,
  )
  assert_true(domain.size_pt < base.size_pt)
  assert_true(
    dim.size_pt > 0.54 * base.size_pt && dim.size_pt < 0.56 * base.size_pt,
  )
  assert_true(
    domain.baseline_pt > base.baseline_pt &&
    dim.baseline_pt < domain.baseline_pt,
  )
  assert_true(
    power.baseline_pt < x.baseline_pt && x.baseline_pt < base.baseline_pt,
  )
  assert_true(power.size_pt < x.size_pt && x.size_pt < base.size_pt)
  assert_true(
    @svg.render_page(layout.model, 0, fonts=layout.fonts).contains("∬"),
  )
}

///|
test "PPTX stacked limits and simultaneous scripts use distinct baselines" {
  let expression =
    #|<m:oMath><m:nary><m:naryPr><m:chr m:val="∑"/><m:limLoc m:val="undOvr"/></m:naryPr>
    #|  <m:sub><m:r><m:t>i=0</m:t></m:r></m:sub>
    #|  <m:sup><m:r><m:t>n</m:t></m:r></m:sup>
    #|  <m:e><m:sSubSup><m:e><m:r><m:t>a</m:t></m:r></m:e>
    #|     <m:sub><m:r><m:t>i</m:t></m:r></m:sub>
    #|     <m:sup><m:r><m:t>2</m:t></m:r></m:sup>
    #|  </m:sSubSup></m:e></m:nary></m:oMath>
  let layout = layout_presentation(equation_deck(expression))
  let runs = text_runs(layout.model, 0)
  guard runs is [op, lower, upper, base, sub, sup] else {
    fail("missing sum or scripts")
  }
  assert_true(
    op.text == "∑" && lower.x_pt <= op.x_pt && upper.x_pt >= op.x_pt,
  )
  assert_true(
    upper.baseline_pt < op.baseline_pt && lower.baseline_pt > op.baseline_pt,
  )
  assert_true(sub.x_pt == sup.x_pt && sub.x_pt > base.x_pt)
  assert_true(
    sub.baseline_pt > base.baseline_pt && sup.baseline_pt < base.baseline_pt,
  )
}

///|
test "PPTX delimiters distinguish omitted defaults from suppressed fences" {
  let expression =
    #|<m:oMath><m:d><m:dPr><m:begChr m:val="["/><m:endChr/><m:sepChr m:val=","/></m:dPr>
    #|  <m:e><m:r><m:t>a</m:t></m:r></m:e><m:e><m:r><m:t>b</m:t></m:r></m:e>
    #|</m:d><m:d><m:dPr><m:begChr m:val=""/></m:dPr>
    #|  <m:e><m:r><m:t>c</m:t></m:r></m:e><m:e><m:r><m:t>d</m:t></m:r></m:e>
    #|</m:d></m:oMath>
  let layout = layout_presentation(
    equation_deck(expression),
    allow_bundled_fallbacks=true,
  )
  inspect(
    text_runs(layout.model, 0).map(r => r.text).join(""),
    content="[a,bc│d)",
  )
}

///|
test "PPTX radicals keep the index separate and extend the rule over the body" {
  let expression =
    #|<m:oMath><m:rad>
    #|  <m:deg><m:r><m:t>3</m:t></m:r></m:deg>
    #|  <m:e><m:r><m:t>ab</m:t></m:r></m:e>
    #|</m:rad></m:oMath>
  let layout = layout_presentation(
    equation_deck(expression),
    allow_bundled_fallbacks=true,
  )
  guard text_runs(layout.model, 0) is [index, radical, body] else {
    fail("expected an index, a radical sign and its argument")
  }
  assert_true(radical.text == "√" && index.text == "3" && body.text == "ab")
  assert_true(
    index.baseline_pt < body.baseline_pt && index.size_pt < body.size_pt,
  )
  assert_true(radical.x_pt < body.x_pt)
  assert_true(
    graphic_ops(layout.model, 0)
    .iter()
    .any(op => {
      match op {
        Path(
          { segments: [MoveTo(x0, y0), LineTo(x1, y1)], stroke: Some(_), .. },
        ) => x0 == body.x_pt && x1 > x0 && y0 == y1 && y0 < body.baseline_pt
        _ => false
      }
    }),
  )
}

///|
test "PPTX fractions wrap as a unit between surrounding text runs" {
  let expression =
    #|<m:oMath><m:f><m:num><m:r><m:t>12345</m:t></m:r></m:num>
    #|<m:den><m:r><m:t>67890</m:t></m:r></m:den></m:f></m:oMath>
  let layout = layout_presentation(
    equation_deck(
      expression,
      before="<a:r><a:t>AAAAAA </a:t></a:r>",
      after="<a:r><a:t>B</a:t></a:r><a:br/><a:r><a:t>C</a:t></a:r>",
      wrap="square",
    ),
    allow_bundled_fallbacks=true,
  )
  let runs = text_runs(layout.model, 0)
  guard runs is [a, num, den, b, c] else { fail("broken inline fraction") }
  assert_true(
    a.baseline_pt < num.baseline_pt && num.baseline_pt < b.baseline_pt,
  )
  assert_true(
    b.baseline_pt < den.baseline_pt && den.baseline_pt < c.baseline_pt,
  )
  assert_true(
    num.x_pt == den.x_pt &&
    b.x_pt >= num.x_pt + num.advances_pt.fold(init=0.0, (x, y) => x + y),
  )
  assert_false(@svg.render_page(layout.model, 0).contains("\u{fffc}"))
}

///|
test "PPTX equation approximations follow the slide diagnostics policy" {
  let expression =
    #|<m:oMath><m:groupChr><m:groupChrPr><m:chr m:val="⏟"/></m:groupChrPr>
    #|  <m:e><m:r><m:t>x</m:t></m:r></m:e></m:groupChr></m:oMath>
  let bytes = equation_deck(expression)
  try layout_presentation(bytes) catch {
    Unsupported(reason) => assert_true(reason.contains("groupChr"))
    e => raise e
  } noraise {
    _ => fail("unimplemented equation decoration was silently dropped")
  }
  let preview = layout_presentation(bytes, skip_unsupported=true)
  assert_true(
    preview.unsupported is [{ slide: Some(1), outcome: Approximated, .. }],
  )
  assert_true(text_runs(preview.model, 0) is [{ text: "x", .. }])
}

///|
test "PPTX math fallback keeps digits upright and the source text selectable" {
  let expression =
    #|<m:oMath><m:r><a:rPr i="1"><a:latin typeface="Cambria Math"/></a:rPr>
    #|<m:t>h=2π</m:t></m:r><m:r><m:rPr><m:sty m:val="p"/></m:rPr>
    #|<a:rPr i="1"><a:latin typeface="Cambria Math"/></a:rPr><m:t>d</m:t></m:r></m:oMath>
  let layout = layout_presentation(
    equation_deck(expression),
    allow_bundled_fallbacks=true,
  )
  let runs = text_runs(layout.model, 0)
  inspect(runs.map(r => r.text).join(""), content="h=2πd")
  for run in runs {
    let font = layout.model.fonts[run.font]
    assert_eq(font.family, MathSymbols)
    assert_eq(font.italic, run.text is ("h" | "π"))
    let face = layout.fonts.face(font.family, italic=font.italic)
    for ch in run.text {
      assert_true(face.has_char(ch.to_int()))
    }
  }
  assert_true(layout.unsupported.is_empty())
}

///|
test "PPTX integral size respects inline, grow and caller-selected math fonts" {
  let inline =
    #|<m:oMath><m:nary><m:naryPr><m:chr m:val="∫"/>
    #|<m:ctrlPr><a:rPr><a:latin typeface="Cambria Math"/></a:rPr></m:ctrlPr>
    #|</m:naryPr><m:e><m:r><m:t>x</m:t></m:r></m:e></m:nary></m:oMath>
  let display = "<m:oMathPara>" + inline + "</m:oMathPara>"
  let small = display.replace(
    old="<m:naryPr>",
    new="<m:naryPr><m:grow m:val=\"0\"/>",
  )
  for formula in [inline, small] {
    let layout = layout_presentation(
      equation_deck(formula),
      allow_bundled_fallbacks=true,
    )
    let op = text_runs(layout.model, 0)[0]
    assert_eq(layout.model.fonts[op.font].family, MathSymbols)
    assert_eq(op.size_pt, 16.0)
  }
  let bytes = equation_deck(display)
  let explicit = layout_presentation(bytes, allow_bundled_fallbacks=true, font_fallbacks={
    "Cambria Math": ["Liberation Serif"],
  })
  let op = text_runs(explicit.model, 0)[0]
  assert_eq(explicit.model.fonts[op.font].family, "Liberation Serif")
  try layout_presentation(bytes) catch {
    MissingFont(family) => assert_eq(family, "Cambria Math")
    error => raise error
  } noraise {
    _ => fail("a bundled math face must be opt-in")
  }
}

///|
test "PPTX can add math after a text-only page without modifying caller fonts" {
  let first = source_slide(source_shape(probe_body("AB")))
  let plain = source_package([first], [0])
  let fonts = probe_fonts()
  let ordinary = layout_presentation(
    plain,
    fonts~,
    allow_bundled_fallbacks=true,
  )
  assert_false(ordinary.fonts.is_registered(MathSymbols))
  let body =
    $|<p:txBody><a:bodyPr/><a:p><a14:m xmlns:a14="\{@oxml.drawing_2010_ns}" xmlns:m="\{@oxml.math_ns}">
    $|<m:oMath><m:r><a:rPr><a:latin typeface="Cambria Math"/></a:rPr><m:t>ℝ</m:t></m:r></m:oMath>
    $|</a14:m></a:p></p:txBody>
  let layout = layout_presentation(
    source_package([first, source_slide(source_shape(body))], [0, 1]),
    fonts~,
    allow_bundled_fallbacks=true,
  )
  assert_false(fonts.is_registered(MathSymbols))
  assert_eq(text_runs(layout.model, 0)[0].text, "AB")
  let real = text_runs(layout.model, 1)[0]
  assert_eq(real.text, "ℝ")
  assert_eq(layout.model.fonts[real.font].family, MathSymbols)
  let svg = @svg.render_page(layout.model, 1, fonts=layout.fonts)
  assert_true(svg.contains("@font-face") && svg.contains("ℝ"))
}

///|
test "autofit scales the displayed integral, limits and nested scripts exactly once" {
  let expression =
    #|<m:oMathPara><m:oMath><m:nary><m:naryPr><m:chr m:val="∫"/>
    #|<m:limLoc m:val="subSup"/><m:ctrlPr><a:rPr sz="1600"><a:latin typeface="Cambria Math"/></a:rPr></m:ctrlPr>
    #|</m:naryPr><m:sub><m:r><a:rPr sz="1600"/><m:t>0</m:t></m:r></m:sub>
    #|<m:sup><m:r><a:rPr sz="1600"/><m:t>1</m:t></m:r></m:sup>
    #|<m:e><m:sSup><m:e><m:r><a:rPr sz="1600"/><m:t>x</m:t></m:r></m:e>
    #|<m:sup><m:r><a:rPr sz="1600"/><m:t>2</m:t></m:r></m:sup></m:sSup></m:e>
    #|</m:nary><m:r><m:t>=</m:t></m:r></m:oMath></m:oMathPara>
  fn layout(fit : String) -> Array[@pagelayout.GlyphRun] raise {
    let bytes = equation_deck(expression, fit~)
    let result = layout_presentation(bytes, allow_bundled_fallbacks=true)
    text_runs(result.model, 0)
  }
  let full = layout("")
  let half = layout("<a:normAutofit fontScale=\"50000\"/>")
  guard full is [op, lower, upper, x, sq, eq] && full.length() == half.length() else {
    fail("missing equation runs")
  }
  assert_eq(op.baseline_pt, eq.baseline_pt)
  assert_true(
    lower.baseline_pt > x.baseline_pt && upper.baseline_pt < sq.baseline_pt,
  )
  assert_true(lower.x_pt < upper.x_pt && upper.x_pt < x.x_pt)
  for i, run in full {
    let scaled = half[i]
    assert_eq(run.text, scaled.text)
    assert_true((run.size_pt - 2 * scaled.size_pt).abs() < 0.001)
    let dy = run.baseline_pt - op.baseline_pt
    assert_true(
      (dy - 2 * (scaled.baseline_pt - half[0].baseline_pt)).abs() < 0.05,
    )
  }
}

///|
test "the paragraph after a display equation starts below the hook with its own space-before" {
  let expression =
    #|<m:oMathPara><m:oMath><m:nary><m:naryPr><m:chr m:val="∫"/>
    #|<m:limLoc m:val="subSup"/><m:ctrlPr><a:rPr sz="1520"><a:latin typeface="Cambria Math"/></a:rPr></m:ctrlPr>
    #|</m:naryPr><m:sub><m:r><m:t>0</m:t></m:r></m:sub>
    #|<m:sup><m:r><m:t>∞</m:t></m:r></m:sup>
    #|<m:e><m:r><m:t>x</m:t></m:r></m:e></m:nary></m:oMath></m:oMathPara>
  let next_paragraph =
    #|<a:p><a:pPr><a:lnSpc><a:spcPts val="2400"/></a:lnSpc><a:spcBef><a:spcPts val="1300"/></a:spcBef></a:pPr>
    #|<a:r><a:rPr sz="1520"><a:latin typeface="Georgia"/></a:rPr><a:t>Next</a:t></a:r></a:p>
  let result = layout_presentation(
    equation_deck(expression, next_paragraph~),
    allow_bundled_fallbacks=true,
  )
  guard text_runs(result.model, 0) is [op, _, _, _, next] else {
    fail("lost following paragraph")
  }
  let hook = -result.fonts.face(MathDisplay).typographic_descent_pt(op.size_pt)
  let offset = next.baseline_pt - op.baseline_pt - hook
  assert_true(
    (offset - 13 - 18.0).abs() < 0.05,
    msg="expected space-before plus text ascent, got \{offset}",
  )
}

///|
test "display integral limits share the hooks without a second operand gap" {
  let expression =
    #|<m:oMathPara><m:oMath>
    #|  <m:nary><m:naryPr><m:chr m:val="∬"/></m:naryPr>
    #|    <m:sub><m:sSup><m:e><m:r><m:t>ℝ</m:t></m:r></m:e>
    #|      <m:sup><m:r><m:t>2</m:t></m:r></m:sup></m:sSup></m:sub>
    #|    <m:e><m:r><m:t>f</m:t></m:r></m:e>
    #|  </m:nary>
    #|  <m:nary><m:sub><m:r><m:t>0</m:t></m:r></m:sub>
    #|    <m:sup><m:r><m:t>2π</m:t></m:r></m:sup>
    #|    <m:e><m:nary><m:sub><m:r><m:t>0</m:t></m:r></m:sub>
    #|      <m:sup><m:r><m:t>∞</m:t></m:r></m:sup>
    #|      <m:e><m:r><m:t>e</m:t></m:r></m:e>
    #|    </m:nary></m:e>
    #|  </m:nary>
    #|</m:oMath></m:oMathPara>
  let end_properties =
    #|<a:endParaRPr sz="2000" i="1"><a:latin typeface="Cambria Math"/></a:endParaRPr>
  let layout = layout_presentation(
    equation_deck(expression, end_properties~),
    allow_bundled_fallbacks=true,
  )
  let runs = text_runs(layout.model, 0)
  guard runs is [both, domain, sq, f, first, lo, two, pi, second, zero, inf, e] else {
    fail("unexpected limit runs")
  }
  // Ratios measured from the PowerPoint display operators. Check each
  // operator relative to its own origin, independent of frame alignment.
  let em = both.size_pt
  assert_true(((domain.x_pt - both.x_pt) / em - 0.84).abs() < 0.05)
  assert_true(((f.x_pt - both.x_pt) / em - 1.76).abs() < 0.06)
  assert_true(((lo.x_pt - first.x_pt) / em - 0.44).abs() < 0.03)
  assert_true(((two.x_pt - first.x_pt) / em - 0.81).abs() < 0.03)
  assert_true(((second.x_pt - first.x_pt) / em - 1.90).abs() < 0.05)
  assert_true(((e.x_pt - second.x_pt) / em - 1.48).abs() < 0.05)
  assert_true((domain.size_pt / em - 0.73).abs() < 0.001)
  assert_true((sq.size_pt / em - 0.6).abs() < 0.001)
  assert_eq(layout.model.fonts[two.font].family, MathScript)
  assert_eq(layout.model.fonts[pi.font].family, MathScript)
  assert_true(layout.model.fonts[pi.font].italic)
  assert_false(layout.model.fonts[zero.font].italic)
  assert_eq(two.advances_pt, zero.advances_pt)
  // The nested power in the lower limit uses the cramped shift of its
  // parent, even if the control run repeats the full display size.
  assert_true(
    ((domain.baseline_pt - sq.baseline_pt) / domain.size_pt - 0.3003).abs() <
    0.001,
  )
  assert_eq(lo.baseline_pt, zero.baseline_pt)
  assert_eq(two.baseline_pt, inf.baseline_pt)
  assert_true(
    ((first.baseline_pt - two.baseline_pt) / em - 1.134).abs() < 0.001,
  )
  assert_true(((lo.baseline_pt - first.baseline_pt) / em - 0.949).abs() < 0.001)
  assert_true(layout.model.validate().is_empty())
}

///|
test "script operators use compact spacing but preserve explicit thin spaces" {
  let expression =
    #|<m:oMath><m:r><m:t>1</m:t></m:r><m:r><m:t>+</m:t></m:r><m:r><m:t>2</m:t></m:r>
    #|  <m:sSup><m:e><m:r><m:t>x</m:t></m:r></m:e><m:sup>
    #|    <m:r><m:t>1</m:t></m:r><m:r><m:t>+</m:t></m:r><m:r><m:t>2</m:t></m:r>
    #|  </m:sup></m:sSup><m:r><m:t>&#x2009;</m:t></m:r><m:r><m:t>d</m:t></m:r>
    #|</m:oMath>
  let end_properties =
    #|<a:endParaRPr sz="1800"><a:latin typeface="Cambria Math"/></a:endParaRPr>
  let layout = layout_presentation(
    equation_deck(expression, end_properties~),
    allow_bundled_fallbacks=true,
  )
  guard text_runs(layout.model, 0) is [one, plus, two, _, a, b, c, space, d] else {
    fail("missing arithmetic runs")
  }
  assert_true(plus.x_pt > one.x_pt + one.advances_pt[0])
  assert_true(two.x_pt > plus.x_pt + plus.advances_pt[0])
  assert_true((b.x_pt - a.x_pt - a.advances_pt[0]).abs() < 0.001)
  assert_true((c.x_pt - b.x_pt - b.advances_pt[0]).abs() < 0.001)
  assert_true((d.x_pt - space.x_pt - 3).abs() < 0.001)
}

///|
test "operators in one OMML run keep the spacing of separate atoms" {
  fn render(source : String) -> Array[@pagelayout.GlyphRun] raise {
    let expression =
      $|<m:oMath><m:r><m:t>\{source}</m:t></m:r></m:oMath>
    let end_properties =
      #|<a:endParaRPr sz="1800" i="1"><a:latin typeface="Cambria Math"/></a:endParaRPr>
    text_runs(
      layout_presentation(
        equation_deck(expression, end_properties~),
        allow_bundled_fallbacks=true,
      ).model,
      0,
    )
  }
  for operator in ["→", "=", "+"] {
    let joined = render("r\{operator}∞")
    let separate = render(
      "r</m:t></m:r><m:r><m:t>\{operator}</m:t></m:r><m:r><m:t>∞",
    )
    assert_eq(joined.map(r => r.text).join(""), "r\{operator}∞")
    fn positions(runs : Array[@pagelayout.GlyphRun]) -> Array[Double] {
      let positions = []
      for run in runs {
        let mut x = run.x_pt
        for a in run.advances_pt {
          positions.push(x)
          x += a
        }
      }
      positions
    }
    let p = positions(joined)
    assert_eq(p, positions(separate))
    let gap = if operator == "+" { 4.0 } else { 5.0 }
    assert_eq(p[1] - p[0] - joined[0].width_pt(), gap)
    assert_true(p[2] - p[1] > gap)
  }
}

///|
test "standalone math annotation uses its nominal line box despite a trailing zero-width run" {
  let expression =
    #|<m:oMath><m:d><m:e><m:r><a:rPr sz="1060"><a:latin typeface="Cambria Math"/></a:rPr><m:t>0,0</m:t></m:r></m:e></m:d></m:oMath>
  let end_properties =
    #|<a:endParaRPr sz="1060"><a:latin typeface="Cambria Math"/></a:endParaRPr>
  let mark =
    #|<a:r><a:rPr sz="1060"><a:latin typeface="NewComputerModernMath"/></a:rPr><a:t>&#x200B;</a:t></a:r>
  let before =
    #|<a:pPr><a:lnSpc><a:spcPct val="111083"/></a:lnSpc></a:pPr>
  for tail in ["", mark] {
    let result = layout_presentation(
      equation_deck(expression, before~, after=tail, end_properties~),
      allow_bundled_fallbacks=true,
    )
    let runs = text_runs(result.model, 0)
    assert_eq(runs[1].text, "0,0")
    assert_eq(runs[1].baseline_pt, 11)
    assert_true((runs[1].x_pt - 4.4).abs() < 0.1)
    assert_eq(runs[1].advances_pt, [5.875, 2.125, 5.875])
    assert_true(result.model.validate().is_empty())
  }
}

///|
test "registered math uses display and script glyphs without changing the original text" {
  let fonts = @fonts.FontRegistry::new()
  let base = fonts.register("Cambria Math", @testfonts.probe_math_ttf())
  // A caller can have a different font with the internal variant's name.
  fonts.register("Cambria Math Display", @testfonts.probe_ttf()) |> ignore
  let expression =
    #|<m:oMathPara><m:oMath><m:nary><m:naryPr><m:chr m:val="∫"/>
    #|<m:limLoc m:val="subSup"/></m:naryPr>
    #|<m:sub><m:r><m:t>2</m:t></m:r></m:sub>
    #|<m:sup><m:r><m:t>A</m:t></m:r></m:sup>
    #|<m:e><m:r><m:t>A2</m:t></m:r></m:e></m:nary></m:oMath></m:oMathPara>
  let end_properties =
    #|<a:endParaRPr sz="2000" i="1"><a:latin typeface="Cambria Math"/></a:endParaRPr>
  let layout = layout_presentation(
    equation_deck(expression, end_properties~),
    fonts~,
  )
  let runs = text_runs(layout.model, 0)
  assert_eq(runs.map(r => r.text), ["∫", "2", "A", "A", "2"])
  let glyphs = []
  for run in runs {
    let spec = layout.model.fonts[run.font]
    let face = layout.fonts.face(spec.family, italic=spec.italic)
    glyphs.push(face.glyph_id(run.text[0].to_int()).unwrap())
    assert_eq(spec.italic, run.text == "A")
  }
  assert_eq(glyphs, [5, 4, 4, 3, 3])
  assert_eq(runs[0].size_pt, 20)
  assert_eq(runs[0].baseline_pt, runs[3].baseline_pt)
  assert_eq(runs[1].size_pt, 14.6)
  assert_true(layout.font_substitutions.is_empty())
  assert_eq(base.glyph_id('∫'.to_int()), Some(2))
  assert_false(fonts.is_registered(layout.model.fonts[runs[0].font].family))
  let svg = @svg.render_page(layout.model, 0, fonts=layout.fonts)
  assert_true(svg.contains(">∫</text>"))
  assert_true(svg.contains(">A</text>"))
}

///|
test "Cambria substitute keeps the display hooks and script advances in separate grids" {
  let expression =
    #|<m:oMathPara><m:oMath>
    #|  <m:nary><m:naryPr><m:chr m:val="∬"/><m:supHide m:val="1"/></m:naryPr>
    #|    <m:sub><m:sSup><m:e><m:r><m:t>ℝ</m:t></m:r></m:e>
    #|      <m:sup><m:r><m:t>2</m:t></m:r></m:sup></m:sSup></m:sub>
    #|    <m:e><m:sSup><m:e><m:r><m:t>e</m:t></m:r></m:e>
    #|      <m:sup><m:r><m:t>−</m:t></m:r><m:d><m:e>
    #|        <m:sSup><m:e><m:r><m:t>x</m:t></m:r></m:e>
    #|          <m:sup><m:r><m:t>2</m:t></m:r></m:sup></m:sSup>
    #|      </m:e></m:d></m:sup>
    #|    </m:sSup></m:e>
    #|  </m:nary>
    #|</m:oMath></m:oMathPara>
  let end_properties =
    #|<a:endParaRPr sz="1520" i="1"><a:latin typeface="Cambria Math"/></a:endParaRPr>
  let layout = layout_presentation(
    equation_deck(expression, end_properties~),
    allow_bundled_fallbacks=true,
  )
  let runs = text_runs(layout.model, 0)
  guard runs is [op, domain, dim, base, minus, left, x, power, right] else {
    fail("incomplete script group")
  }
  // Relative to the display operator in the reference PDF. This also
  // checks that the second-level exponent receives the script cut's kern.
  for
    (run, dx) in [
      (domain, 12.695),
      (dim, 20.945),
      (base, 26.78),
      (minus, 35.095),
      (left, 43.22),
      (x, 48.205),
      (power, 55.215),
      (right, 61.05),
    ] {
    assert_true((run.x_pt - op.x_pt - dx).abs() < 0.01)
  }
}

///|
test "italic measurements follow the letter and script depth across OMML run breaks" {
  fn layout(content : String) -> Array[@pagelayout.GlyphRun] raise {
    let end_properties =
      #|<a:endParaRPr sz="2100" i="1"><a:latin typeface="Cambria Math"/></a:endParaRPr>
    let math =
      $|<m:oMathPara><m:oMath><m:sSup>
      $|<m:e><m:r><m:t>\{content}</m:t></m:r></m:e>
      $|<m:sup><m:r><m:t>\{content}</m:t></m:r></m:sup>
      $|</m:sSup><m:r><m:t>z</m:t></m:r></m:oMath></m:oMathPara>
    text_runs(
      layout_presentation(
        equation_deck(math, end_properties~),
        allow_bundled_fallbacks=true,
      ).model,
      0,
    )
  }
  let joined = layout("aλ")
  let split = layout("a</m:t></m:r><m:r><m:t>λ")
  guard joined is [base, exponent, tail] &&
    split is [a, lambda, small_a, small_lambda, other_tail] else {
    fail("missing italic text or script")
  }
  assert_eq(base.advances_pt, [a.advances_pt[0], lambda.advances_pt[0]])
  assert_eq(exponent.advances_pt, [
    small_a.advances_pt[0],
    small_lambda.advances_pt[0],
  ])
  assert_true((tail.x_pt - other_tail.x_pt).abs() < 0.001)
  assert_true((exponent.x_pt - small_a.x_pt).abs() < 0.001)
  assert_true((base.baseline_pt - 20).abs() < 0.001)
  assert_true((base.advances_pt[0] - 12.265).abs() < 0.001)
  assert_true((exponent.advances_pt[0] - 10.0).abs() < 0.001)
}
