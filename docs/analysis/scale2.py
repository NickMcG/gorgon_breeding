from lib import *
sel['Baby Horse 224']='Plateau Pony'
B2C={b:c for c,b in BREEDS.items()}
def share(s): return sum({'D':1,'x':1,'R':0}[ch] for ch in s)/len(s)  # x as dominant
rows=[]
for n,g in H.items():
    b=sel[n]; sw=B2C[b]
    u=share(g[3]); br=share(g[sw+3][:28])
    rows.append((b,n,u,br,br-u))
rows.sort()
print(f"{'breed':13} {'horse':24} CR3  breed-scale  diff   (share dominant-expressing, x=dominant)")
for b,n,u,br,d in rows: print(f"{b:13} {n:24} {u:.2f}   {br:.2f}       {d:+.2f}")
# also: genes in scale regions per breed definition - any difference in number/effects?
import collections
for b in ['Standardbred','Plateau Pony','Statehelm']:
    c=B2C[b]+3; app=collections.Counter(defs[coord(c,i)]['appearance'] for i in range(42))
    print(b,'CR',c,dict(app))
