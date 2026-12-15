#!/usr/bin/env bash
# Run in Git Bash while still in stock Fire OS. Keep all outputs private.
set -euo pipefail
export MSYS_NO_PATHCONV=1
: "${HDX_WORK:?Set HDX_WORK to a private Windows directory}"
export ADB=${ADB:-adb.exe}
python -B scripts/identity.py check device
cd "$HDX_WORK"
serial=$("$ADB" devices | tr -d '\r' | awk 'NR>1 && NF {n++; s=$1; state=$2} END {if (n!=1 || state!="device") exit 1; print s}')
[[ $serial =~ ^[A-Za-z0-9]+$ && $serial == "${ANDROID_SERIAL:?Pin the USB device first}" ]] || exit 2
read_fire() { "$ADB" -s "$serial" shell "$1" | tr -d '\r'; }
[[ $(read_fire 'getprop ro.product.device') == thor ]] || exit 2
[[ $(read_fire 'getprop ro.product.model') == KFTHWI ]] || exit 2
# Fire OS lacks tr. Compare its original expression with separate host parsing.
mf=$(read_fire 'cat /sys/class/block/mmcblk0/device/manfid')
sn=$(read_fire 'cat /sys/class/block/mmcblk0/device/serial')
[[ $mf =~ ^0x[0-9a-f]{6}$ && $sn =~ ^0x[0-9a-f]{8}$ ]] || exit 3
input=$(read_fire 'id=$(cat /sys/class/block/mmcblk0/device/{manfid,serial}); echo 0x${id:6:2}${id:11:8}')
[[ $input =~ ^0x[0-9a-f]{10}$ && $input == "0x${mf:6:2}${sn:2}" ]] || exit 3
echo '3f4f5a530cd4a4600f32dbe1ef70d6a7864bd4370cdf34db0c92d47422406204 *bin/cuber' | sha256sum -c -
umask 077
mkdir codes
printf '%s\n' "$serial" > codes/device.txt
# A fresh directory and distinct filenames prevent a stale pull passing twice.
tmp=/data/local/tmp/hdx-code-$$
[[ $(read_fire "mkdir $tmp && echo CREATED") == CREATED ]] || exit 4
"$ADB" -s "$serial" push bin/cuber "$tmp/cuber"
for i in 1 2; do
  [[ $(read_fire "chmod 0755 $tmp/cuber && echo $input | $tmp/cuber > $tmp/out$i && echo CREATED") == CREATED ]] || exit 4
  "$ADB" -s "$serial" pull "$tmp/out$i" "codes/run$i"
  [[ $(wc -c < "codes/run$i") -eq 256 ]] || exit 4
done
cmp codes/run1 codes/run2
cp codes/run1 codes/unlock.code
cmp codes/run2 codes/unlock.code
read_fire "rm $tmp/out1 $tmp/out2 $tmp/cuber && rmdir $tmp"
echo 'OK codes/unlock.code (256 bytes, two identical runs)'
