---
step_id: 'known-failures'
requires: []
destructive: false
manual_gate: true
verify: ["preserved evidence","current mode established or explicitly unknown"]
on_unknown: stop
---

# Known failures and decision points

**[Rollback limits](rollback.md)** — Diagnosis makes no changes. Keep the last checkpoint and original backups. Any linked recovery needs its own approval and evidence.

## Preconditions

Freeze the current stage and retain the last successful checkpoint. Do not change modes to collect diagnostics. In an ADB mode use `"$ADB" devices -l` and `a get-state`. In fastboot use `& $Old devices` in PowerShell. In bulk mode inspect `Get-Disk` and the existing [01 session](01-unlock.md) read-only. Never create a new baseline there. Expect at most one target in the current mode.

## Commands

Select the matching row. Read each row as **symptom → observed cause or uncertainty → response**. Linked remedies are separate gated stages. Never replay an interrupted operation. Apply [checkpoint and approval rules](../AGENTS.md#private-checkpoints) first.

### Identity

| Symptom | Cause or evidence | Response |
| --- | --- | --- |
| Apollo, saturn, any other unsupported or unidentified model | The first read-only check precedes the inventory | Reject before any settings change or lock. For a conflict found after acquisition, retain the lock and stop for supervised review. |
| More than one ADB row, including offline | Another transport can target the wrong tablet | Stop. Preserve the lock and original [00 inventory](00-identify.md). Reconcile the transports read-only with the operator. |
| File missing, or device path begins with a Windows Git directory | MSYS converted a remote path or adb.exe received a POSIX host path | Export `MSYS_NO_PATHCONV=1`. Use `pwd -W` or `cygpath -am` for host paths and `/data/...` for remote paths. |
| ADB works but fastboot does not | USB interfaces differ. ADB worked with the standard driver while fastboot required the Amazon binding | Diagnose the actual mode using [01](01-unlock.md). |

### Unlock

| Symptom | Cause or evidence | Response |
| --- | --- | --- |
| Zero-byte code, or 256 bytes from just `0x` | Missing cuber, or missing device-side `tr` destroyed the input. Length alone passed once | Keep stock running. Verify cuber and both original reads. Use [make_code.sh](../scripts/make_code.sh) only after reviewed recovery, without overwriting earlier evidence. Require ten hex digits, two identical runs and a PC copy before erase. |
| No code after erase | Stock eMMC reads may no longer be available | Preserve power and any original private copies. Never substitute a code from another tablet. No tested recovery without a valid code. |
| Code 28, `CM_PROB_FAILED_INSTALL`, FF/42/03 | Single-interface VID_1949/PID_000C was absent from the INF's composite MI_01 entry. Windows sometimes forgot the mapping on re-entry | Recheck fastboot screen, then list and bind the installed Amazon driver per [01](01-unlock.md). Check every entry. |
| `unknown option -i` | Both 37.0.3 and r29.0.6 rejected legacy vendor selection | Omit `-i 0x1949`. Use one serial and the correct binary. |
| `Fetching super`, `FAIL: unknown command`, host hangs | Version 37 issued `fetch:super` before the unlock transfer | Verify the hang occurred **before** transfer. Stop the hung client only in that case. Recheck fastboot and use r29.0.6 for the code. Never repeat erase. |
| Host says OKAY but no "correct" string | Confirmation appears on the tablet. `Device tampered: false` is inconclusive | Require the screen check in 01. |
| `wmic` unavailable, no disk match, p5 appears too small | Old Windows recipe or erroneous 2 MiB assumption. p5 measured 2048 bytes. p6 measured 2 MiB | Use only a live pre-erase session. Any reconnect, changed baseline disk or wrong count invalidates the number. Stop without retrying. |
| No bulk USB serial or p8 GUID on stock | The dark screen and absent ADB indicate a transition. Identical Fires can have identical layouts | Require recorded `01.isolation` and continuous supervision. Compare the immediate pre-reboot list with the new list. Require one added Qualcomm MMC Storage disk, 23 partitions, p5/p6/p18 of 2048 bytes/2 MiB/10 MiB, exact 00 sector count × 512 bytes and all [01 disk safety checks](01-unlock.md). A USB serial is optional private evidence. A GUID captured in 00 must match. |
| Isolation uncertain, two new disks, wrong capacity, protected disk or missing required evidence | The physical target cannot be selected safely | Stop before approval. Never choose by disk number or rounded size. Preserve power and the connection. Cancel Windows prompts and retain both inventories for supervised review. |
| dd banner treated as failure | PowerShell 5.1 maps native stderr to error records | The wrapper scopes Continue to the process and requires exit status, fresh readback length and SHA-256. |
| dd error 87, 53 or failed comparison | Unaligned original aboot could lose 320 bytes. Error 53 was reported when opening output. A stale readback can mask failure | Keep power and USB. Verify padded input and target again. A retry was reported elsewhere but is unverified. Never accept partial success. |

> HUMAN ACTION REQUIRED: Before erase only, if abandoning fastboot with intact stock aboot, use a long Power press (about ten seconds in the earlier report). In bulk mode keep power connected and cancel every Windows format prompt.

### Recovery

| Symptom | Cause or evidence | Response |
| --- | --- | --- |
| Recovery reboot or Power + Volume Up returns to normal Android | Observed on 16.0. Exact cause unknown | Use [02 B](02-twrp.md) only from an already rooted, unlocked system with known TWRP. |
| BCB write ineffective | Device dd lacked `conv=` and the shell pipe method failed | Generate 2048 bytes on the PC, push the file and compare the readback. |
| Always reboots to TWRP | Pending `boot-recovery` in p5 | Verify a bootable installation and use [02 D](02-twrp.md). Stop on unknown bytes. |
| `adb wait-for-device` never finishes | Recovery reports `recovery` | Check the exact state with `a get-state`. Use `sys.boot_completed=1` for Android. |
| `unauthorized` after wiping data, even inside 3.2.3-1 | Wipe removed `/data/misc/adb/adb_keys` | Clear BCB before wiping. Inspect TWRP locally. A private repair ZIP restored the host's public authorization and cleared misc, but it is unavailable here. Do not install an unknown repair ZIP. |
| Sideload stopped near 47% with `failed to read command` | The historical repair package initiated a reboot. Its effects were verified separately | Never infer success from a percentage or this error. Recheck the actual state. |
| Large GPT skip or seek fails | Recovery dd could not seek beyond 2 GiB | Use the verified GPT backup and `tail -c 16896` in [rollback](rollback.md). Never infer that a missing secondary copy is harmless. |

> HUMAN ACTION REQUIRED: If ADB is unauthorized, inspect the tablet for the host prompt or recovery UI. Do not leave recovery with a wiped system or unknown BCB. Report the screen before proceeding.

### Sources

| Symptom | Cause or evidence | Response |
| --- | --- | --- |
| XDA returns 403, an attachment is HTML, or the alternative one-click path returns 404 | Automated access was blocked and an old Drive link failed | Inspect in a browser, use [archived sources](downloads.md) for history and verify extracted bytes. Stop if current releases cannot be reviewed. |
| A newer ROM was missed, or a commit title suggests a fix is absent | Only one board or commit subjects were searched | Follow [03](03-choose-rom.md). Inspect both boards, all new replies, the actual build tag and source contents. |
| XDA ZIP hash and GitHub disagree | Mjölnir ZIP replaced on 2026-12-10. Reason unrecorded | Check both current release text and asset digest against 03. Reject the old checksum. |
| Different recovery suggested | 3.5.0_9-1 had reports of a grey logo stall and Play installation trouble | Keep the pinned route. No verified interchangeability of similarly named images. |

### ROMs

| Symptom | Cause or evidence | Response |
| --- | --- | --- |
| 16.0-20210208 loses Wi-Fi within 16 seconds, `Firmware crash` and `wmi is not ready` recur after reboot | AR6004 / ath6kl failed despite release notes. The build used driver 3.5.0.471.002, later branches showed 3.5.0.569 | Back up and review 14.1. Camera, LTE, lock-screen boot loops, thermal control, battery reporting, zram and signature spoofing were unresolved in the 16.0 list. |
| Mjölnir `No space left on device` or `ERROR writing system.` | Stock p22 holds 1308622848 bytes. Used data alone was 1669087232 bytes. The ZIP updater also passed a sparse image directly to dd | Stop. A failed sideload may already have damaged system. Preserve the original backup. Follow [04b](04b-mjolnir.md) only on the exact supported geometry. |
| Bad filesystem or mismatching raw digest | Writing sparse bytes or converting straight to a block device may leave old blocks | Expand on the host, verify the full 3758096384-byte file and compare the entire partition after sync. |
| Generic boot image loops | The release requires its special boot image | Check `boot_mjolnir.img` and the 3698 × 2048-byte boot readback. |
| Author's partition script missing or `twrp format` unavailable | No published repartition script was found in the review. The tested TWRP offered wipe only | Use the guarded rehearsal, compare the table and reboot into recovery before the exact new geometry checks and mke2fs. |
| Screen-off or long-run Wi-Fi uncertain despite source changes | Source included a Hotspot 2.0 GAS disable property, module recovery and a watchdog. The underlying framework patch was missing from the inspected tree | Treat reliability as unverified. Keep USB control. |

### Postinstall

| Symptom | Cause or evidence | Response |
| --- | --- | --- |
| Unknown checkpoint during SSH use | USB closure can be blocked even with the cable connected | First turn off Wi-Fi on the tablet. Keep it isolated, preserve evidence and seek supervised review per [05](05-postinstall-14.1.md). |
| Root access missing | Merely changing the development setting did not expose the option | Use the tablet's Build number and ADB only option in [05](05-postinstall-14.1.md). |
| Successful remount command but writes fail, `ext4_has_uninit_itable` then `Aborting journal` | Kernel 3.4 refused a writable transition with uninitialized inode tables. A clean e2fsck alone did not initialize them | Back up, initialize with `init_itable=0` in TWRP and check each group flag plus unmounted e2fsck in 05. Repeat after reflashing. |
| `bad ownership or modes for directory /data` | Android owns the parent as system. StrictModes rejected keys | Use the restricted key-only configuration, root-owned directory and verified host pin in 05. |
| SSH logcat/date warnings, failed listener detection or no service after logout | Missing Android environment, toybox netstat also listed ESTABLISHED, or the child inherited terminal descriptors | Set ANDROID_DATA and ANDROID_ROOT, require LISTEN and use detached service scripts with redirected streams. Plain backgrounding once blocked ADB. |
| `scp` subsystem failure, `ps -A` bad PID, watcher shown as `sh` | No SFTP subsystem, limited process tools | Use ADB pull/push or SSH cat. Check PID file and `/proc/<PID>/cmdline`. Avoid broad `pkill -f`, which matched the invoking SSH command and disconnected it with exit 255. |
| Debian command, DNS or APT fails | Android lacked chroot, the temporary launcher was not executable, resolv.conf was a broken link and network access needed Android groups | Use `/system/xbin/debian`, the Debian loader, a valid resolver and the group setup. Do not depend on systemd. |
| IMS_FATAL repeats every 20 seconds | IMS services polled on a Wi-Fi-only device | Use 05 stabilization on the verified Wi-Fi model. Leave rild alone. |
| DSI status errors, Wi-Fi Error -95 or false crash count | DSI messages occurred during boot only. Wi-Fi logging was unsupported. "Enable Firmware crash notify" is informational | Check whether errors continue after boot. Exclude notification enablement from crash counts. |
| No deep suspend or overnight log gap | USB charging wake sources prevented suspend. One overnight run logged `oem-1` after an orderly shutdown and did not boot again until Power was pressed. Initiator unknown. Host monitoring had also stopped | Preserve `/proc/last_kmsg`, boot IDs and independent host logs. Do not claim unattended reliability. |
| Empty or stale scan results, missing weak 5 GHz networks | Location was required. Direct socket and cached dumpsys results were unreliable | Enable approved location access. On 14.1 the global `wpa_cli -g @android:wpa_wlan0 IFNAME=wlan0` interface worked. Check fresh scan completion and compare repeated samples. |
| Dashboard stopped after logout, no gateway or missing ping | Attached processes ended with SSH. Default route was in a separate table | Use setsid with redirected streams and `ip route show table all`. Discard measurements without a gateway. |
| Blurred or overlapping labels, unreliable direction, heavy browser video | Repeated translucent drawing blurred text. Nearby points overlapped. There was no magnetic heading. Video bottleneck unverified | Clear each frame. Treat distance/heading as estimates. Only silent H.264 1080p30 was demonstrated. 60 fps and browser causes remain unverified. |

> HUMAN ACTION REQUIRED: For a separate sleep test disconnect USB only after Android is stable and no writes are active. For a confirmed overnight stop with intact boot images, inspect the screen before using Power.

### Tuning

| Symptom | Cause or evidence | Response |
| --- | --- | --- |
| `adb root` refused, SSH test fails with `Unable to shield host key` or `ssh_digest_start` | ADB root disabled by setting. SHA-512 fingerprinting failed with three bundled crypto copies while SHA-256 and MD5 worked | Use [06 USB su](06-mjolnir-tuning.md). Further crypto impact unverified. Leave TCP ADB off by default. Authentication was disabled and temporary firewall rules did not survive reboot. See the restricted [optional session and closure](06-mjolnir-tuning.md#d-optional-network-access-disabled-by-default). |
| Remote connection stalls or a restriction seems effective | A pending approval once blocked a relay. Relayed clients appeared to share a source address | Use direct USB and verify real source addresses. Do not infer access control from a relayed test. |
| Screen-off Wi-Fi disconnects, NO-CARRIER, local DEAUTH_LEAVING | Reconnected on wake. A suspend setting plus wake lock helped briefly, then failure recurred | Wake the screen and inspect over USB. Cause and lasting fix unverified. |
| `splice failed: EINVAL` | Streamed APK install failed on this kernel | Push a verified APK then install locally with `pm install -r` per 06. |
| Two ten-second spooler waits, role errors or vanished shortcuts | Disabling packages affected dependencies | Restore Print Spooler and Seedvault. Recheck Contacts, Glimpse and calendar roles. |
| WifiHAL -3 or `smd_pkt_open rc:-110` | Repeated unsupported capability queries or modem polling | Leave services alone. Changing them may affect roaming, sound or Bluetooth. |
| High load with low CPU, unexpectedly fast results | Display/audio D-state waits, unmatched uptime, launcher force-stop or a changed benchmark | Use matched pairs, verify script hashes and leave the launcher and SystemUI running. |
| Diagnostics unexpectedly launch a daemon | Lost shell quoting executed names such as `time_daemon` and `rmt_storage` | Stop the experiment. Record the PID, verify ownership before stopping any accidental instance, and quote filter patterns. |

## Expected output

A documented symptom, cause or explicit uncertainty, preserved evidence and one safe next checkpoint. Resume only after its expected values are present.

## If it fails

Stop further writes. Keep the device powered in its current recoverable mode. Review [rollback](rollback.md) and report the last known state, observed discrepancy and unavailable evidence.

## Verified status

2026-12-12 to 13 • Historical observations include both devices, earlier failed attempts and identified external reports. **Unverified:** unresolved causes, third-party anecdotes, new remedies and recurrence rates.
