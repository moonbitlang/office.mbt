///|
test "chart sheet write and read" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  let chart_xml =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<c:chartSpace xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart">
    #|  <c:chart/>
    #|</c:chartSpace>
  ignore(workbook.add_chart_sheet("Chart1", chart_xml))
  let bytes = @xlsx.write(workbook)
  let archive = @zip.read_all(bytes)
  let workbook_xml = match archive.get("xl/workbook.xml") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing workbook.xml")
  }
  inspect(workbook_xml.contains("Chart1"), content="true")
  let chartsheet_xml = match archive.get("xl/chartsheets/sheet1.xml") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing chartsheet")
  }
  inspect(chartsheet_xml.contains("<chartsheet"), content="true")
  inspect(chartsheet_xml.contains("<drawing r:id=\"rId1\"/>"), content="true")
  let chartsheet_rels = match
    archive.get("xl/chartsheets/_rels/sheet1.xml.rels") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing chartsheet rels")
  }
  inspect(chartsheet_rels.contains("drawing"), content="true")
  let chart_part = match archive.get("xl/charts/chart1.xml") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing chart")
  }
  inspect(chart_part.contains("<c:chartSpace"), content="true")
  let drawing_rels = match archive.get("xl/drawings/_rels/drawing2.xml.rels") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing drawing rels")
  }
  inspect(drawing_rels.contains("../charts/chart1.xml"), content="true")
  let types_xml = match archive.get("[Content_Types].xml") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing content types")
  }
  inspect(types_xml.contains("/xl/chartsheets/sheet1.xml"), content="true")
  let parsed = @xlsx.read(bytes)
  inspect(parsed.chart_sheets().length(), content="1")
  let parsed_chart = parsed.chart_sheets()[0]
  inspect(parsed_chart.name(), content="Chart1")
  inspect(parsed_chart.chart_xml().contains("<c:chartSpace"), content="true")
}

///|
test "chart sheet MCE selects the supported drawing fallback" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  ignore(
    workbook.add_chart_sheet(
      "Good", "<c:chartSpace xmlns:c=\"http://schemas.openxmlformats.org/drawingml/2006/chart\"><c:chart><c:title><c:tx><c:rich><a:p xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"><a:r><a:t>GOOD</a:t></a:r></a:p></c:rich></c:tx></c:title></c:chart></c:chartSpace>",
    ),
  )
  ignore(
    workbook.add_chart_sheet(
      "Bad", "<c:chartSpace xmlns:c=\"http://schemas.openxmlformats.org/drawingml/2006/chart\"><c:chart><c:title><c:tx><c:rich><a:p xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"><a:r><a:t>BAD</a:t></a:r></a:p></c:rich></c:tx></c:title></c:chart></c:chartSpace>",
    ),
  )
  let archive = @zip.read_all(@xlsx.write(workbook))
  guard archive.get("xl/chartsheets/sheet1.xml") is Some(sheet_bytes) else {
    fail("missing first chart sheet")
  }
  let sheet_xml = @encoding/utf8.decode(sheet_bytes) catch {
    _ => fail("chart sheet is not UTF-8")
  }
  let with_namespaces = sheet_xml.replace(
    old="<chartsheet ",
    new="<chartsheet xmlns:mc=\"http://schemas.openxmlformats.org/markup-compatibility/2006\" xmlns:x=\"urn:unsupported\" mc:Ignorable=\"x\" ",
  )
  let projected = with_namespaces.replace(
    old="<drawing r:id=\"rId1\"/>",
    new="<mc:AlternateContent><mc:Choice Requires=\"x\"><drawing r:id=\"rIdBad\"/></mc:Choice><mc:Fallback><drawing r:id=\"rId1\"/></mc:Fallback></mc:AlternateContent>",
  )
  assert_true(projected != sheet_xml)
  assert_true(
    archive.replace(
      "xl/chartsheets/sheet1.xml",
      @encoding/utf8.encode(projected),
    ),
  )
  let rels_path = "xl/chartsheets/_rels/sheet1.xml.rels"
  guard archive.get(rels_path) is Some(rels_bytes) else {
    fail("missing first chart-sheet relationships")
  }
  let rels = @encoding/utf8.decode(rels_bytes) catch {
    _ => fail("chart-sheet relationships are not UTF-8")
  }
  let with_bad = rels.replace(
    old="</Relationships>",
    new="<Relationship Id=\"rIdBad\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/drawing\" Target=\"../drawings/drawing3.xml\"/></Relationships>",
  )
  assert_true(with_bad != rels)
  assert_true(archive.replace(rels_path, @encoding/utf8.encode(with_bad)))
  let parsed = @xlsx.read(@zip.write(archive, preserve=true))
  assert_eq(parsed.chart_sheets().length(), 2)
  assert_true(parsed.chart_sheets()[0].chart_xml().contains("GOOD"))
  assert_false(parsed.chart_sheets()[0].chart_xml().contains(">BAD<"))
}

///|
test "chart sheet with options (excelize-like)" {
  let workbook = @xlsx.Workbook::new()
  let sheet = workbook.add_sheet("Sheet1")
  sheet.set_cell("A2", "Small")
  sheet.set_cell("A3", "Normal")
  sheet.set_cell("A4", "Large")
  sheet.set_cell("B1", "Apple")
  sheet.set_cell("C1", "Orange")
  sheet.set_cell("D1", "Pear")
  sheet.set_cell("B2", "2")
  sheet.set_cell("C2", "3")
  sheet.set_cell("D2", "3")
  sheet.set_cell("B3", "5")
  sheet.set_cell("C3", "2")
  sheet.set_cell("D3", "4")
  sheet.set_cell("B4", "6")
  sheet.set_cell("C4", "7")
  sheet.set_cell("D4", "8")
  let opts = @xlsx.ChartOptions::new(Col3DClustered)
  opts.title = "Fruit 3D Clustered Column Chart"
  opts.series.push(
    @xlsx.ChartSeries::new(
      "Sheet1!$B$1:$D$1",
      "Sheet1!$B$2:$D$2",
      name="Sheet1!$A$2",
    ),
  )
  opts.series.push(
    @xlsx.ChartSeries::new(
      "Sheet1!$B$1:$D$1",
      "Sheet1!$B$3:$D$3",
      name="Sheet1!$A$3",
    ),
  )
  opts.series.push(
    @xlsx.ChartSeries::new(
      "Sheet1!$B$1:$D$1",
      "Sheet1!$B$4:$D$4",
      name="Sheet1!$A$4",
    ),
  )
  ignore(workbook.add_chart_sheet_with_options("Chart1", opts))
  let mut sheet_idx = 0
  for i, name in workbook.get_sheet_list() {
    if name == "Chart1" {
      sheet_idx = i
      break
    }
  }
  workbook.set_active_sheet(sheet_idx)
  let result : Result[Unit, Error] = Ok(
    workbook.set_cell_value("Chart1", "A1", Bool(true)),
  ) catch {
    e => Err(e)
  }
  guard result is Err(@xlsx.XlsxError::InvalidSheetOperation(msg~)) else {
    fail("expected chartsheet not-a-worksheet error")
  }
  inspect(msg.contains("not a worksheet"), content="true")
  let exists_result : Result[@xlsx.ChartSheet, Error] = Ok(
    workbook.add_chart_sheet_with_options("Sheet1", opts),
  ) catch {
    e => Err(e)
  }
  inspect(
    exists_result is Err(@xlsx.XlsxError::SheetAlreadyExists(_)),
    content="true",
  )
  let name_result : Result[@xlsx.ChartSheet, Error] = Ok(
    workbook.add_chart_sheet_with_options("Sheet:1", opts),
  ) catch {
    e => Err(e)
  }
  inspect(
    name_result is Err(@xlsx.XlsxError::InvalidSheetName(_)),
    content="true",
  )
  let bytes = @xlsx.write(workbook)
  let archive = @zip.read_all(bytes)
  let chart_part = match archive.get("xl/charts/chart1.xml") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing chart")
  }
  inspect(
    chart_part.contains("<a:t>Fruit 3D Clustered Column Chart</a:t>"),
    content="true",
  )
}

///|
test "chart sheet state setter" {
  let workbook = @xlsx.Workbook::new()
  ignore(workbook.add_sheet("Sheet1"))
  let chart = workbook.add_chart_sheet("Chart1", "<chart/>")
  debug_inspect(chart.state(), content="Visible")
  chart.set_state(chart.state())
  debug_inspect(chart.state(), content="Visible")
}
