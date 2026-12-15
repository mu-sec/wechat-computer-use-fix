#!/usr/bin/env python3
# 把 app 包里所有嵌套代码由内向外 ad-hoc 重签：
#   - 去掉沙盒/身份类 entitlement
#   - 凡带 hardened runtime 的一律加 com.apple.security.cs.disable-library-validation
#     （否则 adhoc 主程序会拒绝加载仍是腾讯签名的 dylib，表现为视频/小程序黑屏）
# 用法: stripsb.py <App路径> [外层entitlements.plist]
import subprocess, os, sys, plistlib, tempfile

ROOT = sys.argv[1] if len(sys.argv) > 1 else '/Applications/WeChat.app'
MAIN_ENT = sys.argv[2] if len(sys.argv) > 2 else None
RM_KEYS = {'com.apple.security.app-sandbox',
           'com.apple.application-identifier',
           'com.apple.developer.team-identifier',
           'com.apple.security.application-groups',
           'com.apple.security.inherit'}
LV_KEY = 'com.apple.security.cs.disable-library-validation'
MACHO_MAGICS = (b'\xcf\xfa\xed\xfe', b'\xce\xfa\xed\xfe',
                b'\xca\xfe\xba\xbe', b'\xca\xfe\xba\xbf', b'\x7fELF')

def get_ent(p):
    r = subprocess.run(['codesign', '-d', '--entitlements', ':-', p],
                       capture_output=True)
    if r.returncode != 0 or not r.stdout:
        return {}
    try:
        return plistlib.loads(r.stdout)
    except Exception:
        return {}

def is_hardened(p):
    r = subprocess.run(['codesign', '-dvvv', p], capture_output=True, text=True)
    return 'runtime' in r.stderr

def resign(p, ent):
    ent = {k: v for k, v in (ent or {}).items() if k not in RM_KEYS}
    if is_hardened(p):
        ent[LV_KEY] = True
    with tempfile.NamedTemporaryFile(suffix='.plist', delete=False) as f:
        plistlib.dump(ent, f)
        tmp = f.name
    cmd = ['codesign', '--force']
    if is_hardened(p):
        cmd += ['--options', 'runtime']
    cmd += ['--entitlements', tmp, '-s', '-', p]
    r = subprocess.run(cmd, capture_output=True, text=True)
    os.unlink(tmp)
    print(('OK  ' if r.returncode == 0 else 'FAIL'), p.replace(ROOT, ''),
          '|', (r.stderr or '').strip()[:120])
    return r.returncode == 0

bundles, execs = [], []
for dp, dns, fns in os.walk(ROOT):
    for dn in dns:
        if dn.endswith('.app') or dn.endswith('.appex'):
            bundles.append(os.path.join(dp, dn))
    for fn in fns:
        p = os.path.join(dp, fn)
        if '/_CodeSignature/' in p or not os.access(p, os.X_OK):
            continue
        try:
            with open(p, 'rb') as f:
                if f.read(4) not in MACHO_MAGICS:
                    continue
        except Exception:
            continue
        execs.append(p)

in_bundle = {e for b in bundles for e in execs if e.startswith(b + '/')}

count = 0
# 1) 所有嵌套 bundle（由内向外），adhoc+hardened 的一律重签并关 LV
for b in sorted(bundles, key=len, reverse=True):
    if b == ROOT:
        continue
    flags = subprocess.run(['codesign', '-dvvv', b], capture_output=True, text=True).stderr
    if 'adhoc' in flags or get_ent(b):
        if resign(b, get_ent(b)):
            count += 1
# 2) 独立可执行文件（crashpad_handler 等）
for e in execs:
    if e in in_bundle:
        continue
    if is_hardened(e) or get_ent(e):
        if resign(e, get_ent(e)):
            count += 1
# 3) 外层
if MAIN_ENT:
    ent = plistlib.load(open(MAIN_ENT, 'rb'))
    ent[LV_KEY] = True
    if resign(ROOT, ent):
        count += 1
print(f'共重签 {count} 处')
