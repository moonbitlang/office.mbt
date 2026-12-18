///|
let max_colourspace_eval_depth : Int32 = 8

///|
fn clamp01(v : Double) -> Double {
  if v.is_nan() || v <= 0.0 {
    0.0
  } else if v >= 1.0 {
    1.0
  } else {
    v
  }
}

///|
fn clamp_range(v : Double, lo : Double, hi : Double) -> Double {
  if v.is_nan() {
    lo
  } else if v < lo {
    lo
  } else if v > hi {
    hi
  } else {
    v
  }
}

///|
fn srgb_compand(linear : Double) -> Double {
  let c = clamp01(linear)
  if c <= 0.0031308 {
    clamp01(12.92 * c)
  } else {
    clamp01(1.055 * @math.pow(c, 1.0 / 2.4) - 0.055)
  }
}

///|
/// Convert CIE XYZ (with source white point `wp`) to D65 sRGB.
fn xyz_to_srgb_colour(
  x : Double,
  y : Double,
  z : Double,
  wp : @pdflite.PdfTristimulusPoint,
) -> @colour.PdfContentColour {
  let sx = if wp.x > 0.0001 { x * (0.95047 / wp.x) } else { x }
  let sy = if wp.y > 0.0001 { y * (1.0 / wp.y) } else { y }
  let sz = if wp.z > 0.0001 { z * (1.08883 / wp.z) } else { z }
  let r_lin = 3.2404542 * sx - 1.5371385 * sy - 0.4985314 * sz
  let g_lin = -0.9692660 * sx + 1.8760108 * sy + 0.0415560 * sz
  let b_lin = 0.0556434 * sx - 0.2040259 * sy + 1.0572252 * sz
  PdfContentRGB(srgb_compand(r_lin), srgb_compand(g_lin), srgb_compand(b_lin))
}

///|
fn colourspace_arity(space : @pdflite.PdfColourSpace) -> Int32 {
  match space {
    PdfDeviceGray
    | PdfCalGray(_, _, _)
    | PdfIndexed(_, _)
    | PdfSeparation(_, _, _) => 1
    PdfDeviceRGB | PdfCalRGB(_, _, _, _) | PdfLab(_, _, _) => 3
    PdfDeviceCMYK => 4
    PdfICCBased(n, _, _, _, _) => n
    PdfDeviceN(names, _, _, _) => names.length()
    PdfPatternWithBaseColourSpace(base) => colourspace_arity(base)
    PdfPattern => 0
  }
}

///|
fn initial_colour_of_space(
  doc : @pdflite.PdfDocument,
  space : @pdflite.PdfColourSpace,
) -> @colour.PdfContentColour? {
  match space {
    PdfDeviceGray => Some(PdfContentGrey(0.0))
    PdfDeviceRGB => Some(PdfContentRGB(0.0, 0.0, 0.0))
    PdfDeviceCMYK => Some(PdfContentCMYK(0.0, 0.0, 0.0, 1.0))
    PdfCalGray(_, _, _) => eval_colour_in_space(doc, space, [0.0], 0)
    PdfCalRGB(_, _, _, _) | PdfLab(_, _, _) =>
      eval_colour_in_space(doc, space, [0.0, 0.0, 0.0], 0)
    PdfICCBased(n, alt, _, _, _) =>
      match n {
        1 => Some(PdfContentGrey(0.0))
        3 => Some(PdfContentRGB(0.0, 0.0, 0.0))
        4 => Some(PdfContentCMYK(0.0, 0.0, 0.0, 1.0))
        _ => initial_colour_of_space(doc, alt)
      }
    PdfIndexed(_, _) => eval_colour_in_space(doc, space, [0.0], 0)
    PdfSeparation(_, _, _) => eval_colour_in_space(doc, space, [1.0], 0)
    PdfDeviceN(names, _, _, _) =>
      eval_colour_in_space(doc, space, Array::make(names.length(), 1.0), 0)
    PdfPattern | PdfPatternWithBaseColourSpace(_) => None
  }
}

///|
fn eval_pattern_colour_in_space(
  doc : @pdflite.PdfDocument,
  space : @pdflite.PdfColourSpace,
  comps : ArrayView[Double],
) -> @colour.PdfContentColour? {
  match space {
    PdfPatternWithBaseColourSpace(base) if comps.length() >=
      colourspace_arity(base) => eval_colour_in_space(doc, base, comps, 0)
    PdfPattern | PdfPatternWithBaseColourSpace(_) => None
    _ => eval_colour_in_space(doc, space, comps, 0)
  }
}

///|
fn eval_colour_in_space(
  doc : @pdflite.PdfDocument,
  space : @pdflite.PdfColourSpace,
  comps : ArrayView[Double],
  depth : Int32,
) -> @colour.PdfContentColour? {
  if depth > max_colourspace_eval_depth {
    return None
  }
  match space {
    PdfDeviceGray =>
      if comps.length() >= 1 {
        Some(PdfContentGrey(clamp01(comps[0])))
      } else {
        None
      }
    PdfDeviceRGB =>
      if comps.length() >= 3 {
        Some(
          PdfContentRGB(clamp01(comps[0]), clamp01(comps[1]), clamp01(comps[2])),
        )
      } else {
        None
      }
    PdfDeviceCMYK =>
      if comps.length() >= 4 {
        Some(
          PdfContentCMYK(
            clamp01(comps[0]),
            clamp01(comps[1]),
            clamp01(comps[2]),
            clamp01(comps[3]),
          ),
        )
      } else {
        None
      }
    PdfICCBased(n, alt, _, _, _) =>
      match n {
        1 if comps.length() >= 1 => Some(PdfContentGrey(clamp01(comps[0])))
        3 if comps.length() >= 3 =>
          Some(
            PdfContentRGB(
              clamp01(comps[0]),
              clamp01(comps[1]),
              clamp01(comps[2]),
            ),
          )
        4 if comps.length() >= 4 =>
          Some(
            PdfContentCMYK(
              clamp01(comps[0]),
              clamp01(comps[1]),
              clamp01(comps[2]),
              clamp01(comps[3]),
            ),
          )
        _ => eval_colour_in_space(doc, alt, comps, depth + 1)
      }
    PdfCalGray(wp, _, gamma) =>
      if comps.length() >= 1 {
        let g = if gamma > 0.0 { gamma } else { 1.0 }
        let a = @math.pow(clamp01(comps[0]), g)
        Some(xyz_to_srgb_colour(wp.x * a, wp.y * a, wp.z * a, wp))
      } else {
        None
      }
    PdfCalRGB(wp, _, gamma, matrix) =>
      if comps.length() >= 3 {
        let gr = if gamma.length() >= 1 && gamma[0] > 0.0 {
          gamma[0]
        } else {
          1.0
        }
        let gg = if gamma.length() >= 2 && gamma[1] > 0.0 {
          gamma[1]
        } else {
          1.0
        }
        let gb = if gamma.length() >= 3 && gamma[2] > 0.0 {
          gamma[2]
        } else {
          1.0
        }
        let is_identity = matrix.length() == 9 &&
          (matrix[0] - 1.0).abs() < 0.001 &&
          matrix[1].abs() < 0.001 &&
          matrix[2].abs() < 0.001 &&
          matrix[3].abs() < 0.001 &&
          (matrix[4] - 1.0).abs() < 0.001 &&
          matrix[5].abs() < 0.001 &&
          matrix[6].abs() < 0.001 &&
          matrix[7].abs() < 0.001 &&
          (matrix[8] - 1.0).abs() < 0.001
        if is_identity &&
          (gr - 1.0).abs() < 0.001 &&
          (gg - 1.0).abs() < 0.001 &&
          (gb - 1.0).abs() < 0.001 {
          Some(
            PdfContentRGB(
              clamp01(comps[0]),
              clamp01(comps[1]),
              clamp01(comps[2]),
            ),
          )
        } else {
          let a = @math.pow(clamp01(comps[0]), gr)
          let b = @math.pow(clamp01(comps[1]), gg)
          let c = @math.pow(clamp01(comps[2]), gb)
          let (x, y, z) = if matrix.length() == 9 {
            (
              matrix[0] * a + matrix[3] * b + matrix[6] * c,
              matrix[1] * a + matrix[4] * b + matrix[7] * c,
              matrix[2] * a + matrix[5] * b + matrix[8] * c,
            )
          } else {
            (a, b, c)
          }
          Some(xyz_to_srgb_colour(x, y, z, wp))
        }
      } else {
        None
      }
    PdfLab(wp, _, range) =>
      if comps.length() >= 3 {
        let amin = if range.length() >= 1 { range[0] } else { -100.0 }
        let amax = if range.length() >= 2 { range[1] } else { 100.0 }
        let bmin = if range.length() >= 3 { range[2] } else { -100.0 }
        let bmax = if range.length() >= 4 { range[3] } else { 100.0 }
        let l_star = clamp_range(comps[0], 0.0, 100.0)
        let a_star = clamp_range(comps[1], amin, amax)
        let b_star = clamp_range(comps[2], bmin, bmax)
        let fy = (l_star + 16.0) / 116.0
        let fx = fy + a_star / 500.0
        let fz = fy - b_star / 200.0
        let inv_f = (t : Double) => {
          if t >= 6.0 / 29.0 {
            t * t * t
          } else {
            108.0 / 841.0 * (t - 4.0 / 29.0)
          }
        }
        Some(
          xyz_to_srgb_colour(
            wp.x * inv_f(fx),
            wp.y * inv_f(fy),
            wp.z * inv_f(fz),
            wp,
          ),
        )
      } else {
        None
      }
    PdfIndexed(base, table) =>
      if comps.length() >= 1 && !table.is_empty() {
        let raw_idx = if comps[0].is_nan() {
          0
        } else {
          comps[0].round().to_int()
        }
        let idx = raw_idx.clamp(min=0, max=table.length() - 1)
        let bytes = table[idx].1
        let sub : Array[Double] = [ for v in bytes => v.to_double() / 255.0 ]
        eval_colour_in_space(doc, base, sub, depth + 1)
      } else {
        None
      }
    PdfSeparation(cname, alt, tint_obj) => {
      if comps.is_empty() {
        return None
      }
      let name_str = name_of_pdf_name(cname)
      if name_str == "/None" {
        None
      } else if name_str == "/All" {
        Some(PdfContentGrey(1.0 - clamp01(comps[0])))
      } else {
        let mapped_opt = try
          doc.parse_function(tint_obj).eval(comps[:1])
        catch {
          _ => None
        } noraise {
          res => Some(res)
        }
        match mapped_opt {
          Some(mapped) => eval_colour_in_space(doc, alt, mapped, depth + 1)
          None => initial_colour_of_space(doc, alt)
        }
      }
    }
    PdfDeviceN(names, alt, tint_obj, _) => {
      let arity = names.length()
      if arity <= 0 || comps.length() < arity {
        return None
      }
      let mut all_none = true
      for n in names {
        if name_of_pdf_name(n) != "/None" {
          all_none = false
          break
        }
      }
      if all_none {
        return None
      }
      let mapped_opt = try
        doc.parse_function(tint_obj).eval(comps[:arity])
      catch {
        _ => None
      } noraise {
        res => Some(res)
      }
      match mapped_opt {
        Some(mapped) => eval_colour_in_space(doc, alt, mapped, depth + 1)
        None => initial_colour_of_space(doc, alt)
      }
    }
    PdfPatternWithBaseColourSpace(base) =>
      if comps.length() >= colourspace_arity(base) {
        eval_colour_in_space(doc, base, comps, depth + 1)
      } else {
        None
      }
    PdfPattern => None
  }
}

///|
fn lookup_default_device_cs(
  doc : @pdflite.PdfDocument,
  resources : @syntax.PdfObject,
  default_key : String,
  fallback : @pdflite.PdfColourSpace,
) -> @pdflite.PdfColourSpace {
  guard doc.lookup_direct(pdf_key("/ColorSpace"), resources) is Some(cs_dict) &&
    doc.lookup_direct(pdf_key(default_key), cs_dict) is Some(def_obj) else {
    return fallback
  }
  try doc.read_colour_space(resources, def_obj) catch {
    _ => fallback
  } noraise {
    opt => opt.unwrap_or(fallback)
  }
}

///|
fn resolve_named_colourspace(
  doc : @pdflite.PdfDocument,
  resources : @syntax.PdfObject,
  name : @core.PdfName,
) -> @pdflite.PdfColourSpace {
  match name_of_pdf_name(name) {
    "/DeviceGray" | "/G" =>
      lookup_default_device_cs(doc, resources, "/DefaultGray", PdfDeviceGray)
    "/DeviceRGB" | "/RGB" =>
      lookup_default_device_cs(doc, resources, "/DefaultRGB", PdfDeviceRGB)
    "/DeviceCMYK" | "/CMYK" =>
      lookup_default_device_cs(doc, resources, "/DefaultCMYK", PdfDeviceCMYK)
    "/Pattern" => PdfPattern
    _ =>
      try doc.read_colour_space(resources, PdfNameObject(name)) catch {
        _ => PdfDeviceGray
      } noraise {
        opt => opt.unwrap_or(PdfDeviceGray)
      }
  }
}
