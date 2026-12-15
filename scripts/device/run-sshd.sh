#!/system/bin/sh
# One manual OpenSSH session. Reboot leaves the revised boot hook closed.
set -eu
umask 077
pidfile=/data/ssh/run-sshd.pid
config=/data/ssh/sshd_config
server=/system/bin/sshd
chain=HDX_SSH

[ "$(id -u)" = 0 ] || exit 1

first_input_rule() {
  rules=$(iptables -S INPUT) || return 1
  printf '%s\n' "$rules" | awk '/^-A INPUT / {print; exit}'
}

check_jump() {
  [ "$(first_input_rule)" = "-A INPUT -p tcp -m tcp --dport 22 -j $chain" ]
}

check_closed() {
  check_jump || return 1
  rules=$(iptables -S "$chain") || return 1
  [ "$rules" = "-N $chain
-A $chain -j DROP
-A $chain -j DROP" ]
}

block_ssh() {
  if ! iptables -S "$chain" >/dev/null 2>&1; then
    iptables -N "$chain" &&
      iptables -A "$chain" -j DROP &&
      iptables -A "$chain" -j DROP || return 1
  fi
  # Replace the first rule atomically, so closing never removes the last DROP.
  iptables -R "$chain" 1 -j DROP || return 1
  if ! check_jump; then
    iptables -I INPUT 1 -p tcp --dport 22 -j "$chain" || return 1
  fi
  check_closed
}

supervisor_running() {
  case "$1" in ''|0|1|*[!0-9]*) return 1 ;; esac
  (tr '\000' '\n' < "/proc/$1/cmdline") 2>/dev/null |
    grep -Fxq /data/ssh/run-sshd.sh
}

listeners() {
  table=$(netstat -ltn) || return 1
  printf '%s\n' "$table" | awk '$4 ~ /:22$/ && $NF == "LISTEN" {print $4}'
}

close_ssh() {
  block_ssh || echo 'Firewall check failed. Keep Wi-Fi disconnected.' >&2
  if [ -f "$pidfile" ]; then
    old=$(cat "$pidfile") || return 1
    if supervisor_running "$old"; then
      kill "$old" || return 1
      for i in 1 2 3 4 5 6 7 8 9 10; do
        supervisor_running "$old" || break
        sleep 1
      done
      if supervisor_running "$old"; then return 1; fi
    fi
  fi
  block_ssh || return 1
  found=$(listeners) || return 1
  [ -z "$found" ] || return 1
  echo SSH_CLOSED
}

prepare_keys() {
  check_closed || return 1
  for type in ed25519 rsa; do
    key=/data/ssh/ssh_host_"$type"_key
    if [ ! -f "$key" ]; then
      /system/bin/ssh-keygen -t "$type" -f "$key" -N "" >&2 || return 1
    fi
  done
  "$server" -t -f "$config"
}

serve() {
  pc=$1
  printf '%s\n' "$pc" | awk -F . '
    NF == 4 {
      for (i = 1; i <= 4; i++)
        if ($i !~ /^(0|[1-9][0-9]?[0-9]?)$/ || $i > 255) exit 1
      ok = 1
    }
    END { if (!ok) exit 1 }
  '
  if [ -f "$pidfile" ]; then
    old=$(cat "$pidfile")
    if supervisor_running "$old"; then exit 1; fi
    [ "$(cat "$pidfile")" = "$old" ] || exit 1
    rm -f "$pidfile"
  fi

  child=
  finish() {
    trap '' HUP TERM INT
    block_ssh || echo 'Unable to confirm firewall closure. Disconnect Wi-Fi.' >&2
    if [ -n "$child" ]; then
      kill "$child" 2>/dev/null || true
      wait "$child" 2>/dev/null || true
    fi
    if [ "$(cat "$pidfile" 2>/dev/null)" = "$$" ]; then rm -f "$pidfile"; fi
  }
  printf '%s\n' "$$" > "$pidfile.$$"
  if ! ln "$pidfile.$$" "$pidfile"; then
    rm -f "$pidfile.$$"
    exit 1
  fi
  trap finish EXIT
  trap 'exit 1' HUP TERM INT
  rm -f "$pidfile.$$"

  check_closed
  found=$(listeners)
  [ -z "$found" ]
  "$server" -t -f "$config"
  iptables -R "$chain" 1 -i wlan0 -s "$pc/32" -j ACCEPT
  check_jump
  rules=$(iptables -S "$chain")
  [ "$rules" = "-N $chain
-A $chain -s $pc/32 -i wlan0 -j ACCEPT
-A $chain -j DROP" ]
  "$server" -f "$config" -D -e &
  child=$!
  wait "$child"
}

case "${1:-}" in
  close) close_ssh ;;
  prepare) prepare_keys ;;
  serve) [ "$#" = 2 ] && serve "$2" ;;
  *) echo 'Choose close, prepare or serve.' >&2; exit 2 ;;
esac
