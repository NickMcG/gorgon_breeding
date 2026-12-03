exec(open('fit12.py').read().split("for name,cols")[0])
c,e,n,F,p=fit(R,[pos,neg]+bb)
names=[(b,s) for b in BR for s in ST if any(r['b']==b and r['s']==s for r in F)]
base={k:v for k,v in zip(names,c[2:])}
wild={'Wild Horse Female 02B1':[23,12,2,40,43,0,38],'Wild Horse St Female':[25,26,19,13,26,0,14],'Wild Horse Cl Female':[37,32,27,31,35,0,15],'Wild Horse Bl Male':[18,37,2,61,24,8,18]}
B2C.update({'Calico':45,'Blanketed':33})
def pnw(name):
    g=H[name]; sw=B2C[sel[name]]; P=collections.Counter(); N=collections.Counter()
    for ch in list(range(1,9))+[sw,sw+1,sw+2,sw+3]:
        for i,s in enumerate(g[ch]):
            d=defs[coord(ch,i)]; e=d['effectDominant'] if s in 'Dx' else d['effectRecessive']
            if e!='None': (P if e[-1]=='+' else N)[e[:-1]]+=1
    return P,N
print('Out-of-sample predictions (model fitted on 11 horses):')
errs=[]
for nm in ['Wild Horse Female 02B1','Wild Horse St Female']:
    P,N=pnw(nm); b=sel[nm]; out=[]
    for s,v in zip(ST,wild[nm]):
        pr=min(100,max(0,c[0]*P[s]-c[1]*N[s]+base[(b,s)]))
        out.append(f"{s[:5]} {v}/{pr:.0f}")
        if 0<v<100: errs.append(v-pr)
    print(f"  {nm} ({b}): "+', '.join(out))
print(f"  typical out-of-sample error: {np.sqrt(np.mean(np.square(errs))):.1f}")
# refit with all 15 (wild added as rows)
for nm,v in wild.items():
    P,N=pnw(nm); b=sel[nm]
    for s,val in zip(ST,v): R.append(dict(n=nm,b=b,s=s,P=P[s],N=N[s],y=val,cens=val<=0 or val>=100))
BR2=BR+['Calico','Blanketed']
F=[r for r in R if not r['cens']]
bb2=[(lambda b,s:(lambda F: np.array([1.0 if (r['b']==b and r['s']==s) else 0 for r in F])))(b,s) for b in BR2 for s in ST]
bb2=[f for f in bb2 if f(F).sum()>0]
for name,cols in [('one weight',[net]),('split',[pos,neg])]:
    c2,e2,n2,F2,p2=fit(R,cols+bb2); print(f"refit 15 horses {name}: weights {np.round(c2[:len(cols)],2)} rmse={e2:.1f} n={n2}")
# Calico/Blanketed bases (single horse each -> exact)
c2,e2,n2,F2,p2=fit(R,[pos,neg]+bb2)
names2=[(b,s) for b in BR2 for s in ST if any(r['b']==b and r['s']==s for r in F2)]
tab=collections.defaultdict(dict)
for (b,s),v in zip(names2,c2[2:]): tab[b][s]=round(v)
for b in BR2: print(f"  base {b:13}",tab[b])
