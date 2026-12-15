#!/usr/bin/env bash
# LineageOS 14.1 post-install stages for the Kindle Fire HDX 7 (thor).
# See docs/05-postinstall-14.1.md for inputs, checks, and recovery.
set -euo pipefail
umask 077
export MSYS_NO_PATHCONV=1

ADB=${ADB:-adb}
export ADB
HDX_PYTHON=${HDX_PYTHON:-python}
HDX_SSH=${HDX_SSH:-ssh}
script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
device_files="$script_dir/device"
serial=${ANDROID_SERIAL:-}
work=${HDX_WORK:-}
lxc_signer=E7FB0CAEC8173D669066514CBAEFF88C22F6E216
apk_sha256=b3917f510a8658e0279efdde33adc22bc14bd40a6c068e74ea187dc385370739

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
say() { printf '%s\n' "$*"; }
adb_run() { "$ADB" -s "$serial" "$@"; }
shell() { adb_run shell "$@" | tr -d '\r'; }

# Windows applications need native host paths. Keep remote paths unchanged.
adb_path() {
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) cygpath -am -- "$1" ;;
    *) printf '%s\n' "$1" ;;
  esac
}
push() { adb_run push "$(adb_path "$1")" "$2" >/dev/null; }

select_thor() {
  local expected=$1 list state attached
  [[ $serial =~ ^[A-Za-z0-9]+$ ]] || die "Set ANDROID_SERIAL to the USB serial recorded in stage 00."
  list=$("$ADB" devices | tr -d '\r') || die "Cannot enumerate ADB transports."
  attached=$(awk 'NR>1 && NF {if (++n==1) print $1} END {if (n!=1) exit 1}' <<< "$list") ||
    die "Disconnect all other ADB transports and attach one tablet by USB."
  [[ $serial = "$attached" ]] || die "ADB transport differs from ANDROID_SERIAL."
  state=$(adb_run get-state 2>/dev/null | tr -d '\r') || die "ADB transport is unavailable."
  [[ $state = "$expected" ]] || die "Expected ADB state $expected. Follow the runbook before continuing."
  [[ $(shell getprop ro.product.device) = thor ]] || die "ADB must report thor."
  "$HDX_PYTHON" -B "$(adb_path "$script_dir/identity.py")" check "$expected" ||
    die "Could not confirm the stage 00 device, layout and session."
}

verify_android() {
  [[ $(shell getprop sys.boot_completed) = 1 ]] || die "Android has not completed boot."
  [[ $(shell getprop ro.cm.version) = 14.1-20220317-UNOFFICIAL-thor ]] ||
    die "This setup requires the recorded LineageOS 14.1 build for thor."
}

ensure_root() {
  if [[ $(shell id -u) = 0 ]]; then return; fi
  local mode
  mode=$(shell getprop persist.sys.root_access)
  [[ $mode = 2 || $mode = 3 ]] ||
    die "Use Developer options > Root access > ADB only on the tablet, then retry."
  adb_run root >/dev/null || die "ADB root request failed."
  # Recheck the same device and live layout after adbd restarts.
  for ((attempt=0; attempt<40; attempt++)); do
    if [[ $(shell id -u 2>/dev/null) = 0 ]]; then
      select_thor device
      verify_android
      verify_usb_only_adb
      return
    fi
    sleep 0.5
  done
  die "ADB did not return with UID 0."
}

need_work() {
  [[ -n $work && -d $work ]] || die "Set HDX_WORK to an existing private work directory."
}

valid_ipv4() {
  local -a octets
  local octet
  [[ $1 =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  IFS=. read -r -a octets <<< "$1"
  for octet in "${octets[@]}"; do
    [[ $octet = 0 || $octet != 0* ]] && (( 10#$octet <= 255 )) || return 1
  done
}

assert_stock_system() {
  [[ $(shell cat /sys/class/block/mmcblk0p22/size) = 2555904 ]] ||
    die "System p22 must be exactly 2555904 sectors on this route."
  [[ $(shell cat /sys/class/block/mmcblk0/queue/logical_block_size) = 512 ]] ||
    die "Expected 512-byte logical sectors."
  [[ $(shell cat /sys/class/block/mmcblk0p22/start) = 3710976 ]] ||
    die "Unexpected start of system partition."
  [[ $(shell 'readlink -f /dev/block/platform/*/by-name/system') = /dev/block/mmcblk0p22 ]] ||
    die "The system name is not mapped to p22."
  shell 'test -b /dev/block/mmcblk0p22' || die "System block device is missing."
}

mounted_system_source() {
  shell cat /proc/mounts | awk '$2 == "/system" && $3 == "ext4" && $1 ~ /^\/dev\/block\/[a-zA-Z0-9_./-]+$/ {print $1}'
}

check_mounted_system_source() {
  local source=$1
  [[ $source =~ ^/dev/block/[a-zA-Z0-9_./-]+$ ]] &&
    [[ $(shell readlink -f "$source") = /dev/block/mmcblk0p22 ]]
}

step_system_rw() {
  assert_stock_system
  local source
  source=$(mounted_system_source)
  check_mounted_system_source "$source" || die "/system is not mounted from the stock p22 ext4 device."
  shell '
    mount -o rw,remount /system || exit 1
    status=0
    probe=/system/.hdx-rw.$$
    (set -C; : > "$probe") && rm "$probe" || status=1
    mount -o ro,remount /system || exit 2
    exit "$status"
  ' || die "System write probe failed. Read the ext4 repair procedure before retrying."
  say SYSTEM_RW_OK
}

check_inode_flags() {
  local -a codes
  # Read the 4 KiB ext4 superblock and its primary descriptor block.
  adb_run exec-out 'dd if=/dev/block/mmcblk0p22 bs=4096 count=2 2>/dev/null' |
    "$HDX_PYTHON" -c '
import struct
import sys

data = sys.stdin.buffer.read()
if len(data) != 8192 or struct.unpack_from("<H", data, 0x438)[0] != 0xEF53:
    sys.exit(2)
superblock = data[1024:2048]
if struct.unpack_from("<I", superblock, 0x18)[0] != 2:
    sys.exit(2)
blocks = struct.unpack_from("<I", superblock, 0x04)[0]
first = struct.unpack_from("<I", superblock, 0x14)[0]
per_group = struct.unpack_from("<I", superblock, 0x20)[0]
flags = struct.unpack_from("<I", superblock, 0x60)[0]
stride = struct.unpack_from("<H", superblock, 0xFE)[0] if flags & 0x80 else 32
if not 32 <= stride <= 4096 or not per_group or blocks <= first or flags & 0x10:
    sys.exit(2)
groups = (blocks - first + per_group - 1) // per_group
if groups * stride > 4096:
    sys.exit(2)
remaining = [
    group for group in range(groups)
    if not struct.unpack_from("<H", data, 4096 + group * stride + 0x12)[0] & 4
]
print(f"groups={groups} pending={remaining}")
sys.exit(bool(remaining))
'
  codes=("${PIPESTATUS[@]}")
  [[ ${codes[0]} = 0 ]] || return 2
  return "${codes[1]}"
}

require_idle_system() {
  local result
  result=$(adb_run shell -T 'sh -s -- 22' < "$script_dir/idle.sh" | tr -d '\r') &&
    [[ $result = IDLE_OK ]] || die "p22 is mounted or its mount state is unknown. Stay in TWRP."
}

prepare_system_repair() {
  assert_stock_system
  command -v "$HDX_PYTHON" >/dev/null || die "Set HDX_PYTHON to Python 3."
  [[ $(shell getprop ro.twrp.version) = 3.2.3-1 ]] || die "Expected the tested TWRP 3.2.3-1."
  [[ $(shell id -u) = 0 ]] || die "Recovery must already report UID 0."
  need_work
  [[ -n ${HDX_SYSTEM_BACKUP:-} && -s ${HDX_SYSTEM_BACKUP:-} &&
     ${HDX_SYSTEM_BACKUP_SHA256:-} =~ ^[a-fA-F0-9]{64}$ ]] ||
    die "Set HDX_SYSTEM_BACKUP and HDX_SYSTEM_BACKUP_SHA256 from the verified TWRP backup."
  printf '%s  %s\n' "${HDX_SYSTEM_BACKUP_SHA256,,}" "$HDX_SYSTEM_BACKUP" |
    sha256sum --strict -c - || die "Local system backup checksum mismatch."
  require_idle_system
}

init_inode_tables() {
  local status=0
  prepare_system_repair
  check_inode_flags || status=$?
  [[ $status = 0 || $status = 1 ]] || die "Unexpected ext4 layout or read failure."
  if [[ $status = 1 ]]; then
    require_idle_system
    shell 'mount -t ext4 -o rw,init_itable=0 /dev/block/mmcblk0p22 /system' ||
      die "Unable to mount stock system in TWRP."
    for ((attempt=0; attempt<120; attempt++)); do
      status=0
      check_inode_flags || status=$?
      [[ $status = 1 ]] || break
      sleep 1
    done
    shell 'sync && umount /system' || die "System sync or unmount failed. Stay in TWRP."
    [[ $status = 0 ]] || die "Inode initialization remains incomplete. Stay in TWRP."
  fi
  require_idle_system
  check_inode_flags || die "Final inode flag check failed. Stay in TWRP."
  say SYSTEM_INODES_INITIALIZED
}

repair_system() {
  local report
  prepare_system_repair
  check_inode_flags || die "Inode table state requires review before filesystem repair."
  require_idle_system
  report=$(shell '
    e2fsck -fy /dev/block/mmcblk0p22
    printf "e2fsck=%s\n" "$?"
  ') || die "Unable to run e2fsck on unmounted system p22. Stay in TWRP."
  say "$report"
  case "${report##*$'\n'}" in e2fsck=0|e2fsck=1) ;; *) die "Unexpected e2fsck status. Stay in TWRP." ;; esac
  require_idle_system
  check_inode_flags || die "Final inode flag check failed. Stay in TWRP."
  say SYSTEM_REPAIRED_CLEAR_BCB_PER_RUNBOOK
}

install_hook() {
  push "$device_files/userinit.sh" /data/local/hdx-userinit.new
  shell '
    target=/data/local/userinit.sh
    new=/data/local/hdx-userinit.new
    if [ -e "$target" ] || [ -L "$target" ]; then
      [ -f "$target" ] && [ ! -L "$target" ] && cmp -s "$target" "$new" || exit 1
    fi
    chown root:root "$new" && chmod 700 "$new" && mv "$new" "$target"
  ' || die "An unrelated userinit hook exists. Back it up and resolve the conflict before retrying."
}

install_ssh_helper() {
  local stage
  stage=$(shell '
    umask 077
    test ! -L /data/ssh && mkdir -p /data/ssh &&
    chown root:root /data/ssh && chmod 700 /data/ssh &&
    mktemp -d /data/ssh/setup.XXXXXXXX
  ') || die "Unable to prepare a private SSH staging path."
  [[ $stage =~ ^/data/ssh/setup\.[a-zA-Z0-9]+$ ]] || die "Unexpected SSH staging path."
  push "$device_files/run-sshd.sh" "$stage/run-sshd.sh"
  shell "
    set -e
    chown root:root '$stage/run-sshd.sh'
    chmod 700 '$stage/run-sshd.sh'
    mv -f '$stage/run-sshd.sh' /data/ssh/run-sshd.sh
    rmdir '$stage'
  "
}

close_ssh() {
  local result
  result=$(shell '/system/bin/sh /data/ssh/run-sshd.sh close') &&
    [[ $result = SSH_CLOSED ]] ||
    { say "SSH closure is unknown. Disconnect tablet Wi-Fi and inspect over USB." >&2; return 1; }
  say SSH_CLOSED
}

step_ssh_close() {
  # Replacing the helper also disables its legacy no-argument boot invocation.
  install_ssh_helper
  close_ssh
}

step_ssh_open() {
  need_work
  local ip=${HDX_DEVICE_IP:-} pc=${HDX_SSH_CLIENT_IP:-} authorized=${HDX_SSH_PUBLIC_KEY:-}
  local public host_entry stage timestamp listeners
  valid_ipv4 "$ip" && valid_ipv4 "$pc" && [[ $ip != "$pc" ]] ||
    die "Set distinct tablet and host WLAN IPv4 addresses."
  verify_legacy_ssh_closed
  shell 'ip -4 addr show wlan0' | grep -Fq "inet $ip/" ||
    die "The configured address does not match wlan0 on the selected tablet."
  [[ -f $authorized && $(wc -l < "$authorized") = 1 && $(awk 'END{print NR}' "$authorized") = 1 ]] ||
    die "Set HDX_SSH_PUBLIC_KEY to one newline-terminated OpenSSH Ed25519 public key."
  grep -Eq '^ssh-ed25519 [A-Za-z0-9+/]+={0,2}([[:space:]]|$)' "$authorized" ||
    die "Expected one Ed25519 public key."
  ssh-keygen -lf "$authorized" >/dev/null || die "Invalid SSH public key file."
  shell 'test -x /system/bin/sshd && test -x /system/bin/ssh-keygen &&
    command -v iptables && command -v netstat && command -v mktemp' >/dev/null ||
    die "Expected bundled OpenSSH, iptables, netstat and mktemp."
  install_ssh_helper
  close_ssh
  stage=$(shell 'umask 077; mktemp -d /data/ssh/setup.XXXXXXXX')
  [[ $stage =~ ^/data/ssh/setup\.[a-zA-Z0-9]+$ ]] || die "Unexpected SSH staging path."
  timestamp=$(mktemp -d "$work/ssh-config.XXXXXXXX")
  {
    printf 'ListenAddress %s\n' "$ip"
    cat "$device_files/sshd_config"
    printf '\nAllowTcpForwarding no\nAllowAgentForwarding no\nX11Forwarding no\n'
  } > "$timestamp/sshd_config"
  push "$authorized" "$stage/authorized_keys"
  push "$timestamp/sshd_config" "$stage/sshd_config"
  shell "
    set -e
    cd '$stage'
    chown root:root authorized_keys sshd_config
    chmod 600 authorized_keys sshd_config
    mv -f authorized_keys sshd_config /data/ssh/
    rmdir '$stage'
    /system/bin/sh /data/ssh/run-sshd.sh prepare
  " || die "SSH configuration failed. Inspect over USB."

  public=$(shell cat /data/ssh/ssh_host_ed25519_key.pub)
  host_entry=$(awk -v ip="$ip" '
    $1=="ssh-ed25519" && NF>=2 {print ip, $1, $2; found++}
    END {exit (found!=1)}
  ' <<< "$public")
  if [[ -e $work/hdx-known_hosts ]]; then
    [[ $(cat "$work/hdx-known_hosts") = "$host_entry" ]] ||
      die "Pinned SSH host key or address changed. Verify it over USB."
  else
    (set -C; printf '%s\n' "$host_entry" > "$work/hdx-known_hosts")
  fi

  # Start only after rules, configuration and USB-derived host pin are checked.
  cleanup_ssh_open() {
    local status=$?
    trap '' HUP INT TERM
    close_ssh || status=1
    exit "$status"
  }
  trap cleanup_ssh_open EXIT
  trap 'exit 1' HUP INT TERM
  shell "
    nohup setsid /system/bin/sh /data/ssh/run-sshd.sh serve '$pc' \
      </dev/null >>/data/ssh/run.log 2>&1 &
  "
  for ((attempt=0; attempt<60; attempt++)); do
    listeners=$(shell netstat -ltn | awk '$4 ~ /:22$/ && $NF == "LISTEN" {print $4}')
    if [[ $listeners = "$ip:22" ]]; then
      [[ $(ssh_run 'id -u') = 0 ]] || die "Pinned, key-only SSH test failed."
      trap - EXIT HUP INT TERM
      say SSHD_LISTEN
      return
    fi
    [[ -z $listeners ]] || die "Unexpected SSH listener."
    sleep 1
  done
  die "No SSH listener at the expected WLAN address. Inspect /data/ssh/run.log over USB."
}

stage_rootfs() {
  need_work
  local assets=${HDX_DEBIAN_DIR:-} key=${HDX_LXC_KEY_FILE:-} stage status target
  [[ -d $assets && -f $key ]] ||
    die "Set HDX_DEBIAN_DIR and HDX_LXC_KEY_FILE to the Debian build and the LXC signing public key."
  assets=$(cd "$assets" && pwd)
  for name in rootfs.tar.xz SHA256SUMS SHA256SUMS.asc; do
    [[ -f $assets/$name ]] || die "Missing Debian release file $name."
  done
  stage=$(mktemp -d "$work/debian.XXXXXXXX")
  mkdir "$stage/gnupg"
  local -a gpg_command=(gpg --batch --homedir "$(adb_path "$stage/gnupg")")
  "${gpg_command[@]}" --import "$(adb_path "$key")"
  status=$("${gpg_command[@]}" --status-fd 1 --verify \
    "$(adb_path "$assets/SHA256SUMS.asc")" "$(adb_path "$assets/SHA256SUMS")") ||
    die "LXC manifest signature verification failed."
  awk -v fp="$lxc_signer" '
    $1=="[GNUPG:]" && $2=="VALIDSIG" && ($3==fp || $NF==fp) {ok=1}
    END {exit !ok}
  ' <<< "$status" || die "LXC manifest was signed by an unexpected key."
  (
    cd "$assets"
    awk '
      $2 == "rootfs.tar.xz" || $2 == "*rootfs.tar.xz" {print $1 "  rootfs.tar.xz"; n++}
      END {exit n!=1}
    ' SHA256SUMS | sha256sum --strict -c -
  ) || die "Debian rootfs SHA-256 mismatch."
  xz -dc "$assets/rootfs.tar.xz" > "$stage/rootfs.tar"
  target=$(shell 'dest=/data/local/tmp/hdx-debian.$$; umask 077; mkdir "$dest" && printf "%s\n" "$dest"')
  [[ $target =~ ^/data/local/tmp/hdx-debian\.[0-9]+$ ]] ||
    die "Could not create a unique device staging directory."
  push "$stage/rootfs.tar" "$target/rootfs.tar"
  shell "
    set -e
    test ! -e /data/debian && test ! -L /data/debian
    staging=/data/debian.new.\$\$
    mkdir \"\$staging\"
    (cd \"\$staging\" && tar -xpf '$target/rootfs.tar')
    test -x \"\$staging/bin/bash\"
    test -x \"\$staging/lib/ld-linux-armhf.so.3\"
    test ! -e /data/debian && test ! -L /data/debian
    mv \"\$staging\" /data/debian
    rm '$target/rootfs.tar'
    rmdir '$target'
  " || die "Debian extraction failed. Inspect staging paths and preserve any existing Debian tree."
  rm "$stage/rootfs.tar"
}

step_debian() {
  local resolver=${HDX_DNS_IP:-}
  valid_ipv4 "$resolver" || die "Set HDX_DNS_IP to the DNS resolver's IPv4 address."
  assert_stock_system
  check_mounted_system_source "$(mounted_system_source)" || die "Expected the stock /system mount."
  if ! shell 'test -x /data/debian/bin/bash && test -x /data/debian/lib/ld-linux-armhf.so.3'; then
    shell 'test ! -e /data/debian && test ! -L /data/debian' ||
      die "Unrecognized content already exists at /data/debian. Preserve and inspect it."
    stage_rootfs
  fi
  push "$device_files/debian" /data/local/tmp/hdx-debian.new
  push "$device_files/debian-setup.sh" /data/debian/root/hdx-debian-setup.sh
  shell '
    mount -o rw,remount /system || exit 1
    status=0
    cp /data/local/tmp/hdx-debian.new /system/xbin/debian.new &&
      chown root:root /system/xbin/debian.new &&
      chmod 755 /system/xbin/debian.new &&
      chcon u:object_r:system_file:s0 /system/xbin/debian.new &&
      mv /system/xbin/debian.new /system/xbin/debian || status=1
    mount -o ro,remount /system || exit 2
    exit "$status"
  ' || die "Could not install the Debian launcher and return /system to read-only."
  shell "debian bash /root/hdx-debian-setup.sh '$resolver' &&
    debian apt-get update &&
    debian env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      python3 curl ca-certificates htop procps less nano" || die "Debian package setup failed."
  shell "debian sh -c 'grep ^PRETTY_NAME= /etc/os-release && python3 -V &&
    curl -fsSI https://deb.debian.org >/dev/null'" || die "Debian Python or HTTPS check failed."
  say DEBIAN_OK
}

step_stabilize() {
  install_hook
  push "$device_files/hdx-watch.sh" /data/local/hdx-watch.new
  shell '
    set -e
    chown root:root /data/local/hdx-watch.new
    chmod 700 /data/local/hdx-watch.new
    mv /data/local/hdx-watch.new /data/local/hdx-watch.sh
    touch /data/local/hdx-stabilize
    for service in ims_rtp_daemon imsdatadaemon imsqmidaemon; do
      case "$(getprop "init.svc.$service")" in ""|stopped) ;; *) stop "$service" ;; esac
    done
    nohup setsid /system/bin/sh /data/local/hdx-watch.sh </dev/null >/dev/null 2>&1 &
  ' || die "Stabilization setup failed."
  for ((attempt=0; attempt<20; attempt++)); do
    if shell '
      pid=$(cat /data/local/hdx-watch.pid 2>/dev/null)
      case "$pid" in ""|*[!0-9]*) exit 1 ;; esac
      tr "\000" "\n" < "/proc/$pid/cmdline" | grep -Fxq /data/local/hdx-watch.sh
    '; then
      say WATCH_RUNNING
      return
    fi
    sleep 1
  done
  die "Watch process did not start."
}

step_wifi_board() {
  local apk=${HDX_WIFI_APK:-}
  [[ -f $apk ]] || die "Set HDX_WIFI_APK to the verified WiFiAnalyzer 3.3.1 APK."
  printf '%s  %s\n' "$apk_sha256" "$apk" | sha256sum --strict -c - >/dev/null ||
    die "WiFiAnalyzer SHA-256 mismatch."
  install_hook
  adb_run install -r "$(adb_path "$apk")"
  shell '
    pm grant com.vrem.wifianalyzer android.permission.ACCESS_FINE_LOCATION &&
    pm grant com.vrem.wifianalyzer android.permission.ACCESS_COARSE_LOCATION &&
    settings put secure location_providers_allowed +network &&
    settings put global stay_on_while_plugged_in 7
  '
  push "$device_files/kiosk.sh" /data/local/hdx-kiosk.new
  shell '
    chown root:root /data/local/hdx-kiosk.new && chmod 700 /data/local/hdx-kiosk.new &&
    mv /data/local/hdx-kiosk.new /data/local/kiosk.sh && touch /data/local/hdx-kiosk &&
    /system/bin/sh /data/local/kiosk.sh
  '
}

ssh_run() {
  local ip=${HDX_DEVICE_IP:-}
  need_work
  valid_ipv4 "$ip" || die "Set HDX_DEVICE_IP to the tablet's WLAN IPv4 address."
  [[ -s $work/hdx-known_hosts ]] || die "Run setup.sh ssh-open to pin the host key from USB."
  local -a opts=(
    -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=yes
    -o GlobalKnownHostsFile=none -o "UserKnownHostsFile=\"$(adb_path "$work/hdx-known_hosts")\""
    -o "HostName=$ip" -o ProxyCommand=none -o ProxyJump=none
    -o UpdateHostKeys=no -o HostKeyAlgorithms=ssh-ed25519
  )
  if [[ -n ${HDX_SSH_IDENTITY:-} ]]; then
    opts+=(-o IdentitiesOnly=yes -i "$(adb_path "$HDX_SSH_IDENTITY")")
  fi
  "$HDX_SSH" "${opts[@]}" "root@$ip" "$@"
}

verify_usb_only_adb() {
  local prop port
  for prop in service.adb.tcp.port persist.adb.tcp.port; do
    port=$(shell getprop "$prop")
    case "$port" in ""|-1|0) ;; *) die "ADB TCP is configured. Close it before continuing." ;; esac
  done
}

require_wifi_off() {
  [[ $(shell 'settings get global wifi_on') = 0 ]] || die "Turn Wi-Fi off on the tablet and recheck over USB."
}

verify_known_boot_file() {
  local remote=$1 expected=$2 state
  state=$(shell "
    file='$remote'
    dir=\${file%/*}
    [ -d \"\$dir\" ] && [ ! -L \"\$dir\" ] && [ -r \"\$dir\" ] && [ -x \"\$dir\" ] || exit 1
    [ ! -L \"\$file\" ] || exit 1
    if [ -e \"\$file\" ]; then
      [ -f \"\$file\" ] && echo FILE
    else
      echo ABSENT
    fi
  ") || die "Could not inspect startup file $remote. Keep Wi-Fi off."
  case "$state" in
    ABSENT) ;;
    FILE) adb_run exec-out "cat '$remote'" | cmp - "$expected" ||
      die "Startup file $remote differs from the reviewed copy. Keep Wi-Fi off." ;;
    *) die "Could not verify startup file $remote. Keep Wi-Fi off." ;;
  esac
  say "$state"
}

verify_legacy_ssh_closed() {
  local hook result
  hook=$(verify_known_boot_file /data/local/userinit.sh "$device_files/userinit.sh") ||
    die "Legacy SSH startup state is unknown. Keep or turn Wi-Fi off."
  if [[ $hook = FILE ]]; then
    verify_known_boot_file /data/local/hdx-watch.sh "$device_files/hdx-watch.sh" >/dev/null
    verify_known_boot_file /data/local/kiosk.sh "$device_files/kiosk.sh" >/dev/null
  fi
  result=$(adb_run shell -T 'sh -s' <<'DEVICE' | tr -d '\r'
set -eu
check_tcp() {
  awk -v width="$2" '
    NR == 1 {
      if ($1 != "sl" || $2 != "local_address" || $3 !~ /^(rem|remote)_address$/ || $4 != "st") exit 1
      next
    }
    {
      if (NF < 10 || $1 !~ /^[0-9]+:$/ || split($2, address, ":") != 2 ||
          length(address[1]) != width || address[1] !~ /^[[:xdigit:]]+$/ ||
          length(address[2]) != 4 || address[2] !~ /^[[:xdigit:]]+$/ ||
          length($4) != 2 || $4 !~ /^[[:xdigit:]]+$/) exit 1
      if (address[2] == "0016" && toupper($4) == "0A") exit 1
    }
    END {if (!NR) exit 1}
  ' "$1"
}

check_tcp /proc/net/tcp 8
check_tcp /proc/net/tcp6 32
for process in /proc/[0-9]*; do
  case "${process#/proc/}" in ''|*[!0-9]*) continue ;; esac
  if ! arguments=$(tr '\000' '\n' 2>/dev/null < "$process/cmdline"); then
    [ ! -d "$process" ] || exit 1
    continue
  fi
  printf '%s\n' "$arguments" | awk '
    $0 == "/data/ssh/run-sshd.sh" || $0 ~ /^(.*\/)?(sshd|dropbear)(:.*)?$/ {exit 1}
  '
done
check_tcp /proc/net/tcp 8
check_tcp /proc/net/tcp6 32
echo LEGACY_SSH_CLOSED
DEVICE
  ) && [[ $result = LEGACY_SSH_CLOSED ]] ||
    die "Possible SSH listener, old supervisor or unreadable USB evidence. Keep or turn Wi-Fi off."
}

step_offline_check() {
  require_wifi_off
  verify_legacy_ssh_closed
  require_wifi_off
  say OFFLINE_SSH_CHECK_OK
}

step_check() {
  local debian
  shell getprop ro.cm.version
  shell id -u
  debian=$(shell 'if test -x /system/xbin/debian; then echo installed; else echo absent; fi')
  case "$debian" in
    installed) shell "debian sh -c 'grep ^PRETTY_NAME= /etc/os-release && python3 -V'" ;;
    absent) ;;
    *) die "Could not establish Debian launcher state." ;;
  esac
  say POSTINSTALL_OK
}

case "${1:-}" in
  root|system-rw|system-rw-recheck|system-init-itable|system-repair|ssh-open|ssh-close-legacy|ssh-close|debian|stabilize|wifi-board)
    need_work
    "$HDX_PYTHON" -B "$(adb_path "$script_dir/state.py")" "$work" require "05.$1" in_progress ||
      die "No active approval. If state is unknown, turn off Wi-Fi on the tablet immediately."
    ;;
esac

case "${1:-}" in
  help|-h|--help|'')
    say "Usage: bash scripts/setup.sh {root|offline-check|system-rw|system-rw-recheck|system-init-itable|system-repair|ssh-open|ssh-close-legacy|ssh-close|debian|stabilize|check|watch|wifi-board}"
    say "See docs/05-postinstall-14.1.md for stage inputs and expected outputs."
    ;;
  system-init-itable|system-repair)
    select_thor recovery
    case "$1" in
      system-init-itable) init_inode_tables ;;
      system-repair) repair_system ;;
    esac
    ;;
  root|offline-check|system-rw|system-rw-recheck|ssh-open|ssh-close-legacy|ssh-close|debian|stabilize|check|watch|wifi-board)
    select_thor device
    verify_android
    # Closure still needs resolved checkpoints and the pinned USB transport.
    if [[ $1 != ssh-close && $1 != ssh-close-legacy ]]; then verify_usb_only_adb; fi
    if [[ $1 = root ]]; then
      require_wifi_off
      ensure_root
    else
      [[ $(shell id -u) = 0 ]] || die "Complete the USB root stage first."
    fi
    case "$1" in
      root) say ROOT_OK ;;
      offline-check) step_offline_check ;;
      system-rw|system-rw-recheck) step_system_rw ;;
      ssh-open) step_ssh_open ;;
      ssh-close-legacy) require_wifi_off; step_ssh_close ;;
      ssh-close) step_ssh_close ;;
      debian) step_debian ;;
      stabilize) step_stabilize ;;
      check) step_check ;;
      watch) shell tail -n 40 /data/local/hdx-watch.log ;;
      wifi-board) step_wifi_board ;;
    esac
    ;;
  *) die "Unknown stage. See setup.sh --help." ;;
esac
