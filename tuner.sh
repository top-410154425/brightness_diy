#!/system/bin/sh
# =========================================================
# 亮度 DIY - 核心调节逻辑
# 作者 top大佬（酷安）
# =========================================================

MODDIR="${0%/*}"
CONFIG="$MODDIR/config.conf"
MODULE_PROP="$MODDIR/module.prop"
LOCKFILE="$MODDIR/cache/tuner.pid"
MAX_FILE="$MODDIR/cache/max_brightness"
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
LOG_FILE="$MODDIR/logs/brightness_diy.log"

# 原子写入工具
atomic_write() {
    local content="$1"
    local target="$2"
    local tmp="${target}.tmp.$$"
    printf '%s\n' "$content" > "$tmp" && mv "$tmp" "$target"
}

# ---------------------------------------------------------
# 日志函数（最多 600 行，保留头部）
# ---------------------------------------------------------
log() {
    printf '%s\n' "$(date '+%Y-%m-%d %H:%M:%S') $1" >> "$LOG_FILE"

    lines=$(wc -l < "$LOG_FILE")
    if [ "$lines" -gt 600 ]; then
        head -n 4 "$LOG_FILE" > "$LOG_FILE.tmp"
        tail -n +15 "$LOG_FILE" >> "$LOG_FILE.tmp"
        mv "$LOG_FILE.tmp" "$LOG_FILE"
    fi
}

# ---------------------------------------------------------
# 写入日志头部
# ---------------------------------------------------------
print_header() {
    MODULE_VERSION="未知"
    [ -f "$MODULE_PROP" ] && \
        MODULE_VERSION=$(grep '^version=' "$MODULE_PROP" | cut -d'=' -f2)

    {
        echo "模块版本: $MODULE_VERSION"
        echo "机型: $(getprop ro.product.model)"
        echo "Android: $(getprop ro.build.version.release)"
        [ -f "$MAX_FILE" ] && echo "最大亮度: $(cat "$MAX_FILE")"
    } > "$LOG_FILE"
    
    state=$(get_screen_state)
        case "$state" in
            Awake) log "→ 屏幕状态：亮屏" ;;
            Asleep) log "→ 屏幕状态：息屏" ;;
        esac


    mode=$(settings get system screen_brightness_mode)
        case "$mode" in
            1) log "→ 自动亮度状态：开启" ;;
            *) log "→ 自动亮度状态：关闭" ;;
        esac
}

# ---------------------------------------------------------
# 基础工具
# ---------------------------------------------------------

clamp() {
    local val="$1"
    local min="$2"
    local max="$3"
    [ "$val" -lt "$min" ] && val="$min"
    [ "$val" -gt "$max" ] && val="$max"
    echo "$val"
}

# ---------------------------------------------------------
# 获取最大亮度值
# ---------------------------------------------------------
get_and_save_max_brightness() {
    log "→ 尝试打开自动亮度以探测最大值"

    orig_mode=$(settings get system screen_brightness_mode)
    orig_brightness=$(settings get system screen_brightness)

    settings put system screen_brightness_mode 1
    mode=$(settings get system screen_brightness_mode)
    [ "$mode" != "1" ] && {
        log "✗ 自动亮度仍不可用，等待下次重试"
        settings put system screen_brightness_mode "$orig_mode"
        settings put system screen_brightness "$orig_brightness"
        return
    }

    log "→ 自动亮度已可用，开始探测最大亮度"
    settings put system screen_brightness 65535
    real_max=$(settings get system screen_brightness)

    settings put system screen_brightness_mode "$orig_mode"
    settings put system screen_brightness "$orig_brightness"

    case "$real_max" in
        65535|0|"")
            log "✗ 探测失败，异常值: $real_max"
            return
            ;;
    esac

    if [ "$real_max" -lt 255 ]; then
        log "✗ 探测失败，亮度过低 (<255): $real_max"
        return
    fi

    echo "$real_max" > "$MAX_FILE"
    log "✔ 最大亮度写入缓存: $real_max"
    
    print_header
}

read_max_brightness() {
    [ -f "$MAX_FILE" ] && cat "$MAX_FILE"
}

# ---------------------------------------------------------
# 环境光 Lux（多源兼容）
# ---------------------------------------------------------
get_lux() {
    lux=""
    
    # 第一优先级：dumpsys display（系统权威状态）
    [ -z "$lux" ] && \
        lux=$(printf '%s\n' "$dumpsys_display" 2>/dev/null | grep 'mAmbientLux=' | \
              sed 's/.*mAmbientLux=\([0-9]*\)\..*/\1/' | head -n 1)

    # 第二优先级：内核 SysFS（低消耗，无 dumpsys 开销）
    if [ -f "/sys/class/lightsensor/lightsensor/lux" ]; then
        lux=$(cat "/sys/class/lightsensor/lightsensor/lux" 2>/dev/null)
    fi
    
    # 第三优先级：硬件抽象层（厂商 ROM 备用）
    [ -z "$lux" ] && \
        lux=$(dumpsys hardware.lights 2>/dev/null | \
              grep 'AmbientLight' | sed 's/.*=\([0-9]*\).*/\1/' | head -n 1)

    # 第四优先级：sensorservice（老设备备用）
    [ -z "$lux" ] && \
        lux=$(dumpsys sensorservice 2>/dev/null | \
              grep 'lux' | sed 's/.*lux\s*:\s*\([0-9]*\).*/\1/' | head -n 1)

    # 第五优先级：proc 节点（较少见）
    [ -z "$lux" ] && [ -f "/proc/ambient_light" ] && \
        lux=$(cat "/proc/ambient_light" 2>/dev/null)

    # 兜底
    if [ -z "$lux" ]; then
        lux="$DARK_LUX"
        log "⚠ Lux 获取失败，使用兜底值 DARK_LUX=$DARK_LUX"
    fi

    echo "$lux"
}

last_pause_state=""
last_screen_state=""
last_auto_state=""
last_pct_state=""
# ---------------------------------------------------------
# 屏幕状态（多源判断）
# ---------------------------------------------------------

get_screen_state() {
    # 第一优先级：display（最准）
    state=$(printf '%s\n' "$dumpsys_display" 2>/dev/null | grep 'mScreenState=' | tail -n 1)
    case "$state" in
        *ON*) echo "Awake"; return ;;
        *OFF*) echo "Asleep"; return ;;
    esac

    # 第二优先级：power
    state=$(dumpsys power | grep 'mWakefulness=' | tail -n 1)
    case "$state" in
        *Awake*) echo "Awake"; return ;;
        *Dozing*|*Asleep*) echo "Asleep"; return ;;
    esac

    # 第三优先级：deviceidle
    state=$(dumpsys deviceidle get screen 2>/dev/null)
    case "$state" in
        true|ACTIVE) echo "Awake"; return ;;
        false|INACTIVE|IDLE|WAITING_FOR_LOCK) echo "Asleep"; return ;;
    esac
    
    # 兜底息屏
    echo "Asleep"
}

check_screen_and_auto() {
    state=$(get_screen_state)
    [ "$state" != "$last_screen_state" ] && {
        case "$state" in
            Awake) log "→ 屏幕状态变化：亮屏" ;;
            Asleep) log "→ 屏幕状态变化：息屏" ;;
        esac
        last_screen_state="$state"
        last_written_brightness=""
    }

    mode=$(settings get system screen_brightness_mode)
    [ "$mode" != "$last_auto_state" ] && {
        case "$mode" in
            1) log "→ 自动亮度状态：开启" 
            atomic_write "开启" "$MODE_FILE" ;;  # 自动亮度状态写入缓存
            *) log "→ 自动亮度状态：关闭"
            atomic_write "关闭" "$MODE_FILE" ;;  # 自动亮度状态写入缓存
        esac
        last_auto_state="$mode"
    }
}

# ---------------------------------------------------------
# 模块启动：删除部分缓存与日志/创建文件夹
# ---------------------------------------------------------
rm -f "$LOG_FILE"
rm -f "$MAX_FILE"

mkdir -p "$MODDIR/logs"
mkdir -p "$MODDIR/cache"

# ---------------------------------------------------------
# PID锁（防多进程运行）
# ---------------------------------------------------------
if [ -f "$LOCKFILE" ]; then
    OLD_PID=$(cat "$LOCKFILE")
    case "$OLD_PID" in
        ''|*[!0-9]*) 
            rm -f "$LOCKFILE"
            ;;
        *)
            # 同时判断 PID 存在 + 进程名包含 PID值
            if ps -A "$OLD_PID" | grep "$OLD_PID" >/dev/null 2>&1; then
                echo "程序已在运行 (PID=$OLD_PID)，本次退出"
                exit 0
            fi
            rm -f "$LOCKFILE"
            ;;
    esac
fi
echo $$ > "$LOCKFILE"

# ---------------------------------------------------------
# 加载配置
# ---------------------------------------------------------
DARK_LUX=1
BRIGHT_LUX=1500
DARK_PCT=10
BRIGHT_PCT=99
BRIGHTNESS_GAMMA=200
TRANSITION_DURATION=1

last_written_brightness=""
LAST_LUX=""
last_direction="+"

# 配置热重载
CONFIG_MTIME=0

# ---------- 非数字检测 ----------
is_number() {
    case "$1" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}

load_config() {
    if [ -f "$CONFIG" ]; then
        # 1. 加载配置
        . "$CONFIG"

        # 2. 更新时间戳
        CONFIG_MTIME=$(stat -c %Y "$CONFIG" 2>/dev/null || date -r "$CONFIG" +%s 2>/dev/null || echo "0")

        # =========================================================
        # 配置防呆
        # =========================================================
        
        # ---------- 模块暂停开关 ----------
        case "$SERVICE_PAUSE" in
            1) SERVICE_PAUSE=1 ;;
            *) SERVICE_PAUSE=0 ;;
        esac

        # ---------- 环境光范围 ----------
        is_number "$DARK_LUX" || DARK_LUX=1
        is_number "$BRIGHT_LUX" || BRIGHT_LUX=1500
        [ "$DARK_LUX" -lt 1 ] && DARK_LUX=1
        [ "$BRIGHT_LUX" -le "$DARK_LUX" ] && BRIGHT_LUX=$(( DARK_LUX + 1 ))

        # ---------- 亮度百分比 ----------
        is_number "$DARK_PCT" || DARK_PCT=10
        is_number "$BRIGHT_PCT" || BRIGHT_PCT=99
        [ "$DARK_PCT" -lt 1 ] && DARK_PCT=1
        [ "$DARK_PCT" -gt 99 ] && DARK_PCT=99
        [ "$BRIGHT_PCT" -lt "$DARK_PCT" ] && BRIGHT_PCT=$(( DARK_PCT + 1 ))
        [ "$BRIGHT_PCT" -gt 100 ] && BRIGHT_PCT=100

        # ---------- 亮度增长速度 ----------
        is_number "$BRIGHTNESS_GAMMA" || BRIGHTNESS_GAMMA=200
        [ "$BRIGHTNESS_GAMMA" -lt 50 ] && BRIGHTNESS_GAMMA=50
        [ "$BRIGHTNESS_GAMMA" -gt 500 ] && BRIGHTNESS_GAMMA=500

        # ---------- 亮度渐变速度 ----------
        is_number "$TRANSITION_DURATION" || TRANSITION_DURATION=1
        [ "$TRANSITION_DURATION" -lt 1 ] && TRANSITION_DURATION=1
        [ "$TRANSITION_DURATION" -gt 5 ] && TRANSITION_DURATION=5
        
        # 配置防呆后原子写入缓存
        atomic_write "$DARK_LUX"           "$DARK_LUX_FILE"
        atomic_write "$BRIGHT_LUX"         "$BRIGHT_LUX_FILE"
        atomic_write "$DARK_PCT"           "$DARK_PCT_FILE"
        atomic_write "$BRIGHT_PCT"         "$BRIGHT_PCT_FILE"
        atomic_write "$BRIGHTNESS_GAMMA"   "$BRIGHTNESS_GAMMA_FILE"
        atomic_write "$TRANSITION_DURATION" "$TRANSITION_DURATION_FILE"
    fi
}

# 初始加载
load_config

# ---------------------------------------------------------
# 主循环
# ---------------------------------------------------------
while true; do
    # dumpsys display写入变量缓存
    dumpsys_display=$(dumpsys display 2>/dev/null | grep -E 'mScreenState=|mAmbientLux=')
    
    # 检测配置文件是否变更
    curr_mtime=$(stat -c %Y "$CONFIG" 2>/dev/null || date -r "$CONFIG" +%s 2>/dev/null || echo "0")
    if [ "$curr_mtime" != "$CONFIG_MTIME" ]; then
        load_config
        last_written_brightness=""
        log "🔄 配置已热重载"
    fi

    check_screen_and_auto
    
    # 息屏时模块暂停
    if [ "$last_screen_state" = "Asleep" ]; then
        sleep 2
        continue
    fi

    SYS_MAX=$(read_max_brightness)
    if [ -z "$SYS_MAX" ]; then
        get_and_save_max_brightness
        sleep 2
        continue
    fi
    
    # 模块暂停开关
    if [ "$SERVICE_PAUSE" = "1" ]; then
        if [ "$last_pause_state" != "1" ]; then
            log "⏸ 模块已暂停，模块暂停调节亮度"
            atomic_write "1" "$SERVICE_PAUSE_FILE"  # 暂停状态写入缓存
            last_pause_state=1
            #清除lux、pct缓存
            rm -f "$LUX_FILE"
            rm -f "$PCT_FILE"
            last_pct_state=""
            LAST_LUX=""
        fi
        sleep 2
        continue
    else
        # 恢复运行提示
        if [ "$last_pause_state" != "0" ]; then
            log "▶ 模块已恢复运行"
            atomic_write "0" "$SERVICE_PAUSE_FILE"  # 运行状态写入缓存
            last_pause_state=0
        fi
    fi
    
    mode=$(settings get system screen_brightness_mode)
    if [ "$mode" != "1" ]; then
        #清除lux、pct缓存
        rm -f "$LUX_FILE"
        rm -f "$PCT_FILE"
        last_pct_state=""
        LAST_LUX=""
        sleep 2
        continue
    fi

    sys_brightness=$(settings get system screen_brightness)
    if [ -z "$last_written_brightness" ]; then
        last_written_brightness="$sys_brightness"
        log "→ 初始化亮度=$last_written_brightness"
    fi

    if [ "$sys_brightness" != "$last_written_brightness" ]; then
        log "⚠ 检测到亮度被干预：系统=$sys_brightness 模块=$last_written_brightness"
    fi

    lux=$(get_lux)
    if [ "$lux" != "$LAST_LUX" ]; then
        log "→ 环境光变化: $LAST_LUX → $lux"
        atomic_write "$lux" "$LUX_FILE" # lux原子写入缓存
        LAST_LUX="$lux"
    fi

    if [ "$lux" -le "$DARK_LUX" ]; then
        pct="$DARK_PCT"
    elif [ "$lux" -ge "$BRIGHT_LUX" ]; then
        pct="$BRIGHT_PCT"
    else
        diff=$(( BRIGHT_LUX - DARK_LUX ))
        range=$(( BRIGHT_PCT - DARK_PCT ))

        # 基础比例（0 ~ 100）
        ratio=$(( (lux - DARK_LUX) * 100 ))
        ratio=$(( ratio / diff ))

        # 亮度增长速度修正
        gamma_ratio=$(( ratio * BRIGHTNESS_GAMMA / 100 ))

        pct=$(( DARK_PCT + gamma_ratio * range / 100 ))
    fi

    pct=$(clamp "$pct" 1 100)
    target_brightness=$(( SYS_MAX * pct / 100 ))

    log "→ 读取: 环境光=$lux | 百分比=$pct% | 曲率=$BRIGHTNESS_GAMMA | 暗光=$DARK_LUX | 亮光=$BRIGHT_LUX | 系统亮度=$sys_brightness | 目标亮度=$target_brightness"
    
    if [ "$pct" != "$last_pct_state" ]; then
        atomic_write "$pct%" "$PCT_FILE" # pct原子写入缓存
    fi
    last_pct_state="$pct"
    
    diff_to_target=$(( target_brightness - last_written_brightness ))
    diff_to_target=${diff_to_target#-}

    if [ "$diff_to_target" -gt 0 ]; then
        step=$(( diff_to_target / TRANSITION_DURATION ))
        [ "$step" -lt 1 ] && step=1

        if [ "$target_brightness" -gt "$last_written_brightness" ]; then
            last_written_brightness=$(( last_written_brightness + step ))
        else
            last_written_brightness=$(( last_written_brightness - step ))
        fi
        
        last_written_brightness=$(clamp "$last_written_brightness" 1 "$SYS_MAX")
        settings put system screen_brightness "$last_written_brightness"
        log "→ 写入: $TRANSITION_DURATION 档渐变: 步长=$step | 写入=$last_written_brightness"
    else
        if [ "$last_direction" = "+" ]; then
            last_written_brightness=$(( last_written_brightness - 1 ))
            last_direction="-"
        else
            last_written_brightness=$(( last_written_brightness + 1 ))
            last_direction="+"
        fi
        
        last_written_brightness=$(clamp "$last_written_brightness" 1 "$SYS_MAX")
        settings put system screen_brightness "$last_written_brightness"
        log "→ 微扰（防系统干预） | 写入=$last_written_brightness"
    fi

    sleep 1
done
