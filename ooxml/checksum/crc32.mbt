///|
// Reflected IEEE CRC-32 polynomial, as used by ZIP.
let crc32_table : FixedArray[UInt32] = FixedArray::makei(256, index => {
  let mut value = index.reinterpret_as_uint()
  for _ in 0..<8 {
    value = (value >> 1) ^ (if (value & 1) == 0 { 0 } else { 0xEDB88320 })
  }
  value
})

///|
fn crc32_update(crc : UInt32, bytes : BytesView) -> UInt32 {
  let mut crc = crc
  for byte in bytes {
    let index = ((crc ^ byte.to_uint()) & 0xFF).reinterpret_as_int()
    crc = crc32_table[index] ^ (crc >> 8)
  }
  crc
}

///|
/// Compute the IEEE CRC-32 of a payload.
pub fn crc32(bytes : BytesView) -> UInt32 {
  crc32_update(0xFFFFFFFF, bytes) ^ 0xFFFFFFFF
}

///|
/// Compute a CRC-32, checking cancellation before, between 4 KiB chunks,
/// and after the last chunk.
pub fn crc32_cancellable(bytes : BytesView, cancelled~ : () -> Bool) -> UInt32? {
  guard !cancelled() else { return None }
  let mut crc : UInt32 = 0xFFFFFFFF
  let mut start = 0
  while start < bytes.length() {
    guard start == 0 || !cancelled() else { return None }
    let end = start + (bytes.length() - start).min(4096)
    crc = crc32_update(crc, bytes[start:end])
    start = end
  }
  if cancelled() {
    None
  } else {
    Some(crc ^ 0xFFFFFFFF)
  }
}
