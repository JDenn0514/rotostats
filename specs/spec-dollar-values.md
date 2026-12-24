# Metric Spec: Auction Dollar Values (`dollar_values()`)

> **Status:** Stage 1 ready to build · Stage 2 (keepers) needs the decisions listed there
> **Last revised:** 2026-12-24

## Purpose

Convert above-replacement valuations (`par()`, `zar()`, `pvm()`) into auction dollars by
dividing the league's budget in proportion to value. One call can price several methods
side by side.

The work has two stages, each its own commit:

1. **Core:** `dollar_values()` without keepers. Everything up to "Stage 2" below.
2. **Keepers:** `adjust_keeper_inflation()` and the `keepers` argument. Start only after the
   open decisions in that section are settled.

Out of scope: `calibrate_budget_split()`, a combined price for two-way players, and a
simulation study (the function is a deterministic calculation; tests cover it).

## Surfaces

- **Read:** `R/valuation-output.R` (the shared layout), `R/par.R`, `R/zar.R`, `R/pvm.R`,
  `R/league-config.R`, `R/replacement.R`, `plans/error-messages.md`.
- **Write, stage 1:** `R/dollar-values.R`, `tests/testthat/test-dollar-values.R`.
- **Write, stage 2:** `R/keeper-inflation.R`, `tests/testthat/test-keeper-inflation.R`.
- **Also update:** generated `man/` pages, `NEWS.md`, `ARCHITECTURE.md`,
  `plans/error-messages.md`.
- **Leave unchanged:** the behavior of the valuation functions, `replacement_level()`, and
  `league_config()`. `budget_split` already exists there, validated, with default `0.60`.
  Report a bug found in them instead of changing results as part of this work.

The roxygen comments in `R/replacement.R` say `dollar_values()` takes a `replacement_fn`
argument and supplies `position_assignments` on later passes. Neither is part of this
design; correct those comments.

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

- A two-way player has one batter row and one pitcher row. The key is `player_id` plus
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

It follows that, apart from floating-point error:

- prices sum to `total_budget`;
- hitters receive exactly `split` of it;
- every rostered row costs at least $1, and rows at or below replacement cost exactly $1.

Dividing within each side matters for PVM. `total_pvm` sums to 1 over all returned rows,
unrostered ones included, so dividing by the sum over all rostered players would move money
between the sides. On test data that gave hitters 54% where the weights called for 60%.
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
| `alloc_h <= 0` or `alloc_p <= 0` | `rotostats_error_negative_allocatable_budget` |
| `sum(val)` is 0 for the rostered hitters or pitchers | `rotostats_error_zero_pool` |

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

`adjust_keeper_inflation(dollars, keepers, config)` takes wide `dollar_values()` output and
adds keeper columns. `dollar_values()` calls it when `keepers` is supplied, before
reshaping for `pivot`.

| Column added | Description |
|---|---|
| `is_keeper` | `TRUE` for kept rows |
| `keeper_salary` | Contract price; `NA` for others |
| `dollars_<label>_adj` | Price in the auction that remains; equals `dollars_<label>` for keepers |
| `surplus_<label>` | `dollars_<label> - keeper_salary` for keepers; `NA` for others |

The long layout uses `dollars_adj` and `surplus`.

Why adjust: when keepers are retained below market value, the money saved chases the
remaining players and raises their prices.

### Open decisions

The earlier draft contradicted itself or the code on each of these. The proposals are
suggestions, not decisions.

1. **How keepers are matched.** `league_config()` defines `keeper_col` as a yes/no flag
   (default `"is_keeper"`), and the draft used it as the player ID column.
   *Proposal:* `keepers` has a `player_id` column, an optional `player_type`, and a salary
   column named by `config$keeper$salary_col`, or `salary` when that is `NULL`. `keeper_col`
   is not used here.
2. **Two-way keepers.** One salary may cover both rows.
   *Proposal:* require `player_type` when a kept `player_id` has two rows; for a player kept
   on both sides the caller splits the salary between two `keepers` rows.
3. **Inflation formula.** The draft multiplied whole prices, which can push rostered players
   under $1 when keepers are overpaid. *Proposal:* inflate only the money above the $1
   minimum:

   ```r
   open     <- rostered & !is_keeper
   open_cap <- total_budget - sum(keeper_salary) - sum(open)
   mult     <- open_cap / sum(dollars[open] - 1)
   adj[open] <- 1 + (dollars[open] - 1) * mult
   ```

   Open-market prices plus keeper salaries then sum to the league budget. With no keepers,
   `mult` is 1. With keepers on $0 salaries it is above 1.
4. **`method = "pool_shrink"`,** the default of `league_config(keeper = TRUE)`. The draft
   had the user remove keepers before `replacement_level()`. Their rows are then missing, so
   they cannot be flagged or given a surplus, and the remaining players are priced against
   the full budget and full rosters. *Proposal:* support `"salary_adjust"` and `"none"`
   only, and abort on `"pool_shrink"` with `rotostats_error_not_implemented`, naming
   `"salary_adjust"` as the alternative.
5. **Keepers outside the rostered set.** A kept player whose row is not `rostered`, or who
   has no projection, still uses money and a roster spot, so more players are marked
   `rostered` than there are open spots. *Proposal:* count the salary, warn with
   `rotostats_warning_keeper_player_not_found` for players with no row, and leave the
   number of priced players unchanged.

Classes already registered for this stage: `rotostats_error_keeper_config_missing`
(`keepers` supplied while `config$keeper` is `FALSE`),
`rotostats_error_missing_keeper_columns`, `rotostats_warning_keeper_player_not_found`, and
`rotostats_warning_negative_inflation` (`mult < 1`: keepers cost more than they are worth).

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
