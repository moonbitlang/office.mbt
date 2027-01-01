///|
/// Convert the grid to frame-relative boundaries. Exporters can give
/// automatic rows zero height. Share the unused extent between them,
/// or use the mean positive size when the fixed rows already fill it.
fn table_axis(sizes : Array[Double], extent : Double) -> Array[Double] raise {
  let mut total = 0.0
  let mut automatic = 0
  for size in sizes {
    guard size >= 0 else {
      raise InvalidPresentation("negative table cell size")
    }
    total += size
    if size == 0 {
      automatic += 1
    }
  }
  let flexible = if automatic == 0 {
    0.0
  } else if total < extent {
    (extent - total) / automatic.to_double()
  } else {
    total / (sizes.length() - automatic).to_double()
  }
  let factor = extent / (total + flexible * automatic.to_double())
  let boundaries = [0.0]
  let mut cursor = 0.0
  for size in sizes {
    cursor += if size == 0 { flexible } else { size }
    boundaries.push(cursor * factor)
  }
  boundaries[sizes.length()] = extent
  boundaries
}

///|
fn cell_text(
  body : @slide.TextBody,
  props : @slide.TableCellProperties?,
  regions : Array[(BorderSource, TableRegion)],
) -> @slide.TextBody {
  let mut properties = body.body_properties.unwrap_or(
    @slide.BodyProperties::default(),
  )
  if props is Some(cell) {
    let { margin_l: left, margin_r: right, margin_t: top, margin_b: bottom, .. } = cell
    properties = properties.with_insets(left?, right?, top?, bottom?)
    if cell.anchor is Some(anchor) {
      properties = properties.with_anchor(anchor)
    }
    if cell.vertical_text is Some(vertical) {
      properties = properties.with_vertical_text(vertical)
    }
  }
  fn styled(run : @slide.RunProperties) -> @slide.RunProperties {
    let mut result = run
    for i = regions.length() - 1; i >= 0; i = i - 1 {
      let style = regions[i].1.text
      result = {
        ..result,
        fill: merge_option(result.fill, style.fill),
        bold: merge_option(result.bold, style.bold),
        italic: merge_option(result.italic, style.italic),
        latin: merge_option(result.latin, style.latin),
      }
    }
    result
  }
  let paragraphs = body.paragraphs.map(paragraph => {
    let content = paragraph.content.map(item => {
      match item {
        RunContent(run) =>
          @slide.ParagraphContent::RunContent({
            ..run,
            properties: styled(run.properties),
          })
        FieldContent(field) =>
          FieldContent({ ..field, properties: styled(field.properties), })
        Break(run) => Break(styled(run))
        MathContent(_) => item
      }
    })
    {
      ..paragraph,
      content,
      end_run_properties: paragraph.end_run_properties.map(styled),
    }
  })
  { ..body, body_properties: Some(properties), paragraphs, }
}

///|
/// Collapse coincident edges before painting. Direct borders (including
/// explicit noFill) outrank regional borders, then the wider stroke wins.
priv struct TableEdge {
  priority : BorderSource
  line : @oxml.Stroke
}

///|
fn cell_edge(
  direct : @oxml.Stroke?,
  regions : Array[(BorderSource, TableRegion)],
  side : String,
  inside : String?,
) -> TableEdge? {
  let mut edge = None
  for (source, region) in regions {
    let key = match inside {
      Some(key) if source == WholeTable => key
      Some("insideV") if source is (RowBand | EdgeRow) => "insideV"
      Some("insideH") if source is (ColumnBand | EdgeColumn) => "insideH"
      _ => side
    }
    if region.borders.get(key) is Some(line) {
      edge = Some(TableEdge::{ priority: source, line, })
    }
  }
  guard direct is Some(line) else { return edge }
  let line = match edge {
    Some(base) => merge_stroke(Some(line), base.line)
    None => line
  }
  Some({ priority: Direct, line, })
}

///|
/// Exporters may store only a frame extent and zero-height rows. Preserve
/// spare room in the frame, expand for wrapped lines, and leave off the
/// extra interline space beneath the last descender. Fixed rows and cells
/// spanning several rows keep their explicit grid constraints.
fn table_rows(
  context : SlideContext,
  table : @slide.Table,
  props : @slide.TableProperties,
  styles : Map[String, TableRegion],
  xs : Array[Double],
  extent : Double,
  measured : Map[(Int32, Int32), MeasuredText],
) -> Array[Double] raise {
  let heights = table.rows.map(row => emu(row.height))
  let count = heights.length()
  let cols = table.grid.length()
  if heights.contains(0) {
    let allocated = table_axis(heights, extent)
    for r, row in table.rows {
      if heights[r] != 0 {
        continue
      }
      let mut logical = 0.0
      let mut content = 0.0
      for c, cell in row.cells {
        guard !cell.h_merge &&
          !cell.v_merge &&
          cell.row_span == 1 &&
          cell.grid_span > 0 &&
          cell.grid_span <= cols - c &&
          cell.text_body is Some(body) &&
          has_text(body) else {
          continue
        }
        let regions = table_cell_regions(styles, props, r, c, count, cols)
        let width = xs[c + cell.grid_span] - xs[c]
        let plan = measure_text(
          context,
          cell_text(body, cell.properties, regions),
          width,
        )
        let required = plan.height - plan.trailing_leading
        logical = @cmp.maximum(logical, plan.height)
        content = @cmp.maximum(content, required)
        measured[(r, c)] = { ..plan, height: required, }
      }
      let available = allocated[r + 1] - allocated[r]
      heights[r] = content + @cmp.maximum(0.0, available - logical)
    }
  }
  // A resize can leave the frame height stale. Use the row extents.
  table_axis(heights, heights.fold(init=0.0, (sum, h) => sum + h))
}

///|
fn draw_table(
  context : SlideContext,
  frame : @slide.GraphicFrame,
  table : @slide.Table,
  ops : Array[@pagelayout.GraphicOp],
) -> Unit raise {
  let cols = table.grid.length()
  let rows = table.rows.length()
  guard rows > 0 && cols > 0 else {
    raise Unsupported(
      "unimplemented table in \{context.part}, object \{frame.id}",
    )
  }
  guard frame.transform is Some(transform) else {
    raise InvalidPresentation("table \{frame.id} has no position")
  }
  let box = begin_transform(ops, transform)
  let context = context.translated(
    emu(transform.offset.x),
    emu(transform.offset.y),
  )
  guard box.width > 0 && box.height > 0 else {
    raise InvalidPresentation("table \{frame.id} has no extent")
  }
  let props = table.properties.unwrap_or(@slide.TableProperties::default())
  let styles = table_regions(context, props)
  let xs = table_axis(table.grid.map(emu), box.width)
  for r, row in table.rows {
    guard row.cells.length() == cols else {
      raise InvalidPresentation(
        "table \{frame.id} row \{r} does not match its grid",
      )
    }
  }
  let measured = Map([])
  let ys = table_rows(context, table, props, styles, xs, box.height, measured)
  let box = { ..box, height: ys[rows], }
  let rtl = props.rtl == Some(true)
  fn x(index : Int32) -> Double {
    if rtl {
      box.width - xs[index]
    } else {
      xs[index]
    }
  }
  if props.fill is Some(fill) {
    paint_path(
      context,
      ops,
      box,
      [Rectangle(0, 0, box.width, box.height)],
      Some(fill),
      None,
    )
  }
  let edges : Map[(Bool, Int32, Int32), TableEdge] = Map([])
  fn border(
    horizontal : Bool,
    band : Int32,
    start : Int32,
    end : Int32,
    edge : TableEdge?,
    continuation : (Int32) -> @oxml.Stroke?,
  ) {
    for i in start..<end {
      // A merged cell carries its outline along an exposed perimeter.
      // On a shared grid line the adjacent cell owns each remaining
      // segment unless the continuation explicitly overrides it. Never
      // reintroduce a border explicitly suppressed by the merged cell.
      let segment = if i == start {
        edge
      } else if continuation(i) is Some(line) {
        let line = match edge {
          Some(base) => merge_stroke(Some(line), base.line)
          None => line
        }
        Some({ priority: Direct, line, })
      } else if edge is Some({ priority: Direct, line, }) &&
        !(line.fill is Some(NoFill)) {
        Some({ priority: Continued, line, })
      } else {
        edge
      }
      guard segment is Some(edge) else { continue }
      let key = (horizontal, band, i)
      if edges.get(key) is Some(prev) {
        if prev.priority > edge.priority ||
          (
            prev.priority == edge.priority &&
            prev.line.width.map(emu).unwrap_or(1.0) >=
            edge.line.width.map(emu).unwrap_or(1.0)
          ) {
          continue
        }
      }
      edges[key] = edge
    }
  }
  let covered = Array::make(cols, 0)
  for r, row in table.rows {
    for c, cell in row.cells {
      if covered[c] > r {
        continue
      }
      guard !cell.h_merge &&
        !cell.v_merge &&
        cell.grid_span > 0 &&
        cell.grid_span <= cols - c &&
        cell.row_span > 0 &&
        cell.row_span <= rows - r else {
        raise InvalidPresentation("invalid table merge in object \{frame.id}")
      }
      let end_col = c + cell.grid_span
      let end_row = r + cell.row_span
      for k in c..<end_col {
        guard covered[k] <= r else {
          raise InvalidPresentation("overlapping table cells")
        }
        covered[k] = end_row
      }
      let w = xs[end_col] - xs[c]
      let h = ys[end_row] - ys[r]
      let l = if rtl { end_col } else { c }
      let right = if rtl { c } else { end_col }
      let regions = table_cell_regions(styles, props, r, c, rows, cols)
      let pr = cell.properties
      let mut fill = None
      for (_, region) in regions {
        fill = merge_option(region.fill, fill)
      }
      fill = merge_option(pr.bind(p => p.fill), fill)
      let rect = [@pagelayout.PathSegment::Rectangle(0, 0, w, h)]
      let cell_box = PaintBox::{ width: w, height: h, rotated: box.rotated, }
      ops.push(Save)
      ops.push(Transform({ a: 1, b: 0, c: 0, d: 1, e: x(l), f: ys[r], }))
      let context = context.translated(x(l), ys[r])
      paint_path(context, ops, cell_box, rect, fill, None)
      if pr is Some(p) {
        if p.border_tl_to_br is Some(_) {
          paint_path(
            context,
            ops,
            cell_box,
            [MoveTo(0, 0), LineTo(w, h)],
            None,
            p.border_tl_to_br,
          )
        }
        if p.border_bl_to_tr is Some(_) {
          paint_path(
            context,
            ops,
            cell_box,
            [MoveTo(0, h), LineTo(w, 0)],
            None,
            p.border_bl_to_tr,
          )
        }
      }
      if cell.text_body is Some(body) && has_text(body) {
        ops.push(Clip(rect, NonZero))
        if measured.get((r, c)) is Some(plan) {
          plan.paint(context, h, ops)
        } else {
          draw_text(context, cell_text(body, pr, regions), w, h, ops)
        }
      }
      ops.push(Restore)
      border(
        false,
        l,
        r,
        end_row,
        cell_edge(
          pr.bind(p => p.border_left),
          regions,
          "left",
          if l > 0 && l < cols {
            Some("insideV")
          } else {
            None
          },
        ),
        i => {
          table.rows[i].cells[if rtl { end_col - 1 } else { c }].properties.bind(p => {
              p.border_left
            },
          )
        },
      )
      border(
        false,
        right,
        r,
        end_row,
        cell_edge(
          pr.bind(p => p.border_right),
          regions,
          "right",
          if right > 0 && right < cols {
            Some("insideV")
          } else {
            None
          },
        ),
        i => {
          table.rows[i].cells[if rtl { c } else { end_col - 1 }].properties.bind(p => {
              p.border_right
            },
          )
        },
      )
      border(
        true,
        r,
        c,
        end_col,
        cell_edge(
          pr.bind(p => p.border_top),
          regions,
          "top",
          if r > 0 {
            Some("insideH")
          } else {
            None
          },
        ),
        i => row.cells[i].properties.bind(p => p.border_top),
      )
      border(
        true,
        end_row,
        c,
        end_col,
        cell_edge(
          pr.bind(p => p.border_bottom),
          regions,
          "bottom",
          if end_row < rows {
            Some("insideH")
          } else {
            None
          },
        ),
        i => {
          table.rows[end_row - 1].cells[i].properties.bind(p => p.border_bottom)
        },
      )
    }
  }
  for key, edge in edges {
    let (horizontal, band, i) = key
    let path : Array[@pagelayout.PathSegment] = if horizontal {
      [MoveTo(x(i), ys[band]), LineTo(x(i + 1), ys[band])]
    } else {
      [MoveTo(x(band), ys[i]), LineTo(x(band), ys[i + 1])]
    }
    paint_path(context, ops, box, path, None, Some(edge.line))
  }
  ops.push(Restore)
}
