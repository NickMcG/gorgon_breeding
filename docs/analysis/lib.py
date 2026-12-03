import re,csv,glob,json,os
S='/mnt/user-data/uploads/sample_data/'
def load(f):
    g={}; ent=None
    for line in open(f):
        line=line.rstrip('\n')
        if line.startswith('Entity='): ent=line[7:]
        m=re.match(r'(\d\d)=\s+(.*)',line)
        if m: g[int(m.group(1))]=m.group(2).replace(' ','')
    return ent,g
H={}
for f in sorted(glob.glob(S+'Genes_*.txt')):
    e,g=load(f); H[e]=g
sex={r['name']:r['gender'] for r in csv.DictReader(open(S+'horses.csv'))}
sel={r['example_name']:r['notes'] for r in csv.DictReader(open(S+'selector_combos.csv'))}
BREEDS={9:'Standardbred',13:'Kurbone',17:'Ilmarian',21:'Plateau Pony',25:'Satincoat',29:'Statehelm',33:'Blanketed',37:'Leopard',41:'Paint',45:'Calico'}
defs={}
for f in glob.glob('/mnt/user-data/uploads/gene_definitions/*.json'):
    for d in json.load(open(f)): defs[d['gene']]=d
def coord(c,i): return f"{c:02d}{'ABCDEFGHIJKL'[i//4]}{i%4+1}"
def flat(g): return [(c,i,g[c][i]) for c in sorted(g) for i in range(len(g[c]))]
