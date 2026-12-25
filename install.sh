#!/bin/bash
# WeChat macOS「被动模式截屏隐身」补丁 · 安装
# 用法: sudo bash install.sh
# 前置: Xcode Command Line Tools；执行所用终端需要
#   系统设置→隐私与安全性→完全磁盘访问权限（操作 ~/Documents 与微信容器）
#   （App 管理权限可不给：本脚本用 mv 换包，不往原包里写文件）
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP="${APP:-/Applications/WeChat.app}"
REAL_USER="${SUDO_USER:-$(id -un)}"
UHOME="$(eval echo "~$REAL_USER")"
# 备份千万不要放在 /Applications：与正式包同 bundle id，会被 TCC/LaunchServices
# 解析成"影子包"，导致授权绑定旧签名、启动即静默退出。
BACKUP="${BACKUP:-$UHOME/wx-backup/WeChat.orig.app}"
BUNDLE=com.tencent.xinWeChat
STAGE="$(mktemp -d /tmp/wxpatch.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT

CONT="$UHOME/Library/Containers/$BUNDLE/Data/Documents"

if pgrep -x WeChat >/dev/null; then
  echo "微信正在运行，请先 Cmd+Q 完全退出再执行本脚本。"; exit 1
fi
[ -d "$APP" ] || { echo "找不到 $APP"; exit 1; }

echo "== 1/6 复制 app 到暂存区 ($STAGE)"
cp -a "$APP" "$STAGE/WeChat.app"
BIN="$STAGE/WeChat.app/Contents/MacOS/WeChat"

echo "== 2/6 注入 LC_LOAD_DYLIB + 编译放置 wxpatch.dylib（dylib 住在 ~/.wxpatch，包内只留软链）"
python3 "$DIR/tools/patch_macho.py" "$BIN" '@executable_path/../Frameworks/wxpatch.dylib' --apply
clang -dynamiclib -framework Cocoa -arch arm64 -mmacosx-version-min=14.0 \
      -o "$STAGE/wxpatch.dylib" "$DIR/src/wxpatch.m"
codesign -s - --force "$STAGE/wxpatch.dylib"
mkdir -p "$UHOME/.wxpatch"
/bin/cp "$STAGE/wxpatch.dylib" "$UHOME/.wxpatch/wxpatch.dylib"
chown -R "$REAL_USER":staff "$UHOME/.wxpatch"
chmod 755 "$UHOME/.wxpatch/wxpatch.dylib"
ln -sfn "$UHOME/.wxpatch/wxpatch.dylib" "$STAGE/WeChat.app/Contents/Frameworks/wxpatch.dylib"

echo "== 3/6 生成去沙盒 entitlements"
python3 "$DIR/tools/make_entitlements.py" "$APP" "$STAGE/ent.plist"

echo "== 4/6 重签（嵌套 helper 去沙盒，外层关 library validation）"
python3 "$DIR/tools/stripsb.py" "$STAGE/WeChat.app" "$STAGE/ent.plist"

echo "== 5/6 备份原包并换件"
mkdir -p "$(dirname "$BACKUP")"
# 新旧备份可能是不同版本，不自动删除其中任何一份。
if [ -d /Applications/WeChat.orig.app ]; then
  if [ -e "$BACKUP" ] || [ -L "$BACKUP" ]; then
    echo "备份位置冲突。已停止替换，保留当前应用及两处备份。" >&2
    exit 1
  else
    echo "   迁移旧位置备份到 ${BACKUP}"
    mv /Applications/WeChat.orig.app "$BACKUP"
  fi
fi
if [ ! -d "$BACKUP" ]; then
  mv "$APP" "$BACKUP"
  chown -R "$REAL_USER":staff "$(dirname "$BACKUP")"
else
  echo "   （已有备份 ${BACKUP}，保留不动）"
  rm -rf "$APP"
fi
mv "$STAGE/WeChat.app" "$APP"
chown -R root:wheel "$APP"
xattr -dr com.apple.provenance "$APP" 2>/dev/null || true

echo "== 6/6 数据桥接（去沙盒版微信在 ~/Documents/app_data 找数据）"
# 从未登录过 MAS 版时容器可能不存在，先兜底（容器内操作 root 会被 TCC 拦，用用户身份）
sudo -u "$REAL_USER" mkdir -p "$CONT/app_data" 2>/dev/null || true
AD="$UHOME/Documents/app_data"
if [ -L "$AD" ]; then
  echo "   已是符号链接，跳过"
else
  [ -d "$AD" ] && mv "$AD" "$AD.dmgold" || true   # 官网 DMG 版残留目录（若有）挪开
  ln -s "$CONT/app_data" "$AD"
fi
if [ -d "$CONT/xwechat_files" ] && [ ! -L "$CONT/app_data/xwechat_files" ]; then
  # 容器目录 root 会被 TCC 拦住（EPERM），必须切回用户本人来做
  sudo -u "$REAL_USER" ln -sfn ../xwechat_files "$CONT/app_data/xwechat_files" \
    || echo "   ⚠️ 请手动补容器软链: ln -sfn ../xwechat_files '$CONT/app_data/xwechat_files'"
fi
chown -R "$REAL_USER":staff "$CONT" 2>/dev/null || true   # sudo 建目录的所有权还给用户

sudo -u "$REAL_USER" \
  /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister \
  -f "$APP"

# 重签后旧的 TCC 授权记录全部失效（且可能解析到已挪走的旧包），清掉避免"启动即静默退出"
sudo -u "$REAL_USER" tccutil reset All com.tencent.xinWeChat >/dev/null 2>&1 || true

echo
echo "以下三项仅为提示。应用启动、账号状态及权限尚未验证。"
echo "完全磁盘访问和屏幕录制涉及敏感数据，请先阅读 README.md 中的免责声明和 LICENSE，按需决定授权。"
echo "   1) 系统设置 → 隐私与安全性 → 完全磁盘访问权限："
echo "      删除列表里的旧「微信」条目（如有），点＋重新添加 /Applications/WeChat.app 并打开开关。"
echo "      （不做这步：微信会启动后 1 秒内静默退出——重签后旧授权对不上新签名。）"
echo "   2) 系统设置 → 隐私与安全性 → 屏幕录制与系统录音："
echo "      同样删除旧「微信」条目并重新添加（微信的截图功能与自身的截屏探测都要用）；"
echo "      屏幕录制授权必须重新打开微信才生效。"
echo "   3) 打开微信、扫码登录；首次「正在进入」会明显变慢（重建登录态+全量同步），属正常副作用，别中途强退。"
echo
echo "   回滚: sudo bash $DIR/rollback.sh"
sudo -u "$REAL_USER" open "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles" || true
