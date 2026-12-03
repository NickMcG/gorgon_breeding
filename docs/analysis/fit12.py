exec(open('fit11.py').read().split("for mode in")[0])
R=rows('xdom')
BR=['Standardbred','Plateau Pony','Statehelm']
bb=[(lambda b,s:(lambda F: np.array([1.0 if (r['b']==b and r['s']==s) else 0 for r in F])))(b,s) for b in BR for s in ST]
F=[r for r in R if not r['cens']]
# drop breed-stat columns with no data
bb=[f for f in bb if f(F).sum()>0]
for name,cols in [('one weight',[net]),('split',[pos,neg])]:
    c,e,n,F,p=fit(R,cols+bb)
    k=len(cols)
    print(f"{name}: weights {np.round(c[:k],2)} rmse={e:.1f} params={len(c)} n={n}")
c,e,n,F,p=fit(R,[pos,neg]+bb)
names=[(b,s) for b in BR for s in ST if any(r['b']==b and r['s']==s for r in F)]
tab=collections.defaultdict(dict)
for (b,s),v in zip(names,c[2:]): tab[b][s]=round(v)
for b in BR: print(f"  base {b:13}", tab[b])
# check censored predictions
for r in R:
    if r['cens']:
        idx=names.index((r['b'],r['s'])) if (r['b'],r['s']) in names else None
        pr = c[0]*r['P']-c[1]*r['N'] + (c[2+idx] if idx is not None else float('nan'))
        print(f"  censored {r['n']} {r['s']}: shown {r['y']}, predicted {pr:.0f}")
worst=sorted(zip(np.abs(p-np.array([r['y'] for r in F])),[(r['n'],r['s'],r['y']) for r in F],p),key=lambda t:-t[0])[:4]
for w in worst: print('  worst',w[1],'pred',round(w[2]))
