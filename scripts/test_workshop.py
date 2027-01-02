"""Focused contract tests. No font builds or GUI required."""
import ast
import multiprocessing
import os
import struct
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from workshop import (WorkshopError, inspect_file, local_bytes, preflight, publish, open_face,
                      describe_face, select_instance)
from workshop_jobs import package, poll_job, save_package, unicode_text
from port_font import remap_lookup, ROOT, append_empty, rename_font, resource, FIXTURE_SHA


class WorkshopTests(unittest.TestCase):
    def test_shared_space_chooses_canonical_path_only(self):
        mapping = {"space": "same", "uni00A0": "same", "a": "same",
                   "case.space": "x", "case.nbsp": "y"}
        def remap(entries):
            sub = SimpleNamespace(mapping=entries)
            remap_lookup(SimpleNamespace(LookupType=1, SubTable=[sub]), mapping, {}, 1)
            return sub.mapping
        for entries in ({"space": "case.space", "uni00A0": "case.nbsp"},
                        {"uni00A0": "case.nbsp", "space": "case.space"}):
            self.assertEqual(remap(entries), {"same": "x"})
        with self.assertRaisesRegex(ValueError, "incompatible"):
            remap({"space": "case.space", "a": "case.nbsp"})

    def test_read_by_signature(self):
        with tempfile.TemporaryDirectory() as root:
            renamed = Path(root) / "wrong.otf"
            renamed.write_bytes((ROOT / "base/Kitab-Regular.woff2").read_bytes())
            result = inspect_file(renamed)
            self.assertEqual(result["format"], "WOFF2")
            self.assertEqual(result["faces"][0]["issues"], [])

    def test_malformed(self):
        for data in [b"", b"OTTO", b"ttcf" + struct.pack(">II", 65536, 500000),
                     b"wOF2" + bytes(12) + b"\xff" * 32,
                     struct.pack(">4sH6x4sIII", b"OTTO", 1, b"head", 0, 28, 300)]:
            with self.subTest(header=data[:4]), self.assertRaises(WorkshopError):
                preflight(data)

    def test_no_overwrite_and_second_write_failure(self):
        with tempfile.TemporaryDirectory() as root:
            dest = Path(root)
            stage = dest / "stage"
            stage.mkdir()
            files = [stage / "a.ttf", stage / "a.woff2", stage / "a.json"]
            for path in files:
                path.write_bytes(b"new")
            link = os.link

            def fail_second(source, target):
                if source == files[1]:
                    raise OSError("disk full")
                link(source, target)

            with patch("os.link", fail_second), self.assertRaises(OSError):
                publish(files, dest)
            self.assertEqual(list(dest.iterdir()), [stage])
            old = dest / files[1].name
            old.write_bytes(b"old")
            with self.assertRaises(FileExistsError):
                publish(files, dest)
            self.assertEqual(old.read_bytes(), b"old")
            self.assertFalse((dest / files[0].name).exists())


    def test_pending_files_and_package_collisions(self):
        with tempfile.TemporaryDirectory() as root:
            dest = Path(root)
            stage = dest / "stage"
            stage.mkdir()
            prior = dest / "Font.zip"
            prior.write_bytes(b"old")
            (stage / "verified.zip").write_bytes(b"new")
            self.assertEqual(save_package(stage, "Font").name, "Font-1.zip")
            self.assertEqual(prior.read_bytes(), b"old")
            self.assertEqual((dest / "Font-1.zip").read_bytes(), b"new")

    def test_collection_bounds(self):
        table = struct.pack(">4sH6x4sIII", b"OTTO", 1, b"head", 0, 76, 1)
        collection = b"ttcf" + struct.pack(">IIII", 65536, 2, 20, 48) + table * 2 + b"a"
        self.assertEqual(preflight(collection), ("collection", 2))
        with self.assertRaises(WorkshopError):
            preflight(collection[:-1])

    def test_unavailable_file(self):
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / ".Font.icloud"
            path.write_bytes(b"x")
            with self.assertRaisesRegex(WorkshopError, "local"):
                local_bytes(path)
            link = Path(root) / "link"
            link.symlink_to(path)
            with self.assertRaisesRegex(WorkshopError, "local"):
                local_bytes(link)

    def test_permission_and_duplicate(self):
        with open_face((ROOT / "base/Kitab-Regular.woff2").read_bytes()) as font:
            font["OS/2"].fsType = 2
            self.assertIn("restricted", describe_face(font)["issues"])
            with self.assertRaisesRegex(WorkshopError, "family"):
                rename_font(font, font["name"].getBestFamilyName())
            with self.assertRaisesRegex(WorkshopError, "axis"):
                select_instance(font, {"wght": 800})
            rename_font(font, "New Family")
            self.assertIn("enhanced", describe_face(font)["issues"])
            self.assertEqual(font["OS/2"].fsType, 2)
        with self.assertRaisesRegex(WorkshopError, "rights"):
            package(dict(stage=".", formats=["web"], modify=True, embed=False))

    def test_cff_helpers_do_not_touch_existing_charstrings(self):
        for tag in ("CFF ", "CFF2"):
            with self.subTest(outline=tag):
                strings = SimpleNamespace(charStringsAreIndexed=True, charStrings={".notdef": 0},
                                          charStringsIndex=["existing"])
                private = SimpleNamespace(nominalWidthX=400)
                top = SimpleNamespace(CharStrings=strings, FDArray=[SimpleNamespace(Private=private)],
                                      FDSelect=[0])
                cff = SimpleNamespace(topDictIndex=[top], GlobalSubrs=[])
                classes = SimpleNamespace(classDefs={})
                font = {tag: SimpleNamespace(cff=cff), "vmtx": {}, "hmtx": {},
                        "GDEF": SimpleNamespace(table=SimpleNamespace(GlyphClassDef=classes))}
                append_empty(font, "helper", 3)
                self.assertEqual(strings.charStringsIndex[0], "existing")
                self.assertEqual(strings.charStrings["helper"], 1)
                self.assertEqual(strings.charStringsIndex[1].program, [] if tag == "CFF2" else [-400, "endchar"])
                self.assertEqual(top.FDSelect, [0, 0])
                self.assertEqual(classes.classDefs["helper"], 3)
                self.assertEqual(font["vmtx"]["helper"], (0, 0))

    def test_named_instance_selection_bounds(self):
        with open_face((ROOT / "base/Kitab-Regular.woff2").read_bytes()) as font:
            specs = [dict(tag="wght", low=300, default=400, high=800)]
            styles = [dict(name="Bold", axes={"wght": 700})]
            with patch("workshop.variable_info", return_value=(specs, styles)), \
                    patch("workshop.instantiateVariableFont") as instantiate:
                for value in (299, 801, float("nan")):
                    with self.assertRaisesRegex(WorkshopError, "axis"):
                        select_instance(font, {"wght": value})
                instantiate.assert_not_called()
                self.assertEqual(select_instance(font, instance=0), {"wght": 700})
                instantiate.assert_called_once_with(font, {"wght": 700}, inplace=True, static=True)
                self.assertEqual(font["name"].getBestSubFamilyName(), "Bold")
                self.assertTrue(font["OS/2"].fsSelection & 32)

    def test_editor_rejects_wrong_bytes_before_staging(self):
        from stage_apple_workshop import add_editor_font
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            font = folder / "untrusted.ttf"
            for size, reason in [(123, "size"), (16_601_512, "Unqualified"), (16_772_212, "Unqualified"), (16_818_644, "Unqualified"),
                                 (16_845_448, "Unqualified")]:
                with self.subTest(size=size):
                    with font.open("wb") as stream:
                        stream.truncate(size)
                    with self.assertRaisesRegex(ValueError, reason):
                        add_editor_font(folder, font)
                    self.assertEqual(list(folder.iterdir()), [font])

    def test_pinned_resources(self):
        path = "ios/Tests/Fixtures/EnginePredictions.json"
        self.assertTrue(resource(path, FIXTURE_SHA))
        with self.assertRaisesRegex(WorkshopError, "integrity"):
            resource(path, "0" * 64)

    def test_unicode_preservation(self):
        self.assertEqual(unicode_text("الكتاب"), "الْكِتَابِ")
        text = "ABC ١٢٣\nكُتِبَ، ⁧🖋⁩	بَّ"
        self.assertEqual(unicode_text(text), text)
        self.assertEqual(unicode_text("ب\u0653"), "ب\u0653")
        with self.assertRaisesRegex(WorkshopError, "text"):
            unicode_text("ا" * 16001)

    def test_interrupted_worker_is_not_a_diagnosis_of_the_font(self):
        reader, writer = multiprocessing.get_context("spawn").Pipe(duplex=False)
        child = SimpleNamespace(is_alive=lambda: True)
        with reader:
            try:
                self.assertIsNone(poll_job(reader, child, expired=False))
                self.assertEqual(poll_job(reader, child, expired=True), {"error": "timeout"})
                writer.send_bytes(b'{"error":"invalid"}')
                self.assertEqual(poll_job(reader, child, expired=False), {"error": "invalid"})
                for broken in (b"{", b"null", b'{"unexpected":true}', b'{"error":null}', b'{"result":null}'):
                    writer.send_bytes(broken)
                    self.assertEqual(poll_job(reader, child, expired=False), {"error": "interrupted"})
            finally:
                writer.close()
            self.assertEqual(poll_job(reader, child, expired=False), {"error": "interrupted"})

    def test_worker_exit_keeps_a_completed_reply_and_rejects_silence(self):
        dead = SimpleNamespace(is_alive=lambda: False)
        for ready in (True, False):
            flags = iter([False, ready])
            channel = SimpleNamespace(poll=lambda: next(flags), recv_bytes=lambda _: b'{"result":"ok"}')
            result = poll_job(channel, dead, expired=False)
            self.assertEqual(result, {"result": "ok"} if ready else {"error": "interrupted"})
        oversized = SimpleNamespace(poll=lambda: True, recv_bytes=lambda _: self.raise_pipe_error())
        self.assertEqual(poll_job(oversized, dead, expired=False), {"error": "interrupted"})

    @staticmethod
    def raise_pipe_error():
        raise OSError("unreadable worker reply")

    def test_bilingual_messages_and_entrypoints(self):
        paths = [ROOT / "scripts/workshop_ui.py", ROOT / "desktop/workshop_app.py",
                 ROOT / "desktop/workshop.spec"]
        for path in paths:
            tree = ast.parse(path.read_text(), str(path))
            if path.name == "workshop_ui.py":
                messages = next(ast.literal_eval(stmt.value) for stmt in tree.body
                                if isinstance(stmt, ast.Assign) and stmt.targets[0].id == "MESSAGES")
                for en, ar in messages.values():
                    self.assertTrue(en and ar and en != ar)


if __name__ == "__main__":
    unittest.main()
