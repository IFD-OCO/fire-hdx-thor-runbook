#!/system/bin/sh
# LineageOS calls this hook as root from /system/etc/init.d/90userinit.
umask 077
if [ -f /data/local/hdx-stabilize ] || [ -f /data/local/hdx-kiosk ]; then
  setsid /system/bin/sh -c '
    while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 5; done
    if [ -f /data/local/hdx-stabilize ]; then
      for service in ims_rtp_daemon imsdatadaemon imsqmidaemon; do
        case "$(getprop "init.svc.$service")" in ""|stopped) ;; *) stop "$service" ;; esac
      done
      /system/bin/sh /data/local/hdx-watch.sh &
    fi
    if [ -f /data/local/hdx-kiosk ]; then
      /system/bin/sh /data/local/kiosk.sh
    fi
  ' </dev/null >/dev/null 2>&1 &
fi
