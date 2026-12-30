///|
priv struct OutlineThicknessStats {
  mut start_x : Double
  mut start_y : Double
  mut cur_x : Double
  mut cur_y : Double
  mut double_area : Double
  mut perimeter : Double
  mut min_x : Double
  mut min_y : Double
  mut max_x : Double
  mut max_y : Double
  mut segments : Int32
  mut has_point : Bool
}

///|
fn OutlineThicknessStats::new() -> OutlineThicknessStats {
  {
    start_x: 0.0,
    start_y: 0.0,
    cur_x: 0.0,
    cur_y: 0.0,
    double_area: 0.0,
    perimeter: 0.0,
    min_x: 0.0,
    min_y: 0.0,
    max_x: 0.0,
    max_y: 0.0,
    segments: 0,
    has_point: false,
  }
}

///|
fn OutlineThicknessStats::touch_point(
  self : OutlineThicknessStats,
  x : Double,
  y : Double,
) -> Unit {
  if !self.has_point {
    self.min_x = x
    self.max_x = x
    self.min_y = y
    self.max_y = y
    self.has_point = true
  } else {
    if x < self.min_x {
      self.min_x = x
    }
    if x > self.max_x {
      self.max_x = x
    }
    if y < self.min_y {
      self.min_y = y
    }
    if y > self.max_y {
      self.max_y = y
    }
  }
}

///|
fn OutlineThicknessStats::add_chord(
  self : OutlineThicknessStats,
  x1 : Double,
  y1 : Double,
) -> Unit {
  let dx = x1 - self.cur_x
  let dy = y1 - self.cur_y
  let len = @math.hypot(dx, dy)
  if len > 0.0001 {
    self.double_area += self.cur_x * y1 - x1 * self.cur_y
    self.perimeter += len
    self.segments += 1
    self.touch_point(x1, y1)
  }
  self.cur_x = x1
  self.cur_y = y1
}

///|
fn OutlineThicknessStats::consume_elements(
  self : OutlineThicknessStats,
  elements : ArrayView[@read_fonts.PathElement],
) -> Unit {
  for el in elements {
    match el {
      MoveTo(x~, y~) => {
        let px = x.to_double()
        let py = y.to_double()
        self.start_x = px
        self.start_y = py
        self.cur_x = px
        self.cur_y = py
        self.touch_point(px, py)
      }
      LineTo(x~, y~) => self.add_chord(x.to_double(), y.to_double())
      QuadTo(cx0~, cy0~, x~, y~) => {
        let x0 = self.cur_x
        let y0 = self.cur_y
        let cx = cx0.to_double()
        let cy = cy0.to_double()
        let x2 = x.to_double()
        let y2 = y.to_double()
        for step in 1..<=4 {
          let t = step.to_double() * 0.25
          let mt = 1.0 - t
          let px = mt * mt * x0 + 2.0 * mt * t * cx + t * t * x2
          let py = mt * mt * y0 + 2.0 * mt * t * cy + t * t * y2
          self.add_chord(px, py)
        }
      }
      CurveTo(cx0~, cy0~, cx1~, cy1~, x~, y~) => {
        let x0 = self.cur_x
        let y0 = self.cur_y
        let c0x = cx0.to_double()
        let c0y = cy0.to_double()
        let c1x = cx1.to_double()
        let c1y = cy1.to_double()
        let x3 = x.to_double()
        let y3 = y.to_double()
        for step in 1..<=4 {
          let t = step.to_double() * 0.25
          let mt = 1.0 - t
          let b0 = mt * mt * mt
          let b1 = 3.0 * mt * mt * t
          let b2 = 3.0 * mt * t * t
          let b3 = t * t * t
          let px = b0 * x0 + b1 * c0x + b2 * c1x + b3 * x3
          let py = b0 * y0 + b1 * c0y + b2 * c1y + b3 * y3
          self.add_chord(px, py)
        }
      }
      Close => self.add_chord(self.start_x, self.start_y)
    }
  }
}

///|
/// Return `(stem_thickness_1000, perimeter_1000, bbox_fill_ratio)` for a
/// drawn glyph outline normalized to a 1000-unit em square, rejecting tiny
/// punctuation marks and solid-box placeholder test glyphs.
fn OutlineThicknessStats::normalized_metrics(
  self : OutlineThicknessStats,
  scale_to_1000 : Double,
) -> (Double, Double, Double)? {
  if !self.has_point || self.segments < 3 || self.perimeter <= 1.0 {
    return None
  }
  let bbox_w = (self.max_x - self.min_x) * scale_to_1000
  let bbox_h = (self.max_y - self.min_y) * scale_to_1000
  // Skip small dots, hyphens, commas, and accents whose vertical/horizontal
  // span is too small to distinguish stem weight reliably.
  if bbox_w.max(bbox_h) < 340.0 || bbox_w <= 10.0 || bbox_h <= 10.0 {
    return None
  }
  let area_1000 = 0.5 * self.double_area.abs() * scale_to_1000 * scale_to_1000
  let perim_1000 = self.perimeter * scale_to_1000
  let fill_ratio = area_1000 / (bbox_w * bbox_h)
  // Reject synthetic 4-edge solid-rectangle placeholder glyphs (e.g. `.notdef`
  // or unit-test dummy boxes wider than a stem with >90% solid box fill).
  if self.segments <= 5 && bbox_w > 240.0 && fill_ratio > 0.90 {
    return None
  }
  let stem_1000 = 2.0 * area_1000 / perim_1000
  if stem_1000 <= 5.0 || stem_1000 > 260.0 {
    return None
  }
  Some((stem_1000, perim_1000, fill_ratio))
}

///|
fn pdf_weight_from_sampled_outline_metrics(
  samples : ArrayView[(Double, Double, Double)],
) -> Int32? {
  if samples.is_empty() {
    return None
  }
  let mut simple_sum = 0.0
  let mut simple_count = 0
  let mut complex_stem_sum = 0.0
  let mut complex_fill_sum = 0.0
  let mut complex_count = 0
  for sample in samples {
    let (stem, perim, fill) = sample
    if perim <= 3800.0 {
      simple_sum += stem
      simple_count += 1
    } else {
      complex_stem_sum += stem
      complex_fill_sum += fill
      complex_count += 1
    }
  }
  if simple_count > 0 {
    let avg_stem = simple_sum / simple_count.to_double()
    if avg_stem >= 145.0 {
      return Some(800)
    } else if avg_stem >= 108.0 {
      return Some(700)
    }
  }
  if complex_count > 0 {
    let avg_stem = complex_stem_sum / complex_count.to_double()
    let avg_fill = complex_fill_sum / complex_count.to_double()
    if avg_stem >= 74.0 && avg_fill >= 0.38 {
      return Some(700)
    }
  }
  None
}

///|
/// Estimate bold weight from actual glyph outline stem thickness (`2 * Area /
/// Perimeter` in 1000-UPEM design units) when a subsetted font stripped `OS/2`
/// and carries no explicit weight metadata (common in variable-font subsets).
fn pdf_sfnt_estimate_weight_from_outlines(
  font_ref : @read_fonts.FontRef,
) -> Int32? {
  let head = font_ref.head() catch { _ => return None }
  let upem = head.units_per_em()
  if upem <= 0 {
    return None
  }
  let scale = 1000.0 / upem.to_double()
  let num_glyphs = try font_ref.maxp() catch {
    _ => return None
  } noraise {
    m => m.num_glyphs()
  }
  if num_glyphs <= 1 {
    return None
  }
  let outlines = @skrifa.OutlineGlyphCollection::new(font_ref)
  let samples : Array[(Double, Double, Double)] = []
  for gid in 1..<num_glyphs {
    if samples.length() >= 8 {
      break
    }
    guard outlines.get(@font_types.GlyphId::from_int(gid)) is Some(glyph) else {
      continue
    }
    let pen = @read_fonts.RecordingPen::new()
    let ok = try glyph.draw_unscaled([], pen) catch {
      _ => false
    } noraise {
      _ => true
    }
    if !ok || pen.elements.is_empty() {
      continue
    }
    let stats = OutlineThicknessStats::new()
    stats.consume_elements(pen.elements)
    if stats.normalized_metrics(scale) is Some(metric) {
      samples.push(metric)
    }
  }
  pdf_weight_from_sampled_outline_metrics(samples)
}
