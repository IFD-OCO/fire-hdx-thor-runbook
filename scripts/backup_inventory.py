"""Capture a private source inventory in recovery before transferring backups."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

import identity


PARTS = {"p5.img": ("5", "misc"), "p6.img": ("6", "aboot"),
         "p8.img": ("8", "boot"), "p18.img": ("18", "recovery"),
         "p22.img": ("22", "system")}
GPT = {"gpt_sgdisk.bak": None, "original.table": None,
       "gpt_primary.bin": 17408, "gpt_tail.bin": 16896}
NAME = re.compile(r"[A-Za-z0-9_.-]+")
SEGMENT = re.compile(r".+\.win(?:[0-9]{3})?")
SOURCE = re.compile(r"/data/media/0/TWRP/BACKUPS/[A-Za-z0-9_-]+/[A-Za-z0-9_-]+")
HASH = re.compile(r"[0-9a-f]{64}")

HASH_FUNCTION = r"""set -e
hash_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum < "$1"
  else
    busybox sha256sum < "$1"
  fi
}
record_file() {
  [ -f "$2" ] && [ ! -L "$2" ] || exit 1
  printf '%s\n' "$1"
  wc -c < "$2"
  hash_file "$2"
}
"""


def recovery_check():
    subprocess.run([sys.executable, "-B", str(Path(identity.__file__)),
                    "check", "recovery"], check=True)


def read_source(serial, body):
    # Raw system hashing can take several minutes on the tablet.
    result = subprocess.run([os.environ.get("ADB", "adb.exe"), "-s", serial,
                             "shell", HASH_FUNCTION + body + "\nprintf 'END\\n'"],
                            capture_output=True, check=True, timeout=1800)
    identity.need(not result.stderr.strip(), "unexpected source inventory diagnostics")
    lines = result.stdout.decode("ascii").replace("\r", "").splitlines()
    identity.need(lines and lines[-1] == "END" and (len(lines) - 1) % 3 == 0,
                  "incomplete source inventory")
    entries = {}
    for name, count, digest in zip(lines[0:-1:3], lines[1:-1:3], lines[2:-1:3]):
        values = digest.strip().split()
        identity.need(name not in entries and re.fullmatch(r"0|[1-9][0-9]*", count.strip())
                      and len(values) == 2 and values[1] == "-" and HASH.fullmatch(values[0]),
                      "invalid source inventory entry")
        entries[name] = [int(count), values[0]]
    return entries


def sdb_source(serial, source):
    identity.need(SOURCE.fullmatch(source), "confirm the exact TWRP backup source path")
    return read_source(serial, f"""cd {source}
for file in * .[!.]* ..?*; do
  if [ -e "$file" ] || [ -L "$file" ]; then
    record_file "$file" "./$file"
  fi
done""")


def raw_source(serial, record):
    commands = []
    for name, (number, label) in PARTS.items():
        device = f"/dev/block/mmcblk0p{number}"
        sectors = record["parts"][number][1]
        commands.append(f"""[ "$(readlink -f /dev/block/platform/*/by-name/{label})" = {device} ]
[ "$(cat /sys/block/mmcblk0/mmcblk0p{number}/size)" = {sectors} ]
[ -b {device} ]
printf '%s\\n' {name} {512 * sectors}
hash_file {device}""")
    return read_source(serial, "\n".join(commands))


def validate_entry(entry, minimum=1):
    identity.need(isinstance(entry, list) and len(entry) == 2 and
                  type(entry[0]) is int and entry[0] >= minimum and isinstance(entry[1], str)
                  and HASH.fullmatch(entry[1]), "invalid captured byte count or SHA-256")


def validate_sdb(sdb):
    identity.need(isinstance(sdb, dict) and all(NAME.fullmatch(name)
                  and not name.startswith(".") and not name.endswith(".") for name in sdb),
                  "unexpected TWRP source name")
    segments = {name for name in sdb if SEGMENT.fullmatch(name)}
    identity.need(segments and {name[:-5] for name in sdb if name.endswith(".sha2")} == segments,
                  "TWRP source segments and sidecars differ")
    for label in ("boot", "system", "data"):
        identity.need(any(name.startswith(label + ".") for name in segments),
                      "missing TWRP source component " + label)
    for stem in {name.split(".win")[0] for name in segments}:
        base = stem + ".win"
        pieces = sorted(name for name in segments if name.startswith(base))
        identity.need(pieces == [base] or pieces == [f"{base}{i:03}" for i in range(len(pieces))],
                      "non-contiguous TWRP source segments")
    for name, entry in sdb.items():
        validate_entry(entry, 1 if name in segments or name.endswith(".sha2") else 0)


def validate_inventory(payload, record, group):
    identity.need(isinstance(payload, dict) and payload.get("serial") == record["serial"],
                  "wrong source inventory tablet")
    if group == "SDB":
        identity.need(set(payload) == {"serial", "sdb"}, "incomplete SDB source inventory")
        validate_sdb(payload["sdb"])
        return
    if group == "A":
        identity.need(set(payload) == {"serial", "sdb", "raw"}, "incomplete source inventory A")
        validate_sdb(payload["sdb"])
        expected = {name: 512 * record["parts"][n][1] for name, (n, _) in PARTS.items()}
        entries = payload["raw"]
    else:
        identity.need(set(payload) == {"serial", "gpt"}, "incomplete source inventory B")
        expected = GPT
        entries = payload["gpt"]
    identity.need(isinstance(entries, dict) and entries.keys() == expected.keys(),
                  "backup source filenames differ")
    for name, size in expected.items():
        entry = entries[name]
        validate_entry(entry)
        identity.need(size is None or size == entry[0], "backup source size differs for " + name)


def save_inventory(work, group, payload):
    _, lock = identity.owned(work)
    path = work / ("source-" + group + ".json")
    data = json.dumps(payload, sort_keys=True, indent=2).encode("ascii")
    with path.open("xb") as out:
        out.write(data)
        out.flush()
        os.fsync(out.fileno())
    with (lock / ("source-" + group + ".sha256")).open("x", encoding="ascii") as out:
        out.write(identity.digest(data))


def load_inventory(work, record, group):
    _, lock = identity.owned(work)
    path = work / ("source-" + group + ".json")
    marker = lock / ("source-" + group + ".sha256")
    identity.need(path.is_file() and not path.is_symlink() and marker.is_file()
                  and not marker.is_symlink(), "missing captured source inventory " + group)
    data = path.read_bytes()
    digest = identity.digest(data)
    identity.need(digest == marker.read_text("ascii"), "source inventory changed")
    payload = json.loads(data)
    validate_inventory(payload, record, group)
    return payload, digest


def sha(path):
    with path.open("rb") as stream:
        h = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def check_files(directory, entries):
    identity.need(directory.is_dir() and not directory.is_symlink(),
                  "missing backup directory")
    for name, (size, digest) in entries.items():
        path = directory / name
        identity.need(path.is_file() and not path.is_symlink() and path.stat().st_size == size,
                      "missing or wrong-length backup " + name)
        identity.need(sha(path) == digest, "backup differs from captured source " + name)


def check_sdb(twrp, sdb):
    check_files(twrp, sdb)
    identity.need({p.name for p in twrp.iterdir()} == sdb.keys(),
                  "TWRP copy has a different file set")
    for name, (_, digest) in sdb.items():
        if SEGMENT.fullmatch(name):
            sidecar = (twrp / (name + ".sha2")).read_text("ascii").splitlines()
            identity.need(len(sidecar) == 1 and re.fullmatch(r"([0-9a-fA-F]{64}) [ *]"
                          + re.escape(name), sidecar[0]) and sidecar[0][:64].lower() == digest,
                          "TWRP sidecar differs from captured segment " + name)


def check_copy(directory, record, a, b=None):
    check_sdb(directory / "pre_rom", a["sdb"])
    check_files(directory, a["raw"])
    if b:
        check_files(directory, b["gpt"])
    expected_map = []
    for number, label in (("8", "boot"), ("21", "cache"), ("22", "system"), ("23", "userdata")):
        start, size = record["parts"][number]
        expected_map.append(f"{label} p{number} {start} {size}")
    for name, expected in (("device.txt", [record["serial"]]), ("restore.map", expected_map)):
        path = directory / name
        identity.need(path.is_file() and not path.is_symlink()
                      and path.read_text("ascii").splitlines() == expected,
                      "backup identity or partition map differs")


def verify(work, record, gpt):
    a, digest_a = load_inventory(work, record, "A")
    b, digest_b = load_inventory(work, record, "B") if gpt else (None, "")
    original = work / "original"
    other = Path(os.environ.get("HDX_ORIGINAL_COPY", ""))
    identity.need(os.environ.get("HDX_ORIGINAL_COPY") and other.is_absolute()
                  and other.is_dir() and original.is_dir() and not original.samefile(other),
                  "set HDX_ORIGINAL_COPY to the original directory on separate media")
    check_copy(original, record, a, b)
    check_copy(other, record, a, b)
    names = ["device.txt", "restore.map", *a["raw"]]
    if b:
        names.extend(b["gpt"])
    names.extend("pre_rom/" + name for name in a["sdb"])
    identity.need(not any((original / name).samefile(other / name) for name in names),
                  "a separate backup file points to the primary copy")
    return identity.digest((digest_a + digest_b).encode("ascii"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("capture", "check", "check-device"))
    parser.add_argument("group", choices=("A", "B", "SDB"))
    parser.add_argument("path", nargs="?")
    args = parser.parse_args()
    work, serial, _, _ = identity.context()
    record = identity.inventory(work)
    if args.group == "SDB":
        identity.need(args.action in ("capture", "check") and args.path
                      and record["route"] == "04a", "invalid post-install source inventory plan")
        if args.action == "capture":
            identity.need(args.path.endswith("/before_repair")
                          and not (work / "source-SDB.json").exists(),
                          "confirm the unused before_repair source")
            rows = json.loads((work / "state.json").read_text("utf-8"))
            identity.need(rows["05"]["state"] == "in_progress", "begin 05 first")
            recovery_check()
            sdb = sdb_source(serial, args.path)
            validate_sdb(sdb)
            recovery_check()
            save_inventory(work, "SDB", {"serial": serial, "sdb": sdb})
        else:
            post, _ = load_inventory(work, record, "SDB")
            check_sdb(Path(args.path), post["sdb"])
        print("BACKUP_SOURCE_OK")
        return
    if args.action == "capture":
        rows = json.loads((work / "state.json").read_text("utf-8"))
        identity.need(rows["rollback"]["state"] == "in_progress", "begin rollback capture first")
        identity.need(not (work / ("source-" + args.group + ".json")).exists(),
                      "source inventory already captured")
        recovery_check()
        if args.group == "A":
            identity.need(args.path and args.path.endswith("/pre_rom"), "confirm the pre_rom path")
            identity.need(not any(os.path.lexists(work / "original" / name)
                                  for name in ("pre_rom", *PARTS)),
                          "capture the originals before starting any transfer")
            payload = {"serial": serial, "sdb": sdb_source(serial, args.path),
                       "raw": raw_source(serial, record)}
        else:
            identity.need(not args.path and record["route"] == "04b", "wrong GPT capture plan")
            identity.need(not any(os.path.lexists(work / "original" / name) for name in GPT),
                          "capture the GPT originals before starting any transfer")
            a, _ = load_inventory(work, record, "A")
            check_copy(work / "original", record, a)
            payload = {"serial": serial, "gpt": read_source(serial, "\n".join(
                f"record_file {name} /tmp/{name}" for name in GPT))}
        recovery_check()
        validate_inventory(payload, record, args.group)
        save_inventory(work, args.group, payload)
    elif args.action == "check-device":
        identity.need(args.group == "A" and args.path and args.path.endswith("/pre_rom"),
                      "confirm the pre_rom path")
        a, _ = load_inventory(work, record, "A")
        recovery_check()
        identity.need(sdb_source(serial, args.path) == a["sdb"],
                      "on-device restore set differs from captured source")
        recovery_check()
    elif args.path:
        a, _ = load_inventory(work, record, "A")
        b, _ = load_inventory(work, record, "B") if args.group == "B" else (None, "")
        check_copy(Path(args.path), record, a, b)
    else:
        verify(work, record, args.group == "B")
    print("BACKUP_SOURCE_OK")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        raise SystemExit("STOP: source inventory failed: " + str(exc)) from None
