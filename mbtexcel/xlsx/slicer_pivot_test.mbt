///|
test "slicer: Slicer::new validation and cache sanitization" {
  let empty : Result[@xlsx.Slicer, Error] = Ok(@xlsx.Slicer::new("")) catch {
    e => Err(e)
  }
  inspect(
    empty is Err(@xlsx.XlsxError::InvalidSheetOperation(_)),
    content="true",
  )
  let s1 = @xlsx.Slicer::new("1.a")
  inspect(s1.cache, content="Slicer__.a")
  let s2 = @xlsx.Slicer::new("A-1")
  inspect(s2.cache, content="Slicer_A_1")
}

///|
test "slicer: pivot cache xml generation" {
  let workbook = @xlsx.Workbook::new()
  let sheet = workbook.add_sheet("Sheet1")
  // Minimal pivot that exposes a cacheField named \"Region\" for slicer discovery.
  ignore(
    sheet.add_pivot_table_xml(
      "<pivotTableDefinition name=\"Pivot1\"/>",
      "<pivotCacheDefinition><cacheFields count=\"1\"><cacheField name=\"Region\"/></cacheFields></pivotCacheDefinition>",
      name="Pivot1",
    ),
  )
  let opts = @xlsx.SlicerOptions::new("Region", "E1", "Sheet1", "Pivot1")
  opts.set_item_desc(true)
  workbook.add_slicer("Sheet1", opts)
  let bytes = @xlsx.write(workbook)
  let archive = @zip.read_all(bytes)
  let cache_xml = match archive.get("xl/slicerCaches/slicerCache1.xml") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing slicerCache1.xml")
  }
  inspect(cache_xml.contains("<pivotTables>"), content="true")
  inspect(cache_xml.contains("name=\"Pivot1\""), content="true")
  inspect(cache_xml.contains("sortOrder=\"descending\""), content="true")
  inspect(
    cache_xml.contains(
      "xmlns:xr10=\"http://schemas.microsoft.com/office/spreadsheetml/2016/revision10\"",
    ),
    content="true",
  )
  inspect(
    cache_xml.contains(
      "xmlns:xr10=\"http://schemas.microsoft.com/office/spreadsheetml/2009/9/main\"",
    ),
    content="false",
  )
  inspect(cache_xml.contains("pivotCacheId=\"1\""), content="true")
  let slicer_xml = match archive.get("xl/slicers/slicer1.xml") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing slicer1.xml")
  }
  inspect(
    slicer_xml.contains(
      "xmlns:xr10=\"http://schemas.microsoft.com/office/spreadsheetml/2016/revision10\"",
    ),
    content="true",
  )
  let pivot_cache_xml = match
    archive.get("xl/pivotCache/pivotCacheDefinition1.xml") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing pivotCacheDefinition1.xml")
  }
  inspect(
    pivot_cache_xml.contains(
      "xmlns:x14=\"http://schemas.microsoft.com/office/spreadsheetml/2009/9/main\"",
    ),
    content="true",
  )
  inspect(
    pivot_cache_xml.contains("<x14:pivotCacheDefinition pivotCacheId=\"1\"/>"),
    content="true",
  )
  let parsed = @xlsx.read(bytes)
  let slicers = parsed.get_slicers("Sheet1")
  inspect(slicers.length(), content="1")
  inspect(slicers[0].source_name, content="Region")
  inspect(slicers[0].item_desc, content="true")
}

///|
test "slicer: preserves and allocates pivot cache slicer ids" {
  let workbook = @xlsx.Workbook::new()
  let sheet = workbook.add_sheet("Sheet1")
  ignore(
    sheet.add_pivot_table_xml(
      "<pivotTableDefinition name=\"PivotA\"/>",
      "<pivotCacheDefinition xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:x14=\"http://schemas.microsoft.com/office/spreadsheetml/2009/9/main\"><cacheFields count=\"1\"><cacheField name=\"Region\"/></cacheFields><extLst><ext uri=\"{725AE2AE-9491-48be-B2B4-4EB974FC3084}\"><x14:pivotCacheDefinition pivotCacheId=\"9\"/></ext></extLst></pivotCacheDefinition>",
      name="PivotA",
    ),
  )
  ignore(
    sheet.add_pivot_table_xml(
      "<pivotTableDefinition name=\"PivotB\"/>",
      "<pivotCacheDefinition xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><cacheFields count=\"1\"><cacheField name=\"Region\"/></cacheFields></pivotCacheDefinition>",
      name="PivotB",
    ),
  )
  workbook.add_slicer(
    "Sheet1",
    @xlsx.SlicerOptions::new("Region", "E1", "Sheet1", "PivotA"),
  )
  workbook.add_slicer(
    "Sheet1",
    @xlsx.SlicerOptions::new("Region", "J1", "Sheet1", "PivotB"),
  )
  let bytes = @xlsx.write(workbook)
  let archive = @zip.read_all(bytes)
  let slicer_cache1 = match archive.get("xl/slicerCaches/slicerCache1.xml") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing slicerCache1.xml")
  }
  let slicer_cache2 = match archive.get("xl/slicerCaches/slicerCache2.xml") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing slicerCache2.xml")
  }
  inspect(slicer_cache1.contains("pivotCacheId=\"9\""), content="true")
  inspect(slicer_cache2.contains("pivotCacheId=\"10\""), content="true")
  let pivot_cache1 = match
    archive.get("xl/pivotCache/pivotCacheDefinition1.xml") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing pivotCacheDefinition1.xml")
  }
  let pivot_cache2 = match
    archive.get("xl/pivotCache/pivotCacheDefinition2.xml") {
    Some(value) => @encoding/utf8.decode(value)
    None => fail("missing pivotCacheDefinition2.xml")
  }
  inspect(
    pivot_cache1.contains("<x14:pivotCacheDefinition pivotCacheId=\"9\"/>"),
    content="true",
  )
  inspect(
    pivot_cache2.contains("<x14:pivotCacheDefinition pivotCacheId=\"10\"/>"),
    content="true",
  )
}
