#!/usr/bin/env python3
"""Offline, miniature regression cases for tools/assets.py. Python standard library only."""
# SPDX-License-Identifier: MIT
from contextlib import redirect_stdout
from hashlib import sha256
import io
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import assets


def spec(body):
    return dict(bytes=len(body), sha256=sha256(body).hexdigest())


class SetupTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.art = self.root / "app" / "Art"
        self.downloads = self.root / "offline"
        self.downloads.mkdir()
        self.folder = self.root / "work"
        (self.art / "Orbit").mkdir(parents=True)
        (self.art / "Orbit" / "Strata.msl").write_bytes(b"source")
        self.archive = self.downloads / "Tiny.zip"
        self.entry = {"Orbit/Kite.bin": b"abcd", "Pit/Test.png": b"data"}
        self.manifest = self.root / "assets.json"
        self.pack(self.entry)
        changes = patch.multiple(assets, ROOT=self.root, ART=self.art, CACHE=self.folder)
        changes.start()
        self.addCleanup(changes.stop)
        net = patch.object(assets.subprocess, "run", side_effect=AssertionError("Network call"))
        net.start()
        self.addCleanup(net.stop)

    def pack(self, members, index=None):
        with zipfile.ZipFile(self.archive, "w") as f:
            for key, content in members.items():
                f.writestr(key, content)
        entries = {key: spec(value) for key, value in (index or members).items()}
        pack = dict(file="Tiny.zip", entries=entries, **spec(self.archive.read_bytes()))
        doc = dict(schema=1, version="3.0.0", release=assets.ORIGIN+"v3.0.0/", packs=[pack])
        self.manifest.write_text(json.dumps(doc))

    def setup_cli(self, *args):
        argv = ["assets.py", "--from", str(self.downloads)] + list(args)
        with patch.object(sys, "argv", argv), redirect_stdout(io.StringIO()):
            assets.main()

    def test_install_verify_and_noop(self):
        self.setup_cli()
        self.assertEqual((self.art / "Orbit/Kite.bin").read_bytes(), b"abcd")
        self.assertTrue(self.archive.is_file())
        shutil.rmtree(self.downloads)
        self.setup_cli("--verify")
        self.setup_cli()

    def test_local_edits_preserved(self):
        self.setup_cli()
        file = self.art / "Pit/Test.png"
        file.write_bytes(b"new!")
        with self.assertRaises(assets.Problem):
            self.setup_cli()
        self.assertEqual(file.read_bytes(), b"new!")
        self.setup_cli("--replace")
        self.assertEqual(file.read_bytes(), b"data")

    def test_missing_verify_read_only(self):
        with self.assertRaises(assets.Problem):
            self.setup_cli("--verify")
        self.assertFalse(self.folder.exists())
        self.assertFalse((self.art / "Pit").exists())

    def test_bad_archive(self):
        self.archive.write_bytes(b"oops")
        with self.assertRaises(assets.Problem):
            self.setup_cli()
        self.assertFalse((self.art / "Orbit/Kite.bin").exists())

    def test_bad_last_file_leaves_pack_uninstalled(self):
        self.pack({"Orbit/Kite.bin": b"abcd", "Pit/Test.png": b"oops"}, self.entry)
        with self.assertRaises(assets.Problem):
            self.setup_cli()
        self.assertFalse((self.art / "Orbit/Kite.bin").exists())

    def test_invalid_paths_or_reserved_source(self):
        for name in ("../new", "Pit/../../new", "/var/new", "X\\new", "Orbit/Strata.msl"):
            with self.subTest(name=name):
                self.pack({name:b"wrong"})
                with self.assertRaises(assets.Problem):
                    self.setup_cli("--replace")
        self.assertEqual((self.art / "Orbit/Strata.msl").read_bytes(), b"source")

    def test_unlisted_entry(self):
        self.pack({**self.entry, "surprise":b"x"}, self.entry)
        with self.assertRaises(assets.Problem):
            self.setup_cli()

    def test_linked_destination(self):
        (self.art / "Pit").symlink_to(self.downloads, target_is_directory=True)
        with self.assertRaises(assets.Problem):
            self.setup_cli("--replace")
        self.assertFalse((self.downloads / "Test.png").exists())

    def test_unexpected_origin_rejected(self):
        doc = json.loads(self.manifest.read_bytes())
        doc["release"] = "file:///tmp/"
        self.manifest.write_text(json.dumps(doc))
        with self.assertRaises(assets.Problem):
            self.setup_cli()


if __name__ == "__main__":
    unittest.main()
