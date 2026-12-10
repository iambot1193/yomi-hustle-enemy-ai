"""A/A de reprodutibilidade (§77): a mesma fila rodada 2x tem que dar a mesma luta.
uso: python aa_check.py <out_A> <out_B>
Casa partidas por (p1, p2, semente, variante, holder). Iguais = mesmo vencedor, tick e HP.
Nas diferentes, mostra a 1a decisao em que a acao muda (assento, tick, acao A x B).
Fase 2 (§79): com B = mesma fila com a opcao no holder, conta as decisoes do holder ate a
1a mudanca -> taxa de mudanca por decisao (MLE geometrica; mudanca so de data/direcao
aparece na decisao seguinte, entao a taxa sai um pouco subestimada).
"""
import json
import os
import sys


def load(d):
    s = json.load(open(os.path.join(d, "summary.json"), encoding="utf-8"))
    out = {}
    for r in s["runs"]:
        if r["outcome"] != "ok":
            continue
        cfg = json.load(open(os.path.join(d, r["match_id"], "batch.json"), encoding="utf-8"))
        key = (r["p1"], r["p2"], cfg["opts"].get("seed"), r.get("variant"), r.get("holder"))
        decs = []
        for l in open(os.path.join(d, r["match_id"], "events.jsonl"), encoding="utf-8"):
            try:
                e = json.loads(l)
            except ValueError:
                continue
            if e.get("ev") == "decision":
                decs.append((e["t"], e["seat"], e["action"]))
        res = r["result"]
        out[key] = ((res["winner"], res["tick"], res["hp"]["p1"], res["hp"]["p2"]), decs)
    return out


a, b = load(sys.argv[1]), load(sys.argv[2])
same = diff = ev = tot = 0
for k in sorted(set(a) & set(b), key=str):
    (ra, da), (rb_, db) = a[k], b[k]
    first = next((i for i, (x, y) in enumerate(zip(da, db)) if x != y), None)
    if k[4]:
        tot += sum(1 for d in (da if first is None else da[:first + 1]) if d[1] == k[4])
        ev += first is not None
    if ra == rb_:
        same += 1
        continue
    diff += 1
    where = "decisoes iguais ate o fim de uma delas" if first is None else \
        "1a diferenca na decisao %d: A %s x B %s" % (first, da[first], db[first])
    print("DIFERENTE", k, "A", ra, "B", rb_, "|", where)
n = same + diff
print("pares comparados %d: iguais %d (%.0f%%), diferentes %d; so em A %d, so em B %d" % (
    n, same, 100.0 * same / max(1, n), diff, len(set(a) - set(b)), len(set(b) - set(a))))
if tot:
    print("Fase 2: %d mudancas em %d decisoes do holder ate a 1a mudanca -> %.1f%% por decisao" % (ev, tot, 100.0 * ev / tot))
