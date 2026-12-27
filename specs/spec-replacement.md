# Metric Spec: Replacement Level (`replacement_level()`)

> **Status:** Draft · 2026-04-16
> **Q1 Conceptual:** Resolved · **Q2 Statistical:** Pending code audit · **Q3 Decision:** Pending validation

---

## Purpose

Compute per-position replacement-level stat lines that serve as the zero-dollar baseline for
PAR (Points Above Replacement) — the direct analog of WAR in rotisserie auction valuation. A
player who projects to exactly replacement level at their position has $0 value; positive PAR
drives auction dollar values.

---

## Formal Definition

`replacement_level()` identifies the **roster boundary player** at each position — the last
player who would realistically be rostered given league size and roster configuration — and
returns their projected stat line as the replacement level for that position.

**Roster boundary:** `n_teams × roster_slots[pos]` players deep in the projection pool,
sorted by a composite ranking (see Sort Key). This is the primary method; no hardcoded
discount constants.

**Boundary method:** Controlled by `boundary_method`:

- `"head_count"` (default): The roster boundary is determined by player count as above.
- `"playing_time"` _(not implemented yet)_: The replacement-level player is the one whose cumulative projected PA
  (hitters) or IP (pitchers) crosses the total league deployment threshold
  (`n_teams × roster_slots × mean_PA_per_slot`). Playing time is an input variable rather
  than a derived quantity, so no circularity is introduced. Use for projection vintages with
  many part-time or injured players.

**Boundary band:** Rather than a single boundary player, a symmetric band of ±K players
around the boundary is used. The replacement stat line for each counting stat is the mean of
players in the band; a rate stat is the mean weighted by its volume column (IP for ERA and
WHIP, AB for AVG; see Rate stat denominators). This smooths cliff effects from individual
outlier projections.

**Missing stats:** A player whose value is `NA`, `NaN` or infinite is left out of that stat
only. A rate is weighted by the playing time of the players who have the rate. When nobody in
the band has a value, the line is `NA`, never 0. One `rotostats_warning_missing_stat` per call
lists the affected stats and positions, counting only players averaged into a returned line.

Default K = 3 (band of 7 players). Override via `band_width` or `replacement_params$band_width_K`.

**Dynamic K cap:** `K_eff = min(K, floor(n_rostered_pos / 4))`. Prevents the band from
spanning more than 25% of the rostered pool at any position. Relevant for thin AL-only pools
(e.g., 12-team AL SS with only 12 rostered players).

**Cliff detection:** A cliff is a large gap in one stat between players in the lower half of
the band (the players below the boundary). The stat is HR for batters and ERA for pitchers, or
the first category on that side when those are not scored. With the lower half sorted best to
worst on that stat, `cliff_location` `j` is the place of the first player below the gap. The
players from `j` down are left out and the `j−1` better ones are kept. For lower-is-better
stats, "better" means lower. `cliff_magnitude` is the size of the gap in units of the stat, for
every method. When several gaps qualify, the one nearest the best value is used. The cliff
metric is returned in output for diagnostic purposes.

The band is ranked by overall value, not by the cliff stat, so players are kept or dropped by
their value in the stat rather than by their rank. A player missing the stat is ignored by
detection and stays in the band.

**When detection runs:** only when at least `cliff_min_n` (default 4) players in the lower half
have the stat. Otherwise the full band is used and `cliff_detected = FALSE` is reported. The
lower half holds at most `K_eff = min(K, floor(n_rostered_pos / 4))` players, so:

- With the default K = 3 detection never runs.
- With `cliff_min_n = 4` it needs K ≥ 4 and at least 16 rostered players at the position. A
  one-slot position in a 12-team league (K_eff ≤ 3) never qualifies; OF, SP and RP usually do.
- Lowering `cliff_min_n` also enables it, but judges a cliff on fewer players.

A talent gap within the upper half means rostered players there are genuinely better than the
boundary player, which is expected and correct, so it is never reported.

The cliff detection method is controlled by `cliff_method`. `band_values` are the non-missing
values of the full band of up to 2K+1 players. No method reports a cliff when they are all equal.

- `"mad"` (default): `gap >= cliff_threshold × stats::mad(band_values)`. `stats::mad()` already
  includes the 1.4826 factor, so it is not applied again. No dependencies; robust to up to 50%
  outliers in the band. `cliff_threshold` default 1.5. When the MAD is 0 (over half the band is
  tied) there is no scale to judge a gap by, and no cliff is reported.
- `"fisher_jenks"`: `classInt::classIntervals(band_values, n=2, style="fisher")`.
  Scale-agnostic; works identically for high-variance (ERA) and low-variance (SV) stats.
  Cliff confirmed when the split falls at or below the boundary player: the boundary player is
  in the better group and at least one lower-half player is in the worse one. The gap is
  measured from the next better player, who is the boundary player when the whole lower half is
  dropped (`j = 1`). It must be at least `cliff_gap_ratio_threshold × range(band_values)`,
  because a best split exists even in a smooth decline. Adds `classInt` dependency.
- `"gap_ratio"`: `cliff_stat = gap_between_adjacent / range(band_values)`. Non-parametric;
  no dependencies. Cliff threshold is `cliff_gap_ratio_threshold` (default 0.375, range
  0.35–0.40; requires calibration). Exposed as `cliff_gap_ratio_threshold` in return
  `params`.

**Positional adjustments (scarcity premiums):** After computing per-position replacement
levels, positional adjustments are computed as:

```
scarcity_premium[pos] = global_replacement_level − replacement_level[pos]
```

Positive values indicate scarce positions (C, SS); negative values indicate deep positions
(OF, 1B). This holds for every method. For lower-is-better categories (the league's
`inverse_categories`, else the package default) the difference is negated, so a higher
replacement ERA also makes a position scarcer.

The difference is taken per category, put on a common scale, and averaged over the categories.
Raw units are never averaged, because large-valued stats would dominate. The scale is
controlled by `positional_adjustment_method`:

- `"fvarz"` (default): Standard deviations. A counting stat is divided by its SD in the ranking
  pool; a rate stat by the SD of its volume-weighted contribution, after multiplying the
  difference by the average replacement line's IP / AB. These are the units players are compared
  in for position assignment. No additional dependencies. Produces the catcher inflation
  described in Known Validity Threat #6.
- `"sgp"`: Standings points: `scarcity_premium["C"] = +0.4` means that the replacement catcher
  costs 0.4 standings points more per category than the global-average replacement hitter. A rate
  stat counts by its effect on the team's rate, as in `sgp()`:
  `difference × volume / (team_volume + volume) / denominator`. Requires `sgp_denominators` for
  every scored category; aborts with `rotostats_error_missing_sgp_denominators` otherwise.
  Returns `positional_adjustments = NULL` on pass 1.
- `"dollar"`: The `"fvarz"` premium times the average budget per slot,
  `budget × budget_split / primary hitter slots` for hitters and
  `budget × (1 − budget_split) / pitcher slots` for pitchers. Budget and slots are both one
  team's, so the premium does not depend on league size. Does not require `sgp_denominators`.
- `"posblend"`: As `"fvarz"`, with a tuneable blend of two averages to compare with:
  `adjusted = pos_weight × (pos_avg - stat) + (1 - pos_weight) × (global_avg - stat)`, where
  `pos_avg` is the unweighted and `global_avg` the slot-weighted mean of the replacement lines on
  that side. Requires `pos_weight` (0–1). `pos_weight = 0` equals `"fvarz"`. The zero-sum shift
  cancels `pos_weight` for all hitters in the zero-sum pool, so it only matters for SP, RP and a
  split-pool C. No principled default; requires empirical calibration against auction prices.

**Missing stats:** When a replacement line is `NA` in a category because nobody in the band has
the stat, that category is left out of the position's average, and the position is left out of
the global level for that category. The premium stays a number. A position without any value gets
0 before the zero-sum shift.

**Normalized lines:** With `normalize_to_season = TRUE` the adjustments still come from the raw
lines and equal those with `FALSE`. SDs and SGP denominators are in raw units, and less playing
time at a position is part of its scarcity.

**Not used in prices:** `par()`, `zar()`, `pvm()` and `dollar_values()` do not read
`positional_adjustments`.

**Z-scores are never averaged across positions under any method.** Global replacement level
is derived within each method's own unit system.

If `sgp_denominators` are supplied but `positional_adjustment_method != "sgp"`, emit
`cli_inform()` when `verbose = TRUE`.

**Global replacement level** is computed separately for hitters and pitchers. The zero-sum
property is enforced as an internal assertion. When `catcher_adjustment_method = "split_pool"`,
catchers are on a separate budget and are excluded from the hitter zero-sum pool; the assertion
runs over non-catcher primary hitter slots only:

```r
zero_sum_positions <- if (catcher_adjustment_method == "split_pool") {
  setdiff(primary_hitter_slots, "C")
} else {
  primary_hitter_slots
}
check <- sum(zero_sum_positions_slots * scarcity_premium[zero_sum_positions])
if (abs(check) > 1e-6) cli::cli_abort("rotostats_error_zero_sum_violation", ...)
```

`primary_hitter_slots` = {C, 1B, 2B, 3B, SS, OF, DH} — UTIL, MI, CI excluded. DH is
included in every league type when it has a slot. Positions with `roster_slots = 0`
contribute nothing. `pitcher_slots` = {SP, RP}.

Hitters and pitchers are computed separately because their distributions are drawn from
different pools and are not on a common scale.

UTIL, MI (middle infield), and CI (corner infield) are combo slots — they have no
independent replacement pool and no independent positional adjustment. Players filling any
combo slot receive the scarcity premium of their assigned position from `position_assignments`.
The roster slot they occupy is irrelevant to valuation; every player has exactly one
valuation position.

**SP/RP separation:** Starters and relievers are always computed against separate replacement
levels, even in one-pool pitcher leagues. This avoids sorting circularity (SP and RP have
incomparable rate stats) and stat line incoherence (a blended SP/RP replacement ERA would be
uninterpretable). When `pitcher_slots` is a single integer, it is split by
`replacement_params$sp_rp_split_default` (60/40): SP slots are rounded to a whole number and RP
gets the rest, so 9 gives 5 SP and 4 RP. Boundaries, rostered flags and positional adjustments
all use this split.

If projection data includes an explicit SP/RP role column, it is used directly. If no role
column is present, a pitcher eligible at SP is an SP and one eligible only at RP is an RP. The
rest (bare `"P"`) are classified by projected IP: IP ≥ `sp_ip_threshold` (default 100) → SP;
lower or missing IP → RP.

**Batter or pitcher:** `player_type` decides which side a row is on, in any letter case. Without
it, a row eligible at SP, RP or P is a pitcher and any other row a batter. A batter row ignores
its pitching eligibility and the reverse. A single `"two_way"` row is valued as a pitcher when
it has pitching eligibility; use one row per side to value both. `zaa()`, `zar()`, `par()`,
`pvm()` and `sgp()` read a row's side the same way.

All diagnostic output — inference warnings, swingman flags, name match failures, and team
total divergence notices — is controlled by `verbose` (default `FALSE`).

Swingmen — pitchers with projected IP between 80 and 120 — are flagged in `cliff_metric$swingman`
regardless of whether role was explicit or inferred. If a swingman's inclusion shifts the band
mean ERA/WHIP by > 0.10, a `verbose`-gated note is emitted. No behavioral change.

**Rate stat ranking:** The ranking composite uses IP/AB-weighted rate stat contributions.
Method controlled by `boundary_rate_method`:

- `"raw_ip"` (default): Volume-weighted rate-stat differences with no league-depth denominator.
  Every rate stat is converted this way, then z-scored in the ranking pool like a counting stat.

  ```
  ERA_contribution  = (repl_ERA  − pitcher_ERA)  × pitcher_IP
  WHIP_contribution = (repl_WHIP − pitcher_WHIP) × pitcher_IP
  AVG_contribution  = (player_AVG − repl_AVG)    × player_AB
  ```

  **Which replacement rate:** pass 1 has none and uses the pool's volume-weighted mean rate.
  Every later pass uses **pass 1's** replacement rate at the player's position. The baseline is
  not re-estimated: a line averages only about seven players, so its ERA jumps when one of them
  crosses the boundary, and feeding that back into the ranking made most `"primary"` pools in
  testing never settle. The baseline can therefore differ from the final replacement rate.

  A player with zero or missing volume contributes 0. A player with no value in any scored
  category has no score. On a side without scored categories every player scores 0.

- `"sgp_pool"` _(not implemented yet)_: Todd Zola's SGP fixed-baseline-pool approach (Smart Fantasy Baseball). The
  other N−1 rostered pitchers form the baseline pool; a pitcher's ERA contribution is the
  marginal change in the pool's combined ERA/WHIP from adding that pitcher. Requires
  `sgp_denominators`. Partial circularity is managed by the existing iteration loop.

  **Invalid pairing — `"sgp_pool"` with `fixed_baseline` denominators:** When
  `boundary_rate_method = "sgp_pool"` and `sgp_denominators` are supplied,
  `replacement_level()` checks `attr(sgp_denominators, "rate_conversion")`. If the attribute
  value is `"fixed_baseline"`, the function aborts with `cli_abort()`
  (`rotostats_error_rate_method_mismatch`). The `"sgp_pool"` ranking method uses
  pool-blending denominator units, which are incompatible with `"fixed_baseline"`-calibrated
  denominators — those denominators are expressed in counting-equivalent ExER/ExWH/ExH units
  rather than the pool-blended units that `"sgp_pool"` ranking requires. The error message
  must name both the denominator method (`"fixed_baseline"`) and the ranking method
  (`"sgp_pool"`), and suggest either using `rate_conversion = "blended_pool"` in
  `sgp_denominators()` or switching to `boundary_rate_method = "raw_ip"`.

`expected_team_IP` and `expected_team_AB` are **not** used in ranking under either method;
they belong in `sgp()`. `league_history$team_season` is a validation signal only (see
divergence warning in League History section).

**Rate stat denominators** are determined automatically from a built-in lookup:

```r
RATE_STAT_DENOMINATORS <- c(
  AVG = "AB",  OBP = "PA",   SLG = "AB",   OPS = "PA",
  ERA = "IP",  WHIP = "IP",  "K/9" = "IP", "BB/9" = "IP", "HR/9" = "IP",
  SVHD = "G",  QS = "GS",
  "K%" = "PA", "BB%" = "PA",
  wOBA = "PA", xFIP = "IP",  SIERA = "IP",  FIP = "IP",  xERA = "IP",
  "SO/9" = "IP",  "SO/BB" = "BB",  BABIP = "AB",
  "K%_BATTER" = "PA",  "BB%_BATTER" = "PA",  "SO%_BATTER" = "PA",
  "K%_PITCHER" = "TBF", "BB%_PITCHER" = "TBF", "SO%_PITCHER" = "TBF"
)
```

`SVHD` and `QS` are counting totals in standard scoring and are not weighted unless
`rate_denominators` names them. The bare names `K%` and `BB%` use `TBF` for pitchers. A category
that is not in the lookup is treated as a counting stat; supply its volume column with
`rate_denominators = c(MyStat = "PA")`. `rate_stat_denominators()` (no arguments) returns the
lookup.

`rate_denominators` is stored, with uppercase names and values, as
`attr(result, "rate_denominators")`; the attribute is absent when the argument is `NULL`.
`zaa()`, `zar()` and `pvm()` apply it over the built-in lookup, `par()` passes it to `sgp()`, and
so does `sort_by = "sgp"`. An object without the attribute uses the built-in lookup alone.

**Output stat line:** Raw projected totals are returned by default (`normalize_to_season = FALSE`).
Set `normalize_to_season = TRUE` to normalize counting stats and playing time to a full-season
baseline: hitters to 600 PA (550 AB when `projections` has no `PA`), SP to 200 IP, RP to 70 IP.
Every counting stat and volume column on a line is scaled by the same factor, from the band's
mean playing time; rates do not change. A line without any playing time becomes `NA`. Hitters
need an `AB` or `PA` column, else the call aborts with `rotostats_error_missing_column`. Use when
projections are partial-season (call-up timing, injury returns). The return value carries
`attr(result, "stat_units")` set to `"raw_projected"` or `"full_season_normalized"`.
`par()`, `zaa()`, `zar()` and `pvm()` abort with `rotostats_error_stat_units_mismatch` on
normalized objects, because the projections they are compared with are not normalized.

IP is always included in pitcher `replacement_stats` even if not a scored category (needed
for rate stat weighting downstream).

**Z-score pool:** Z-scores are computed within two unified pools — one for all hitters, one
for all pitchers — each sized to `pool_size + K` players, where:

```
pool_size_p = config$n_teams × sum(config$pitcher_slots)
pool_size_h = config$n_teams × sum(config$roster_slots[primary_hitter_slots])
```

Both `sgp()` and `replacement_level()` derive these values from the internal `pool_sizes(config)` helper (see `plans/implementation/league-config-impl.md`) to avoid duplicating the formula.

`primary_hitter_slots` = {C, 1B, 2B, 3B, SS, OF, DH} — UTIL, MI, CI excluded (combo slots
have no independent pool; each player is counted once at their valuation position). The upper
K players are already within the rostered pool by definition; only the K-player lower
extension beyond the boundary adds new players. Position-specific z-score sub-pools are
explicitly rejected: computing z-scores within a single position produces compressed standard
deviations that overvalue rare skills at thin positions (e.g., SB from a catcher). Positional
scarcity enters through replacement-level subtraction per position, not through pool splitting.

Swingmen are in the pitcher pool like any other pitcher. SP and RP roles are set once, before the
first pass. Swingman status is flagged in `cliff_metric$swingman` (informational only).

---

## Why This Measure

PAR requires a zero-dollar baseline — a level of production available for $1 on the auction
market. The roster boundary is the correct conceptual choice: it represents production that
any owner can acquire without sacrificing meaningful value. Players above this line have
positive auction value; players at or below it are freely replaceable.

Per-position replacement levels are required (not a global hitter threshold) because the
roster boundary player varies substantially by position in AL-only leagues. The 10th AL
catcher is a meaningfully weaker player than the 10th AL first baseman. A global threshold
systematically undervalues scarce positions (C, SS) and overvalues deep ones (OF, 1B),
producing mispriced auction targets — a documented failure mode in the previous Python
implementation.

The boundary band (vs. a single boundary player) reduces sensitivity to individual projection
outliers at the roster fringe. The cliff detection protects against bands that span a genuine
talent gap — including a player clearly below a cliff in the "replacement" aggregate would
understate true replacement level.

The optional `replacement_from_prices()` function (average $1 player, after removing keepers or
those who far outperformed the rest) provides an empirical cross-check on the
boundary-derived replacement level. It is a validation layer, not the primary method.

---

## Assumptions

| Assumption | Testable? | How to Test / Basis |
|---|---|---|
| Roster boundary is the correct conceptual definition of replacement level | Theoretical | Standard sabermetric / rotisserie practice; equivalent to WAR replacement level construction |
| Per-position replacement levels correctly capture positional scarcity | Yes | Compare C/SS scarcity premiums to observed auction price premiums for those positions |
| Boundary band smoothing improves stability vs. single boundary player | Yes | Compare year-over-year variance of band-derived replacement stats vs. single-player-derived; lower variance = better |
| Dynamic K cap (`K_eff = min(K, floor(n_rostered_pos/4))`) prevents band spanning >25% of the pool | Yes | Verify K_eff < K at thin positions (C, SS in AL-only); check that replacement stats remain stable |
| Warm-started coordinate descent converges to a self-consistent fixed point within `max_iter` passes | Partially | Confirmed industry practice (FanGraphs auction calculator, Mastersball PVM); validate convergence rate on Moonlight Graham data |
| 60/40 SP/RP slot split is a reasonable default when `pitcher_slots` is a single number | Partially | Compare to empirical SP/RP roster compositions in historical Moonlight Graham seasons |
| Projected IP ≥ 100 correctly classifies SP vs. RP when explicit role flags are absent | Partially | The IP distribution for pitchers is bimodal (starters ~150–180 IP, relievers ~55–70 IP); 100 IP sits reliably in the trough. Validate by comparing inference-based classifications to known role flags. Swingmen (80–120 IP) are flagged regardless. |
| Raw projected totals (not full-season normalized) are the correct output by default | Theoretical | Downstream `sgp()` uses raw projected stats; normalization would double-apply playing time weighting |
| IP-weighted ERA/WHIP quality differences (raw_ip method) rank pitchers nearly independently of league depth | Yes | Verify a fixed-quality pitcher's composite rank is stable across simulated 10-team and 15-team leagues (Study E) |
| Rate stat denominators are correctly inferred from category names | Theoretical | Lookup is fixed; correctness is definitional for standard stats. Custom stats require explicit override. |
| AB-weighted AVG (`sum(H) / sum(AB)`) correctly aggregates batting average across band | Yes | Trivially correct by construction; verify no floating-point edge cases with very small AB |
| Statistical trim (`iqr`, `mad`, `kde`) correctly identifies $1 players who outperformed replacement level | Partially | When `is_keeper` is available, compare statistically-trimmed pool to the keeper-flag-excluded pool; large divergence indicates mis-calibration |
| Historical team IP/AB mean from `league_history$team_season` is more accurate than projection-derived sum | Partially | Compare projection-derived sum to historical mean; divergence >15% triggers warning |

---

## Interface

### Inputs

```r
replacement_level(
  projections,               # data frame of projected player stats
  config,                    # league_config object (see plans/league-config-impl.md)
  sort_by = "zscore",        # "zscore" or "sgp"
  sgp_denominators = NULL,   # sgp_denominators object; required if sort_by = "sgp"
  boundary_method = "head_count",           # "head_count" ("playing_time" is planned)
  seed_method = "hierarchy",               # "hierarchy" ("historical_priors" is planned)
  positional_adjustment_method = "fvarz",  # "fvarz" | "sgp" | "dollar" | "posblend"
  pos_weight = NULL,                       # numeric 0–1; required when positional_adjustment_method = "posblend"
  boundary_rate_method = "raw_ip",         # "raw_ip" ("sgp_pool" is planned)
  cliff_method = "mad",                    # "mad" | "fisher_jenks" | "gap_ratio"
  cliff_gap_ratio_threshold = 0.375,       # numeric; used by "gap_ratio" and "fisher_jenks"
  catcher_adjustment_method = "split_pool", # "split_pool" | "positional_default" | "none"
                             #   ("partial_offset" is planned)
  sp_ip_threshold = 100,     # projected IP cutoff for SP/RP inference when role column is absent
  normalize_to_season = FALSE, # logical: normalize counting stats to full-season baseline
  band_width = NULL,         # integer K (symmetric band half-width); NULL = use replacement_params default
  cliff_threshold = 1.5,     # numeric: smallest gap for cliff_method = "mad", in MADs
  rate_denominators = NULL,  # named chr vector, e.g. c(MyStat = "PA"); extends built-in lookup
  league_history = NULL,     # required if sort_by = "sgp"; see League History section
  trim_method = NULL,        # planned; anything but NULL aborts
  multi_pos = "highest_par", # "highest_par" | "primary" | "custom" ("all" is planned)
  position_assignments = NULL, # named chr vector (player_id → position): starting positions
  replacement_params = list(), # named list overriding entries in default_replacement_params
  max_iter = 25L,            # integer: max iteration passes for convergence
  tol = 0.01,                # numeric: convergence tolerance, in units of each stat
  verbose = FALSE            # logical: if TRUE, emit all diagnostic messages and warnings
)
```

**Not implemented yet.** `boundary_method = "playing_time"`, `seed_method = "historical_priors"`,
`boundary_rate_method = "sgp_pool"`, `multi_pos = "all"`,
`catcher_adjustment_method = "partial_offset"`, and the $1 calibration check (`trim_method`,
`calibration_min_n`) abort with `rotostats_error_not_implemented`, before any check of the inputs
they need. `trim_method` defaults to `NULL`. Text about these options below is a design, not a
description of the code.

**`projections` required columns:**

| Column | Type | Required | Notes |
|---|---|---|---|
| `player_id` | character | yes | MLBAM ID preferred; the two rows of a two-way player share it |
| `player_name` | character | yes | For display and fallback matching |
| `pos_eligibility` | character | yes | Pipe-delimited: `"C"`, `"1B|3B"`, `"SP|RP"`; commas and slashes are converted. First position is primary. |
| `league` | character | yes | `"AL"` or `"NL"`. Rows with none (`NA` or blank) are dropped with `rotostats_warning_missing_league`, for every `league_type`; if no row has one, abort with `rotostats_error_empty_league_pool` |
| `[stat]` | numeric | yes | One column per scored category, matched in any letter case |
| `IP` | numeric | pitchers | Required when pitcher categories are scored |
| `AB` | numeric | hitters | Required when a hitter rate stat is scored |
| volume columns | numeric | rate stats | The column behind each scored rate stat, e.g. `PA` for OBP; see Rate stat denominators |
| `player_type` | character | no | `"batter"` or `"pitcher"`; see Batter or pitcher |
| `role` | character | no | `"SP"` or `"RP"` if source provides it; inferred from IP otherwise |

Validation at function entry using `checkmate`:

```r
checkmate::assert_data_frame(projections, min.rows = 1)
checkmate::assert_names(names(projections),
  must.include = c("player_id", "player_name", "pos_eligibility", "league",
                   stats_required))
checkmate::assert_character(projections$pos_eligibility)
checkmate::assert_subset(projections$league, c("AL", "NL"))
```

### League History (`league_history`)

An optional `league_history` object constructed via `league_history()` — see
`plans/implementation/league-history-impl.md` for schema. Supply when you have historical
data. `replacement_level()` passes it to `sgp()` when `sort_by = "sgp"`, compares
`$team_season$IP` / `$AB` with the projections, and compares the names in `$prices` with the
projected players. Both comparisons only warn, and only with `verbose = TRUE`.

**`$prices` — $1 calibration check** _(not implemented yet)_**:** Players who sold for $1 but outperformed replacement
level (breakouts, injury recoveries, below-market keepers) are excluded before computing
the trimmed mean. All rows are used with equal weight — no window parameter is provided.
The caller is responsible for filtering to the desired years before passing (e.g., exclude
2020, restrict to last 3 seasons).

The exclusion rules below are the ones `replacement_from_prices()` uses.

**Exclusion mechanism:** When `is_keeper` is present in `$prices`, flagged players are removed exactly —
no statistical trim is applied. When `is_keeper` is absent, `trim_method` controls outlier
removal from the $1 pool:

- `"iqr"` (default): remove players whose score is above Q3 + 1.5 × IQR (Tukey fence). Works
  for all league types. The score is defined under `replacement_from_prices()`.
- `"mad"`: remove players above median + 3 × MAD of the scores. More robust for
  heavily right-skewed distributions.
- `"kde"`: detect the trough between the genuine-$1 cluster and the overperformer cluster
  via kernel density estimation; remove all players above the trough. Errors with an
  informative message if no trough is detectable — use `"iqr"` or `"mad"` instead.
  Future implementation: GMM (Gaussian mixture model) as `trim_method = "gmm"`.

**Trim method selection guidance:**

| Condition | Recommended method |
|---|---|
| `is_keeper` column available | Exact exclusion; `trim_method` ignored |
| `is_keeper` absent, < 3 seasons | `"iqr"` — most robust in small samples |
| `is_keeper` absent, ≥ 3 seasons, high keeper density | `"mad"` — robust to right-skewed $1 pools |
| `is_keeper` absent, ≥ 3 seasons, bimodal structure expected | `"kde"` — detects cluster boundary directly; errors rather than producing a silent bad estimate |

After exclusion, if fewer than `calibration_min_n` players remain,
`rotostats_warning_calibration_suppressed` is emitted.

Names are compared after normalizing them:
1. Decompose Unicode to NFD (`stringi::stri_trans_nfd()`)
2. Strip combining diacritical marks (`stringi::stri_replace_all_regex("\\p{Mn}", "")`)
3. Convert to lowercase (`tolower()`)
4. Remove non-alphanumeric, non-space characters (`str_replace_all("[^a-z0-9 ]", "")`)
5. Collapse multiple spaces (`str_squish()`)

Mismatched player names are reported when `verbose = TRUE`; silent otherwise.

**`$team_season$IP` / `$AB` — playing-time validation:** When `IP` and `AB` columns are
present in `$team_season`, `replacement_level(verbose = TRUE)` warns if the projection-derived sum
diverges from the historical mean by more than `ip_ab_divergence_tol` (default 15%) — a
signal that either the projection vintage is unusual or the historical data is stale.
Historical team totals are **not** used in ranking under either `boundary_rate_method`.

### `replacement_params`

All numeric constants are accessible and overridable via a `replacement_params` named list.
Export `default_replacement_params` for inspection.

```r
default_replacement_params <- list(
  band_width_K          = 3L,         # sweep: 1:5
  cliff_threshold       = 1.5,        # sweep: seq(0.5, 3.0, 0.25)
  cliff_min_n           = 4L,         # sweep: 3:6
  sp_ip_threshold       = 100,        # sweep: c(80, 90, 100, 110, 120)
  sp_rp_split_default   = c(SP = 0.60, RP = 0.40),
  ip_ab_divergence_tol  = 0.15,       # sweep: c(0.10, 0.15, 0.20)
  convergence_eps       = 0.01,       # sweep: c(0.001, 0.01, 0.05)
  convergence_max_iter  = 25L,
  cycle_history_window  = 5L
)
```

Override specific entries: `replacement_params = list(band_width_K = 2L)`. The arguments
`band_width`, `cliff_threshold`, `sp_ip_threshold`, `max_iter` and `tol` correspond to the entries
`band_width_K`, `cliff_threshold`, `sp_ip_threshold`, `convergence_max_iter` and
`convergence_eps`. The argument wins when the caller gives it; an argument left at its default
does not override the entry. Unknown, unnamed or repeated names abort with
`rotostats_error_invalid_parameter`, and so does an `sp_rp_split_default` that lacks SP or RP or
does not add up to 1. `calibration_min_n` is not an entry until the calibration check exists.

### Outputs

```r
list(
  replacement_stats      = <data frame: position × stat>,
  positional_adjustments = <named numeric vector or NULL>,
  cliff_metric           = <data frame: position, cliff_detected, cliff_location,
                            cliff_magnitude, swingman, n_band_players>,
  two_way_players        = <character vector: player_ids with PAR > $0 in both roles>,
  pool_diagnostics       = <list: position_sd_ratio per position and category>,
  method                 = "boundary_band",
  params                 = list(converged, iterations, delta, n_teams, roster_slots,
                                band_width, cliff_threshold, sort_by, multi_pos,
                                sp_rp_split_default, stat_units,
                                catcher_adjustment_method, method)
)
```

**`replacement_stats` data frame** (one row per position):

| Column | Type | Notes |
|---|---|---|
| `position` | character | The non-combo keys of `roster_slots` with a slot, plus SP and RP |
| `[stat]` | numeric | One column per category, uppercase; `NA` for categories of the other side |
| `IP`, `AB`, `PA`, ... | numeric | Mean volume of the band: the columns behind the scored rate stats, and `IP` for pitcher positions |
| `OBP`, `SLG` | numeric | Only when OPS is scored; `par()` needs them |
| `n_band_players` | integer | Number of players averaged into this replacement line |
| `cliff_detected` | logical | Whether cliff detection truncated the band |

`replacement_stats` is always position-indexed — two-way players do not appear as rows.

**Output attributes:**

```
attr(result, "stat_units")           = "raw_projected" | "full_season_normalized"
attr(result, "config")               = the league_config object passed at call time
attr(result, "projections")          = the projections, uppercase names, limited to config$league_type
attr(result, "position_assignments") = named character vector (player_id → position), one per row
attr(result, "rostered")             = logical, one per row: inside the league's roster spots,
                                       combo slots included
attr(result, "rate_denominators")    = the rate_denominators argument, uppercase; absent if NULL
attr(result, "converged"), "cycle_detected", "iterations", "delta"
```

`rostered` marks the best `n_teams × slots` players at each position, then fills MI, CI and any
other combo slot from the best remaining hitters. `zaa()`, `zar()` and `pvm()` build their pools
from it, and `dollar_values()` prices the rows it marks.

`config` and `projections` allow downstream functions (`zar()`, `zaa()`) to
extract both without requiring users to supply them again. `replacement_stats`,
`position_assignments` and `rostered` always come from the same pass.

`positional_adjustments` is `NULL` on pass 1 when `positional_adjustment_method = "sgp"`, so
only with `max_iter = 1`. Otherwise it is a named numeric vector of `scarcity_premium` values
indexed by position name.

`pool_diagnostics$position_sd_ratio`: ratio of each position's within-pool SD to the global
SD for each scored category. SP and RP each use the pitchers in that role. A ratio significantly below 1.0 on counting stats indicates
pool compression (a construction issue); a ratio near 1.0 with inflated prices indicates a
genuine scarcity premium. Used to distinguish the two for catcher calibration.

---

## Multi-Position and Two-Way Player Handling

**Multi-position eligibility** (`multi_pos`):

- `"highest_par"` (default): A multi-eligible player is assigned to the position where their
  PAR is highest (equivalently, where positional scarcity is greatest). This is the correct
  default for auction valuation.
- `"primary"`: Assign to the first position in `pos_eligibility` that has a slot in the league.
  `position_assignments` is ignored.
- `"all"` _(not implemented yet)_: Compute separate replacement-level comparisons for every
  eligible position. See `spec-replacement-multi-pos-all.md`.
- `"custom"`: Caller supplies an explicit position assignment vector via `position_assignments`,
  which is kept unchanged. Without one it gives the same positions as `"primary"`.

**How `"highest_par"` moves players** (from pass 2 on):

- **Common scale.** Each category's difference from the replacement line is divided by the
  ranking pool's standard deviation; rate stats count as `(rate − replacement rate) × volume`.
  These z-score units are used for both `sort_by` values, so `sort_by = "sgp"` ranks players by
  SGP but compares positions by z-score. `two_way_players` uses the same sum.
- **One move at a time.** Both replacement lines are updated after each move. Moving everyone at
  once sent all of them to the weakest position and back again on the next pass.
- **Judged after the move.** A player moves only if PAR is still higher with the player counted
  at the new position. Judged against the line before the move, a player near the boundary can
  prefer whichever position they are not at.
- **Roster minimum.** A position already at its number of roster spots cannot lose a player.
- **One active position.** A player with only one eligible position that has a slot is assigned
  to it from pass 1.

**Pass-1 bootstrap (seed):** `position_assignments`, when given, are the starting positions.
Otherwise the seed is determined by `seed_method`:

- `"hierarchy"` (default): Each player starts at the first listed position that has a slot. A DH
  with none starts at the position with the most slots. It does not use the scarcity order
  C > SS > 2B > 3B > 1B > OF.
- `"historical_priors"` _(not implemented yet)_: Per-position replacement-level z-scores
  calibrated from `league_history` data seed the first pass. See
  `spec-replacement-historical-priors.md`.

**Short starting positions:** the starting positions may leave a position without enough players
(say, most shortstops are listed as `"2B|SS"`). With `multi_pos = "highest_par"`,
`fill_short_positions()` moves eligible batters there on pass 1, before any replacement line is
computed. It moves the fewest players that fill every position, in a chain if needed (an SS taken
from 2B is replaced by a 3B|2B player), and never leaves another position short. Players their
starting position has no roster spot for go first, best score first. A message lists the moves.
If no assignment fills every position, the call aborts with `rotostats_error_pool_too_small`, which
names the positions where another eligible player would help. `"primary"` and `"custom"` move
nobody and abort when a position has too few players.

**Replacement level computation uses the same position assignments as player valuation.**
When `multi_pos = "highest_par"`, the replacement-level player at position P is the Nth-best
player assigned to P under current PAR estimates. Each player appears in exactly one
position's pool. This ensures replacement levels are self-consistent with valuations: a 2B/SS
player assigned to SS counts toward SS pool depth, correctly reducing apparent SS scarcity.

**Convergence criterion** (managed internally by `replacement_level()`):

1. **Primary:** Zero players change their assigned position between passes N and N+1
   (`all(new_assignment == old_assignment)`)
2. **Secondary:** `max(abs(new_repl_stats - old_repl_stats)) < tol` (default `tol = 0.01`):
   the largest change in any replacement stat, in units of the stat, not in SGP.

Both conditions must hold simultaneously. Hard cap: `max_iter` passes (default 25). If the
cap is reached, emit `rotostats_warning_convergence_not_reached` and return the last pass with
`converged = FALSE`. Non-convergence is a warning, not an error, following `lme4` convention.

**Settling:** Players move one at a time. Three rules make the moves end (#98):

1. A moved player is ranked with their score at the new position right away. The score depends on
   the position, because rate stats count against its pass-1 replacement rate. With the score of the
   old position, the next pass would rank the player differently and could send them back.
2. When the assignments return to earlier ones within a pass, gains up to the smallest in that loop
   no longer count.
3. The pool means and SDs are measured again on every pass, until the assignments change back to
   ones used on one of the last `cycle_history_window` passes. From then on they are held.

**Cycles:** When the assignments still change back to earlier ones after rule 3, or do so at all with
`sort_by = "sgp"`, they would repeat forever. The last pass run is returned, not a
"best" one, with `converged = FALSE`, `attr(result, "cycle_detected") = TRUE` and
`rotostats_warning_assignment_cycle` (which also carries the class
`rotostats_warning_convergence_not_reached`). A cycle is never reported as convergence.

Position assignment circularity (when `multi_pos = "highest_par"`) and SGP circularity
converge in the same iteration loop — no separate loop is needed. With `sort_by = "zscore"` the
rate baseline is fixed after pass 1, so the position assignments, and the pool means and SDs that
follow from them, are the only things that change between passes.

**Note on pass count and seed quality:** The number of passes to convergence is dominated by
multi-position reassignment churn, not by z-score seed quality at thin positions. A catcher or
shortstop with no multi-position eligibility is assigned on pass 1 and never moves; their
replacement level stabilizes within the first passes. At least 2 passes are always run, and usually 3
when a rate stat is scored. The rest reflects how long it
takes 2B/SS and CI/MI multi-eligible players to settle into their highest-PAR positions. Poor
seed quality at thin positions (C, SS) delays convergence of the replacement *stat line* but
does not delay convergence of *assignments* — the two criteria are distinct. In practice, thin
positions converge in 1–2 passes because there are few multi-eligible players competing for
those slots.

**Two-way players:**

Hitting and pitching roles are always computed separately. A two-way player has one hitter row and
one pitcher row, valued, rostered and priced as two players (see `spec-dollar-values.md`).

`two_way_players` in the return list: character vector of `player_id` values with PAR > 0 in
both roles, computed before any season normalization. A player whose only row is typed `"batter"`
or `"pitcher"` is not listed. Informational.

---

## Sort Key and Circularity

The sort key determines player ranking, which determines who sits at the boundary.

**`sort_by = "zscore"` (default):** Players ranked by composite z-score across projected
stats. Self-contained — no upstream dependency on `sgp()`. This is the default and enables
`replacement_level()` to run without `sgp_denominators`.

**`sort_by = "sgp"` (optional):** Players ranked by total SGP. Requires `sgp_denominators`
(named numeric vector from `sgp_denominators()`). The ranking depends on per-player SGP,
which depends in turn on the current replacement stat line — directly via `multi_pos`
reassignment churn under `multi_pos = "highest_par"`. This is the circular dependency the loop
resolves. `league_history` is required too, and `rate_denominators` are passed on to `sgp()`.

**Circularity resolution:** Iteration is managed internally by `replacement_level()`. The
caller computes `sgp_denominators` once from `league_history` and passes them in; the loop
itself runs inside the function:

1. **Pass 1:** Rank players by composite z-score, identify boundary, compute initial
   replacement stats and position assignments.
2. **Pass N (N ≥ 2):** With `sort_by = "sgp"`, call `sgp()` internally to derive per-player
   `total_sgp`; re-rank by `total_sgp`; identify the new boundary; recompute replacement
   stats; re-evaluate multi-position assignments (when `multi_pos = "highest_par"`).
3. Repeat pass N until the convergence criteria above are met or `max_iter` is reached
   (2–3 passes typical).

`sgp_denominators` are calibrated once outside the loop and do not change between iterations
— what updates each pass is per-player SGP totals (via re-ranking) and position assignments.
Position assignment circularity and SGP-ranking circularity converge in the same loop; no
separate loop is needed.

`replacement_level()` is deterministic for fixed inputs. Downstream callers (`par()`, `zar()`,
`pvm()`) consume its output and do not orchestrate the loop.

---

## Error Handling

| Condition | Handler | Class |
|---|---|---|
| Missing required column in `projections` | `cli_abort()` | `rotostats_error_missing_column` |
| Wrong column type (e.g., `avg` is character) | `cli_abort()` | `rotostats_error_wrong_column_type` |
| An option that is not built was requested | `cli_abort()` | `rotostats_error_not_implemented` |
| `replacement_params` has an unknown, unnamed or repeated entry, or an invalid `sp_rp_split_default` | `cli_abort()` | `rotostats_error_invalid_parameter` |
| No player in the league pool | `cli_abort()` | `rotostats_error_empty_league_pool` |
| `sort_by = "sgp"` but `sgp_denominators` is NULL | `cli_abort()` | `rotostats_error_missing_sgp_denominators` |
| `positional_adjustment_method = "sgp"` but `sgp_denominators` is NULL or lacks a scored category | `cli_abort()` | `rotostats_error_missing_sgp_denominators` |
| `n_teams × roster_slots[pos]` exceeds the eligible or the assigned players at a position | `cli_abort()` | `rotostats_error_pool_too_small` |
| `positional_adjustment_method = "posblend"` but `pos_weight` is NULL | `cli_abort()` | `rotostats_error_missing_pos_weight` |
| Convergence not reached within `max_iter` | `cli_warn()` (always) | `rotostats_warning_convergence_not_reached` |
| Position assignments repeat in a cycle | `cli_warn()` (always) | `rotostats_warning_assignment_cycle` |
| A player averaged into a line is missing a scored stat or playing time | `cli_warn()` (once per call) | `rotostats_warning_missing_stat` |
| Players without a league were dropped | `cli_warn()` (always) | `rotostats_warning_missing_league` |
| Team IP/AB diverges > `ip_ab_divergence_tol` from historical | `cli_warn()` (if `verbose`) | `rotostats_warning_team_total_divergence` |
| Name match failure in `league_history$prices` | `cli_warn()` (if `verbose`) | `rotostats_warning_name_match_failure` |
| Swingman in boundary band | No signal; `swingman = TRUE` in `cliff_metric` | — |
| Zero-sum violation in positional adjustments | `cli_abort()` (internal assertion) | `rotostats_error_zero_sum_violation` |
| `sgp_denominators` supplied but `positional_adjustment_method != "sgp"` | `cli_inform()` (if `verbose`) | — |

All classes must be added to `plans/error-messages.md` as the canonical registry. Use
`rlang::caller_env()` so errors point to the user's calling frame, not internals.

---

## `replacement_from_prices()`

Implemented as a standalone function with a fundamentally different primary input. Returns the
same output schema as `replacement_level()`, but its `projections` attribute is `NULL`, so `par()`,
`zaa()`, `zar()` and `pvm()` reject it with `rotostats_error_missing_replacement_attrs`.

**Rationale for separate function:** `replacement_level()` requires `projections` as its
primary input; `replacement_from_prices()` requires historical auction `prices`. Making
`projections` optional when `method = "prices"` produces a messy interface where required
arguments depend on other argument values. The algorithmic difference (boundary detection +
band averaging vs. statistical trimming of a $1 auction pool) is large enough that a shared
function body would be harder to read and test than two focused functions.

```r
replacement_from_prices(
  prices,                    # data frame: league_history$prices schema, plus pos_eligibility,
                             #   the scored stats and their volume columns
  n_teams,
  roster_slots,              # named whole numbers, SP / RP / P included
  batting_categories,
  pitcher_categories,
  trim_method   = "iqr",     # "iqr" | "mad" | "kde"
  calibration_min_n = 15L,
  verbose       = FALSE,
  inverse_categories = NULL  # lower-is-better scored stats; NULL = package default list
)
```

`projections` is not an input. `sort_by`, `band_width`, `cliff_threshold`, `cliff_method`,
`sp_ip_threshold`, `boundary_method`, `seed_method`, `normalize_to_season`, and all iteration
parameters do not apply and must not appear in the signature. The function takes no
`league_config` either. `inverse_categories` works as in `league_config()`: a declared set replaces
the default lower-is-better list (`inverse_categories()`) in trimming and positional adjustments,
and every element must be a scored category. A league that scores L, BS, or pitcher BB or HR under
plain names has to declare them, because the default list leaves them out.

**Algorithm:**
1. Drop rows without a price, with a message, and keep `price <= 1`.
2. Keep players eligible at a position with a slot, on their own side. `P` slots take any
   pitcher. A pitcher listed only as `P` feeds no SP or RP line; there is no role inference.
3. Remove `is_keeper == TRUE` rows when the column is present. Otherwise trim each side
   separately. A player's score is the mean of their stats in standard deviations of the side's
   $1 players, with the lower-is-better categories negated. A rate stat counts as
   `(rate − pool rate) × volume`, or as the plain rate when no player on that side has a volume.
   The score is standardized again among the players who have the same stats. Stats without spread
   are ignored. `"iqr"` and `"mad"` use the standard deviation where their own spread is 0.
   `"kde"` cuts at the first trough above the median whose density is at most half of the lower
   neighbouring peak, and aborts with `rotostats_error_kde_no_trough` if either side has none.
4. If fewer than `calibration_min_n` players remain on both sides together, emit
   `rotostats_warning_calibration_suppressed` and return `NULL`.
5. Per position, take the simple mean of each counting stat and the volume-weighted mean of each
   rate stat (see Rate stat denominators). A player with a rate but no volume is left out of that
   rate, and a rate in 0 playing time counts as missing. Where no player at a position has both,
   use the simple mean and give `rotostats_warning_missing_stat`. The other side's categories are
   `NA`.
6. Compute `"fvarz"` positional adjustments via the shared internal helper
   `compute_positional_adjustments()`, in standard deviations of the $1 players. Rate gaps are
   scaled by volume, as in `replacement_level()`, with the same fallback to the plain rate.
7. Return same list schema as `replacement_level()` with `method = "prices"` in `params`.

**Shared internal helpers** (in `R/replacement_internal.R`):

- `format_replacement_output()` — constructs return list and attaches `stat_units` attribute
- `compute_positional_adjustments()` — shared positional adjustment logic
- `assert_replacement_output_contract()` — validates output schema before return

**Limitations:** Most useful as a validation layer on `replacement_level()` output or as the
primary method in leagues with 5+ seasons of low-keeper-density auction history. Suppressed
per `calibration_min_n` when the genuine-$1 pool is too thin.

---

## Dependencies

**Upstream:**
- `projections`: a data frame of third-party projected player stats (ATC, THE BAT X, or
  similar) filtered to the appropriate player pool. `replacement_level()` does not fetch or
  filter projections itself.
- `sgp_denominators()`: required only when `sort_by = "sgp"` or
  `positional_adjustment_method = "sgp"`.
- `league_history()`: required only when `sort_by = "sgp"`.

**Downstream:**
- `par()`, `zar()`, `pvm()`, `zaa()`: consume the whole object.
- `dollar_values()`: never sees the object; it reads the `rostered` flag that `par()`, `zar()` and
  `pvm()` copy from it.

---

## Decision This Informs

- **Primary use:** Define the per-position replacement baseline — the zero-dollar anchor
  for all auction valuation. Required upstream of every function that produces a
  replacement-anchored output (`par()`, `zar()`, `dollar_values()`).
- **Consumer:**
  - `par()` and `zar()`: subtract `replacement_stats` (band-average stat line) per
    position to produce above-replacement values.
  - `zaa()`: takes within-position means and SDs from the players the object marks as rostered.
  - `dollar_values()`: prices the rows marked as rostered, through the valuation it is given.
- **How consumed:**
  - `replacement_stats`: one row per position, one column per category — subtracted
    directly in `par()` Step 3 and `zar()` Step 3.
  - `position_assignments`: maps each player to their valuation position; used by `par()`
    and `zar()` to route each player to the correct positional baseline.
  - `positional_adjustments`: scarcity premiums by position; informational, not consumed by
    any valuation function.
  - `attr(result, "projections")` and `attr(result, "config")`: carried forward so
    `zar()` and `zaa()` callers do not need to re-supply them.
- **Sensitivity:** Most sensitive to roster configuration. A wrong `n_teams` or
  `roster_slots` shifts the entire replacement baseline; the `boundary_threshold` guard
  in `par()` detects some of the symptoms, but not a wrong `n_teams`. Thin positional pools (C, SS in AL-only) are most
  sensitive to `band_width` — the dynamic K cap limits but does not eliminate instability
  in small-sample positions.

---

## Known Validity Threats

### Conceptual (Q1)

**1. Band width is disproportionately wide for thin AL-only pools.**
With K = 3, a 12-team AL SS pool (12 rostered players) has a band of 7 — 58% of the entire
positive pool. The dynamic K cap (`K_eff = min(K, floor(n_rostered_pos / 4))`) limits this
to at most 25% of the pool. It also leaves too few players for cliff detection at these
positions (see threat 2). Monitor year-over-year variance of SS/C replacement stats; if they are
unstable, reducing K via `band_width` is the corrective lever.

**2. Cliff detection disabled for thin lower bands.**
When the lower half of the band has fewer than `cliff_min_n` players, cliff detection is
skipped and the full band is used. With the defaults (K = 3, `cliff_min_n = 4`) that is every
position. This is the correct tradeoff — a genuine talent cliff at a
thin position is effectively undetectable without more data. The residual risk is that the
band mean includes a player clearly below a real talent gap, modestly understating replacement
level. Validate by checking that replacement stat lines at C and SS are directionally
consistent with observed $1 auction prices when `league_history$prices` is available.

**3. SP/RP separation with inferred role flags introduces a circular dependency within `replacement_level()`.**
Classifying a pitcher as SP vs. RP based on projected IP requires a threshold. That threshold
implicitly assumes a replacement-level IP, which is itself an output of `replacement_level()`.
For most projections this is benign (clear SP/RP bimodal separation), but swingmen may be
affected. Swingmen are flagged in `cliff_metric$swingman` for review regardless.

**4. A two-way player takes two roster spots.**
The hitter row and the pitcher row are ranked, rostered and priced separately, so a league whose
rules let one roster spot collect both sides is slightly misstated.

**5. `league_history$prices` calibration may be uninformative in high-keeper-density seasons.**
Even with `is_keeper` flags or statistical trimming, a keeper-heavy league may leave fewer
than `calibration_min_n` genuine-$1 players — triggering the suppression guard. When `kde`
is used and the $1 pool lacks clear bimodal structure, it errors rather than producing a
meaningless estimate. In either case the boundary-derived replacement level is used without
an empirical cross-check for that season.

**6. Catcher replacement-level estimates may be inflated in AL-only leagues.**
`pool_diagnostics$position_sd_ratio` provides a diagnostic to distinguish root causes: a
ratio significantly below 1.0 on counting stats indicates pool compression (a construction
bug — fix the pool); a ratio near 1.0 with inflated prices indicates a genuine scarcity
premium. `catcher_adjustment_method` exposes the correction approach.

**`catcher_adjustment_method` overrides the catcher row of `positional_adjustments` — it is
not applied on top of the positional adjustment. `"positional_default"` means "apply
`positional_adjustment_method` to catchers unchanged."**

- `"split_pool"` (default): C is left out of the shift to a zero sum and of the zero-sum
  assertion (see above), so it keeps its own premium.
- `"positional_default"`: Apply `positional_adjustment_method` to catchers unchanged; no
  catcher-specific override. Under `"fvarz"`, this produces the known ~30% catcher
  inflation in thin-pool years.
- `"partial_offset"` _(not implemented yet)_: Empirical fraction of the offset. No fraction has
  been chosen. Not principled; for research use.
- `"none"`: No positional adjustment (Podhorzer/FanGraphs contrarian view).

The 0.75× hardcoded discount in `priceguide` should be removed once `pool_diagnostics` is
implemented and the root cause is confirmed.

### Statistical (Q2)
_Pending — fill in after code audit of `R/replacement.R`_

### Decision (Q3)
_Pending — fill in after validation harness results_

---

## Validation Approach

### Runtime checks

These fire automatically on every call or run as unit tests with fixture data.

- **Zero-sum assertion:** `sum(primary_hitter_slots × scarcity_premium[hitter_positions])`
  must equal 0. Enforced as an internal assertion; any deviation is a computation bug, not
  a calibration issue.
- **Scarcity premium direction:** On real projections, C and SS scarcity premiums are expected to
  be positive and OF at or below zero. A property of the player pool, not of the code:

  ```r
  expect_gt(scarcity_premium["C"], 0)
  expect_lte(scarcity_premium["OF"], 0)
  ```

- **`stat_units` attribute:** `attr(result, "stat_units")` must be `"raw_projected"` (or
  `"full_season_normalized"` when `normalize_to_season = TRUE`). Automatable.
- **`position_assignments` completeness:** Every player in the rostered pool must appear
  in `position_assignments`. Automatable: assert no player is missing a valuation position.

### Manual diagnostics

Run after implementation with a real projection vintage.

- **$1 calibration check:** When historical prices are available, replacement stat
  lines at each position should be close to those of `replacement_from_prices()`. Large divergence (more than one standings place in `total_par`) suggests the
  boundary is mis-specified. Not automatable — requires historical price data.
- **Year-held-out stability:** Replacement stat lines estimated on one projection vintage
  should be similar in relative magnitude across positions to those on another vintage.
  Large year-over-year swings at a single position (not explained by a real talent-pool
  shift) indicate boundary instability.

The formal validation protocol will be specified in Q3 after the implementation exists.

**Parameter calibration:** All constants in `default_replacement_params` should be calibrated
via leave-one-season-out CV against Moonlight Graham and/or NFBC auction prices (2021–2024).
For each candidate value, sweep OAT while holding others at defaults. Record Spearman ρ
between projected dollar values and actual prices, RMSE, and $1-pool bias. Specific targets:

- `band_width_K = 3`: validate year-over-year variance reduction vs. K=1 (single boundary player)
- `sp_ip_threshold = 100`: validate against empirical bimodal trough from 5 years of
  Steamer/ZiPS IP projections via `mixtools::normalmixEM()`
- `sp_rp_split_default = c(SP=0.60, RP=0.40)`: re-derive from `historical_rosters.csv` actual
  SP/RP slot compositions in Moonlight Graham
- `cliff_threshold = 1.5`: re-derive with K ≥ 4, where cliff detection runs. It is in units of
  `stats::mad()`, scaled once; values tuned before that fix were about 1.48 times stricter
- `calibration_min_n = 15` (an argument of `replacement_from_prices()`): raise to 20 unless
  calibration sweep shows meaningful degradation
