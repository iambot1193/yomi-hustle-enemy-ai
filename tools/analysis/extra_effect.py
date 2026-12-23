"""Efeito de cada opcao do painel extra: compara a varredura com a opcao trocada
contra a de padroes (sweep.py --extra).

    python tools/analysis/extra_effect.py <sweep_dir> [-o saida.md]

Golpe "mudou" = acerto, dano ou duracao (ticks) diferente do padrao na mesma posicao.
Opcao sem nenhum golpe mudado = sem efeito visivel na varredura (pode depender de
objeto em campo, outro turno etc.).
"""
import argparse
import glob
import json
import os
import re
from collections import defaultdict

from kit_audit import char_of


def load(d):
    """{(char, xkey): {(move, pos): (hit, dmg, ticks)}}, crashes {(char, xkey): [move]}"""
    res, val = defaultdict(dict), {}
    for f in glob.glob(os.path.join(d, "*", "events.jsonl")):
        m = re.match(r"(.+)__x_(.+)-\d+$", os.path.basename(os.path.dirname(f)))
        if not m:
            continue
        key = (char_of(f), "" if m.group(2) == "padrao" else m.group(2))
        for line in open(f, encoding="utf-8", errors="replace"):
            try:
                e = json.loads(line)
            except ValueError:
                continue
            if e.get("ev") == "sweep_xvar":
                val[key] = e.get("val")
            if e.get("ev") == "sweep_ok" and not e.get("skip") and e.get("pos") not in ("data", "setup"):
                pos = e["pos"] + (" mira %d" % e["v"] if e.get("v") else "")
                res[key][(e["move"], pos)] = (bool(e.get("hit")), e.get("dmg", 0), e.get("ticks"))
    return res, val


def diff(base, var):
    out = []
    for k, v in var.items():
        b = base.get(k)
        if b is not None and b != v:
            out.append((k[0], k[1], b, v))
    return sorted(out)


def render(res, val, crashes):
    L = ["# Painel extra: efeito de cada opcao", "",
         "Varredura de todos os golpes visiveis (chao10, ar10) com 1 opcao trocada vs padroes.", "",
         "| Personagem | Opcao | Valor testado | Golpes mudados | Crash |", "|---|---|---|---|---|"]
    body = []
    for (ch, k) in sorted(res):
        if k == "":
            continue
        base = res.get((ch, ""), {})
        d = diff(base, res[(ch, k)])
        cr = crashes.get((ch, k), [])
        L.append("| %s | `%s` | %s | %d | %s |" % (ch, k, val.get((ch, k)), len({x[0] for x in d}), ", ".join(cr) or "-"))
        if d:
            body += ["", "## %s `%s`" % (ch, k), ""]
            body += ["- `%s` %s: padrao %s / trocado %s" % (m, p, "acerta %d dano %d t%s" % (b[0], b[1], b[2]),
                     "acerta %d dano %d t%s" % (v[0], v[1], v[2])) for m, p, b, v in d[:25]]
    return "\n".join(L + body) + "\n"


if __name__ == "__main__":
    assert diff({("A", "chao10"): (True, 10, 5)}, {("A", "chao10"): (False, 0, 5), ("B", "chao10"): (True, 1, 1)}) == \
        [("A", "chao10", (True, 10, 5), (False, 0, 5))]
    ap = argparse.ArgumentParser()
    ap.add_argument("sweep_dir")
    ap.add_argument("-o", default=None)
    a = ap.parse_args()
    res, val = load(a.sweep_dir)
    crashes = defaultdict(list)
    rel = os.path.join(a.sweep_dir, "relatorio.json")
    if os.path.exists(rel):
        for r in json.load(open(rel, encoding="utf-8")):
            for c in r.get("crashes", []):
                crashes[(r["char"], r.get("xkey") or "")].append(c["move"])
    out = a.o or os.path.join(a.sweep_dir, "painel_extra.md")
    open(out, "w", encoding="utf-8").write(render(res, val, crashes))
    print(out)
