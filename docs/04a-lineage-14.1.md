---
step_id: '04a'
requires: ["02","03","rollback"]
destructive: true
manual_gate: true
verify: ["installer log clean","zeroed misc","boot complete on 14.1-20220317-UNOFFICIAL-thor"]
on_unknown: stop
---

# 04a • LineageOS 14.1 on the original layout

**[Rollback limits](rollback.md)** — Previous boot, system, app data and media require backup A on matching stock geometry plus a media export. Full restore is Unverified.

## Preconditions

Use the [download pins](downloads.md) from the ZIP installed and booted on the reference tablet. The author supplied the MD5. The SHA-256 was computed on the PC.

Complete [02](02-twrp.md), [backups](rollback.md) and [03](03-choose-rom.md). Require a checked off-device boot/system/data backup plus separate internal media. Use the exact ZIP selected in 03.

```bash
source scripts/recovery.sh
recovery
r 'getprop ro.twrp.version'
part 5 4
part 8 "$(cat "$HDX_WORK/boot.sectors")"
part 21 2097152 1613824
part 22 2555904 3710976
r 'df /sdcard; ls -l /dev/block/platform/*/by-name'
rom=lineage-14.1-20220317-UNOFFICIAL-thor.zip
test "$(wc -c < "$HDX_WORK/$rom")" -eq 329003687
echo "929b6ac24dc99c0dfe1d4e97b32e98565d26604bebb97ba95f86acaf3ba2b3ed *$HDX_WORK/$rom" | sha256sum -c -
echo "e815dcb068365c59af98120a2e8ef25d *$HDX_WORK/$rom" | md5sum -c -
```

Expect the mapping from 02, enough space for 329003687 bytes, readable data, matching SHA-256 and no existing file with the same destination name. The `recovery` check requires the version pinned in 00. Expect 3.2.3-1 for the historical route or 3.5.0_9-0 only for an approved `public350` near-match.

## Commands

```bash
recovery
test "$(r "cd /sdcard && test -r . && test -x . && ls -1a . >/dev/null && test ! -e './$rom' && test ! -L './$rom' && echo DESTINATION_FREE")" = DESTINATION_FREE
a push "$HDX_WORK/$rom" "/sdcard/$rom"
same_md5 "$HDX_WORK/$rom" "/sdcard/$rom"
r "md5sum /sdcard/$rom"
```

Require `DESTINATION_FREE` from a readable directory immediately before the push. Stop for any existing file, directory or link, including a dangling link. A failed test or unexpected response cannot authorize a transfer. Require `e815dcb068365c59af98120a2e8ef25d` after transfer.

```bash
save_misc 04a.clear-before
```

> HUMAN ACTION REQUIRED: Apply [02 D](02-twrp.md) for `04a.clear-before` only. Use the p5 approval and zero-byte check there.

```bash
python -B scripts/state.py "$HDX_WORK" begin 04a.clear-before
misc clear 04a.clear-before
a exec-out 'cat /dev/block/mmcblk0p5' | cmp - "$HDX_WORK/clear.bin"
python -B scripts/state.py "$HDX_WORK" verify 04a.clear-before 'All 2048 bytes read back as zero'
```

Clear any BCB now because wiping data may remove ADB authorization. Confirm the ZIP is in internal media and the off-device backup is usable.

Keep Internal Storage deselected. Before each wipe recheck the target and backup A. After each, require a clean TWRP screen and `/tmp/recovery.log`, confirm the named target was cleared and recheck recovery authorization. Stop on any missing evidence. Restoration from backup is Unverified for every wipe.

> HUMAN ACTION REQUIRED: Approve only `04a.wipe-dalvik`. Loss includes compiled app caches.

```bash
recovery
r 'twrp wipe dalvik'
r 'tail -n 60 /tmp/recovery.log'
```

> HUMAN ACTION REQUIRED: Approve only `04a.wipe-cache`. Loss includes the contents of p21.

```bash
recovery
r 'twrp wipe cache'
r 'tail -n 60 /tmp/recovery.log'
```

> HUMAN ACTION REQUIRED: Approve only `04a.wipe-system`. Loss includes the installed OS on p22.

```bash
recovery
r 'twrp wipe system'
r 'tail -n 60 /tmp/recovery.log'
```

> HUMAN ACTION REQUIRED: Approve only `04a.wipe-data`. Loss includes app data and possibly USB authorization on p23.

```bash
recovery
r 'twrp wipe data'
r 'tail -n 60 /tmp/recovery.log'
```

```bash
recovery
same_md5 "$HDX_WORK/$rom" "/sdcard/$rom"
```

> HUMAN ACTION REQUIRED: Approve only `04a.install`. The ZIP replaces boot and system. Restore is Unverified. Require a clean installer log, a successful script and the expected 14.1 build in the installed system properties in recovery.

```bash
recovery
same_md5 "$HDX_WORK/$rom" "/sdcard/$rom"
r "twrp install /sdcard/$rom"
r 'tail -n 60 /tmp/recovery.log'
```

After the installer log and independent on-device build checks pass, verify `04a.install` for the installation itself. Verify the running build after reboot before completing `04a`.

```bash
save_misc 04a.clear-after
```

> HUMAN ACTION REQUIRED: Only after `script succeeded` and no error, apply the [02 D](02-twrp.md) gate again for `04a.clear-after`. Verify zeroed p5 before reboot.

```bash
python -B scripts/state.py "$HDX_WORK" begin 04a.clear-after
misc clear 04a.clear-after
a exec-out 'cat /dev/block/mmcblk0p5' | cmp - "$HDX_WORK/clear.bin"
python -B scripts/state.py "$HDX_WORK" verify 04a.clear-after 'All 2048 bytes read back as zero'
a reboot
```

> HUMAN ACTION REQUIRED: Complete Android setup. Enable Developer Options and USB debugging, approve this host if prompted and keep Wi-Fi off. Skip network setup. Do not reconnect a saved network until the USB-only checks in 05 have passed.

When `a get-state` is `device`:

```bash
identity_check device
r 'getprop sys.boot_completed; getprop ro.cm.version; getprop ro.build.version.release; getprop ro.product.device'
```

## Expected output

`1`, `14.1-20220317-UNOFFICIAL-thor`, `7.1.2` and `thor`. The observed boot took about two minutes. Continue offline to [05](05-postinstall-14.1.md).

## If it fails

For `unauthorized`, recovery loops or a missing ZIP see [recovery failures](known-failures.md#recovery). If system was wiped, stay in TWRP and review the Unverified [restore proposal](rollback.md). Never boot an empty system.

## Verified status

2026-12-13 • The 16.0 → 14.1 reinstall succeeded on an already unlocked tablet with 3.2.3-1. Data wipe caused an authorization problem. **Unverified:** direct stock → 14.1, clearing BCB earlier in this revised sequence, alternate recovery versions and a clean automated postinstall.
