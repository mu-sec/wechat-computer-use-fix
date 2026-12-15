#!/usr/bin/env python3
# 把 app 包里所有带沙盒/团队身份 entitlement 的嵌套代码改成去沙盒重签
import subprocess, os, sys, plistlib, tempfile

ROOT = sys.argv[1] if len(sys.argv) > 1 else '/Applications/WeChat.app'
MAIN_ENT = sys.argv[2] if len(sys.argv) > 2 else None
RM_KEYS = {'com.apple.security.app-sandbox',
           'com.apple.application-identifier',
           'com.apple.developer.team-identifier',
           'com.apple.security.application-groups',
           'com.apple.security.inherit'}
MACHO_MAGICS = (b'\xcf\xfa\xed\xfe', b'\xce\xfa\xed\xfe',
                b'\xca\xfe\xba\xbe', b'\xca\xfe\xba\xbf', b'\x7fELF')

def get_ent(p):
    r = subprocess.run(['codesign', '-d', '--entitlements', ':-', p],
                       capture_output=True)
    if r.returncode != 0 or not r.stdout:
        return None
    try:
        return plistlib.loads(r.stdout)
    except Exception:
        return None

def has_runtime(p):
    r = subprocess.run(['codesign', '-dvvv', p], capture_output=True, text=True)
    return '0x' in r.stderr and 'runtime' in r.stderr

def resign(p, ent):
    with tempfile.NamedTemporaryFile(suffix='.plist', delete=False) as f:
        plistlib.dump(ent, f)
        tmp = f.name
    cmd = ['codesign', '--force']
    if has_runtime(p):
        cmd += ['--options', 'runtime']
    cmd += ['--entitlements', tmp, '-s', '-', p]
    r = subprocess.run(cmd, capture_output=True, text=True)
    os.unlink(tmp)
    print(('OK  ' if r.returncode == 0 else 'FAIL'), p.replace(ROOT, ''), '|', (r.stderr or '').strip()[:120])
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

in_bundle = set()
for b in bundles:
    for e in execs:
        if e.startswith(b + '/'):
            in_bundle.add(e)

count = 0
for b in sorted(bundles, key=len, reverse=True):  # 先内后外
    if b == ROOT:
        continue
    ent = get_ent(b)
    if ent and 'com.apple.security.app-sandbox' in ent:
        ent2 = {k: v for k, v in ent.items() if k not in RM_KEYS}
        if resign(b, ent2):
            count += 1
for e in execs:
    if e in in_bundle:
        continue
    ent = get_ent(e)
    if ent and ('com.apple.security.app-sandbox' in ent or 'com.apple.security.inherit' in ent):
        ent2 = {k: v for k, v in ent.items() if k not in RM_KEYS}
        if resign(e, ent2):
            count += 1
if MAIN_ENT:
    ent = get_ent(ROOT) or {}
    if resign(ROOT, {k: v for k, v in plistlib.load(open(MAIN_ENT, 'rb')).items() if k not in RM_KEYS}):
        count += 1
print(f'共重签 {count} 处')
