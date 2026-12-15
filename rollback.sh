#!/bin/bash
# 回滚：恢复原始微信包 + 撤掉数据桥接
# 用法: sudo bash rollback.sh
set -euo pipefail

APP="${APP:-/Applications/WeChat.app}"
REAL_USER="${SUDO_USER:-$(id -un)}"
UHOME="$(eval echo "~$REAL_USER")"
# 与 install.sh 一致：备份默认在 ~/wx-backup（不能放 /Applications，同 id 影子包会毒化 TCC）
BACKUP="${BACKUP:-$UHOME/wx-backup/WeChat.orig.app}"
[ -d "$BACKUP" ] || BACKUP=/Applications/WeChat.orig.app   # 兼容旧版位置
BUNDLE=com.tencent.xinWeChat
CONT="$UHOME/Library/Containers/$BUNDLE/Data/Documents"

if pgrep -x WeChat >/dev/null; then
  echo "请先 Cmd+Q 退出微信。"; exit 1
fi
[ -d "$BACKUP" ] || { echo "没有备份 ${BACKUP}，无需回滚。"; exit 1; }

echo "== 恢复原始 app"
rm -rf "$APP"
mv "$BACKUP" "$APP"
chown -R root:wheel "$APP"

echo "== 撤掉数据桥接（容器内数据本身不动）"
AD="$UHOME/Documents/app_data"
if [ -L "$AD" ]; then
  rm "$AD"
  [ -d "$AD.dmgold" ] && mv "$AD.dmgold" "$AD" || true
fi
# 容器内 root 会被 TCC 拦，软链用用户身份删
sudo -u "$REAL_USER" rm -f "$CONT/app_data/xwechat_files" 2>/dev/null || true

sudo -u "$REAL_USER" \
  /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister \
  -f "$APP"
sudo -u "$REAL_USER" tccutil reset All com.tencent.xinWeChat >/dev/null 2>&1 || true

echo "✅ 已回滚到未打补丁状态。提示：如系统设置→完全磁盘访问权限 列表里还留着旧「微信」条目，请删除。"
echo "   原签名 app 读不到补丁版存的 keychain 登录条目，首次启动需重新扫码。"
