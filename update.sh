#!/bin/bash
# 仅升级补丁本体（不碰微信包 → 不需要重签名/重新授权/重新扫码）。
# 用法: bash update.sh   —— 之后重启微信生效。
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
REAL_USER="${SUDO_USER:-$(id -un)}"
UHOME="$(eval echo "~$REAL_USER")"
mkdir -p "$UHOME/.wxpatch"
clang -dynamiclib -framework Cocoa -arch arm64 -mmacosx-version-min=14.0 \
      -o "$UHOME/.wxpatch/wxpatch.dylib.new" "$DIR/src/wxpatch.m"
codesign -s - --force "$UHOME/.wxpatch/wxpatch.dylib.new"
mv -f "$UHOME/.wxpatch/wxpatch.dylib.new" "$UHOME/.wxpatch/wxpatch.dylib"
echo "✅ dylib 已更新。重启微信生效："
echo "   osascript -e 'tell id \"com.tencent.xinWeChat\" to quit' && open /Applications/WeChat.app"
