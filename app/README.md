# Gorgon breeding app

Phoenix + Ecto/SQLite. Phase 1: importer and registry. Phase 2: single-generation engine.

```sh
mix setup                      # deps, DB (~/Library/Application Support/GorgonBreeding/gorgon_dev.db)
mix gorgon.import              # Reports folder + docs/data CSVs; safe to re-run
mix gorgon.import --archive-wild   # also move Genes_WildHorse.txt to ../archive/wild_horses/
mix gorgon.rename "Old Name" "New Name"
mix gorgon.predict "SIRE" "DAM" [--save]   # breed odds (rule/guess), stat ranges, mixed count
mix gorgon.backtest            # predict every foal with known parents, compare with the game
mix test                       # fixtures: test/fixtures (Nick's files, frozen 2026-12-03)
```

- `Gorgon.Genetics.*`: species-generic core (layout, export parser, genome, parentage).
- `Gorgon.Species.Horse`: horse profile (layout, breeds, regions); gene table in `priv/species/horse/genes`.
- `Gorgon.Registry`: horses, genome snapshots, observations.
- `Gorgon.Importer`: genes -> model fits -> exports -> tracking CSVs -> horse stats ->
  parentage check (suspected mutations) -> saved predictions validated against new foals.
- `Gorgon.Engine`: `Predict` (exact per-position + P(Standardbred), seeded Monte Carlo for
  breed split and stats), `BreedRule`, `StatModel` (params from the active `model_fits` row).

The importer only reads the Reports folder. The one exception is `--archive-wild`,
which moves (never deletes) an uncaptured wild horse export.
