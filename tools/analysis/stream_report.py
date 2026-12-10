"""Modo stream por partida: espera, pausas, duracao do show, HP replay == filho. Uso: stream_report.py <out_dir>"""
import json, sys, glob, os
rows = []
for d in sorted(glob.glob(os.path.join(sys.argv[1], "*", ""))):
    ev = {}
    if not os.path.exists(d + "events.jsonl"):
        print(os.path.basename(d[:-1]), "sem events (crash antes do match_start)"); rows.append((False, 0, 0, 0)); continue
    for l in open(d + "events.jsonl", encoding="utf-8"):
        e = json.loads(l); ev[e["ev"]] = e
    b = json.load(open(d + "batch.json"))
    c = None
    if os.path.exists(d + "child_result.jsonl"):
        c = json.loads(open(d + "child_result.jsonl").read().splitlines()[-1])
    p, se, re_ = ev.get("stream_play"), ev.get("stream_end", {}), ev.get("replay_end")
    ok = bool(p and re_ and c and re_["hp"] == [c["hp"]["p1"], c["hp"]["p2"]])
    rows.append((ok, p and p["wait_ms"] / 1000, se.get("holds"), se.get("hold_ms", 0) / 1000))
    print(f"{os.path.basename(d[:-1]):5} {b['p1']:>7} x {b['p2']:<7} ok={ok} espera={p and p['wait_ms']/1000:.1f}s pausas={se.get('holds')} ({se.get('hold_ms',0)/1000:.1f}s) show={(re_['ms']-p['ms'])/1000 if p and re_ else 0:.1f}s")
oks = [r for r in rows if r[0]]
w = sorted(r[1] for r in oks)
print(f"TOTAL {len(oks)}/{len(rows)} ok | espera med {w[len(w)//2] if w else 0:.1f}s max {max(w) if w else 0:.1f}s | lutas com pausa {sum(1 for r in oks if r[2])} | pausa total {sum(r[3] for r in oks):.1f}s")
