///|
/// Callers outside the package compare and match outcomes and read findings.
test "finding outcomes are usable from outside the package" {
  let outcomes = [@pptx.Approximated, Omitted]
  assert_true(outcomes[1] == Omitted)
  assert_true(outcomes[0] != Omitted)
  let labels = outcomes.map(outcome => {
    match outcome {
      Approximated => "approximated"
      Omitted => "omitted"
    }
  })
  debug_inspect(
    labels,
    content=(
      #|["approximated", "omitted"]
    ),
  )
  debug_inspect(
    ToJson::to_json(outcomes).stringify(),
    content=(
      #|"[\"Approximated\",\"Omitted\"]"
    ),
  )
}
