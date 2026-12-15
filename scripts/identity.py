"""Local Windows session ownership and read-only USB identity checks."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess


def need(ok, reason):
    if not ok:
        raise SystemExit("STOP: " + reason)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def context():
    serial = os.environ.get("ANDROID_SERIAL", "")
    token = os.environ.get("HDX_SESSION", "")
    need(os.name == "nt" and re.fullmatch("[A-Za-z0-9]+", serial)
         and re.fullmatch("[a-f0-9]{32}", token), "Windows, pinned serial and private session required")
    work = Path(os.environ["HDX_WORK"]).resolve(strict=True)
    root = Path(__file__).resolve().parents[1]
    need(work.is_dir() and root != work and root not in work.parents
         and not str(work).startswith("\\\\"), "private work directory required")
    locks = Path(os.environ["ProgramData"]) / "HDX-runbook-locks"
    lock = locks / digest(serial.upper().encode())
    owner = digest((token + "\n" + str(work) + "\n" + serial).encode())
    return work, serial, lock, owner


def acquire(lock, owner, serial, mode, start):
    need(mode and start and (start != "locked" or mode == "device"), "missing or invalid entry mode")
    need(not lock.exists(), "existing lock. Stop for supervised review")
    # Qualify the pinned tablet read-only before creating any lock.
    first = live(serial, mode)
    stock(first, start)
    if start == "locked":
        need(adb("-s", serial, "shell", "getprop ro.product.model") == "KFTHWI",
             "unsupported stock model")
    transport(serial, mode)
    lock.parent.mkdir(exist_ok=True)
    try:
        lock.mkdir()
    except FileExistsError:
        raise SystemExit("STOP: active or stale device lock. Ask the operator for recovery review.")
    with (lock / "owner").open("x", encoding="ascii") as out:
        out.write(owner)
    with (lock / "initial.json").open("x", encoding="ascii") as out:
        json.dump(dict(mode=mode, start=start, device=first), out)


def owned(work):
    directory, serial, lock, owner = context()
    need(work == directory and (lock / "owner").read_text("ascii") == owner,
         "session does not own this tablet and workspace")
    return serial, lock


def inventory(work):
    serial, lock = owned(work)
    data = (work / "inventory.json").read_bytes()
    need(digest(data) == (lock / "inventory.sha256").read_text("ascii"),
         "stage 00 inventory changed")
    record = json.loads(data)
    need(record["serial"] == serial, "wrong serial")
    return record


def adb(*args):
    result = subprocess.run([os.environ.get("ADB", "adb.exe"), *args],
                            capture_output=True, check=True, timeout=60)
    need(not result.stderr.strip(), "unexpected ADB diagnostics")
    return result.stdout.decode("ascii").replace("\r", "").rstrip("\n")


def transport(serial, mode):
    rows = adb("devices").splitlines()
    need(len(rows) == 2 and rows[0].strip() == "List of devices attached"
         and rows[1].split() == [serial, mode] and adb("-d", "get-serialno") == serial,
         "expected one pinned USB transport in the requested mode")


# Use one shell invocation and a final sentinel even on old adbd without exit status.
READ = """set -e
getprop ro.product.device
getprop ro.serialno
cd /sys/block/mmcblk0
cat device/manfid device/serial queue/logical_block_size size
for p in mmcblk0p*; do
  echo "$p"
  cat "$p/start" "$p/size"
done
echo END"""


def parse(output, serial):
    fields = output.splitlines()
    need(len(fields) == 76 and fields[:2] == ["thor", serial] and fields[-1] == "END"
         and re.fullmatch("0x[0-9a-f]{6}", fields[2])
         and re.fullmatch("0x[0-9a-f]{8}", fields[3]) and fields[4] == "512"
         and fields[5].isdigit(), "missing or malformed device identity or geometry")
    parts = {}
    for i in range(6, 75, 3):
        name, start, size = fields[i:i+3]
        need(re.fullmatch(r"mmcblk0p[1-9][0-9]?", name) and start.isdigit() and size.isdigit(),
             "bad partition record")
        parts[name[8:]] = [int(start), int(size)]
    need(set(parts) == {str(n) for n in range(1, 24)}, "unexpected partition set")
    end = 34
    for start, size in sorted(parts.values()):
        need(start >= end and size > 0, "overlap or invalid partition")
        end = start + size
    need(end == int(fields[5]) - 33, "unexpected last usable sector")
    return dict(serial=serial, manfid=fields[2], emmc=fields[3], sectors=int(fields[5]), parts=parts)


def live(serial, mode):
    transport(serial, mode)
    data = parse(adb("-s", serial, "shell", READ), serial)
    transport(serial, mode)
    return data


def stock(data, start):
    parts = data["parts"]
    need(all(parts[n][1] == size for n, size in [("5", 4), ("6", 4096), ("18", 20480)])
         and parts["21"] == [1613824, 2097152] and parts["22"] == [3710976, 2555904]
         and parts["23"] == [6266880, data["sectors"] - 6266880 - 33],
         "unrecognized original layout")
    if start == "locked":
        need(data["sectors"] == 122142720, "unknown bulk geometry")


def compare(data, saved, resized):
    expected = {k: saved[k] for k in ("serial", "manfid", "emmc", "sectors", "parts")}
    if resized:
        need(saved["route"] == "04b" and saved["sectors"] == 122142720, "wrong resize route")
        expected["parts"] = dict(saved["parts"], **{"22": [3710976, 7340032],
                                                    "23": [11051008, 111091679]})
    need(data == expected, "identity or partition map differs from stage 00")


def version(command, pattern):
    output = subprocess.run(command, capture_output=True, check=True, timeout=20).stdout
    matches = re.findall(pattern, output.decode("ascii", "replace"), re.MULTILINE)
    need(len(matches) == 1, "unknown or ambiguous tool version")
    return matches[0]


def classify(args, pc, adb_version, fastboot=None, fire=None, build=None):
    exact = pc == "10.0.26300.10253" and adb_version == ("1.0.41", "37.0.3-16887417")
    if args.start == "locked":
        need(re.fullmatch(r"4\.5\.5\.[0-9]+", fire) and build,
             "unsupported stock firmware or unknown build")
        exact = (exact and args.recovery == "dump323" and args.route == "04b"
                 and fire == "4.5.5.3" and build == "13.4.5.5_user_455006820"
                 and fastboot == "37.0.3-16887417")
    return "verified" if exact else "near-match"


def evidence(args, serial):
    pc = version(["cmd.exe", "/d", "/c", "ver"], r"\b(\d+\.\d+\.\d+\.\d+)\b")
    adb_version = version([os.environ.get("ADB", "adb.exe"), "version"],
                          r"^Android Debug Bridge version ([\d.]+)\r*\nVersion ([\d.]+-\d+)\b")
    result = dict(pc=pc, adb_version=adb_version)
    if args.start == "locked":
        need(adb("-s", serial, "shell", "getprop ro.product.model") == "KFTHWI",
             "unsupported stock model")
        result["fastboot"] = version(["fastboot.exe", "--version"],
                                     r"^fastboot version ([\d.]+-\d+)\b")
        result["fire"] = input("Fire OS version confirmed in Settings: ").strip()
        result["build"] = input("Exact Fire OS build from the stage 00 readings: ").strip()
    classification = classify(args, **result)
    need(args.tier == classification, "plan does not match the observed class: " + classification)
    return result


def capture(args, work, serial, lock):
    need(args.mode and args.start and args.route and args.recovery and args.tier, "missing plan")
    if args.start == "locked":
        need(args.mode == "device" and args.recovery != "installed323", "invalid locked start")
    else:
        need(args.route == "04a" and args.recovery == "installed323", "unknown unlocked route")
    if args.recovery == "public350" or (args.start == "locked" and args.route == "04a"):
        need(args.tier == "near-match", "unverified initial recovery or combined route")
    data = live(serial, args.mode)
    first = json.loads((lock / "initial.json").read_text("ascii"))
    need(first == dict(mode=args.mode, start=args.start, device=data),
         "changed target or plan since initial read. Stop for supervised review")
    stock(data, args.start)
    data["versions"] = evidence(args, serial)
    # Unrooted stock needs no /dev/block access. Preserve a GUID if sysfs exposes one.
    uevent = adb("-s", serial, "shell",
                 "p=/sys/block/mmcblk0/mmcblk0p8/uevent; "
                 'if [ -r "$p" ]; then cat "$p" || exit 1; fi; echo END')
    lines = uevent.splitlines()
    need(lines and lines[-1] == "END", "incomplete optional GUID probe")
    ids = [row[9:] for row in lines if row.startswith("PARTUUID=")]
    if ids:
        import uuid
        need(len(ids) == 1 and uuid.UUID(ids[0]).int != 0, "invalid boot partition UUID")
        data["boot_uuid"] = str(uuid.UUID(ids[0]))
    if args.tier == "near-match":
        print("Unverified plan:", args.route, args.recovery, data["versions"])
        need(input("Unverified combination. Operator only, type APPROVE NEAR-MATCH: ")
             == "APPROVE NEAR-MATCH", "unverified combination declined")
    compare(live(serial, args.mode), data, False)
    data.update(start=args.start, route=args.route, recovery=args.recovery, tier=args.tier)
    path = work / "inventory.json"
    with path.open("x", encoding="ascii") as out:
        json.dump(data, out, indent=2)
    with (lock / "inventory.sha256").open("x", encoding="ascii") as out:
        out.write(digest(path.read_bytes()))
    with (work / "boot.sectors").open("x", encoding="ascii", newline="\n") as out:
        out.write(str(data["parts"]["8"][1]) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["acquire", "capture", "check", "bound", "release"])
    for key, choices in [("mode", ["device", "recovery"]), ("start", ["locked", "unlocked"]),
                         ("route", ["04a", "04b"]), ("recovery", ["installed323", "dump323", "public350"]),
                         ("tier", ["verified", "near-match"])]:
        parser.add_argument(key, choices=choices, nargs="?")
    args = parser.parse_args()
    work, serial, lock, owner = context()
    if args.action == "acquire":
        acquire(lock, owner, serial, args.mode, args.start)
        return
    owned(work)
    need(not (work / "state.pending").exists(), "interrupted checkpoint")
    rows = json.loads((work / "state.json").read_text(encoding="utf-8"))
    need(not any(row["state"] == "unknown" for row in rows.values()), "unresolved checkpoint")
    if args.action == "capture":
        need(rows["00"]["state"] == "in_progress", "begin identification first")
        capture(args, work, serial, lock)
        return
    saved = inventory(work)
    if args.action == "bound":
        return
    if args.action == "release":
        need(rows["00"]["state"] == "verified" and all(
            r["state"] in ("verified", "not_started") for r in rows.values()), "session unfinished")
        need(input("All operations finished and checked? Operator only, type RELEASE: ") == "RELEASE",
             "lock retained")
        lock.rename(lock.with_name(lock.name + ".closed." + owner))
        return
    need(args.mode, "missing transport mode")
    compare(live(serial, args.mode), saved, rows.get("04b.repart", {}).get("state") == "verified")
    if args.mode == "recovery":
        upgraded = rows.get("02.recovery", {}).get("state") in ("in_progress", "verified")
        expected = "3.5.0_9-0" if saved["recovery"] == "public350" else "3.2.3-1"
        allowed = {expected}
        if saved["route"] == "04b" and upgraded:
            allowed = {"3.5.0_9-0"}
            if rows["02.recovery"]["state"] == "in_progress":
                allowed.add(expected)
        need(adb("-s", serial, "shell", "getprop ro.twrp.version") in allowed,
             "recovery differs from the stage 00 plan")
    need((work / "boot.sectors").read_text("ascii").strip() == str(saved["parts"]["8"][1]),
         "boot size record changed")
    print("IDENTITY_OK")


if __name__ == "__main__":
    main()
