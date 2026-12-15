# wechat-capture-patch

让 macOS 版微信（App Store / MAS 版）在「被动模式」下恢复截屏可见的注入补丁。

针对现象：微信 Mac 客户端被反自动化机制（启动时用 ScreenCaptureKit 探测截屏/自动化环境）命中后进入**被动模式**——主窗口 `sharingType=None` 对**所有截屏 API 隐形**（ScreenCaptureKit / CGWindowList / `screencapture` 全穿透）、AX 树空心、约 12 小时服务端封禁。所有"截图→点击"式自动化工具（如 OpenAI Codex Computer Use）变成"能点不能看"。

## 本补丁修复了什么

| # | 问题 | 修复 |
|---|---|---|
| 1 | 被动模式下微信窗口对截屏隐形（Codex 等只能盲点） | 注入 `wxpatch.dylib`：主线程 0.4s 轮询把所有 `NSWindow.sharingType` 从 `None` 强扭回 `ReadOnly`，**普通 `screencapture` 立刻截到完整聊天内容**（实测当场击穿） |
| 2 | ad-hoc 重签后 MAS 沙盒要求 provisioning，launchd 拒绝启动（`spawn failed, error 163`） | 去沙盒 + 由内向外全量重签（`make_entitlements.py` + `stripsb.py`） |
| 3 | 去沙盒后数据根变成 `~/Documents/app_data`，找不到 MAS 容器数据 → 启动几秒 `exit(-1)` | 两条软链桥接，不动任何数据文件（install.sh 第 6 步） |
| 4 | 视频/公众号/小程序黑屏：嵌套组件（WeChatAppEx、XPlayer 等）加载腾讯签名 dylib 被库校验拒绝（`different Team IDs`） | 所有带 hardened runtime 的嵌套组件一律加 `disable-library-validation` 重签（stripsb.py 自动） |
| 5 | 打完补丁"启动即 1 秒静默退出"，无窗口无弹窗 | 重签导致 TCC 授权失效 + 备份包同 bundle id 留在 /Applications 形成"影子包"。install.sh 现在把备份放 `~/wx-backup/`，并在结尾自动弹出「完全磁盘访问权限」面板引导重新授权（一次性） |

已知副作用（非缺陷）：

- 🐢 **首次登录明显变慢**（重建登录态 + 全量同步，数分钟，期间显示"正在进入"）——属预期，别中途强退。
- 🔑 每次重签后要**重新扫码一次**（keychain 条目绑定签名），并到系统设置里**重新勾选一次完全磁盘访问权限**（删除旧「微信」条目→重新添加）。
- 被动模式本身是服务端封号期降级，本补丁击穿的是"看不见"，不缩短封禁时长；封禁期内建议少让自动化反复操作。
- App Store 自动更新会覆盖补丁 → 更新后重跑一次 `install.sh` 即可。

## 原理

1. **注入 `wxpatch.dylib`**（`src/wxpatch.m`，约 150 行）
   - 微信不走公开 setter 写 sharingType，所以除了 swizzle `-[NSWindow setSharingType:]`，另加**主线程 0.4s 轮询**：发现任何窗口 `sharingType == None` 就用原 IMP 强扭回 `ReadOnly`（这是生效关键）。
   - 附带 `open/access/exit` interpose 作诊断（stderr 日志 + unified log，搜 `wxpatch`）。
   - 注入用 `tools/patch_macho.py`：纯 Python 向 fat Mach-O 的 load command 空闲区追加 `LC_LOAD_DYLIB`，不搬移数据，幂等。
2. **去沙盒 + 关 library validation + ad-hoc 全量重签**
   - MAS 微信带 App Sandbox + Hardened Runtime，三者互相咬合：ad-hoc + 沙盒 = launchd 拒启；嵌套 helper 不去沙盒 = 13 秒 crashpad 自杀；嵌套组件不关 LV = 视频黑屏。
   - `stripsb.py` 一次处理全部：枚举所有嵌套 bundle/可执行文件，由内向外重签，去沙盒键，带 runtime 标志的一律补 `com.apple.security.cs.disable-library-validation`。
3. **数据桥接**（不动数据）
   - `~/Documents/app_data → ~/Library/Containers/com.tencent.xinWeChat/Data/Documents/app_data`
   - `.../app_data/xwechat_files → ../xwechat_files`（两种布局差一层；缺了它微信 `lstat("")` 直接 `exit(-1)`）

## 环境要求

- Apple Silicon；macOS 14+（实测 macOS 26 / 微信 MAS 4.2.1）。
- Xcode Command Line Tools（`clang`、`codesign`、`python3`）。
- 执行安装的终端需要 **完全磁盘访问权限**（要读写微信容器与 ~/Documents）。

## 安装 / 回滚

```sh
# 先 Cmd+Q 退出微信
sudo bash install.sh
# 按提示：系统设置→完全磁盘访问权限 里删旧「微信」条目、重新添加 /Applications/WeChat.app
# 打开微信、扫码；"正在进入"较慢属正常，等它完成
swift tools/sharing_check.swift   # 验证①：主窗口 sharingState=1
screencapture -x /tmp/t.png       # 验证②：截图能直接看到微信内容
# 回滚
sudo bash rollback.sh
```

## 文件

| 路径 | 说明 |
|---|---|
| `src/wxpatch.m` | 注入的 dylib 源码（sharingType 轮询强扭 + interpose 诊断） |
| `tools/patch_macho.py` | 纯 Python LC_LOAD_DYLIB 注入器（幂等） |
| `tools/make_entitlements.py` | 从现有签名提取并生成去沙盒 entitlements |
| `tools/stripsb.py` | 嵌套 helper 去沙盒 + 关 library validation + 由内向外 ad-hoc 重签 |
| `tools/sharing_check.swift` | 验收探针：列出微信所有窗口的 sharingState |
| `install.sh` / `rollback.sh` | 一键安装 / 一键回滚 |

## 排查笔记（同坑速查）

- `Launchd job spawn failed (error 163)`：沙盒 + ad-hoc 签名互斥 → 必须去沙盒重签（见原理 2）。
- 启动几秒 `exit(-1)` 且无窗口：数据根解析失败 → 先建两条软链（见原理 3）。
- 启动 1 秒内静默退出、日志有 `tccd ... Failed to match existing code requirement`：重签后 TCC 授权 cdhash 对不上，或 `/Applications` 里有同 bundle id 备份包 → 删旧授权重新添加；备份挪出 /Applications。
- 弹窗「"微信"已损坏，无法打开」：多半是 Launchpad/Dock 还指着被挪走的备份包，或 FDA 未重新授权；`codesign --verify` 通过就不是真损坏。
- 视频/公众号/小程序黑屏，日志 `code signature ... different Team IDs`：嵌套组件没关 library validation → 重跑 install（stripsb 已覆盖）。
- 登录后"正在进入"转圈很久：首次全量同步，正常；反复 kill 重启会重新握手，更慢。
- macOS 26 的 libSystem 不再导出 `lstat/stat` 符号，interpose 它们会链接失败。
- interpose 的原函数指针必须 `pthread_once` 懒初始化：libxpc 初始化早于 dylib constructor，constructor 里赋值会 NULL 崩溃。
- `open` 找不到 app / Dock 点了没反应：`lsregister -f /Applications/WeChat.app` 刷新注册（install 已自动做）。

## License

MIT
