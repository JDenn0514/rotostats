# Valuation output schema

> **Status:** Approved and implemented. The table below describes the state before the
> change; `?valuation_output` is the reference for the current layout.
> **Covers:** `sgp()`, `zaa()`, `zar()`, `par()`, `pvm()`, and the tables inside
> `replacement_level()`. **Unblocks:** `dollar_values()`.

## Why now

`dollar_values()` has to line up `par()`, `zar()` and `pvm()` row by row, split players
into batters and pitchers, and match value columns back to scored categories. Today:

| | `sgp()` | `zaa()` | `zar()` | `par()` | `pvm()` |
|---|---|---|---|---|---|
| `player_id` | no | yes | yes | **no** | **no** |
| `player_type` | no | yes | yes | yes | yes |
| Player name | no | no | no | no | no |
| Position valued at | no | attribute | no | no | no |
| K/9 column | `sgp_k_per_9` | `zaa_k_per_9` | `zar_k_per_9` | `par_k_per_9` | **`pvm_K/9`** |
| `units` / `anchor` attributes | **no** | yes | yes | yes | yes |
| Class | data.frame | data.frame | data.frame | data.frame | data.frame |

Checking this against running code also found three problems that a column change alone
would not fix:

1. **Two-way players lose their pitching value.** `par()` and `pvm()` look positions up
   by `player_id`, so both of a two-way player's rows get the batting position. In a
   test, a pitcher worth 8.6 PAR came back as a *batter* with 0 PAR once he shared an ID
   with a batting row. `zar()` handles this correctly.
2. **Every projected player counts as rostered.** In a 12-team test league with 204
   roster spots, all 700 projected players were returned and 535 had positive `total_pvm`.
   The `dollar_values()` spec charges a $1 minimum for every row it receives and treats
   those rows as the rostered players. With a full projection set that would use up most
   or all of the budget.
3. **`pvm()` does not return its category weights.** The `dollar_values()` spec reads
   `attr(x, "cat_pct")`, which is never set.

## Proposed schema

### Columns, in this order

| Column | Type | In | Meaning |
|---|---|---|---|
| `player_id` | as supplied | all | Identifier from `projections` |
| `player_name` | character | all | Name from `projections` |
| `player_type` | character | all | `"batter"` or `"pitcher"`: the side this row is valued on |
| `position` | character | all but `sgp()` | Position the player is valued at (`"SS"`, `"SP"`) |
| `rostered` | logical | `zar()`, `par()`, `pvm()` | Within the league's roster spots (see below) |
| raw columns | double | `include_raw = TRUE` | `zaa_*`, `sgp_*` or `contrib_*`, then their total |
| `<prefix>_<CAT>` | double | all | Value in one category; `NA` for the other side's categories |
| `total_<prefix>` | double | all | Sum over the player's own categories; never `NA` |

`sgp()` and `zaa()` accept free-form input, so there an identity column that was not
supplied is left out, not filled with `NA`.

### Rows

- One row per player **per side**. The key is `player_id` + `player_type`, so a two-way
  player has two rows. All joins and position lookups use both columns.
- Same rows in the same order as the (league-filtered) projections, in every function.
- Unrostered players stay in the output and are flagged, not dropped.

### Category names

Value columns use the scored category exactly as `league_config()` stores it: `par_HR`,
`par_K/9`, `par_K%_BATTER`. Removing the prefix always gives back the category.

This replaces today's two conventions (`par_k_per_9` but `pvm_K/9`). The cost is backticks
in code: `` x$`par_K/9` ``.

### Class and attributes

Every function returns a tibble, so `K/9` and `K%` names survive and printing is compact.
`replacement_stats` and `cliff_metric` become tibbles too.

| Attribute | In | Value |
|---|---|---|
| `units` | all | `"sgp"`, `"zscore"`, `"budget_fraction"` |
| `anchor` | all | `"none"` for `sgp()`, `"average"` for `zaa()`, `"replacement"` for the rest |
| `batting_categories`, `pitcher_categories` | all | Scored categories by side |
| `cat_pct` | `pvm()` | Named category weights used in `total_pvm` |

`replacement_sgp` on `par()` and `distribution` on `zaa()` stay as they are. The `zaa()`
`position_labels` attribute is replaced by the `position` column.

## The `rostered` flag

**Proposal:** `replacement_level()` computes it once, from its final ranking, and
`zar()`, `par()` and `pvm()` copy it.

1. At each position, flag the top `n_teams x slots` players.
2. Fill combo slots (UTIL, MI, CI) from the best remaining eligible batters.
3. The flagged total equals the league's total roster spots.

`dollar_values()` then spends the budget on flagged players only, and the rest get $0.
Because the flag is shared, SGP, z-score and PVM dollars cover the same players and can
be compared.

The alternative is for each method to choose its own rostered players from its own totals.
That never leaves a method's favorite player out, but dollars from different methods
would then cover different player pools.

## Breaking changes

- `*_k_per_9`, `*_bb_per_9`, `*_hr_per_9` columns are renamed to `*_K/9` and so on.
- Tibbles do not simplify: `x[, "total_par"]` returns a one-column tibble, not a vector.
- New leading columns change column positions.
- `par()` and `pvm()` values change for two-way players.

## Implementation order

Each step is its own commit, with tests.

1. Fix the two-way lookup in `par()` and `pvm()`.
2. Add one internal constructor that builds the identity columns, names, class and
   attributes, and use it in all five functions.
3. Add `rostered` to `replacement_level()` and pass it through.
4. Test one shared contract against all five functions, including a two-way player and a
   league scoring K/9 and K%.
5. Update `spec-dollar-values.md` to count rostered rows, then `NEWS.md` and the docs.

## Decisions needed

| # | Question | Recommendation |
|---|---|---|
| 1 | One shared `rostered` flag, or one per method? | Shared |
| 2 | Category names as scored (`par_K/9`), or code-friendly (`par_K_PER_9`)? | As scored |
| 3 | Two rows for a two-way player, or one combined row? | Two rows; `dollar_values()` can add a combined price later |
