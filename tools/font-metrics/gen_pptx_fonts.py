#!/usr/bin/env python3
"""Build the offline PPTX fallback fonts with fonttools 4.69.1.

python tools/font-metrics/gen_pptx_fonts.py <source-dir>
Use the LiberationSerif-*.ttf files from Liberation Fonts 2.1.5 and
Gelasio[wght].ttf, Gelasio-Italic[wght].ttf, STIXTwoMath-Regular.ttf and
NotoSansGothic-Regular.ttf from Google Fonts.
https://github.com/liberationfonts/liberation-fonts/releases/tag/2.1.5
https://github.com/google/fonts/tree/main/ofl/gelasio
https://github.com/google/fonts/tree/main/ofl/stixtwomath
https://github.com/google/fonts/tree/main/ofl/notosansgothic
All sources are SIL OFL 1.1. See pagelayout/fonts/LICENSES/.
"""

import hashlib
import io
import sys
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont, newTable
from fontTools.ttLib.tables._k_e_r_n import KernTable_format_0
from fontTools.varLib.instancer import instantiateVariableFont

from gen_font_outlines import emit_face

SOURCES = {
    "NotoSansGothic-Regular": "5a1b3946cc98fd9ccd8d3b32777cdaa82ae7f0278469d18272e1d9fcf2f6ff87",
    "STIXTwoMath-Regular": "562551b15b836e6e01d1b7350909baf3c8c8d83260c1190fbf4544333e6936de",
    "Gelasio[wght]": "4daecea457258c9ebeb8bc99ed3fd24353618bfad3ea4b93fa0b5d0468fc04e4",
    "Gelasio-Italic[wght]": "52559e845a4d33514e5f93bb9ae7dbeae1894a53f2c565a15f18af40cd337c09",
    "LiberationSerif-Regular": "058ea80864aef09a23f45cbec2bb5400bc3dfbdea01c3f10538a21fcb497fb74",
    "LiberationSerif-Bold": "d754ba427cfe0bca54ae052384baa8f842da5bd6550ad4da024ac441e7a7d5ce",
    "LiberationSerif-Italic": "0e3dea9f8d613e006ccfa62201f33e265d19167bd0907725c3e145368b04fc2e",
    "LiberationSerif-BoldItalic": "f17db8af71e24d2066b587546021d4f0b296be389512b658dec3c09affeb11a7",
}


def source(directory: Path, name: str) -> TTFont:
    data = (directory / (name + ".ttf")).read_bytes()
    if hashlib.sha256(data).hexdigest() != SOURCES[name]:
        raise SystemExit(f"Unexpected source version for {name}")
    return TTFont(io.BytesIO(data), recalcTimestamp=False)


def trim(font: TTFont, points: list[int]) -> None:
    for tag in ("MATH", "GPOS", "GSUB", "GDEF", "DSIG", "STAT", "gasp", "prep", "fpgm"):
        if tag in font:
            del font[tag]
    options = subset.Options()
    options.hinting = False
    options.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14]
    sub = subset.Subsetter(options=options)
    sub.populate(unicodes=points)
    sub.subset(font)


def gothic_face(directory: Path) -> None:
    font = source(directory, "NotoSansGothic-Regular")
    trim(font, [0x20, *range(0x10330, 0x10350)])
    emit(font, "gothic", "Pagelayout Gothic", "Regular")


def math_face(directory: Path, *, display: bool) -> None:
    font = source(directory, "STIXTwoMath-Regular")
    family = "Pagelayout Math"
    ident = "math"
    points = [
        *range(0x20, 0x7F), 0xB1, 0xD7, 0xF7, *range(0x370, 0x400),
        *range(0x2000, 0x200B), *range(0x2100, 0x2300),
        *range(0x25A0, 0x2600), *range(0x27C0, 0x2800), *range(0x2A00, 0x2B00),
    ]
    if display:
        # PDF and SVG address glyphs by character, not OpenType variant.
        # Map the display integrals to their original characters in a small
        # separate face. Enlarging the inline glyph also fattens the stroke.
        family += " Display"
        ident += "_display"
        variants = font["MATH"].table.MathVariants
        points = [0x20, *range(0x222B, 0x2231)]
        for cp in points[1:]:
            glyph = font.getBestCmap()[cp]
            index = variants.VertGlyphCoverage.glyphs.index(glyph)
            sizes = variants.VertGlyphConstruction[index].MathGlyphVariantRecord
            name = sizes[-1].VariantGlyph
            for table in font["cmap"].tables:
                if table.isUnicode() and cp in table.cmap:
                    table.cmap[cp] = name
        # The display integrals share one vertical extent and math axis.
        glyph = font["glyf"][font.getBestCmap()[0x222B]]
        font["hhea"].ascent = font["OS/2"].sTypoAscender = glyph.yMax
        font["hhea"].descent = font["OS/2"].sTypoDescender = glyph.yMin
    trim(font, points)
    emit(font, ident, family, "Regular")


def math_variables(directory: Path) -> None:
    """Expose mathematical italics without changing selectable text."""
    font = source(directory, "STIXTwoMath-Regular")
    cmap = font.getBestCmap()
    # These alphabets follow the order of their plain Unicode characters.
    # U+1D455 is reserved: the mathematical italic h is U+210E.
    letters = {}
    for start, end, target in [
        (0x41, 0x5A, 0x1D434), (0x61, 0x7A, 0x1D44E),
        (0x391, 0x3A9, 0x1D6E2), (0x3B1, 0x3C9, 0x1D6FC),
    ]:
        for cp in range(start, end + 1):
            if cp in cmap:
                letters[cp] = cmap[0x210E if cp == 0x68 else target + cp - start]
    for table in font["cmap"].tables:
        if table.isUnicode():
            table.cmap.update(letters)
    trim(font, list(letters))
    font["head"].macStyle |= 2
    font["OS/2"].fsSelection = (font["OS/2"].fsSelection & ~64) | 1
    emit(font, "math_italic", "Pagelayout Math", "Italic")


def serif_face(directory: Path, style: str) -> None:
    """Pair Georgia-compatible Gelasio Latin glyphs with legacy serif kerning."""
    italic = "Italic" in style
    font = source(directory, "Gelasio-Italic[wght]" if italic else "Gelasio[wght]")
    instantiateVariableFont(font, {"wght": 700 if "Bold" in style else 400}, inplace=True)
    trim(font, [*range(0x20, 0x180), *range(0x2000, 0x2070), 0x20AC])

    # The layout engine reads legacy kern pairs. Gelasio only provides
    # GPOS. Retain the previous serif substitute's pairs for shared letters,
    # remapping by Unicode as subsetting changes glyph IDs.
    serif = source(directory, "LiberationSerif-" + style)
    assert font["head"].unitsPerEm == serif["head"].unitsPerEm
    original = serif.getBestCmap()
    names = {original[cp]: glyph for cp, glyph in font.getBestCmap().items() if cp in original}
    table = KernTable_format_0()
    table.version = 0
    table.coverage = 1
    table.kernTable = {
        (names[left], names[right]): value
        for (left, right), value in serif["kern"].kernTables[0].kernTable.items()
        if left in names and right in names
    }
    font["kern"] = newTable("kern")
    font["kern"].version = 0
    font["kern"].kernTables = [table]
    ident = "serif_" + style.replace("BoldItalic", "Bold_Italic").lower()
    emit(font, ident, "Pagelayout Serif", style)


def emit(font: TTFont, ident: str, family: str, style: str) -> None:
    ps_name = family.replace(" ", "") + "-" + style
    names = {1: family, 2: style, 3: ps_name, 4: family + " " + style, 6: ps_name}
    for rec in font["name"].names:
        if rec.nameID in names:
            rec.string = names[rec.nameID].encode(rec.getEncoding())
        elif rec.nameID == 0 and ident.startswith("serif_"):
            text = rec.toUnicode() + "\nKerning data copyright 2010 Google Corporation, 2012 Red Hat, Inc."
            rec.string = text.encode(rec.getEncoding())
    out = io.BytesIO()
    font.save(out)
    package = Path(__file__).resolve().parents[2] / "pagelayout" / "pptx"
    emit_face(package, ident, out.getvalue(), generator=Path(__file__).name)


if __name__ == "__main__":
    root = Path(sys.argv[1])
    gothic_face(root)
    math_face(root, display=False)
    math_face(root, display=True)
    math_variables(root)
    for name in ("Regular", "Bold", "Italic", "BoldItalic"):
        serif_face(root, name)
