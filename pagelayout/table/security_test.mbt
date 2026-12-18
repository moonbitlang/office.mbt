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

///|
test "non-finite percentage widths and oversized indent resolve to finite non-negative columns" {
  let inf = 1.0 / 0.0
  let nan = 0.0 / 0.0
  let table = @table.Table::new(
    [
      @table.Row::new([
        @table.Cell::new([para("a")], width=Percent(inf)),
        @table.Cell::new([para("b")], width=Percent(nan)),
      ]),
    ],
    width=Percent(inf),
    indent=Twips(200_000),
  )
  let w = table.width_pt(468.0)
  assert_true(!w.is_nan() && !w.is_inf() && w >= 0.0)
  let cols = table.resolve_columns(468.0)
  assert_eq(cols.length(), 2)
  for col in cols {
    assert_true(!col.is_nan() && !col.is_inf() && col >= 0.0)
  }

  // Subnormal positive percentage widths must not overflow `table_pt / total` to +Infinity or NaN.
  let subnormal = @table.Table::new([
    @table.Row::new([
      @table.Cell::new([para("tiny")], width=Percent(1.0e-311)),
      @table.Cell::new([para("zero")], width=Nil),
    ]),
  ])
  let sub_cols = subnormal.resolve_columns(468.0)
  assert_eq(sub_cols.length(), 2)
  for col in sub_cols {
    assert_true(!col.is_nan() && !col.is_inf() && col >= 0.0)
  }
}
