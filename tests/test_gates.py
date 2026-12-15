"""Synthetic state and ADB responses only. No device commands."""
import json
import os
from pathlib import Path
import re
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
import identity
import state


def stock_output(product="thor"):
    fields = [product, "MOCK", "0x000001", "0x00000002", "512", "122142720"]
    layout = {5: (50000, 4), 6: (60000, 4096), 18: (180000, 20480),
              19: (205000, 512), 20: (206000, 512), 21: (1613824, 2097152),
              22: (3710976, 2555904), 23: (6266880, 115875807)}
    for i in range(1, 24):
        start, size = layout.get(i, (i * 10000, 512))
        fields.extend([f"mmcblk0p{i}", str(start), str(size)])
    return "\n".join(fields + ["END"])


class GateTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(dir=ROOT / "tests")
        self.addCleanup(temp.cleanup)
        self.work = Path(temp.name)
        self.lock = self.work / "locks" / "test"
        self.other = self.work / "separate"
        self.other.mkdir()
        self.rows = {k: {"state": "verified", "evidence": "fixture"} for k in state.STEPS}
        self.rows["03.preflight"] = {"state": "verified", "evidence": "fixture"}
        self.record = dict(start="locked", route="04b", serial="MOCK")
        for p in (patch.object(identity, "inventory", return_value=self.record),
                  patch.dict(os.environ, HDX_MISC_COPY=str(self.other), HDX_CODE_BACKUP=str(self.other)),
                  patch.object(identity.subprocess, "run", side_effect=AssertionError("unexpected command"))):
            p.start()
            self.addCleanup(p.stop)

    def test_wrong_model_before_lock(self):
        for product, model in (("apollo", ""), ("saturn", ""), ("thor", "OTHER")):
            with self.subTest(product=product), patch.object(identity, "transport"), \
                    patch.object(identity, "adb", side_effect=[stock_output(product), model]):
                with self.assertRaises(SystemExit):
                    identity.acquire(self.lock, "owner", "MOCK", "device", "locked")
                self.assertFalse(self.lock.parent.exists())

    def test_unrooted_capture_without_guid(self):
        args = SimpleNamespace(mode="device", start="locked", route="04b",
                               recovery="dump323", tier="verified")
        with patch.object(identity, "transport"), patch.object(identity, "evidence", return_value={}), \
                patch.object(identity, "adb", side_effect=[stock_output(), "KFTHWI", stock_output(),
                                                         "END", stock_output()]) as adb:
            identity.acquire(self.lock, "owner", "MOCK", "device", "locked")
            identity.capture(args, self.work, "MOCK", self.lock)
        self.assertNotIn("/dev/block", str(adb.call_args_list))
        record = json.loads((self.work / "inventory.json").read_text())
        self.assertEqual(62537072640, record["sectors"] * 512)
        self.assertNotIn("boot_uuid", record)

    def test_saved_guid_and_changed_initial_reading(self):
        args = SimpleNamespace(mode="recovery", start="unlocked", route="04a",
                               recovery="installed323", tier="verified")
        guid = "7b8afc5e-f6a5-46cf-8d27-aede2d8759a0"
        with patch.object(identity, "transport"), patch.object(identity, "evidence", return_value={}), \
                patch.object(identity, "adb", side_effect=[stock_output(), stock_output(),
                                                         "PARTUUID=" + guid + "\nEND", stock_output()]):
            identity.acquire(self.lock, "owner", "MOCK", "recovery", "unlocked")
            identity.capture(args, self.work, "MOCK", self.lock)
        record = json.loads((self.work / "inventory.json").read_text())
        self.assertEqual(guid, record["boot_uuid"])
        with patch.object(identity, "transport"), patch.object(
                identity, "adb", return_value=stock_output().replace("0x00000002", "0x00000003")):
            with self.assertRaisesRegex(SystemExit, "changed target"):
                identity.capture(args, self.work, "MOCK", self.lock)

    def test_wrong_misc_copy_blocks_entry_before_prompt(self):
        self.rows["02"]["state"] = "in_progress"
        (self.work / "02.enter.before.bin").write_bytes(bytes(2048))
        (self.other / "02.enter.before.bin").write_bytes(b"x" * 2048)
        with patch("builtins.input", side_effect=AssertionError("premature approval")):
            with self.assertRaisesRegex(SystemExit, "misc backup"):
                state.guard(self.work, self.rows, "begin", "02.enter")

    def test_documented_children_registered(self):
        ids = set()
        for page in (ROOT / "docs").glob("*.md"):
            ids.update(re.findall(r"`((?:0[1-6][ab]?|rollback)\.[a-z][a-z0-9.-]*)`",
                                  page.read_text("utf-8")))
        self.assertTrue({"04a.clear-before", "04a.clear-after", "04b.clear"} <= ids)
        self.assertEqual(set(), {key for key in ids if not state.valid_id(key)})

    def test_unknown_children_refused(self):
        for key in ("04b.clear-again", "04a.wipe", "05.ssh-open.extra", "06.destroy.trial-2",
                    "02.erase", "rollback.repart", "downloads.install"):
            with self.assertRaisesRegex(SystemExit, "invalid step_id"):
                state.update(self.rows, "begin", key)

    def test_physical_confirmation_and_disk_bound_approval(self):
        self.rows["01"]["state"] = "in_progress"
        self.rows["01.erase"] = {"state": "verified", "evidence": "fixture"}
        with self.assertRaisesRegex(SystemExit, "physical isolation"):
            state.guard(self.work, self.rows, "begin", "01.p6", "Harddisk7")
        self.rows["01.isolation"] = {"state": "verified", "evidence": "fixture"}
        with patch("builtins.input", return_value="ONLY THIS FIRE"):
            state.guard(self.work, self.rows, "verify", "01.isolation")
        codes = self.work / "codes"
        codes.mkdir()
        (codes / "device.txt").write_text("MOCK")
        for name in ("unlock.code", "run1", "run2"):
            (codes / name).write_bytes(bytes(256))
        (self.other / "unlock.code").write_bytes(bytes(256))
        with patch("builtins.input", return_value="WRITE 7 p6"):
            with self.assertRaisesRegex(SystemExit, "no fresh approval"):
                state.guard(self.work, self.rows, "begin", "01.p6", "Harddisk8")
            state.guard(self.work, self.rows, "begin", "01.p6", "Harddisk7")

    def test_clear_needs_backups_and_its_own_approval(self):
        self.rows["04b"]["state"] = "in_progress"
        self.rows["rollback"]["manifest_digest"] = "original"
        state.update(self.rows, "begin", "04b.clear")
        for directory in (self.work, self.other):
            (directory / "04b.clear.before.bin").write_bytes(bytes(2048))
        with patch.object(state, "backups", return_value="original") as backups:
            with patch("builtins.input", return_value="APPROVE 04b.boot"):
                with self.assertRaisesRegex(SystemExit, "no fresh approval"):
                    state.guard(self.work, self.rows, "begin", "04b.clear")
            with patch("builtins.input", return_value="APPROVE 04b.clear"):
                state.guard(self.work, self.rows, "begin", "04b.clear")
            backups.assert_called_with(self.work, self.record, True)
            backups.return_value = "changed"
            with patch("builtins.input", side_effect=AssertionError("premature approval")):
                with self.assertRaisesRegex(SystemExit, "backup set changed"):
                    state.guard(self.work, self.rows, "begin", "04b.clear")

    def test_preflight_and_complete_unlock_are_required(self):
        with self.assertRaisesRegex(SystemExit, "unfinished unlock"):
            state.guard(self.work, self.rows, "verify", "01")
        self.rows["03.preflight"]["state"] = "not_started"
        with self.assertRaisesRegex(SystemExit, "missing 03.preflight"):
            state.guard(self.work, self.rows, "begin", "01.erase")

    def test_stage_02_requires_verified_downloads_for_both_starts(self):
        self.rows["downloads"]["state"] = "in_progress"
        for start in ("locked", "unlocked"):
            self.record["start"] = start
            with self.subTest(start=start), self.assertRaisesRegex(SystemExit, "verified downloads"):
                state.guard(self.work, self.rows, "begin", "02")

    def test_stage_02_requires_verified_unlock_only_for_locked_start(self):
        self.rows["01"]["state"] = "in_progress"
        with self.assertRaisesRegex(SystemExit, "verified 01"):
            state.guard(self.work, self.rows, "begin", "02")
        self.rows["01"]["state"] = "verified"
        state.guard(self.work, self.rows, "begin", "02")
        self.record["start"] = "unlocked"
        self.rows["01"]["state"] = "not_started"
        state.guard(self.work, self.rows, "begin", "02")

    def test_stage_02_children_and_verification_recheck_prerequisites(self):
        self.rows["02"]["state"] = "in_progress"
        self.rows["01"]["state"] = "not_started"
        with patch("builtins.input", side_effect=AssertionError("premature approval")):
            for key in ("02.enter", "02.recovery", "02.clear"):
                with self.subTest(key=key), self.assertRaisesRegex(SystemExit, "verified 01"):
                    state.guard(self.work, self.rows, "begin", key)
        with self.assertRaisesRegex(SystemExit, "verified 01"):
            state.guard(self.work, self.rows, "verify", "02")

    def test_ssh_only_backup_precedes_legacy_changes_and_probe(self):
        page = (ROOT / "docs/05-postinstall-14.1.md").read_text("utf-8")
        steps = ("twrp backup SDB before_repair", 'capture SDB "$SDB_SOURCE"',
                 'a pull "$SDB_SOURCE"', 'check SDB "$HDX_WORK/before_repair"',
                 'check SDB "$HDX_REPAIR_COPY"', "bash scripts/setup.sh ssh-close-legacy",
                 "bash scripts/setup.sh system-rw", "bash scripts/setup.sh ssh-open")
        positions = [page.index(step) for step in steps]
        self.assertEqual(positions, sorted(positions))

    def test_legacy_and_session_closure_have_independent_ids(self):
        self.record["route"] = "04a"
        self.rows["05"]["state"] = "in_progress"
        for key in ("05.ssh-close-legacy", "05.ssh-open", "05.ssh-close"):
            state.update(self.rows, "begin", key)
            with patch("builtins.input", return_value="APPROVE " + key) as prompt:
                state.guard(self.work, self.rows, "begin", key)
                prompt.assert_called_once()
            state.update(self.rows, "verify", key, "independent fixture")
            if key == "05.ssh-open":
                with self.assertRaisesRegex(SystemExit, "unverified listener closure"):
                    state.guard(self.work, self.rows, "verify", "05")
        state.guard(self.work, self.rows, "verify", "05")

    def test_unknown_blocks_closure_command(self):
        state.update(self.rows, "unknown", "05.ssh-open", "USB lost")
        with self.assertRaisesRegex(SystemExit, "unknown state"):
            state.update(self.rows, "begin", "05.ssh-close")


if __name__ == "__main__":
    unittest.main()
