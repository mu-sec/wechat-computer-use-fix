# wechat-computer-use-fix

[English](README.md) | 简体中文

[@mu-sec](https://github.com/mu-sec) · macOS · Apple Silicon · [个人自用许可](LICENSE)

**解决 Codex Computer Use 和 skydive 无法正常使用微信的问题。** 微信会把聊天窗口从截图里隐藏，并可能在任务中途退出登录，导致截屏式自动化工具看不到界面、无法继续操作。这个补丁从源头掐断检测：在中断处拦掉触发登出的探测信号，同时让窗口保持可截屏。以后升级补丁只需跑一次 `update.sh`——不用重签名、不用重新授权、不用重新扫码。

适用于 Apple Silicon Mac 上的 App Store 版微信。在之前出现问题的环境中，安装补丁后聊天窗口恢复可见，虚拟光标在微信窗口上移动也不再触发退出登录。

## 问题分析

### 自动退出登录

一次任务中，skydive 接管桌面后不久，微信弹出账号安全提示，要求重新扫码登录。结合这次提示出现的时机和内容，**自动登出可能与微信的反自动化机制有关。**

后续的受控实验支持这一判断并缩小了范围：在干净登录态下，两次无障碍坐标命中测试（`AXUIElementCopyElementAtPosition`，即虚拟光标移动时持续发出的调用）可在数秒内复现掉线；而屏幕录制流、合成点击、键盘输入和一般属性读取均不能。

### 截图里缺少微信窗口

微信聊天窗口在前台正常显示，工具收到的截图却只显示窗口后面的桌面。截图里没有输入框和发送按钮，自动化任务因此停在了界面识别阶段。

排查时，微信主窗口的 `NSWindow.sharingType` 为 `None`。[Apple 文档](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum/none)提到，这个遗留值在部分共享场景下可能导致窗口内容不可用。

## 补丁做了什么

补丁会安装一个小的注入库（`wxpatch.dylib`，本体放在 `~/.wxpatch/`，包内以软链引用——以后升级补丁不必再动应用包）。它做三件事：

1. **拦掉微信据此处置自动化的信号。** 受控实验显示：踢下线跟随在无障碍客户端的坐标命中测试之后（`AXUIElementCopyElementAtPosition`，虚拟光标每移动一步都会调用）——两次探测即可复现掉线，而普通截屏、合成点击、键盘输入和一般属性读取都不会。补丁把应用内的 `accessibilityHitTest:` 换成空转实现，微信自己的探测代码不再执行。这看起来能阻止服务端下发新的限制，但不能解除已经生效的处罚。
2. **让窗口在截图里保持可见**：持续把 `NSWindow.sharingType` 从 `None` 扭回可见（早先"被动模式"的表象），并把 ScreenCaptureKit 调用记录到 `/tmp/wxpatch.log` 供诊断。
3. **处理重签名后的数据目录变化**，并提供应用备份与回滚。

补丁不管理账号会话。不同微信版本、不同账号状态下的表现可能不同。

## 用法

每个微信大版本只需配置一次；之后升级补丁只有一条命令。

| 情形 | 你要做的 |
|---|---|
| 首次安装 | `sudo bash install.sh` → 按提示授权 → 扫码一次 |
| 补丁有更新 | `git pull && bash update.sh` → 重启微信。不用 sudo、不用重新授权、不用重新扫码 |
| 微信被 App Store 更新 | 重跑 `sudo bash install.sh`（更新会替换整个应用） |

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

### 只升级补丁

`git pull` 后执行 `bash update.sh`（不需要 sudo）。它只重建 `~/.wxpatch/wxpatch.dylib`，不碰应用包——签名、系统授权、登录状态都不受影响，重启微信即生效。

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
