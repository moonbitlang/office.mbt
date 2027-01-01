# PPTX page layout

`layout_presentation` reads the presentation, layouts, masters and themes into a
shared `PageModel`. It preserves slide order and leaves the input archive
unchanged. Pass the returned `fonts` catalog to the SVG and PDF renderers to
draw the faces used for measurement.

For PowerPoint-style PDF output, set `pdf_text_metrics=true`. The CLI sets
this option when exporting a PPTX to PDF. It places horizontal text on a
300 dpi baseline grid and rounds the painted text size to whole points.
Measured advances, line breaks and decorations stay fixed. Fallback equation
glyphs keep the size of their computed boxes. Rotated, flipped and scaled
frames, preview and standalone SVG output keep fractional metrics.

## Font selection

Register local fonts before layout. Embedded EOT (uncompressed, XOR-obfuscated
or MTX-compressed) and raw SFNT faces are added to a separate document catalog.
Caller faces take precedence. For TrueType and OpenType collections, pass a
zero-based `face_index` to `FontRegistry::register` to choose a specific face.
If omitted, the registry selects the closest weight and slant. Specify an index
when a collection contains multiple families.

`font_fallbacks` maps source family names to ordered replacement families.
Register those families or choose bundled ones. Set
`allow_bundled_fallbacks=true` to allow the standard replacements and obtain a
list in `font_substitutions`. Font versions and fallback choices affect glyph
widths and wrapping. When layout uses a built-in replacement, SVG can
prefer an installed Calibri or Calibri Light over Carlito, and known CJK
families over Noto Sans SC. PDF and browsers supporting CSS cap-height
adjustment also match the Calibri capital height when substituting Carlito.
A registered face keeps its own proportions. An explicit fallback chain
takes precedence.

For Klee text, a registered [Klee One](https://github.com/fontworks-fonts/Klee)
face is preferred over Noto Sans SC when standard replacements are enabled.
Register it under its own family name, `Klee One`, or supply it in the CLI
font manifest. SVG can also use an installed Klee One when Klee is absent.
The renderer does not download fonts.

For the built-in Georgia substitution, SVG also tries the installed
Georgia face of the right weight and slant before the embedded Gelasio subset.
For missing Gothic letters, SVG tries Segoe UI Historic before the bundled
Noto Sans Gothic subset. The subset uses a matching advance grid and cap
height. The computed glyph positions and line breaks stay fixed.

For a registered `Cambria Math` TrueType face supporting subsetting, the
renderer reads OpenType MATH for display integrals, variable-height fences,
italic corrections and script placement. It uses GSUB script alternates
when available. Derived fonts retain the original text for copying and
searching. Missing alternates and oversized fences use the base glyph
or a scaled glyph. Multi-part fence assembly is not implemented.

With the bundled math fonts, superscripts and subscripts share STIX's
first script alternate. Nested digits use the second alternate, with a
separate tabular width and cap height. Both paths preserve the original
characters and apply italic spacing independently of OMML run boundaries.
For an unavailable Cambria Math face, the renderer uses compatible advances
for lowercase Latin and Greek identifiers, including their script cuts.
It measures italic correction, superscript kerning and integral limit
spacing separately from the ordinary character grid. The substitute
outlines retain the design of STIX Two Math.

SVG embeds registered faces with outline programs. In a single HTML document,
use `render_inline_pages` to share font definitions across slides. Large
faces can be compressed losslessly as WOFF in the HTML output. Use
`render_page` for a standalone SVG. Applications using
metrics-only or bundled fallback faces must provide the browser fonts.
PDF subsets TrueType and OpenType CFF outlines and preserves Unicode mappings.
The offline CLI collects glyphs used by ordinary, outlined, glowing and clipped
text, including shared CJK outlines across styles.

The bundled supplements include
[Gelasio](https://github.com/SorkinType/Gelasio) with Georgia-compatible
advances,
[STIX Two Math](https://github.com/google/fonts/tree/main/ofl/stixtwomath)
for mathematical symbols, display integrals, script alternates, italic variables and geometric
markers, and [Noto Sans Gothic](https://github.com/google/fonts/tree/main/ofl/notosansgothic)
for Gothic letters. See the [licenses](../fonts/LICENSES/) and
[generator](../../tools/font-metrics/gen_pptx_fonts.py).

## Shapes and pictures

The renderer handles rectangular, rounded-rectangle, elliptical, triangular,
diamond, right-arrow and literal custom shapes. Straight, bent and curved
connectors can carry arrowheads on either end. Rotation, flips, nested group
transforms and rectangular, rounded or elliptical picture crops are supported.
Placeholders can inherit geometry, text styles and insets. Local properties
override theme fills, lines and font references. PDF embeds uncompressed
24-bit and 32-bit RGB bitmaps (including media posters) alongside PNG and
JPEG images. Other BMP encodings are reported by `unembeddable_images`.

Shapes, strokes and backgrounds support linear gradients and circular
gradients with a point focus. SVG and PDF retain each stop's colour and
opacity. Custom paths on the same shape share a gradient coordinate system.
Common horizontal, vertical, diagonal and crossed hatches render as clipped
vector strokes. Light diagonal fills use a shared square grid. SVG repeats
crisp cells, and PDF uses an interpolated tile for opaque, page-aligned
patterns. Translucent or transformed patterns retain the PDF vector strokes.

An internal `asvg:svgBlip` can supply a static vector picture. The reader
fits the viewBox to the intrinsic viewport before applying the picture's
stretch and crop. It translates simple rectangles, circles, ellipses, lines
and text into drawing operations. The input SVG is never inserted in the
output. External references, scripts, CSS, groups and unsupported geometry
cause the entire picture to fall back to its raster in preview, with a
finding. Strict mode rejects such a substitution.

## Text and equations

Text layout handles character bullets, decimal, alphabetic and Roman list
numbering, capitalization, baseline shifts, paragraph spacing and explicit
breaks. It applies the stored `normAutofit` font scale and line-spacing
reduction. `spAutoFit` retains the authored type size and allows text to
extend beyond the stored frame. An exact line height positions each baseline.
A percentage uses the metrics of the runs on that line. With
`compatLnSpc` enabled, the requested font size sets the nominal line
height across script substitutions and empty lines. Left and right
paragraph margins narrow the available width independently of body insets.

Justified paragraphs (`algn="just"`) expand interword spaces or eligible CJK
boundaries on wrapped lines. Uniformly condensed CJK text keeps its character
grid across punctuation. When substituting for Klee, SVG and PDF fit
full-width ideographs to the requested x-height about the centre of each
cell. Supplying the original face bypasses this adjustment. Final lines
and explicit breaks keep their natural spacing. Intrinsic glyph advances
use an eighth-point grid. Tracking retains
hundredth-point precision. Positive kerning thresholds enable legacy TrueType
pair adjustment from the given size.

Highlights precede the glyphs. Underlines, single and double strikes and
highlights follow the adjusted advances. For nominal Office faces, line
ends and rule weights snap to a point grid relative to the line origin.
Explicit sub-point widths remain fractional. Hyperlinks receive their theme colour
and underline unless overridden. Run outlines, gradient and hatch fills and
text glow use the same positioned glyphs as ordinary text. The page model
uses `ClipText` for a glyph mask and `GlowingText` for a soft halo. SVG uses
a filter. PDF approximates the falloff with translucent vector strokes.

`slidenum` uses the presentation order and `firstSlideNum`. The date-only
`datetime1` field uses one local date per layout, falling back to UTC if the
local zone is unavailable. Formatting covers common locales. Other fields
keep their cached text.

Office Math equations (`a14:m`) wrap as one object alongside ordinary text.
The renderer positions selectable glyphs for scripts, large operators,
limits, delimiters, fractions and radicals, and draws fraction bars and
radical overlines as paths. Scripts and gaps use font-relative estimates.
The bundled math faces place operators on a common axis and use separate
outlines for display integrals and scripts. Adjacent italic variables retain
their spacing across run boundaries. Fitting scales the base size
independently from nested script sizes. In preview,
unrecognized structures report an approximation and retain supported children.

## Tables, charts and diagrams

Table column widths follow the frame. Explicit row heights are preserved.
Rows with no height share the remaining space. Cell text is clipped to the
merged cell. The renderer handles cell margins, fills, shared borders, bands,
header and corner styles, and direct overrides. Shared border segments
resolve individually across a merged cell. Embedded styles take precedence
over the built-in grid and Medium Style 2 accent styles. A plain table can
use the unbanded grid without inheriting a creation preset.

Classic charts use literal values or complete, indexed caches from the
package. No linked workbooks or external data are opened. Supported plots
include clustered columns, box-shaped 3D columns, standard lines and areas,
pie, doughnut, pie-of-pie, radar, scatter, bubble, high-low-close stock and
compatible combinations with up to two value axes. The layout uses axis
IDs, ranges, tick intervals, source order and theme colours. Clustered 3D
columns project the series tick onto the rear corner. Front and rear
edges have different weights and ticks keep their own stroke width. Radar
spokes leave room for the measured category names. High-low lines span
the visible series and honour the line style supplied in the chart.
Label placement, automatic scales and camera projection are estimates. Stacked plots, sparse
caches, logarithmic scales, error bars, trend lines and ChartEx fall back as a
unit. A placeholder never retains part of a rejected plot.

For a single-root `orgChart1` hierarchy, node order comes from parent links
and sibling order. Other diagrams can use a linked drawing cache. Strict mode
requires a cache containing all node labels, including repeated labels.
Preview reports when it uses the cached drawing.

## Strict rendering and preview

Unsupported content raises `Unsupported` in strict mode. Examples include
unimplemented preset or formula geometry, picture fills, rectangular or
shape-path gradients, offset gradient tiles, slide-fixed gradients on
rotated shapes, unsupported effects, vertical or right-to-left text, tab
stops, complex underlines and picture bullets. Animation and transition
playback are outside the static page model.

Pass `skip_unsupported=true` to request a best-effort preview. It uses a
close substitute where possible, including labeled placeholders with cached
text for unsupported charts and diagrams. A malformed or unsupported drawing
that cannot be displayed is omitted along with its operations, fonts and
partial findings. `unsupported` lists each distinct `PresentationFinding`,
including its slide (`None` for layout or master artwork), outcome and detail.
`chart_placeholders` and `images_omitted` record the corresponding counts.
`charts_rendered` counts completed chart frames, including one per combination
chart irrespective of the number of plots.
Package, slide XML and missing font-family failures still raise in both modes.

## Local comparison

The fixture renderer accepts a presentation and a JSON font manifest.

```sh
moon run pagelayout/pptx/render_fixture --target native -- \
  /absolute/path/input.pptx /absolute/path/output/slide /absolute/path/fonts.json
```

The same array works with the CLI's `--font-manifest` option.

```json
[
  {
    "family": "Example",
    "path": "/absolute/path/Example.ttc",
    "face_index": 1,
    "bold": false,
    "italic": false,
    "fallback_for": ["Example Alternate"]
  }
]
```

`face_index` and `fallback_for` are optional. The fixture command writes one
SVG per slide and the corresponding model JSON. Keep private decks, reference
exports and installed font programs outside the source tree. Test fonts are
synthetic.

The MTX decoder is adapted from `mtx-decompressor` under MPL-2.0. Its source,
license and attribution are in `mtx/`. Other files retain the module license.
