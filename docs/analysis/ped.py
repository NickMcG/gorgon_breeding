from lib import *
A={'D':{'D'},'R':{'R'},'x':{'D','R'}}
def ok(cs,p,q):
    if '?' in (cs,p,q): return True
    if cs=='D': return 'D' in A[p] and 'D' in A[q]
    if cs=='R': return 'R' in A[p] and 'R' in A[q]
    return ('D' in A[p] and 'R' in A[q]) or ('R' in A[p] and 'D' in A[q])
names=list(H)
num=lambda n: int(n.split()[-1]) if n.startswith('Baby') else 0
for child in names:
    if not child.startswith('Baby'): continue
    res=[]
    for i,p in enumerate(names):
        for q in names[i+1:]:
            if child in (p,q): continue
            if num(p)>=num(child) and p.startswith('Baby'): continue
            if num(q)>=num(child) and q.startswith('Baby'): continue
            if sex[p]==sex[q]: continue
            bad=sum(1 for c,j,s in flat(H[child]) if not ok(s,H[p][c][j],H[q][c][j]))
            res.append((bad,p,q))
    res.sort()
    print(child, '->', res[:3])
