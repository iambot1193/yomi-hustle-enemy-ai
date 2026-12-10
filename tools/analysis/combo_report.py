"""Combo por variante: tamanho medio/maximo de sequencia (combo_count do decisor). Uso: combo_report.py <out_dir>"""
import json, sys, glob, os, statistics as st
by = {}
for d in glob.glob(os.path.join(sys.argv[1], "*", "")):
    try:
        var = json.load(open(d + "batch.json")).get("variant", "?")
    except Exception:
        continue
    ev = [json.loads(l) for l in open(d + "events.jsonl", encoding="utf-8") if '"decision"' in l]
    peaks, cur = [], {}
    for e in ev:
        c, s = e.get("combo", 0), e["seat"]
        if c > 0:
            cur[s] = max(cur.get(s, 0), c)
        elif cur.get(s):
            peaks.append(cur.pop(s))
    peaks += [v for v in cur.values() if v]
    r = by.setdefault(var, {"peaks": [], "dec": 0, "incombo": 0})
    r["peaks"] += peaks
    r["dec"] += len(ev)
    r["incombo"] += sum(1 for e in ev if e.get("combo", 0) > 0)
for v, r in sorted(by.items()):
    p = r["peaks"] or [0]
    print(f"{v}: combos={len(r['peaks'])} medio={st.mean(p):.2f} max={max(p)} p90={sorted(p)[int(.9*(len(p)-1))]} decisoes_combando={100*r['incombo']/max(1,r['dec']):.0f}%")
