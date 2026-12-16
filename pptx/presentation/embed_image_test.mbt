///|
fn media_part_names(prs : @presentation.Presentation) -> Array[String] {
  prs
  .opc_package()
  .parts()
  .filter(p => p.name.has_prefix("/ppt/media/"))
  .map(p => p.name)
}

///|
test "embed_image_mut: same-size images need an exact payload match" {
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  let bytes = fake_png()
  let first = prs.embed_image_mut(0, bytes)
  // Change only the last byte of the caller's buffer.
  let last = bytes.length() - 1
  bytes[last] = bytes[last] ^ b'\x01'
  let second = prs.embed_image_mut(0, bytes)
  let again = prs.embed_image_mut(0, fake_png())
  debug_inspect((first != second, first == again), content="(true, true)")
  debug_inspect(media_part_names(prs).length(), content="2")
}

///|
test "embed_image_mut: one media part per distinct image, one rel per slide" {
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  let _ = prs.add_slide_mut(0)
  let a0 = prs.embed_image_mut(0, fake_png())
  let a0_again = prs.embed_image_mut(0, fake_png())
  let b0 = prs.embed_image_mut(0, png_96x192())
  let a1 = prs.embed_image_mut(1, fake_png())
  debug_inspect(a0 == a0_again, content="true")
  debug_inspect(a0 == b0, content="false")
  debug_inspect(media_part_names(prs).length(), content="2")
  // Pictures built in memory and written with a single update per slide.
  let pic = (id, rid) => {
    @slide.Picture::of_image(
      id~,
      name="Picture",
      rid,
      x=Emu(0L),
      y=Emu(0L),
      cx=Emu(914_400L),
      cy=Emu(914_400L),
    )
  }
  prs.update_slide_mut(0, {
    ..prs.slides()[0],
    shapes: [Picture(pic(2, a0)), Picture(pic(3, b0)), Picture(pic(4, a0))],
  })
  prs.update_slide_mut(1, { ..prs.slides()[1], shapes: [Picture(pic(2, a1))], })
  let reopened = @presentation.Presentation::open(prs.save())
  debug_inspect(media_part_names(reopened).length(), content="2")
  let embeds = reopened.slides().map(s => s.shapes.length())
  debug_inspect(embeds, content="[3, 1]")
}

///|
test "embed_svg_image_mut: returns fallback and svg rels" {
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  let (png, svg) = prs.embed_svg_image_mut(
    0,
    svg_bytes=fake_svg(),
    fallback_bytes=fake_png(),
  )
  let (png2, svg2) = prs.embed_svg_image_mut(
    0,
    svg_bytes=fake_svg(),
    fallback_bytes=fake_png(),
  )
  debug_inspect(
    (png == png2, svg == svg2, png == svg),
    content=(
      #|(true, true, false)
    ),
  )
  debug_inspect(
    media_part_names(prs),
    content=(
      #|["/ppt/media/image1.png", "/ppt/media/image2.svg"]
    ),
  )
}

///|
test "embed_image_mut: rejects unknown bytes and bad slide index" {
  let prs = @presentation.Presentation::new()
  let _ = prs.add_slide_mut(0)
  let r1 = Some(prs.embed_image_mut(0, FixedArray::make(4, b'\x00'))) catch {
    _ => None
  }
  let r2 = Some(prs.embed_image_mut(5, fake_png())) catch { _ => None }
  debug_inspect((r1, r2), content="(None, None)")
}
