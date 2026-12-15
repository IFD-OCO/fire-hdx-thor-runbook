---
step_id: '04b'
requires: ["02","03","rollback"]
destructive: true
manual_gate: true
verify: ["clean GPT and exact live layout","system and boot readbacks","zeroed misc","boot complete on 23.2-20261209-UNOFFICIAL-thor"]
on_unknown: stop
---

# 04b • Mjölnir 1.0 on the recorded 64 GB layout

**[Rollback limits](rollback.md)** — Prior GPT, boot, system, data and media require backups A and B plus separate user exports. Returning to the stock layout and recovering data are Unverified.

## Preconditions

Require the fixed [release assets](downloads.md) and the independent expansion check below. The expanded image has no historical SHA-256 pin. Its source is the exact SHA-256-pinned ZIP. Save the derived SHA-256 for later transfer checks.

This route destroys userdata **including internal storage** and cache. Use [02](02-twrp.md), [03](03-choose-rom.md) and [backup sets A and B](rollback.md) under the verified `rollback` checkpoint. Never run the supplied ZIP installer, the release flasher or a generic layout script. The historical thor layout used 512-byte sectors.

| Partition | Original inclusive sectors | New inclusive sectors |
| --- | --- | --- |
| p21 cache | 1613824–3710975 | unchanged, 1 GiB |
| p22 system | 3710976–6266879 | 3710976–11051007, 3.5 GiB |
| p23 userdata | 6266880–122142686 | 11051008–122142686 |

```bash
source scripts/recovery.sh
O="$HDX_WORK/original"
recovery
test "$(r 'getprop ro.twrp.version')" = 3.5.0_9-0
test "$(r 'getprop ro.serialno')" = "$ANDROID_SERIAL"
test "$(r 'cat /sys/block/mmcblk0/size')" = 122142720
part 21 2097152 1613824
part 22 2555904 3710976
part 23 115875807 6266880
part 8 "$(cat "$HDX_WORK/boot.sectors")"
r 'ls -l /dev/block/platform/*/by-name; sgdisk --print /dev/block/mmcblk0'
r 'for t in sgdisk cmp awk grep nohup setsid mke2fs e2fsck md5sum tail; do command -v "$t"; done'
command -v simg2img unzip
```

Expect exactly 23 entries, the [02 mapping](02-twrp.md), all listed tools and TWRP 3.5.0_9-0. The total sector count is inferred from the recorded last usable sector and 33-sector backup GPT. Stop on **any** difference. The author's 128 MiB cache layout differs from this verified 1 GiB cache route.

## Commands

### 1. Expand and verify on the PC first

Use the three SHA-256-verified assets from 03. Inspect the ZIP for a single root-level `system.img` and the special boot image. Reject any unexpected paths. Ensure sufficient host space for both sparse and raw images.

```bash
(
  cd "$HDX_WORK"
  test ! -e system.img
  test ! -e system_raw.img
  unzip Mjolnir-1.0-thor.zip system.img
  simg2img system.img system_raw.img
  test "$(wc -c < system_raw.img)" -eq 3758096384
  test "$(wc -c < boot_mjolnir.img)" -eq 7573504
  md5sum -c - <<'SUMS'
d57925a0acebc804c06174bf33a5f8ae *system_raw.img
d7b3dbb1da1a0e3688e8689a6561f3b6 *boot_mjolnir.img
SUMS
  echo 'f9725cae2db1cc00cd39336b9b35cd80abea5ed4e74811a1d2030c3900f69665 *boot_mjolnir.img' | sha256sum -c -
)
python -B scripts/verify_raw.py "$HDX_WORK"
(cd "$HDX_WORK" && sha256sum system_raw.img boot_mjolnir.img > expanded.sha256)
```

Require `SYSTEM_RAW_OK` from the independent sparse decoder, compare its digest to `expanded.sha256` and record it privately. Recheck [backup set B](rollback.md), the PC copies and the original GPT **before** unmounting. Keep power connected.

### 2. Stop MTP and rehearse the table change

```bash
(cd "$O" && sha256sum -c images.sha256 && sha256sum -c gpt.sha256)
a shell 'setprop sys.usb.config adb'
```

A short USB disconnect is expected. After the same recovery returns:

```bash
recovery
r 'cat /proc/mounts'
```

> HUMAN ACTION REQUIRED: Confirm System, Data, Cache and internal storage can be unmounted. If a volume is busy, use TWRP Mount to release it and verify the mount list again. Never force unmount.

Run `r 'umount /sdcard'`, `r 'umount /data'`, `r 'umount /cache'` and `r 'umount /system'` only for the entries actually mounted. Recheck aliases and nested mounts.

```bash
idle 21 cache
idle 22 system
idle 23 data
a push scripts/idle.sh /tmp/hdx-idle.sh
same_md5 scripts/idle.sh /tmp/hdx-idle.sh
a push scripts/repart.sh /tmp/repart.sh
same_md5 scripts/repart.sh /tmp/repart.sh
same_md5 "$O/gpt_sgdisk.bak" /tmp/gpt_sgdisk.bak
same_md5 "$O/original.table" /tmp/original.table
r "sh /tmp/repart.sh --pretend $ANDROID_SERIAL"
test "$(r 'cat /tmp/repart--pretend.done')" = RC=0
test "$(r 'test ! -e /tmp/hdx-repart.lock && echo FREE')" = FREE
```

Read the printed proposed table. Require exactly the boundaries above and unchanged entries 1–21. The script takes the original type and each unique partition ID from live metadata. It rejects unexpected attributes, a mismatched serial or a different layout. Never paste identifiers from a different disk.

### 3. Commit once

> HUMAN ACTION REQUIRED: Approve only `04b.repart` on this tablet's GPT after checking backup A and B. The new boundaries invalidate system and userdata. Full restoration is Unverified. Require RC=0, clean GPT and only the proposed p22/p23 differences. Keep the tablet powered. Do not disconnect during writes.

```bash
python -B scripts/state.py "$HDX_WORK" begin 04b.repart
recovery
same_md5 scripts/repart.sh /tmp/repart.sh
same_md5 scripts/idle.sh /tmp/hdx-idle.sh
same_md5 "$O/gpt_sgdisk.bak" /tmp/gpt_sgdisk.bak
same_md5 "$O/original.table" /tmp/original.table
a shell "nohup setsid sh /tmp/repart.sh --apply $ANDROID_SERIAL </dev/null >/tmp/repart.log 2>&1 &"
```

Poll `r 'ls /tmp/repart--apply.done'` until the marker exists. Require `RC=0` and the release of the separate tablet lock before proceeding. Keep the PC lock throughout. A completion marker cannot prevent concurrent launches. On timeout or failure preserve the lock, log and power. Never launch another instance or interrupt the writer.

> HUMAN ACTION REQUIRED: For any stale lock on the PC or tablet, stop and ask for operator review of the actual running processes, GPT and checkpoints.

```bash
r 'cat /tmp/repart.log'
test "$(r 'cat /tmp/repart--apply.done')" = RC=0
test "$(r 'test ! -e /tmp/hdx-repart.lock && echo FREE')" = FREE
r 'sgdisk --verify /dev/block/mmcblk0'
a pull /tmp/new.table "$HDX_WORK/new.table"
diff -u "$O/original.table" "$HDX_WORK/new.table" || test "$?" = 1
```

Require `No problems` and only p22 and p23 changed. Inspect any different free-space summary. Require unchanged names, type codes, unique IDs and attributes. Save the new GPT separately.

```bash
r 'sgdisk --backup=/tmp/gpt_new.bak /dev/block/mmcblk0 && echo SAVED' | grep -Fx SAVED
a pull /tmp/gpt_new.bak "$HDX_WORK/gpt_new.bak"
same_md5 "$HDX_WORK/gpt_new.bak" /tmp/gpt_new.bak
python -B scripts/state.py "$HDX_WORK" verify 04b.repart 'RC=0, lock released, clean GPT, exact p22/p23 delta, metadata and new backup checked'
a reboot recovery
```

### 4. Check the kernel's new map, then format only data and cache

The verified `04b.repart` switches the expected live map to the two exact new extents. Preserve the original inventory. After `a get-state` returns `recovery`, run `recovery` before changing anything. Then disable MTP again if active and repeat the unmount checks from step 2. Do not accept a TWRP suggestion to resize or repair the old filesystem.

```bash
check_new() {
  recovery
  test "$(r 'getprop ro.twrp.version')" = 3.5.0_9-0
  test "$(r 'getprop ro.serialno')" = "$ANDROID_SERIAL"
  part 21 2097152 1613824
  part 22 7340032 3710976
  part 23 111091679 11051008
  part 8 "$(cat "$HDX_WORK/boot.sectors")"
}
check_new
r 'sgdisk --print /dev/block/mmcblk0; ls -l /dev/block/platform/*/by-name; cat /proc/mounts'
idle 21 cache
idle 22 system
idle 23 data
```

Confirm the same name map again and no nested mounts. The block count is floor((111091679 × 512 − 16384) / 4096). Leave at least 16 KiB at the end of userdata. TWRP here has no `twrp format` command.

> HUMAN ACTION REQUIRED: Approve only `04b.format-data` on p23. All userdata and media will be lost. Restore is Unverified. Require DATA_OK and an independent clean filesystem check.

```bash
check_new
idle 23 data
r 'mke2fs -t ext4 -b 4096 -F /dev/block/mmcblk0p23 13886455 && echo DATA_OK' | grep -Fx DATA_OK
r 'e2fsck -fn /dev/block/mmcblk0p23 && echo DATA_FS_OK' | grep -Fx DATA_FS_OK
```

> HUMAN ACTION REQUIRED: Approve only `04b.format-cache` on p21. Its contents will be lost. Restore is Unverified. Require CACHE_OK and a clean filesystem check.

```bash
check_new
idle 21 cache
r 'mke2fs -t ext4 -b 4096 -F /dev/block/mmcblk0p21 && echo CACHE_OK' | grep -Fx CACHE_OK
r 'e2fsck -fn /dev/block/mmcblk0p21 && echo CACHE_FS_OK' | grep -Fx CACHE_FS_OK
r 'mount -t ext4 /dev/block/mmcblk0p23 /data && df /data'
r 'cat /proc/mounts'
```

Require p23 mounted on `/data` with more than 3758096384 bytes free. Never stage the raw system in recovery RAM.

### 5. Write the expanded system and verify every byte

```bash
(cd "$HDX_WORK" && sha256sum -c expanded.sha256)
a push "$HDX_WORK/system_raw.img" /data/system_raw.img
same_md5 "$HDX_WORK/system_raw.img" /data/system_raw.img
```

> HUMAN ACTION REQUIRED: Approve only `04b.system` on p22. This overwrites system. Restoring backup A requires the original map and is Unverified. Require SYSTEM_OK, full readback and FS_OK.

```bash
check_new
idle 22 system
r 'dd if=/data/system_raw.img of=/dev/block/mmcblk0p22 bs=4194304 && sync && echo 3 > /proc/sys/vm/drop_caches && echo SYSTEM_OK' | grep -Fx SYSTEM_OK
same_md5 "$HDX_WORK/system_raw.img" /dev/block/mmcblk0p22
a exec-out 'cat /dev/block/mmcblk0p22' | cmp - "$HDX_WORK/system_raw.img"
r 'e2fsck -fn /dev/block/mmcblk0p22 && echo FS_OK'
```

Require a clean read-only check and `FS_OK`. Only then remove the verified staging file. Keep the PC copy.

```bash
r 'rm /data/system_raw.img'
```

### 6. Write the special boot image, verify and boot

```bash
a push "$HDX_WORK/boot_mjolnir.img" /tmp/boot.img
same_md5 "$HDX_WORK/boot_mjolnir.img" /tmp/boot.img
```

> HUMAN ACTION REQUIRED: Approve only `04b.boot` on p8. This replaces the boot image. Restoring the original boot copy is Unverified. Require BOOT_OK and exact readback.

```bash
check_new
idle 8 boot
test "$(cat "$HDX_WORK/boot.sectors")" -ge 14792
r 'dd if=/tmp/boot.img of=/dev/block/mmcblk0p8 bs=2048 count=3698 && sync && echo BOOT_OK' | grep -Fx BOOT_OK
part 8 "$(cat "$HDX_WORK/boot.sectors")"
a exec-out 'dd if=/dev/block/mmcblk0p8 bs=2048 count=3698 2>/dev/null' | cmp - "$HDX_WORK/boot_mjolnir.img"
```

```bash
save_misc 04b.clear
```

> HUMAN ACTION REQUIRED: Apply the [02 D](02-twrp.md) gate separately for `04b.clear`. Check p5 is zero and both images verified before reboot.

```bash
python -B scripts/state.py "$HDX_WORK" begin 04b.clear
misc clear 04b.clear
a exec-out 'cat /dev/block/mmcblk0p5' | cmp - "$HDX_WORK/clear.bin"
python -B scripts/state.py "$HDX_WORK" verify 04b.clear 'All 2048 bytes read back as zero'
a reboot
```

The original run preloaded a host public key under `/data/misc/adb`. Later logs showed authentication disabled on this build, so this edition omits the preload. Keep network ADB off.

> HUMAN ACTION REQUIRED: Confirm the welcome screen, complete setup and approve USB debugging if prompted. Report any repeated boot logo or recovery loop.

After USB returns in `device` state:

```bash
identity_check device
r 'getprop sys.boot_completed; getprop ro.product.device; getprop ro.lineage.version; getprop ro.build.version.release'
r 'su 0 id; df /data'
```

## Expected output

Two independent `RC=0` markers, a clean GPT, exact new sector counts, matching system checksum, boot comparison and zeroed misc. On the reference run USB returned after about 3 min 40 s and boot completed after about 4 min 20 s. Expect `1`, `thor`, `23.2-20261209-UNOFFICIAL-thor`, Android `16`, "Welcome to Mjölnir" and `uid=0` via `su 0`. Continue to [06](06-mjolnir-tuning.md).

## If it fails

[Partition and ROM failures](known-failures.md#roms) explain stock space limits, sparse writes and boot loops. Preserve logs, power and TWRP. Stop before formatting on a stale kernel map. Use the [rollback limits](rollback.md) before any restore.

## Verified status

2026-12-13 • The original 64 GB tablet booted Mjölnir 1.0 at 09:58 after repartition, raw system write and boot readback. **Unverified:** dynamic metadata parsing, added guards, boot without key preload, other capacities, button re-entry, full rollback and this complete revised sequence.
