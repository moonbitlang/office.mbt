///|
test "open_zip enforces ZIP archive entry count limit" {
  let archive = @mbtzip.Archive::Archive()
  for i in 0..<8193 {
    archive.insert("part_\{i}.txt", b"")
  }
  let bytes = @mbtzip.write(archive)
  let rejected = try {
    let _ = @zip.open_zip(bytes)
    false
  } catch {
    InvalidZip(_) => true
    _ => false
  }
  assert_true(rejected)
}
