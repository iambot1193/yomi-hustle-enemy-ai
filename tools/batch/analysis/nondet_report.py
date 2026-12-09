# §58 teste 4: copy_check com vanilla != vanilla (a mesma simulacao dando nota diferente).
# Procura padrao por personagem, objeto, golpe, golpe previsto do oponente, fase da partida e tamanho da diferenca.
import json, sys, glob, os, statistics as st
from collections import Counter
run = sys.argv[1]
chk = []
for d in sorted(glob.glob(os.path.join(run, "*", ""))):
    cfg = json.load(open(os.path.join(d, "batch.json"), encoding="utf-8"))
    for line in open(os.path.join(d, "events.jsonl"), encoding="utf-8"):
        if '"copy_check"' not in line:
            continue
        e = json.loads(line)
        e["me"] = cfg["p%d" % e["seat"]]; e["foe"] = cfg["p%d" % (3 - e["seat"])]
        e["match"] = os.path.basename(os.path.dirname(d))
        chk.append(e)
bad = [e for e in chk if e["v1"] != e["v2"]]
print("copy_check", len(chk), "| v1 != v2:", len(bad), "(%.2f%%)" % (100 * len(bad) / max(len(chk), 1)))
if not bad:
    sys.exit()
def rate(key):
    tot = Counter(key(e) for e in chk); b = Counter(key(e) for e in bad)
    return sorted(((k, b[k], tot[k], round(100 * b[k] / tot[k], 2)) for k in b), key=lambda x: -x[1])[:8]
print("por personagem (meu):", rate(lambda e: e["me"]))
print("por golpe:", rate(lambda e: e["action"]))
print("por golpe do oponente:", rate(lambda e: e["opp"]))
print("por objeto:", rate(lambda e: ",".join(sorted(set(e["objs"])))))
print("por partida:", rate(lambda e: e["match"]))
print("por terco da partida (tick//1000):", rate(lambda e: e["t"] // 1000))
diffs = [abs(e["v1"] - e["v2"]) for e in bad]
print("tamanho |v1-v2|: med", st.median(diffs), "max", max(diffs))
# o 3o valor (fast) bate com qual? 3 valores distintos = ruido continuo; fast==v1 ou ==v2 = 2 estados
print("fast==v1", sum(e["fast"] == e["v1"] for e in bad), "fast==v2", sum(e["fast"] == e["v2"] for e in bad),
      "nenhum", sum(e["fast"] not in (e["v1"], e["v2"]) for e in bad))
# vizinhanca: o v1 != v2 vem logo depois de outro copy_check na mesma decisao? (estado vazando entre sims)
print("exemplos:", [(e["match"], e["t"], e["action"], e["opp"], e["v1"], e["v2"], e["fast"]) for e in bad[:6]])
