///|
test "set_master_background_mut replaces the master's <p:bg> and survives save" {
  let prs = @presentation.Presentation::new()
  let before = prs.master_background(0)
  debug_inspect(before is Some(StyleReference(_, _)), content="true")
  let fill = @oxml.Fill::SolidFill(
    @oxml.Color::srgb(@units.RgbColor::new(0x10, 0x20, 0x30)),
  )
  prs.set_master_background_mut(
    0,
    Properties(@slide.BackgroundProperties::of_fill(fill)),
  )
  let reopened = @presentation.Presentation::open(prs.save())
  debug_inspect(
    reopened.master_background(0),
    content=(
      #|Some(
      #|  Properties(
      #|    {
      #|      fill: Some(SolidFill({ base: Srgb({ r: 16, g: 32, b: 48 }), transforms: [], extension: [] })),
      #|      shade_to_title: false,
      #|      effects: None,
      #|      extension: [],
      #|    },
      #|  ),
      #|)
    ),
  )
  // Exactly one <p:bg>, first in <p:cSld>.
  let xml = @oxml.bytes_to_string(
    reopened
    .opc_package()
    .require_part("/ppt/slideMasters/slideMaster1.xml")
    .bytes(),
  )
  let csld = xml.find("<p:cSld>").unwrap()
  debug_inspect(xml[csld:].has_prefix("<p:cSld><p:bg><p:bgPr>"), content="true")
  debug_inspect(xml.split("<p:bg>").count(), content="2")
  debug_inspect(
    (try reopened.master_background(5) catch {
      _ => None
    } noraise {
      _ => Some(())
    })
    is None,
    content="true",
  )
}
