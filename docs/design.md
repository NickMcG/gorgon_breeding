# Project: Gorgon Breeding Program — Design

Nov 28, 2026 · @Nick

## Goal and scope

The breeding program plans breeding in Project: Gorgon, starting with horses and one target: a high-stat horse that is short and has horns or antlers. It runs as a Mac overlay beside the game window, so data entry happens without leaving the game.

**In scope**

- Horses first, with species-specific rules kept in a profile so bees and other breedables can be added later
- Importing genome exports and recording breed, sex, stats and visuals per horse
- Predicting offspring genomes, breed and stats for any pairing
- Solving for the best reachable target genome and ranking pairings toward it
- Inferring which genes control horns, antlers and height from successes and failures
- Managing limited stable space, including cull recommendations

**Out of scope for now**

- Building the arthropod profile (the core stays ready for it)
- Sharing data with other players
- Reading stats from the screen (OCR); considered later

**Goal decisions (Nick, 2026-11-29)**

- **Target breed: Standardbred.** Plateau Pony was the first choice because it is already small, but other breeds can be scaled down. Standardbred has the strongest stock (197) and the best-understood rules.
- **Stats: aim for 100 in every stat.** Intelligence is the lowest priority, and both high and low values are acceptable. A stat whose genes would push it past 100 has surplus: the solver may give up genes there to gain other stats or visuals (coat, colour, size, horns).
- **Stable space is the tightest constraint: 2 free slots today.** Nick plans to clear clutter and add slots. Until then, every plan is checked against free slots, and a cross that produces a foal must come with a cull recommendation. A fold-in, which needs at least 4 slots, can't start until more space is free.

## Game mechanics the app relies on

Everything here comes from Kaskrim's wiki series. Items marked *unverified* need checking against Nick's own data.

**Genome structure**

- Horses have 48 chromosomes (CR 1–48), gene groups A–L and 1,576 gene positions.
- A position is written `[Chromosome][Group][Position]`, e.g. `9E4`.
- Each position has two alleles. The window shows ⬤ double dominant, 〇 double recessive, ⦿ mixed, ? unknown. The text export uses D, R, x, ?.

**Inheritance**

- Each parent passes one allele per position at random (50/50), and every position rolls independently. No linkage is modelled.

| Cross | Offspring |
| --- | --- |
| ⬤ × ⬤ | 100% ⬤ |
| ⬤ × 〇 | 100% ⦿ |
| ⬤ × ⦿ | 50% ⬤, 50% ⦿ |
| ⦿ × ⦿ | 25% ⬤, 50% ⦿, 25% 〇 |
| ⦿ × 〇 | 50% ⦿, 50% 〇 |
| 〇 × 〇 | 100% 〇 |

- The game has no inbreeding penalty. Back-crossing and sibling crosses are the standard tools.

**Decoding genes into traits**

- **Switch:** on/off from one gene or a small pattern.
- **Series:** an exact allele pattern maps to one discrete result.
- **Graduation:** the D/R balance across a region sets a point on a range (⦿ counts as D). Height is probably this type (*unverified*).
- Every position feeds a visual layer and a stat layer at the same time.

**Horse-specific rules**

- **Universal chromosomes:** CR 1–3 and 5–8 are active in every horse. CR 4 is unused.
- **Breed switch:** the first chromosome of each breed cycle (CR 9, 13, 17, …). The breed with the most dominant genes in its switch chromosome wins. Inactive breeds have both visual and stat genes turned off. Tie behaviour is unknown.
- **Stat expression:** some horse stats express at ⬤ or ⦿, not only at 〇. Dual-stat genes feed one stat at 〇 and another at ⬤/⦿.
- **Seven stats:** Temperament, Toughness, Ruggedness, Virility, Friendliness, Enthusiasm, Intelligence (from Nick's gene definitions). Horses have Temperament where other pets, such as bees, have Ferocity.
- **Breed stat rules (*unverified*):** each breed has its own base stats, step per gene and cap. Reported examples: Calico gains +2 per stat increase; Plateau Pony caps Temperament at 30.
- Stats are fixed at birth.

**Mutations**

- A mutated gene shows red, but only on the horse where it first happened. After that it is an ordinary allele.
- The full moon raises the mutation rate. Pitre Ferrence's experimental breeding in Vidaria doubles it.
- Mutation-only genes exist: positions where every wild horse has the same state.

**Fold-ins and time**

- A fold-in brings one gene from a wild horse into a clarified line by repeated back-crossing. The line must be clarified first.
- A fold-in needs at least 4 stable slots. While the target gene is mixed, each generation has a 50% chance of losing it.
- One generation takes about 2–3 real days.
- Chromosome 7 genes have only been seen on horses in Vidaria.

**Stable rules**

- Registered horses can't be caged or traded, only released. A release is permanent.

## Inputs

The app takes four kinds of input. The parsers will be designed against Nick's real files, so the formats below are placeholders.

| Input | Source | What it gives | Status |
| --- | --- | --- | --- |
| Genome export | Game text export (D/R/x/?) | Gene states per position | Partial genomes now; full ones soon |
| Horse record | Typed in the overlay | Name, breed, sex, stats, visuals, origin, parents, mutations | Format proposed below |
| Gene definitions | Nick's notes | Which positions drive height, horns/antlers and each stat | To be shared |
| Failed-combination CSV | Nick's tracking sheet | Breed + gene combinations that produced no horns or antlers | To be shared |

**Proposed horse record**

```
name: Bramble
breed: Plateau Pony
sex: F
origin: bred
parents: Thistle x Oakhart
stats: temperament=30, toughness=22, ...
visuals: height=short, horns=none
mutations: none
--- genome export ---
<paste export here>
```

**Handling partial genomes**

- Nick will soon have max Genetics skill, so new exports will be complete. Partial genomes only matter for horses exported before then, including released ones. Positions missing from those are stored as unknown (?), not as guesses.
- The engine treats unknowns as probabilities, so partial data is still usable.
- A later full export of the same horse replaces the partial one and keeps the history.

**Export folder watcher**

- The overlay watches the game's export folder and imports each new file as a draft horse record.
- Nick then fills in only the fields the export lacks.
- On first run the watcher imports every file already in the folder. The game refuses to export when a file of the same name already exists, so a horse can't be re-exported until its old file is moved or renamed. Nick doesn't expect to re-export horses, so the app only reads the folder and expects one file per horse. If a second export of a horse ever arrives, it is stored as a new snapshot. Identical content is skipped by hash. There is no drag-and-drop import.

  Open: the export folder path (Nick will provide it at implementation), and whether the export marks mutated genes.

## Findings from Nick's files

The Baby Horse 218 export confirms the format and the 1,576-position total. Both CSVs line up with it exactly, which settles the breed-switch layout.

**Export format (v1.0)**

- `[Overview]` holds Format, Character, Entity (horse name) and Genome=Horse.
- `[Genes]` has one line per chromosome, `NN=` then groups of 4 states separated by spaces. A final group can be shorter (2 states).
- CR 45–48 and most of CR 7 read as `?` in this export, probably because of Genetics skill level.

**Chromosome layout**

| Chromosomes | Length (positions) | Role |
| --- | --- | --- |
| 1, 2, 3, 4, 5, 6, 7, 8 | 24, 44, 48, 16, 24, 40, 40, 20 | Universal (CR 4 unused per the wiki) |
| 9, 13, 17, …, 45 | 20 each | Breed switch |
| 10, 14, 18, …, 46 | 28 each | Breed-specific |
| 11, 15, 19, …, 47 | 42 each | Breed-specific |
| 12, 16, 20, …, 48 | 42 each | Breed-specific |

**Breed switch chromosomes** (matched by comparing the selector CSV row for Baby Horse 218 with its export)

| Breed | Switch CR | Breed | Switch CR |
| --- | --- | --- | --- |
| Standardbred | 9 | Statehelm | 29 |
| Kurbone | 13 | Blanketed | 33 |
| Ilmarian | 17 | Leopard | 37 |
| Plateau Pony | 21 | Paint | 41 |
| Satincoat | 25 | Calico | 45 |

**Horn combo CSV layout**

- Each 160-character combo = all of CR 8 (20) + positions 29–42 (groups H–K) of the last chromosome in each breed cycle: CR 12, 16, 20, …, 48 (10 × 14).
- Several horses appear more than once with fewer `?` each time, which fits storing genome snapshots rather than one genome per horse.

**Breed-winner rule: not reproduced yet**

- "Most dominant genes in the switch wins" matched 23 of 32 labelled rows when counting dominant alleles (D = 2, x = 1). Counting D alone matched 21.
- Every clear miss is the same conflict: Plateau Pony has the higher count but the horse shows Standardbred (Baby Horse 196, 199, 200, 205, 223, A Female Sb 02C).
- Baby Horse 201 and 188 show Plateau Pony with similar counts, so no simple threshold explains it. Individual positions probably carry different weights, or another chromosome is involved. More full genomes with known breeds would let the app fit per-position weights.

**Gene definitions (48 JSON files, 1,576 genes)**

- Each gene has `gene` (e.g. 08A1), `effectDominant`, `effectRecessive`, `appearance`, `breed` and `notes`. Effects are signed, e.g. `Enthusiasm+` or `Friendliness-`.
- The seven horse stats are Temperament, Toughness, Ruggedness, Virility, Friendliness, Enthusiasm and Intelligence. Horses have Temperament where other pets, such as bees, have Ferocity.
- Stat effects appear on every chromosome except CR 4, including coat, scale and horn genes; the appearance regions below are visual only. CR 1 (Attributes) is the only chromosome where every gene is dual-stat.
- Appearance regions:

| Region | Universal | Per breed cycle (2nd, 3rd, 4th chromosome) |
| --- | --- | --- |
| Attributes (appearance label only) | CR 1 | Positions 1–24 of the 2nd |
| Coat, hair, markings | CR 2, 5, 6 | 3rd: coat 1–28, markings 29–42 |
| Scale (likely height) | CR 3 | 4th: positions 1–28 |
| Horn | CR 8 | 4th: positions 29–42 |
| Magical, aura | CR 7 | — |
| Unused | CR 4 | 2nd: positions 25–28 |

**Horn analysis of the 59 failures**

- Three CR 8 positions were dominant (D) in every readable failure: **08B2** and **08C1** (59 of 59) and **08E1** (44 of 44; 15 unreadable). No other horn position is fixed like this.
- Hypothesis: horns need a non-D state at one of these, and they are naturally locked at D, the wiki's mutation-only case. That would explain why no cross has produced horns.
- Caveat, weakened further by the full 16-horse sample: 177 readable positions (about 13%) are fixed across the whole stable because it descends from a few wild horses. Three fixed positions out of 20 on CR 8 (15%) is close to that background rate, so this is weak evidence, not a finding. The test is cheap: analyze more wild horses for non-D at those three positions, and breed at the full moon or at Pitre's stable while watching them for mutations.
- In the active breed's horn region, I4 was never D (0 D, 12 x, 38 R). It isn't locked, because x × x can produce D.

Height has no readable stat: Nick judges it by riding each horse, which takes time. The app records height as a relative order within a breed (shorter or taller than a reference horse), entered whenever a horse is ridden, not as a number.

Plateau Ponies' scale genes are not unusual: their balance (breed scale minus CR 3, mixed as dominant) is −0.14, −0.01 and −0.10, inside the Standardbred range of −0.15 to +0.10. If Plateau Ponies are smaller, it is likely a breed base size, like the breed stat bases, rather than their genes. A short Standardbred therefore has to come from Standardbred scale genes.

**Height (scale) from three Standardbreds**

Height order: Baby Horse 199 (shortest) < Wild Horse Female 02B1 < Baby Horse 197 (tallest). Share of dominant alleles (D = 2, x = 1) in each scale region:

| Horse | CR 3 scale (48) | CR 12 Standardbred scale (28) | CR 12 minus CR 3 |
| --- | --- | --- | --- |
| 199, shortest | 0.567 | 0.411 | −0.156 |
| 02B1, middle | 0.611 | 0.518 | −0.093 |
| 197, tallest | 0.400 | 0.500 | +0.100 |

- Neither region on its own follows the height order.
- The difference does: dominant breed-scale genes would raise height and dominant CR 3 genes lower it, like the wiki's two-axis graduation. Three horses can't confirm this, since almost any two-parameter rule fits three points.
- Readability is fine: 3 unknown positions in CR 3 per horse and none in CR 12.
- Baby Horse 197 has only 26 mixed positions in its whole readable genome, against 232 for 199 and 427 for 02B1.

**Stats vs genes (5 horses, 2 breeds)**

- Stat effects sit on every chromosome except CR 4, not just the Attributes regions. Counting all universal chromosomes plus the active breed's four, net stat genes correlate 0.87 with observed stats.
- Best simple model: stat ≈ base per stat + about 4 points per net gene. Fitted bases: Friendliness about 42, Ruggedness and Virility about 30, Enthusiasm 26–32, Temperament and Toughness about 23, Intelligence about 15. Typical error is about 11 points.
- Likely error sources: CR 7 holds 32 stat genes and is mostly unreadable, and per-gene weights may differ.
- The model predicts 89 for Baby Horse 197's Friendliness, which the game shows as 100+ (capped at 100).
- Mixed genes express as dominant, per Nick, which agrees with the wiki's decode rule and fits the data as well as any alternative. It is a horse profile setting, not hard-coded. Stats for the high-x horses (218, 220, 221) can confirm it.
- Plateau Pony Temperament is 0 on both Plateau Ponies despite positive Temperament genes. The reported cap of 30 is an upper limit (range 0–30), so this is consistent with it.
- Virility (male) and Fertility (female) are one stat with a sex-specific label.

**Full-genome batch (17 horses, no unknowns)**

- Every old reading held: 0 differences between the old CSV snapshots and the new exports.
- Breed rule: "most dominant switch wins" fits 14 of 16 full genomes but misses 199 and 223 (superseded by the priority-threshold rule below).
- Competing hypothesis: the foal takes its **dam's** breed. All three foals with confirmed parents fit it: 220 (dam 207, Standardbred), 221 (dam St Female, Statehelm) and 223 (dam 220, Standardbred, even though its switches favour Plateau Pony).
- Tested and rejected: Baby Horse 224 (188 × 221, dam Statehelm) shows Plateau Pony, as its switches predict (Plateau Pony 30, Statehelm 20). Nick has also seen two Standardbreds produce a non-Standardbred foal. Breed comes from the genes; 199 and 223 remain unexplained under every counting variant tried (2D+x, D+x, D only).
- Stat refit with CR 7 readable: about 3.4 points per net gene, typical error 9.8 points (down from 10.9). Predicted Friendliness for 197 is 94 (shown 100+).
- 08B2, 08C1 and 08E1 remain D in all 17 horses, including Wild Horse Cl Female, the only Calico.

**Positive vs negative stat genes**

- A flat Standardbred Friendliness bonus is not supported: the other two Standardbreds (207, 211) sit 5–7 points *below* the model on Friendliness.
- Fitting positive and negative genes separately gives about +4.3 per positive gene and almost nothing (0.1) per negative gene. Typical error drops from 9.8 to 8.5 points, and 197's Friendliness predicts 99, matching the shown 100+.
- Superseded by the 11-horse model below: with breed-specific bases, negative genes do count (about 2.7 points each). The near-zero weight came from breed differences being mixed into the gene weights.

**Breed rule: priority order with per-breed thresholds (Nick's hypothesis)**

- Rule: check breeds in a fixed order and take the first whose switch chromosome has at least its threshold of dominant-expressing genes, counting D and x alike (x as dominant).
- It fits all 33 horses with a known breed (17 full genomes plus released horses from the selector CSV). Plain "most dominant wins" fits 31 of 33.
- Standardbred is checked first in every consistent order, with a sharp cut at **12 of 20**. Every horse at 12 or more shows Standardbred; every horse at 11 or fewer shows another breed.
- Statehelm comes next in most consistent orders, with a threshold of 15–17. The order and thresholds of the other breeds are not yet pinned down.
- Counting D as 2 and x as 1, or D alone, fits no order. That supports mixed genes counting as dominant.
- Fallback when no breed meets its threshold: unknown.

**Stat model (11 horses, 3 breeds, 69 uncapped values)**

```latex
\text{stat} = \text{clamp}_{0}^{100}\left(\text{base}_{\text{breed, stat}} + 4.25 \times n_{+} - 2.7 \times n_{-}\right)
```

- n+ and n− count the active positive and negative genes for that stat on the universal chromosomes and the active breed's four. Mixed genes express their dominant effect.
- Typical error is **3.5 points**, down from 9.7 with one base per stat. A single weight of 3.84 for both signs is nearly as good (3.7), so the sign split is not yet certain.
- The model predicts 100 for 197's Friendliness (shown 100+), and 7 or less for every stat the game shows as 0.
- Mixed genes as dominant fits clearly best: error 9.7–10.1 against 11.2 or more for the alternatives, now including high-mixed horses 218, 220 and 221.

| Breed | Temp | Tough | Rugg | Enth | Friend | Intel | Viril |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Standardbred | 16 | 14 | 7 | 34 | 34 | −1 | 13 |
| Plateau Pony | ≤ −36 (cap 30) | −1 | 36 | 2 | 37 | 0 | 8 |
| Statehelm | 15 | 30 | 28 | 9 | 18 | 5 | 10 |

- Plateau Pony Temperament is 0 on all three Plateau Ponies even though their genes add +22 to +36. So the base is −36 or lower, under an upper cap of 30 (range 0–30). Lifting a Plateau Pony's Temperament above 0 would take more net positive Temperament genes than any current horse carries.
- Caveat: 22 parameters on 69 values from 3–5 horses per breed. The bases will move as data grows; the versioned `model_fit` table tracks that.

**Refit with the four wild horses (15 horses, 5 breeds, 94 uncapped values)**

- Out-of-sample check: the 11-horse model predicted Wild Horse Female 02B1 (Standardbred) and Wild Horse St Female (Statehelm) before their stats were used. Typical error was 6.2 points. The one large miss was St Female's Ruggedness: 19 shown, 38 predicted.
- Refit weights: +4.13 per positive gene, −3.31 per negative gene, typical error 3.5. A single weight of 3.91 for both signs is nearly as good (3.6), so **about 4 points per gene, either sign** is the working rule.
- Bases from this refit (Calico and Blanketed come from one horse each, so they fit exactly and are unverified):

| Breed | Temp | Tough | Rugg | Enth | Friend | Intel | Viril |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Standardbred | 20 | 21 | 12 | 40 | 38 | 5 | 17 |
| Plateau Pony | ≤ −36 (cap 30) | 5 | 43 | 7 | 42 | 6 | 13 |
| Statehelm | 20 | 36 | 28 | 17 | 23 | 11 | 15 |
| Calico (1 horse) | 4 | 22 | 14 | 21 | 10 | — | 8 |
| Blanketed (1 horse) | 7 | 20 | 0 | 42 | 37 | 8 | 18 |

- The Calico "+2 per increase" report can't be tested with one Calico: its base and step can't be separated. A second Calico with different genes would test it.

## Data model

A local SQLite database through Ecto. Game rules that are still being learned (breed formulas, trait maps) are data rows, not code, so they can change without a release.

| Entity | Key fields | Notes |
| --- | --- | --- |
| `horse` | id, name, sex, origin (wild/bred), status (candidate/active/flagged/culled), culled\_at, cull\_reason, found\_location, born\_at | One row per horse ever owned; culled horses stay |
| `genome` | horse\_id, captured\_at, completeness, states, raw\_text, source\_path, content\_hash | `states` packs 1,576 positions at 2 bits each (D/R/x/?), about 394 bytes |
| `parentage` | horse\_id, sire\_id, dam\_id | Links to the pedigree; either parent may be unknown |
| `observation` | horse\_id, breed\_shown, stats (7 values), height, horns, antlers, coat | What the game showed at birth; stats never change |
| `mutation` | horse\_id, position | Red genes noted on the horse where they appeared |
| `position` | coord (e.g. 9E4), chromosome, group, index | Static catalogue of all 1,576 positions |
| `breed` | name, switch\_chromosome, chromosome\_range | One row per breed cycle |
| `breed_stat_rule` | breed\_id, stat, base, step, cap, fitted\_from\_n | Per-breed stat formula; values fitted from observations |
| `trait_rule` | trait, decode\_type, positions, mapping, confidence, source | Which positions drive which trait or stat, and how |
| `trait_trial` | species, trait, variant (e.g. breed), genome\_id, present, source (CSV/bred) | Every known outcome for a searched trait; horns and antlers are the first |
| `goal` | target per position (D/R/any), stat weights, required visuals | The short, horned, high-stat target |

**Design choices**

- Genomes are immutable snapshots. A new export of the same horse adds a row rather than editing one. Each row keeps the file's raw text, so the database alone is enough for later analysis. The app never moves or deletes files in the game folder.

  Culled status lives on the horse, not the snapshot: every snapshot of a culled horse shows as culled, and all of them stay available for analysis.
- `observation.breed_shown` is kept separately from the breed the app predicts, so mismatches show where the breed-switch model is wrong.
- `trait_rule.confidence` separates what the wiki or Nick confirmed from what the app inferred.

**Pregnancy, parentage and wild candidates**

- `pregnancy` (mare\_id, sire\_id, bred\_at, due\_at, status): a pregnant mare is unavailable to the planner until she foals, and the overlay shows due dates. The sire is known from the breeding, so the foal's parents are known before it arrives.
- Parent suggestion: on import, the app checks every opposite-sex pair in the stable for conflicts and suggests the zero-conflict pair. This matched all four confirmed foals (220, 221, 223, 224). When a pregnancy record exists, the check confirms it instead; any conflict flags a mutation or a data error.
- Wild candidates: the game names every uncaptured wild horse's export `Genes_WildHorse.txt` and won't export another until that file is gone. The importer reads it, stores it as a `candidate` horse (raw text kept, plus optional found location and breed), then moves the file into an archive folder with a timestamp in the name. This is the one exception to read-only. Candidates don't use stable slots.
- If a candidate is captured, its later named export has an identical genome, so the app links the two records automatically. Uncaptured candidates stay in the database for gene hunting and analysis.

**Long-term analysis**

- Every horse ever recorded stays in the database, released or not, with its genomes, raw export text, observed stats, visuals and parentage.
- Fitted rules (breed thresholds, stat formulas, height model) are stored as versioned `model_fit` rows: date, sample size, parameters and error. Refits months later can be compared with earlier ones.
- Analysis runs in Livebook notebooks connected to the same SQLite file, so the checks done during design can be rerun on a larger sample without touching the app.

## Species-generic core

The engine knows nothing about horses. Everything species-specific is a **species profile**: data first, with a small Elixir behaviour only where rules can't be expressed as data. Horses are the first profile; bees and other breedables are added as new profiles, not new code paths.

**Generic in every species (core)**

- Two alleles per position, states D/x/R/?, the six-cross table and independent inheritance per position
- Offspring distributions, target matching, mutation detection, pedigree, clarification tracking and fold-in planning
- Stable capacity, value scoring and culling
- Formula fitting from observations, and a trait pattern finder: given a set of positions and trials labelled present or absent, it ranks the gene patterns that could explain a trait. Horns are one use of it, configured by the horse profile

**Supplied by each species profile**

| Profile part | Horse | Arthropod (future) |
| --- | --- | --- |
| Export `Genome=` value | Horse | Read from a sample bee export |
| Layout | 48 chromosomes, lengths from the export, 1,576 positions | 10 chromosomes |
| Gene table | Nick's JSON: per-gene dominant/recessive effect, appearance, breed | Same schema; arthropod stats only use the recessive effect |
| Variant selector | Breed switch chromosomes (CR 9, 13, … 45) gate whole breed cycles | Wild archetypes on CR 1–4; may need no gating |
| Trait decoders | Scale (graduation, possibly two-axis), horn (switch), coat and markings | Hue as a two-axis wheel, glow switch, particle series |
| Stat rule | Seven stats including Temperament; per-breed base, step and cap; signed effects | Stats include Ferocity in place of Temperament; floors per species; effects at R only |
| Sexes and roles | Male, female | To be confirmed from the game |

**Rules to keep it honest**

- No `if species == horse` in the core. Anything that would need one becomes a profile field or a behaviour callback.
- The gene table schema stays as Nick's JSON already has it, so a bee table drops in with the same loader.
- Decode types (switch, series, graduation, two-axis graduation) are generic modules shared across species, each configured by the profile.
- Only the horse profile is built and tested now. The arthropod column above is a check that the seams are in the right places, not a commitment to build it.

## Engine

The engine is pure Elixir functions over genome arrays. Because positions inherit independently, single-generation answers are exact; multi-generation planning uses simulation.

**1. Offspring distribution**

For each position, the six-cross table gives P(D), P(x), P(R) for the foal. Unknown parent states are spread over the three states using population priors. The chance a foal hits the target at every required position is the product across positions:

```latex
P(\text{target}) = \prod_{i \in \text{required}} P_i(\text{target}_i)
```

The expected number of mixed positions is the sum of P(x) across positions.

**2. Breed prediction**

- Compute each breed switch chromosome's expected dominant count for the foal.
- Simulate foals to get the probability of each breed winning.
- Compare with the breed the game shows, and flag disagreements.

**3. Stat prediction and formula fitting**

```latex
\text{stat} = \min(\text{cap}_{b},\ \text{base}_{b} + \text{step}_{b} \times n)
```

- n = the number of active positions contributing to that stat for breed b, counting dual-stat genes by state.
- base, step and cap are fitted per breed and stat from observations. A cap shows as stats that stop rising while n keeps increasing.
- The fit reports residuals, so a horse that disagrees with the model is surfaced rather than averaged away.

**4. Target-genome solver**

- Fix the positions that produce short height and horns or antlers, and require the breed that expresses them.
- Set every remaining position to the state that maximises the weighted stat score under that breed's caps.
- Positions beyond a stat's cap are marked free.
- Output the target genome plus the stat cost of each visual constraint.

**5. Breeding planner**

- Score every legal pair (opposite sex, both active) by P(next foal is closer to target) and expected mixed positions.
- For multi-generation plans, simulate upgrade-and-replace and back-cross strategies and rank by expected real days, at 2–3 days per generation.
- Respect stable capacity: a plan that needs more slots than are free is shown with the cull it would require.
- Fold-in mode tracks one target gene and its 50% per-generation loss risk while mixed.

**6. Mutation detection**

- With both parents known, any foal state the parents could not produce is flagged as a mutation or data-entry error.
- This matters because the red marker appears only on the first horse.

**7. Trait pattern finder (core); first use: horns and antlers**

- Input: a trait name, a candidate position set and a list of trials (genome plus present or absent). The core holds candidate rules over those positions. The species profile decides which positions to search, e.g. CR 8 plus the active breed's horn region for horns.
- Each `trait_trial` failure removes candidates its genome satisfies. Each success removes candidates it fails.
- Unknown positions in partial genomes weaken a trial rather than discard it.
- Output: ranked candidates and the next cross most likely to settle the question.

## Stable management and culling

A horse's value is what the program would lose without it, not its own stats. Releases are permanent, so the app recommends and Nick confirms.

**Value factors**

| Factor | What it measures | Effect |
| --- | --- | --- |
| Irreplaceable alleles | Sole carrier of an allele the target needs, especially horn or antler candidates | Protected; never recommended for release |
| Holder or wild original | Kept for a planned fold-in or as a backup source | Protected until its fold-ins finish |
| Dominance | Another same-sex horse has every useful allele in an equal or better state | Strong cull signal |
| Planner contribution | Appears in top-ranked pairings | Raises value |
| Sex balance | Only viable partner of its sex for planned crosses | Raises value |
| Information value | Would settle an open question (a stat cap, a horn candidate) | Raises value early on |

**Statuses**

- **Active:** part of the program.
- **Flagged:** adds no value now, but there is room.
- **Culled:** released in game. The record stays for pedigree, formula fitting and horn inference.

**At capacity**

1. A new foal arrives and the stable is full.
2. The app compares the foal with the lowest-value active horse.
3. It recommends one to release, with a one-line reason such as "dominated by Bramble" or "allele 12C3 also carried by Thistle".
4. Nick confirms, and the status changes to culled.

Stable space: 2 free slots today (Nick is working to add more), so cull recommendations matter from the first release.

## UI and platform

A Tauri window hosts a local Phoenix LiveView app, docked always-on-top at the right edge of the screen. The game runs windowed, so no fullscreen workarounds are needed on macOS.

&#91;embedded content: overlay architecture · 6 parts\]

The game only writes export files. Everything else runs locally on the Mac, and Nick types into the overlay.

**Window setup**

- Game window on the left, leaving about 350–450 px free on the right.
- Overlay always on top, with a global hotkey to show, hide or collapse it to a narrow strip.
- Collapsed strip shows the current top pairing and stable count.

**Panels**

| Panel | Purpose |
| --- | --- |
| New foal | Imported export plus entry form for breed, sex, stats and visuals; breed pre-filled from the genome |
| Stable | All horses with value score, status and cull flags |
| Plan | Target genome, top pairings, expected days to goal, open horn hypotheses |

**Packaging**

- The Phoenix app runs as a Tauri sidecar on localhost and starts with the window.
- The same UI also opens in a normal browser for a larger view.
- Fallback if Tauri proves awkward: Electron with the same LiveView UI.

**Development setup (macOS, native, no Docker)**

| Tool | Managed by | Notes |
| --- | --- | --- |
| Xcode Command Line Tools | `xcode-select --install` | C compiler for SQLite and the file watcher; full Xcode not needed |
| Rust | rustup | Pinned with `rust-toolchain.toml` in the repo |
| Tauri CLI | `cargo install tauri-cli --version '^2.0.0' --locked` | No Node.js needed |
| Erlang, Elixir | asdf | Pinned with `.tool-versions`; build Erlang with `KERL_CONFIGURE_OPTIONS="--without-javac --without-wx"` |
| Phoenix | `mix archive.install hex phx_new` | Uses standalone esbuild and Tailwind binaries |
| SQLite | Bundled by `ecto_sqlite3` | No separate install |

Docker is not used: Tauri needs the native macOS webview, and the export folder watcher needs native file events. A container may later run the engine's tests in GitLab CI.

## Open questions and build phases

The first build phase can start as soon as Nick shares sample exports. Phases after that depend on the answers below.

**Open questions**

- [ ] Where does Project: Gorgon write genome exports on macOS, and what is the exact file layout?
- [ ] Does the export mark mutated (red) genes?
- [ ] Which positions control height, horns and antlers? (Nick's gene definitions)
- [ ] Which breed or breeds can express horns or antlers?
- [ ] Is "Temperament" a separate stat? Answered: yes. Horses have Temperament; other pets, such as bees, have Ferocity instead.
- [ ] Are the Calico +2 per increase and Plateau Pony Temperament cap of 30 correct? The cap of 30 is an upper limit, and all three Plateau Ponies sit at 0, consistent with it. Calico is still unchecked.
- [ ] What decides a foal's breed when two switch chromosomes tie?
- [ ] Does every position in a graduation weigh equally? (Open on the wiki too)
- [ ] How many stable slots are there, and do wild originals count against them?

**Build phases**

**Phase 0: overlay spike (throwaway, about a day).** A Tauri window loading a blank Phoenix page on localhost, always on top and docked right, with a global hotkey, tested next to the windowed game. Optional: launch a `mix release` as a sidecar. Done when the window behaves beside the game; if it doesn't, choose another platform before any real work.

1. **Import and registry.** Export parser, horse records, pedigree, SQLite schema, as a mix task. Nick's files become test fixtures, and the checks from the design analysis (1,576 positions, breed-switch mapping, horn CSV layout) become tests. Done when the sample files load without hand edits.
2. **Single-generation engine.** Offspring distributions, mutation detection, breed prediction. Done when predictions match a few real foals.
3. **Learning the rules.** Stat formula fitting per breed and horn/antler inference from the CSV and new trials.
4. **Solver and planner.** Target genome, ranked pairings, expected days to goal, fold-in mode.
5. **Stable management.** Value scores, flags and cull recommendations.
6. **Overlay.** Tauri window, export folder watcher, hotkey, collapsed strip. The LiveView UI can be used in a browser before this.

**Sources**

- [Project Gorgon Genetics Research By Kaskrim (index)](https://wiki.projectgorgon.com/wiki/Project_Gorgon_Genetics_Research_By_Kaskrim)
- [Genome Foundations: Structure and Expression](https://wiki.projectgorgon.com/wiki/Genome_Foundations:_Structure_and_Expression)
- [Genetics Basics and Inbreeding](https://wiki.projectgorgon.com/wiki/Genetics_Basics_and_Inbreeding)
- [The Complete Guide to Genetics Clarification](https://wiki.projectgorgon.com/wiki/The_Complete_Guide_to_Genetics_Clarification)
- [The Complete Guide to Gene Hunting and Fold-Ins](https://wiki.projectgorgon.com/wiki/The_Complete_Guide_to_Gene_Hunting_and_Fold-Ins)
- [Genetics Mutations](https://wiki.projectgorgon.com/wiki/Genetics_Mutations)
- [Project Gorgon Genetics — Master Glossary](https://wiki.projectgorgon.com/wiki/Project_Gorgon_Genetics_%E2%80%94_Master_Glossary)
- Horse Genome Structure: page exists but had no article text when checked.
