#!/system/bin/sh

# ============================================================
# 初始化与环境
# ============================================================
umask 022
MODDIR="${0%/*}/.."  # webroot 的父目录是模块根目录

CONFIG="$MODDIR/config.conf"
SERVICE_PAUSE_FILE="$MODDIR/cache/service_pause"
DARK_LUX_FILE="$MODDIR/cache/dark_lux"
BRIGHT_LUX_FILE="$MODDIR/cache/bright_lux"
DARK_PCT_FILE="$MODDIR/cache/dark_pct"
BRIGHT_PCT_FILE="$MODDIR/cache/bright_pct"
BRIGHTNESS_GAMMA_FILE="$MODDIR/cache/brightness_gamma"
TRANSITION_DURATION_FILE="$MODDIR/cache/transition_duration"

# ============================================================
# 原子写入函数
# ============================================================
atomic_write() {
    local value="$1"
    local file="$2"
    local tmp="${file}.tmp.$$"
    printf '%s\n' "$value" > "$tmp" && mv "$tmp" "$file"
}

# ============================================================
# 输入检查
# ============================================================
# 检查 stdin 是否被重定向（防止脚本被直接运行）
if [ -t 0 ]; then
    echo "ERROR: 未接收到标准输入（请通过管道传入配置）"
    exit 1
fi

# 读取 Base64 数据
base64_data=$(cat)
if [ -z "$base64_data" ]; then
    echo "ERROR: 接收到的配置数据为空"
    exit 1
fi

# Base64 解码
config_content=$(printf '%s\n' "$base64_data" | base64 -d 2>/dev/null)
if [ $? -ne 0 ] || [ -z "$config_content" ]; then
    echo "ERROR: Base64 解码失败或配置内容为空"
    exit 1
fi

# 解析前端数据
CONFIG_KEYS="SERVICE_PAUSE DARK_LUX BRIGHT_LUX DARK_PCT BRIGHT_PCT BRIGHTNESS_GAMMA TRANSITION_DURATION"

for key in $CONFIG_KEYS; do
    value=$(printf '%s\n' "$config_content" | grep "^${key}=" | head -n1 | cut -d'=' -f2-)
    if [ -z "$value" ]; then
        echo "ERROR: 缺少必要配置项 $key"
        exit 1
    fi
    eval "${key}=\"${value}\""
done

mkdir -p "$MODDIR/cache"

# ============================================================
# 写入 Cache 文件
# ============================================================
atomic_write "$SERVICE_PAUSE"      "$SERVICE_PAUSE_FILE"
atomic_write "$DARK_LUX"           "$DARK_LUX_FILE"
atomic_write "$BRIGHT_LUX"         "$BRIGHT_LUX_FILE"
atomic_write "$DARK_PCT"           "$DARK_PCT_FILE"
atomic_write "$BRIGHT_PCT"         "$BRIGHT_PCT_FILE"
atomic_write "$BRIGHTNESS_GAMMA"   "$BRIGHTNESS_GAMMA_FILE"
atomic_write "$TRANSITION_DURATION" "$TRANSITION_DURATION_FILE"

# ============================================================
# 读取 CONFIG 模板并替换值（保留注释）
# ============================================================

# 检查模板是否存在
if [ ! -f "$CONFIG" ]; then
    echo "ERROR: 配置模板 $CONFIG 不存在"
    exit 1
fi

# 读取模板内容
config_template=$(cat "$CONFIG")

# 替换函数：只替换 KEY=VALUE 中的 VALUE
replace_value() {
    local key="$1"
    local val="$2"
    local text="$3"
    printf '%s\n' "$text" | sed "s|^\\(${key}=\\).*|\\1${val}|"
}

# 链式替换，保持模板结构
new_config=$(replace_value "SERVICE_PAUSE" "$SERVICE_PAUSE" "$config_template")
new_config=$(replace_value "DARK_LUX" "$DARK_LUX" "$new_config")
new_config=$(replace_value "BRIGHT_LUX" "$BRIGHT_LUX" "$new_config")
new_config=$(replace_value "DARK_PCT" "$DARK_PCT" "$new_config")
new_config=$(replace_value "BRIGHT_PCT" "$BRIGHT_PCT" "$new_config")
new_config=$(replace_value "BRIGHTNESS_GAMMA" "$BRIGHTNESS_GAMMA" "$new_config")
new_config=$(replace_value "TRANSITION_DURATION" "$TRANSITION_DURATION" "$new_config")

# ============================================================
# 原子写入 CONFIG 文件（带注释）
# ============================================================
atomic_write "$new_config" "$CONFIG"

exit 0
