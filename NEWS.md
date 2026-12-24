# rotostats (development version)

## Breaking changes

* `league_config(league_type = "AL")` and `league_type = "NL"` now actually
  filter the player pool inside `replacement_level()`. Previously the setting
  only affected DH-slot dropping; the projections were used in full regardless.
  Downstream `zaa()` / `zar()` / `par()` / `pvm()` results shift accordingly.
  Use `league_type = "mixed"` to keep the prior behavior. An empty filtered
  pool aborts with `rotostats_error_empty_league_pool`.

* `league_config()`: the singular `categories` argument is replaced by two
  required arguments, `batting_categories` and `pitcher_categories`. Calls
  using the old single-argument form will fail with
  `rotostats_error_invalid_categories`. The convenience field
  `config$categories` is preserved as the derived union of both sides.

* `zaa()`, `zar()`, `par()`, `pvm()`: cross-side category cells in the
  output frame are now `NA` instead of `0` or a contaminated value. For
  example, a pitcher row's `zar_hr`, `zar_r`, `zar_sb` are `NA`; a batter
  row's `zar_k`, `zar_era` are `NA`. The `total_zar` / `total_par` /
  `total_pvm` columns continue to use `na.rm = TRUE` so each side's
  intra-side total is unchanged.

* `attr(zaa_out, "distribution")` is now keyed by side first:
  `attr(zaa_out, "distribution")$batter[[cat]][[pos]]` and similarly for
  `$pitcher`.

* `replacement_from_prices()`: argument `categories` is replaced by
  `batting_categories` + `pitcher_categories`.

* The verbose `rotostats_warning_zero_playing_time` warning, which
  previously fired once per offending player, now emits at most one
  summary per (side, category) and lists a sample of affected IDs.

* Unified batter / pitcher terminology across the package. The side
  opposite pitchers is now consistently called "batter" — matching the
  existing `player_type == "batter"` data convention and the
  `CANONICAL_BATTING_CATEGORIES` constant. Four user-visible surfaces
  changed:

  * `zaa()` and `zar()`: argument `hitter_pool` is replaced by
    `batter_pool`.
  * `zaa()` output: the `pool_label` value `"ALL_HITTERS"` is now
    `"ALL_BATTERS"`.
  * Rate-stat registry (`rate_stat_formulas()` / custom formulas passed
    to `sgp()`): `pool_type = "hitter"` is now `pool_type = "batter"`.
  * `pool_sizes(config)`: the named-list element `$hitters` is now
    `$batters`.

* `inverse_categories()` now includes `BB%_PITCHER`, `K%_BATTER`, and
  `SO%_BATTER`.

* Leagues that score a rate stat must supply its volume column in
  `projections` (`PA` for `OBP`, `OPS`, and batter percentages; `TBF` for
  pitcher percentages; `BB` for `SO/BB`). `replacement_level()` and `zaa()`
  abort with `rotostats_error_missing_column` otherwise.

* `sgp()`, `zaa()`, `zar()`, `par()`, and `pvm()` now return tibbles in one
  shared layout, described in `?valuation_output`:

  * Identity columns come first: `player_id`, `player_name`, `player_type`,
    `position` (not `sgp()`), and `rostered` (`zar()`, `par()`, `pvm()`).
  * Category columns use the category exactly as scored: `` `sgp_K/9` ``
    replaces `sgp_k_per_9`, and likewise for `zaa_`, `zar_`, and `par_`.
  * All outputs carry `units`, `anchor`, `batting_categories`, and
    `pitcher_categories` attributes. `pvm()` adds `cat_pct`, its category
    weights. `zaa()`'s `position_labels` attribute is now the `position` column.
  * `par()` leaves out players that custom `position_assignments` give no
    position, as `zar()` and `pvm()` already did.
  * `replacement_stats` and `cliff_metric` from `replacement_level()` and
    `replacement_from_prices()` are tibbles too.

  Tibbles do not simplify: use `x[["col"]]` where `x[, "col"]` was used.

* `get_projections()` names rate stats after the scoring categories, so its
  output works in every valuation function without renaming: `k_per_9`,
  `bb_per_9`, `hr_per_9`, `k_pct`, and `bb_pct` are now `` `k/9` ``,
  `` `bb/9` ``, `` `hr/9` ``, `` `k%` ``, and `` `bb%` ``; `k_per_bb` is now
  `` `so/bb` ``. Strikeout stats come under both `k` and `so` spellings, so
  leagues scoring `K` no longer have to copy `so`.

* `league_config()`: the keeper method `"pool_shrink"` is gone. Use
  `"salary_adjust"`, now what `keeper = TRUE` means, with salaries in a
  `salary` column. In a list, `salary_col` defaults to `"salary"` and
  `keeper_col` is optional. `salary_col` names a column of the `keepers`
  table, not of the projections.

* `httr2` 1.1.0 or later is required; `get_projections()` already failed with
  older versions.

## New features

* `replacement_level()` marks the players who fill the league's roster spots,
  combo slots (`UTIL`, `MI`, `CI`) included. `zar()`, `par()`, and `pvm()`
  return the flag as `rostered`, identical across methods.

* `dollar_values()` converts `par()`, `zar()`, and `pvm()` output into auction
  prices. Each side's budget goes to its rostered players in proportion to
  value above replacement, with a $1 minimum, so prices sum to
  `n_teams * budget`. Pass a list to price several methods side by side,
  `include_cat = TRUE` to attribute prices to categories, and `pivot = TRUE`
  for one row per player and method.

* `adjust_keeper_inflation()`, or the `keepers` argument of `dollar_values()`,
  reprices the open players of a keeper league for the money left after
  keeper salaries, and reports each keeper's surplus. The sides of a two-way
  player are kept separately.

## Bug fixes

* `pvm()`: stats of the other side, such as home runs allowed by pitchers or
  strikeouts by batters, no longer count toward a category's pool. With
  `get_projections()` output, shares of `R`, `HR`, and `SO` summed to well
  under 1, so those categories were underweighted in `total_pvm`. The
  `contrib_<CAT>` columns of the other side are now `NA`, as documented.

* `zaa(stats = )` splits `pos_eligibility` on `"|"`, the separator the rest of
  the package uses. Multi-position players had formed pools of their own.

* `replacement_level()`, `zaa()`, `zar()`, `pvm()`, and `par()` now support
  every rate stat that `sgp()` does. Previously OBP, SLG, OPS, K/9, and
  others were treated as counting stats in some or all of these functions, so
  playing time was ignored. Values for leagues scoring those stats change.

* `replacement_level()`: categories with a slash (`K/9`, `BB/9`, `HR/9`) no
  longer vanish from `replacement_stats`, which had made their `zar()`
  column all `NA`. Side-suffixed categories (`K%_BATTER`) are read from their
  source column (`K%`) instead of aborting, and `XFIP` no longer aborts.

* `par()`: categories whose replacement line lacked a volume or component
  column (`OBP`, `OPS`) are no longer `NA` for every player, and category
  names containing `%` no longer cause an error.

* Two-way players listed as a batter row and a pitcher row with the same
  `player_id` are now valued correctly by `par()` and `pvm()`, which had
  treated both rows as batters. `replacement_level()` no longer counts the
  pitcher row in the batter pool, and `two_way_players` now detects them.

* `replacement_level(multi_pos = "primary")` keeps the inferred SP/RP role of
  pitchers whose eligibility is a bare `"P"`.

* `sgp()` and `par()`: rate stats are now blended into one average team's
  playing time instead of the whole league's. SGP denominators measure gaps
  between teams, so the old league-sized pool understated the spread in
  ERA, WHIP, AVG, and other rate-stat contributions by roughly a factor of
  `n_teams`. Rate-stat SGP and PAR, and therefore `total_sgp` and
  `total_par`, change substantially.

* `sgp()`: the OPS baseline mixed a numerator over all projected players with
  a denominator over the player pool only, distorting `sgp_OPS`. Both now use
  the pool.

* `pvm()`: `rate_pool = "pool_average"` and `"fixed_baseline"` no longer
  reward low values of higher-is-better pitching rates such as K/9.

* `sgp()`: the zero-playing-time warning no longer lists batters for having
  no IP, or pitchers for having no AB.

* `zar()` / `zaa()`: fix cross-side z-score contamination caused by the
  FanGraphs pitcher endpoint returning columns named `hr` / `r` / `avg`
  (HR allowed, R allowed, opponent BAA) that collided with batter columns
  of the same name. Batter z-scores are now computed against the batter
  pool only; pitcher z-scores against the pitcher pool only.

## New features

* `get_projections()` fetches current-season projections directly from
  FanGraphs for Steamer, ZiPS, ATC, FanGraphs Depth Charts, THE BAT, and
  THE BAT X; or accepts a user-supplied `data` frame via
  `source = "custom"`. Returns one row per player with a `player_type`
  column distinguishing batters from pitchers. `SVHD` is derived as
  `SV + HLD` for pitcher rows, with a once-per-session reminder that the
  user should confirm this matches their league's definition. This adds
  `httr2` to `Imports` and `jsonlite` to `Suggests` (used only by the
  test fixture loader).

* `get_projections()` gains an `mlb_only` argument (default `TRUE`) that
  drops rows whose `league` is not `"AL"` or `"NL"`. Set to `FALSE` to
  retain minor-league and free-agent rows.

* `get_projections()` pitcher rows gain a derived `so` column. When
  FanGraphs supplies `SO`, it is passed through (lowercased); otherwise
  the column is derived as `so = k/9 * ip / 9` so that strikeouts can
  be scored as a counting category without downstream arithmetic.

* `get_projections()` output now plugs directly into `replacement_level()`
  and `sgp()` without an adapter step.

## New arguments

* `sgp()` gains a `rate_stat_formulas` argument (default `NULL` = use the
  built-in registry) that declares how each rate stat converts between
  per-player rates, a poolable numerator, and the blended-pool SGP baseline.
  Each registry entry specifies its playing-time denominator column, recomposition
  scale, numerator function, `direction` (`"inverse"` for lower-is-better
  stats like ERA/WHIP/FIP, `"standard"` for higher-is-better stats like
  AVG/K/9), and `pool_type` (`"pitcher"` or `"batter"`). This generalizes
  rate-stat support beyond the hardcoded ERA / WHIP / AVG trio: FIP, xFIP,
  SIERA, xERA, K/9, BB/9, and HR/9 are now supported out of the box, and
  users can add custom linear rate stats (e.g. `OBP` backed by `PA`) by
  passing a fully-replaced registry. Override semantics are symmetric with
  `sgp_denominators()`'s `inverse_categories` argument: a user-supplied list
  defines the entire effective set, not an augmentation of the default.
  Malformed overrides abort with `rotostats_error_invalid_rate_stat_formula`;
  a scored rate-stat category that is not in the effective registry aborts
  with `rotostats_error_unknown_rate_stat_formula`; a missing playing-time
  column in `projections` aborts with
  `rotostats_error_missing_rate_denominator_column`.

* Slash-containing rate-stat categories (`K/9`, `BB/9`, `HR/9`) are written
  to the `sgp()` output as lowercase-with-`_per_` columns (`sgp_k_per_9`,
  `sgp_bb_per_9`, `sgp_hr_per_9`) to keep results round-trippable through
  `data.frame()`. Non-slash category names (ERA, WHIP, AVG, FIP, SIERA, …)
  continue to use the legacy case-preserving `sgp_<CAT>` form.

* `sgp_denominators()` gains an `inverse_categories` argument (default
  `c("ERA", "WHIP")`) to declare which scoring categories use a
  direction-flipped rank before OLS fitting. Leagues scoring OAVG, BB9, or
  other lower-is-better categories can now pass these names directly instead
  of modifying package source. When omitted, the default set is silently
  intersected with the league's actual scored categories, so batting-only
  leagues and partial-rate-stat leagues work without modification. When
  supplied explicitly, every element must appear in the effective scored-category
  set (otherwise aborts with `rotostats_error_invalid_inverse_categories`).
  Existing callers are unaffected.

* `inverse_categories` infrastructure: new `inverse_categories()` accessor
  (package-level lower-is-better category list); `league_config()` gains an
  optional `inverse_categories` field (validated, uppercased, stored;
  `NULL` = inherit from package default); `sgp_denominators()` default changes
  from `c("ERA", "WHIP")` to `NULL` with three-layer resolution (user arg >
  `config$inverse_categories` > `intersect(scoring_categories,
  inverse_categories())`); legacy ERA/WHIP behavior preserved unchanged when
  those categories are scored.

## New functions

* `pvm()` — Percentage Valuation Method. Computes per-player, per-category
  proportional shares of above-replacement production in budget-fraction units.
  Takes a `replacement_level()` output (carrying `projections`, `config`, and
  `stat_units` attributes) as its sole data-bearing input; the pipe form
  `replacement_level(projections, cfg) |> pvm()` is the canonical usage.
  Returns a data frame with one `pvm_<CAT>` column per scored category plus
  `total_pvm` (the CAT%-weighted sum); when `include_raw = TRUE`, prepends raw
  `contrib_<CAT>` columns. Output carries `attr(., "units") = "budget_fraction"`
  and `attr(., "anchor") = "replacement"`.
  Supports three rate-stat pool modes via `rate_pool`: `"ip_weighted"` (default,
  volume-weighted in raw stat space), `"pool_average"` (Zola extras with
  endogenous pool-mean baseline), and `"fixed_baseline"` (user-supplied
  constants via the `baseline` argument). Supports two sub-replacement modes via
  `sub_replacement`: `"clip"` (default, floor at 0; per-category sums equal 1.0)
  and `"negative"` (retain below-replacement players; positive shares sum to
  1.0). Category weights for `total_pvm` are controlled by `cat_pct`: `"auto"`
  (split by `config$budget_split`), `"equal"`, or a user-supplied named vector.
  Emits `rotostats_warning_pvm_concentration` when any player exceeds a 0.25
  share in any category; emits `rotostats_warning_pvm_sum` when the sum
  invariant is violated beyond 1e-10. Validated by a 9,000-draw Monte Carlo
  study (4 studies × up to 200 replications × 52 scenarios) confirming sum-to-1
  invariant (max deviation 2.1e-15), sub-replacement parity (max diff 0.0), and
  concentration warning threshold calibration (step function at exactly 0.25).

* `zaa()` — z-scores above average. Computes per-player, per-category z-scores
  above the within-position average for rotisserie baseball projection data.
  Internal building block for `zar()`. See `?zaa`.

* `zar()` — z-scores above replacement. Computes per-player, per-category
  z-scores above the replacement level by calling `zaa()` internally and
  subtracting the per-position replacement-band z-score from each player's
  `zaa_<cat>` score. Supports `include_raw`, `pitcher_pool`, `batter_pool`,
  `category_weight`, and `weight_method`; all forwarded to the internal
  `zaa()` call. SP and RP always use separate replacement baselines regardless
  of `pitcher_pool`. Returns a data frame with `zar_<CAT>` columns and
  `total_zar`; when `include_raw = TRUE`, prepends `zaa_<CAT>` and `total_zaa`
  columns. Output carries `attr(., "units") = "zscore"` and
  `attr(., "anchor") = "replacement"`. Validated by an 800-replication Monte
  Carlo study (`inst/simulation/sim-zar.R`, 4 scenarios x 200 reps) confirming
  algebraic identity (max error 8.88e-16) and band-mean invariant (0/800
  violations).

* `par()` — Computes per-player Points Above Replacement (PAR) in SGP units.
  Takes a `replacement_level()` output and `sgp_denominators()` output, calls
  `sgp()` internally to convert projected statistics, and subtracts the
  position-specific replacement-level SGP from each player's individual SGP.
  SP and RP use separate replacement baselines derived from their respective rows
  in `replacement$replacement_stats`. Returns a data frame with one `par_<CAT>`
  column per scored category plus `total_par`; when `include_raw = TRUE`,
  prepends the raw `sgp_<CAT>` and `total_sgp` columns before subtraction.
  Emits `rotostats_warning_band_check` when the median `total_par` of the +/-K
  replacement band around the roster boundary exceeds `boundary_threshold`
  (default 1.0 SGP unit), indicating a mis-calibrated replacement level.
  Note: the band check cannot detect `n_teams` miscalibration because the PAR
  anchor and the boundary identification both use the same `n_teams` value from
  the `replacement_level()` call.

* `replacement_level()` — Per-position replacement-level stat-line estimator
  that serves as the zero-dollar PAR baseline for rotisserie auction valuation;
  implements boundary-band averaging with dynamic K cap, cliff detection, SP/RP
  role inference, and a multi-position iteration loop.

* `replacement_from_prices()` — Derives replacement-level stat lines from
  historical \$1 auction prices (trimmed mean method) rather than projections;
  shares the same output schema as `replacement_level()`.

* `default_replacement_params` — Exported named list of all nine numeric
  constants used by `replacement_level()` (band half-width, cliff thresholds,
  SP/RP IP cutoff, convergence tolerances, etc.); individual entries are
  overridden via `replacement_params = list(band_width_K = 2L)`.

* `rate_stat_denominators()` — Returns the built-in named character vector
  mapping rate-stat category names to their denominator columns (e.g.,
  `ERA -> "IP"`, `AVG -> "AB"`); used internally by `replacement_level()` for
  weighted averaging and unknown-rate-stat validation.

* `rate_stat_formulas()` — Returns the built-in named list of blended-pool
  rate-stat formula descriptors consumed by `sgp()`. Each entry documents
  the denominator column, recomposition scale, numerator function,
  direction (inverse vs standard), and pool type (pitcher vs batter) for a
  single linear rate stat. Built-ins cover `ERA`, `WHIP`, `AVG`, `FIP`,
  `XFIP`, `SIERA`, `XERA`, `K/9`, `BB/9`, and `HR/9`. Pass a list of the
  same shape to `sgp()` via the `rate_stat_formulas` argument to fully
  replace the default registry (e.g., to add a custom `OBP` backed by `PA`).

* `sgp()` — Converts projected per-player statistics into SGP units using
  pre-calibrated denominators from `sgp_denominators()`. Implements the
  blended-pool rate-stat method with a projection-pool baseline; pool sizes
  are derived automatically from `league_config`. Returns a data frame with
  one `sgp_<CAT>` column per scored category plus `total_sgp`.

* `sgp_denominators()` — Calibrates the SGP (Standings Gain Points) denominator
  for each rotisserie scoring category from historical team-season standings.
  Supports four estimation methods (`"ols"`, `"gap"`, `"trimmed_gap"`, `"sd"`),
  per-category calibration overrides via `cal_spec()`, and optional year-level
  bootstrap CIs. Returns an S3 object of class `"sgp_denominators"` that is
  fully backward-compatible with code that treated the return value as a named
  numeric vector.

* `convert_rate_stats()` — Stub; always aborts. Use
  `rate_conversion = "blended_pool"` (the default) for now.

* Weight constructors: `flat()`, `linear_decay()`, `exp_decay()`.

* Year-window helpers: `after()`, `before()`, `between()`, `last()`.

* Calibration spec constructors: `cal()`, `cal_spec()`.

* `expected_range_normal()` — Computes E[range] of *n* i.i.d. standard
  normals via numerical integration; used internally by `method = "sd"`.

## New arguments

* `sgp_denominators()` gains an `inverse_categories` argument (default
  `c("ERA", "WHIP")`) to declare which scoring categories use a
  direction-flipped rank before OLS fitting. Leagues scoring OAVG, BB9, or
  other lower-is-better categories can now pass these names directly instead
  of modifying package source. When omitted, the default set is silently
  intersected with the league's actual scored categories, so batting-only
  leagues and partial-rate-stat leagues work without modification. When
  supplied explicitly, every element must appear in the effective scored-category
  set (otherwise aborts with `rotostats_error_invalid_inverse_categories`).
  Existing callers are unaffected.

## Improvements

* `replacement_level()`: The multi-position convergence loop now detects
  higher-order assignment cycles (periods 3–5) using a rolling state-hash
  buffer of depth `replacement_params$cycle_history_window` (default 5).
  Previously only 2-cycles were detected. This eliminates the
  `rotostats_warning_convergence_not_reached` false-alarm that occurred in
  ~3% of highly multi-eligible pools.

* `replacement_level()` and `replacement_from_prices()` now emit
  `rotostats_warning_name_match_failure` (when `verbose = TRUE`) to
  diagnose player-name mismatches between data sources. These warnings are
  purely diagnostic — calibration output is unchanged.

## Bug fixes

* `replacement_level()` now recognizes `pos_eligibility = "P"` (the
  `get_projections()` fallback for FanGraphs pitcher rows, which return no
  position field) and classifies the role via `sp_ip_threshold`. Previously
  pitchers emitted by `get_projections()` were silently dropped from every
  SP/RP pool, yielding `n_band_players = 0` and NA-filled pitcher stat lines
  in `replacement_level()$replacement_stats` and NA-filled pitcher columns
  in `zar()` / `par()` downstream. The inferred SP/RP role is also propagated
  into the `position_assignments` attribute so that downstream `zar()` and
  `par()` lookups by position label resolve correctly for bare-`"P"` rows.

## Breaking changes

* `sgp()` now validates `pool_baseline` at the top of the function.
  Passing `pool_baseline = "per_player"` or
  `pool_baseline = "universal_constants"` now aborts immediately with
  `rotostats_error_invalid_pool_baseline` rather than propagating to a
  different downstream error. Only `pool_baseline = "projection_pool"`
  (the default) is accepted.

* `sgp()` now emits `rotostats_warning_zero_playing_time` (instead of
  `rotostats_warning_missing_category_column`) when a player has 0 or `NA`
  projected IP or AB for a scored rate stat. Callers using
  `withCallingHandlers(rotostats_warning_missing_category_column = ...)` to
  intercept zero-playing-time rows must update to
  `withCallingHandlers(rotostats_warning_zero_playing_time = ...)`.
  The condition triggering `rotostats_warning_missing_category_column` is
  unchanged: it fires only when a scored category column is entirely absent
  from `projections`.

* `get_projections()` now returns a tibble with snake_case column names.
  Identifier columns are `player_id`, `player_name`, `team`, `league`,
  `pos_eligibility`, and `player_type`. Stat columns are lowercased
  (`ab`, `hr`, `` `k/9` ``, etc.). Existing code that referenced columns
  like `PlayerName`, `playerid`, `League`, `SVHD`, or `K_per_9` must be
  updated.

* `get_projections()` emits position eligibility in `pos_eligibility` with
  `|` as the multi-position separator (e.g. `"SS|OF"`). The previous `pos`
  column (with `/` separator) is removed. FanGraphs' raw `Pos` numeric
  column (a positional-value estimate) is dropped during normalization to
  avoid collision with the map-produced `pos`/`pos_eligibility` slot;
  rotostats computes positional scarcity internally, so no signal is lost.

## Implementation notes for maintainers

See `plans/sgp-denominators-architecture.md` for a full discussion of the
three non-obvious design decisions summarised below.

**Direction-aware rank-flip for inverse categories.**
`sgp_denominators()` uses a rank-1=worst / rank-n=best convention throughout.
For normal categories (HR, R, RBI, …) `rank(total)` already gives this —
higher totals get higher rank numbers and the OLS slope is positive.
For inverse categories (ERA, WHIP) a lower value is better, so `rank(ERA)`
would assign the best team rank 1 — the wrong end. The implementation applies
`n + 1 - rank(total)` before OLS fitting, making the best ERA team rank *n*
and producing a negative slope. The sign-check warning
`rotostats_warning_unexpected_slope_sign` fires if observed slope sign
disagrees with this convention, signalling corrupted or mislabelled data.
The flip lives in `R/sgp-denominators.R` at the `standings_pos` computation
block, and is mirrored in the bootstrap resampling path.

**`as.double` / `as.numeric` dispatch on list S3 objects.**
`as.numeric` is a base primitive that swallows S3 dispatch for list-based
objects — `as.numeric(x)` on an S3 list falls back to base coercion silently.
`as.double` dispatches correctly. The method is therefore registered as
`as.double.sgp_denominators`; `as.numeric` works because R's primitive
fallback delegates to `as.double`. All future list-based S3 classes in this
package should follow the same pattern: register coercions under `as.double`,
not `as.numeric`. See `R/sgp-denominators-s3.R` and
`?as.double.sgp_denominators`.

**OLS vs. SD estimand distinction.**
The `"ols"` and `"sd"` methods do not share an estimand. For a 12-team league
with σ = 25, the OLS denominator converges to ≈ 6.7 while the SD denominator
converges to ≈ 82 — a factor of 12. The SD formula
`σ × (n-1) / E[R_n]` targets the within-year expected gap in *counting units*,
whereas OLS targets `1 / |β̂|` which is determined by the covariance of rank
with total. Do not mix OLS denominators for some categories with SD
denominators for others in the same league valuation.
