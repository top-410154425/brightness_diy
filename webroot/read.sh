#!/system/bin/sh

MODDIR="${0%/*}/.."  # webroot 的父目录是模块根目录

read_cache() {
    file="$1"
    default="${2:--}"
    val=$(cat "$file" 2>/dev/null)
    [ -z "$val" ] && val="$default"
    echo "$val"
}

LUX_FILE="$MODDIR/cache/lux"
PCT_FILE="$MODDIR/cache/pct"
MODE_FILE="$MODDIR/cache/mode"
SERVICE_PAUSE_FILE="$MODDIR/cache/service_pause"

DARK_LUX_FILE="$MODDIR/cache/dark_lux"
BRIGHT_LUX_FILE="$MODDIR/cache/bright_lux"
DARK_PCT_FILE="$MODDIR/cache/dark_pct"
BRIGHT_PCT_FILE="$MODDIR/cache/bright_pct"
BRIGHTNESS_GAMMA_FILE="$MODDIR/cache/brightness_gamma"
TRANSITION_DURATION_FILE="$MODDIR/cache/transition_duration"

echo "SERVICE_PAUSE=$(read_cache "$SERVICE_PAUSE_FILE")" #模块开关/模块状态，可读取到 1=关/暂停，0=开/运行中
echo "AUTO_MODE=$(read_cache "$MODE_FILE")" #自动亮度，可读取到具体内容
echo "CURRENT_BRIGHTNESS=$(read_cache "$PCT_FILE")" #目标亮度，可读取到具体内容
echo "CURRENT_LUX=$(read_cache "$LUX_FILE")" #环境光，可读取到具体数值
echo "DARK_LUX=$(read_cache "$DARK_LUX_FILE")" #暗处环境光，可读取到具体数值
echo "BRIGHT_LUX=$(read_cache "$BRIGHT_LUX_FILE")" #亮处环境光，可读取到具体数值
echo "DARK_PCT=$(read_cache "$DARK_PCT_FILE")" #暗处亮度百分比，可读取到具体数值
echo "BRIGHT_PCT=$(read_cache "$BRIGHT_PCT_FILE")" #亮处亮度百分比，可读取到具体数值
echo "BRIGHTNESS_GAMMA=$(read_cache "$BRIGHTNESS_GAMMA_FILE")" #亮度曲线曲率，可读取到具体数值
echo "TRANSITION_DURATION=$(read_cache "$TRANSITION_DURATION_FILE")" #亮度过度时间，可读取到具体数值

exit 0
