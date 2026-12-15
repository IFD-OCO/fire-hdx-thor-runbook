"""Offline checks for pre-transfer inventory and copy verification."""
import io
import json
import os
from pathlib import Path, PurePosixPath
from types import SimpleNamespace
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import backup_inventory as backup


class MemoryPath:
    """Minimal file fixture. The verification code reads real byte streams."""

    def __init__(self, name, files):
        self.name = PurePosixPath(name)
        self.files = files

    def __truediv__(self, name):
        return MemoryPath(self.name / name, self.files)

    def is_file(self):
        return self.name in self.files

    def is_dir(self):
        return any(self.name in name.parents for name in self.files)

    def is_symlink(self):
        return False

    def is_absolute(self):
        return self.name.is_absolute()

    def samefile(self, other):
        return self.name == other.name

    def stat(self):
        return SimpleNamespace(st_size=len(self.read_bytes()))

    def open(self, mode):
        if mode != "rb":
            raise AssertionError("fixture is read-only")
        return io.BytesIO(self.read_bytes())

    def read_bytes(self):
        return self.files[self.name]

    def read_text(self, encoding):
        return self.read_bytes().decode(encoding)

    def iterdir(self):
        for path in self.files:
            if path.parent == self.name:
                yield SimpleNamespace(name=path.name)


def listing(files):
    return {name: [len(data), backup.identity.digest(data)] for name, data in files.items()}


class BackupInventoryTests(unittest.TestCase):
    def setUp(self):
        self.record = {"serial": "SYNTHETIC", "parts": {
            "5": [10, 4], "6": [14, 1], "8": [15, 1], "18": [16, 1],
            "21": [17, 1], "22": [18, 1], "23": [19, 1]}}
        sdb = {}
        for name in ("boot.emmc.win", "system.ext4.win000", "system.ext4.win001",
                     "data.ext4.win000", "data.ext4.win001", "data.ext4.win002"):
            sdb[name] = name.encode("ascii")
            sdb[name + ".sha2"] = (backup.identity.digest(sdb[name]) + "  " + name + "\n").encode()
        sdb["recovery.log"] = b""
        raw = {name: b"x" * (512 * self.record["parts"][n][1])
               for name, (n, _) in backup.PARTS.items()}
        gpt = {name: b"x" * (size or 3) for name, size in backup.GPT.items()}
        self.a = {"serial": "SYNTHETIC", "sdb": listing(sdb), "raw": listing(raw)}
        self.b = {"serial": "SYNTHETIC", "gpt": listing(gpt)}
        self.files = {
            **{PurePosixPath("/original/pre_rom", name): value for name, value in sdb.items()},
            **{PurePosixPath("/original", name): value for name, value in {**raw, **gpt}.items()},
            PurePosixPath("/original/device.txt"): b"SYNTHETIC\n",
            PurePosixPath("/original/restore.map"): b"boot p8 15 1\ncache p21 17 1\n"
                                                  b"system p22 18 1\nuserdata p23 19 1\n",
        }
        self.copy = MemoryPath("/original", self.files)

    def test_complete_original_passes(self):
        backup.validate_inventory(self.a, self.record, "A")
        backup.validate_inventory(self.b, self.record, "B")
        backup.check_copy(self.copy, self.record, self.a, self.b)

    def test_missing_final_segment_and_sidecar(self):
        for name in ("data.ext4.win002", "data.ext4.win002.sha2"):
            self.files.pop(PurePosixPath("/original/pre_rom", name))
        with self.assertRaisesRegex(SystemExit, "missing or wrong-length backup data.ext4.win002"):
            backup.check_copy(self.copy, self.record, self.a)

    def test_gap_in_source_split_is_refused(self):
        self.a["sdb"].pop("data.ext4.win001")
        self.a["sdb"].pop("data.ext4.win001.sha2")
        with self.assertRaisesRegex(SystemExit, "non-contiguous"):
            backup.validate_inventory(self.a, self.record, "A")

    def test_substituted_bytes_of_same_length(self):
        source = PurePosixPath("/original/p18.img")
        self.files[source] = b"y" * len(self.files[source])
        with self.assertRaisesRegex(SystemExit, "backup differs from captured source p18.img"):
            backup.check_copy(self.copy, self.record, self.a)

    def test_missing_gpt_tail(self):
        self.files.pop(PurePosixPath("/original/gpt_tail.bin"))
        with self.assertRaisesRegex(SystemExit, "missing or wrong-length backup gpt_tail.bin"):
            backup.check_copy(self.copy, self.record, self.a, self.b)

    def test_modified_source_inventory(self):
        self.files[PurePosixPath("/work/source-A.json")] = json.dumps(self.a).encode()
        self.files[PurePosixPath("/lock/source-A.sha256")] = b"0" * 64
        with patch.object(backup.identity, "owned", return_value=(
                "SYNTHETIC", MemoryPath("/lock", self.files))):
            with self.assertRaisesRegex(SystemExit, "source inventory changed"):
                backup.load_inventory(MemoryPath("/work", self.files), self.record, "A")

    def test_verify_requires_complete_separate_copy(self):
        original = PurePosixPath("/original")
        work = MemoryPath("/", self.files)
        separate = "/separate/original"
        self.files.update({PurePosixPath(separate, name.relative_to(original)): content
                           for name, content in self.files.items()})
        with (patch.object(backup, "Path", side_effect=lambda name: MemoryPath(name, self.files)),
              patch.object(backup, "load_inventory", return_value=(self.a, "a" * 64)),
              patch.dict(os.environ, {"HDX_ORIGINAL_COPY": separate})):
            backup.verify(work, self.record, False)
            self.files.pop(PurePosixPath(separate, "pre_rom", "system.ext4.win001"))
            self.files.pop(PurePosixPath(separate, "pre_rom", "system.ext4.win001.sha2"))
            with self.assertRaisesRegex(SystemExit, "missing or wrong-length backup system.ext4.win001"):
                backup.verify(work, self.record, False)
        with (patch.object(backup, "Path", side_effect=lambda name: MemoryPath(name, self.files)),
              patch.object(backup, "load_inventory", return_value=(self.a, "a" * 64)),
              patch.dict(os.environ, {"HDX_ORIGINAL_COPY": str(original)})):
            with self.assertRaisesRegex(SystemExit, "separate media"):
                backup.verify(work, self.record, False)

    def test_missing_end_marker_refuses_partial_device_output(self):
        result = SimpleNamespace(stdout=b"p18.img\r\n512\r\n" + b"a" * 64 + b"  -\r\n",
                                 stderr=b"")
        with patch.object(backup.subprocess, "run", return_value=result):
            with self.assertRaisesRegex(SystemExit, "incomplete source inventory"):
                backup.read_source("SYNTHETIC", "fixture")


if __name__ == "__main__":
    unittest.main()
