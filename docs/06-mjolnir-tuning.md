---
step_id: '06'
requires: ["04b"]
destructive: true
manual_gate: true
verify: ["same boot ID per trial","measured result and prior values rechecked","network listeners closed"]
on_unknown: stop
---

# 06. Mjölnir tuning

This stage is optional. It starts after [Mjölnir boots](04b-mjolnir.md). Work on one change at a time and keep USB ADB available throughout. The commands below use PowerShell on the host.

**Ready-made option:** [HDX Pack v6](https://github.com/IFD-OCO/mjolnir-thor-addon/releases/tag/v6) packages the boot, CPU and screen-off Wi-Fi changes measured on the reference tablet as a TWRP install/uninstall ZIP pair. Follow its README compatibility checks. If v4 or v5 is installed, remove it with its own uninstall ZIP first. The manual trials below remain for changes the pack does not cover.

**[Rollback limits](rollback.md)** — Save prior settings, package states, app data and firewall rules. Print Spooler and Seedvault were re-enabled on the tablet. Exact settings and firewall restoration are Unverified.

## Preconditions

> HUMAN ACTION REQUIRED: Unlock the tablet, enable USB debugging, and authorize the host on the tablet if prompted. Keep the screen on and connect USB power. Confirm which features must remain available before trying optional package changes.

Carry over the private `HDX_WORK`, `HDX_SESSION`, `ANDROID_SERIAL` and `ADB` environment from 00 in this shell. Repeat the inventory comparison after USB reconnects and before each change.

```powershell
$Work = $env:HDX_WORK
$Adb = $env:ADB
$Serial = $env:ANDROID_SERIAL
python.exe -B .\scripts\identity.py check device
if ($LASTEXITCODE) { throw 'Wrong stage 00 identity or resized layout' }
$UsbSerial = (& $Adb -d get-serialno | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $UsbSerial -ne $Serial) { throw 'Expected one USB tablet matching ANDROID_SERIAL.' }
$State = (& $Adb -s $Serial get-state | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $State -ne 'device') { throw 'USB ADB is unavailable or unauthorized.' }
$Product = (& $Adb -s $Serial shell getprop ro.product.device | Out-String).Trim()
$Android = (& $Adb -s $Serial shell getprop ro.build.version.release | Out-String).Trim()
$BuildType = (& $Adb -s $Serial shell getprop ro.build.type | Out-String).Trim()
$BootComplete = (& $Adb -s $Serial shell getprop sys.boot_completed | Out-String).Trim()
$Root = (& $Adb -s $Serial shell 'su 0 id' | Out-String).Trim()
if ($Product -ne 'thor' -or $Android -ne '16' -or $BuildType -ne 'userdebug' -or $BootComplete -ne '1' -or $Root -notmatch '^uid=0\(') {
    throw 'Expected a booted Android 16 thor userdebug build with root via su 0.'
}
& $Adb -s $Serial shell getprop ro.lineage.version
& $Adb -s $Serial shell getprop ro.build.display.id
& $Adb -s $Serial shell dumpsys battery
```

Confirm the release against the build installed in stage 04b and check for USB power in the battery output. `adb root` was refused by the system setting on the reference build. The existing userdebug `su 0` command returned `uid=0(root)` with `context=u:r:su:s0`. The reference build also reported permissive SELinux and ADB authentication disabled. For normal operation keep ADB on USB and leave TCP ADB and SSH disabled. Before joining a network check both listener families and the TCP properties as in D.

## Commands

### A. Read the baseline

```powershell
& $Adb -s $Serial shell 'cat /proc/sys/kernel/random/boot_id; cat /proc/loadavg; cat /proc/stat'
& $Adb -s $Serial shell 'cat /proc/meminfo; cat /proc/swaps; ps -A; ps -A | tail -n +2 | wc -l'
& $Adb -s $Serial shell 'top -b -n 1 -m 10; dumpsys cpuinfo; dumpsys battery'
& $Adb -s $Serial shell 'cat /sys/class/thermal/thermal_zone*/temp'
& $Adb -s $Serial shell 'cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor; cat /sys/block/mmcblk0/queue/scheduler'
& $Adb -s $Serial shell 'cat /sys/block/zram0/disksize; cat /sys/block/zram0/comp_algorithm'
& $Adb -s $Serial shell 'settings get global window_animation_scale; settings get global transition_animation_scale; settings get global animator_duration_scale'
& $Adb -s $Serial shell 'settings get global wifi_suspend_optimizations_enabled; pm list packages -f --user 0'
& $Adb -s $Serial shell 'logcat -b crash -d'
```

Keep the baseline, boot ID, package list and logs in private working storage. Read-only shell calls should contain explicit commands such as `ps`, `cat`, `getprop`, `dumpsys` or `logcat -d`. Quote filter patterns and keep daemon names inside a filter pattern or argument. Passing a daemon name as its own shell command can run it.

If using a private benchmark script, compare its tablet-side SHA-256 against the trusted host copy before every use. The command blocks here can be run without that script.

Under comparable conditions, record screen brightness, unlocked screen, foreground app, Wi-Fi, USB power, temperature and effective CPU limit. Allow at least three minutes after boot or a prior experiment and continue only once temperature and load stabilize. Use successive `/proc/stat` readings to interpret CPU utilization and I/O wait. Inspect process state for `D` (uninterruptible wait) when load is high. Keep ordinary runs free of manual cache dropping.

For a Settings launch comparison, use the live device to check that the explicit component resolves, then run the following. Use only a launch with `Status: ok`, `LaunchState: COLD`, the expected activity and a `TotalTime` value. Record rejected runs separately.

```powershell
& $Adb -s $Serial shell 'cmd package resolve-activity --brief -a android.settings.SETTINGS'
& $Adb -s $Serial shell 'am start -W -S -n com.android.settings/.Settings'
```

If the live resolver gives another component, confirm that it belongs to Settings before using it. Jelly and DocumentsUI can be measured after resolving their activities and confirming the apps are enabled. Never force-stop the launcher or SystemUI. For frame timings, reset the target package after it settles, use 20 swipes in a fixed back-and-forth pattern with the same coordinates and duration, allow the view to settle, then collect totals, jank and frame-time percentiles. `gfxinfo` retains only a limited recent frame history (120 frames in the reference plan).

```powershell
& $Adb -s $Serial shell 'dumpsys gfxinfo com.android.settings reset'
# Run the recorded swipe sequence, then read the resulting frame data.
& $Adb -s $Serial shell 'dumpsys gfxinfo com.android.settings'
```

For Wi-Fi stability use 600 samples, or multiple comparable batches across time. Use the gateway of the authorized test network. Leave the screen on for the initial baseline.

```powershell
$Gateway = '<GATEWAY_IP>'
$Address = $null
if (-not [System.Net.IPAddress]::TryParse($Gateway, [ref]$Address) -or $Address.AddressFamily -ne 'InterNetwork') {
    throw 'Enter the test network gateway IPv4 address.'
}
& $Adb -s $Serial shell ping -c 600 $Address.IPAddressToString
```

Record packet loss and latency. For a planned reboot experiment use a normal Android reboot only, at most once in 30 minutes, and time from the reboot command until `sys.boot_completed=1`. Stop after ten minutes without a completed boot. Keep thermal protection, active swap and zram, zygote, persistent properties, network configuration and core packages unchanged. Leave partitioning, recovery and system image writes to their dedicated stages.

### B. Test one change and check the attempted reversal

Use one owner for the experiment. For concurrent operators, the reference plan used a root-owned mode 0700 `/data/local/opt/` and an atomic `mkdir` lock at `/data/local/opt/lock.d`, with owner, start time and experiment in its `owner` file. Stop if a lock has no owner or is more than two hours old and have its owner confirm the device state before resuming.

Before writing anything, put the experiment ID, boot ID, target metric, prior value (including unset), proposed value, apply command and exact rollback into the private ledger and its host copy. Verify the value after applying and after rollback. Stop on a boot ID change or unexpected read-back and recheck state before applying another command. Restore the baseline at the end of every experiment, including successful trials.

Use the [checkpoint commands](../AGENTS.md#private-checkpoints) at each change. For repeated trials append the same fresh suffix to both IDs, for example `06.setting.trial-2` and `06.setting-restore.trial-2`. The two actions require separate approvals.

> HUMAN ACTION REQUIRED: At the apply line approve just `06.setting` for the recorded key. After measurement stop again for `06.setting-restore` before restoring or deleting the value. Check each readback against the plan.

The commands below test one animation setting per trial. Repeat with either other key as a separate trial.

```powershell
$Key = 'window_animation_scale'
if ($Key -notin @('window_animation_scale','transition_animation_scale','animator_duration_scale')) { throw 'Unexpected settings key.' }
$Before = (& $Adb -s $Serial shell settings get global $Key | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $Before -notmatch '^(null|[0-9]+(\.[0-9]+)?)$') { throw 'Unexpected settings value.' }
$Before
# Record Before, the rollback below, and the boot ID before applying.
& $Adb -s $Serial shell settings put global $Key 0.5
& $Adb -s $Serial shell settings get global $Key
# Run the planned measurement before rollback.
if ($Before -eq 'null') {
    & $Adb -s $Serial shell settings delete global $Key
} else {
    & $Adb -s $Serial shell settings put global $Key $Before
}
& $Adb -s $Serial shell settings get global $Key
```

For package experiments, use the live `pm list packages -f --user 0` to map the APK directory to its actual package ID. Inspect its role and dependencies. For example, look for `EasterEgg` and review the APK path and package ID together. Confirm the target is one optional package and that it is enabled for user 0. The snapshot includes the exact prior enabled setting for rollback.

```powershell
& $Adb -s $Serial shell pm list packages -f --user 0 | Select-String -SimpleMatch 'EasterEgg'
$Package = '<PACKAGE_ID>'
if ($Package -notmatch '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$') { throw 'Enter the independently verified package ID.' }
& $Adb -s $Serial shell pm path $Package
& $Adb -s $Serial shell pm list packages -e --user 0 | Where-Object { $_.Trim() -eq "package:$Package" }
& $Adb -s $Serial shell dumpsys package $Package | Select-String 'User 0:'
```

Continue only when the selected package appears in the enabled list and its user-0 line says `installed=true` and `enabled=0` (the manifest default) or `enabled=1` (explicitly enabled). Record which applies and confirm the rollback command before disabling. Run one command at a time and stop if the package name or resulting state differs.

> HUMAN ACTION REQUIRED: Approve only `06.package` to disable the selected package. After measurement stop again for `06.package-restore` and restore only its prior state. Verify both changes.

```powershell
& $Adb -s $Serial shell pm disable-user --user 0 $Package
& $Adb -s $Serial shell dumpsys package $Package | Select-String 'User 0:'
# Measure and check home, Settings, Wi-Fi, USB ADB and the features in use.
# For prior enabled=0, run the following rollback:
& $Adb -s $Serial shell pm default-state --user 0 $Package
# For prior enabled=1, use this rollback instead:
# & $Adb -s $Serial shell pm enable --user 0 $Package
& $Adb -s $Serial shell dumpsys package $Package | Select-String 'User 0:'
```

The following are APK directory names from a draft review. Treat all package candidates as unverified on your build. Leave Print Spooler and Seedvault enabled, following the reference trial's reversions.

| Review group | APK directory names |
| --- | --- |
| Optional features | EasterEgg, MjolnirEgg, PhotoTable, BasicDreams, LiveWallpapersPicker, QuickAccessWallet, PrivateSpace, LocalContactsBackup, SharedStorageBackup, Updater, DeviceAsWebcam, DynamicSystemInstallationService, PrintRecommendationService, BuiltInPrintService, EmergencyInfo, BluetoothMidiService |
| Depends on use | Contacts, Etar, Recorder, Twelve, Gallery2, Glimpse, Camelot, OpenCamera, Jelly, ExactCalculator, DeskClock, AudioFX, Profiles, ThemePicker |
| Keep enabled | TeleService, Telecom, TelephonyProvider, MmsService, BlockedNumberProvider, WAPPushManager, SystemUI, Settings, SettingsProvider, Launcher3QuickStep, PackageInstaller, PermissionController, DocumentsUI, ExternalStorageProvider, MediaProvider and DownloadProvider components, NetworkStack, CaptivePortalLogin, WebView, LatinIME, Shell, FusedLocation, KeyChain, CertInstaller, ContactsProvider, CalendarProvider, LineageSettingsProvider, LineageSetupWizard, IntentResolver, InputDevices, MtpService |

Keep backup, update and printing components when those functions are in use. Contacts, Etar and photo apps can leave missing home shortcuts when disabled. Verify every feature required by the owner. Use package state changes and leave the installed APKs intact.

Other proposed experiments remain unverified. These cover CPU governor and frequency controls, I/O scheduler and read-ahead, swappiness and other memory parameters, rendering and GPU governor, cached app handling, unused radios, Wi-Fi power saving and Dalvik heap parameters. Check effective values under load if testing any of them separately. Defer screen-off and Wi-Fi power-save experiments until reliable USB recovery is available. The source plan proposed reapplying verified volatile values from the USB host once per boot ID after checking build identity and boot completion. Automatic persistence and combined changes remain unverified. Treat `ro.*` settings as read-only and leave the boot configuration intact.

### C. Decide from measurements

1. Declare one primary metric before the trial. Run five paired baseline and change measurements first to estimate variance. Alternate A/B order across pairs. Decide the remaining sample size from the variation seen in the pilot.
2. Record the median and interquartile range, valid and rejected runs, and the cause of any rejected run. Rebaseline after a reboot or on a different day.
3. Keep a change only when the lower end of the 95% interval for improvement exceeds 5%, an independent repeat agrees on direction, and guard metrics pass. Revert on a drop in available memory above 5%, jank increase above two percentage points, any additional crash, packet loss above 1%, or temperature increase above 3 °C. Check ANRs and tombstones as well.
4. Restore the prior setting after each trial. After all trials, apply only approved changes together in a separate measured trial and verify every rollback.

### D. Optional network access (disabled by default)

**Skip this section for normal use.** Mjölnir 1.0 allows unauthenticated ADB clients to obtain root. Use USB for maintenance. Built-in SSH failed host-key validation. Leave port 22 closed on this ROM. Only [the separate 14.1 procedure](05-postinstall-14.1.md) covers optional SSH.

For an exceptional temporary 5555 session, keep the same USB cable and a person at the tablet. Use an isolated test WLAN with only this tablet and one dedicated PC, fixed addresses, no forwarding, relays, VPN, tethering or NAT clients. A source address is not authentication. No persistent TCP property, boot hook or firewall persistence is allowed. Do not change networks or reboot while open. The complete procedure and closure are **Unverified**.

In the same PowerShell session use the pinned USB transport. Check each command separately. Inspect both address families. Save the initial rules privately. Require no listeners on 22 or 5555, both TCP properties empty or `-1`, no wireless debugging, no prior 5555 rules, and working IPv4 and IPv6 filters. Missing checks mean stop with Wi-Fi off.

```powershell
function Invoke-ThorUsb {
    & $Adb -s $Serial @args
    if ($LASTEXITCODE -ne 0) { throw 'USB command failed. Isolate Wi-Fi immediately.' }
}
Invoke-ThorUsb shell getprop persist.adb.tcp.port
Invoke-ThorUsb shell getprop service.adb.tcp.port
Invoke-ThorUsb shell 'su 0 ss -lnt'
Invoke-ThorUsb shell 'su 0 iptables -S INPUT'
Invoke-ThorUsb shell 'su 0 ip6tables -S INPUT'
$Pc = '<PC_IPV4>'
$Ip = $null
if (-not [Net.IPAddress]::TryParse($Pc,[ref]$Ip) -or $Ip.AddressFamily -ne 'InterNetwork' -or
    $Ip.ToString() -cne $Pc -or $Pc -match '^(0|127|22[4-9]|23[0-9]|24[0-9]|25[0-5])\.') { throw 'Invalid PC IPv4' }
if (@(Get-NetIPAddress -AddressFamily IPv4 -IPAddress $Pc -ErrorAction Stop).Count -ne 1) { throw 'Check the PC address' }
```

> HUMAN ACTION REQUIRED: Confirm the isolated network, actual source address and physical access to turn off Wi-Fi. Approve only `06.firewall` for the temporary firewall restriction. Check that the first IPv4 rule accepts only this PC on wlan0, immediately followed by a drop for all other sources. The first IPv6 rule must drop all TCP 5555.

```powershell
Invoke-ThorUsb shell 'su 0 ip6tables -I INPUT 1 -p tcp --dport 5555 -j DROP'
Invoke-ThorUsb shell 'su 0 iptables -I INPUT 1 -p tcp --dport 5555 -j DROP'
Invoke-ThorUsb shell "su 0 iptables -I INPUT 1 -i wlan0 -s $Pc/32 -p tcp --dport 5555 -j ACCEPT"
Invoke-ThorUsb shell 'su 0 iptables -S INPUT'
Invoke-ThorUsb shell 'su 0 ip6tables -S INPUT'
function Assert-ThorFilter {
    $v4 = @(Invoke-ThorUsb shell 'su 0 iptables -S INPUT' | Where-Object { $_ -like '-A INPUT *' })
    $v6 = @(Invoke-ThorUsb shell 'su 0 ip6tables -S INPUT' | Where-Object { $_ -like '-A INPUT *' })
    $deny = '-A INPUT -p tcp -m tcp --dport 5555 -j DROP'
    $allow = "-A INPUT -s $Pc/32 -i wlan0 -p tcp -m tcp --dport 5555 -j ACCEPT"
    if ($v4.Count -lt 2 -or $v6.Count -lt 1 -or $v4[0] -cne $allow -or
        $v4[1] -cne $deny -or $v6[0] -cne $deny) { throw 'Filter order or scope unknown. Isolate Wi-Fi.' }
    return $true
}
Assert-ThorFilter
```

> HUMAN ACTION REQUIRED: After inspecting the rules approve only `06.tcp-open` for a temporary TCP listener. Any client appearing to come from the allowed PC could gain root. Keep USB control. If the filters change or USB control fails, immediately turn off Wi-Fi locally and stop.

```powershell
if ($true -eq (Assert-ThorFilter)) { Invoke-ThorUsb tcpip 5555 }
```

After adbd restarts, re-identify the same single USB tablet. Repeat `Assert-ThorFilter` and inspect `Invoke-ThorUsb shell 'su 0 ss -lnt'`. Test reachability from the PC with `Test-NetConnection -ComputerName '<DEVICE_IP>' -Port 5555`. Do not add a second ADB transport or use this port for installation. Verify `06.tcp-open` after these checks and end the test immediately. A positive connection does not demonstrate rejection of other sources.

**Close over USB before removing protection.** On failure isolate the tablet first. If USB is unavailable, leave Wi-Fi off and keep all drops in place pending supervised recovery.

> HUMAN ACTION REQUIRED: Approve `06.tcp-close` to close network ADB and verify the USB-only state. If any check is uncertain turn Wi-Fi off locally first.

```powershell
Invoke-ThorUsb usb
```

Once the same USB serial returns, require both TCP properties empty or `-1` and no TCP listener on 5555 or 22, including IPv6. Require the PC reachability test to fail with the tablet still reachable over USB. If closure is uncertain keep Wi-Fi off and retain the filters.

```powershell
Invoke-ThorUsb shell getprop persist.adb.tcp.port
Invoke-ThorUsb shell getprop service.adb.tcp.port
Invoke-ThorUsb shell 'su 0 ss -lnt'
```

> HUMAN ACTION REQUIRED: Only after confirmed closure and matching rule order approve `06.firewall-restore` to remove exactly the rules added here, allow first. Recheck both lists against the baseline and verify absence of listeners again. Never flush a chain.

```powershell
Invoke-ThorUsb shell "su 0 iptables -D INPUT -i wlan0 -s $Pc/32 -p tcp --dport 5555 -j ACCEPT"
Invoke-ThorUsb shell 'su 0 iptables -D INPUT -p tcp --dport 5555 -j DROP'
Invoke-ThorUsb shell 'su 0 ip6tables -D INPUT -p tcp --dport 5555 -j DROP'
Invoke-ThorUsb shell 'su 0 iptables -S INPUT'
Invoke-ThorUsb shell 'su 0 ip6tables -S INPUT'
Invoke-ThorUsb shell 'su 0 ss -lnt'
```

## Expected output

- A read-only baseline shows boot ID, memory, swap, load, CPU counters, process count, battery, temperature, package state and any crash log entries. Nonexistent kernel attributes need to be recorded as unavailable.
- A valid animation trial reads `0.5` after applying and the original value or `null` after rollback. A valid package trial reports `new state: disabled-user`, then shows the original user-0 state after rollback.
- On 2026-12-13 the reference benchmark reported load 3.21, CPU use 5.1%, available memory about 405 MiB, median Settings/Jelly/Files cold starts of 2099/1885/1694 ms, Settings/home jank of 7.1%/3.9%, and 0 lost packets out of 600. Three threads in uninterruptible display or SLIMbus audio waits accounted for much of the load. Two operators measured five times each and agreed on nine of ten metrics. Average one-packet ping differed.
- A separate run disabled 25 packages and changed all three animation scales to 0.5. After a reboot and three minutes, it recorded 717 MiB available, 444 processes, two Settings cold starts of 1627 and 1648 ms, and no recorded app crashes or ANRs in the review. Print Spooler and Seedvault were subsequently re-enabled. The measurements used different uptimes and cannot establish an improvement from any one change.

## If it fails

- If USB ADB is unavailable, stop and resolve authorization or the USB connection first. The reference ROM refused `adb root`. If `su 0 id` also fails, stop and verify the installed build.
- If the device changes identity, reboots unexpectedly, loses ADB or disagrees with the expected state, stop the trial. Compare boot ID and settings over USB before making a further change.
- If home shortcuts disappear or roles fail after disabling an app, compare with that app's baseline. Restore the recorded state when the owner needs the feature. Print Spooler caused two ten-second boot waits in the reference trial. Re-enable it if it was disabled. The trial also restored Seedvault.

> HUMAN ACTION REQUIRED: If Wi-Fi drops with the screen off, wake the display and keep USB attached for diagnosis.

- The reference device reconnected automatically after waking. Disabling suspend optimizations and holding a temporary wake lock coincided with a two-minute ping success, and screen-off loss recurred later. The responsible component and durable mitigation are unverified.
- If logs show repeated WifiHAL `acquire_supported_features Error:-3` or kernel `smd_pkt_open … rc:-110`, compare the timing to actual failures. The reference diagnostic attributed the first to an unsupported Wi-Fi driver capability query and the second to modem polling on a Wi-Fi-only tablet. The trial left both services alone. Effects of changing them are unverified.
- If a separately verified optional APK triggers streamed install `splice failed: EINVAL`, use the USB push followed by device-local package installation described below. Confirm the APK's publisher and integrity first. This is optional and independent of tuning.

  ```powershell
  $Apk = '<VERIFIED_APK_PATH>'
  $Stage = '/data/local/tmp/hdx-optional.apk'
  if (-not (Test-Path -LiteralPath $Apk -PathType Leaf)) { throw 'Select an existing verified APK.' }
  & $Adb -s $Serial shell "test ! -e $Stage && test ! -L $Stage"
  if ($LASTEXITCODE -ne 0) { throw 'The APK staging path is occupied or unavailable.' }
  & $Adb -s $Serial push $Apk $Stage
  if ($LASTEXITCODE -ne 0) { throw 'APK transfer failed.' }
  ```

> HUMAN ACTION REQUIRED: Approve just `06.apk` for the named APK replacement after saving its previous package and app data. Restoration is Unverified. Require Success and independently check installed package ID and version.

  ```powershell
  & $Adb -s $Serial shell pm install -r $Stage
  ```

  Expect `Success`. The reference run used this route for F-Droid and one keyboard APK.
- This build's built-in `sshd` failed validation with `Unable to shield host key` and `ssh_digest_start` errors. Local SHA-512 fingerprint generation failed while SHA-256 and MD5 fingerprints worked. Other possible effects of this crypto failure remain unverified. Keep USB ADB for maintenance. A working Mjölnir SSH or Debian setup is unverified, and the [14.1 postinstall](05-postinstall-14.1.md) applies to 14.1.
- See [Known failures](known-failures.md#tuning) for additional symptoms and recovery notes.

## Verified status

| Item | Status |
| --- | --- |
| USB shell root via `su 0`, baseline measurement, package and animation changes, post-change boot, selected package reversions and device-local APK install | Observed on an installed Mjölnir 1.0 tablet on 2026-12-13. |
| Package list and benchmark script from the original trial | Unverified for public reproduction. The exact list of 25 package IDs and original benchmark source were outside the supplied source set. |
| Published command wrappers, individual tuning effects, statistically controlled combined trial, automatic persistence, screen-off Wi-Fi stability and other candidate knobs | Unverified. The commands and experiment design above require a new tablet run. |
| Built-in SSH and Debian | Built-in SSH failed on 2026-12-13. Debian and alternative SSH paths are unverified on this ROM. |
