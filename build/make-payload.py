#!/usr/bin/env python3
"""Packs a folder into payload.bin for PINGdBm.exe (same format as Build-Exe.ps1 writes):
gzip( BinaryWriter strings/ints: "PDBM1", count, then per file: path, length (int64), bytes ). VERSION comes first."""
import gzip, os, struct, sys

def s7(text):
    b = text.encode('utf-8'); n = len(b); out = bytearray()
    while n >= 0x80: out.append((n & 0x7F) | 0x80); n >>= 7
    out.append(n); return bytes(out) + b

src, dst = sys.argv[1], sys.argv[2]
files = []
for d, _, fs in os.walk(src):
    for f in fs:
        full = os.path.join(d, f); rel = os.path.relpath(full, src).replace(os.sep, '\\')
        files.append((rel, full))
files.sort(key=lambda x: (x[0] != 'VERSION', x[0].lower()))
with gzip.open(dst, 'wb', compresslevel=9) as g:
    g.write(s7('PDBM1')); g.write(struct.pack('<i', len(files)))
    for rel, full in files:
        data = open(full, 'rb').read()
        g.write(s7(rel)); g.write(struct.pack('<q', len(data))); g.write(data)
print(len(files), 'files')
