// Notes-page geometry of the notes master.

///|
fn boxes(
  slide_w : Int64,
  slide_h : Int64,
  page_w : Int64,
  page_h : Int64,
) -> ((Int64, Int64, Int64, Int64), (Int64, Int64, Int64, Int64)) {
  let (image, body) = notes_page_boxes(slide_w, slide_h, page_w, page_h)
  ((image.x, image.y, image.w, image.h), (body.x, body.y, body.w, body.h))
}

///|
test "notes_page_boxes: a 4:3 slide on a portrait notes page, as PowerPoint" {
  // PowerPoint's own boxes for this deck, as (x, y, w, h).
  debug_inspect(
    boxes(9_144_000L, 6_858_000L, 6_858_000L, 9_144_000L),
    content=(
      #|(
      #|  (1143000, 685800, 4572000, 3429000),
      #|  (685800, 4400550, 5486400, 3600450),
      #|)
    ),
  )
}

///|
test "notes_page_boxes: every slide size, on either notes page" {
  let slides = [
    (9_144_000L, 6_858_000L),
    (12_192_000L, 6_858_000L),
    (9_144_000L, 5_715_000L),
    (9_144_000L, 5_143_500L),
    (9_144_000L, 6_858_000L),
    (9_906_000L, 6_858_000L),
    (10_287_000L, 6_858_000L),
    (7_315_200L, 914_400L),
    (6_858_000L, 9_144_000L),
    (6_858_000L, 12_192_000L),
    (6_858_000L, 6_858_000L),
    (1L, 50_000_000L),
  ]
  let pages = [(6_858_000L, 9_144_000L), (9_144_000L, 6_858_000L)]
  let problems = []
  for slide in slides {
    for page in pages {
      let (image, body) = notes_page_boxes(slide.0, slide.1, page.0, page.1)
      let at = "\{slide.0}x\{slide.1} on \{page.0}x\{page.1}"
      if image.y + image.h > body.y {
        problems.push("\{at}: the image overlaps the notes")
      }
      if image.x < 0L ||
        image.y < 0L ||
        image.x + image.w > page.0 ||
        body.y + body.h > page.1 {
        problems.push("\{at}: off the page")
      }
      if image.w < 0L || image.h < 0L || body.w <= 0L || body.h <= 0L {
        problems.push("\{at}: a negative size")
      }
      // The slide's shape, to within a unit of truncation.
      let skew = (image.w.to_double() * slide.1.to_double() -
      image.h.to_double() * slide.0.to_double()).abs()
      if skew > slide.0.to_double() + slide.1.to_double() {
        problems.push("\{at}: not the slide's shape")
      }
    }
  }
  debug_inspect(problems, content="[]")
}

///|
test "notes_page_boxes: sizes that are not positive count as the defaults" {
  let default = boxes(9_144_000L, 6_858_000L, 6_858_000L, 9_144_000L)
  debug_inspect(
    boxes(0L, 6_858_000L, 6_858_000L, 9_144_000L) == default,
    content="true",
  )
  debug_inspect(
    boxes(9_144_000L, 6_858_000L, -1L, 9_144_000L) == default,
    content="true",
  )
}

///|
test "notes_page_boxes: no overflow for the largest sizes" {
  let max = 9_223_372_036_854_775_807L
  let (image, body) = notes_page_boxes(max, max, max, max)
  debug_inspect(
    image.x >= 0L &&
    image.y >= 0L &&
    image.w >= 0L &&
    image.h >= 0L &&
    body.y >= 0L &&
    body.h > 0L &&
    image.y + image.h <= body.y,
    content="true",
  )
}
