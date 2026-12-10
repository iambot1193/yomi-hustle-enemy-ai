import json,sys,glob,os,statistics as st
from collections import Counter,defaultdict
d=sys.argv[1]; use=defaultdict(lambda:[Counter(),Counter()]); rs=defaultdict(lambda:[0,0,0]); rm=defaultdict(Counter); rc=defaultdict(Counter)
ms=[[],[]]; ext=[[0,0],[0,0]]; ob=defaultdict(lambda:[0,0]); swing=defaultdict(list)
for p in glob.glob(d+'/*-1'):
    b=json.load(open(p+'/batch.json'));
    h=b.get('holder') or (b.get('match')or{}).get('holder')
    if h is None:
        s=json.dumps(b); h=1 if 'holder_p1' in s else 2
    D=[json.loads(l) for l in open(p+'/events.jsonl',encoding='utf8') if '"ev":"decision"' in l]
    c=b.get('p1') or json.loads(open(p+'/result.jsonl').readline())['p1']
    for i,e in enumerate(D):
        k=0 if e['seat']==h else 1
        use[c][k][e['action']]+=1; ms[k].append(e['ms'])
        x=e.get('ext') or [0,0,0]; ext[k][0]+=1; ext[k][1]+=isinstance(x[0],str)
        ob[c][k]+=((e.get('sv') or {}).get('me') or {}).get('objs',0)>0
        if k==0:
            rs[c][0]+=1
            r=e.get('rsv')
            if r:
                rs[c][1]+=1; rm[c][r]+=1
                if e['action']==r: rs[c][2]+=1; rc[c][r]+=1
            # HP swing over next 3 own decisions
            n=[q for q in D[i+1:] if q['seat']==h][:3]
            if len(n)==3:
                me,op=h-1,2-h
                sw=(n[-1]['hp'][me]-e['hp'][me])-(n[-1]['hp'][op]-e['hp'][op])
                swing['chosen' if r and r==e['action'] else 'offered' if r else 'none'].append(sw)
for c in sorted(use):
    a,b=use[c]; na,nb=sum(a.values()),sum(b.values())
    print('\n',c,'dec',na,nb,'rsv fired %d chosen %d'%tuple(rs[c][1:]),'objs alive%% %.0f/%.0f'%(100*ob[c][0]/na,100*ob[c][1]/nb))
    print('  offered',rm[c].most_common(6),'chosen',rc[c].most_common(6))
    df=sorted(set(a)|set(b),key=lambda m:-abs(a[m]/na-b[m]/nb))[:8]
    print('  diff%',[(m,round(100*a[m]/na,1),round(100*b[m]/nb,1)) for m in df])
for k in (0,1):
    m=sorted(ms[k]); print('ms',['com','sem'][k],'med',st.median(m),'p95',m[int(.95*len(m))],'ext[0]>0',ext[k])
for k,v in swing.items(): print('swing3',k,len(v),round(st.mean(v),1),'+-',round(st.stdev(v)/len(v)**.5,1))
