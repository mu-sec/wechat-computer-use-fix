# 故障排查 / Troubleshooting

## 中文

安装或更新后如出现下列现象，先对照本表。这些条目对应补丁链路上已复现过的具体机制，并非通用微信故障手册。

| 现象 | 原因 | 处理 |
|---|---|---|
| `open` 报 `Launchd job spawn failed (error 163)` | App Sandbox 与 ad-hoc 签名互斥，launchd 拒绝启动 | 说明嵌套组件仍是沙盒签名。重跑 `install.sh`（`stripsb.py` 会由内向外去沙盒重签） |
| 启动几秒后无声退出（无窗口） | 去沙盒版微信把数据根解析到 `~/Documents/app_data`，找不到旧容器数据 | 按 `install.sh` 第 6 步补两条软链（容器内一条须以用户身份创建，root 会被 TCC 拒绝） |
| 启动约 1 秒静默退出，tccd 日志 `Failed to match existing code requirement` | 重签后 cdhash 变化，旧的完全磁盘访问/数据授权对不上新签名 | 系统设置 → 完全磁盘访问权限：删除旧「微信」条目，重新添加 `/Applications/WeChat.app`。另确认 `/Applications` 内没有同 bundle id 的备份包（`install.sh` 现默认备份到 `~/wx-backup/`） |
| 弹窗「"微信"已损坏，无法打开」 | 多为 Launchpad/Dock 指向被挪走的备份包，或授权未重新添加；`codesign --verify` 通过即非真损坏 | 从 `/Applications/WeChat.app` 重新打开；Dock 图标删掉再钉一次 |
| 微信内截图提示无权限或黑屏；系统里看似已给过屏幕录制 | 屏幕录制授权同样绑定 cdhash；失效后 tccd 直接拒绝且**不弹窗**（日志 `does not allow prompting; returning denied`） | 系统设置 → 屏幕录制与系统录音：删除旧「微信」条目、重新添加，然后**完全退出并重启微信**（该授权只在启动时读取） |
| 视频/公众号/小程序黑屏，日志含 `different Team IDs` | 嵌套组件（WeChatAppEx、XPlayer 等）的库校验拒绝了未随附相同 Team ID 的库 | 重跑 `install.sh`：`stripsb.py` 会给带 hardened runtime 的嵌套组件补 `disable-library-validation` |
| 登录后"正在进入"持续数分钟 | 重签后登录态重建 + 全量同步（预期副作用） | 等待即可；中途强退会导致重新握手，更长 |
| `open`/Dock 点击无反应 | LaunchServices 注册过期 | `lsregister -f /Applications/WeChat.app`（`install.sh` 已自动执行） |

开发注记：

- macOS 26 的 libSystem 不再导出 `lstat/stat` 符号，interpose 它们会链接失败。
- interpose 原函数指针必须 `pthread_once` 懒初始化：libxpc 初始化早于 dylib constructor，在 constructor 中赋值会 NULL 崩溃。

## English

Match symptoms against the mechanisms in the patch pipeline (this is not a general WeChat troubleshooting guide).

| Symptom | Cause | Fix |
|---|---|---|
| `Launchd job spawn failed (error 163)` | App Sandbox is incompatible with ad-hoc signing; launchd refuses to spawn | Nested components are still sandbox-signed. Re-run `install.sh` |
| Quits silently a few seconds after launch | The unsandboxed build resolves its data root to `~/Documents/app_data` and misses the old container data | Recreate the two symlinks from step 6 of `install.sh` (the one inside the container must be created as the user; root is blocked by TCC) |
| Quits ~1 s after launch; tccd logs `Failed to match existing code requirement` | Re-signing changed the cdhash; old grants reference the previous signature | Remove the stale WeChat entry in Full Disk Access and re-add `/Applications/WeChat.app`. Ensure no same-bundle-id backup sits in `/Applications` (backups now default to `~/wx-backup/`) |
| "WeChat is damaged and can't be opened" dialog | Usually Launchpad/Dock pointing at the moved backup, or the grant not re-added; a passing `codesign --verify` rules out real damage | Launch from `/Applications/WeChat.app`; re-pin the Dock icon |
| In-app screenshot says no permission or comes out black, although Screen Recording looks granted | Screen Recording grants are also cdhash-bound; stale ones are denied silently with no prompt (`does not allow prompting`) | In System Settings → Screen Recording: remove and re-add WeChat, then fully quit and relaunch WeChat (the grant is read at launch only) |
| Video/Official Account/Mini Program renders black; logs show `different Team IDs` | Nested components (WeChatAppEx, XPlayer…) reject libraries from a different Team ID under library validation | Re-run `install.sh`: `stripsb.py` adds `disable-library-validation` to hardened nested components |
| "Signing in" spinner lasts minutes | Session rebuild + full sync after re-signing (expected side effect) | Wait; force-quitting restarts the handshake and takes longer |
| `open`/Dock does nothing | Stale LaunchServices registration | `lsregister -f /Applications/WeChat.app` (done automatically by `install.sh`) |

Developer notes:

- macOS 26 libSystem no longer exports `lstat/stat`; interposing them fails to link.
- Interposed original pointers must be lazily bound with `pthread_once`: libxpc initializes before dylib constructors; assigning in a constructor crashes on NULL.
