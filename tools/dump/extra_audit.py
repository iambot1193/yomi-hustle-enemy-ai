"""§65 auditoria: chaves do painel extra (get_extra) de cada personagem x o que a IA usa.
Fontes: *Extra.gdc do .pck vanilla + todo zip/zip.off de personagem no workshop (.gd ou .gdc).
uso: python tools/dump/extra_audit.py
"""
import os, re, sys, glob, zipfile, tempfile
sys.path.insert(0, os.path.dirname(__file__))
import gdc_decompile

GAME = r"D:\Steam\steamapps\common\YourOnlyMoveIsHUSTLE"
WORKSHOP = r"D:\Steam\steamapps\workshop\content\2212330"
AI = os.path.join(os.path.dirname(__file__), "..", "..", "mods", "EnemyAI", "AIController.gd")
ai_src = open(AI, encoding="utf-8").read()
tmp = tempfile.mkdtemp()

def keys_of(src):
    m = re.search(r"func get_extra.*?(?=\nfunc |\Z)", src, re.S)
    return sorted(set(re.findall(r'"(\w+)"\s*:', m.group(0)))) if m else []

def text(name, data):
    if name.endswith(".gdc"):
        p = os.path.join(tmp, "x.gdc"); open(p, "wb").write(data)
        return gdc_decompile.dec(p)
    return data.decode("utf-8", "replace")

found = []  # (fonte, arquivo, chaves)
# vanilla: le o .pck direto (mesmo formato do pck_extract.py)
import struct
f = open(os.path.join(GAME, "YourOnlyMoveIsHUSTLE.pck"), "rb")
f.read(4 + 16 + 64); n = struct.unpack("<i", f.read(4))[0]; ents = []
for _ in range(n):
    ln = struct.unpack("<i", f.read(4))[0]; path = f.read(ln).rstrip(b"\0").decode()
    off, size = struct.unpack("<QQ", f.read(16)); f.read(16); ents.append((path, off, size))
for path, off, size in ents:
    if path.endswith("Extra.gdc") and "/characters/" in path:
        f.seek(off); found.append(("vanilla", path, keys_of(text(path, f.read(size)))))
for z in glob.glob(os.path.join(WORKSHOP, "*", "*.zip*")):
    try:
        zf = zipfile.ZipFile(z)
    except Exception:
        continue
    for nm in zf.namelist():
        if nm.endswith((".gd", ".gdc")) and "extra" in os.path.basename(nm).lower():
            k = keys_of(text(nm, zf.read(nm)))
            if k:
                found.append((os.path.basename(z), nm, k))
for src, path, ks in found:
    unused = [k for k in ks if not re.search(r"\b%s\b" % k, ai_src)]
    print(f"{src:28} {os.path.basename(path):28} usa {len(ks)-len(unused)}/{len(ks)}  sem uso: {' '.join(unused)}")
