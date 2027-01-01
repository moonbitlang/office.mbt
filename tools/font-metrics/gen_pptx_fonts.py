#!/usr/bin/env python3
"""Build the offline PPTX fallback fonts with fonttools 4.69.1.

python tools/font-metrics/gen_pptx_fonts.py <source-dir>
Use Gelasio[wght].ttf, Gelasio-Italic[wght].ttf, STIXTwoMath-Regular.ttf and
NotoSansGothic-Regular.ttf from Google Fonts.
https://github.com/google/fonts/tree/main/ofl/gelasio
https://github.com/google/fonts/tree/main/ofl/stixtwomath
https://github.com/google/fonts/tree/main/ofl/notosansgothic
All sources are SIL OFL 1.1. See pagelayout/fonts/LICENSES/.
"""

import hashlib
import io
import math
import sys
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

from gen_font_outlines import emit_face

SOURCES = {
    "NotoSansGothic-Regular": "5a1b3946cc98fd9ccd8d3b32777cdaa82ae7f0278469d18272e1d9fcf2f6ff87",
    "STIXTwoMath-Regular": "562551b15b836e6e01d1b7350909baf3c8c8d83260c1190fbf4544333e6936de",
    "Gelasio[wght]": "4daecea457258c9ebeb8bc99ed3fd24353618bfad3ea4b93fa0b5d0468fc04e4",
    "Gelasio-Italic[wght]": "52559e845a4d33514e5f93bb9ae7dbeae1894a53f2c565a15f18af40cd337c09",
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


def inset_strokes(glyph, xcut: int, ycut: int) -> None:
    """Offset the simple contours of the pinned TrueType outlines."""
    # Offsets are in thousandths of the em. TrueType control polygons
    # wind clockwise outside, counterclockwise in holes.
    # Inset toward the filled side and limit miters at acute corners.
    def normal(p, q):
        dx, dy = q[0] - p[0], q[1] - p[1]
        length = math.hypot(dx, dy)
        return dy / length, -dx / length

    start = 0
    coords = glyph.coordinates
    for end in glyph.endPtsOfContours:
        points = coords[start:end + 1]
        # The italic shoulder can have coincident control points. Give
        # them the same offset using the adjacent nonzero tangents.
        def neighbour(i, direction):
            for step in range(1, len(points)):
                q = points[(i + direction * step) % len(points)]
                if q != points[i]:
                    return q
            raise ValueError("collapsed glyph contour")

        for i, p in enumerate(points):
            ax, ay = normal(neighbour(i, -1), p)
            bx, by = normal(p, neighbour(i, 1))
            scale = 1 / max(0.6, 1 + ax * bx + ay * by)
            coords[start + i] = (p[0] + xcut * (ax + bx) * scale,
                                 p[1] + ycut * (ay + by) * scale)
        start = end + 1


def lighten_gothic(glyph, narrow_join: bool) -> None:
    """Restore the stroke contrast lost when fitting the Gothic capitals."""
    xcut, ycut = (4, 5) if narrow_join else (9, 16)
    inset_strokes(glyph, xcut, ycut)
    coords = glyph.coordinates
    coords.translate((0, -ycut))
    coords.scale((1, 700 / (700 - 2 * ycut)))


def gothic_face(directory: Path) -> None:
    font = source(directory, "NotoSansGothic-Regular")
    # Gothic is usually a script fallback on a Latin run. Match the
    # historic face's advance classes on Office's 10 pt, 1/8 pt grid.
    # One cell is 1/80 em. Keep the outlines and ascenders from Noto.
    assert font["head"].unitsPerEm == 1000
    cmap = font.getBestCmap()
    classes = {
        20: "𐌹", 41: "𐍃", 44: "𐍆", 46: "𐌱𐌲", 47: "𐍄𐍊", 48: "𐌺𐍂",
        50: "𐌰𐌶𐌻", 53: "𐍅", 54: "𐌳𐍇", 55: "𐌴𐌵𐌷𐌾𐌿𐍀𐍁",
        56: "𐌼𐌽", 62: "𐍈𐍉", 64: "𐌸",
    }
    assert sorted(map(ord, "".join(classes.values()))) == list(range(0x10330, 0x1034B))
    for cells, letters in classes.items():
        advance = round(cells * 1000 / 80)
        for ch in letters:
            name = cmap[ord(ch)]
            glyph = font["glyf"][name]
            assert not glyph.isComposite()
            # Retain the diagonal overhangs and keep thin stems from being
            # stretched disproportionately in their new cells.
            width = glyph.xMax - glyph.xMin
            bearing = 25 if ch in "𐌰𐌳𐌶𐌺𐌻𐍂𐍅" else 40
            sx = min(1.2, (advance - 2 * bearing) / width)
            x = (advance - width * sx) / 2
            if ch in "𐌰𐌳𐌺𐌻𐍂":
                x += 16
            sy = 1 if glyph.yMax > 800 else 700 / 646
            glyph.coordinates.translate((-glyph.xMin, 0))
            glyph.coordinates.scale((sx, sy))
            glyph.coordinates.translate((x, 0))
            # The gap at the diagonal join of these three letters only
            # allows a small inset without crossing the opposite contour.
            lighten_gothic(glyph, narrow_join=ch in "𐌰𐌺𐍂")
            glyph.coordinates.toInt()
            glyph.recalcBounds(font["glyf"])
            font["hmtx"][name] = (advance, glyph.xMin)
    font["OS/2"].sCapHeight = 700
    trim(font, [0x20, *range(0x10330, 0x10350)])
    emit(font, "gothic", "Pagelayout Gothic", "Regular")


def marker_face(directory: Path) -> None:
    """Fit STIX directional triangles to a common text cell.

    Text markers sit at the middle of the capital height. Leave STIX's
    larger, axis-centred operators alone when typesetting equations.
    """
    font = source(directory, "STIXTwoMath-Regular")
    em = font["head"].unitsPerEm
    width = round(0.86 * em)
    cmap = font.getBestCmap()
    points = [*range(0x25B6, 0x25BA), *range(0x25C0, 0x25C4)]
    for cp in points:
        name = cmap[cp]
        glyph = font["glyf"][name]
        small = cp in (0x25B8, 0x25B9, 0x25C2, 0x25C3)
        w, h = (0.32, 0.36) if small else (0.70, 0.78)
        glyph.coordinates.translate((-glyph.xMin, -glyph.yMin))
        glyph.coordinates.scale((em * w / (glyph.xMax - glyph.xMin),
                                 em * h / (glyph.yMax - glyph.yMin)))
        glyph.coordinates.translate(((width - w * em) / 2, (0.35 - h / 2) * em))
        glyph.coordinates.toInt()
        glyph.recalcBounds(font["glyf"])
        font["hmtx"][name] = (width, glyph.xMin)
    trim(font, points)
    emit(font, "markers", "Pagelayout Markers", "Regular")


def fit_ink(font: TTFont, chars: str, *, sx=1.0, sy=1.0, dx=0, axis=None) -> None:
    """Fit the pinned STIX outlines inside the equation's existing cells.

    Work in thousandths of an em, about the optical centre horizontally
    and the baseline vertically. The left bearing may already include the
    offset for a tabular digit. Keep that offset and the original advance.
    """
    assert font["head"].unitsPerEm == 1000
    for ch in chars:
        name = font.getBestCmap()[ord(ch)]
        shape = font["glyf"][name]
        assert not shape.isComposite()
        advance, bearing = font["hmtx"][name]
        left = bearing + (shape.xMax - shape.xMin) * (1 - sx) / 2 + dx
        dy = 0 if axis is None else axis - (shape.yMin + shape.yMax) * sy / 2
        shape.coordinates.scale((sx, sy))
        shape.coordinates.translate((left - shape.xMin * sx, dy))
        shape.coordinates.toInt()
        shape.recalcBounds(font["glyf"])
        font["hmtx"][name] = (advance, shape.xMin)


def balance_math_ink(font: TTFont, ch: str, weight: int, slant=0.0, dx=0) -> None:
    """Restore stroke weight in a fitted cell without changing its advance."""
    name = font.getBestCmap()[ord(ch)]
    glyf = font["glyf"]
    shape = glyf[name]
    assert not shape.isComposite()
    x, y = shape.xMin, shape.yMin
    w, h = shape.xMax - x, shape.yMax - y
    inset_strokes(shape, -weight, -weight)
    shape.recalcBounds(glyf)
    coords = shape.coordinates
    coords.translate((-shape.xMin, -shape.yMin))
    coords.scale((w / (shape.xMax - shape.xMin), h / (shape.yMax - shape.yMin)))
    # Tilt around the middle of the lowercase body to keep its bearings.
    coords.transform(((1, 0), (slant, 1)))
    coords.translate((x + dx - slant * h / 2, y))
    coords.toInt()
    shape.recalcBounds(glyf)
    font["hmtx"][name] = (font["hmtx"][name][0], shape.xMin)


def math_symbols(font: TTFont) -> None:
    # The Office math axis is 0.286 em above the baseline. Most STIX
    # operators use 0.258 em, but infinity sits appreciably lower.
    fit_ink(font, "×÷±≤≥≠≈<>∈∉↔⇒⇐⇔↦", axis=286)
    fit_ink(font, "+−", sx=0.95, dx=5, axis=286)
    fit_ink(font, "=", sx=1.012, dx=12, axis=286)
    fit_ink(font, "∞", sx=0.94, sy=0.93, dx=-18, axis=284)
    # Use the same 15 mu arrow and 0.55 em digit cells as math_text_advances.
    fit_ink(font, "←→", sx=0.90, dx=-57, axis=286)
    fit_ink(font, "0123456789", sy=1.05, dx=28)
    fit_ink(font, ",", dx=-34)
    fit_ink(font, "d", sx=0.98, sy=0.99, dx=11)
    fit_ink(font, "ℝ", sx=1.07, dx=10)
    # Leave space outside the opening hook. These double as the scalable
    # delimiters when no font with MATH constructions is available.
    fit_ink(font, "(", sx=0.945, sy=1.045, dx=17, axis=302)
    fit_ink(font, ")", sx=0.945, sy=1.045, dx=-14, axis=302)
    # Keep the cross visible after reducing it to script size.
    balance_math_ink(font, "+", 2)
    balance_math_ink(font, "=", -2)


def math_italics(font: TTFont, *, script: bool) -> None:
    # Narrow variables receive extra side bearings during layout. Centre
    # the round letters and the shoulders of r/s/t within that allowance.
    # STIX's script cut already has wider bearings and taller ascenders.
    for ch in "abcdefghijklmnopqrstuvwxyzαβγδεζηθικλμνξοπρςστυφχψω":
        sx, dx = 1.0, 0
        if script:
            sy = 0.96
            if ch in "bdfhkl":
                sy = 0.90
            elif ord(ch) >= 0x370:
                sy = 0.94
            if ch in "cdeε":
                dx = 25
            elif ch in "πχ":
                sx, dx = 0.94, -37
            elif ch == "r":
                sx, dx = 1.17, 8
            elif ch == "t":
                sx = 1.10
            elif ch == "x":
                sx, dx = 0.955, -30
            elif ch == "y":
                sx, sy, dx = 1.025, 0.95, -7
            elif ch in "nsv":
                sx = 1.05
        else:
            sy = 0.95 if ch in "ζθξ" else 0.99
            if ch in "cegoεοφψω":
                sx, dx = 1.055, 30
            elif ch == "y":
                sx, dx = 1.055, 16
            elif ch == "r":
                sx, dx = 1.18, 24
            elif ch in "stv":
                sx, dx = 1.10, 21
            elif ch == "x":
                sx, dx = 0.945, -28
            elif ch in "πχ":
                sx, dx = 0.95, -30
        fit_ink(font, ch, sx=sx, sy=sy, dx=dx)
    # Widening r exaggerates its shoulder and slant. The narrow diagonal
    # joins of x and the Greek strokes need the opposite weight adjustment.
    balance_math_ink(font, "r", -6, slant=-0.1, dx=4)
    balance_math_ink(font, "x", 2, slant=0.05)
    balance_math_ink(font, "π", 2, slant=-0.09)
    balance_math_ink(font, "θ", 4, slant=0.05)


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
            if cp <= 0x222D:
                # Office's tall open integrals have a much shallower slant
                # than STIX's italic display variants. Start with the upright
                # alternates and fit the ink on the math axis, keeping the
                # original display line box for clearance above/below limits.
                name = glyph + ".updsp"
                shape = font["glyf"][name]
                assert not shape.isComposite()
                # Each contour is one integral, ordered right to left.
                # Reduce the stroke weight and keep successive stems
                # roughly 0.397 em apart after narrowing the contours.
                assert shape.numberOfContours == cp - 0x222A
                shape.coordinates.transform(((0.94, 0), (0.04, 0.91)))
                start = 0
                for i, end in enumerate(shape.endPtsOfContours):
                    offset = 56 + 52 * (shape.numberOfContours - 1 - i)
                    for j in range(start, end + 1):
                        x, y = shape.coordinates[j]
                        shape.coordinates[j] = (x + offset, y + 50)
                    start = end + 1
                shape.coordinates.toInt()
                shape.recalcBounds(font["glyf"])
                advance, _ = font["hmtx"][name]
                font["hmtx"][name] = (advance + 176, shape.xMin)
            for table in font["cmap"].tables:
                if table.isUnicode() and cp in table.cmap:
                    table.cmap[cp] = name
        # Keep the outer metrics of a full STIX display operator.
        glyph = font["glyf"]["uni222B.dsp"]
        font["hhea"].ascent = font["OS/2"].sTypoAscender = glyph.yMax
        font["hhea"].descent = font["OS/2"].sTypoDescender = glyph.yMin
    else:
        math_symbols(font)
    trim(font, points)
    emit(font, ident, family, "Regular")


def math_script(font: TTFont, points: list[int], *, italic: bool, depth: int = 1) -> None:
    """Select STIX's script alternates before dropping the GSUB table."""
    gsub = font["GSUB"].table
    feature = next(f.Feature for f in gsub.FeatureList.FeatureRecord if f.FeatureTag == "ssty")
    alternates = {}
    for index in feature.LookupListIndex:
        for table in gsub.LookupList.Lookup[index].SubTable:
            alternates.update(table.alternates)
    cmap = font.getBestCmap()
    remap = {cp: alternates[cmap[cp]][depth - 1] for cp in points if cmap.get(cp) in alternates}
    for table in font["cmap"].tables:
        if table.isUnicode():
            table.cmap.update(remap)
    if depth == 2:
        # STIX's second ssty cut has sturdier strokes and counters.
        # Centre its figures on the wider nested grid (0.595 em).
        # The cap height drops from roughly 0.63 em to 0.605 em.
        for ch in "0123456789":
            name = remap[ord(ch)]
            advance, bearing = font["hmtx"][name]
            font["hmtx"][name] = (595, bearing + (595 - advance) // 2)
            fit_ink(font, ch, sx=1.0 if ch == "1" else 0.91, sy=0.875,
                    dx=-18 if ch == "2" else 0)
        trim(font, list(remap))
        emit(font, "math_nested_digits", "Pagelayout Math Nested Digits", "Regular")
        return
    if not italic:
        # Preserve the tabular figures of the text face. STIX script
        # digits are proportional, so centre them on the widest advance.
        digits = [remap[cp] for cp in range(0x30, 0x3A)]
        width = max(font["hmtx"][name][0] for name in digits)
        for name in digits:
            advance, bearing = font["hmtx"][name]
            font["hmtx"][name] = (width, bearing + (width - advance) // 2)
        # The ssty cut is taller than Office's figures even after the
        # run has been scaled down. Match its cap height at the baseline.
        for ch in "0123456789":
            sx = {"0": 0.93, "1": 1.10, "2": 0.95}.get(ch, 1.0)
            fit_ink(font, ch, sx=sx, sy=0.94, dx=-18 if ch == "2" else 0)
        # Restore the oval's stems after narrowing the tabular zero.
        balance_math_ink(font, "0", 4)
    else:
        math_italics(font, script=True)
        # The script x is narrower than y in the Office grid. Keep its
        # following exponent clear of the right tip of the diagonal.
        for ch, width in (("x", 595), ("y", 630)):
            name = remap[ord(ch)]
            font["hmtx"][name] = (width, font["hmtx"][name][1])
    trim(font, list(remap))
    if italic:
        font["head"].macStyle |= 2
        font["OS/2"].fsSelection = (font["OS/2"].fsSelection & ~64) | 1
    suffix = "_italic" if italic else ""
    emit(font, "math_script" + suffix, "Pagelayout Math Script", "Italic" if italic else "Regular")


def math_variables(directory: Path, *, script: bool = False) -> None:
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
    if script:
        return math_script(font, list(letters), italic=True)
    math_italics(font, script=False)
    # Wide Greek variables keep their own side bearings instead of the
    # minimum used for narrow Latin variables in the equation layout.
    for ch, width in (("θ", 575), ("π", 615)):
        name = letters[ord(ch)]
        font["hmtx"][name] = (width, font["hmtx"][name][1])
    trim(font, list(letters))
    font["head"].macStyle |= 2
    font["OS/2"].fsSelection = (font["OS/2"].fsSelection & ~64) | 1
    emit(font, "math_italic", "Pagelayout Math", "Italic")


def serif_face(directory: Path, style: str) -> None:
    """Keep Gelasio's Georgia-compatible widths across rich text boundaries."""
    italic = "Italic" in style
    font = source(directory, "Gelasio-Italic[wght]" if italic else "Gelasio[wght]")
    instantiateVariableFont(font, {"wght": 700 if "Bold" in style else 400}, inplace=True)
    trim(font, [*range(0x20, 0x180), *range(0x2000, 0x2070), 0x20AC])

    # Georgia on Office for Mac has no legacy 'kern' pairs. Importing
    # pairs from an unrelated serif changes the break even though the
    # individual advances are compatible. Use the static, unkerned widths.
    ident = "serif_" + style.replace("BoldItalic", "Bold_Italic").lower()
    emit(font, ident, "Pagelayout Serif", style)


def emit(font: TTFont, ident: str, family: str, style: str) -> None:
    ps_name = family.replace(" ", "") + "-" + style
    names = {1: family, 2: style, 3: ps_name, 4: family + " " + style, 6: ps_name}
    for rec in font["name"].names:
        if rec.nameID in names:
            rec.string = names[rec.nameID].encode(rec.getEncoding())
    out = io.BytesIO()
    font.save(out)
    package = Path(__file__).resolve().parents[2] / "pagelayout" / "pptx"
    emit_face(package, ident, out.getvalue(), generator=Path(__file__).name)


if __name__ == "__main__":
    root = Path(sys.argv[1])
    gothic_face(root)
    marker_face(root)
    math_face(root, display=False)
    math_face(root, display=True)
    math_variables(root)
    math_variables(root, script=True)
    math_script(
        source(root, "STIXTwoMath-Regular"),
        [*range(0x30, 0x3A), *range(0x41, 0x5B), *range(0x61, 0x7B), *range(0x370, 0x400)],
        italic=False,
    )
    math_script(source(root, "STIXTwoMath-Regular"), list(range(0x30, 0x3A)),
                italic=False, depth=2)
    for name in ("Regular", "Bold", "Italic", "BoldItalic"):
        serif_face(root, name)
