"""Escada de dificuldade (§84): python analysis/levels_report.py out/<dir>. Holder = nivel maior."""
import json,glob,sys
from collections import defaultdict
R=defaultdict(list); er=defaultdict(lambda:[0,0])
for p in glob.glob(sys.argv[1]+"/*-*"):
    try: r=json.loads(open(p+"/result.jsonl").readline())
    except (OSError,ValueError): continue
    b=json.load(open(p+"/batch.json")); o=b["opts"]
    h=1 if o["seat1"]["difficulty"]>o["seat2"]["difficulty"] else 2
    hp=r["hp"]; R[b["variant"]].append((1 if r["winner"]==h else .5 if r["winner"]==0 else 0, hp["p%d"%h]-hp["p%d"%(3-h)], r["p1"]))
    for l in open(p+"/events.jsonl",encoding="utf8"):
        if '"ev":"decision"' in l:
            e=json.loads(l); k=o["seat%d"%e["seat"]]["difficulty"]; er[k][0]+=1; er[k][1]+=bool(e.get("err"))
for v,x in R.items():
    d=defaultdict(float)
    for w,_,c in x: d[c]+=w
    print(v,"maior venceu %g/%d"%(sum(w for w,_,_ in x),len(x)),"HP medio %+.0f"%(sum(q for _,q,_ in x)/len(x)),dict(d))
for k in sorted(er): print("dificuldade",k,"decisoes",er[k][0],"erros %.1f%%"%(100*er[k][1]/er[k][0]))
