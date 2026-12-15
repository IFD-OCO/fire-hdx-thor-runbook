"""Private, operator-maintained checkpoints. Never invokes a device command."""
import argparse
import hashlib
import json
import os
import re
from pathlib import Path
import identity
import backup_inventory

STEPS = ("00", "downloads", "01", "02", "03", "04a", "04b", "05", "06",
         "rollback", "known-failures")
STATES = ("not_started", "in_progress", "verified", "unknown")
UNLOCK = {"01.erase", "01.p6", "01.p18", "01.unlock"}
MISC = {"02.enter", "02.clear", "04a.clear-before", "04a.clear-after", "04b.clear",
        "rollback.clear", "05.enter", "05.clear"}
POSTINSTALL = {"05.root", "05.disable-legacy-hook", "05.system-rw", "05.system-init-itable",
               "05.system-repair", "05.system-rw-recheck", "05.debian", "05.stabilize", "05.ssh-open",
               "05.ssh-close-legacy", "05.ssh-close", "05.wifi-board"}
TRIALS = {"06.setting", "06.setting-restore", "06.package", "06.package-restore"}
TUNING = TRIALS | {"06.firewall", "06.tcp-open", "06.tcp-close", "06.firewall-restore",
                   "06.apk"}
BOUNDARIES = UNLOCK | MISC | POSTINSTALL | TUNING | {
    "02.recovery", "rollback.restore", "04b.repart", "04b.format-data",
    "04b.format-cache", "04b.system", "04b.boot", "04a.install", "04a.wipe-dalvik",
    "04a.wipe-cache", "04a.wipe-system", "04a.wipe-data"}
READ_ONLY = {"03.preflight", "01.isolation"}


def operation(key):
    base, _, suffix = key.rpartition(".")
    if base in TRIALS and re.fullmatch(r"trial-[1-9][0-9]*", suffix):
        return base
    return key


def sha(path):
    check(path.is_file() and not path.is_symlink() and path.stat().st_size > 0,
          "missing or invalid backup file")
    with path.open("rb") as f:
        h = hashlib.sha256()
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def manifest(path, names):
    found = set()
    for line in path.read_text("ascii").splitlines():
        match = re.fullmatch(r"([0-9a-fA-F]{64}) [ *](.+)", line)
        check(match and match[2] in names and match[2] not in found, "invalid backup manifest")
        check(sha(path.parent / match[2]) == match[1].lower(), "backup checksum mismatch")
        found.add(match[2])
    check(found == names, "incomplete backup manifest")


def backups(work, record, gpt):
    source_digest = backup_inventory.verify(work, record, gpt)
    original = work / "original"
    check((original / "device.txt").read_text("ascii").strip() == record["serial"],
          "wrong backup device")
    expected = []
    for n, name in [("8", "boot"), ("21", "cache"), ("22", "system"), ("23", "userdata")]:
        start, size = record["parts"][n]
        expected.append(f"{name} p{n} {start} {size}")
    check((original / "restore.map").read_text("ascii").splitlines() == expected,
          "backup map differs from the original inventory")
    files = {"device.txt", "restore.map"}
    for n in ("5", "6", "8", "18", "22"):
        name = "p" + n + ".img"
        check((original / name).stat().st_size == 512 * record["parts"][n][1],
              "wrong partition backup length")
        files.add(name)
    manifest(original / "images.sha256", files)
    twrp = original / "pre_rom"
    segments = {p.name for p in twrp.iterdir() if re.fullmatch(r".+\.win[0-9]*", p.name)}
    check({p.name[:-5] for p in twrp.glob("*.sha2")} == segments, "incomplete SDB set")
    for label in ("boot", "system", "data"):
        check(any(s.startswith(label + ".") for s in segments), "missing SDB component")
    manifests = [original / "images.sha256"]
    for name in sorted(segments):
        manifest(twrp / (name + ".sha2"), {name})
        manifests.append(twrp / (name + ".sha2"))
    if gpt:
        check((original / "gpt_primary.bin").stat().st_size == 17408
              and (original / "gpt_tail.bin").stat().st_size == 16896, "wrong GPT backup lengths")
        manifest(original / "gpt.sha256",
                 {"gpt_sgdisk.bak", "original.table", "gpt_primary.bin", "gpt_tail.bin"})
        manifests.append(original / "gpt.sha256")
    return identity.digest((source_digest + "".join(sha(p) for p in manifests)).encode("ascii"))


def misc_backup(work, key):
    name = key + ".before.bin"
    source = work / name
    other = Path(os.environ["HDX_MISC_COPY"]).resolve(strict=True) / name
    request = b"boot-recovery".ljust(64, b"\0") + b"recovery\n"
    clear = bytes(2048)
    allowed = (clear,) if key.endswith(".enter") else (clear, request.ljust(2048, b"\0"))
    check(source.stat().st_size == 2048 and source.read_bytes() in allowed
          and not source.samefile(other) and sha(source) == sha(other),
          "missing, unexpected or mismatched pre-action misc backup")


def guard(work, rows, action, key, detail=None):
    if action not in ("begin", "verify") or (action == "begin" and key == "00"):
        return
    record = identity.inventory(work)
    if key == "00":
        return
    check(rows["00"]["state"] == "verified", "finish stage 00 first")
    page = key.split(".")[0]
    if page in ("04a", "04b", "05", "06"):
        route = {"05": "04a", "06": "04b"}.get(page, page)
        check(route == record["route"], "wrong ROM route")
    if page == "01":
        check(record["start"] == "locked", "never unlock again")
        for prerequisite in ("downloads", "03.preflight"):
            check(rows.get(prerequisite, {}).get("state") == "verified", "missing " + prerequisite)
        if key == "01.isolation":
            check(rows["01"]["state"] == "in_progress", "begin 01 before confirming isolation")
        if key == "01" and action == "verify":
            check(all(rows.get(child, {}).get("state") == "verified"
                      for child in UNLOCK | {"01.isolation"}), "unfinished unlock checks")
    if page == "02":
        check(rows["downloads"]["state"] == "verified", "missing verified downloads")
        check(record["start"] in ("locked", "unlocked"), "unknown starting lock state")
        if record["start"] == "locked":
            check(rows["01"]["state"] == "verified", "missing verified 01 for locked start")
    if action == "verify":
        for opening, closing in (("05.ssh-open", "05.ssh-close"), ("06.tcp-open", "06.tcp-close")):
            if key == opening[:2] and rows.get(opening, {}).get("state") == "verified":
                check(rows.get(closing, {}).get("state") == "verified", "unverified listener closure")
        if key == "rollback":
            rows[key]["manifest_digest"] = backups(work, record, record["route"] == "04b")
        if key == "01.isolation":
            reply = input("Only this Fire through 01, all other Android and USB storage "
                          "disconnected. Operator only, type ONLY THIS FIRE: ")
            check(reply == "ONLY THIS FIRE", "physical isolation unconfirmed")
            rows[key]["operator"] = reply
        return
    if page in ("04a", "04b"):
        for required in ("02", "03", "rollback"):
            check(rows[required]["state"] == "verified", "missing " + required)
    if key in STEPS or key in READ_ONLY:
        return
    op = operation(key)
    check(op in BOUNDARIES, "unregistered action")
    check(rows[page]["state"] == ("verified" if page == "rollback" else "in_progress"),
          "wrong parent stage")
    check(not any(k != key and operation(k) in BOUNDARIES and v["state"] == "in_progress"
                  for k, v in rows.items()), "finish the preceding action first")
    if op in UNLOCK:
        isolated = rows.get("01.isolation", {})
        check(isolated.get("state") == "verified" and isolated.get("operator") == "ONLY THIS FIRE",
              "missing operator confirmation of physical isolation")
        previous = {"01.p6": "01.erase", "01.p18": "01.p6", "01.unlock": "01.p18"}
        if key in previous:
            check(rows.get(previous[key], {}).get("state") == "verified", "missing unlock prerequisite")
        code = work / "codes" / "unlock.code"
        other = Path(os.environ["HDX_CODE_BACKUP"]).resolve(strict=True) / "unlock.code"
        check(code.stat().st_size == 256 and not code.samefile(other) and
              (code.parent / "device.txt").read_text("ascii").strip() == record["serial"]
              and sha(code) == sha(other) == sha(code.parent / "run1") == sha(code.parent / "run2"),
              "missing or mismatched separate code backup")
    elif op in POSTINSTALL | TUNING | {"05.enter", "05.clear"}:
        check(rows[route]["state"] == "verified", "finish the selected ROM first")
        if op in {"05.ssh-open", "06.tcp-open"}:
            closing = {"05.ssh-open": "05.ssh-close", "06.tcp-open": "06.tcp-close"}[op]
            check(rows.get(closing, {}).get("state", "not_started") == "not_started",
                  "session closure checkpoint unavailable")
        if op in {"05.system-init-itable", "05.system-repair", "05.system-rw-recheck"}:
            post, _ = backup_inventory.load_inventory(work, record, "SDB")
            local = work / "before_repair"
            other = Path(os.environ["HDX_REPAIR_COPY"]).resolve(strict=True)
            for path in (local, other):
                backup_inventory.check_sdb(path, post["sdb"])
            check(not any((local / name).samefile(other / name) for name in post["sdb"]),
                  "repair backup must be separate")
    elif op != "02.enter":
        if key != "02.recovery":
            check(rows["rollback"]["state"] == "verified", "verify rollback first")
        actual = backups(work, record, key != "02.recovery" and record["route"] == "04b")
        if key != "02.recovery":
            check(rows["rollback"].get("manifest_digest") == actual,
                  "backup set changed since rollback verification")
    if op in MISC:
        misc_backup(work, key)
    if key in ("01.p6", "01.p18"):
        check(re.fullmatch(r"Harddisk(0|[1-9][0-9]*)", detail or ""), "live disk number required")
        challenge = "WRITE " + detail[8:] + " " + key.split(".")[1]
    else:
        challenge = "APPROVE " + key
    answer = input("Operator only. Confirm required originals and backups checked for this action. "
                   "Type " + challenge + ": ")
    check(answer == challenge, "no fresh approval")


def check(condition, message):
    if not condition:
        raise SystemExit("STOP: " + message)


def valid_id(key):
    return (isinstance(key, str) and (key in STEPS or key in READ_ONLY or operation(key) in BOUNDARIES)
            and re.fullmatch(r"[a-z0-9-]+(?:\.[a-z0-9-]+)*", key))


def update(rows, action, key=None, evidence=None):
    check(isinstance(rows, dict) and set(STEPS) <= rows.keys(), "incomplete state")
    for name, row in rows.items():
        check(valid_id(name) and isinstance(row, dict) and row.get("state") in STATES,
              "invalid checkpoint")
        if row["state"] == "verified":
            check(str(row.get("evidence") or "").strip(), "missing evidence")
    if action == "resume":
        for row in rows.values():
            if row["state"] == "in_progress":
                row.update(state="unknown", evidence="Interrupted. Inspect live state.")
        return
    check(key and valid_id(key), "invalid step_id")
    row = rows.setdefault(key, {"state": "not_started"})
    if action == "unknown":
        row.update(state="unknown", evidence=evidence or "Unexpected result")
        return
    check(all(item["state"] != "unknown" for item in rows.values()),
          "unknown state. Inspect the device without replaying any operation")
    if action == "begin":
        check(row["state"] == "not_started", "step already attempted")
        row.update(state="in_progress")
    elif action == "verify":
        check(row["state"] == "in_progress" and evidence and evidence.strip(),
              "need an active step and independent post-check evidence")
        check(not any(child.startswith(key + ".") and item["state"] == "in_progress"
                      for child, item in rows.items()), "unfinished child operation")
        row.update(state="verified", evidence=evidence)
    elif action == "require":
        check(evidence in STATES and row["state"] == evidence, "wrong step state")
    else:
        raise SystemExit("STOP: invalid action")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("work", type=Path)
    parser.add_argument("action", choices=("init", "begin", "verify", "unknown",
                                           "resume", "require"))
    parser.add_argument("step_id", nargs="?")
    parser.add_argument("evidence", nargs="?")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    work = args.work.resolve(strict=True)
    identity.owned(work)
    check(work.is_dir() and root != work and root not in work.parents
          and not str(work).startswith("\\\\"), "use a private local directory outside checkout")
    path = work / "state.json"
    pending = work / "state.pending"
    check(not path.is_symlink() and not pending.exists(), "inspect interrupted state update")
    if args.action == "init":
        rows = {key: {"state": "not_started"} for key in STEPS}
        with path.open("x", encoding="utf-8") as out:
            json.dump(rows, out, indent=2)
        return
    if args.action == "require":
        rows = json.loads(path.read_text(encoding="utf-8"))
        update(rows, args.action, args.step_id, args.evidence)
        return
    # Refusal or a failed backup check must not create a partial checkpoint.
    previous = path.read_bytes()
    rows = json.loads(previous)
    update(rows, args.action, args.step_id, args.evidence)
    guard(work, rows, args.action, args.step_id, args.evidence)
    with pending.open("x", encoding="utf-8") as out:
        check(path.read_bytes() == previous, "concurrent checkpoint change")
        identity.owned(work)
        json.dump(rows, out, indent=2)
        out.flush()
        os.fsync(out.fileno())
    pending.replace(path)
    if args.action == "resume":
        print(json.dumps(rows, indent=2))
        check(all(row["state"] != "unknown" for row in rows.values()),
              "inspect current mode, identity, layout and readbacks. No automatic retry")


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, ValueError, EOFError) as exc:
        raise SystemExit("STOP: checkpoint failed: " + str(exc)) from None
