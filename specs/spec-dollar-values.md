# Metric Spec: Auction Dollar Values (`dollar_values()`)

> **Status:** Built, in two stages
> **Last revised:** 2026-12-24

## Purpose

Convert above-replacement valuations (`par()`, `zar()`, `pvm()`) into auction dollars by
dividing the league's budget in proportion to value. One call can price several methods
side by side.

The work has two stages, each its own commit:

1. **Core:** `dollar_values()` without keepers. Everything up to "Stage 2" below.
2. **Keepers:** `adjust_keeper_inflation()`, the `keepers` argument, and the keeper settings
   in `league_config()`. See "Stage 2".

Out of scope: `calibrate_budget_split()` and a simulation study (the function is a deterministic calculation; tests cover it).

## Surfaces

- **Read:** `R/valuation-output.R` (the shared layout), `R/par.R`, `R/zar.R`, `R/pvm.R`,
  `R/league-config.R`, `R/replacement.R`, `plans/error-messages.md`.
- **Write, stage 1:** `R/dollar-values.R`, `tests/testthat/test-dollar-values.R`.
- **Write, stage 2:** `R/keeper-inflation.R`, `tests/testthat/test-keeper-inflation.R`, and
  the keeper settings in `R/league-config.R` with their tests.
- **Also update:** generated `man/` pages, `NEWS.md`, `ARCHITECTURE.md`,
  `plans/error-messages.md`.
- **Leave unchanged:** the behavior of the valuation functions, `replacement_level()`, and
  `league_config()`, apart from the stage 2 keeper settings. `budget_split` already exists there, validated, with default `0.60`.
  Report a bug found in them instead of changing results as part of this work.

---

## Interface

```r
dollar_values(
  valuation,
  config,
  keepers     = NULL,   # stage 2; leave out of the signature until then
  include_cat = FALSE,
  pivot       = FALSE
)
```

| Parameter | Type | Notes |
|---|---|---|
| `valuation` | `par()`, `zar()`, or `pvm()` output, or a list of them | A tibble is itself a list, so test `is.data.frame()` first. |
| `config` | `league_config` | Uses `n_teams`, `budget`, `budget_split`, `batting_categories`, `pitcher_categories`. |
| `include_cat` | `TRUE` / `FALSE` | Add the dollars attributed to each category. |
| `pivot` | `TRUE` / `FALSE` | Return one row per player row and method. |

`include_cat` and `pivot` must be a single non-missing logical. Anything else, `1` included,
aborts with `rotostats_error_invalid_parameter`; nothing is coerced.

### Input layout

Every valuation has the layout in `?valuation_output`: `player_id`, `player_name`,
`player_type` (`"batter"` / `"pitcher"`), `position`, `rostered`, value columns
`<prefix>_<CAT>`, and `total_<prefix>`.

- A two-way player counts as two players: one batter row and one pitcher row, each priced
  and kept on its own. The key is `player_id` plus
  `player_type`, never `player_id` alone.
- `<CAT>` is the category exactly as scored, such as `K/9` or `K%_BATTER`.
- Categories of the other side are `NA`. Totals are never `NA`.
- With `include_raw = TRUE` there are extra `sgp_*`, `zaa_*`, or `contrib_*` columns.
  Ignore them.

### Output

A tibble with the valuation's rows in the same order.

| Column | Present when | Description |
|---|---|---|
| `player_id`, `player_name`, `player_type`, `position`, `rostered` | Always | Copied from the valuation |
| `dollars_<label>` | Always | Price; `0` for unrostered rows |
| `dollars_<label>_<CAT>` | `include_cat = TRUE` | Part of that price attributed to the category; `NA` for categories of the other side |

With `pivot = TRUE`, the identity columns are followed by `method` (the label), `dollars`,
and, when `include_cat = TRUE`, `dollars_<CAT>`. Rows are ordered by method, then by the
original row order. A single valuation gets the same long layout with one method.

Attributes: `total_budget`, `budget_split` (from `config`), `methods` (labels, in order),
`batting_categories`, `pitcher_categories`.

---

## Calculation

### Step 1: Check inputs and name the methods

| `units` attribute | Default label | Total column | Category columns |
|---|---|---|---|
| `"sgp"` | `sgp` | `total_par` | `par_<CAT>` |
| `"zscore"` | `zscore` | `total_zar` | `zar_<CAT>` |
| `"budget_fraction"` | `pvm` | `total_pvm` | `pvm_<CAT>` |

- **Single valuation:** use the default label.
- **Named list:** the names are the labels. Blank or repeated names abort with
  `rotostats_error_invalid_parameter`.
- **Unnamed list:** labels are `A`, `B`, `C`, and so on, with
  `rotostats_warning_unnamed_valuation_list`.

`sgp()` and `zaa()` output is rejected here because its `anchor` is not `"replacement"`.

Elements of a list must describe the same players: the same `player_id`, `player_type`, and
`rostered` values in the same order. `rostered` is identical whenever the valuations came
from one `replacement_level()` result.

### Step 2: Divide the budget between the sides

```r
total_budget <- config$n_teams * config$budget
hitters      <- rostered & player_type == "batter"
pitchers     <- rostered & player_type == "pitcher"

# share of the money that goes to hitters
split <- if (units == "budget_fraction") {
  sum(cat_pct[batting_categories])        # attr(valuation, "cat_pct")
} else {
  config$budget_split
}

alloc_h <- total_budget * split       - sum(hitters)     # after $1 each
alloc_p <- total_budget * (1 - split) - sum(pitchers)
```

PVM's category weights already state how much of the budget each side gets. With
`pvm(cat_pct = "auto")` that equals `budget_split`; with `"equal"` or custom weights it is
whatever the caller chose, so PVM uses its own weights and not `config$budget_split`.

### Step 3: Price each rostered row

The same rule applies to every method:

```r
val          <- pmax(total, 0)
dollars[hitters]    <- 1 + alloc_h * val[hitters]  / sum(val[hitters])
dollars[pitchers]   <- 1 + alloc_p * val[pitchers] / sum(val[pitchers])
dollars[!rostered]  <- 0
```

In a league that scores no categories on one side, that side's rostered rows cost $1 each and the
other side gets the rest of the budget, whatever `budget_split` or PVM's weights say.

It follows that, apart from floating-point error:

- prices sum to `total_budget`;
- hitters receive exactly `split` of it, when both sides are scored;
- every rostered row costs at least $1, and rows at or below replacement cost exactly $1.

Dividing within each side keeps the split exact for PVM too. `total_pvm` sums to 1 over rostered
players with `sub_replacement = "clip"`, but not with `"negative"`, where dividing across the sides
would move money between them.
Clipping at 0 matters too: `pvm(sub_replacement = "negative")` returns negative totals.

### Step 4: Attribute the price to categories (`include_cat = TRUE`)

```r
# weight of category c for row i, over the row's own side's categories
w[i, c] <- pmax(value[i, c], 0)                # par_<CAT>, zar_<CAT>
w[i, c] <- pmax(pvm[i, c] * cat_pct[c], 0)     # PVM

dollars_cat[i, c] <- dollars[i] * w[i, c] / sum(w[i, ])
```

Category dollars sum to the row's price. The exception is a rostered row with no positive
category: its price is $1 and all its category dollars are 0, since no category earned it.
Unrostered rows get 0 in their own side's categories.

These are attributions, not prices for buying a category.

---

## Errors and warnings

Checks run in this order. All classes are registered in `plans/error-messages.md`.

| Condition | Class |
|---|---|
| `include_cat` or `pivot` is not a single non-missing logical; list names blank or repeated | `rotostats_error_invalid_parameter` |
| `config` is not a `league_config`, or lacks `budget`, `n_teams`, or `budget_split` | `rotostats_error_missing_config_field` |
| `config$budget_split` outside (0, 1) | `rotostats_error_invalid_budget_split` |
| `valuation` is empty, or an element is not a data frame | `rotostats_error_invalid_valuation` |
| `units` is missing or not one of the three above | `rotostats_error_invalid_valuation_units` |
| `anchor` is not `"replacement"` | `rotostats_error_invalid_anchor` |
| A required column is missing, `rostered` has `NA`, or PVM lacks `cat_pct` | `rotostats_error_invalid_valuation` |
| A valuation's categories differ from the config's | `rotostats_error_category_mismatch` |
| List elements differ in players, order, or `rostered` | `rotostats_error_valuation_mismatch` |
| Unnamed list (warning) | `rotostats_warning_unnamed_valuation_list` |
| `alloc_h <= 0` or `alloc_p <= 0` on a side that is scored | `rotostats_error_negative_allocatable_budget` |
| `sum(val)` is 0 for the rostered hitters or pitchers of a scored side | `rotostats_error_zero_pool` |

Because `zaa()` output has a valid `units` but the wrong `anchor`, it reports the anchor
error, which tells the user what to do.

Prices sum to the budget by construction, so there is no reconciliation warning; a test
checks the sum instead.

---

## Tests

Use realistic inputs built through `replacement_level()`. `rate_projections()` and its
companions in `tests/testthat/helper-rate-fixtures.R` cover rate stats, and
`test-valuation-output.R` shows a league with combo slots and a two-way player.

For each of `par()`, `zar()`, `pvm()`, and `pvm(sub_replacement = "negative")`:

- prices sum to `n_teams * budget`, and hitters' prices to the expected split of it;
- rostered rows cost at least $1 and unrostered rows $0;
- a rostered player with more value than another on the same side never costs less;
- category dollars sum to the price, except for the documented $1 rows.

Also:

- a small hand-calculated example with exact expected prices;
- `pvm()` with custom `cat_pct` follows those weights, not `budget_split`;
- a two-way player's two rows are priced separately, each on its own side;
- `K/9` and `K%_BATTER` keep their names in `dollars_<label>_<CAT>`;
- valuations made with `include_raw = TRUE` give the same prices;
- the long layout holds the same numbers as the wide one, with and without `include_cat`;
- each error and warning in the table, by class.

Then check by eye on sample projections, and include the results in the report: the top 20
players per method, the hitter and pitcher totals, and the rank correlation between methods.
The highest prices should belong to recognizably elite players when real projections are used.

---

## Stage 2: Keepers

Keepers retained below market value leave more money to chase the remaining players, which
raises those players' prices. `adjust_keeper_inflation(dollars, keepers, config)` takes wide
`dollar_values()` output and adds the columns below. `dollar_values()` calls it when
`keepers` is supplied, before reshaping for `pivot`.

| Column added | Method | Description |
|---|---|---|
| `is_keeper` | both | `TRUE` for kept rows |
| `keeper_salary` | both | Contract price; `NA` for others |
| `dollars_<label>_adj` | `"salary_adjust"` | Price in the auction that remains; equals `dollars_<label>` for keepers |
| `surplus_<label>` | `"salary_adjust"` | `dollars_<label> - keeper_salary` for keepers; `NA` for others |

`config$keeper$method = "none"` adds only the first two. The long layout uses `dollars_adj`
and `surplus`. Category dollars stay attributions of the unadjusted price.

### Keeper settings in `league_config()`

- Remove the `"pool_shrink"` method. It had the user drop keepers before
  `replacement_level()`, which priced everyone else against full budgets and full rosters
  and left keepers with no row to report a surplus on. The remaining methods are
  `"salary_adjust"` and `"none"`; `"pool_shrink"` aborts with the existing
  `rotostats_error_invalid_keeper_config`, and the message names `"salary_adjust"`.
- `keeper = TRUE` means `method = "salary_adjust"` and `salary_col = "salary"`.
- In a list, `salary_col` defaults to `"salary"` and `keeper_col` is optional. `keeper_col`
  names a yes/no flag and is not used here. `rotostats_error_missing_keeper_salary_col` then
  applies only to a `salary_col` that is not a single non-empty string.
- `salary_col` names a column of `keepers`, not of the projections; correct the
  documentation and message that say otherwise.

### The `keepers` table

One row per kept player: `player_id`, the salary column, and optionally `player_type`.

- A two-way player's sides are kept separately, each with its own salary. When a kept
  `player_id` has two rows in `dollars`, `player_type` is required; without it, abort with
  `rotostats_error_missing_keeper_columns` and name the players. Keeping one side leaves the
  other in the auction. Keeping both takes two `keepers` rows.
- The same player and side listed twice, or a salary that is missing or negative, aborts
  with `rotostats_error_invalid_parameter`.

### Adjusted prices

For each method, inflate only the money above the $1 minimum:

```r
open      <- rostered & !is_keeper
open_cap  <- total_budget - sum(keepers$salary) - sum(open)   # every keeper's salary
mult      <- open_cap / sum(dollars[open] - 1)
adj[open] <- 1 + (dollars[open] - 1) * mult
adj[!rostered & !is_keeper] <- 0
```

Multiplying whole prices instead would push rostered players under $1 when keepers are
overpaid. With this rule, open players' prices plus all keeper salaries sum to
`total_budget`.

- `open_cap <= 0` aborts with `rotostats_error_negative_allocatable_budget`.
- No open player priced above $1 aborts with `rotostats_error_zero_pool`.
- `mult < 1`, meaning keepers cost more than they are worth, warns with
  `rotostats_warning_negative_inflation`.

**Keepers outside the rostered set.** A kept player may be unrostered or have no row at all.
Their salary still counts. Those with no row are named in
`rotostats_warning_keeper_player_not_found`. The number of priced players is not reduced to
make room for them: about one extra player near $1 stays priced for each, which moves only a
few dollars.

`keepers` supplied while `config$keeper` is `FALSE`, which `keeper = list(is_keeper = FALSE)` also
means, aborts with `rotostats_error_keeper_config_missing`. A missing `player_id` or salary column aborts with
`rotostats_error_missing_keeper_columns`.

### Tests

- Example: a 12-team, $260 league with 20 rostered keepers worth $500 on $300 of salary and
  276 roster spots has `mult = 2564 / 2364`, so a $30 player becomes $32.45 and a $1 player
  stays at $1.
- Open prices plus salaries sum to the budget with underpaid keepers, overpaid keepers, and
  a keeper who has no row; no open rostered player is under $1.
- Keepers paid exactly their price leave the other prices unchanged.
- Only the pitching side of a two-way player is kept; both sides are kept at different
  salaries; `player_type` is left out.
- Several methods at once, each with its own `mult`; wide and long layouts agree.
- `league_config(keeper = TRUE)` works with `dollar_values()` unmodified.
- Each error and warning above, by class.

---

## Why this measure

Budget-proportional allocation is the standard answer to "at what price is this player worth
buying?": a player gets the share of the money equal to their share of above-replacement
value on their side.

Several methods are priced at once because none is best everywhere. SGP needs recent league
history; z-scores and PVM do not. Where methods disagree on a player, the price is
uncertain and a bid should be cautious.

The 60% hitter share is the league owner's chosen default, not an estimate. A league with
its own spending history should pass its own `budget_split`.

## Known limits

- **Prices are linear in value.** Real auctions pay a premium for stars and a discount near
  replacement. The order of players is unaffected; the dollar levels are approximate.
- **`rostered` comes from `replacement_level()`'s ranking, not from the method being
  priced.** A few unrostered players therefore have more value under a given method than
  some rostered ones, yet are priced at $0. They sit near replacement, where prices are
  close to $1. This keeps the priced player pool identical across methods.
- **Replacement level matters most at the bottom.** Small errors there change which players
  are worth more than $1.
- **Historical check, when prices are available:** compare prices with past auctions by rank
  correlation. A weak match points to the denominators, the replacement level, or
  `budget_split`.
