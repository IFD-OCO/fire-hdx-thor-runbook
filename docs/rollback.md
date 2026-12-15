---
step_id: 'rollback'
requires: ["00"]
destructive: true
manual_gate: true
verify: ["same-device map","off-device hashes and lengths","independent post-restore checks if attempted"]
on_unknown: stop
---

# Backup and rollback

## Restore evidence by stage

Keep separately named backups per tablet and attempt. Record the identity, source map, byte counts and hashes privately. Capture the full source inventory before copying each set. Compare the PC copy and the copy on separate media against that inventory. Reread user exports and open representative files. Stop before the affected operation when any required original, inventory or verified copy is unavailable.

| Stage | Required to proceed | Required for a restore and limits |
| --- | --- | --- |
| 00, downloads, 03, failure diagnosis | Prior USB settings, private inventory and source records | No partition change intended. Reverting settings is Unverified. |
| 01 locked state, p6 and p18 | Verified off-device user export, two matching code generations, a separate verified code copy and the pinned recovery materials | A locked-state restore needs the original stock p6 and p18 and lock-state evidence. Unrooted stock cannot read the original partitions on the observed route. Relocking and stock restoration are Unverified. |
| 02 p5 and recovery | Save the exact current 2048-byte misc contents before each change. Complete A, including the original p18 and layout, before replacing recovery. | Clearing the BCB followed by normal boot was observed on 14.1. Replaying saved bytes or restoring p18 is Unverified. Never reinstate a pending request. |
| 04a previous OS and files | A, including boot, system, data and a separate internal-media export | A restore needs the full original set and matching geometry. A successful reinstall did not test restoration. Wipes can remove ADB authorization. |
| 04b layout and files | A and B, original map, raw GPT ends, readable userdata and a separate internal-media export | A restore needs the original set, the current GPT and a verified resized map. The backup GPT cannot recover formatted data. Full restoration is Unverified. |
| 05 system and services | Fresh pre-change SDB set plus original launcher, hooks and service configuration for the changes being made | Restore needs the applicable pre-change set and configuration. Filesystem repair and service restart were observed. Restore remains Unverified. |
| 06 settings and apps | Per-trial original values, package states, firewall snapshot and app data as applicable | Restore needs the applicable original values and exports. Only Print Spooler and Seedvault re-enablement were observed. Exact state restoration is Unverified. |
| Restore attempt itself | Separate snapshot of the current installation and current map, and the complete original set required for the specific restore | Preserve changes made since the earlier backups. Undo after overwriting current data is Unverified. |

## Preconditions

> HUMAN ACTION REQUIRED: Before unlock, copy wanted files to private off-device storage, verify they open and confirm that the contents of the tablet may be lost. The stock locked procedure has no tested full-device restore.

During [01](01-unlock.md), keep all other USB storage disconnected. Use separate internal storage on the PC for the verified code and user-export copies required during that stage.

Use [02](02-twrp.md) after unlock. Use one checkpoint named `rollback` for the full pre-ROM backup. A and B below label file sets only. Begin once in confirmed recovery. For 04a verify A. For 04b verify A and B before completing `rollback`. Keep the backups available for every subsequent write. A later restore uses `rollback.restore` with separate evidence and approval. Save the original boot and system **before any unsuccessful install can overwrite them**. These backups are post-unlock. They cannot restore the original locked state. The example uses Git Bash binary redirection and a fresh private directory.

```bash
source scripts/recovery.sh
recovery
r 'ls -l /dev/block/platform/*/by-name; cat /proc/mounts; df /data'
df -h "$HDX_WORK"
part 5 4
part 6 4096
part 18 20480
part 22 2555904 3710976
```

Expect the [02 map](02-twrp.md), original geometry and room for all images, media, TWRP data and working copies. Check `boot.sectors` against the original 00 inventory. Never overwrite that baseline.

## Commands

### A. Before either ROM or changing recovery

> HUMAN ACTION REQUIRED: Mount data in TWRP if needed. Verify that data is readable and the backup name is unused. Do not wipe an unreadable volume.

For an existing LineageOS installation use a unique backup name. If a required TWRP backup cannot be made or checked, stop. A user file export alone does not cover system or app data.

```bash
O="$HDX_WORK/original"
mkdir "$O"
restore_map > "$O/restore.map"
cat "$O/restore.map"
printf '%s\n' "$ANDROID_SERIAL" > "$O/device.txt"
r 'twrp backup SDB pre_rom'
r 'ls -l /data/media/0/TWRP/BACKUPS/*/pre_rom/'
```

Use the actual backup directory name from the device. Confirm it belongs to the pinned tablet and inspect the recovery log for a successful backup and the expected pieces. TWRP data backups omit internal media. Export wanted media separately. Record the expected file set, byte counts and hashes on the tablet before copying media. Compare the off-device files with the source list and open representative files.

> HUMAN ACTION REQUIRED: Unmount System in TWRP. Confirm any backup completed without errors.

```bash
idle 22 system
SDB_SOURCE='/data/media/0/TWRP/BACKUPS/<CONFIRMED_BACKUP_DIRECTORY>/pre_rom'
python -B scripts/backup_inventory.py capture A "$SDB_SOURCE"
test ! -e "$O/pre_rom"
a pull "$SDB_SOURCE" "$O/pre_rom"
save_part 5 4
save_part 6 4096
save_part 8 "$(cat "$HDX_WORK/boot.sectors")"
save_part 18 20480
save_part 22 2555904
(cd "$O" && sha256sum p*.img restore.map device.txt > images.sha256 && sha256sum -c images.sha256)
```

The capture records each complete boot, system and data segment, its sidecar, any auxiliary files and the verified source partition number, byte count and SHA-256 of each raw image. The PC lock holds the digest of the private source inventory. Capture must print `BACKUP_SOURCE_OK` before any pull. Missing originals, missing sidecars or a gap in the split sequence require review.

```bash
export HDX_ORIGINAL_COPY='<ABSOLUTE_SEPARATE_MEDIA_PATH_TO_NEW_ORIGINAL_DIRECTORY>'
test ! -e "$HDX_ORIGINAL_COPY"
cp -R "$O" "$HDX_ORIGINAL_COPY"
python -B scripts/backup_inventory.py check A
```

Confirm that the destination is physically separate storage and that its path remains accessible. Require `BACKUP_SOURCE_OK`. This check rereads both copies and compares them with the full source list, the original stage 00 map and the TWRP sidecars. Keep a separate copy of the private `<WORK>/source-A.json` beside the backup records. Losing both a split file and its sidecar still fails the check.

`save_part` checks byte count and compares the remote partition MD5 with the host copy. Keep the original directory intact after a recovery upgrade.

### B. Additional GPT backup for 04b, before changing the table

Use 3.5.0_9-0 and the [04b geometry](04b-mjolnir.md). Leave `/tmp/original.table` and `/tmp/gpt_sgdisk.bak` in this recovery session. Backup files contain unique IDs and must stay private.

```bash
O="$HDX_WORK/original"
recovery
test "$(cat "$O/device.txt")" = "$ANDROID_SERIAL"
(cd "$O" && sha256sum -c images.sha256)
test "$(r 'getprop ro.twrp.version')" = 3.5.0_9-0
test "$(r 'cat /sys/block/mmcblk0/size')" = 122142720
part 21 2097152 1613824
part 22 2555904 3710976
part 23 115875807 6266880
test ! -e "$O/gpt_sgdisk.bak"
r 'set -e; for name in gpt_sgdisk.bak original.table gpt_primary.bin gpt_tail.bin; do test ! -e "/tmp/$name"; test ! -L "/tmp/$name"; done; echo GPT_PATHS_FREE' | grep -Fx GPT_PATHS_FREE
r 'sgdisk --verify /dev/block/mmcblk0'
r 'sgdisk --backup=/tmp/gpt_sgdisk.bak /dev/block/mmcblk0 && sgdisk --print /dev/block/mmcblk0 > /tmp/original.table && echo GPT_SAVED' | grep -Fx GPT_SAVED
r 'dd if=/dev/block/mmcblk0 of=/tmp/gpt_primary.bin bs=512 count=34 && tail -c 16896 /dev/block/mmcblk0 > /tmp/gpt_tail.bin && echo RAW_SAVED' | grep -Fx RAW_SAVED
python -B scripts/backup_inventory.py capture B
for name in gpt_sgdisk.bak original.table gpt_primary.bin gpt_tail.bin; do
  test ! -e "$O/$name"
  a pull "/tmp/$name" "$O/$name"
  test -s "$O/$name"
  same_md5 "$O/$name" "/tmp/$name"
done
test "$(wc -c < "$O/gpt_primary.bin")" -eq 17408
test "$(wc -c < "$O/gpt_tail.bin")" -eq 16896
cat "$O/original.table"
(cd "$O" && sha256sum gpt* original.table > gpt.sha256 && sha256sum -c gpt.sha256)
```

Inspect `No problems` and all rows. A large `dd skip` failed in this recovery. Use `tail` for the secondary copy. If recovery restarted after backup, compare a fresh print with the archived table before pushing the same tablet's two required files back to `/tmp`.

```bash
for name in gpt_sgdisk.bak original.table gpt_primary.bin gpt_tail.bin gpt.sha256; do
  test ! -e "$HDX_ORIGINAL_COPY/$name"
  cp "$O/$name" "$HDX_ORIGINAL_COPY/$name"
done
python -B scripts/backup_inventory.py check B
```

Require `BACKUP_SOURCE_OK`. The B check includes A and compares all four GPT files in both locations against their pre-transfer source inventory. Keep a separate copy of private `<WORK>/source-B.json` beside the records. Reread the separate media and compare the wanted user files with the source list.

> HUMAN ACTION REQUIRED: Confirm backup coverage and readability before verifying `rollback`. At each later irreversible action, check the files again and approve only that action after reviewing its restore limits.

### C. Restore only on matching geometry

> HUMAN ACTION REQUIRED: Confirm the original tablet, matching partition layout, verified backup set and permission to overwrite the current installation. Preserve any new data first.

For a TWRP backup on its original layout, repeat the applicable `check A` or `check B` above. If the on-device copy is absent, push the verified directory. Never merge it into stale files. Compare the complete on-device backup with the sealed source list before a restore. Inspect the restore log before considering a separately approved misc clear.

```bash
O="$HDX_WORK/original"
recovery
test "$(cat "$O/device.txt")" = "$ANDROID_SERIAL"
(cd "$O" && sha256sum -c images.sha256)
restore_map | cmp - "$O/restore.map"
part 22 2555904 3710976
part 8 "$(cat "$HDX_WORK/boot.sectors")"
SDB_SOURCE='/data/media/0/TWRP/BACKUPS/<CONFIRMED_BACKUP_DIRECTORY>/pre_rom'
# Only when the target directory is absent:
a push "$O/pre_rom" "$SDB_SOURCE"
python -B scripts/backup_inventory.py check-device A "$SDB_SOURCE"
restore_map | cmp - "$O/restore.map"
```

> HUMAN ACTION REQUIRED: Approve only `rollback.restore` for the named SDB set on the matching layout. Current boot, system and app data will be overwritten. Undoing this restore is Unverified, so first back up any data created after the original backup. Require clean restore logs and independent checks of boot, system and sample files.

```bash
r 'twrp restore pre_rom'
r 'tail -n 60 /tmp/recovery.log'
```

If the verified on-device set already exists, skip the push. Require successful restore and matching boot/system before the separate `rollback.clear` gate in [02 D](02-twrp.md) and normal reboot.

### D. Return from resized geometry • Unverified

Only a proposed route was recorded. No tested one-command undo exists. With working TWRP, verified original GPT, current GPT backup and the same disk, compare both tables, disk identity, original image lengths and hashes. Stop on any discrepancy. Unmount affected volumes as in 04b. Never restore a stock-size system to an unchecked layout.

> HUMAN ACTION REQUIRED: Obtain expert review of the two private tables and the recovery environment before attempting this untested restore. Confirm destruction of the resized data volume.

The following is an **Unverified proposal only**, with a separate approval and check required for every write. The proposed sequence was to reload the same-device GPT backup with `sgdisk --load-backup=/tmp/gpt_sgdisk.bak /dev/block/mmcblk0`, verify both tables, check sector zero against the first 512 bytes of `gpt_primary.bin` and restore that sector only if required. Do not write all 34 sectors over a newly generated table. Reboot to recovery, recheck original p21–23 starts and sizes, recreate affected filesystems for **original** geometry, then restore the saved boot and system and separately backed-up data. The original format parameters and sector-zero repair were not tested. Stop for a device-specific recovery plan at those steps. Never use the 04b userdata block count on stock geometry. No tested recovery is recorded if TWRP is lost.

## Expected output

Matching offline checksums, readable backup files, 17408 and 16896 bytes for the raw GPT ends, a clean table and the recorded device identity. For a restore require successful TWRP logs and verify the restored OS version after boot.

## If it fails

Stay in recovery with power connected. Do not write a partial backup or another unit's GPT. See [recovery](known-failures.md#recovery) and [partition failures](known-failures.md#roms).

## Verified status

2026-12-12 to 13 • TWRP SDB backups and sidecar checks succeeded on 16.0 and 14.1. Stock boot/system and GPT backups were recorded on the second tablet. **Unverified:** pre-transfer capture and the complete public backup commands on hardware, stock SDB coverage, full restores, sector-zero repair, returning to locked stock and recovery without TWRP.
