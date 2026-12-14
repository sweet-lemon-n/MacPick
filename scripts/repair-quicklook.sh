#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${1:-/Applications/MacPick.app}"
APPEX="$APP/Contents/PlugIns/MacPickPreview.appex"

if [[ ! -d "$APPEX" ]]; then
  echo "找不到 $APPEX" >&2
  echo "请先运行 ./scripts/install.sh，或把 MacPick 放进 /Applications。" >&2
  exit 1
fi

LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

echo "▸ 注册应用…"
"$LSREGISTER" -f "$APP" || true

echo "▸ 注册并启用预览扩展…"
pluginkit -a "$APPEX" >/dev/null 2>&1 || true
pluginkit -e use -i app.macpick.local.preview
pluginkit -m -A -i app.macpick.local.preview

echo "▸ 刷新快速查看…"
qlmanage -r >/dev/null 2>&1 || true

echo "▸ 重启访达（让 Finder 重新读取扩展列表）…"
killall Finder >/dev/null 2>&1 || true

echo "完成。回到访达选中压缩包按空格试试；仍失败请到“系统设置 › 通用 › 登录项与扩展 › 快速查看”确认 MacPick 已启用。"
