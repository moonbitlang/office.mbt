# PPTX page layout

`layout_presentation` reads presentation, layout, master and theme parts into the
shared `PageModel`. It preserves presentation slide order and source geometry.
The input archive is never rewritten. The returned `fonts` catalog is the one
that measured the model; pass it to `svg.render_pages` to embed the matching
TrueType or CFF programs in standalone SVGs.

Register locally available fonts before layout. Embedded EOT (uncompressed,
XOR-obfuscated or MTX-compressed) or raw SFNT faces are added to an independent copy of that registry. Caller faces
take precedence, so an application can supply a decoded or installed face.
`font_fallbacks` maps source family names to ordered replacement families; those
replacements must be registered or bundled. Font versions and fallback choices
affect glyph widths and wrapping. `allow_bundled_fallbacks=true` opts into the
standard bundled replacements and reports each substitution in
`font_substitutions`. These choices are document inputs, not global state.

The current renderer handles rectangular, rounded-rectangle, elliptical,
triangular, diamond, right-arrow and literal custom-geometry shapes,
straight/bent/curved connectors, solid colors, theme color mappings, slide backgrounds, rectangular,
rounded-rectangle and elliptical picture crops, rotation, flips and nested group
transforms. Shapes, strokes and backgrounds support linear gradients and circular
gradients with a point focus. SVG and PDF retain the color and opacity of each
stop. Custom paths on the same shape share a gradient coordinate system.
Shapes can inherit theme fills and lines through style matrix references.
Local paint and line attributes take precedence. Pictures can inherit their
position and size from the corresponding layout or master placeholder.

Tables use the frame dimensions, grid widths, row heights and merge spans.
Cell text is clipped to the merged cell. The renderer handles cell margins,
fills, shared borders, horizontal and vertical bands, header and corner
styles and direct text overrides. Embedded table styles take precedence
over the built-in grid styles and Medium Style 2 accent styles. In preview
mode an unknown style uses a plain grid and reports the approximation.

Text layout includes style inheritance, paragraph and run metrics, explicit
spacing, language-specific line breaks, character bullets, single underlines,
single and double strikethroughs, text highlights and legacy TrueType pair
kerning. Justified paragraphs (`algn="just"`) expand word spaces on wrapped
lines, or eligible character boundaries on unspaced CJK lines. Final lines
and lines ending in an explicit break keep their natural spacing. On justified
lines, highlights, underlines and strikethroughs follow the adjusted text up to
the last visible character. Highlights are drawn behind the text.
Intrinsic glyph advances follow PowerPoint's eighth-point measurement grid;
character spacing retains hundredth-point precision and a zero kerning
threshold disables pair adjustments. Font sizes and shape geometry retain
their original precision. Left and right paragraph margins narrow the line
independently of the text box insets. When Georgia needs a bundled substitute,
the layout uses a [Gelasio](https://github.com/SorkinType/Gelasio) Latin
subset with Georgia-compatible advances and Liberation Serif kerning pairs.
Caller-supplied fonts and explicit fallbacks retain their own metrics.

Office Math equations (`a14:m`) wrap as single objects alongside ordinary
text. The renderer positions selectable glyphs for scripts, large operators
and their limits, delimiters, fractions and radicals. It draws fraction bars
and radical overlines as paths. Bundled fallback mode includes a small
[STIX Two Math](https://github.com/google/fonts/tree/main/ofl/stixtwomath)
subset for symbols, upright digits and italic Latin and Greek variables,
with separate inline and display integral glyphs. Scripts and gaps use
font-relative estimates. See
[font licenses](../fonts/LICENSES/) and the generators in
[tools/font-metrics](../../tools/font-metrics/).
Unrecognized equation structures raise `Unsupported` in
strict mode. With `skip_unsupported=true`, the preview reports the
approximation and lays out the children it understands.

This package is still under development. Unsupported preset/formula geometry,
unsupported graphic frames (including charts and SmartArt), pattern and picture fills,
gradient text, rectangular and shape-path gradients, offset gradient tiles,
gradients fixed to the slide on rotated shapes, recognized drawing effects,
vertical or right-to-left text, text auto-fit, tab stops,
preset dash patterns, complex text decorations and automatic/picture bullets
currently raise an error naming the feature. Animation and transition playback
are outside the static `PageModel`.

Previews that prefer an incomplete slide to no slide can pass
`skip_unsupported=true`. A feature with a close substitute (including individual
glyphs absent from every configured fallback face) is then drawn approximately,
and a shape or background that cannot be drawn, or whose own source data is
invalid, is left out with everything it would have added.
Chart previews show a labeled placeholder and any short cached title or
series names that fit. SmartArt uses the linked drawing cache where available,
otherwise a labeled placeholder with available node text. Neither path
opens a linked workbook or retrieves external data. Strict rendering still
rejects these frames.
`unsupported` lists each distinct finding as a `PresentationFinding`: its slide
(`None` for master and layout artwork), whether it was approximated or omitted,
and a description that names the part and object. Package, slide XML and missing
font-family failures still raise in both modes. This is not a claim of complete
PowerPoint compatibility.
SVG font embedding covers registered faces with outline programs; applications
using metrics-only or bundled fallback faces must provide their browser fonts.

The `render_fixture` command accepts an external deck and font manifest for
local visual comparison:

```sh
moon run pagelayout/pptx/render_fixture --target native -- \
  /absolute/path/input.pptx /absolute/path/output/slide /absolute/path/fonts.json
```

Each manifest entry has `family`, `path`, `bold` and `italic` fields. An optional
`fallback_for` array lists source families that may use that face as a fallback.
The command writes one SVG per slide and the corresponding model JSON. Private
decks, reference exports and installed font programs belong outside the source
tree. Synthetic font programs used by the tests contain only test glyphs.

The MTX decoder is adapted from `mtx-decompressor` under MPL-2.0. Its source,
license and attribution are in `mtx/`. Other files retain the module license.
