///|
/// A soft mask is positioned in the user space in effect at the gs
/// operator. Bound the form by the page in that space, including strokes
/// and the colours extending beyond the ends of the gradient.
fn mask_bounds(
  ctm : @pagelayout.Matrix,
  page : @pagelayout.Page,
) -> Array[Double]? {
  let det = ctm.a * ctm.d - ctm.b * ctm.c
  guard det != 0.0 else { return None }
  // Transform the centre and the two half extents by the inverse CTM.
  let w = page.width_pt / 2.0
  let h = page.height_pt / 2.0
  let cx = (ctm.d * (w - ctm.e) - ctm.c * (h - ctm.f)) / det
  let cy = (ctm.a * (h - ctm.f) - ctm.b * (w - ctm.e)) / det
  let dx = (ctm.d.abs() * w + ctm.c.abs() * h) / det.abs()
  let dy = (ctm.b.abs() * w + ctm.a.abs() * h) / det.abs()
  Some([cx - dx, cy - dy, cx + dx, cy + dy])
}

///|
/// Paint the stop opacities as luminosities in an isolated gray group.
/// The form inherits the current transformation, so only the gradient's
/// own placement goes into its stream. The colour pattern includes both.
fn GraphicResources::gradient_mask(
  self : GraphicResources,
  gradient : @pagelayout.Gradient,
  alphas : Array[Double],
  ctm : @pagelayout.Matrix,
  opacity : Double,
  page : @pagelayout.Page,
) -> Int32? {
  guard alphas.length() == gradient.stops.length() else { return None }
  if gradient.degenerate_color() is Some(_) && alphas.last() is Some(alpha) {
    return Some(self.gstate(opacity * alpha, opacity * alpha))
  }
  guard mask_bounds(ctm, page) is Some(bounds) else { return None }
  let (kind, coords, canonical) = canonical_shape(gradient.shape)
  let shading = self.shading(gradient, kind, coords, alphas~)
  let m = gradient.transform.after(canonical)
  let matrix = [m.a, m.b, m.c, m.d, m.e, m.f].map(exact_real).join(" ")
  let key = "mask \{opacity} \{shading} \{matrix} \{bounds.map(exact_real).join(" ")}"
  if self.gstates.get(key) is Some(number) {
    return Some(number)
  }
  let data = @utf8.encode("\{matrix} cm /A sh\n")
  let group = self.document.add_object(
    @syntax.pdf_stream(
      PdfDictionary([
        (name("/Type"), PdfNameObject(name("/XObject"))),
        (name("/Subtype"), PdfNameObject(name("/Form"))),
        (name("/BBox"), PdfArray(bounds.map(v => PdfExactReal(v)))),
        (
          name("/Group"),
          PdfDictionary([
            (name("/S"), PdfNameObject(name("/Transparency"))),
            (name("/CS"), PdfNameObject(name("/DeviceGray"))),
            (name("/I"), PdfBoolean(true)),
          ]),
        ),
        (
          name("/Resources"),
          PdfDictionary([
            (
              name("/Shading"),
              PdfDictionary([(name("/A"), PdfIndirect(shading))]),
            ),
          ]),
        ),
        (name("/Length"), PdfInteger(data.length())),
      ]),
      StreamGot(data),
    ),
  )
  let number = self.document.add_object(
    PdfDictionary([
      (name("/Type"), PdfNameObject(name("/ExtGState"))),
      // Some readers apply the nonstroking alpha to a masked shading
      // stroke. Each mask scopes just one paint, so set both alike.
      (name("/ca"), PdfReal(opacity)),
      (name("/CA"), PdfReal(opacity)),
      (
        name("/SMask"),
        PdfDictionary([
          (name("/S"), PdfNameObject(name("/Luminosity"))),
          (name("/G"), PdfIndirect(group)),
        ]),
      ),
    ]),
  )
  self.gstates[key] = number
  Some(number)
}
