///|
test "adversarial grid_span is bounded without overflow or OOM" {
  let table = @table.Table::new([
    @table.Row::new([
      @table.Cell::new([para("huge")], grid_span=500_000_000),
      @table.Cell::new([para("more")], grid_span=2_000_000_000),
    ]),
  ])
  assert_eq(table.column_count(), 1024)
  let cols = table.resolve_columns(468.0)
  assert_eq(cols.length(), 1024)
  let laid = @table.layout_table(table, 468.0)
  assert_eq(laid.columns.length(), 1024)
  // Direct public helper resists signed Int32 overflow and negative column indices
  assert_eq(@table.cell_span_pt([10.0, 20.0, 30.0], 1, 2_147_483_647), 50.0)
  assert_eq(@table.cell_span_pt([10.0, 20.0, 30.0], -1, 2), 0.0)
  assert_eq(@table.column_offset_pt([10.0, 20.0, 30.0], -1), 0.0)
}
