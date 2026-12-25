# Code Follow-Ups

Tracker for non-blocking issues surfaced during other work. Not implementation
plans — these are flagged items to triage and either elevate to their own plan
or fix in passing.

---

## Closed

- ~~1. `pos_eligibility` delimiter mismatch~~ Done in #48. Pipes are canonical;
  commas and slashes are converted wherever eligibility is read
  (`.normalize_eligibility()` in `R/player-rows.R`).
- ~~2. `player_type` vocabulary drift (`batter` vs. `hitter`)~~ Resolved. Arguments,
  output values, `pool_type`, and `pool_sizes()` all use `"batter"`, and the silent
  rewrite in `sgp()` is gone. "Hitters" remains only as an English word in
  `dollar_values()` messages and in `specs/`.
- ~~3. Cross-year owner-identity drift in `tout_wars_auctions`~~ Done in #67, with an
  explicit alias table (`.tw_owner_aliases` in `R/utils-tout-wars.R`). Item 9 lists
  what is still uncertain.

---

## 4. `run_study_e_only.R` cannot run

**Surfaced:** 2026-12-25, in #96. The other two simulation scripts were fixed there.

`inst/simulations/run_study_e_only.R` passes `league_config(categories = )`, which no
longer exists, and fails under `Rscript` before that, because it calls `sys.frame(1)`
outside `source()`. Copy the two fixes from `inst/simulations/replacement-mc.R`, or
delete the script: Study E is part of that one.

---

## 5. Study C of `replacement-mc.R` needs a full run

**Surfaced:** 2026-12-25, in #96.

Study C asks that 99% of the multi-position pools converge within a median of 5 passes.
Its recorded result of 100% counted cycles as convergence, which #56 stopped. In a
20-replication run on 2026-12-25, 13 pools settled (65%), the median was 6 passes, and
the other 7 ended in `rotostats_warning_assignment_cycle`. The other studies passed.
#96 saw 1 of 3 settle. Its Study A failure did not repeat with 20 replications.

**Decision needed:** run all 500 replications, then decide whether the target or
`reassign_positions()` should change. The study's pools have many more multi-position
players than a real projection set.

---

## 6. Custom projections keep commas in `pos_eligibility`

**Surfaced:** 2026-12-25, in #78.

`get_projections("custom")` classifies `"SP,RP"` correctly but returns it with the
comma, although it converts slashes. The valuation functions convert it, so only
callers who split the column themselves are affected. Use `.normalize_eligibility()` in
`.normalize_custom_cols()` (`R/get-projections-internal.R`).

---

## 7. `replacement_from_prices()` cannot learn a league's lower-is-better stats

**Surfaced:** 2026-12-25, in #73 and #93.

It takes no config and always uses `inverse_categories()`. L, BS, and walks or home
runs allowed under the plain names `BB` and `HR` therefore count as higher-is-better in
trimming and positional adjustments. Replacement lines themselves don't depend on
direction. The help page says so. An `inverse_categories` argument would fix it.

---

## 8. Replacement level and `pvm()`: open edge cases

**Surfaced:** 2026-12-25, in the audit PRs. All were reproduced on `develop`.

- **Starting positions that can't fill a position** (#84). When most shortstops are
  listed as `"1B|SS"`, `replacement_level()` aborts on the first pass with
  `rotostats_error_pool_too_small`, although moving players would fill the position.
- **`cliff_method = "fisher_jenks"` has no minimum gap** (#89). It reports a cliff in
  about half of smooth, normally distributed pools (110 of 200) with
  `band_width = 6`. Adding a threshold needs a decision.
- **A stat missing at every position of a side** (#96). `pvm()` then uses a baseline of
  0. All production of a counting stat counts as above replacement, AVG overstates
  everyone, and ERA aborts with `rotostats_error_zero_pool`.
- **Missing-stat advice in `replacement_from_prices()`** (#93). The shared warning says
  "projected for none", but these are actual stats.
- **Custom rate stats in `zaa(stats, config)`** (#94). Without a `replacement` object
  there is no way to declare one, so it counts as a counting stat.

---

## 9. Tout Wars data questions

**Surfaced:** 2026-12-25, in #76 and #86.

- 2010 AL `Rick/Glenn` is merged into `COLTON/WOLF` without a roster match. Owners in
  2012 Mixed and all 2026 leagues are matched by name only.
- Six teams are credited to different people in the auction and standings sources, so
  they don't join: 2012 NL, 2020 Mixed, 2022 NL, 2023 NL, 2024 Mixed, 2025 Mixed.
- Seven 2015 AL prices differ from the roster files while name and price cell agree.
  They were left as they are.

---

## 10. Code that cannot be reached, and errors without a class

**Surfaced:** 2026-12-25, in #78, #92, and #69.

- The `multi_pos = "all"` guards in `R/zar.R` and `R/pvm.R` only see hand-built objects
  until that option is built.
- `R/par.R` and `R/pvm.R` fall back to eligibility for rows without a position, and
  then drop those rows.
- `cli_abort()` is called without a class in `assert_replacement_output_contract()`
  (internal checks) and in `detect_cliff()` when `classInt` is not installed.

---

## Adding new follow-ups

Append to this file. Each entry: short title (H2), surfaced-during context,
file/line citations, why-it-matters, decision-needed. Resolved entries can be
deleted (git history preserves them) or struck through.
