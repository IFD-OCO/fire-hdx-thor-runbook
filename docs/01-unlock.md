---
step_id: '01'
requires: ["00","downloads","03.preflight"]
destructive: true
manual_gate: true
verify: ["single added disk","p6 and p18 SHA-256 readbacks","green unlock confirmation"]
on_unknown: stop
---

# 01 • Unlock on Windows

**[Rollback limits](rollback.md)** — Stock aboot, recovery and lock state require original images and lock evidence. Keep user exports and this tablet's code. Restoration is Unverified.

## Preconditions

> HUMAN ACTION REQUIRED: Confirm that **only this one Fire tablet** will be physically connected to the PC until 01 is complete. Disconnect all other Fire tablets, Android devices and USB storage. Check every port and hub. Keep the target in view and connected. Record the operator's exact answer privately, including any refusal. Stop if isolation cannot be maintained.

Require completed [00](00-identify.md), [downloads](downloads.md) and the initial [release review](03-choose-rom.md). After beginning `01` and rechecking `python -B scripts/identity.py check device`, record the confirmation below. Only the operator may enter `ONLY THIS FIRE` when verifying it. This grants no write approval. If isolation lapses, stop and mark 01 unknown.

```bash
python -B scripts/state.py "$HDX_WORK" begin 01.isolation
python -B scripts/state.py "$HDX_WORK" verify 01.isolation 'Only the intended Fire through 01. Other Android devices and USB storage removed.'
```

Bulk selection relies on this human confirmation and the observed disk transition. It provides **no cryptographic proof of the individual tablet**. Two identical Fires could be attached while just one becomes a disk. Even matching geometry or a copied GUID would not distinguish them. The physical check is what excludes that case. A USB serial is optional at selection and stays private.

Have r29.0.6 fastboot, signed driver, cuber, dd 0.5, padded aboot and a verified recovery **before erasing anything**. Keep the tablet offline. Losing power after erase may leave no usable charging path.

```bash
source scripts/recovery.sh
identity_check device
a get-state
r 'getprop ro.product.device; dumpsys battery'
"$HDX_WORK/platform-tools/fastboot.exe" --version
```

Expect `device`, `thor`, level at least 50 on a scale of 100, and 29.0.6. The historical run used fastboot 37.0.3 for erase/reboot and 29.0.6 for unlock. Neither accepts `-i 0x1949`. Version 37 hangs on `flash unlock`.

## Commands

### 1. Generate and verify while stock still boots

```bash
bash scripts/make_code.sh
cd "$HDX_WORK"
cmp codes/run1 codes/run2
cmp codes/run1 codes/unlock.code
test "$(wc -c < codes/unlock.code)" -eq 256
test "$(cat codes/device.txt)" = "$ANDROID_SERIAL"
cd -
```

Retain the two runs on the PC and make an additional private copy before proceeding. Use a second, unused backup path on separate internal media outside this checkout. Keep all required copies accessible without connecting USB storage.

```bash
backup='<PRIVATE_BACKUP_DIRECTORY>'
export HDX_CODE_BACKUP="$backup"
test ! -e "$backup"
cp -R "$HDX_WORK/codes" "$backup"
cmp "$HDX_WORK/codes/unlock.code" "$backup/unlock.code"
```

> HUMAN ACTION REQUIRED: Verify the separate code copy, the off-device user export and the stage 00 recovery choice. The historical `dump323` is a private 3.2.3-1 dump from another tablet. The pinned public `public350` image has never been tested as an initial bulk write. Require the explicit near-match approval from 00 for that plan. Stop on missing files or a changed plan.

Use Windows PowerShell from the checkout root. In **both** elevated windows set the identical private environment below, using the existing values from Git Bash. Do not generate another token or acquire a second lock. Use the same trusted Python, ADB and Windows account. Keep `01` active through the green confirmation.

```powershell
$ErrorActionPreference = 'Stop'
$env:HDX_WORK = '<WORK>'
$env:ANDROID_SERIAL = '<USB_SERIAL>'
$env:HDX_SESSION = '<EXISTING_SESSION_TOKEN>'
$env:HDX_CODE_BACKUP = '<PRIVATE_BACKUP_DIRECTORY>'
$env:ADB = 'adb.exe'
$Work = $env:HDX_WORK
$Serial = $env:ANDROID_SERIAL
$Recovery = (Get-Content -LiteralPath "$Work\inventory.json" -Raw | ConvertFrom-Json).recovery
$Old = Join-Path $Work 'platform-tools\fastboot.exe'
$Modern = (Get-Command fastboot.exe).Source
$Code = Join-Path $Work 'codes\unlock.code'
if ((Get-Content -LiteralPath "$Work\codes\device.txt" -Raw).Trim() -cne $Serial) { throw 'Wrong workspace' }
& $Old --version
& $Modern --version
if (-not (Test-Path -LiteralPath $Old -PathType Leaf) -or $Old -eq $Modern) { throw 'Check both fastboot binaries' }
.\scripts\bulk_write.ps1 -Work $Work -Recovery $Recovery -CheckFiles
Get-Disk | Select-Object Number,FriendlyName,Size
```

Require `Inputs OK` and the expected two versions. Record the pre-existing disks. Never install an unsigned replacement driver.

> HUMAN ACTION REQUIRED: Inspect the Amazon driver package and publisher. If the driver is missing, approve the installer UAC prompt when the following command starts. Open an elevated Windows PowerShell for driver binding and bulk writes, then repeat the variable and file checks in that shell.

```powershell
Start-Process -FilePath "$Work\bin\Fire_Devices ADB drivers.exe" -ArgumentList '/S' -Verb RunAs -Wait
```

### 2. Establish fastboot identity

Start the session in the **second** elevated window while Fire OS is still running. Keep both windows open. Only the operator may answer prompts.

```powershell
.\scripts\bulk_write.ps1 -Work $Work -Recovery $Recovery -Session
```

Require `Inputs OK`, `IDENTITY_OK` and a battery level of 50–100 on a scale of 100. Leave the session at the `BASELINE` prompt. It keeps the pinned ADB reading and a running timer in memory. Fastboot has no verified live battery reading here. This runbook expires the sample at five minutes from the start of the read. This is an Unverified limit. Stop earlier if the charge is uncertain. Never rush a review to meet it.

Use the **first** window to recheck identity and enter fastboot.

```powershell
python.exe -B .\scripts\identity.py check device
if ($LASTEXITCODE) { throw 'Stage 00 identity mismatch' }
adb.exe -s $Serial reboot bootloader
if ($LASTEXITCODE) { throw 'Check the actual mode' }
```

> HUMAN ACTION REQUIRED: Confirm the tablet displays [fastboot]. Keep it connected. Approve elevation for the driver binding if needed.

```powershell
Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -like 'USB\VID_1949&PID_000C\*' }
& $Modern devices
```

For Code 28 or no fastboot row with the matching Fire present, run these in order. Check `LIST OK` and the Amazon candidate before applying. Windows can forget this mapping each time fastboot is entered.

```powershell
powershell.exe -NoProfile -File .\scripts\force_driver.ps1 -List
if ($LASTEXITCODE) { throw 'Driver list failed' }
powershell.exe -NoProfile -File .\scripts\force_driver.ps1
if ($LASTEXITCODE) { throw 'Driver binding failed' }
```

Require exactly one row matching the recorded serial. Stop on a changed serial or pending driver reboot.

```powershell
function Confirm-FireFastboot([string]$Tool) {
    python.exe -B .\scripts\identity.py bound
    if ($LASTEXITCODE -or $Serial -cne $env:ANDROID_SERIAL) { throw 'Stage 00 binding lost' }
    $rows = @(& $Tool devices | Where-Object { $_.Trim() })
    if ($LASTEXITCODE -or $rows.Count -ne 1 -or $rows[0] -cnotmatch ('^'+[regex]::Escape($Serial)+'\s+fastboot\s*$')) { throw 'Unexpected fastboot target' }
}
Confirm-FireFastboot $Modern
Confirm-FireFastboot $Old
.\scripts\bulk_write.ps1 -Work $Work -Recovery $Recovery -CheckFiles
```

### 3. Capture the baseline and enter bulk mode

> HUMAN ACTION REQUIRED: In confirmed fastboot, type `BASELINE` in the second window. Require `BASELINE OK` and inspect the held Windows disk list. No Qualcomm MMC disk may already be present. Leave the session at `CHECK`. No stand-alone disk number or saved dry run is accepted.

Before erase review the isolation record, stage 00 total sector count and recovery limits. If `boot_uuid` was captured, Windows must also return that exact p8 GUID. With no saved GUID, no GUID comparison is required. Explain that a failed disk check after erase can leave the tablet unable to boot or charge.

Before requesting approval and again after approval, the session checks the battery value and age and compares a fresh Windows disk inventory with the held baseline. If either check is unavailable, stale or inconsistent, **stop while stock still boots**. Keep power and the connection. Never reset the timer or replace the baseline to proceed.

> HUMAN ACTION REQUIRED: Recheck the user export, both code runs, separate copy and recovery assets. Run `Confirm-FireFastboot $Modern` in the first window. In the second, type `CHECK`, inspect the battery result and approve only `01.erase` on this tablet's p6 aboot at the script's `begin` prompt. Erase removes the stock bootloader and may disable boot and charging. Locked-state restoration is Unverified. Success requires fastboot OKAY and the expected single new bulk disk after the transition. Cancel **every** Windows format, initialize or repair prompt. Never unplug.

The script runs `begin 01.erase` once. Require the post-approval battery result and `ERASE CHECKS OK`. The operator must immediately recheck fastboot and perform the approved erase in the first window. Any delay, expired reading or connection change voids approval. If the reading could reach five minutes before erase, stop without erasing and record the interruption.

```powershell
Confirm-FireFastboot $Modern
& $Modern -s $Serial erase aboot
if ($LASTEXITCODE) { throw 'Erase uncertain. Stop.' }
```

Require `OKAY`. Keep `01.erase` in progress.

> HUMAN ACTION REQUIRED: In the second window type `ARM` once. Require `REBOOT BASELINE OK` after the script compares the current disk list with the pre-erase list. Immediately recheck fastboot in the first window and transition to bulk once. Stop on any intervening device change.

```powershell
Confirm-FireFastboot $Modern
& $Modern -s $Serial reboot
if ($LASTEXITCODE) { throw 'Transition uncertain. Preserve power.' }
adb.exe devices -l
if ($LASTEXITCODE) { throw 'ADB enumeration failed' }
Get-Disk | Select-Object Number,FriendlyName,Size
```

> HUMAN ACTION REQUIRED: Confirm a dark screen, no ADB rows and a single newly attached Qualcomm MMC Storage disk, with all original disks unchanged. Confirm all Windows prompts were cancelled. Keep cancelling any new ones.

Only after those observations, record the erase result in the first window.

```powershell
python.exe -B .\scripts\state.py $Work verify 01.erase 'Erase OKAY and one new Qualcomm disk in bulk mode'
if ($LASTEXITCODE) { throw 'Checkpoint failed' }
```

> HUMAN ACTION REQUIRED: Type `SCAN` in the second window. Inspect the dry run only. Confirm continuous physical isolation. Check the displayed disk and p5, p6 and p18 against the criteria below. Do not approve a write yet.

Require all of the following before either write prompt.

1. Exactly one disk appeared between the pre-reboot list and this scan. All original disks and the Windows boot session are unchanged.
2. `Qualcomm MMC Storage`, 23 partitions, p5 = 2048 bytes, p6 = 2 MiB and p18 = 10 MiB. Require valid non-overlapping extents. Check p6 and p18 against their recorded sysfs offsets and lengths and require both unmounted.
3. The exact byte count equals `inventory.json` → `sectors` × 512. For 122142720 sectors this is 62537072640 bytes. The observed “62.5 GB” display alone cannot pass this check.
4. Exclude boot, system and Windows OS disks. Check the p8 GUID too if recorded in 00. Stop on missing required evidence or any conflict.

The observed 2026-12-13 combination was a dark screen, no ADB, one new Qualcomm disk displayed as 62.5 GB and the partition count and three sizes above. No cross-mode identifier was established. When available, the script records the USB serial privately in the readback directory. The PnP ID, arrival time and USB serial may be unavailable at selection. If any value recorded then disappears or changes, the selection and approval expire. Stop before requesting or using approval.

> HUMAN ACTION REQUIRED: Review only `01.p6`. The padded image replaces 347648 bytes of aboot. No tested stock restore exists. Approve only p6 at its prompt. Require `MATCH p6` for the full input length and SHA-256 before considering recovery.

> HUMAN ACTION REQUIRED: Review only `01.p18`. `dump323` replaces all 10485760 bytes. `public350` replaces the first 9748480 bytes and leaves the tail untouched. Either loses stock recovery. Check the exact length and image selected in 00. Restoration is Unverified. Approve only p18 at its separate prompt. Require `MATCH p18` and `DONE both matched`.

The script records both child checkpoints separately. It compares the original disk list, candidate, partition extents, Windows boot and available PnP evidence before and after each write and readback. A USB reconnection, reboot, mode change or closed session invalidates the number and approvals even if Windows reuses that number. A reconnection between scans can escape detection when Windows reuses the disk information. Watch the cables continuously. Never change a connection during a native write. On any interruption stop, keep power, record unknown and inspect the current state. Never manufacture a new baseline in bulk mode or repeat erase.

### 4. Submit the code

> HUMAN ACTION REQUIRED: Only after MATCH p6, MATCH p18 and DONE both matched, let disk activity finish. Hold Power to restart and confirm fastboot on the screen. Do not restart on a partial write.

Repeat the driver check if needed. Never issue the erase again.

```powershell
Confirm-FireFastboot $Old
.\scripts\bulk_write.ps1 -Work $Work -Recovery $Recovery -CheckFiles
```

> HUMAN ACTION REQUIRED: Approve only `01.unlock` on the confirmed serial. Flashing the code changes the lock state and may lose device data. Relocking is Unverified. Require both host OKAY and the green device confirmation.

```powershell
python.exe -B .\scripts\state.py $Work begin 01.unlock
if ($LASTEXITCODE) { throw 'Checkpoint failed' }
Confirm-FireFastboot $Old
& $Old -s $Serial flash unlock $Code
if ($LASTEXITCODE) { throw 'Unlock not confirmed' }
```

> HUMAN ACTION REQUIRED: Read the tablet or provide a cropped photo of the screen. Confirm the green message "Unlock code is correct". Verify `01.unlock` with both observations and then `01` with the complete record before continuing to [02](02-twrp.md).

## Expected output

`OK codes/unlock.code`, `Inputs OK`, one target in dry run, both `MATCH` lines, `DONE both matched`, host `OKAY` and green device confirmation. `oem device-info` showing `Device tampered: false` does not establish unlock.

## If it fails

[Unlock failures](known-failures.md#unlock) cover bad inputs, missing drivers, dd errors and the version 37 hang. After erase, preserve power and the current connection. Do not retry writes blindly.

## Verified status

2026-12-13 • On locked 4.5.5.3 the original tools completed both readbacks at 08:34:53 and the screen confirmed unlock at 08:41. **Unverified:** adapted wrappers, alternate initial recovery, Windows metadata availability, exact byte comparison and all new guards.
