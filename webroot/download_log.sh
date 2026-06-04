#!/system/bin/sh
# download_log.sh - 下载日志文件到存储目录

MODDIR="${0%/*}/.."  # webroot 的父目录是模块根目录
LOG_FILE="$MODDIR/logs/brightness_diy.log"
DOWNLOAD_DIR="/storage/emulated/0/Download"

# 确保下载目录存在
mkdir -p "$DOWNLOAD_DIR"

# 检查日志文件是否存在
if [ -f "$LOG_FILE" ]; then
    # 生成带时间戳的文件名
    TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
    DEST_FILE="$DOWNLOAD_DIR/brightness_diy_$TIMESTAMP.log"
    
    # 复制文件到下载目录
    cp "$LOG_FILE" "$DEST_FILE"
    
    # 设置文件权限，确保用户可以访问
    chmod 644 "$DEST_FILE"
    
    echo "日志已下载到：$DEST_FILE"
else
    echo "日志文件不存在：$LOG_FILE"
fi
