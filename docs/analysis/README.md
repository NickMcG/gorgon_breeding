# Design-phase analysis scripts (reference only)

Python scripts used during design to derive the rules in CLAUDE.md. Paths point
at the sandbox where they ran (/mnt/user-data/uploads/sample_data and
gene_definitions); change `S` and the definitions path in lib.py to rerun.

- lib.py: export parser, coordinates, gene definitions loader
- ped.py: parent-pair conflict check (parentage inference)
- fit11.py / fit12.py / wild.py: stat model fits (mixed-as-dominant, per-breed bases)
- prio.py / prio2.py: breed priority-threshold search
- pairs.py: Monte Carlo pairing simulation used for the first two crosses
- scale2.py: scale (height) gene balance by breed
