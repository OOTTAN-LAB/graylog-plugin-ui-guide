#!/bin/bash
# Graylog 插件快速部署腳本
# 用法: ./deploy.sh <jar_path>

set -e

JAR_PATH="${1:-/root/graylog-plugin-correlation-engine/target/graylog-plugin-correlation-engine-1.0.0.jar}"
GRAYLOG_DIR="${2:-/root/docker/graylog}"

echo "=== Graylog 插件快速部署 ==="
echo "JAR: $JAR_PATH"
echo "Graylog Dir: $GRAYLOG_DIR"

# 1. 驗證 JAR
echo "[*] 驗證 JAR..."
if [ ! -f "$JAR_PATH" ]; then
    echo "[!] JAR 文件不存在: $JAR_PATH"
    exit 1
fi

MODULE_JSON=$(jar tf "$JAR_PATH" | grep "plugin.*module\.json" || true)
if [ -z "$MODULE_JSON" ]; then
    echo "[!] JAR 中缺少 module.json，前端可能無法加載！"
    echo "[*] JAR 內容:"
    jar tf "$JAR_PATH" | grep -E "module|\.js$|\.css$"
    exit 1
fi
echo "[*] module.json 驗證通過: $MODULE_JSON"

# 2. 停止 Graylog
echo "[*] 停止 Graylog..."
cd "$GRAYLOG_DIR"
docker compose stop graylog

# 3. 備份舊插件
echo "[*] 備份舊插件..."
BACKUP_DIR="$GRAYLOG_DIR/plugins/backup-$(date +%s)"
mkdir -p "$BACKUP_DIR"
cp "$GRAYLOG_DIR/plugins/"*.jar "$BACKUP_DIR/" 2>/dev/null || true

# 4. 複製新插件
echo "[*] 複製新插件..."
cp "$JAR_PATH" "$GRAYLOG_DIR/plugins/"

# 5. 啟動 Graylog
echo "[*] 啟動 Graylog..."
docker compose up -d graylog

# 6. 等待啟動
echo "[*] 等待啟動 (20s)..."
sleep 20

# 7. 驗證日誌
echo "[*] 驗證插件加載..."
docker compose logs --tail=15 graylog | grep -i "Loaded plugin" || echo "[!] 未看到插件加載日誌"

echo ""
echo "=== 部署完成 ==="
echo "驗證:"
echo "  1. 瀏覽器打開 Graylog"
echo "  2. 導航欄檢查 'Correlation Engine' 菜單"
echo "  3. Alerts -> Event Definitions -> Create"
echo "  4. Condition Type 下拉檢查 'Correlation Engine'"
