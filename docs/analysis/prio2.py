exec(open('prio.py').read().split("for rn,f in rules.items():")[0])
import itertools
main=['Standardbred','Plateau Pony','Statehelm','Blanketed','Calico']
for rn,f in rules.items():
    sols=[]
    for order in itertools.permutations(main):
        lo={b:0 for b in main}; hi={b:10**9 for b in main}  # need lo < T <= hi  (T<=hi means hi is min shown score; lo is max blocked score)
        for n,(b,sw) in data.items():
            sc={k:score(f,v) for k,v in sw.items()}
            hi[b]=min(hi[b],sc[b][0])
            for a in order[:order.index(b)]:
                if '?' in sw[a]: continue
                lo[a]=max(lo[a],sc[a][1])
        if all(lo[b]<hi[b] for b in main):
            sols.append((order,{b[:5]:f'{lo[b]+1}-{hi[b]}' if hi[b]<10**9 else f'>{lo[b]}' for b in main}))
    print(rn,'consistent orders:',len(sols))
    for s in sols[:8]: print('  ',' > '.join(x[:5] for x in s[0]),' thresholds',s[1])
