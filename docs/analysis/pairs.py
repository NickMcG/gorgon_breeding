from lib import *
import numpy as np, collections
rng=np.random.default_rng(7)
sex['Baby Horse 224']='male'
males=[n for n in H if sex.get(n,'').lower().startswith('m')]; females=[n for n in H if sex.get(n,'').lower().startswith('f')]
ST=['Temperament','Toughness','Ruggedness','Enthusiasm','Friendliness','Intelligence','Virility']
BASE={'Temperament':20,'Toughness':21,'Ruggedness':12,'Enthusiasm':40,'Friendliness':38,'Intelligence':5,'Virility':17}
WP,WN=4.13,3.31
pos=[(c,i) for c in sorted(H[males[0]]) for i in range(len(H[males[0]][c]))]
idx={p:k for k,p in enumerate(pos)}
def arr(n): return np.array([{'D':2,'x':1,'R':0}[H[n][c][i]] for c,i in pos])  # dominant allele count
# stat effect matrices for Standardbred-active chromosomes
active=[k for k,(c,i) in enumerate(pos) if c<=8 or 9<=c<=12]
Edom=np.zeros((len(pos),7)); Erec=np.zeros((len(pos),7))
for k in active:
    c,i=pos[k]; d=defs[coord(c,i)]
    for E,e in ((Edom,d['effectDominant']),(Erec,d['effectRecessive'])):
        if e!='None': E[k,ST.index(e[:-1])]= WP if e[-1]=='+' else -WN
cr9=[idx[(9,i)] for i in range(20)]
scale_cr3=[idx[(3,i)] for i in range(48)]; scale_br=[idx[(12,i)] for i in range(28)]
def gam(a,n):  # gamete: allele D with prob a/2
    return (rng.random((n,len(a))) < a/2).astype(int)
def sim(m,f,n=4000):
    A=gam(arr(m),n)+gam(arr(f),n)   # 0..2 dominant alleles
    dom=(A>=1)
    stats=BASE_vec+dom@Edom+(~dom)@Erec
    stats=np.clip(stats,0,100)
    std=dom[:,cr9].sum(1)>=12
    mixed=(A==1).sum(1)
    sc=dom[:,scale_br].mean(1)-dom[:,scale_cr3].mean(1)
    no_int=[0,1,2,3,4,6]
    tot=stats[:,no_int].sum(1)
    return std, stats, tot, mixed, sc
BASE_vec=np.array([BASE[s] for s in ST],float)
res=[]
for m in males:
    for f in females:
        std,stats,tot,mixed,sc=sim(m,f)
        if std.mean()<0.5: continue
        s=std
        res.append((tot[s].mean(), m,f,std.mean(), stats[s].mean(0), np.percentile(tot[s],90), mixed[s].mean(), sc[s].mean()))
res.sort(key=lambda t:-t[0])
cur197=None
print("pair (sire x dam) | P(Std) | mean 6-stat total (excl. Int) | 90th pct | mean stats T/To/R/E/F/I/V | mixed | scale bal")
for t in res[:12]:
    print(f"{t[1][-8:]:>8} x {t[2][-8:]:<8} {t[3]:.2f}  {t[0]:6.0f}  {t[5]:6.0f}  {np.round(t[4]).astype(int)}  {t[6]:4.0f}  {t[7]:+.2f}")
# 197's own predicted total
g=arr('Baby Horse 197'); dom=g>=1
st=np.clip(BASE_vec+dom@Edom+(~dom)@Erec,0,100); print('197 predicted', np.round(st).astype(int), 'total excl Int', round(st[[0,1,2,3,4,6]].sum()))
print('females pregnant column empty; sexes:',{n[-8:]:sex[n] for n in H})
