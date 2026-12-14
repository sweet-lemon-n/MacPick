#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
APP="dist/MacPick.app"
DEST="/Applications/MacPick.app"
if [[ ! -d "$APP" ]]; then
  echo "请先运行 ./scripts/build.sh" >&2
  exit 1
fi
rm -rf "$DEST"
cp -R "$APP" "$DEST"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
pluginkit -a "$DEST/Contents/PlugIns/MacPickPreview.appex" >/dev/null 2>&1 || true
pluginkit -e use -i app.macpick.local.preview >/dev/null 2>&1 || true
qlmanage -r >/dev/null 2>&1 || true

# Finder caches the list of Quick Look extensions. Without this, Finder can keep
# asking an extension that no longer exists and report "找不到此内容的有效扩展"
# for files in WeChat / WeCom containers.
killall Finder >/dev/null 2>&1 || true

echo "已安装到 $DEST"
echo "已重新注册快速查看扩展并重启访达。"
echo "首次打开请右键 > 打开，或运行: open \"$DEST\""
