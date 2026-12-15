#!/usr/bin/env python3
# 从当前签名提取 entitlements, 去沙盒/身份键, 加 disable-library-validation, 写出新 plist
# 用法: make_entitlements.py <源app或plist> <输出.plist>
import plistlib, subprocess, sys

RM_KEYS = {"com.apple.security.app-sandbox",
           "com.apple.application-identifier",
           "com.apple.developer.team-identifier",
           "com.apple.security.application-groups",
           "com.apple.security.inherit"}

src, out = sys.argv[1], sys.argv[2]
if src.endswith(".plist"):
    raw = open(src, "rb").read()
else:
    r = subprocess.run(["codesign", "-d", "--entitlements", ":-", src],
                       capture_output=True)
    if r.returncode != 0 or not r.stdout:
        sys.exit(f"提取 entitlements 失败: {r.stderr.decode(errors='ignore')[:200]}")
    raw = r.stdout
ent = plistlib.loads(raw)
for k in RM_KEYS:
    ent.pop(k, None)
ent["com.apple.security.cs.disable-library-validation"] = True
plistlib.dump(ent, open(out, "wb"))
print(f"OK -> {out} ({len(ent)} 项)")
