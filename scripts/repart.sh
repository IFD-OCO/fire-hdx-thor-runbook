#!/sbin/sh
# Recovery only. Original 64 GB layout only. No default write mode.
set -eu
disk=/dev/block/mmcblk0
mode=${1:-}
case "$mode" in
  --pretend) flag=--pretend ;;
  --apply) flag='' ;;
  *) echo 'Use --pretend or --apply and the USB serial'; exit 2 ;;
esac
donefile="/tmp/repart$mode.done"
lock=/tmp/hdx-repart.lock
if ! mkdir "$lock"; then
  echo 'STOP: repartition lock exists or could not be acquired. Review the live state.' >&2
  exit 2
fi
# Keep the lock on every failure. A completion marker cannot exclude
# another running process and is created only by the lock holder.
if [ -e "$donefile" ] || [ -L "$donefile" ]; then
  echo 'STOP: this repartition step has a prior result. Review the live state.' >&2
  exit 2
fi
finish() {
  rc=$?
  (set -C; printf 'RC=%s\n' "$rc" > "$donefile") || exit 1
  if [ "$rc" -eq 0 ]; then
    rmdir "$lock" || exit 1
  fi
  exit "$rc"
}
trap finish EXIT
[ -n "${2:-}" ] && [ "$(getprop ro.serialno)" = "$2" ] || exit 3
[ "$(getprop ro.product.device)" = thor ]
[ "$(getprop sys.usb.config)" = adb ]
[ "$(getprop ro.twrp.version)" = 3.5.0_9-0 ]
[ "$(id -u)" = 0 ]
[ "$(cat /sys/block/mmcblk0/queue/logical_block_size)" = 512 ]
[ "$(cat /sys/block/mmcblk0/size)" = 122142720 ]
[ -s /tmp/gpt_sgdisk.bak ]
[ -s /tmp/original.table ]
sgdisk --print "$disk" > /tmp/live.table
cmp /tmp/original.table /tmp/live.table
[ "$(awk '/^[ ]*[0-9]+ / {n++} END{print n}' /tmp/live.table)" = 23 ]
sgdisk --verify "$disk" > /tmp/verified.table
grep -F 'No problems' /tmp/verified.table
check_part() {
  base=/sys/block/mmcblk0/mmcblk0p$1
  [ "$(cat "$base/start")" = "$2" ]
  [ "$(cat "$base/size")" = "$3" ]
  awk -v p="$1" -v s="$2" -v n="$3" -v label="$4" \
    '$1==p && $2==s && $3==s+n-1 && $NF==label {ok=1} END{exit !ok}' /tmp/live.table
}
check_part 21 1613824 2097152 cache
check_part 22 3710976 2555904 system
check_part 23 6266880 115875807 userdata
check_idle() {
  [ "$(sh /tmp/hdx-idle.sh 21 22 23)" = IDLE_OK ]
}
check_idle
info() {
  sgdisk --info="$1" "$disk" > "/tmp/info$1.$2"
}
field() { awk -v prefix="$1" 'index($0,prefix)==1 {print $NF}' "$2"; }
for p in 22 23; do
  info "$p" before
  file="/tmp/info$p.before"
  grep -q '^Attribute flags: 1000000000000000$' "$file"
  grep -Eq '^Partition GUID code: [0-9a-fA-F-]{36} .*Microsoft basic data' "$file"
  grep -Eq '^Partition unique GUID: [0-9a-fA-F-]{36}$' "$file"
done
type=$(awk '/^Partition GUID code:/ {print $4}' /tmp/info22.before)
[ "$type" = "$(awk '/^Partition GUID code:/ {print $4}' /tmp/info23.before)" ]
u22=$(field 'Partition unique GUID:' /tmp/info22.before)
u23=$(field 'Partition unique GUID:' /tmp/info23.before)
[ -n "$u22" ] && [ -n "$u23" ] && [ "$u22" != "$u23" ]
if [ "$mode" = --apply ]; then
  [ "$(cat /tmp/repart--pretend.done)" = RC=0 ]
fi
check_idle
sgdisk $flag --delete=22 --delete=23 \
  --new=22:3710976:11051007 --change-name=22:system --typecode=22:"$type" --partition-guid=22:"$u22" --attributes=22:=:1000000000000000 \
  --new=23:11051008:122142686 --change-name=23:userdata --typecode=23:"$type" --partition-guid=23:"$u23" --attributes=23:=:1000000000000000 \
  --print "$disk"
sync
if [ "$mode" = --apply ]; then
  sgdisk --verify "$disk" > /tmp/verified.table
  grep -F 'No problems' /tmp/verified.table
  sgdisk --print "$disk" > /tmp/new.table
  for p in 22 23; do
    info "$p" after
    for state in before after; do
      grep -E '^Partition (GUID code|unique GUID|name):|^Attribute flags:' "/tmp/info$p.$state" > "/tmp/meta$p.$state"
    done
    cmp "/tmp/meta$p.before" "/tmp/meta$p.after"
  done
fi
echo 'Checks passed'
