#!/usr/bin/env python3
# 给 Mach-O 添加 LC_LOAD_DYLIB（利用头部空闲区，不搬移任何数据）
# 用法: patch_macho.py <binary> <dylib-path> [--arch arm64] [--apply]
import struct, sys

MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC = 0xCAFEBABE
LC_LOAD_DYLIB = 0x0C
LC_SEGMENT_64 = 0x19
LC_SYMTAB = 0x02
LC_DYSYMTAB = 0x0B
LC_DYLD_CHAINED_FIXUPS = 0x80000034
LC_DYLD_EXPORTS_TRIE = 0x80000033

def u32(b, o): return struct.unpack_from('<I', b, o)[0]
def u64(b, o): return struct.unpack_from('<Q', b, o)[0]

def analyze(buf, off):
    """off = slice/macho 起始偏移; 返回 (macho_off, header_size, sizeofcmds, ncmds, free_at)"""
    magic = u32(buf, off)
    assert magic == MH_MAGIC_64, f"not macho64 at {off}: {hex(magic)}"
    ncmds = u32(buf, off + 16)
    sizeofcmds = u32(buf, off + 20)
    lc_end = off + 32 + sizeofcmds
    # 最小文件偏移（数据区起点）= 空闲区上限
    min_off = None
    p = off + 32
    for _ in range(ncmds):
        cmd, cmdsize = u32(buf, p), u32(buf, p + 4)
        if cmd == LC_SEGMENT_64:
            nsects = u32(buf, p + 64)
            # 段 fileoff 不用：__TEXT fileoff=0 就是头本身。看 section 的真实数据偏移。
            # section_64: 16 sectname + 16 segname + 8 addr + 8 size + 4 offset ...
            for s in range(nsects):
                sp = p + 72 + s * 80
                size = u64(buf, sp + 40)
                soff = u32(buf, sp + 48)
                if size > 0 and soff > 0:
                    min_off = soff if min_off is None else min(min_off, soff)
        elif cmd in (LC_DYLD_CHAINED_FIXUPS, LC_DYLD_EXPORTS_TRIE):
            fo = u32(buf, p + 8)
            if fo > lc_end - off:  # 只关心落在头部区间的（LINKEDIT 里的无所谓）
                absfo = off + fo
                if absfo < (abs_min if abs_min else 1 << 62):
                    pass
            # LINKEDIT 数据，永远在 sections 之后，忽略
        p += cmdsize
    return lc_end, min_off, ncmds, sizeofcmds

def make_cmd(name: str):
    nb = name.encode() + b'\0'
    str_size = (len(nb) + 7) & ~7
    cmdsize = 24 + str_size
    out = struct.pack('<IIIIII', LC_LOAD_DYLIB, cmdsize, 24, 2, 0x00010000, 0x00010000)
    out += nb + b'\0' * (str_size - len(nb))
    assert len(out) == cmdsize
    return out

def patch_fat(path, dylib_path, want_arch, apply):
    buf = bytearray(open(path, 'rb').read())
    magic = struct.unpack_from('>I', buf, 0)[0]  # fat 头是大端
    targets = []
    if magic in (FAT_MAGIC, 0xCAFEBABF):
        assert magic == FAT_MAGIC, "fat_64 未支持"
        nf = struct.unpack_from('>I', buf, 4)[0]
        for i in range(nf):
            base = 8 + i * 20
            cputype = struct.unpack_from('>I', buf, base)[0]
            # 0x0100000c = arm64, 0x01000007 = x86_64
            ab = ('arm64' if cputype == 0x0100000C else
                  'x86_64' if cputype == 0x01000007 else hex(cputype))
            if want_arch and ab != want_arch:
                continue
            so = struct.unpack_from('>I', buf, base + 8)[0]
            targets.append((so, ab))
    else:
        targets.append((0, 'single'))
    cmd = make_cmd(dylib_path)
    for off, ab in targets:
        # fat 对齐 0x4000 之类：slice 内偏移即 macho 起点
        lc_end, min_off, ncmds, sizeofcmds = analyze(buf, off)
        # 各偏移是 slice 相对还是绝对？Mach-O 里 segment fileoff 是相对文件起始（thin）；
        # fat 内 slice 的 fileoff 相对 slice 起点。换算：
        abs_min = off + min_off if magic == FAT_MAGIC else min_off
        free = abs_min - lc_end
        print(f"[{ab}] ncmds={ncmds} sizeofcmds={sizeofcmds} lc_end={lc_end} data_start={abs_min} free={free} need={len(cmd)}")
        if free < len(cmd):
            print(f"[{ab}] 空间不够，跳过"); continue
        # 幂等：已存在同名 dylib 则不重复
        p = off + 32; dup = False
        for _ in range(ncmds):
            c, cs = u32(buf, p), u32(buf, p + 4)
            if c in (LC_LOAD_DYLIB, 0x0D, 0x1A):
                so = u32(buf, p + 8)
                s = bytes(buf[p + so: p + so + 80]).split(b'\0')[0]
                if s == dylib_path.encode(): dup = True
            p += cs
        if dup:
            print(f"[{ab}] 已注入，跳过"); continue
        buf[lc_end: lc_end + len(cmd)] = cmd
        struct.pack_into('<I', buf, off + 16, ncmds + 1)
        struct.pack_into('<I', buf, off + 20, sizeofcmds + len(cmd))
        print(f"[{ab}] {'写入' if apply else '试运行(不落盘)'} OK")
    if apply:
        open(path, 'wb').write(buf)
        print("已保存", path)

if __name__ == '__main__':
    args = sys.argv[1:]
    apply = '--apply' in args
    arch = None
    if '--arch' in args:
        arch = args[args.index('--arch') + 1]
    pos = [a for a in args if not a.startswith('--') and a != arch]
    patch_fat(pos[0], pos[1], arch, apply)
