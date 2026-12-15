#!/bin/bash
# 回滚：恢复原始微信包 + 撤掉数据桥接
# 用法: sudo bash rollback.sh
set -euo pipefail

APP="${APP:-/Applications/WeChat.app}"
BACKUP="${BACKUP:-/Applications/WeChat.orig.app}"
BUNDLE=com.tencent.xinWeChat
REAL_USER="${SUDO_USER:-$(id -un)}"
UHOME="$(eval echo "~$REAL_USER")"
CONT="$UHOME/Library/Containers/$BUNDLE/Data/Documents"

if pgrep -x WeChat >/dev/null; then
  echo "请先 Cmd+Q 退出微信。"; exit 1
fi
[ -d "$BACKUP" ] || { echo "没有备份 $BACKUP，无需回滚。"; exit 1; }

echo "== 恢复原始 app"
rm -rf "$APP"
mv "$BACKUP" "$APP"
chown -R root:wheel "$APP"

echo "== 撤掉数据桥接（容器内数据本身不动）"
AD="$UHOME/Documents/app_data"
if [ -L "$AD" ]; then
  rm "$AD"
  [ -d "$AD.dmgold" ] && mv "$AD.dmgold" "$AD"
fi
[ -L "$CONT/app_data/xwechat_files" ] && rm "$CONT/app_data/xwechat_files"

sudo -u "$REAL_USER" \
  /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister \
  -f "$APP"

echo "✅ 已回滚到未打补丁状态（登录态需重新扫码一次，因为原签名 app 用原 keychain 条目）。"
