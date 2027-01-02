#!/usr/bin/env python3
"""Regenerate pagelayout/fonts' embedded font-metrics data.

The layout engine needs deterministic font metrics (advance widths, cmap,
class kerning, vertical metrics) — not glyph outlines. This script strips each source font
down to its metric tables (head, hhea, maxp, hmtx, cmap, OS/2, post as
format 3), zlib-compresses the result, and emits MoonBit source files with
the compressed bytes as chunked `Bytes` literals, plus a manifest.

Outline data returns in a later milestone when the PDF backend embeds
fonts; the runtime API is designed so that swap changes no callers.

Sources (all SIL OFL 1.1; see pagelayout/fonts/LICENSES/):
  - Carlito (metric-compatible with Calibri)
      https://github.com/google/fonts/tree/main/ofl/carlito
  - Liberation Sans/Serif/Mono 2.1.5 (Arial/Times New Roman/Courier New)
      https://github.com/liberationfonts/liberation-fonts (release 2.1.5)
  - Noto Sans SC (CJK; variable font, instanced at wght=400)
      https://github.com/google/fonts/tree/main/ofl/notosanssc

Usage:
  python3 -m venv venv && venv/bin/pip install fonttools
  venv/bin/python tools/font-metrics/gen_font_metrics.py <font-dir> <out-dir>

<font-dir> must contain the source TTFs named as in FACES below.
"""

import io
import struct
import sys
import zlib
from pathlib import Path

from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

KEEP_TABLES = {"head", "hhea", "maxp", "hmtx", "cmap", "OS/2", "post"}
# 8KB of compressed payload per generated function: the escaped literal
# (4 chars/byte) must stay under the js backend's 65535-char text-segment
# limit (warning 0033).
CHUNK = 8 * 1024

# (moonbit identifier, source file, family exposed to the resolver, bold,
#  italic, variable-font axes to instance at)
FACES = [
    ("carlito_regular", "Carlito-Regular.ttf", "Carlito", False, False, None),
    ("carlito_bold", "Carlito-Bold.ttf", "Carlito", True, False, None),
    ("carlito_italic", "Carlito-Italic.ttf", "Carlito", False, True, None),
    ("carlito_bold_italic", "Carlito-BoldItalic.ttf", "Carlito", True, True, None),
    ("liberation_sans_regular", "LiberationSans-Regular.ttf", "Liberation Sans", False, False, None),
    ("liberation_sans_bold", "LiberationSans-Bold.ttf", "Liberation Sans", True, False, None),
    ("liberation_sans_italic", "LiberationSans-Italic.ttf", "Liberation Sans", False, True, None),
    ("liberation_sans_bold_italic", "LiberationSans-BoldItalic.ttf", "Liberation Sans", True, True, None),
    ("liberation_serif_regular", "LiberationSerif-Regular.ttf", "Liberation Serif", False, False, None),
    ("liberation_serif_bold", "LiberationSerif-Bold.ttf", "Liberation Serif", True, False, None),
    ("liberation_serif_italic", "LiberationSerif-Italic.ttf", "Liberation Serif", False, True, None),
    ("liberation_serif_bold_italic", "LiberationSerif-BoldItalic.ttf", "Liberation Serif", True, True, None),
    ("liberation_mono_regular", "LiberationMono-Regular.ttf", "Liberation Mono", False, False, None),
    ("liberation_mono_bold", "LiberationMono-Bold.ttf", "Liberation Mono", True, False, None),
    ("liberation_mono_italic", "LiberationMono-Italic.ttf", "Liberation Mono", False, True, None),
    ("liberation_mono_bold_italic", "LiberationMono-BoldItalic.ttf", "Liberation Mono", True, True, None),
    ("noto_sans_sc_regular", "NotoSansSC-VF.ttf", "Noto Sans SC", False, False, {"wght": 400}),
]


def carlito_pairs(path: Path) -> bytes:
    """Compile the horizontal GPOS kern lookup, keeping its class compression.

    Carlito has a single lookup for all scripts, split across extension
    subtables. A left glyph uses its first covering subtable. Combine the
    right-hand classes across those subtables, then intern identical rows.
    Flattening this to legacy kern pairs costs over 100k entries per style.
    """
    font = TTFont(path)
    gpos = font["GPOS"].table
    features = {
        tuple(f.Feature.LookupListIndex)
        for f in gpos.FeatureList.FeatureRecord if f.FeatureTag == "kern"
    }
    if len(features) != 1 or len(next(iter(features))) != 1:
        raise ValueError(f"unexpected kern feature in {path}")
    lookup = gpos.LookupList.Lookup[next(iter(features))[0]]
    tables = [getattr(s, "ExtSubTable", s) for s in lookup.SubTable]
    coverage = {}
    for index, table in enumerate(tables):
        if (table.Format, table.ValueFormat1, table.ValueFormat2) != (2, 4, 0):
            raise ValueError(f"expected class-based XAdvance pairs in {path}")
        for name in table.Coverage.glyphs:
            coverage.setdefault(name, index)

    glyphs = font.getGlyphOrder()
    columns = {}
    column_ids = []
    for name in glyphs:
        classes = tuple(t.ClassDef2.classDefs.get(name, 0) for t in tables)
        column_ids.append(columns.setdefault(classes, len(columns)))
    rows = {}
    row_ids = []
    for name in glyphs:
        if name in coverage:
            index = coverage[name]
            table = tables[index]
            left = table.ClassDef1.classDefs.get(name, 0)
            records = table.Class1Record[left].Class2Record
            row = tuple(records[c[index]].Value1.XAdvance for c in columns)
        else:
            row = (0,) * len(columns)
        row_ids.append(rows.setdefault(row, len(rows)))

    # Big-endian u16 dimensions, a (row, column) per glyph ID, then the
    # signed 16-bit XAdvance matrix. Only loaded for the paired built-in sfnt.
    data = bytearray(struct.pack(">HHH", len(glyphs), len(rows), len(columns)))
    for r, c in zip(row_ids, column_ids):
        data.extend(struct.pack(">HH", r, c))
    for row in rows:
        data.extend(struct.pack(f">{len(row)}h", *row))
    return bytes(data)


def strip_to_metrics(path: Path, axes: dict | None) -> bytes:
    font = TTFont(str(path), lazy=False)
    if axes:
        # A variable font's default master is whatever fvar names, which
        # for Noto Sans SC is wght=100 (Thin) — not the weight body text
        # is set in. Instancing pins the advances to the weight the PDF
        # backend embeds outlines for; letting the two disagree would
        # measure one width and draw another.
        font = instancer.instantiateVariableFont(
            font, axes, inplace=True, updateFontNames=False
        )
    # fontTools stamps head.modified with the wall clock on save, and
    # head.checkSumAdjustment follows it. Left alone, regenerating this
    # bundle from unchanged sources produces different bytes every run.
    font.recalcTimestamp = False
    # post format 3 drops glyph names — smallest valid post table.
    post = font["post"]
    post.formatType = 3.0
    post.glyphOrder = None
    for tag in [t for t in font.keys() if t != "GlyphOrder" and t not in KEEP_TABLES]:
        del font[tag]
    buf = io.BytesIO()
    font.save(buf)
    return buf.getvalue()


def mbt_bytes_literal(data: bytes) -> str:
    return "".join(f"\\x{b:02x}" for b in data)


def chunk_source(ident: str, compressed: bytes) -> list[str]:
    chunks = [compressed[i : i + CHUNK] for i in range(0, len(compressed), CHUNK)]
    lines = []
    for i, chunk in enumerate(chunks):
        lines.append("///|")
        lines.append(f"fn {ident}_chunk_{i}() -> Bytes {{")
        lines.append(f'  b"{mbt_bytes_literal(chunk)}"')
        lines.append("}")
        lines.append("")
    lines.append("///|")
    lines.append(f"fn {ident}_compressed() -> Array[Bytes] {{")
    lines.append(
        "  [" + ", ".join(f"{ident}_chunk_{i}()" for i in range(len(chunks))) + "]"
    )
    lines.append("}")
    lines.append("")
    return lines


def emit_face(out_dir: Path, ident: str, stripped: bytes, pairs: bytes = b"") -> tuple[int, int]:
    compressed = zlib.compress(stripped, 9)
    lines = [
        "///|",
        "// GENERATED by tools/font-metrics/gen_font_metrics.py — DO NOT EDIT.",
        "// zlib-compressed metrics-only sfnt (head/hhea/maxp/hmtx/cmap/OS\\/2/post).",
        "",
    ]
    lines.extend(chunk_source(ident, compressed))
    adjustments = zlib.compress(pairs, 9) if pairs else b""
    if adjustments:
        lines.append("// GPOS horizontal kerning classes and XAdvance values, zlib-compressed.")
        lines.append("")
        lines.extend(chunk_source(ident + "_pairs", adjustments))
    (out_dir / f"data_{ident}.mbt").write_text("\n".join(lines))
    return len(stripped) + len(pairs), len(compressed) + len(adjustments)


def main() -> None:
    font_dir = Path(sys.argv[1])
    out_dir = Path(sys.argv[2])
    out_dir.mkdir(parents=True, exist_ok=True)

    registry_lines = [
        "///|",
        "// GENERATED by tools/font-metrics/gen_font_metrics.py — DO NOT EDIT.",
        "// Registry of every bundled face: (family, bold, italic, compressed sfnt).",
        "",
        "///|",
        "fn bundled_faces() -> Array[(String, Bool, Bool, Array[Bytes])] {",
        "  [",
    ]
    for ident, src, family, bold, italic, axes in FACES:
        raw, comp = emit_face(
            out_dir, ident, strip_to_metrics(font_dir / src, axes),
            carlito_pairs(font_dir / src) if family == "Carlito" else b"",
        )
        print(f"{ident:32} stripped {raw:8} B  compressed {comp:8} B")
        registry_lines.append(
            f'    ("{family}", {str(bold).lower()}, {str(italic).lower()}, {ident}_compressed()),'
        )
    registry_lines += ["  ]", "}", ""]
    (out_dir / "data_registry.mbt").write_text("\n".join(registry_lines))


if __name__ == "__main__":
    main()
