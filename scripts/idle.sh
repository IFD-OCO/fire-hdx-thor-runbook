#!/sbin/sh
# Run on the tablet as root. Arguments are mmcblk0 partition numbers.
set -eu
LC_ALL=C
export LC_ALL

stop() {
  printf 'STOP: %s\n' "$*" >&2
  exit 1
}

[ "$#" -gt 0 ] || stop 'Provide an eMMC partition number'
[ "$(id -u)" = 0 ] || stop 'Run the mount check as root'
devices=
for partition in "$@"; do
  case "$partition" in
    ''|0*|*[!0-9]*) stop 'Invalid eMMC partition number' ;;
  esac
  node="/dev/block/mmcblk0p$partition"
  base="/sys/class/block/mmcblk0p$partition"
  [ -b "$node" ] || stop "No block device for p$partition"
  sys_id=$(cat "$base/dev") || stop "Cannot read device number for p$partition"
  node_id=$(stat -c '%t:%T' "$node") || stop "Cannot stat p$partition"
  case "$node_id" in
    *:*) ;;
    *) stop "Malformed block device number for p$partition" ;;
  esac
  major=${node_id%:*}
  minor=${node_id#*:}
  for field in "$major" "$minor"; do
    case "$field" in
      ''|*[!0-9a-fA-F]*) stop "Malformed block device number for p$partition" ;;
    esac
    [ "${#field}" -le 8 ] || stop "Malformed block device number for p$partition"
  done
  [ "$sys_id" = "$((0x$major)):$((0x$minor))" ] ||
    stop "Block node and sysfs disagree for p$partition"
  [ -d "$base/holders" ] && [ -r "$base/holders" ] && [ -x "$base/holders" ] ||
    stop "Cannot inspect block device holders for p$partition"
  for holder in "$base/holders/"*; do
    if [ -e "$holder" ] || [ -L "$holder" ]; then
      stop "Another block device holds p$partition"
    fi
  done
  devices="$devices $sys_id"
done

# Include both the calling shell and init views. Field 3 is major:minor
# even when the mount source is a symlink, alias or bind mount.
for table in /proc/self/mountinfo /proc/1/mountinfo; do
  mounts=$(cat "$table") || stop "Cannot read $table"
  if ! printf '%s\n' "$mounts" | awk -v devices="$devices" '
    BEGIN {
      n = split(devices, ids)
      for (i = 1; i <= n; i++) target[ids[i]] = 1
    }
    {
      if (NF < 10 || $1 !~ /^[0-9]+$/ || $2 !~ /^[0-9]+$/ ||
          $3 !~ /^[0-9]+:[0-9]+$/ || $4 !~ /^\// || $5 !~ /^\// ||
          $1 in seen) { invalid = 1; next }
      seen[$1] = 1
      for (i = 7; i <= NF && $i != "-"; i++) {
        if ($i !~ /^[a-zA-Z0-9_]+(:[^[:space:]]+)?$/) invalid = 1
      }
      if (i != NF - 3) invalid = 1
      if ($5 == "/") root = 1
      if ($3 in target) mounted = 1
    }
    END { exit (invalid || !root || mounted) }
  '; then
    stop "Target is mounted or $table could not be parsed"
  fi
done
printf '%s\n' IDLE_OK
