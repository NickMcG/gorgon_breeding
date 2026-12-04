# Gorgon breeding app

Phoenix + Ecto/SQLite. Phase 1: importer and registry.

```sh
mix setup                      # deps, DB (~/Library/Application Support/GorgonBreeding/gorgon_dev.db)
mix gorgon.import              # Reports folder + docs/data CSVs; safe to re-run
mix gorgon.import --archive-wild   # also move Genes_WildHorse.txt to ../archive/wild_horses/
mix gorgon.rename "Old Name" "New Name"
mix test                       # fixtures: test/fixtures (Nick's files, frozen 2026-12-03)
```

- `Gorgon.Genetics.*`: species-generic core (layout, export parser, genome, parentage).
- `Gorgon.Species.Horse`: horse profile (layout, breeds, regions); gene table in `priv/species/horse/genes`.
- `Gorgon.Registry`: horses, genome snapshots, observations.
- `Gorgon.Importer`: genes -> exports -> tracking CSVs -> horse stats -> parentage check.

The importer only reads the Reports folder. The one exception is `--archive-wild`,
which moves (never deletes) an uncaptured wild horse export.
