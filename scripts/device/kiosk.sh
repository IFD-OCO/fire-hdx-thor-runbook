#!/system/bin/sh
# Open WiFiAnalyzer after Android boots when kiosk mode is enabled.
set -e
input keyevent KEYCODE_WAKEUP
am start -n com.vrem.wifianalyzer/.MainActivity
