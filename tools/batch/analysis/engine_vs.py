"""v4 x crua (§85): python analysis/engine_vs.py out/<dir> [...]: tempo, sims, vms, fase de luta e movimento por motor."""
import json,glob,sys
from collections import defaultdict
MOVE=("Jump","DoubleJump","SuperJump","AirDash","AirDash2","AirDashForward","Dash","DashForward","Step","FastTeleport","Liftoff")
def q(x,f): x=sorted(x); return x[min(len(x)-1,int(f*len(x)))]
for d in sys.argv[1:]:
    X=defaultdict(lambda:defaultdict(list)); print("==",d)
    for p in glob.glob(d+"/*-*"):
        o=json.load(open(p+"/batch.json"))["opts"]
        for l in open(p+"/events.jsonl",encoding="utf8"):
            if '"ev":"decision"' not in l: continue
            e=json.loads(l); k=X[o["seat%d"%e["seat"]]["engine"]]; sv=e.get("sv")
            k["ms"].append(e["ms"]); k["sims"].append(e.get("sims") or 0); k["vms"].append(e.get("vms") or 0)
            if sv:
                c="apanha" if sv["op"]["combo"]>0 else "bate" if sv["me"]["combo"]>0 else "neutro"
                k[c].append(e["action"])
    for n,k in X.items():
        N=len(k["ms"]); print(n,N,"ms med/p95/max",q(k["ms"],.5),q(k["ms"],.95),max(k["ms"]),">3s %.0f%%"%(100*sum(m>3000 for m in k["ms"])/N),"sims med/p90",q(k["sims"],.5),q(k["sims"],.9),"vms med/p90",q(k["vms"],.5),q(k["vms"],.9))
        for c in ("neutro","bate","apanha"):
            a=k[c]; print("   ",c,"%.1f%%"%(100*len(a)/N),"mover/pular %.1f%%"%(100*sum(m in MOVE for m in a)/max(1,len(a))),"Jump %.1f%%"%(100*a.count("Jump")/max(1,len(a))))
