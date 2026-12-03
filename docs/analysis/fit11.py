from lib import *
import collections, numpy as np
sel['Baby Horse 224']='Plateau Pony'
B2C={'Standardbred':9,'Plateau Pony':21,'Statehelm':29}
ST=['Temperament','Toughness','Ruggedness','Enthusiasm','Friendliness','Intelligence','Virility']
obs={'197':[75,49,82,94,100,51,85],'188':[0,43,70,63,79,32,55],'201':[0,40,63,54,83,29,62],'207':[28,4,3,36,42,2,15],'211':[20,12,15,40,40,0,39],
'218':[19,32,13,50,36,0,28],'220':[35,8,22,36,39,4,34],'221':[37,48,58,17,34,3,30],'224':[0,37,57,62,70,27,42],'210':[12,27,52,32,26,14,21],'215':[0,23,50,30,31,0,14]}
def pn(n,mode):
    g=H['Baby Horse '+n]; sw=B2C[sel['Baby Horse '+n]]; P=collections.Counter(); N=collections.Counter()
    for c in list(range(1,9))+[sw,sw+1,sw+2,sw+3]:
        for i,s in enumerate(g[c]):
            d=defs[coord(c,i)]
            if s=='x':
                es={'xdom':[(1,d['effectDominant'])],'xnone':[],'xhalf':[(.5,d['effectDominant']),(.5,d['effectRecessive'])],'xrec':[(1,d['effectRecessive'])]}[mode]
            else: es=[(1,d['effectDominant'] if s=='D' else d['effectRecessive'])]
            for w,e in es:
                if e!='None': (P if e[-1]=='+' else N)[e[:-1]]+=w
    return P,N
def rows(mode):
    R=[]
    for n,v in obs.items():
        P,N=pn(n,mode); b=sel['Baby Horse '+n]
        for s,val in zip(ST,v):
            cens= val>=100 or val<=0
            R.append(dict(n=n,b=b,s=s,P=P[s],N=N[s],y=val,cens=cens))
    return R
def fit(R,cols):
    F=[r for r in R if not r['cens']]
    A=np.column_stack([c(F) for c in cols]); y=np.array([r['y'] for r in F],float)
    c,*_=np.linalg.lstsq(A,y,rcond=None); p=A@c; return c,np.sqrt(np.mean((p-y)**2)),len(y),F,p
base=[ (lambda s: (lambda F: np.array([1.0 if r['s']==s else 0 for r in F])))(s) for s in ST]
net=lambda F: np.array([r['P']-r['N'] for r in F],float)
pos=lambda F: np.array([r['P'] for r in F],float)
neg=lambda F: np.array([-r['N'] for r in F],float)
for mode in ['xdom','xhalf','xnone','xrec']:
    R=rows(mode)
    c1,e1,n,_,_=fit(R,[net]+base); c2,e2,_,_,_=fit(R,[pos,neg]+base)
    print(f"{mode:5} n={n}  one-weight: {c1[0]:.2f}/gene rmse={e1:.1f} | split: +{c2[0]:.2f} / -{c2[1]:.2f} rmse={e2:.1f}")
R=rows('xdom')
bo=[(lambda b:(lambda F: np.array([1.0 if r['b']==b else 0 for r in F])))(b) for b in ['Plateau Pony','Statehelm']]
c,e,n,F,p=fit(R,[pos,neg]+base+bo)
print(f"\nsplit + breed offsets: +{c[0]:.2f} / -{c[1]:.2f} PP {c[-2]:+.1f} Statehelm {c[-1]:+.1f} rmse={e:.1f}")
c,e,n,F,p=fit(R,[pos,neg]+base)
print('bases:',', '.join(f"{s[:5]} {b:.0f}" for s,b in zip(ST,c[2:])))
res=collections.defaultdict(list)
for r,pp in zip(F,p): res[(r['b'],r['s'])].append(round(r['y']-pp))
print('residuals by breed x stat:')
for k,v in sorted(res.items()): print('  ',k,v)
print('censored:',[(r['n'],r['s'],r['y']) for r in R if r['cens']])
