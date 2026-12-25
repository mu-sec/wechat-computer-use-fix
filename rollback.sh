#!/bin/bash
# 恢复应用备份。该备份不包含聊天记录或系统授权。
set -euo pipefail

usage() {
  printf '%s\n' 'bash rollback.sh --check   检查备份，不修改文件或授权' \
                 'sudo bash rollback.sh     恢复应用备份，会替换当前应用'
}
check_only=0
if (( $# > 1 )); then usage >&2; exit 2; fi
if (( $# == 1 )); then
  case "$1" in
    --check) check_only=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
fi

APP="${APP:-/Applications/WeChat.app}"
REAL_USER="${SUDO_USER:-$(id -un)}"
if (( check_only )); then
  if [[ -n "${SUDO_USER:-}" ]]; then
    echo "请用当前用户运行 bash rollback.sh --check，无需 sudo。" >&2
    exit 2
  fi
  UHOME="${HOME:-}"
else
  UHOME="$(sudo -H -u "$REAL_USER" /usr/bin/printenv HOME)"
fi
[[ "$UHOME" == /* && "$UHOME" != / ]] || { echo "无法确定用户主目录。" >&2; exit 1; }
if [[ -z "${BACKUP:-}" ]]; then
  BACKUP="$UHOME/wx-backup/WeChat.orig.app"
  legacy=/Applications/WeChat.orig.app
  if [[ -e "$legacy" || -L "$legacy" ]]; then
    if [[ -e "$BACKUP" || -L "$BACKUP" ]]; then
      echo "两处应用备份冲突，未自动选择或替换任何文件。" >&2
      exit 1
    fi
    BACKUP="$legacy"
  fi
fi
BUNDLE=com.tencent.xinWeChat
CONT="$UHOME/Library/Containers/$BUNDLE/Data/Documents"
BIN=Contents/MacOS/WeChat

if (( ! check_only )) && pgrep -x WeChat >/dev/null; then
  echo "请先 Cmd+Q 退出微信。"; exit 1
fi

# 仅检查应用的基本结构，不把它当作来源或完整性证明。
if [[ "$BACKUP" != /* || -L "$BACKUP" || ! -f "$BACKUP/$BIN" || ! -x "$BACKUP/$BIN" ||
      -L "$BACKUP/$BIN" || -e "$BACKUP/Contents/Frameworks/wxpatch.dylib" ]]; then
  echo "备份不存在、结构异常或仍含补丁，已停止恢复。" >&2
  exit 1
fi
if [[ "$APP" != /* || -L "$APP" || "$APP" -ef "$BACKUP" ||
      ( -e "$APP" && ! -f "$APP/$BIN" ) ]]; then
  echo "应用位置异常或与备份相同，未替换任何文件。" >&2
  exit 1
fi
if [[ -d "$APP" ]]; then
  app_path="$(cd "$APP" && pwd -P)"
  backup_path="$(cd "$BACKUP" && pwd -P)"
  if [[ "$app_path/" == "$backup_path/"* || "$backup_path/" == "$app_path/"* ]]; then
    echo "应用与备份不能相互嵌套。" >&2; exit 1
  fi
fi
if (( check_only )); then
  printf '备份路径和基本结构检查通过。未验证签名或版本。\n%s\n' "$BACKUP"
  exit 0
fi

# 暂存当前应用，恢复失败时优先放回，绝不先删后换。
echo "== 恢复应用备份"
hold=""
restore_previous() {
  if [[ -n "$hold" && -d "$hold/previous" ]]; then
    if [[ ! -e "$APP" && ! -L "$APP" ]] && mv "$hold/previous" "$APP"; then
      echo "恢复未完成，已放回原有应用。" >&2
    else
      echo "恢复未完成，原有应用保留在 $hold/previous。" >&2
    fi
  fi
  if [[ -n "$hold" ]]; then rmdir "$hold" 2>/dev/null || true; fi
}
if [[ -d "$APP" ]]; then
  hold="$(mktemp -d "$(dirname "$APP")/.wxrestore.XXXXXX")"
  trap restore_previous EXIT
  mv "$APP" "$hold/previous"
fi
mv "$BACKUP" "$APP"
[[ -f "$APP/$BIN" && -x "$APP/$BIN" ]] || { echo "未找到恢复后的应用程序。" >&2; exit 1; }
chown -R root:wheel "$APP"
if [[ -n "$hold" ]]; then
  trap - EXIT
  rm -rf "$hold/previous"
  rmdir "$hold"
fi

# 只撤销指向预期位置的链接，不删除同名普通文件或其他链接。
echo "== 检查数据目录"
AD="$UHOME/Documents/app_data"
FILES="$CONT/app_data/xwechat_files"
if [[ -L "$AD" && "$(readlink "$AD")" == "$CONT/app_data" ]]; then
  sudo -u "$REAL_USER" rm "$AD"
  if [[ -d "$AD.dmgold" && ! -L "$AD.dmgold" ]]; then
    sudo -u "$REAL_USER" mv "$AD.dmgold" "$AD"
  fi
fi
if [[ ! -L "$CONT" && ! -L "$CONT/app_data" && -L "$FILES" ]] &&
   [[ "$(sudo -u "$REAL_USER" readlink "$FILES")" == ../xwechat_files ]]; then
  sudo -u "$REAL_USER" rm "$FILES"
fi

sudo -u "$REAL_USER" \
  /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister \
  -f "$APP"
sudo -u "$REAL_USER" tccutil reset All "$BUNDLE" >/dev/null 2>&1 ||
  echo "未能重置系统隐私授权，请检查已有授权。" >&2
sudo -u "$REAL_USER" rm -f "$UHOME/.wxpatch/wxpatch.dylib" 2>/dev/null || true

echo "已放回应用备份。聊天数据、系统授权和登录状态不在恢复范围内，可能需要重新登录。"
