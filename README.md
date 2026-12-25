# wechat-computer-use-fix

English | [简体中文](README.zh-CN.md)

[@mu-sec](https://github.com/mu-sec) · macOS · Apple Silicon · [Personal Use License](LICENSE)

**Fixes Codex Computer Use and skydive being unable to use WeChat properly.** WeChat hides its chat window from screenshots and can sign the account out mid-task, leaving screenshot-based agents with nothing to see or click. This patch cuts the detection at its source: the sign-out trigger is intercepted inside WeChat, and the window stays capturable. Updating the patch is now a single `update.sh` run — no re-signing, no re-granting permissions, no re-login.

For the Mac App Store version of WeChat on Apple Silicon. In the environment where we hit the problem, the chat window reappeared in screenshots and tasks that move a virtual cursor across WeChat no longer end in a sign-out.

## What interrupted the tasks

### Unexpected sign-outs

Shortly after skydive took control of the desktop during one task, WeChat displayed an account security prompt and requested a new QR code sign-in. **The timing and content of the prompt suggest that WeChat’s anti-automation measures may have triggered the sign-out.**

Later controlled experiments support this and narrow it down: two accessibility coordinate hit-tests (`AXUIElementCopyElementAtPosition` — the call a virtual cursor makes as it moves) reproduced the sign-out within seconds on a clean session, while screen capture streams, synthetic clicks, keystrokes and ordinary attribute reads did not.

### Missing chat window

The chat window was in the foreground, but the screenshot showed the desktop behind it. Without the message field or Send button in the image, the tool could not identify where to click.

The main window's `NSWindow.sharingType` was `None` at the time. [Apple's documentation](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum/none) notes that this legacy value can make window content unavailable in some sharing situations.

## What the patch changes

The patch installs a small dynamic library (`wxpatch.dylib`, stored in `~/.wxpatch/` and loaded through a symlink inside the app bundle so that updating it needs no re-signing). It does three things:

1. **Blocks the automation signal WeChat reacts to.** Controlled experiments showed the sign-out follows coordinate hit-tests from accessibility clients (`AXUIElementCopyElementAtPosition`, the call a virtual cursor makes continuously): two such probes reproduced the sign-out, while plain screen capture, synthetic clicks, keystrokes and ordinary attribute reads did not. The library replaces the app's `accessibilityHitTest:` with an inert implementation, so WeChat's own probe handler never runs. This appears to prevent new server-side restrictions; it does not shorten one that was already issued.
2. **Keeps the window visible in captures** by continuously forcing `NSWindow.sharingType` away from `None` (the older passive-mode symptom), and logs ScreenCaptureKit calls for diagnosis to `/tmp/wxpatch.log`.
3. **Handles the data-directory change** that follows re-signing, and provides app backup and rollback.

It does not manage account sessions. Results may vary by WeChat version and account state.

## Usage

One-time setup per WeChat version; a one-command upgrade afterwards.

| Situation | What you do |
|---|---|
| First install | `sudo bash install.sh` → grant permissions (guided) → scan QR once |
| Patch gets an update | `git pull && bash update.sh` → restart WeChat. No sudo, no re-grant, no re-login |
| WeChat gets an App Store update | Re-run `sudo bash install.sh` (the update replaces the app) |

Run these commands from the project root. The scripts replace the app, change system permissions and touch directories in your home folder, so read the [disclaimer](#disclaimer) and [LICENSE](LICENSE) first.

### Requirements

- Apple Silicon, macOS 14 or later
- The Mac App Store version of WeChat
- Xcode Command Line Tools (`clang` and `codesign`)
- Full Disk Access for the terminal running the installer (System Settings → Privacy & Security → Full Disk Access)

### Install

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

### Verify

```bash
screencapture -x /tmp/wechat.png
open /tmp/wechat.png
```

If the screenshot shows the WeChat chat window and its content, the patch is working.

### After an App Store update

Updating WeChat overwrites the patch. Quit WeChat and run `sudo bash install.sh` again. Any existing backup is left untouched; keep in mind it may be a backup of the older WeChat version from before the update.

### Updating the patch only

After a `git pull`, run `bash update.sh` (no sudo). It rebuilds `~/.wxpatch/wxpatch.dylib` without touching the app bundle, so signing, permissions and login state are unaffected; just restart WeChat.

### Check the backup

```bash
bash rollback.sh --check
```

No sudo needed; this does not modify files or permissions. On success it prints the backup path: the default is `~/wx-backup/WeChat.orig.app`, and the older location is `/Applications/WeChat.orig.app`. The script stops if both locations contain backups. This check covers paths and basic structure only, without verifying the signature or version.

### Restore the app

Confirm the backup's origin and version, then back up chat history separately. Quit WeChat with ⌘Q and run:

```bash
sudo bash rollback.sh
```

The script moves the backup back to `/Applications/WeChat.app`, removes the symlinks created by the patch and attempts to reset WeChat's privacy permissions. Reopen WeChat and check the version and chat history. The first launch may require a new QR code sign-in. The app backup excludes chat history and system permissions, and rollback is not guaranteed to restore the previous state completely.

Run `bash rollback.sh --help` to see the script usage.

## Feedback

Include the macOS and WeChat versions, the tool used and a description of the problem in the Issue.

## Disclaimer

> [!WARNING]
> **Personal, non-commercial use on your own devices and accounts only.** This independent project is not authorized or endorsed by Tencent, Apple, OpenAI or the providers of skydive. The [personal use license](LICENSE) prohibits commercial use and redistribution. Use or distribution may violate [section 8.2 of WeChat's terms](https://oper.my-qcloud.com/cgi-bin/readtemplate?lang=zh_CN&s=default&t=weixin_agreement) or the applicable [App Store license](https://www.apple.com.cn/legal/internet-services/itunes/cn/terms.html) and may lead to account restrictions, suspension or third-party claims.
>
> The modification replaces the app, changes signatures, removes the app sandbox and relaxes some library validation checks. This can weaken safeguards. Installation and rollback may reset privacy permissions or affect data directories. Earlier builds experienced launch crashes and black screens during video playback. **The app backup excludes chat history. Rollback may leave changes behind.**
>
> Screenshots, recordings and third-party AI tools may expose conversations. Diagnostics may contain window titles and file paths.
