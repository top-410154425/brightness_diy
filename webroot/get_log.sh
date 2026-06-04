#!/system/bin/sh
LOG="/data/adb/modules/brightness_diy/logs/brightness_diy.log"
[ -f "$LOG" ] && tail -n 600 "$LOG"
