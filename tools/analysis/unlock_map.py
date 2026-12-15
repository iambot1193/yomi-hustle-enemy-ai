"""Mapa de desbloqueio: o que cada golpe "recurso proprio" exige, lido do is_usable.

    python tools/analysis/unlock_map.py <dump_dir> <sweep_dir> [chain_dir ...] -o unlock.json

Pendente = kit_audit (recurso ou postura). Fonte do script: zip do personagem na
Workshop (o que contem mais scripts dele) ou .pck do jogo (decompilado).
Le condicoes `host.X op valor`, `host.X`, `not host.X` / `!host.X` e devolve
{personagem: {golpe: {var: valor}}}; postura vai como {} (o jogo resolve:
stance = allowed_stances[0]). Uso: sweep.py --unlock unlock.json.
So ferramenta de teste: a IA nao usa isto (ai_must_be_generic).
"""
import argparse
import glob
import json
import os
import re
import subprocess
import sys
import tempfile
import zipfile
from collections import defaultdict

sys.path.insert(0, os.path.dirname(__file__))
import kit_audit as ka  # noqa: E402

WORKSHOP = r"D:\Steam\steamapps\workshop\content\2212330"
DUMP = os.path.join(os.path.dirname(__file__), "..", "dump")
OPS = r"(==|>=|<=|>|<|!=)"


def char_zip(scripts):
    best, n = None, 0
    for z in glob.glob(os.path.join(WORKSHOP, "*", "*.zip")):
        try:
            names = {os.path.basename(x) for x in zipfile.ZipFile(z).namelist()}
        except zipfile.BadZipFile:
            continue
        k = len(scripts & names)
        if k > n:
            best, n = z, k
    return best if n >= 3 else None


def source(zf, script, tmp):
    if zf:
        zz = zipfile.ZipFile(zf)
        for x in zz.namelist():
            if os.path.basename(x) == script:
                return zz.read(x).decode("utf-8", "replace")
    # vanilla: .pck -> decompilado (pck_extract ja devolve .gd legivel)
    out = subprocess.run([sys.executable, os.path.join(DUMP, "pck_extract.py"), "/" + script, tmp],
                         capture_output=True, text=True).stdout
    for f in glob.glob(os.path.join(tmp, "*" + script.replace("/", "__"))):
        return open(f, encoding="utf-8", errors="replace").read()
    return None


def is_usable_body(src, move):
    m = re.search(r"^func is_usable\(\):\n((?:[ \t]+.*\n|\s*\n)*)", src, re.M)
    if not m:
        return ""
    body = m.group(1)
    # Transform: `if name == "Transform2":` por golpe -- fica so o bloco do golpe
    blocks = re.split(r'\n\s*if name == "', "\n" + body)
    for b in blocks[1:]:
        if b.startswith(move + '"'):
            return b
    return body


def value(op, v):
    if v in ("true", "false"):
        b = v == "true"
        return b if op == "==" else (not b if op == "!=" else None)
    try:
        n = float(v)
    except ValueError:
        return None
    n = int(n) if n == int(n) else n
    return {"==": n, ">=": n, "<=": n, ">": n + 1, "<": max(0, n - 1)}.get(op)


def conditions(body):
    out = {}
    for m in re.finditer(r"host\.(\w+)\s*" + OPS + r"\s*([\w.\-]+)", body):
        v = value(m.group(2), m.group(3))
        if v is not None:
            out[m.group(1)] = v
    for m in re.finditer(r"(not\s+|!)host\.(\w+)\b(?!\s*[(=<>!.])", body):
        out.setdefault(m.group(2), False)
    for m in re.finditer(r"(?<![!\w])host\.(\w+)\b(?!\s*[(=<>!.])", body):
        if not re.search(r"(not\s+|!)host\." + m.group(1) + r"\b", body):
            out.setdefault(m.group(1), True)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dump_dir")
    ap.add_argument("sweep_dir")
    ap.add_argument("chain_dir", nargs="*")
    ap.add_argument("-o", required=True)
    a = ap.parse_args()
    dumps, tested, un = ka.load_dumps(a.dump_dir), ka.load_tested(a.sweep_dir), ka.load_unusable(a.sweep_dir)
    chained = defaultdict(dict)
    for cd in a.chain_dir:
        for ch, mv in ka.load_tested(cd, chain=True).items():
            chained[ch].update(mv)
    tmp = tempfile.mkdtemp()
    res, empty = {}, []
    for ch, d in sorted(dumps.items()):
        rows, _ = ka.audit(d, tested.get(ch, {}), chained.get(ch, {}), un.get(ch, ()))
        rows = [r for r in rows if r[2].startswith(("recurso", "postura"))]
        if not rows:
            continue
        zf = char_zip({s["script"] for s in d["states"].values() if s.get("script")})
        res[ch] = {}
        for r in rows:
            if r[2].startswith("postura"):
                res[ch][r[0]] = {}
                continue
            src = source(zf, d["states"][r[0]]["script"], tmp)
            c = conditions(is_usable_body(src, r[0])) if src else {}
            res[ch][r[0]] = c
            if not c:
                empty.append("%s/%s" % (ch, r[0]))
    json.dump(res, open(a.o, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    print(a.o, sum(len(v) for v in res.values()), "golpes;", len(empty), "sem condicao lida:", ", ".join(empty))


def _selftest():
    b = 'func is_usable():\n\treturn .is_usable() and host.Magic >= 50 and host.child and !host.Fists\n'
    assert conditions(is_usable_body(b, "X")) == {"Magic": 50, "child": True, "Fists": False}, conditions(is_usable_body(b, "X"))
    t = 'func is_usable():\n\tif name == "T":\n\t\treturn host.Brave and host.Install == false\n\tif name == "T2":\n\t\treturn host.Pat\n'
    assert conditions(is_usable_body(t, "T2")) == {"Pat": True}
    assert conditions(is_usable_body(t, "T")) == {"Brave": True, "Install": False}
    assert conditions("host.charge == 5 and not host.Crystal") == {"charge": 5, "Crystal": False}


if __name__ == "__main__":
    _selftest()
    main()
