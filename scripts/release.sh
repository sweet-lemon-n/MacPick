#!/bin/bash
# 一键发版：改版本号 → 构建 → 签名更新包 → 打 tag → 发 GitHub Release。
#
# 用法：
#   ./scripts/release.sh 1.0.2 "本次更新说明"
#
# 私钥默认在 ~/.config/macpick/update-ed25519.key，可用 MACPICK_UPDATE_KEY 覆盖。
# 公钥写在 Sources/MacPick/UpdateChecker.swift 的 publicKeyBase64。
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
NOTES="${2:-}"
if [[ -z "$VERSION" ]]; then
  echo "用法: ./scripts/release.sh <版本号> \"<更新说明>\"" >&2
  exit 1
fi
if ! [[ "$VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
  echo "版本号格式应为 1.2.3：$VERSION" >&2
  exit 1
fi

APP_PLIST=Packaging/AppInfo.plist
PREVIEW_PLIST=Packaging/PreviewInfo.plist
CURRENT=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PLIST")

python3 - "$CURRENT" "$VERSION" <<'PY'
import sys
cur = [int(x) for x in sys.argv[1].split(".")]
new = [int(x) for x in sys.argv[2].split(".")]
n = max(len(cur), len(new))
cur += [0] * (n - len(cur))
new += [0] * (n - len(new))
if new <= cur:
    sys.exit("新版本号 %s 必须大于当前版本 %s" % (".".join(map(str, new)), ".".join(map(str, cur))))
PY

if [[ -z "$NOTES" ]]; then
  NOTES="MacPick $VERSION"
fi

KEY="${MACPICK_UPDATE_KEY:-$HOME/.config/macpick/update-ed25519.key}"
if [[ ! -f "$KEY" ]]; then
  echo "找不到更新签名私钥：$KEY" >&2
  echo "先运行：swift scripts/update-signing.swift generate" >&2
  echo "把 private_base64 存到该文件（chmod 600），把 public_base64 填进 UpdateChecker.swift。" >&2
  exit 1
fi

REPO=$(gh repo view --json nameWithOwner -q .nameWithOwner)
PUBLIC=$(sed -n 's/.*publicKeyBase64 = "\(.*\)".*/\1/p' Sources/MacPick/UpdateChecker.swift | head -1)
if [[ -z "$PUBLIC" ]]; then
  echo "读不到 UpdateChecker.swift 里的 publicKeyBase64" >&2
  exit 1
fi

echo "▸ 版本 $CURRENT → $VERSION"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP_PLIST"
BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_PLIST")
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $((BUILD + 1))" "$APP_PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PREVIEW_PLIST"
PREVIEW_BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PREVIEW_PLIST")
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $((PREVIEW_BUILD + 1))" "$PREVIEW_PLIST"
/usr/libexec/PlistBuddy -c "Set :NSHumanReadableCopyright MacPick ${VERSION} · 轻量归档工具 · 使用 7-Zip 引擎 (LGPL)" "$APP_PLIST"
sed -i '' "s/$CURRENT/$VERSION/g" README.md

echo "▸ 构建 ${VERSION}…"
./scripts/build.sh

ZIP="dist/MacPick-$VERSION.zip"
[[ -f "$ZIP" ]] || { echo "没有生成 $ZIP" >&2; exit 1; }

echo "▸ 计算校验值并签名…"
SHA=$(shasum -a 256 "$ZIP" | awk '{print $1}')
SIG=$(swift scripts/update-signing.swift sign "$SHA" "$KEY")
VERIFY=$(swift scripts/update-signing.swift verify "$PUBLIC" "$SHA" "$SIG")
if [[ "$VERIFY" != "valid" ]]; then
  echo "签名验证失败：私钥和 App 内置公钥不匹配" >&2
  exit 1
fi

DOWNLOAD_URL="https://github.com/$REPO/releases/download/v$VERSION/MacPick-$VERSION.zip"
python3 - "$VERSION" "$NOTES" "$DOWNLOAD_URL" "$SHA" "$SIG" > dist/latest.json <<'PY'
import json, sys
version, notes, url, sha, sig = sys.argv[1:6]
manifest = {
    "version": version,
    "notes": notes,
    "downloadURL": url,
    "sha256": sha,
    "signature": sig,
}
sys.stdout.write(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
PY

echo "▸ 提交并打 tag v$VERSION"
git add -A
if ! git diff --cached --quiet; then
  git commit -m "Release v$VERSION"
fi
if ! git rev-parse "v$VERSION" >/dev/null 2>&1; then
  git tag "v$VERSION"
fi
git push origin HEAD
git push origin "v$VERSION"

echo "▸ 发布 GitHub Release…"
gh release create "v$VERSION" \
  "$ZIP" \
  dist/latest.json \
  --title "MacPick $VERSION" \
  --notes "$NOTES" \
  --latest

echo
echo "已发布：https://github.com/$REPO/releases/tag/v$VERSION"
echo "更新清单：https://github.com/$REPO/releases/latest/download/latest.json"
