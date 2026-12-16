#!/usr/bin/env python3
"""Exercise the real Office PDF CLI on native or Wasm using the same checks.

Usage: python3 office-cli/tests/pdf_cli.py /absolute/path/to/office.exe
       python3 office-cli/tests/pdf_cli.py moonrun -- /absolute/path/to/office.wasm
"""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
LOGO = ROOT / "pdflite/fixtures/camlpdf/logo.pdf"
FIXTURES = Path(__file__).resolve().parent / "fixtures"
LAUNCH = sys.argv[1:]
assert LAUNCH, "provide an Office executable or a moonrun command"
checks = 0


def invoke(*args, success=True, pdf=True):
    global checks
    result = subprocess.run(
        [*LAUNCH, *(["pdf"] if pdf else []), *map(str, args)],
        capture_output=True, text=True, timeout=60,
    )
    checks += 1
    assert (result.returncode == 0) == success, (args, result.returncode, result.stdout, result.stderr)
    if success:
        assert not result.stderr, (args, result.stderr)
    else:
        assert not result.stdout, (args, result.stdout)
    return result


def report(*args, success=True, code=None, mode="--json", pdf=True):
    result = invoke(*args, mode, success=success, pdf=pdf)
    text = result.stdout if success else result.stderr
    value = json.loads(text)
    assert value["schema"] == "office.output/1", value
    assert value["success"] == success, value
    if not success:
        if code:
            assert value["error"]["code"] == code, value
        return value
    if pdf:
        assert value["data"]["schema"] == "office.pdf/1", value
    if mode == "--jsonl":
        assert len(text.splitlines()) == 1
    return value["data"]


with tempfile.TemporaryDirectory(prefix="office-pdf-") as work:
    import os
    os.chdir(work)
    help_text = invoke("--help").stdout
    for operation in ("info", "pages", "fonts", "text", "validate", "rewrite", "decrypt", "extract", "merge", "metadata", "bookmarks", "labels"):
        assert operation in help_text
    assert "--overwrite" in invoke("extract", "--help").stdout
    capabilities = report("help", "pdf", pdf=False)
    variants = {item["name"] for item in capabilities["records"][0]["variants"]}
    assert {"info", "merge", "metadata set", "bookmarks import", "labels remove", "text inspect", "text edit"} <= variants
    assert json.loads(invoke("help", "pdf", "--jsonl", pdf=False).stdout)["name"] == "pdf"
    info = report("info", LOGO)["result"]
    assert (info["version"], info["pages"], info["encrypted"]) == ("1.4", 1, False)
    assert "pages: 1" in invoke("info", LOGO).stdout
    report("info", LOGO, "--detailed")
    report("validate", LOGO)
    assert "valid:" in invoke("validate", LOGO).stdout
    assert len(report("pages", LOGO, mode="--jsonl")["result"]) == 1
    report("fonts", LOGO)
    report("fonts", LOGO, "--missing")
    report("pages", LOGO, "--output", "pages.json")
    assert isinstance(json.loads(Path("pages.json").read_text()), list)
    report("fonts", LOGO, "--output", "fonts.json")
    json.loads(Path("fonts.json").read_text())
    report("rewrite", LOGO, "rewritten.pdf")
    assert report("info", "rewritten.pdf")["result"]["pages"] == 1
    original = Path("rewritten.pdf").read_bytes()
    report("rewrite", LOGO, "rewritten.pdf", success=False, code="office.transaction.output_exists")
    assert Path("rewritten.pdf").read_bytes() == original
    report("rewrite", LOGO, "rewritten.pdf", "--dry-run", success=False, code="office.transaction.output_exists")
    dry = report("rewrite", LOGO, "rewritten.pdf", "--dry-run", "--overwrite")
    assert dry["dry_run"] and not dry["committed"]
    assert Path("rewritten.pdf").read_bytes() == original
    dry = report("rewrite", LOGO, "dry.pdf", "--dry-run")
    assert not dry["committed"] and not Path("dry.pdf").exists()
    report("rewrite", LOGO, "rewritten.pdf", "--overwrite")
    report("rewrite", LOGO, "absent-parent/output.pdf", success=False)
    assert not Path("absent-parent/output.pdf").exists()
    report("extract", LOGO, "extracted.pdf", "--pages", "1,1", "--retain-numbering", "--process-struct-tree")
    assert report("info", "extracted.pdf")["result"]["pages"] == 2
    report("extract", FIXTURES / "two-pages.pdf", "ordered.pdf", "--pages", "2,1,2")
    assert [page["Rotation"] for page in report("pages", "ordered.pdf")["result"]] == [90, 0, 90]
    report("merge", "ordered-merge.pdf", FIXTURES / "two-pages.pdf", LOGO, "--pages", "2,1", "--pages", "1")
    assert [page["Rotation"] for page in report("pages", "ordered-merge.pdf")["result"]] == [90, 0, 0]
    report("merge", "merged.pdf", "extracted.pdf", LOGO, "--pages", "2,1,2", "--pages", "all",
           "--retain-numbering", "--remove-duplicate-fonts", "--add-toplevel-document",
           "--drop-bookmarks", "--drop-optional-content", "--drop-acroforms", "--drop-named-destinations",
           "--drop-name-dictionary", "--drop-structure-tree", "--drop-info", "--drop-catalog-entries")
    assert report("info", "merged.pdf")["result"]["pages"] == 4
    for spec in ("", "0", "2", "odd even", "even"):
        report("extract", LOGO, "invalid.pdf", "--pages", spec, success=False, code="office.invalid_arguments")
        assert not Path("invalid.pdf").exists()
    report("merge", "invalid.pdf", LOGO, LOGO, "--pages", "1", success=False, code="office.invalid_arguments")
    report("merge", "invalid.pdf", LOGO, success=False, code="office.invalid_arguments")
    report("--bad", success=False, code="office.invalid_arguments")
    report("info", "missing.pdf", success=False, code="office.pdf.failed")
    report("merge", "invalid.pdf", LOGO, "missing.pdf", success=False, code="office.pdf.failed")
    Path("bad.pdf").write_bytes(b"not a pdf")
    report("info", "bad.pdf", success=False, code="office.pdf.failed")
    report("info", LOGO, "--jsonl", success=False, code="office.output_mode_conflict")
    report("metadata", "set", LOGO, "metadata.pdf", "--title", "中文标题", "--author", "Author", "--xmp-also")
    assert report("metadata", "get", "metadata.pdf")["result"]["title"] == "中文标题"
    report("metadata", "get", "metadata.pdf", "--output", "info.json")
    assert json.loads(Path("info.json").read_text())["author"] == "Author"
    report("metadata", "export", "metadata.pdf", "--output", "metadata.xml")
    assert Path("metadata.xml").read_bytes()
    report("metadata", "import", LOGO, "imported.pdf", "metadata.xml")
    report("metadata", "remove", "metadata.pdf", "removed.pdf", "--scope", "all")
    assert report("metadata", "get", "removed.pdf")["result"]["title"] == ""
    report("metadata", "set", LOGO, "invalid.pdf", success=False, code="office.invalid_arguments")
    report("metadata", "remove", LOGO, "invalid.pdf", "--scope", "bogus", success=False, code="office.invalid_arguments")
    report("metadata", "export", LOGO, success=False, code="office.pdf.failed")
    Path("invalid.xml").write_text("<broken>")
    report("metadata", "import", LOGO, "invalid.pdf", "invalid.xml", success=False)
    assert not Path("invalid.pdf").exists()
    # Raw export files must remain directly importable, not Office envelopes.
    report("bookmarks", "export", LOGO, "--output", "bookmarks.json")
    assert isinstance(json.loads(Path("bookmarks.json").read_text()), list)
    report("bookmarks", "import", LOGO, "bookmarks.pdf", "bookmarks.json")
    report("bookmarks", "remove", "bookmarks.pdf", "no-bookmarks.pdf")
    report("bookmarks", "export", LOGO, "--text", "--output", "bookmarks.txt")
    report("bookmarks", "import", LOGO, "text-bookmarks.pdf", "bookmarks.txt", "--text")
    Path("labels.json").write_text(json.dumps([{"labelstyle": "LowercaseRoman", "labelprefix": "A", "startpage": 1, "startvalue": 2}]))
    report("labels", "import", LOGO, "labels.pdf", "labels.json")
    labels = report("labels", "export", "labels.pdf", "--output", "labels-export.json")["result"]
    assert labels[0]["startvalue"] == 2
    report("labels", "import", LOGO, "labels-roundtrip.pdf", "labels-export.json")
    report("labels", "remove", "labels.pdf", "no-labels.pdf")
    assert report("labels", "export", "no-labels.pdf")["result"] == []
    # Export arbitrary XMP bytes exactly, including XML encoded as UTF-16.
    xml_bytes = '<x:xmpmeta xmlns:x="adobe:ns:meta/"/>'.encode("utf-16")
    objects = [b"<< /Type /Catalog /Pages 2 0 R /Metadata 4 0 R >>",
               b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
               b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>",
               b"<< /Type /Metadata /Subtype /XML /Length " + str(len(xml_bytes)).encode() + b" >>\nstream\n" + xml_bytes + b"\nendstream"]
    pdf_bytes = bytearray(b"%PDF-1.4\n")
    offsets = [0]
    for number, body in enumerate(objects, 1):
        offsets.append(len(pdf_bytes))
        pdf_bytes.extend(f"{number} 0 obj\n".encode() + body + b"\nendobj\n")
    xref = len(pdf_bytes)
    pdf_bytes.extend(b"xref\n0 5\n0000000000 65535 f \n")
    for offset in offsets[1:]:
        pdf_bytes.extend(f"{offset:010} 00000 n \n".encode())
    pdf_bytes.extend(f"trailer\n<< /Root 1 0 R /Size 5 >>\nstartxref\n{xref}\n%%EOF\n".encode())
    Path("utf16.pdf").write_bytes(pdf_bytes)
    exported = report("metadata", "export", "utf16.pdf", "--output", "utf16.xml")["result"]
    import base64
    assert exported["encoding"] == "base64"
    assert base64.b64decode(exported["content"]) == xml_bytes == Path("utf16.xml").read_bytes()
    raw = subprocess.run([*LAUNCH, "pdf", "metadata", "export", "utf16.pdf"], capture_output=True, timeout=60)
    checks += 1
    assert raw.returncode == 0 and raw.stdout == xml_bytes and not raw.stderr
    # Publication rules apply equally to reports, XML and PDF candidates.
    for args, path in [
        (("metadata", "export", "metadata.pdf", "--output", "metadata.xml"), "metadata.xml"),
        (("bookmarks", "export", LOGO, "--output", "bookmarks.json"), "bookmarks.json"),
        (("labels", "export", "labels.pdf", "--output", "labels-export.json"), "labels-export.json"),
        (("pages", LOGO, "--output", "pages.json"), "pages.json"),
    ]:
        before = Path(path).read_bytes()
        report(*args, success=False, code="office.transaction.output_exists")
        report(*args, "--dry-run", "--overwrite")
        assert Path(path).read_bytes() == before
        report(*args, "--overwrite")
    report("metadata", "export", "metadata.pdf", "--output", "dry.xml", "--dry-run")
    assert not Path("dry.xml").exists()
    locked = FIXTURES / "password.pdf"
    assert report("info", locked, "--password", "user-secret")["result"]["encrypted"] is False
    report("--password", "user-secret", "info", locked)
    Path("password.bin").write_bytes(b"user-secret")
    report("decrypt", locked, "unlocked.pdf", "--password-file", "password.bin")
    assert report("info", "unlocked.pdf")["result"]["encrypted"] is False
    report("decrypt", locked, "owner-unlocked.pdf", "--owner-password", "owner-secret")
    Path("owner.bin").write_bytes(b"owner-secret")
    report("info", locked, "--owner-password-file", "owner.bin")
    report("decrypt", FIXTURES / "empty-password.pdf", "empty-unlocked.pdf")
    report("decrypt", locked, "invalid.pdf", "--password", "wrong", success=False, code="office.pdf.failed")
    Path("password.bin").write_bytes(b"user-secret\n")
    report("decrypt", locked, "invalid.pdf", "--password-file", "password.bin", success=False, code="office.pdf.failed")
    report("info", locked, "--password", "user-secret", "--password-file", "password.bin", success=False, code="office.invalid_arguments")
    assert not Path("invalid.pdf").exists()

    # In-place text inspection and surgical editing (Standard 14 + subset CID fallback).
    def build_raw_pdf(objects_list):
        buf = bytearray(b"%PDF-1.4\n")
        offs = [0]
        for num, body in enumerate(objects_list, 1):
            offs.append(len(buf))
            buf.extend(f"{num} 0 obj\n".encode() + body + b"\nendobj\n")
        xref_pos = len(buf)
        buf.extend(f"xref\n0 {len(offs)}\n0000000000 65535 f \n".encode())
        for off in offs[1:]:
            buf.extend(f"{off:010} 00000 n \n".encode())
        buf.extend(f"trailer\n<< /Root 1 0 R /Size {len(offs)} >>\nstartxref\n{xref_pos}\n%%EOF\n".encode())
        return bytes(buf)

    def make_synthetic_ttf(ps_name, chars):
        def u16(b, v):
            b.append((v >> 8) & 0xFF)
            b.append(v & 0xFF)

        def u32(b, v):
            u16(b, (v >> 16) & 0xFFFF)
            u16(b, v & 0xFFFF)

        def pad(b, n):
            while len(b) < n:
                b.append(0)

        def align4(b):
            while len(b) % 4 != 0:
                b.append(0)

        def rect_glyph(x0, y0, x1, y1):
            g = bytearray()
            for v in (1, x0, y0, x1, y1, 3, 0):
                u16(g, v)
            g.extend((1, 1, 1, 1))
            for dx in (x0, x1 - x0, 0, x0 - x1):
                u16(g, dx)
            for dy in (y0, 0, y1 - y0, 0):
                u16(g, dy)
            return g

        sorted_chars = sorted((ord(c), w) for c, w in chars)
        n_glyphs = 1 + len(sorted_chars)
        head = bytearray()
        u32(head, 0x00010000); u32(head, 0x00010000); u32(head, 0); u32(head, 0x5F0F3CF5)
        u16(head, 0); u16(head, 1000); pad(head, 36)
        u16(head, 0); u16(head, -200); u16(head, 1000); u16(head, 850); pad(head, 50)
        u16(head, 1); u16(head, 0)
        maxp = bytearray(); u32(maxp, 0x00005000); u16(maxp, n_glyphs)
        hhea = bytearray(); u32(hhea, 0x00010000); u16(hhea, 850); u16(hhea, -150); pad(hhea, 34); u16(hhea, n_glyphs)
        hmtx = bytearray(); u16(hmtx, 500); u16(hmtx, 0)
        for _, w in sorted_chars:
            u16(hmtx, w); u16(hmtx, 0)
        os2 = bytearray()
        for v in (2, 600, 400, 5, 0):
            u16(os2, v)
        pad(os2, 62); u16(os2, 0); u16(os2, 0x20); u16(os2, 0x9FFF); u16(os2, 850); u16(os2, -150)
        pad(os2, 88); u16(os2, 700); pad(os2, 96)
        post = bytearray(); u32(post, 0x00030000); pad(post, 32)
        name_tbl = bytearray(); u16(name_tbl, 0); u16(name_tbl, 1); u16(name_tbl, 18)
        name_tbl.extend((0, 3, 0, 1, 0x04, 0x09, 0, 6))
        u16(name_tbl, 2 * len(ps_name)); u16(name_tbl, 0)
        for ch in ps_name:
            u16(name_tbl, ord(ch))
        cmap = bytearray()
        u16(cmap, 0); u16(cmap, 1); u16(cmap, 3); u16(cmap, 10); u32(cmap, 12)
        u16(cmap, 12); u16(cmap, 0); u32(cmap, 16 + len(sorted_chars) * 12); u32(cmap, 0); u32(cmap, len(sorted_chars))
        for idx, (cp, _) in enumerate(sorted_chars):
            u32(cmap, cp); u32(cmap, cp); u32(cmap, idx + 1)
        glyf = bytearray(); loca = bytearray()
        u32(loca, len(glyf)); glyf.extend(rect_glyph(50, 0, 450, 700)); align4(glyf)
        for cp, w in sorted_chars:
            u32(loca, len(glyf))
            if cp != 0x20:
                glyf.extend(rect_glyph(20, 0, w - 20, 720)); align4(glyf)
        u32(loca, len(glyf))
        tables = sorted([
            ("OS/2", os2), ("cmap", cmap), ("glyf", glyf), ("head", head), ("hhea", hhea),
            ("hmtx", hmtx), ("loca", loca), ("maxp", maxp), ("name", name_tbl), ("post", post),
        ])
        sfnt = bytearray(); u32(sfnt, 0x00010000); u16(sfnt, len(tables)); u16(sfnt, 0); u16(sfnt, 0); u16(sfnt, 0)
        off = 12 + 16 * len(tables)
        for tag, body in tables:
            sfnt.extend(tag.encode("ascii")); u32(sfnt, 0); u32(sfnt, off); u32(sfnt, len(body))
            off += len(body)
            while off % 4 != 0:
                off += 1
        for _, body in tables:
            sfnt.extend(body); align4(sfnt)
        return bytes(sfnt)

    content_stream = (
        b"BT /F1 12 Tf 1 0 0 1 72 720 Tm (Report 2025 Summary) Tj "
        b"0 -24 Td (Status: Pending) Tj "
        b"0 -24 Td (Tag: Alpha) Tj "
        b"0 -24 Td (Tag: Alpha) Tj ET"
    )
    Path("editable.pdf").write_bytes(build_raw_pdf([
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
        b"<< /Length " + str(len(content_stream)).encode() + b" >>\nstream\n" + content_stream + b"\nendstream",
    ]))
    assert "Report 2025 Summary" in invoke("text", "inspect", "editable.pdf").stdout
    inspected = report("text", "inspect", "editable.pdf", "--pages", "1", "--output", "text-lines.json")["result"]
    assert [line["text"] for line in inspected] == [
        "Report 2025 Summary", "Status: Pending", "Tag: Alpha", "Tag: Alpha",
    ]
    assert all(line["status"] == "Editable" for line in inspected)
    assert len(json.loads(Path("text-lines.json").read_text())) == 4
    report("text", "inspect", "editable.pdf", "--output", "text-lines.json", success=False, code="office.transaction.output_exists")
    report("text", "inspect", "editable.pdf", "--output", "text-lines.json", "--overwrite")

    # Unique substring auto-match on page 1 without --line or --bbox
    edit_res = report("text", "edit", "editable.pdf", "edited-unique.pdf", "--page", "1", "--expect", "2025", "--replace", "2026-Q4")["result"]
    assert edit_res["pages"] == 1
    assert edit_res["edits"][0]["reused_original_glyphs"] == 7
    assert edit_res["edits"][0]["fallback_glyphs"] == 0
    after_unique = report("text", "inspect", "edited-unique.pdf")["result"]
    assert after_unique[0]["text"] == "Report 2026-Q4 Summary"
    assert abs(after_unique[1]["bbox"]["min_x"] - 72.0) < 0.01

    # Duplicate span refuses without disambiguation, succeeds with --line or --bbox
    report("text", "edit", "editable.pdf", "ambig.pdf", "--page", "1", "--expect", "Tag: Alpha", "--replace", "Tag: Beta",
           success=False, code="office.pdf.failed")
    assert not Path("ambig.pdf").exists()
    report("text", "edit", "editable.pdf", "by-line.pdf", "--page", "1", "--line", inspected[2]["line_id"],
           "--expect", "Alpha", "--replace", "Beta")
    assert [l["text"] for l in report("text", "inspect", "by-line.pdf")["result"][2:]] == ["Tag: Beta", "Tag: Alpha"]
    b3 = inspected[3]["bbox"]
    bbox_arg = f"{b3['min_x']},{b3['min_y']},{b3['max_x']},{b3['max_y']}"
    report("text", "edit", "editable.pdf", "by-bbox.pdf", "--page", "1", "--bbox", bbox_arg,
           "--expect", "Tag: Alpha", "--replace", "Tag: Gamma")
    assert [l["text"] for l in report("text", "inspect", "by-bbox.pdf")["result"][2:]] == ["Tag: Alpha", "Tag: Gamma"]

    # Fallback subset CID font embedding (--font + --no-system-fonts) and /ToUnicode round-trip
    Path("synth_cjk.ttf").write_bytes(make_synthetic_ttf("SynthCJKRegular", [
        ("原", 1000), ("地", 1000), ("编", 1000), ("辑", 1000),
    ]))
    report("text", "edit", "editable.pdf", "missing-glyph.pdf", "--page", "1", "--expect", "Pending", "--replace", "原地编辑",
           "--no-system-fonts", success=False, code="office.pdf.failed")
    assert not Path("missing-glyph.pdf").exists()
    cjk_edit = report("text", "edit", "editable.pdf", "edited-cjk.pdf", "--page", "1", "--expect", "Pending", "--replace", "原地编辑",
                      "--font", "synth_cjk.ttf", "--no-system-fonts")["result"]
    assert cjk_edit["edits"][0]["fallback_glyphs"] == 4
    assert cjk_edit["edits"][0]["embedded_fallback_fonts"] == ["synth_cjk"]
    cjk_after = "".join(l["text"] for l in report("text", "inspect", "edited-cjk.pdf")["result"])
    assert "Status: 原地编辑" in cjk_after

    # Optimistic-concurrency mismatch and invalid CLI argument refusals
    report("text", "edit", "editable.pdf", "mismatch.pdf", "--page", "1", "--line", inspected[0]["line_id"],
           "--expect", "Stale Text", "--replace", "Updated", success=False, code="office.pdf.failed")
    for bad_args in (
        ("--page", "0", "--expect", "2025", "--replace", "2026"),
        ("--page", "5", "--expect", "2025", "--replace", "2026"),
        ("--page", "1", "--bbox", "1,2,3", "--expect", "2025", "--replace", "2026"),
        ("--page", "1", "--bbox", "10,10,5,20", "--expect", "2025", "--replace", "2026"),
        ("--page", "1", "--bbox", bbox_arg, "--iou", "1.5", "--expect", "Tag: Alpha", "--replace", "Tag: X"),
        ("--page", "1", "--char-range", "0,4", "--expect", "2025", "--replace", "2026"),
        ("--page", "1", "--line", inspected[0]["line_id"], "--char-range", "5,2", "--expect", "2025", "--replace", "2026"),
        ("--page", "1", "--line", inspected[0]["line_id"], "--bbox", bbox_arg, "--expect", "2025", "--replace", "2026"),
    ):
        report("text", "edit", "editable.pdf", "bad-edit.pdf", *bad_args, success=False, code="office.invalid_arguments")
    assert not Path("bad-edit.pdf").exists()

    assert not list(Path(".").glob(".office-output-tmp-*"))

print(f"office pdf: {checks} CLI checks passed")
