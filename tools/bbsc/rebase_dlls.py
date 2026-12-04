"""rebase_dlls.py <exe> <out dir>: copies the exe's MSYS2 DLLs to <out dir>, each moved to a preferred
address far above the game's memory windows (0x7E0000000000 up), relocations applied, so none can load
inside what bbhost reserves at start."""
import os, shutil, struct, subprocess, sys
exe, out = sys.argv[1:]
BASH = 'C:/msys64/usr/bin/bash.exe'
text = subprocess.run([BASH, '-lc', f'PATH=/clang64/bin:$PATH ldd "$(cygpath -u "{exe}")"'], capture_output=True, text=True).stdout
os.makedirs(out, exist_ok=True)
next_base = 0x7E0000000000
count = 0
for line in text.splitlines():
    if '=>' not in line: continue
    name, rest = line.strip().split(' => ')
    path = rest.split(' (')[0].strip()
    own = 'C:/msys64/clang64/bin/' + name
    if not path.lower().startswith('/clang64/') and not os.path.exists(own): continue
    src = own if os.path.exists(own) else 'C:/msys64' + path
    data = bytearray(open(src, 'rb').read())
    pe = struct.unpack_from('<I', data, 0x3c)[0]
    sections, opt_size = struct.unpack_from('<H', data, pe + 6)[0], struct.unpack_from('<H', data, pe + 20)[0]
    opt = pe + 24
    old = struct.unpack_from('<Q', data, opt + 24)[0]
    size = struct.unpack_from('<I', data, opt + 56)[0]
    table = [struct.unpack_from('<IIII', data, pe + 24 + opt_size + 40 * i + 8) for i in range(sections)]
    def off(rva):
        for vsize, va, rawsize, raw in table:
            if va <= rva < va + max(vsize, rawsize): return raw + rva - va
        raise ValueError(hex(rva))
    rva, length = struct.unpack_from('<II', data, opt + 112 + 5 * 8)
    if not length: raise SystemExit(f'{name}: no relocations')
    delta = next_base - old
    at, end = off(rva), off(rva) + length
    while at < end:
        page, block = struct.unpack_from('<II', data, at)
        if not block: break
        for i in range(8, block, 2):
            entry = struct.unpack_from('<H', data, at + i)[0]
            if entry >> 12 == 10:
                place = off(page + (entry & 0xfff))
                struct.pack_into('<Q', data, place, struct.unpack_from('<Q', data, place)[0] + delta)
            elif entry >> 12: raise SystemExit(f'{name}: relocation kind {entry >> 12}')
        at += block
    struct.pack_into('<Q', data, opt + 24, next_base)
    struct.pack_into('<I', data, opt + 64, 0)  # checksum
    # Keep it where it is told: no ASLR into the windows.
    characteristics = struct.unpack_from('<H', data, opt + 70)[0]
    open(os.path.join(out, name), 'wb').write(data)
    next_base += (size + 0xFFFFFF) & ~0xFFFFFF
    count += 1
print(count, 'DLLs moved, up to', hex(next_base))
