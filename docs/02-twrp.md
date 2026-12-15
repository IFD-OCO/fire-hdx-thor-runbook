---
step_id: '02'
requires: ["00","downloads"]
destructive: true
manual_gate: true
verify: ["one recovery transport","thor uid 0 and pinned TWRP","exact p5 contents for the intended transition"]
on_unknown: stop
---

# 02 • Enter, verify and leave TWRP

**[Rollback limits](rollback.md)** — Keep the prior 2048-byte misc image and backup A of p18. Clearing the BCB and booting 14.1 was observed. Restoring arbitrary p5 bytes or the former recovery is Unverified.

## Preconditions

Require [green unlock confirmation](01-unlock.md) with verified `01` or an already unlocked tablet covered by a [combination row](../AGENTS.md#verified-combinations). In the same Git Bash session:

```bash
source scripts/recovery.sh
"$ADB" devices -l
```

Expect no ADB row in fastboot or a single pinned tablet in Android/recovery. Create these two local files once per workspace. Inspect existing files before resuming.

```bash
python - "$HDX_WORK" <<'PY'
import pathlib, sys
d = pathlib.Path(sys.argv[1])
b = bytearray(2048)
b[:13] = b"boot-recovery"
b[64:73] = b"recovery\n"
for name, data in [("enter.bin", b), ("clear.bin", bytes(2048))]:
    with (d / name).open("xb") as f:
        f.write(data)
PY
```

Before **each** p5 action, including when linked from another page, use a fresh per-attempt directory on separate media for `HDX_MISC_COPY`. Create it once and retain it. Run `save_misc` with that action's ID **before** requesting approval. The helper saves 2048 bytes and checks both copies. The checkpoint checks the prior message and copies. The write helper requires that approved ID and compares live bytes again. Stop on any discrepancy.

```bash
export HDX_MISC_COPY='<PRIVATE_MISC_BACKUP_DIRECTORY>'
mkdir "$HDX_MISC_COPY"
```

## Commands

### A. First entry or normal return

> HUMAN ACTION REQUIRED: From power off hold Power and Volume Up through the Kindle Fire logo for another 3–5 seconds. Confirm the recovery UI. If prompted, allow only the changes needed for the chosen stage.

```bash
a get-state
r 'getprop ro.twrp.version; getprop ro.product.device; id -u'
recovery
part 5 4
part 18 20480
r 'ls -l /dev/block/platform/*/by-name'
```

Verify `misc→p5`, `aboot→p6`, `boot→p8`, `recovery→p18`, `cache→p21`, `system→p22`, `userdata→p23`. Save [backups](rollback.md) before any ROM wipe or replacement recovery. Match the planned first version from 00 (`installed323` or `dump323` → 3.2.3-1, `public350` → 3.5.0_9-0). Stop on a mismatch. Start `rollback` and complete set A here. Skip B if already in recovery. Skip C unless upgrading 3.2.3-1 for Mjölnir. For 04b complete set B in 3.5.0_9-0 after C or direct entry. Verify the single `rollback` checkpoint only after all required sets pass. Check p5 and record its exact state before finishing 02.

### B. Fallback only from a rooted, unlocked Android with known TWRP

On 16.0, `adb reboot recovery` and the button method both returned to Android. First verify the target and ADB root. This is **not** an entry method from locked Fire OS.

```bash
a root
```

After `a get-state` returns `device` and root is available:

```bash
one_thor device
r 'ls -l /dev/block/platform/*/by-name/misc'
part 5 4
save_misc 02.enter
```

> HUMAN ACTION REQUIRED: Approve only `02.enter` on p5. Replace the clear message with a recovery request. Preserve the old bytes. Full undo is Unverified. Require exact 2048-byte comparison before the requested recovery reboot.

```bash
python -B scripts/state.py "$HDX_WORK" begin 02.enter
misc enter 02.enter
a exec-out 'cat /dev/block/mmcblk0p5' | cmp - "$HDX_WORK/enter.bin"
python -B scripts/state.py "$HDX_WORK" verify 02.enter 'Exact recovery request read back on p5'
a reboot
```

Repeat A's checks when the state becomes `recovery`. The helper preserves old bytes on the PC and rejects unknown contents. Do not use `printf | dd` or `conv=` on this ROM.

### C. Upgrade an existing 3.2.3-1 for Mjölnir only

Use the completed [03 preflight](03-choose-rom.md) to verify the public recovery first. Have an off-device p18 copy. Confirm the recovery partition is unmounted and the model and name map still match A.

> HUMAN ACTION REQUIRED: Confirm replacement of recovery and that the old recovery image was saved. This exact replacement command sequence is Unverified.

```bash
recovery
part 18 20480
idle 18 recovery
img="$HDX_WORK/bin/thor-twrp-3.5.0_9-0.img"
test "$(wc -c < "$img")" -eq 9748480
echo "39271cac231ee0fc9396f1a0d62f4f1211bb9faf27f7af25a82ce6de9bf8ad92 *$img" | sha256sum -c -
a push "$img" /tmp/recovery.img
same_md5 "$img" /tmp/recovery.img
part 18 20480
```

> HUMAN ACTION REQUIRED: Approve only `02.recovery`. Overwriting the p18 prefix loses the previous recovery. Restore from the saved p18 is Unverified. Require RECOVERY_OK and exact comparison before reboot.

```bash
recovery
idle 18 recovery
r 'dd if=/tmp/recovery.img of=/dev/block/mmcblk0p18 bs=512 count=19040 && sync && echo RECOVERY_OK' | grep -Fx RECOVERY_OK
a exec-out 'dd if=/dev/block/mmcblk0p18 bs=512 count=19040 2>/dev/null' | cmp - "$img"
a reboot recovery
```

Repeat only the live identity, name map and size checks in A. Require `3.5.0_9-0` after this upgrade. Keep set A unchanged and verify `02.recovery` before making set B. Do not substitute `3.5.0_9-1`.

### D. Before returning to Android

Clear a pending BCB **while ADB is still authorized**, preferably before wiping data. Recheck immediately before a normal reboot. Only reboot once a bootable system and boot image have been verified. Skip the reboot here if another stage owns that transition.

Use `02.clear` for a standalone return during 02 after `rollback` is verified. For a linked gate use the caller's ID throughout, including `04a.clear-before`, `04a.clear-after`, `04b.clear`, `05.clear` or `rollback.clear`. Run the sequence **once** on the calling page if shown there. For a later 05 entry through B use `05.enter` throughout B.

```bash
save_misc 02.clear
```

> HUMAN ACTION REQUIRED: Approve only this p5 clear. It removes the recovery request. Keep the saved prior bytes. Verify all 2048 bytes are zero. Restoring arbitrary prior contents is Unverified.

```bash
python -B scripts/state.py "$HDX_WORK" begin 02.clear
recovery
misc clear 02.clear
a exec-out 'cat /dev/block/mmcblk0p5' | cmp - "$HDX_WORK/clear.bin"
python -B scripts/state.py "$HDX_WORK" verify 02.clear 'All 2048 bytes read back as zero'
```

## Expected output

One `recovery` row, thor, uid 0, and version `3.2.3-1` (14.1 reference) or `3.5.0_9-0` (Mjölnir reference, approved near-match only for 14.1). A successful comparison is silent. A write must also print its success marker. Before a normal reboot p5 must contain exactly 2048 zero bytes.

## If it fails

See [recovery failures](known-failures.md#recovery). ADB authorization can disappear after wiping data. Unexpected p5 contents, wrong geometry or a mismatching readback mean stop. Do not issue a normal reboot as a test.

## Verified status

2026-12-12 to 13 • Rooted BCB entry worked on the first tablet. The second reached TWRP after unlock and used 3.5.0_9-0 for repartitioning. **Unverified:** exact upgrade sequence, button-only re-entry after repartition, and this edition's guarded BCB helper.
