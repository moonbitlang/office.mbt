///|
test "Package::open enforces ZIP archive entry count limit" {
  let archive = @zip.Archive::Archive()
  for i in 0..<8193 {
    archive.insert("part_\{i}.txt", b"")
  }
  let bytes = @zip.write(archive).to_fixedarray()
  let rejected = try {
    let _ = @opc.Package::open(bytes)
    false
  } catch {
    ZipFailure(_) => true
    _ => false
  }
  assert_true(rejected)
}
