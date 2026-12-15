# Source in Git Bash from the repository root. All backups stay on the host.
set -euo pipefail
export MSYS_NO_PATHCONV=1
: "${HDX_WORK:?Set HDX_WORK}" "${ANDROID_SERIAL:?Pin the USB serial}"
[[ $ANDROID_SERIAL =~ ^[a-zA-Z0-9]+$ ]]
export ADB=${ADB:-adb.exe}
identity_check() { python -B scripts/identity.py check "$1"; }
a() { "$ADB" -s "$ANDROID_SERIAL" "$@"; }
r() { a shell "$1" | tr -d '\r'; }
one_thor() {
  local observed
  identity_check "$1" >&2 || return 1
  observed=$("$ADB" devices | tr -d '\r' | awk 'NR>1 && NF {n++; s=$1" "$2} END {if(n!=1) exit 1; print s}')
  [[ $observed == "$ANDROID_SERIAL $1" && $(r 'getprop ro.product.device') == thor &&
     $(r 'id -u') == 0 && $(r 'cat /sys/block/mmcblk0/queue/logical_block_size') == 512 ]]
}
recovery() {
  one_thor recovery || return 1
  case "$(r 'getprop ro.twrp.version')" in
    3.2.3-1|3.5.0_9-0) ;;
    *) echo 'Unexpected recovery' >&2; return 1 ;;
  esac
}
# Size is always in 512-byte sectors. Pass the recorded sector count for p8.
part() {
  local base=/sys/block/mmcblk0/mmcblk0p$1
  [[ $2 =~ ^[1-9][0-9]*$ && $(r "cat $base/size") == "$2" ]] || return 1
  if [[ $# == 3 ]]; then [[ $(r "cat $base/start") == "$3" ]] || return 1; fi
}
idle() {
  local result
  [[ ${1:-} =~ ^[1-9][0-9]*$ ]] || return 1
  # Existing calls can supply a name for readability. The device number
  # is the only mount identity used.
  result=$(a shell -T "sh -s -- $1" < "${BASH_SOURCE[0]%/*}/idle.sh" | tr -d '\r') || return 1
  [[ $result == IDLE_OK ]]
}
local_md5() { md5sum "$1" | cut -d' ' -f1; }
same_md5() {
  local remote
  remote=$(r "md5sum $2") || return 1
  [[ ${remote%% *} == "$(local_md5 "$1")" ]]
}
restore_map() {
  local item n name start sectors path
  recovery || return 1
  for item in 8:boot 21:cache 22:system 23:userdata; do
    n=${item%:*}
    name=${item#*:}
    path=$(r "readlink -f /dev/block/platform/*/by-name/$name") || return 1
    [[ $path == /dev/block/mmcblk0p$n ]] || return 1
    start=$(r "cat /sys/block/mmcblk0/mmcblk0p$n/start") || return 1
    sectors=$(r "cat /sys/block/mmcblk0/mmcblk0p$n/size") || return 1
    [[ $start =~ ^[1-9][0-9]*$ && $sectors =~ ^[1-9][0-9]*$ ]] || return 1
    echo "$name p$n $start $sectors"
  done
}
save_part() {
  local out="$HDX_WORK/original/p$1.img"
  recovery || return 1
  part "$1" "$2" || return 1
  [[ ! -e $out ]] || return 1
  a exec-out "cat /dev/block/mmcblk0p$1" > "$out" || return 1
  [[ $(wc -c < "$out") -eq $((512*$2)) ]] || return 1
  same_md5 "$out" "/dev/block/mmcblk0p$1" || return 1
}
# Preserve the exact pre-action p5 contents on both media before approval.
save_misc() {
  local key=$1 name="$1.before.bin"
  case "$key" in
    02.enter|05.enter) one_thor device || return 1 ;;
    02.clear|04a.clear-before|04a.clear-after|04b.clear|05.clear|rollback.clear) recovery || return 1 ;;
    *) return 1 ;;
  esac
  part 5 4 || return 1
  [[ $(r 'readlink -f /dev/block/platform/*/by-name/misc') == /dev/block/mmcblk0p5 ]] || return 1
  [[ -d ${HDX_MISC_COPY:?Set HDX_MISC_COPY} ]] || return 1
  (set -C; a exec-out 'cat /dev/block/mmcblk0p5' > "$HDX_WORK/$name") || return 1
  [[ $(wc -c < "$HDX_WORK/$name") -eq 2048 ]] || return 1
  same_md5 "$HDX_WORK/$name" /dev/block/mmcblk0p5 || return 1
  (set -C; cat "$HDX_WORK/$name" > "$HDX_MISC_COPY/$name") || return 1
  cmp "$HDX_WORK/$name" "$HDX_MISC_COPY/$name"
}
misc() {
  local file="$HDX_WORK/$1.bin" key=$2 rb
  case "$1:$key" in
    enter:02.enter|enter:05.enter|clear:02.clear|clear:04a.clear-before|clear:04a.clear-after|clear:04b.clear|clear:05.clear|clear:rollback.clear) ;;
    *) return 1 ;;
  esac
  python -B scripts/state.py "$HDX_WORK" require "$key" in_progress || return 1
  case "$1" in
    enter) one_thor device || return 1 ;;
    clear) recovery || return 1 ;;
    *) return 1 ;;
  esac
  part 5 4 || return 1
  [[ $(r 'readlink -f /dev/block/platform/*/by-name/misc') == /dev/block/mmcblk0p5 ]] || return 1
  [[ $(wc -c < "$file") -eq 2048 ]] || return 1
  python -c 'import pathlib,sys; b=bytearray(2048); b[:13]=b"boot-recovery"; b[64:73]=b"recovery\n"; assert pathlib.Path(sys.argv[1]).read_bytes()==(b if sys.argv[2]=="enter" else bytes(2048))' "$file" "$1" || return 1
  rb=$(mktemp "$HDX_WORK/misc.XXXXXXXX") || return 1
  a exec-out 'cat /dev/block/mmcblk0p5' > "$rb" || return 1
  [[ $(wc -c < "$rb") -eq 2048 ]] || return 1
  same_md5 "$rb" /dev/block/mmcblk0p5 || return 1
  cmp "$rb" "$HDX_WORK/$key.before.bin" || return 1
  cmp "$rb" "$HDX_MISC_COPY/$key.before.bin" || return 1
  if cmp -s "$rb" "$file"; then echo 'Already matches'; return 0; fi
  if [[ $1 == enter ]]; then cmp "$rb" "$HDX_WORK/clear.bin"; else cmp "$rb" "$HDX_WORK/enter.bin"; fi || return 1
  local tmp=/tmp/hdx-bcb
  if [[ $1 == enter ]]; then tmp=/data/local/tmp/hdx-bcb; fi
  a push "$file" "$tmp" || return 1
  same_md5 "$file" "$tmp" || return 1
  part 5 4 || return 1
  idle 5 misc || return 1
  r "dd if=$tmp of=/dev/block/mmcblk0p5 bs=2048 count=1 && sync && echo BCB_OK" | grep -Fx BCB_OK || return 1
  a exec-out 'cat /dev/block/mmcblk0p5' | cmp - "$file" || return 1
}
