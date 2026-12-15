---
step_id: '05'
requires: ['04a']
destructive: true
manual_gate: true
verify:
  - 'Pinned USB transport reports booted thor, exact LineageOS 14.1 build and UID 0.'
  - 'USB checks establish no legacy SSH listener or startup hook before Wi-Fi is enabled.'
  - 'Each selected substep passes its independent postcondition below.'
  - 'Optional SSH remains closed unless explicitly opened and verified for this session.'
on_unknown: stop
---

# 05. LineageOS 14.1 post-install

## Preconditions

> HUMAN ACTION REQUIRED: If **any checkpoint is unknown** or the USB connection is lost during SSH use, **turn Wi-Fi off immediately on the tablet itself**, before trying a USB command. Keep Wi-Fi off. An unresolved checkpoint can block `identity.py` and `setup.sh ssh-close` even after reconnecting. Preserve evidence and the lock for supervised recovery. Assume SSH may still be listening until independently checked.

Complete [04a, install LineageOS 14.1](04a-lineage-14.1.md). Start in normal Android with USB connected and Wi-Fi off. Run the host commands from the repository root in Git Bash. Keep host work files, backup hashes, ADB transport IDs, SSH public keys and address output private.

> HUMAN ACTION REQUIRED: Confirm the tablet has booted into LineageOS 14.1 and approve the USB debugging prompt on the tablet for this host. Turn Wi-Fi off and keep it off through the offline SSH check below. Leave ADB over the network disabled. Use USB for setup, verification and logs.

Use the pinned `ADB`, `ANDROID_SERIAL`, `HDX_WORK` and `HDX_SESSION` values from stage 00. The script requires the recorded USB serial and verifies the private device inventory again after an adbd restart. Set `HDX_PYTHON` if Python 3 uses a different command name on this PC. The Debian stage also needs `gpg` and `xz` on the host.

~~~bash
export MSYS_NO_PATHCONV=1
source scripts/recovery.sh
python -B scripts/identity.py check device
"$ADB" devices
"$ADB" -s "$ANDROID_SERIAL" shell getprop ro.product.device
"$ADB" -s "$ANDROID_SERIAL" shell getprop ro.cm.version
"$ADB" -s "$ANDROID_SERIAL" shell getprop sys.boot_completed
"$ADB" -s "$ANDROID_SERIAL" shell settings get global wifi_on
~~~

Expect exactly one ADB transport marked `device`, `thor`, build `14.1-20220317-UNOFFICIAL-thor`, boot completion `1` and Wi-Fi setting `0`. A missing serial, identity mismatch or unreadable evidence stops the stage.

Read [rollback](rollback.md). Before repairing the system or changing SSH, verify a fresh backup of installed 14.1 system, data and boot on both media using the section below. Preserve any existing `/data/ssh` data, `/data/local/userinit.sh` and `/system/xbin/debian` if applicable. An existing unrelated boot hook causes the installer to stop for a manual merge.

## Rollback limits

| Target and potential loss | Required private backup or baseline | Hardware restore evidence |
| --- | --- | --- |
| Stock-size p22 filesystem and prior `/system/xbin/debian`. Repair can overwrite ext4 metadata and damaged files. | Same tablet's verified, current TWRP system backup on its original map, including every split segment. | **Unverified**. The repair was observed on hardware. Restoring the saved system after a failed repair was not recorded. |
| `/data/ssh` keys and configuration, boot hook, Debian files, stabilization and display settings. | Off-device data backup, copies of every existing target file and the prior values for changed settings. Keep keys private. | **Unverified**. The optional SSH teardown below closes the service and keeps its files. Restoring prior post-install settings and files was not recorded. |

Track each modifying substep separately under its ID in the private session state file. On interruption first isolate the tablet as above, then record `unknown`. A later substep requires its own approval after the preceding postcondition passes.

## Commands

### 1. Enable ADB root

> HUMAN ACTION REQUIRED: For `05.root`, record the prior root setting. In Settings, tap About tablet > Build number seven times to expose Developer options. In Developer options choose Root access > ADB only and approve the prompt. If the ROM offers no such option, stop and report the exact build.

~~~bash
bash scripts/setup.sh root
"$ADB" -s "$ANDROID_SERIAL" shell id -u
~~~

### Back up the installed 14.1 system, data and boot

Use this procedure before system repair or the first change in the planned SSH setup, including legacy cleanup and SSH-only setups. Skip the system write probe for SSH-only use. Keep Wi-Fi off. Enter the planned TWRP and repeat the live identity, version and partition checks in [02 A](02-twrp.md#a-first-entry-or-normal-return). If [02 B](02-twrp.md#b-fallback-only-from-a-rooted-unlocked-android-with-known-twrp) is needed, use `05.enter` for that action. Follow the space, mount and log checks in [rollback A](rollback.md#a-before-either-rom-or-changing-recovery). The pre-ROM backup cannot satisfy this step.

> HUMAN ACTION REQUIRED: Mount data in TWRP if needed. Confirm data is readable, the backup name is unused and the two host destinations are on separate media. Replace the separate-media placeholder before running the commands.

~~~bash
recovery
export HDX_REPAIR_COPY='<NEW_DIRECTORY_ON_SEPARATE_MEDIA>'
[[ ! -e "$HDX_WORK/source-SDB.json" && ! -L "$HDX_WORK/source-SDB.json" ]]
[[ ! -e "$HDX_WORK/before_repair" && ! -L "$HDX_WORK/before_repair" ]]
[[ ! -e "$HDX_REPAIR_COPY" && ! -L "$HDX_REPAIR_COPY" ]]
r 'for path in /data/media/0/TWRP/BACKUPS/*/before_repair; do [ ! -e "$path" ] && [ ! -L "$path" ] || exit 1; done'
r 'twrp backup SDB before_repair'
r 'ls -l /data/media/0/TWRP/BACKUPS/*/before_repair/'
~~~

> HUMAN ACTION REQUIRED: Confirm the recovery log reports a successful system, data and boot backup for this tablet. Unmount System in TWRP. Confirm the actual source directory and replace the placeholder below before use.

~~~bash
idle 22 system
SDB_SOURCE='/data/media/0/TWRP/BACKUPS/<CONFIRMED_BACKUP_DIRECTORY>/before_repair'
python -B scripts/backup_inventory.py capture SDB "$SDB_SOURCE"
a pull "$SDB_SOURCE" "$HDX_WORK/before_repair"
python -B scripts/backup_inventory.py check SDB "$HDX_WORK/before_repair"
cp -R "$HDX_WORK/before_repair" "$HDX_REPAIR_COPY"
python -B scripts/backup_inventory.py check SDB "$HDX_REPAIR_COPY"
~~~

Require `BACKUP_SOURCE_OK` for the capture before pulling and for each copy check. Keep both copies and the captured inventory. Reread both copies with those two `check SDB` commands before the applicable write approvals. Stop if either copy cannot be verified or the set predates intervening work that changed the installation. The helper captures one SDB source inventory per attempt. If another fresh set is needed, preserve the existing evidence and stop for a reviewed plan.

**For repair**, stay in recovery and return to [the repair instructions](#2-test-system-writes). Skip the SSH reboot below.

**For SSH**, confirm 14.1 and its boot image are still bootable. Follow [02 D](02-twrp.md#d-before-returning-to-android) with `05.clear` if the recovery request needs clearing. Require exactly 2048 zero bytes on p5 before the reboot.

~~~bash
recovery
part 5 4
a exec-out 'cat /dev/block/mmcblk0p5' | python -B -c 'import sys; sys.exit(sys.stdin.buffer.read() != bytes(2048))'
a reboot
~~~

> HUMAN ACTION REQUIRED: Confirm Android is running with Wi-Fi off and approve USB debugging if prompted.

Repeat the device, build, boot and Wi-Fi checks in the preconditions. If USB root needs to be restored, use `a root` with the previously approved ADB root setting. Wait for the single pinned `device` transport and require `one_thor device`, including UID 0. Repeat the offline SSH check before joining Wi-Fi.

### Check SSH over USB before enabling Wi-Fi

Keep Wi-Fi off. The old setup called `/data/ssh/run-sshd.sh` from `/data/local/userinit.sh` at boot. Its supervisor could restart the server even when port 22 looked closed. Check both the startup path and current processes. Review any extra boot scripts or service managers installed on this tablet over USB before proceeding.

~~~bash
r 'ls -la /system/etc/init.d /data/local'
bash scripts/setup.sh offline-check
~~~

Require `OFFLINE_SSH_CHECK_OK`. The check requires `wifi_on=0`, verifies the known startup files against this checkout and looks for legacy SSH processes and port 22 listeners in both kernel TCP tables. The known hook and its helpers can be absent. Unknown scripts, unreadable data or extra startup mechanisms whose behavior cannot be confirmed keep Wi-Fi off.

> HUMAN ACTION REQUIRED: If the known older SSH service is active and all checkpoints are resolved, keep Wi-Fi off, verify both copies of the fresh 14.1 backup above and preserve the existing launcher and configuration. Approve only `05.ssh-close-legacy`. Run `bash scripts/setup.sh ssh-close-legacy` to replace the launcher and stop that service. Require `SSH_CLOSED` and the [USB firewall and listener checks](#optional-open-and-close-key-only-ssh-for-one-session). Reserve `05.ssh-close` for the later optional session.

Preserve an old `userinit.sh` before disabling its startup entry. Use the commands below only for the known legacy hook at this exact path. A symlink or other unexplained hook requires review before changes.

~~~bash
python -B scripts/identity.py check device
r 'test -f /data/local/userinit.sh && test ! -L /data/local/userinit.sh && echo LEGACY_HOOK_FILE' | grep -Fx LEGACY_HOOK_FILE
saved_hook=$(mktemp -d "$HDX_WORK/legacy-hook.XXXXXXXX")
a pull /data/local/userinit.sh "$saved_hook/userinit.sh"
test -s "$saved_hook/userinit.sh"
a exec-out 'cat /data/local/userinit.sh' | cmp - "$saved_hook/userinit.sh"
~~~

> HUMAN ACTION REQUIRED: To disable the known legacy startup action, approve only `05.disable-legacy-hook` on this tablet. It moves the active `userinit.sh` and disables all of its startup actions. Confirm its off-device copy matched and verify both copies of the fresh 14.1 backup above. Require the move marker, absence at the active path and a new offline check. Restoration is Unverified. Keep Wi-Fi off.

~~~bash
python -B scripts/identity.py check device
test "$(r 'settings get global wifi_on')" = 0
a exec-out 'cat /data/local/userinit.sh' | cmp - "$saved_hook/userinit.sh"
r 'set -e; file=/data/local/userinit.sh; test -f "$file" && test ! -L "$file" || exit 1; dest=$(mktemp -d /data/local/hdx-hook.XXXXXXXX); mv "$file" "$dest/userinit.sh" && test -s "$dest/userinit.sh" && test ! -e "$file" && test ! -L "$file" && echo LEGACY_HOOK_DISABLED' | grep -Fx LEGACY_HOOK_DISABLED
bash scripts/setup.sh offline-check
~~~

> HUMAN ACTION REQUIRED: Keep Wi-Fi off for USB work. For Debian or the optional SSH session, enable it only after the USB check passes and the startup review is complete. Recheck offline after any reboot, repair or startup change that could invalidate those observations.

### 2. Test system writes

Only Debian needs the launcher in `/system`. Skip this test if you need only USB root or optional SSH.

~~~bash
"$ADB" -s "$ANDROID_SERIAL" shell cat /sys/class/block/mmcblk0/queue/logical_block_size
"$ADB" -s "$ANDROID_SERIAL" shell cat /sys/class/block/mmcblk0p22/size
~~~

The geometry must report `512` and `2555904`. The test creates a temporary probe file on the verified stock system filesystem and remounts it read-only.

> HUMAN ACTION REQUIRED: For `05.system-rw`, approve one write probe on this tablet's p22 system filesystem. The probe creates and removes its own file. Have the checked system backup ready. Success means `SYSTEM_RW_OK` and an independent mount check confirms read-only p22.

~~~bash
bash scripts/setup.sh system-rw
"$ADB" -s "$ANDROID_SERIAL" shell cat /proc/mounts
~~~

If the probe failed, inspect the kernel log before attempting any repair.

~~~bash
"$ADB" -s "$ANDROID_SERIAL" shell dmesg |
  grep -E 'ext4_has_uninit_itable|Aborting journal|read-only'
"$ADB" -s "$ANDROID_SERIAL" shell tune2fs -l /dev/block/mmcblk0p22 |
  grep -E 'state:|FS Error count'
~~~

For the recorded uninitialized inode table or a documented ext4 error flag, use [02, TWRP](02-twrp.md) to enter the tested TWRP 3.2.3-1 and handle the private misc backup and bootloader message under `05.enter` if needed. Stop for supervised recovery on any unresolved checkpoint. Other probe failures require diagnosis first.

Complete the [installed 14.1 backup](#back-up-the-installed-141-system-data-and-boot) above. Keep both verified copies through repair and the new write probe. Set `HDX_SYSTEM_BACKUP` to the checked system backup file. Set `HDX_SYSTEM_BACKUP_SHA256` to its digest from the matching `.sha2` file. For a split system backup, verify every chunk independently and pass the first chunk and its matching digest to the command.

~~~bash
export HDX_SYSTEM_BACKUP="<PRIVATE_SYSTEM_BACKUP_FILE>"
export HDX_SYSTEM_BACKUP_SHA256="<VERIFIED_SYSTEM_BACKUP_SHA256>"
"$ADB" -s "$ANDROID_SERIAL" get-state
"$ADB" -s "$ANDROID_SERIAL" shell getprop ro.twrp.version
~~~

Expect `recovery` and `3.2.3-1`. This repair branch requires the tested version. Run the inode initialization step only when diagnosis supports it. The script matches p22 by kernel major and minor device numbers in both mount namespaces and checks the ext4 group descriptors before mounting and after unmounting.

> HUMAN ACTION REQUIRED: Unmount System in TWRP and verify the p22 check below. Keep Wi-Fi off before rebooting to Android for the offline check. Stop if the mount state cannot be verified.

~~~bash
recovery
"$ADB" -s "$ANDROID_SERIAL" shell -T 'sh -s -- 22' < scripts/idle.sh | grep -Fx IDLE_OK
~~~

> HUMAN ACTION REQUIRED: For `05.system-init-itable`, approve one p22 inode-table initialization. The read-write mount can change filesystem metadata. Verify the current 14.1 backup for this tablet. Restoration is unverified. Success means `SYSTEM_INODES_INITIALIZED`, an empty `pending=[]` list and p22 unmounted.

~~~bash
bash scripts/setup.sh system-init-itable
~~~

For a documented ext4 error flag or another diagnosed repair that specifically requires `e2fsck -fy`, recheck identity, backup and mount state. Keep the filesystem unmounted.

> HUMAN ACTION REQUIRED: For `05.system-repair`, approve one p22 filesystem repair. The repair can rewrite metadata and discard damaged entries. Verify the current 14.1 backup for this tablet. Restoration is unverified. Success requires the exit-code and readback checks below.

~~~bash
bash scripts/setup.sh system-repair
~~~

After a successful repair, follow [02 D](02-twrp.md) under `05.clear` to verify the BCB and obtain separate approval if it needs clearing. Then run `a reboot` and wait for Android.

> HUMAN ACTION REQUIRED: Approve USB debugging if prompted and confirm Android is running.

> HUMAN ACTION REQUIRED: For `05.system-rw-recheck`, repeat the earlier p22 probe gate with fresh approval and the same independent mount check. Run `bash scripts/setup.sh system-rw-recheck` once. After a ROM reinstall, verify the system mount afresh.

### 3. Install Debian 13 armhf

Complete the offline SSH check above before connecting the tablet to Wi-Fi for Debian. Keep ADB over USB.

Use [downloads](downloads.md) to retrieve one exact Linux Containers Debian trixie armhf default build. Keep `rootfs.tar.xz`, `SHA256SUMS` and `SHA256SUMS.asc` from that same directory. Obtain the [LXC build-signing public key](https://keyserver.ubuntu.com/pks/lookup?op=get&search=0xE7FB0CAEC8173D669066514CBAEFF88C22F6E216) and record the directory URL together with the digest from the signed manifest. The expected signer fingerprint from the source record is `E7FB0CAEC8173D669066514CBAEFF88C22F6E216`. Check both host and device free space for the uncompressed tar and a new staging directory before running this stage.

~~~bash
export HDX_DEBIAN_DIR="<PRIVATE_DEBIAN_RELEASE_DIRECTORY>"
export HDX_LXC_KEY_FILE="<LXC_SIGNING_PUBLIC_KEY_PATH>"
export HDX_DNS_IP="<GATEWAY_IP>"
df -h "$HDX_WORK"
"$ADB" -s "$ANDROID_SERIAL" shell df -h /data
~~~

> HUMAN ACTION REQUIRED: For `05.debian`, approve setting up Debian on this tablet. The installer updates the launcher on p22 and modifies Debian packages and configuration on p23. Verify backups of any previous launcher and Debian files. Restoration is unverified. Success requires `DEBIAN_OK`, a read-only system mount and a working Debian version and Python check over USB.

~~~bash
bash scripts/setup.sh debian
"$ADB" -s "$ANDROID_SERIAL" shell cat /proc/mounts
"$ADB" -s "$ANDROID_SERIAL" shell debian python3 -V
~~~

Set `HDX_DNS_IP` to the router's IPv4 address if it provides DNS, or to a DNS resolver that this tablet can reach. The installer verifies the signed manifest and rootfs hash before unpacking a new rootfs. It stages the extraction under `/data` and keeps an existing Debian tree. Failed extractions may leave staging files for inspection. The launcher uses Debian's ARM loader and `chroot`, since this Android build lacks `chroot`.

The Debian setup uses Android's Internet group IDs and configures APT to run without its download sandbox. Run trusted Debian packages in this root chroot. The chroot shares Android's kernel, devices and mounted storage. Run commands directly with `debian <command>`. Systemd was unavailable in the recorded chroot.

### 4. Enable stabilization and verify

The optional stabilization stage stops the three IMS services observed logging repeatedly on the Wi-Fi-only tablet, leaves `rild` alone and starts a local diagnostic log.

> HUMAN ACTION REQUIRED: For `05.stabilize`, approve replacing the tablet's diagnostic script and stopping those services. Check the saved boot hook and previous script. Restoration is unverified. Success requires `WATCH_RUNNING` and a watcher command line that matches the installed script. If the local time is incorrect, select the desired time zone in Android Settings.

~~~bash
bash scripts/setup.sh stabilize
~~~

Check and read the log over USB. This check also works if the optional SSH and Debian stages were skipped. Read the watcher log only if the watcher was installed.

~~~bash
bash scripts/setup.sh check
bash scripts/setup.sh watch
~~~

### Optional. Open and close key-only SSH for one session

SSH and ADB over the network are closed by default. The revised boot hook starts no SSH listener. Use USB for ordinary work. Keep ADB over the network disabled throughout. Use SSH only on an isolated trusted Wi-Fi network with no forwarding or guest access. Determine the tablet's WLAN IPv4 address and the chosen PC's source IPv4 address on that network. The source address of any traffic translated by a router may differ from the PC's actual address. Do not allow a router address or shared network prefix.

Complete the [installed 14.1 backup](#back-up-the-installed-141-system-data-and-boot) even for SSH-only use. Complete the offline SSH check and review the startup files before joining Wi-Fi. When migrating from an older setup, keep Wi-Fi off while closing the previous listener. The close command stops the tracked supervisor and installs the revised launcher. Disable the old boot hook separately as described above before connecting. Preserve the old files privately before replacing them.

Use one Ed25519 public key already held by the PC. Keep its private key there and load it into the SSH agent if it needs a passphrase. `HDX_SSH_IDENTITY` can select a different local identity file. The installer writes restrictive root-owned files under `/data/ssh` and uses `StrictModes no` for the ROM's system-owned `/data` parent. It pins the tablet's Ed25519 host key over USB before opening any listener.

> HUMAN ACTION REQUIRED: For `05.ssh-open`, approve root SSH for this single PC and session. Verify both copies of the fresh 14.1 backup, the backup of existing `/data/ssh` files, both private IPv4 addresses and the PC public key. Success requires an IPv4 listener bound to the tablet's WLAN address, an exact `wlan0` and PC `/32` allow rule before a deny rule, and a pinned key-only login that returns UID 0.

~~~bash
export HDX_DEVICE_IP="<DEVICE_IP>"
export HDX_SSH_CLIENT_IP="<HOST_WLAN_IPV4>"
export HDX_SSH_PUBLIC_KEY="<HOST_ED25519_PUBLIC_KEY_PATH>"
bash scripts/setup.sh ssh-open
"$ADB" -s "$ANDROID_SERIAL" shell iptables -S INPUT
"$ADB" -s "$ANDROID_SERIAL" shell iptables -S HDX_SSH
"$ADB" -s "$ANDROID_SERIAL" shell netstat -ltn
~~~

Require `SSHD_LISTEN` and confirm the jump to `HDX_SSH` for TCP port 22 is first in INPUT. The chain accepts only the configured PC's IPv4 `/32` on `wlan0` and drops all other packets directed to that port. The listener must use only the tablet's configured WLAN IPv4 address. Verify `05.ssh-open` only after the independent checks. If the address, interface, pinned key or rules change, turn Wi-Fi off locally first and stop for review.

> HUMAN ACTION REQUIRED: For `05.ssh-close`, end the SSH session and close the listener over USB. This closes tablet TCP port 22 and stops the tracked server while retaining the configuration and keys. Success requires a TCP port 22 drop for every source and no listener.

~~~bash
bash scripts/setup.sh ssh-close
"$ADB" -s "$ANDROID_SERIAL" shell iptables -S INPUT
"$ADB" -s "$ANDROID_SERIAL" shell iptables -S HDX_SSH
"$ADB" -s "$ANDROID_SERIAL" shell netstat -ltn
~~~

Require `SSH_CLOSED`, the same first INPUT jump, a chain containing only `DROP` rules and no `LISTEN` on TCP port 22. Open and close both require USB root and working firewall tools. If startup cleanup or shutdown cannot be verified, first switch Wi-Fi off on the tablet, mark the step `unknown` and preserve evidence for supervised review. Do not rely on USB closure. Lack of output from a host command alone cannot establish closure. The revised SSH procedures are **Unverified** on hardware.

### Optional. Show Wi-Fi networks on boot

> HUMAN ACTION REQUIRED: Confirm this tablet is intended as a display and approve its location permissions and keeping the screen awake on external power. For automatic access after reboot, use the device's own screen lock settings if appropriate and allowed by its owner.

Download the specific WiFiAnalyzer APK listed in [downloads](downloads.md).

> HUMAN ACTION REQUIRED: For `05.wifi-board`, approve the APK install or replacement, location settings and boot display action for this tablet. Record the prior settings and save any previous hook or kiosk script. Restoration is unverified. Success requires `Success` from the installer, the expected app on-screen and a plugged-in display value of `7`.

~~~bash
export HDX_WIFI_APK="<WIFIANALYZER_3_3_1_APK_PATH>"
bash scripts/setup.sh wifi-board
"$ADB" -s "$ANDROID_SERIAL" shell settings get global stay_on_while_plugged_in
~~~

This stage installs WiFiAnalyzer, grants location access, enables the network location provider, sets the plugged-in display option and installs the boot action.

## Expected output

| Stage | Pass condition |
| --- | --- |
| `root` | `ROOT_OK` and `id -u` prints `0`. |
| `offline-check` | `OFFLINE_SSH_CHECK_OK` with Wi-Fi off, confirmed startup files and no legacy SSH listener or supervisor. |
| `system-rw` | `SYSTEM_RW_OK` and the system is read-only again. |
| `system-init-itable` | `SYSTEM_INODES_INITIALIZED`, final `pending=[]` and unmounted p22. |
| `system-repair` | Filesystem check reports `e2fsck=0` or `e2fsck=1`, final `pending=[]`, then `SYSTEM_REPAIRED_CLEAR_BCB_PER_RUNBOOK`. The device remains in TWRP for the documented exit steps. |
| `ssh-open` | `SSHD_LISTEN` after the firewall, USB-derived host pin, single IPv4 listener and root login all pass. |
| `ssh-close` | `SSH_CLOSED`, drops on TCP port 22 and no listener. |
| `debian` | Debian 13 release text, a Python 3 version and `DEBIAN_OK` after a successful HTTPS check. |
| `stabilize` | `WATCH_RUNNING` and a live `/proc/<PID>/cmdline` matching `/data/local/hdx-watch.sh`. |
| `check` | LineageOS 14.1 build and UID `0` over USB, ADB TCP properties disabled, optional Debian and Python checks, and `POSTINSTALL_OK`. |
| `watch` | Private status log with Wi-Fi, SSH, battery, memory, firmware crash and suspend indicators. |
| `wifi-board` | APK install reports `Success`, WiFiAnalyzer opens and the plugged-in display setting reports `7`. |

## If it fails

> HUMAN ACTION REQUIRED: If ADB is `unauthorized`, verify this computer on the tablet and approve its USB debugging request.

- For a TWRP state, use the recovery procedure. `adb wait-for-device` can hang in this recovery and does not replace checking for `recovery`. [Post-install failures](known-failures.md#postinstall)
- For ext4 journal aborts or an unexpected `e2fsck` exit code, preserve the log and backup. In recovery, stop before rebooting and inspect the mount state, backup and BCB with [02, TWRP](02-twrp.md). The repair command leaves recovery exit to a separate checked step. [Post-install failures](known-failures.md#postinstall)
- For SSH listener failures, read `/data/ssh/run.log` over USB and check the configured address is assigned on `wlan0`. The ROM's `netstat -ltn` can include established connections. Require the local address and port with the final state `LISTEN`. For a host key mismatch, check over USB that this is the same tablet and inspect its host public key. [Post-install failures](known-failures.md#postinstall)
- If Debian signature, signer or hash validation fails, stop before extraction. For an APT or DNS failure, test the supplied DNS resolver and inspect `/etc/resolv.conf` inside the chroot. If installation is interrupted, inspect the staging paths before retrying. Preserve existing Debian data. [Post-install failures](known-failures.md#postinstall)
- If the Wi-Fi list is empty, check location permission and the network location provider. [Post-install failures](known-failures.md#postinstall)

> HUMAN ACTION REQUIRED: For sleep tests, disconnect USB only after all writes have finished in normal Android. USB and charging wakeup sources prevented deep suspend in the recorded tests.

## Verified status

| Scope | Status |
| --- | --- |
| ADB root, bundled OpenSSH and Debian 13 chroot | The source record shows these working on the first tablet with LineageOS 14.1 during 2026-12-12 to 2026-12-13. APT, Python 3 and HTTPS worked on the Android 3.4 kernel. |
| Ext4 inode table initialization and read-back | The manual procedure worked on the first tablet. Ten groups reported the initialized flag and the Android write probe succeeded. The later source script's revised automated root, system and Debian paths remained untested on hardware as of 2026-12-13. |
| SSH restart, stabilization and checks | The source versions were exercised on 2026-12-13. The SSH listener returned with a new server PID after it was stopped. |
| WiFiAnalyzer | The original kiosk setup reopened the app after boot on 2026-12-13. The repository uses Android Settings for any screen lock changes. |
| This repository's scripts and fresh-install path | **Unverified on hardware.** The source scripts were never run end to end from a fresh 14.1 installation. The new USB startup and listener checks, portable script, WLAN-specific binding, USB-derived SSH host pinning and guarded recovery repair require an end-to-end hardware test. |
