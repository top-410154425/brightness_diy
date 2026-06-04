#!/system/bin/sh
# 等 settings 可用
while true; do
    settings get system screen_brightness_mode >/dev/null 2>&1 && break
    sleep 1
done
sleep 2

MODDIR="${0%/*}"
tuner="$MODDIR/tuner.sh"
module_prop="$MODDIR/module.prop"

# module_prop文件防删
if [ ! -f "$module_prop" ] || [ ! -s "$module_prop" ]; then
    cat > "$module_prop" <<'EOF'
id=brightness_diy
name=亮度DIY
version=20260604
versionCode=2026060400
author=top大佬(酷安)
description=自定义自动亮度，打开自动亮度后生效。配置文件config.conf，支持webui。
updateJson=https://网址/brightness_diy/update.json
EOF
    chmod 644 "$module_prop"
fi

# 投币支持作者
if [ -f "$MODDIR/pay.jpg" ] && [ ! -f "$MODDIR/.投币捐赠.jpg" ]; then
    mv "$MODDIR/pay.jpg" "$MODDIR/.投币捐赠.jpg"
fi

if [ ! -f "$MODDIR/.投币捐赠.sh" ] || [ ! -s "$MODDIR/.投币捐赠.sh" ]; then
    cat > "$MODDIR/.投币捐赠.sh" <<'EOF'
#!/system/bin/sh
am start -n com.tencent.mm/.plugin.webview.ui.tools.WebViewUI \
  -d "https://payapp.weixin.qq.com/qrpay/order/home2?key=idc_CHNDVI_dHFNbTNZIWMto44dgjR3CA--" \
  >/dev/null 2>&1
EOF
    chmod 0755 "$MODDIR/.投币捐赠.sh"
fi

# 给所有sh文件755权限
find "$MODDIR" -type f -name "*.sh" -exec chmod 755 {} \;

#核心程序启动
"$tuner" &

exit 0
