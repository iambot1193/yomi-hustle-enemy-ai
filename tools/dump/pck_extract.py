"""Lista/extrai arquivos do .pck do YOMI.

    python tools\\dump\\pck_extract.py ActionButtons          # lista o que casa
    python tools\\dump\\pck_extract.py .gdc <pasta_destino>   # extrai (nome achatado)

Os scripts saem em bytecode; passe cada .gdc pelo tools\\gdc_decompile.py.
"""
import struct, sys, os

PCK = r"D:\Steam\steamapps\common\YourOnlyMoveIsHUSTLE\YourOnlyMoveIsHUSTLE.pck"

want = sys.argv[1] if len(sys.argv) > 1 else ""
out = sys.argv[2] if len(sys.argv) > 2 else None
pck = sys.argv[3] if len(sys.argv) > 3 else PCK

f = open(pck, "rb")
assert f.read(4) == b"GDPC"
f.read(16)        # version, godot major/minor/rev
f.read(16 * 4)    # reserved
count = struct.unpack("<i", f.read(4))[0]
files = []
for _ in range(count):
    ln = struct.unpack("<i", f.read(4))[0]
    path = f.read(ln).rstrip(b"\0").decode("utf-8")
    off, size = struct.unpack("<QQ", f.read(16))
    f.read(16)    # md5
    files.append((path, off, size))

for path, off, size in files:
    if want in path:
        print(path, size)
        if out:
            f.seek(off)
            dst = os.path.join(out, path.replace("res://", "").replace("/", "__"))
            open(dst, "wb").write(f.read(size))
