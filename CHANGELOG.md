# Changelog

## v1.0.0 — 2026-12-15

首个公开版本（仅限个人自用 / Personal Use Only）。

- `src/wxpatch.m`：注入 dylib，swizzle `-[NSWindow setSharingType:]` + 0.4s 主线程轮询，强制 `sharingType != None`（ReadOnly）
- `tools/patch_macho.py`：纯 Python 向 Mach-O 头部空闲区追加 `LC_LOAD_DYLIB`（幂等）
- `tools/make_entitlements.py` / `tools/stripsb.py`：去沙盒 + 关 library validation + ad-hoc 全量重签
- `install.sh` / `rollback.sh`：一键安装 / 一键回滚（含数据目录软链接桥接）
- `tools/sharing_check.swift`：验收探针
- 面向 Codex Computer Use、skydive 等「截图 → 点击」桌面自动化工具
- 许可改为 Personal Use Only License 1.0（[LICENSE](LICENSE)）
