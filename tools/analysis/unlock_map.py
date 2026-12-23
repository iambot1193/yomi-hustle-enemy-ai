"""Mapa de desbloqueio: o que cada golpe "recurso proprio" exige, lido do is_usable.

    python tools/analysis/unlock_map.py <dump_dir> <sweep_dir> [chain_dir ...] -o unlock.json

Pendente = kit_audit (recurso ou postura). Fonte do script: o zip da Workshop que tem o
caminho gravado no kit_dump (build 138+) ou o .pck do jogo (decompilado); segue o extends.
Le condicoes `host.X op valor`, `host.X`, `not host.X` / `!host.X` e devolve
{personagem: {golpe: {var: valor | ["min"|"max", n]}}}; postura vai como {} (o jogo resolve:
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


NEG = {"==": "!=", "!=": "==", "<": ">=", ">=": "<", ">": "<=", "<=": ">"}
VAR = r"(not\s+|!)?\bhost\.(\w+)\b(?!\s*[(.])(?:\s*" + OPS + r"\s*([\w.\-]+))?"


def workshop():
    """{caminho res:// do script: zip}. Pelo caminho inteiro: todo personagem copia estado do
    vanilla (Grab.gd, Jump.gd), e pelo nome curto o Archangel caia no zip do Simon."""
    out = {}
    for z in glob.glob(os.path.join(WORKSHOP, "*", "*.zip")):
        try:
            out.update({"res://" + x: z for x in zipfile.ZipFile(z).namelist() if x.endswith(".gd")})
        except zipfile.BadZipFile:
            pass
    return out


def source(path, zips, tmp):
    if path in zips:
        s = zipfile.ZipFile(zips[path]).read(path[len("res://"):]).decode("utf-8", "replace")
        return s.replace("\r\n", "\n") + "\n"
    # vanilla: .pck -> decompilado (pck_extract ja devolve .gd legivel)
    f = os.path.join(tmp, path[len("res://"):].replace("/", "__"))
    if not os.listdir(tmp):  # ~1 s por chamada: extrai os scripts de personagem todos de uma vez
        subprocess.run([sys.executable, os.path.join(DUMP, "pck_extract.py"), "res://characters/", tmp], capture_output=True)
    return open(f, encoding="utf-8", errors="replace").read().replace("\r\n", "\n") + "\n" if os.path.exists(f) else ""


def is_usable_body(src):
    m = re.search(r"^func is_usable\(\).*:\n((?:[ \t]+.*\n|\s*\n)*)", src, re.M)
    return m.group(1) if m else ""


def value(op, v):
    if v in ("true", "false"):
        b = v == "true"
        return b if op == "==" else (not b if op == "!=" else None)
    if v.startswith("host."):  # outra var do lutador: o jogo le o valor dela na hora
        return {">=": ["min", v[5:]], "<=": ["max", v[5:]]}.get(op)
    try:
        n = float(v)
    except ValueError:
        return None
    n = int(n) if n == int(n) else n
    # "pelo menos"/"no maximo" vai marcado: supers_available >= 1 nao pode baixar a barra cheia
    return {"==": n, ">=": ["min", n], ">": ["min", n + 1], "<=": ["max", n], "<": ["max", n - 1]}.get(op)


def conditions(body, move=""):
    """{var: valor que libera o golpe}. Em `if ...: return false` vale o contrario; bloco ou
    linha com `name == "Outro"` e de outro golpe."""
    out, skip = {}, None
    lines = [l.split("#")[0].rstrip().expandtabs(4) for l in body.split("\n")]
    lines = [l for l in lines if l.strip()]
    for i, l in enumerate(lines):
        ind = len(l) - len(l.lstrip())
        if skip is not None and ind > skip:
            continue
        skip = None
        names = re.findall(r'\bname\s*==\s*"([^"]*)"', l)
        if names and move not in names:
            skip = ind
            continue
        no = re.match(r"\s*(?:el)?if\b.*:\s*(return false)?$", l)
        no = bool(no and (no.group(1) or lines[i + 1:i + 2] and lines[i + 1].strip() == "return false"))
        for neg, var, op, v in re.findall(VAR, l):
            got = value(NEG[op] if no else op, v) if op else bool(neg) == no
            if got is not None:
                out[var] = got
    return out


def unlock(path, move, zips, tmp):
    """Condicoes do script e dos pais (extends "res://..."), enquanto um chama o outro."""
    out = {}
    while path:
        src = source(path, zips, tmp)
        body = is_usable_body(src)
        out = {**conditions(body, move), **out}
        if body and ".is_usable()" not in re.sub(r"\w\.is_usable\(\)", "", body):
            break
        m = re.search(r'^extends\s+"(res://[^"]+)"', src, re.M)
        path = m and m.group(1)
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
    tmp, zips = tempfile.mkdtemp(), workshop()
    res, empty = {}, []
    for ch, d in sorted(dumps.items()):
        rows, _ = ka.audit(d, tested.get(ch, {}), chained.get(ch, {}), un.get(ch, ()))
        rows = [r for r in rows if r[2].startswith(("recurso", "postura"))]
        if not rows:
            continue
        res[ch] = {}
        for r in rows:
            if r[2].startswith("postura"):
                res[ch][r[0]] = {}
                continue
            c = unlock(d["states"][r[0]]["script"], r[0], zips, tmp)
            res[ch][r[0]] = c
            if not c:
                empty.append("%s/%s" % (ch, r[0]))
    json.dump(res, open(a.o, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    print(a.o, sum(len(v) for v in res.values()), "golpes;", len(empty), "sem condicao lida:", ", ".join(empty))


def _selftest():
    b = 'func is_usable():\n\treturn .is_usable() and host.Magic >= 50 and host.child and !host.Fists\n'
    assert conditions(is_usable_body(b)) == {"Magic": ["min", 50], "child": True, "Fists": False}, conditions(is_usable_body(b))
    t = 'func is_usable():\n\tif name == "T":\n\t\treturn host.Brave and host.Install == false\n\tif name == "T2" or name == "T3":\n\t\treturn host.Pat\n'
    assert conditions(is_usable_body(t), "T3") == {"Pat": True}
    assert conditions(is_usable_body(t), "T") == {"Brave": True, "Install": False}
    assert conditions("host.charge == 5 and not host.Crystal") == {"charge": 5, "Crystal": False}
    n = '\tif name=="Z" and host.leaves<3:return false\n\tif name == "P" and host.form == 2:\n\t\treturn false\n\tif host.stun:\n\t\treturn false\n\treturn .is_usable()\n'
    assert conditions(n, "Z") == {"leaves": ["min", 3], "stun": False}, conditions(n, "Z")
    v = "if host.energy >= host.max_energy and host.ST < 0:\n    return .is_usable()"
    assert conditions(v) == {"energy": ["min", "max_energy"], "ST": ["max", -1]}, conditions(v)
    assert conditions("return host.eyes.size() == 0 and host.last() and host.Orbit != null") == {}


if __name__ == "__main__":
    _selftest()
    main()
