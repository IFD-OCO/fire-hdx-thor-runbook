---
step_id: '00'
requires: []
destructive: false
manual_gate: true
verify: ["one authorized thor KFTHWI","verified or approved near-match","recorded eMMC geometry"]
on_unknown: stop
---

# 00 • Identify the tablet

**[Rollback limits](rollback.md)** — Only diagnostics and local records. Retain the original USB and Wi-Fi settings. Returning to prior settings is Unverified.

## Preconditions

Use one Windows PC, Git Bash, Python 3 and a trusted USB ADB. Choose a new private local directory outside this checkout. Use the intended tablet's known USB serial from the operator or a trusted device record. Never select the first row automatically.

> HUMAN ACTION REQUIRED: Before **any** setting change or lock, identify the intended KFTHWI from the case label or trusted original record and confirm its serial and starting state. Read Settings without changing anything. Reject apollo, saturn, other models, conflicting or missing evidence and unsupported starts here. No lock, settings change or attempt to authorize an unsupported tablet.

Only after that physical check, connect just the selected tablet. If ADB is already available, inspect `adb.exe devices -l` and the pinned product properties first. Reject any mismatch before changing settings. If needed on a physically confirmed KFTHWI, enable USB debugging and approve only this PC. Keep Wi-Fi off throughout setup. Require at least 50% charge.

The initial read-only identification is the sole exception to comparison with the private inventory. `acquire` checks one pinned USB transport, thor, stock geometry and (on locked stock) the KFTHWI property **before** creating the lock. It saves that first reading in the lock for comparison during capture. Use `device locked` for stock. For the supported unlocked start substitute `recovery unlocked` or `device unlocked` according to the actual mode. Replace all placeholders. Keep this shell and its private exports for the entire attempt. Never run this initialization on resumption. Follow [private checkpoints](../AGENTS.md#private-checkpoints) instead.

```bash
set -euo pipefail
umask 077
export MSYS_NO_PATHCONV=1 ADB=adb.exe HDX_WORK='<WORK>' ANDROID_SERIAL='<USB_SERIAL>'
mkdir "$HDX_WORK"
HDX_SESSION=$(python -B -c 'import secrets; print(secrets.token_hex(16))')
export HDX_SESSION
python -B scripts/identity.py acquire device locked
python -B scripts/state.py "$HDX_WORK" init
python -B scripts/state.py "$HDX_WORK" begin 00
```

The lock directory under Windows ProgramData is shared across work directories. Creation is exclusive. Protect the lock root from modification by other users. Keep the session token private and use the same Windows account and ProgramData in all shells.

> HUMAN ACTION REQUIRED: Stop on an existing lock, even if it looks stale. Ask for [operator review](../AGENTS.md#private-checkpoints). A done file or an old timestamp cannot release it.

## Commands

```bash
powershell.exe -NoProfile -Command 'Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber'
cmd.exe /c ver
"$ADB" version
command -v "$ADB" python sha256sum md5sum cmp awk
"$ADB" devices -l
source scripts/recovery.sh
a get-state
r 'getprop ro.product.device; getprop ro.product.model; getprop ro.serialno'
r 'getprop ro.build.display.id; getprop ro.build.version.incremental; getprop ro.twrp.version'
r 'cat /proc/cmdline'
r 'cat /sys/block/mmcblk0/device/manfid /sys/block/mmcblk0/device/serial'
```

Expect one authorized USB transport matching the pin and `thor`. Confirm KFTHWI by case label or original stock record as well as the stock model property when available. Any conflicting identity stops the run. In Android check `r 'dumpsys battery'`. When needed, also read `r 'getprop ro.build.fingerprint; getprop ro.build.description'` to identify the full stock build. In TWRP check the charge on screen.

- **Locked stock** requires `device`, KFTHWI, known Fire OS 4.5.5.x and exact incremental/display build evidence. Check `fastboot.exe --version` and plan r29.0.6 from [downloads](downloads.md) for the code. Verify its actual version there before any unlock work. Absence of `androidboot.unlocked_kernel=true` alone cannot establish a locked device.
- **Already unlocked** requires independent unlock evidence, the original partition layout and installed TWRP 3.2.3-1. Confirm the 16.0 starting installation by `r 'getprop ro.lineage.version'` or private prior records when already in `recovery`. Skip 01 and its downloads. Never infer the original Fire OS.
- Compare the full plan with [Verified combinations](../AGENTS.md#verified-combinations). Record the observed OS, exact builds, tools, intended ROM, recovery, differences and rationale privately. If a mismatch or missing evidence emerges after locking, mark the active stage `unknown`, retain the lock and stop for supervised review. Never override a conflict or substitute another device.

> HUMAN ACTION REQUIRED: For a near-match only, explain each Unverified difference and get explicit operator approval at the capture prompt. Log acceptance or refusal and the result of every subsequent stage privately. Declining ends the attempt.

The capture reads the Windows and platform-tools versions. For locked stock, enter the exact numeric Fire OS version and build identifier from the observations above, without any trailing signing label. A different Windows build or tool version needs near-match review. A changed artifact or an unidentified tool cannot pass this check.

Run **one** capture using the actual mode, starting state, target, initial recovery and classification. Examples below are mutually exclusive. Never paste the entire block. Use `device` instead of `recovery` for an already unlocked tablet still in Android. For a different supported build or tool set use `near-match` even with the exact dump. A locked start targeting 04a always needs `near-match`.

```bash
python -B scripts/identity.py capture device locked 04b dump323 verified
python -B scripts/identity.py capture recovery unlocked 04a installed323 verified
python -B scripts/identity.py capture device locked 04b public350 near-match
python -B scripts/identity.py capture device locked 04a public350 near-match
```

## Expected output

Inspect the private `inventory.json` and `boot.sectors`. Require the exact serial, eMMC manfid and serial (six and eight hex digits after `0x`), 512-byte logical sectors and all 23 non-overlapping starts and sizes. Compare the map with the known original layout. p5, p6 and p18 have 4, 4096 and 20480 sectors. Check the [stock p21–23 map](04b-mjolnir.md). The locked bulk path and 04b require 122142720 sectors. On the already unlocked 04a route require documented original geometry for that tablet, with userdata ending at the last usable sector. The `sectors` value comes from `/sys/block/mmcblk0/size` in 512-byte sectors. A rounded capacity is insufficient. Stock identification uses sysfs for the map and eMMC identifiers and needs no read of `/dev/block`. If the p8 sysfs event exposes a partition GUID, capture saves it as `boot_uuid`. An absent GUID is expected on unrooted stock. A saved GUID must match in bulk. See [01](01-unlock.md) for the physical isolation requirement and its limits. Never infer identity from size.

Recheck in the current mode, substituting `recovery` if appropriate. Expect `IDENTITY_OK`. Never edit or regenerate the inventory. The lock holds its digest. Verify checkpoint 00 with the actual evidence, then continue to [downloads](downloads.md).

```bash
python -B scripts/identity.py check device
mkdir "$HDX_WORK/bin"
```

## If it fails

See [identity](known-failures.md#identity). Never infer thor from the word "Kindle" or reuse this on apollo, saturn or a phone named thor. If a stock sysfs read is blocked, stop and verify that build independently.

## Verified status

2026-12-13 • Stock identification and unprivileged eMMC reads succeeded on 4.5.5.3. Other 4.5.5.x versions, exact Settings paths and availability of every extra stock geometry check are **Unverified**.
