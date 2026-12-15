# wechat-capture-patch

[中文](#中文) · [English](#english) · [LICENSE](LICENSE) · [变更记录 / Changelog](CHANGELOG.md)

## 中文

**在我们使用 Codex Computer Use 或 skydive 操作 Mac 版微信的场景中，安装补丁后，微信没有再中途自动退出登录。** 微信窗口也重新出现在截图中。我们尚未确认此前掉线的原因，也无法保证其他账号、版本或环境会有同样的结果。

> **当前修订尚未发布，仅限个人非商业使用。** 本项目修改本机微信客户端。使用或传播相关工具可能违反微信协议，导致账号受限、数据丢失或第三方索赔。个人自用许可不包含腾讯、Apple 或聊天参与者的授权。
>
> **先读 [免责声明](DISCLAIMER.md)、[隐私说明](PRIVACY.md) 和 [许可](LICENSE)。** 脚本会替换应用、改变安全设置并操作数据目录。应用备份不含聊天数据，回滚无法保证完整恢复。若无法确认权限或独立备份，请勿运行。

### 哪些现象有代码依据

| 现象 | 当前证据 |
|---|---|
| 操作中途退出登录，需要重新登录 | 维护者反馈该现象未再出现。源码中未发现直接管理账号会话或阻止服务端登出的逻辑。 |
| 截图中没有微信窗口 | 补丁改变本地窗口的共享设置。这可以解释窗口重新可见，也意味着聊天内容可能被录屏或共享。 |
| 启动后应用自行关闭，或视频黑屏 | 最近的本地改动涉及签名、组件加载、系统权限和数据目录。应用进程退出与账号退出登录需要分别判断。 |

详见[环境、实现范围与验证记录](docs/compatibility.md)。本项目与腾讯、Apple、OpenAI 和 skydive 的提供方无隶属或背书关系。

### 项目导航

| 路径 | 内容 |
|---|---|
| [LICENSE](LICENSE) · [免责声明](DISCLAIMER.md) · [第三方权利](NOTICE.md) | 个人自用范围、责任限制、外部协议与法律依据 |
| [隐私说明](PRIVACY.md) · [安全与权利反馈](SECURITY.md) · [贡献说明](CONTRIBUTING.md) | 屏幕和日志数据、Issue 反馈方式、贡献授权 |
| [src/](src/) · [tools/](tools/) | 窗口行为、诊断、应用修改工具及窗口状态检查 |
| [install.sh](install.sh) · [rollback.sh](rollback.sh) | 安装和恢复脚本。两者都可能更改文件与系统授权 |
| [变更记录](CHANGELOG.md) | 当前修订与历史版本的差异 |
| [故障排查](docs/troubleshooting.md) | 重签与权限变更后的常见现象：原因、判别与处理 |

通过本仓库的 **Issues** 提交权利、隐私或安全问题。只写可公开的摘要，切勿附上聊天内容、截图、原始日志或身份证明。

## English

**After installing the patch, we no longer experienced unexpected sign-outs while using Codex Computer Use or skydive with WeChat for Mac.** The WeChat window also appeared in screenshots again. We have not established what caused the sign-outs. Results may vary by account, version and environment.

> **This revision is unreleased and limited to personal, non-commercial use.** The project modifies the local WeChat client. Using or distributing such tools may violate WeChat's terms and could lead to account restrictions, data loss or third-party claims. This license grants no permission from Tencent, Apple or chat participants.
>
> **Read the [disclaimer](DISCLAIMER.md), [privacy notice](PRIVACY.md) and [license](LICENSE) first.** The scripts replace the app, change security settings and modify data directories. The app backup excludes chat data. Rollback may leave changes behind. Do not proceed if you cannot verify your permissions or an independent backup.

### What the code explains

| Symptom | Current evidence |
|---|---|
| WeChat signs out during a task and requires another login | The maintainer reports that this stopped happening. The source review found no code that directly manages account sessions or blocks server-enforced sign-outs. |
| The window disappears from screenshots | The patch changes local window sharing settings. This can explain why the window reappeared. Screen recordings or screen sharing may also expose chats. |
| The app quits at launch or video renders as a black screen | Recent local changes affect signing, component loading, system permissions and data directories. An app quitting and an account signing out require separate assessment. |

See [environment, implementation and evidence](docs/compatibility.md). This project is independent of Tencent, Apple, OpenAI and the providers of skydive. None of them endorses it.

### Project guide

| Path | Contents |
|---|---|
| [LICENSE](LICENSE) · [Disclaimer](DISCLAIMER.md) · [Third-party rights](NOTICE.md) | Personal use, limits of liability, external terms and legal references |
| [Privacy](PRIVACY.md) · [Security and rights reports](SECURITY.md) · [Contributing](CONTRIBUTING.md) | Screen and log data, reporting through Issues and permission to contribute |
| [src/](src/) · [tools/](tools/) | Window behavior, diagnostics, app modification tools and a window metadata check |
| [install.sh](install.sh) · [rollback.sh](rollback.sh) | Installation and recovery scripts. Both may change files and system permissions |
| [Changelog](CHANGELOG.md) | Differences between this revision and earlier versions |
| [Troubleshooting](docs/troubleshooting.md) | Common symptoms after re-signing or permission changes: causes and fixes |

Report rights, privacy or security concerns in this repository's **Issues**. Share only a public summary. Omit messages, screenshots, raw logs and identity documents.
