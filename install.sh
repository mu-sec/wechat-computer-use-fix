#!/bin/bash
# WeChat macOS「被动模式截屏隐身」补丁 · 安装
# 用法: sudo bash install.sh
# 前置: Xcode Command Line Tools；执行所用终端需要
#   系统设置→隐私与安全性→完全磁盘访问权限（操作 ~/Documents 与微信容器）
#   （App 管理权限可不给：本脚本用 mv 换包，不往原包里写文件）
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP="${APP:-/Applications/WeChat.app}"
BACKUP="${BACKUP:-/Applications/WeChat.orig.app}"
BUNDLE=com.tencent.xinWeChat
STAGE="$(mktemp -d /tmp/wxpatch.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT

REAL_USER="${SUDO_USER:-$(id -un)}"
UHOME="$(eval echo "~$REAL_USER")"
CONT="$UHOME/Library/Containers/$BUNDLE/Data/Documents"

if pgrep -x WeChat >/dev/null; then
  echo "微信正在运行，请先 Cmd+Q 完全退出再执行本脚本。"; exit 1
fi
[ -d "$APP" ] || { echo "找不到 $APP"; exit 1; }

echo "== 1/6 复制 app 到暂存区 ($STAGE)"
cp -a "$APP" "$STAGE/WeChat.app"
BIN="$STAGE/WeChat.app/Contents/MacOS/WeChat"

echo "== 2/6 注入 LC_LOAD_DYLIB + 编译放置 wxpatch.dylib"
python3 "$DIR/tools/patch_macho.py" "$BIN" '@executable_path/../Frameworks/wxpatch.dylib' --apply
clang -dynamiclib -framework Cocoa -arch arm64 -mmacosx-version-min=14.0 \
      -o "$STAGE/wxpatch.dylib" "$DIR/src/wxpatch.m"
codesign -s - --force "$STAGE/wxpatch.dylib"
/bin/cp "$STAGE/wxpatch.dylib" "$STAGE/WeChat.app/Contents/Frameworks/wxpatch.dylib"
chmod 755 "$STAGE/WeChat.app/Contents/Frameworks/wxpatch.dylib"

echo "== 3/6 生成去沙盒 entitlements"
python3 "$DIR/tools/make_entitlements.py" "$APP" "$STAGE/ent.plist"

echo "== 4/6 重签（嵌套 helper 去沙盒，外层关 library validation）"
python3 "$DIR/tools/stripsb.py" "$STAGE/WeChat.app" "$STAGE/ent.plist"

echo "== 5/6 备份原包并换件"
if [ ! -d "$BACKUP" ]; then
  mv "$APP" "$BACKUP"
else
  echo "   （已有备份 $BACKUP，保留不动）"
  rm -rf "$APP"
fi
mv "$STAGE/WeChat.app" "$APP"
chown -R root:wheel "$APP"
xattr -dr com.apple.provenance "$APP" 2>/dev/null || true

echo "== 6/6 数据桥接（去沙盒版微信在 ~/Documents/app_data 找数据）"
mkdir -p "$CONT/app_data"   # 从未登录过 MAS 版时容器可能不存在，先兜底
AD="$UHOME/Documents/app_data"
if [ -L "$AD" ]; then
  echo "   已是符号链接，跳过"
else
  [ -d "$AD" ] && mv "$AD" "$AD.dmgold"   # 官网 DMG 版残留目录（若有）挪开
  ln -s "$CONT/app_data" "$AD"
fi
[ -d "$CONT/xwechat_files" ] && ln -sfn ../xwechat_files "$CONT/app_data/xwechat_files"
chown -R "$REAL_USER":staff "$CONT" 2>/dev/null || true   # sudo 建目录的所有权还给用户

sudo -u "$REAL_USER" \
  /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister \
  -f "$APP"

echo
echo "✅ 完成。启动微信会要求重新扫码登录；首次登录因需重建登录态/全量同步会明显变慢（属正常副作用）。"
echo "   验证: swift $DIR/tools/sharing_check.swift  → 主窗口应为 sharingState=1"
echo "   回滚: sudo bash $DIR/rollback.sh"
