# wechat-computer-use-fix

[@mu-sec](https://github.com/mu-sec) · macOS · Apple Silicon · [English](#english) · [个人自用许可](LICENSE)

微信窗口截图补丁，适用于 Apple Silicon Mac 上的 App Store 版微信。

使用 Codex Computer Use 或 skydive 时，微信有时会在任务中途退出登录。即使账号仍在线，前台的聊天窗口也可能从截图中消失。

在此前出现问题的环境中，**安装补丁后，微信窗口恢复可见，后续任务也未再出现自动登出。**

## 问题分析

### 自动退出登录

一次任务中，skydive 接管桌面后不久，微信弹出账号安全提示，要求重新扫码登录。结合这次提示出现的时机和内容，**自动登出可能与微信的反自动化机制有关。**

### 截图里缺少微信窗口

微信聊天窗口在前台正常显示，工具收到的截图却只显示窗口后面的桌面。截图里没有输入框和发送按钮，自动化任务因此停在了界面识别阶段。

排查时，微信主窗口的 `NSWindow.sharingType` 为 `None`。[Apple 文档](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum/none)提到，这个遗留值在部分共享场景下可能导致窗口内容不可用。

## 补丁做了什么

补丁调整微信窗口的共享状态，处理客户端重新签名后的数据目录变化，并提供应用备份和回滚功能。补丁不管理账号会话。

## 用法

以下命令都在项目根目录执行。脚本会替换应用、修改系统授权和用户目录，先读[免责声明](#免责声明)和 [LICENSE](LICENSE)。

### 环境要求

- Apple Silicon，macOS 14 及以上
- App Store 版微信
- Xcode Command Line Tools（提供 `clang` 和 `codesign`）
- 运行安装脚本的终端已获得完全磁盘访问权限（系统设置 → 隐私与安全性 → 完全磁盘访问权限）

### 安装

按 ⌘Q 完全退出微信，然后执行：

```bash
sudo bash install.sh
```

脚本会把原版微信备份到 `~/wx-backup/WeChat.orig.app`（如果旧版备份在 `/Applications/WeChat.orig.app`，会迁移过去；两处都有备份时直接停止），然后替换应用、建立数据目录软链接，并重置微信的隐私授权。

安装完成后还需要手动做三件事：

1. 完全磁盘访问权限：在系统设置里删掉旧的「微信」条目（如果有），重新添加 `/Applications/WeChat.app` 并打开开关。跳过这步，微信可能启动后 1 秒内静默退出。
2. 屏幕录制与系统录音：同样删掉旧「微信」条目再重新添加，然后完全退出并重启微信。这项授权只在启动时读取。
3. 打开微信，重新扫码登录。首次「正在进入」会明显变慢（重建登录态并全量同步，通常要几分钟），等它完成，不要中途强退。

脚本结束时会自动打开完全磁盘访问权限设置页。

### 验证

```bash
screencapture -x /tmp/wechat.png
open /tmp/wechat.png
```

截图里能看到微信聊天窗口和内容，就说明补丁生效了。

### App Store 更新后

微信被更新后会覆盖补丁。退出微信，重新执行 `sudo bash install.sh` 即可。已有的备份会保留不动，注意它可能是更新前旧版本微信的备份。

### 检查备份

```bash
bash rollback.sh --check
```

不需要 sudo，不会修改文件或授权。检查通过后会输出备份路径：默认是 `~/wx-backup/WeChat.orig.app`，旧版位置是 `/Applications/WeChat.orig.app`；两处都有备份时脚本会停止。这个检查只覆盖路径和基本结构，不验证签名或版本。

### 回滚

先确认备份的来源和版本，并另外备份聊天记录。按 ⌘Q 退出微信，然后执行：

```bash
sudo bash rollback.sh
```

脚本会把备份换回 `/Applications/WeChat.app`，撤销补丁创建的软链接，并尝试重置微信的隐私授权。恢复后打开微信，核对版本和聊天记录，首次启动可能需要重新扫码。应用备份不含聊天记录或系统授权，回滚不保证完整恢复到安装前的状态。

`bash rollback.sh --help` 可以查看脚本用法。

## 反馈

提交 Issue 时请附上 macOS 版本、微信版本、所用工具和问题描述。

## 免责声明

> [!WARNING]
> **仅限本人设备、本人账号和非商业个人用途。** 本项目独立维护，未经腾讯、Apple、OpenAI 或 skydive 提供方授权或背书。源码按[个人自用许可](LICENSE)提供，禁止商用和再分发。使用或传播可能违反[微信协议第 8.2 条](https://oper.my-qcloud.com/cgi-bin/readtemplate?lang=zh_CN&s=default&t=weixin_agreement)或适用的 [App Store 许可](https://www.apple.com.cn/legal/internet-services/itunes/cn/terms.html)，可能导致账号受限、封禁或第三方索赔。
>
> 补丁会替换应用、改变签名、移除应用沙盒并放宽部分库校验，可能削弱安全防护。安装和回滚都可能重置隐私授权或影响数据目录。曾出现启动崩溃和视频黑屏。**应用备份不含聊天记录，回滚也不保证完整恢复。**
>
> 截图、录屏和第三方 AI 工具可能接触聊天内容，诊断日志可能包含窗口标题和文件路径。

---

## English

A window capture compatibility patch for the Mac App Store version of WeChat on Apple Silicon.

When using Codex Computer Use or skydive, WeChat sometimes signed out mid-task. Even while the account stayed signed in, the foreground chat window could disappear from screenshots.

**In the affected environment, the chat window reappeared in screenshots after the patch was applied. Unexpected sign-outs did not recur in subsequent tasks.**

### What interrupted the tasks

#### Unexpected sign-outs

Shortly after skydive took control of the desktop during one task, WeChat displayed an account security prompt and requested a new QR code sign-in. **The timing and content of the prompt suggest that WeChat’s anti-automation measures may have triggered the sign-out.**

#### Missing chat window

The chat window was in the foreground, but the screenshot showed the desktop behind it. Without the message field or Send button in the image, the tool could not identify where to click.

The main window's `NSWindow.sharingType` was `None` at the time. [Apple's documentation](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum/none) notes that this legacy value can make window content unavailable in some sharing situations.

### What the patch changes

The patch adjusts window sharing, handles changes to data directory locations after re-signing, and provides app backup and rollback. It does not manage account sessions.

### Usage

Run these commands from the project root. The scripts replace the app, change system permissions and touch directories in your home folder, so read the [disclaimer](#disclaimer) and [LICENSE](LICENSE) first.

#### Requirements

- Apple Silicon, macOS 14 or later
- The Mac App Store version of WeChat
- Xcode Command Line Tools (`clang` and `codesign`)
- Full Disk Access for the terminal running the installer (System Settings → Privacy & Security → Full Disk Access)

#### Install

Quit WeChat with ⌘Q, then run:

```bash
sudo bash install.sh
```

The script backs up the original app to `~/wx-backup/WeChat.orig.app` (if an older backup exists at `/Applications/WeChat.orig.app`, it moves it there; if both locations contain a backup, it stops), then replaces the app, creates the data directory symlinks and resets WeChat's privacy permissions.

Three manual steps remain after installation:

1. Full Disk Access: remove the old WeChat entry in System Settings if present, add `/Applications/WeChat.app` again and turn it on. Without this, WeChat may quit silently within a second of launch.
2. Screen & System Audio Recording: remove the old WeChat entry and add it again, then fully quit and relaunch WeChat. This permission is only read at launch.
3. Open WeChat and scan the QR code again. The first “正在进入” screen takes noticeably longer (rebuilding the session and a full sync, usually a few minutes). Let it finish; do not force quit.

The installer opens the Full Disk Access settings pane automatically when it finishes.

#### Verify

```bash
screencapture -x /tmp/wechat.png
open /tmp/wechat.png
```

If the screenshot shows the WeChat chat window and its content, the patch is working.

#### After an App Store update

Updating WeChat overwrites the patch. Quit WeChat and run `sudo bash install.sh` again. Any existing backup is left untouched; keep in mind it may be a backup of the older WeChat version from before the update.

#### Check the backup

```bash
bash rollback.sh --check
```

No sudo needed; this does not modify files or permissions. On success it prints the backup path: the default is `~/wx-backup/WeChat.orig.app`, and the older location is `/Applications/WeChat.orig.app`. The script stops if both locations contain backups. This check covers paths and basic structure only, without verifying the signature or version.

#### Restore the app

Confirm the backup's origin and version, then back up chat history separately. Quit WeChat with ⌘Q and run:

```bash
sudo bash rollback.sh
```

The script moves the backup back to `/Applications/WeChat.app`, removes the symlinks created by the patch and attempts to reset WeChat's privacy permissions. Reopen WeChat and check the version and chat history. The first launch may require a new QR code sign-in. The app backup excludes chat history and system permissions, and rollback is not guaranteed to restore the previous state completely.

Run `bash rollback.sh --help` to see the script usage.

### Feedback

Include the macOS and WeChat versions, the tool used and a description of the problem in the Issue.

### Disclaimer

> [!WARNING]
> **Personal, non-commercial use on your own devices and accounts only.** This independent project is not authorized or endorsed by Tencent, Apple, OpenAI or the providers of skydive. The [personal use license](LICENSE) prohibits commercial use and redistribution. Use or distribution may violate [section 8.2 of WeChat's terms](https://oper.my-qcloud.com/cgi-bin/readtemplate?lang=zh_CN&s=default&t=weixin_agreement) or the applicable [App Store license](https://www.apple.com.cn/legal/internet-services/itunes/cn/terms.html) and may lead to account restrictions, suspension or third-party claims.
>
> The modification replaces the app, changes signatures, removes the app sandbox and relaxes some library validation checks. This can weaken safeguards. Installation and rollback may reset privacy permissions or affect data directories. Earlier builds experienced launch crashes and black screens during video playback. **The app backup excludes chat history. Rollback may leave changes behind.**
>
> Screenshots, recordings and third-party AI tools may expose conversations. Diagnostics may contain window titles and file paths.
