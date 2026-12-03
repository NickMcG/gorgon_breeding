from lib import *
import itertools, collections
sel['Baby Horse 224']='Plateau Pony'
data={}
for r in csv.DictReader(open(S+'selector_combos.csv')):
    if r['notes'] in('???',''): continue
    data[r['example_name']]=(r['notes'],{b:r[b] for b in BREEDS.values()})
for n,g in H.items(): data[n]=(sel[n],{b:g[c] for c,b in BREEDS.items()})
print('labelled horses',len(data))
rules={'2D+x':lambda s:2*s.count('D')+s.count('x'),'D+x':lambda s:s.count('D')+s.count('x'),'D only':lambda s:s.count('D')}
def score(f,s):
    if '?' in s:
        known=s.replace('?','')
        return (f(known), f(known)+ (2 if f('D')==2 else 1)*s.count('?'))  # (min,max)
    v=f(s); return (v,v)
for rn,f in rules.items():
    mx=f('D'*20)
    for T in range(1,mx+1):
        # shown b must have max>=T ; precedence: other a with min>=T must come after b ; contradiction if shown max<T
        ok=True; edges=set()
        for n,(b,sw) in data.items():
            sc={k:score(f,v) for k,v in sw.items()}
            if sc[b][1]<T: ok=False;break
            for a,(lo,hi) in sc.items():
                if a!=b and lo>=T: edges.add((b,a))
        if not ok: continue
        # check acyclic
        G=collections.defaultdict(set)
        for a,b in edges: G[a].add(b)
        seen={};cyc=False
        def dfs(u):
            global cyc
            seen[u]=1
            for v in G[u]:
                if seen.get(v)==1: cyc=True
                elif v not in seen: dfs(v)
            seen[u]=2
        for u in list(G):
            if u not in seen: dfs(u)
        if not cyc:
            print(f'{rn} threshold {T}: consistent; required orderings {sorted(edges)}')
print()
f=rules['2D+x']
lows=sorted((score(f,sw[b])[1],n,b) for n,(b,sw) in data.items())[:6]
print('lowest shown-breed scores:',lows)
for T in (10,12,14,16,17):
    edges=collections.Counter()
    for n,(b,sw) in data.items():
        sc={k:score(f,v) for k,v in sw.items()}
        if sc[b][1]<T: continue
        for a,(lo,hi) in sc.items():
            if a!=b and lo>=T: edges[(b,a)]+=1
    both=[(e,edges[e],edges[(e[1],e[0])]) for e in edges if (e[1],e[0]) in edges and e[0]<e[1]]
    print('T',T,'conflicting pairs (b before a count, a before b count):',both)
