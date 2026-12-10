"""§65 alarme: quanto cada personagem usou de cada chave do painel extra no lote.
Comparar com tools/dump/extra_audit.py (chaves que o painel oferece): o que nao aparece aqui nunca foi usado.
uso: python extra_report.py <out_dir> [...]
"""
import json, os, sys, glob
from collections import defaultdict, Counter

use = defaultdict(Counter); dec = Counter()
for out in sys.argv[1:]:
    for d in glob.glob(os.path.join(out, "*", "")):
        rp = os.path.join(d, "result.jsonl")
        if not os.path.exists(rp):
            continue
        r = [json.loads(l) for l in open(rp) if l.strip()][-1]
        for l in open(os.path.join(d, "events.jsonl")):
            e = json.loads(l)
            if e.get("ev") == "decision" and "ex" in e:
                ch = r["p%d" % e["seat"]]
                dec[ch] += 1
                for k in e["ex"]:
                    use[ch][k] += 1
for ch in sorted(dec):
    print(f"{ch:10} {dec[ch]:5} decisoes | " + (" ".join(f"{k}={v}" for k, v in use[ch].most_common()) or "nenhuma chave extra"))
