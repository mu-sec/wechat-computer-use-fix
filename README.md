# codex-skydive-wechat-mac

macOS 版微信（App Store / MAS 版）被动模式下的窗口可见性补丁。装上之后，Codex Computer Use、skydive 这类基于截屏的 LLM 自动化工具可以重新截到微信窗口并继续操作。目前仅支持 macOS（Apple Silicon），不支持 Windows / Linux。

> 本项目仅限个人在本人设备和本人微信账号上自用，禁止商业使用和再分发。详见 [LICENSE](LICENSE)。本项目与腾讯、Apple 无关联，使用前请阅读文末免责声明。

## 中文

### 背景

用 Codex Computer Use 或 skydive 操作微信，基本流程是截屏、理解画面、再模拟点击。微信检测到自动化环境后，Mac 客户端会进入被动模式：

- 主窗口对 ScreenCaptureKit、CGWindowList、screencapture 等截屏 API 不可见
- AX 树可能变空，辅助功能接口读不到界面元素
- 服务端会下发约 12 小时的强制登出，之前微信会自动退出登录，基本就是这个原因

所以 LLM 能点但看不到画面，任务也没法持续跑。这个补丁只修复其中一个问题：把窗口的 `NSWindow.sharingType` 从 `None` 改回 `ReadOnly`，让本机截屏 API 重新能截到微信窗口。

### 做什么，不做什么

补丁只做一件事：恢复本机窗口的截屏可见性。

它不做这些：

- 不修改微信服务端，不绕过登录验证、风控或账号限制
- 不阻止微信按自身策略强制登出账号（被动模式由服务端下发，补丁无法干预）
- 不碰通信加密，不抓包，不上传或转发聊天数据
- 不保证 AX 树恢复，也不保证自动化脚本一定成功
- 不适用于他人设备、他人账号

### 效果和副作用

- 截屏和录屏能看到微信窗口及聊天内容，登录、收发消息正常，历史消息没有改动
- 首次登录会明显变慢（重建登录态和全量同步，通常要几分钟，界面显示“正在进入”），等它完成，不要中途强退
- 重签会重置 keychain 登录态，装完需要重新扫码一次
- 强制登出和账号限制是微信服务端行为，补丁解决不了，也不会改变
- 账号受限期间建议少让自动化工具反复操作
- App Store 自动更新会覆盖补丁，更新后重跑一次 `install.sh` 即可，原包备份在 `/Applications/WeChat.orig.app`

### 原理

三步，缺一不可：

1. 注入 `wxpatch.dylib`（`src/wxpatch.m`，约 150 行）
   - swizzle `-[NSWindow setSharingType:]`，把 `None` 改成 `ReadOnly`
   - 微信不走公开 setter，而是直接写 ivar，所以另外加了主线程 0.4 秒轮询：发现有窗口 `sharingType == None`，就用原 IMP 强制改回 `ReadOnly`。这一步是真正生效的关键
   - 顺带 interpose 了 `open/access/exit`，用来打诊断日志（stderr）
   - 注入工具是 `tools/patch_macho.py`：纯 Python，在 fat Mach-O 的 load command 空闲区追加一条 `LC_LOAD_DYLIB`，不搬移数据，可重复执行
2. 去沙盒、关闭 library validation、ad-hoc 全量重签（`tools/make_entitlements.py` + `tools/stripsb.py`）
   - MAS 微信带 App Sandbox 和 Hardened Runtime。ad-hoc 重签后，沙盒要求的 provisioning 校验会让 launchd 拒绝启动（error 163），所以必须去掉沙盒
   - 去沙盒后，主程序和嵌套 helper（WeChatAppEx 等）都要用去沙盒的 entitlements 重签；外层还要加 `com.apple.security.cs.disable-library-validation`，否则加载不了 ad-hoc 签名的 wxpatch.dylib
3. 数据桥接（`install.sh` 第 6 步）
   - 去沙盒后微信会把数据根目录解析到 `~/Documents/app_data`（DMG 版的布局），但真实数据在沙盒容器 `~/Library/Containers/com.tencent.xinWeChat/Data/Documents/app_data`
   - 用两条软链接桥过去，不动任何数据文件：
     - `~/Documents/app_data → <容器>/Data/Documents/app_data`
     - `<容器>/.../app_data/xwechat_files → ../xwechat_files`
   - 少了这一步，微信启动几秒后会无声 `exit(-1)`

### 环境要求

- Apple Silicon，macOS 14+（实测 macOS 26.0 / 微信 MAS 4.x）
- Xcode Command Line Tools（`clang`、`codesign`）
- 运行安装脚本的终端需要完全磁盘访问权限（系统设置 → 隐私与安全性 → 完全磁盘访问权限）

### 安装和回滚

```sh
# 先 Cmd+Q 退出微信
sudo bash install.sh
# 打开微信扫码登录；“正在进入”会慢，等它完成
swift tools/sharing_check.swift   # 主窗口 sharingState 应为 1
screencapture -x /tmp/t.png       # 截图里应能看到微信内容

# 回滚
sudo bash rollback.sh
```

### 文件

| 路径 | 说明 |
|---|---|
| `src/wxpatch.m` | 注入的 dylib 源码（sharingType 强制改回 + interpose 诊断） |
| `tools/patch_macho.py` | 纯 Python LC_LOAD_DYLIB 注入器 |
| `tools/make_entitlements.py` | 从现有签名提取并生成去沙盒 entitlements |
| `tools/stripsb.py` | 嵌套 helper 去沙盒 + 由内向外 ad-hoc 重签 |
| `tools/sharing_check.swift` | 验收探针：列出微信所有窗口的 sharingState |
| `install.sh` / `rollback.sh` | 一键安装 / 一键回滚 |
| `LICENSE` | 个人自用许可协议（非 OSI 开源许可） |
| `CHANGELOG.md` | 版本更新记录 |

### 排查

- `open` 报 `Launchd job spawn failed (163)`：沙盒和 ad-hoc 签名冲突，见原理第 2 步
- 启动后很快 `exit(-1)` 且没有窗口：数据根目录解析失败，见原理第 3 步
- macOS 26 的 libSystem 不再导出 `lstat/stat`，interpose 它们会链接失败，别试
- interpose 拿到的原函数指针要懒初始化（`pthread_once`）。libxpc 的初始化早于 dylib constructor，在 constructor 里直接 dlsym 或赋值会拿到 NULL，然后崩溃
- AppEx 渲染进程没起来，或嵌套 helper 被拒：外层没关 library validation，或者忘了重签嵌套 bundle

### 免责声明

1. 下载、安装、运行或修改本项目（下称“本软件”），即表示你已阅读并同意 [LICENSE](LICENSE) 和本免责声明的全部内容；不同意请立即停止使用并删除全部副本。
2. 本软件仅授权个人在本人拥有或合法控制的设备及本人微信账号上，为非商业的个人学习、研究、测试或自用目的使用。禁止商业使用、再分发、转售、出租、公开传播，禁止提供给第三方使用，禁止用于他人设备或账号。
3. 本项目是独立个人项目，与腾讯公司、微信、Apple Inc. 没有关联、授权、合作或背书关系；“微信 / WeChat”、Apple 等名称和商标归各自权利人所有。
4. 使用者应自行确认使用行为符合所在地法律法规和微信服务条款。因使用本软件或相关自动化工具造成的账号限制、强制登出、数据丢失、服务中断、设备损坏、第三方索赔或其他直接、间接损失，均由使用者自行承担。
5. 本软件按“现状（AS IS）”提供，不附带任何明示或默示担保，包括适销性、特定用途适用性、不侵权和无错误运行。作者不保证补丁兼容任何微信、macOS 或自动化工具版本。
6. 在法律允许的最大范围内，作者及贡献者不对因本软件或使用本软件产生的任何索赔、损害或责任负责。
7. 微信客户端更新或服务端策略调整都可能让补丁失效或引发未知问题，作者没有提供更新、维护或支持的义务。
8. 如权利人认为本项目内容侵犯其合法权益，请通过 GitHub Issue 联系，我们会及时处理。

## English

### Background

Automating WeChat with Codex Computer Use or skydive works like this: take a screenshot, let the model read it, then click and type. Once WeChat decides the environment is automated, the macOS client switches into a passive mode:

- The main window is invisible to capture APIs such as ScreenCaptureKit, CGWindowList and screencapture.
- The AX tree may be empty, leaving accessibility clients with no UI elements to read.
- The server forces a logout for roughly 12 hours. This is the usual reason WeChat logs itself out in the middle of a session.

The agent can still click, but it can't see anything, and long-running tasks get cut off. The patch fixes one part of this: it forces `NSWindow.sharingType` back from `None` to `ReadOnly`, so local capture APIs can see the WeChat window again. It currently supports macOS (Apple Silicon) only; Windows and Linux are not supported.

### Scope

The patch does one thing: restore local screenshot visibility.

It does not:

- modify WeChat's servers, or bypass login checks, risk control or account restrictions;
- stop WeChat from forcing a logout on its own schedule (passive mode is pushed by the server and the patch has no control over it);
- touch message encryption, capture traffic, or upload/forward chat data;
- guarantee that the AX tree recovers or that any automation script will succeed;
- support other people's devices or accounts.

### Effects and side effects

- Screenshots and recordings can see the WeChat window and chat content. Login and messaging still work, and message history is untouched.
- The first login after patching is slow (the client rebuilds its login state and syncs everything, usually a few minutes, showing “正在进入”). Let it finish; don't force quit.
- Re-signing resets the keychain login state, so you'll need to scan the QR code once after installing.
- Forced logout and account restrictions are server-side behaviour. The patch doesn't cause, prevent or change them.
- Use it sparingly on an account that is already restricted.
- App Store updates overwrite the patch. Rerun `install.sh` after an update; the original bundle is kept at `/Applications/WeChat.orig.app`.

### How it works

Three parts, all required:

1. **Inject `wxpatch.dylib`** (`src/wxpatch.m`, about 150 lines)
   - Swizzles `-[NSWindow setSharingType:]` to turn `None` into `ReadOnly`.
   - WeChat doesn't call the public setter; it writes the ivar directly. So there is also a 0.4 s main-thread poll: whenever a window reports `sharingType == None`, the original IMP is used to set it back to `ReadOnly`. This poll is what actually makes the patch work.
   - Interposes `open`, `access` and `exit` for diagnostic logging to stderr.
   - Injection is done by `tools/patch_macho.py`, a pure-Python tool that appends an `LC_LOAD_DYLIB` load command into free space in the Mach-O header. It doesn't move any data and is idempotent.
2. **Remove the sandbox, disable library validation, full ad-hoc re-sign** (`tools/make_entitlements.py` + `tools/stripsb.py`)
   - MAS WeChat ships with App Sandbox and Hardened Runtime. After ad-hoc re-signing, the sandbox's provisioning check makes launchd refuse to spawn the app (error 163), so the sandbox has to be removed.
   - The main binary and all nested helpers (WeChatAppEx and friends) are re-signed with sandbox-free entitlements. The outer app also gets `com.apple.security.cs.disable-library-validation` so it can load the ad-hoc signed `wxpatch.dylib`.
3. **Data bridge** (step 6 in `install.sh`)
   - Without the sandbox WeChat resolves its data root to `~/Documents/app_data` (the DMG layout), while the real data lives in the sandbox container at `~/Library/Containers/com.tencent.xinWeChat/Data/Documents/app_data`.
   - Two symlinks connect the two (no data files are touched):
     - `~/Documents/app_data → <container>/Data/Documents/app_data`
     - `<container>/.../app_data/xwechat_files → ../xwechat_files`
   - Without this, WeChat exits silently with `exit(-1)` a few seconds after launch.

### Requirements

- Apple Silicon, macOS 14+ (tested on macOS 26.0 with WeChat MAS 4.x)
- Xcode Command Line Tools (`clang`, `codesign`)
- The terminal running the installer needs Full Disk Access (System Settings → Privacy & Security → Full Disk Access)

### Install and rollback

```sh
# Quit WeChat first (Cmd+Q)
sudo bash install.sh
# Open WeChat and scan the QR code; the first login takes a while (“正在进入”)
swift tools/sharing_check.swift   # main window should report sharingState=1
screencapture -x /tmp/t.png       # the screenshot should show WeChat content

# Rollback
sudo bash rollback.sh
```

### Files

| Path | Description |
|---|---|
| `src/wxpatch.m` | Injected dylib source (forces sharingType back + interpose diagnostics) |
| `tools/patch_macho.py` | Pure-Python LC_LOAD_DYLIB injector |
| `tools/make_entitlements.py` | Extracts current entitlements and writes sandbox-free entitlements |
| `tools/stripsb.py` | Strips sandbox from nested helpers and re-signs ad-hoc from the inside out |
| `tools/sharing_check.swift` | Verification probe: lists sharingState for all WeChat windows |
| `install.sh` / `rollback.sh` | One-shot install / rollback |
| `LICENSE` | Personal Use Only license (not an OSI-approved open source license) |
| `CHANGELOG.md` | Release history |

### Troubleshooting

- `open` fails with `Launchd job spawn failed (163)`: sandbox conflicts with the ad-hoc signature. See step 2 under How it works.
- WeChat exits with `exit(-1)` shortly after launch and shows no window: data root resolution failed. See step 3.
- On macOS 26, libSystem no longer exports `lstat`/`stat`; interposing them fails at link time, so don't try.
- The original function pointers used by interpose must be resolved lazily (`pthread_once`). libxpc initializes before the dylib constructor, so calling dlsym or assigning them in the constructor gives NULL and then crashes.
- AppEx renderer doesn't start or nested helpers are rejected: library validation wasn't disabled on the outer app, or a nested bundle was missed during re-signing.

### Disclaimer

1. By downloading, installing, running or modifying this project (the “Software”), you confirm that you have read and agree to [LICENSE](LICENSE) and this disclaimer in full. If you do not agree, stop using it and delete all copies immediately.
2. The Software is licensed solely for personal, non-commercial use by an individual on devices and WeChat accounts they own or lawfully control. Commercial use, redistribution, resale, rental, public communication, making it available to any third party, or use on other people's devices or accounts is prohibited.
3. This is an independent personal project. It is not affiliated with, authorized by, sponsored by or endorsed by Tencent, WeChat or Apple Inc. All product names and trademarks belong to their respective owners.
4. You are responsible for making sure your use complies with applicable laws and WeChat's terms of service. You bear all consequences of using the Software or related automation tools, including account restrictions, forced logout, data loss, service interruption, device damage, third-party claims, or any other direct or indirect loss.
5. The Software is provided “AS IS”, without warranty of any kind, express or implied, including merchantability, fitness for a particular purpose, non-infringement and error-free operation. The author does not guarantee compatibility with any version of WeChat, macOS or automation tooling.
6. To the maximum extent permitted by law, the author and contributors are not liable for any claim, damage or liability arising from the Software or its use.
7. WeChat client updates or server-side policy changes may break the patch or cause unknown issues. The author has no obligation to provide updates, maintenance or support.
8. If any rights holder believes this project infringes their rights, please open a GitHub Issue and we will address it promptly.

## License

[Personal Use Only License 1.0](LICENSE) — source-available, personal use only, no commercial use or redistribution. This is not an OSI-approved open source license.
