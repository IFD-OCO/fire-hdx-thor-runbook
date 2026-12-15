#!/system/bin/sh
# Record local status every ten minutes. A gap can include time spent suspended.
export ANDROID_DATA=/data ANDROID_ROOT=/system
umask 077
log=/data/local/hdx-watch.log
battery=/sys/class/power_supply/bq27x41
pidfile=/data/local/hdx-watch.pid
if [ -f "$pidfile" ]; then
  old=$(cat "$pidfile") || exit 1
  case "$old" in
    ''|*[!0-9]*) ;;
    *) tr '\000' '\n' 2>/dev/null < "/proc/$old/cmdline" |
         grep -Fxq /data/local/hdx-watch.sh && exit 0 ;;
  esac
  rm -f "$pidfile" || exit 1
fi
printf '%s\n' "$$" > "$pidfile.$$" || exit 1
if ! ln "$pidfile.$$" "$pidfile"; then
  rm -f "$pidfile.$$"
  exit 1
fi
rm -f "$pidfile.$$"
trap '[ "$(cat "$pidfile" 2>/dev/null)" != "$$" ] || rm -f "$pidfile"; exit 0' TERM INT

while :; do
  if [ -f "$log" ] && [ "$(wc -c < "$log")" -gt 2000000 ]; then
    mv "$log" "$log.old" || exit 1
  fi
  address=$(ip -4 addr show wlan0 2>/dev/null |
    grep -o 'inet [0-9.]*' | head -n 1 | cut -d' ' -f2)
  gateway=$(ip route show table all 2>/dev/null |
    grep '^default via .* dev wlan0' | head -n 1 | cut -d' ' -f3)
  reachability=unknown
  if [ -n "$gateway" ]; then
    reachability=failed
    ping -c1 -W3 "$gateway" >/dev/null 2>&1 && reachability=ok
  fi
  ssh_state=down
  netstat -ltn 2>/dev/null | grep -Eq ':22[[:space:]].*LISTEN' && ssh_state=listen
  mem=$(( ( $(grep '^MemFree:' /proc/meminfo | tr -s ' ' | cut -d' ' -f2) +
            $(grep '^Cached:' /proc/meminfo | tr -s ' ' | cut -d' ' -f2) ) / 1024 ))
  crash=$(dmesg 2>/dev/null | grep -iE 'firmware crash|wmi is not ready' | grep -vic 'crash notify')
  suspend=$(grep '^success' /sys/kernel/debug/suspend_stats 2>/dev/null | tr -s ' ' | cut -d' ' -f2)
  ims=
  for name in ims_rtp_daemon imsdatadaemon imsqmidaemon; do
    state=$(getprop "init.svc.$name")
    [ "$state" = stopped ] || ims="${ims:+$ims,}$name:${state:-unknown}"
  done
  boot=$(cut -c1-8 /proc/sys/kernel/random/boot_id)
  printf '%s up=%s ip=%s gw=%s ssh=%s bat=%s%% %s t=%s mem=%sM crash=%s susp=%s load=%s ims=%s boot=%s\n' \
    "$(date '+%m-%d %H:%M:%S')" "$(cut -d' ' -f1 /proc/uptime)" \
    "${address:-none}" "$reachability" "$ssh_state" \
    "$(cat "$battery/capacity" 2>/dev/null)" "$(cat "$battery/status" 2>/dev/null)" \
    "$(cat "$battery/temp" 2>/dev/null)" "$mem" "$crash" "${suspend:-unknown}" \
    "$(cut -d' ' -f1-3 /proc/loadavg)" "${ims:-stopped}" "$boot" >> "$log"
  sleep 600
done
