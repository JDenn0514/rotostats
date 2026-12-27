# rotostats 0.0.0.9000 (development version)

## Changes to your values

The fixes in this section change numbers you may already have used. Each entry
says who is affected.

**Rebuild saved `replacement_level()` objects** before using them with this
version. Objects from earlier versions lack information that `zaa()`, `zar()`,
`pvm()`, and `par()` now read, and their replacement lines predate the fixes
below. Rebuild `sgp_denominators()` objects too if an entry below applies to
them.

### Default settings

* `replacement_level()` ranks rate stats by volume-weighted contribution, such
  as `(replacement ERA - ERA) * IP`, instead of by the rate alone. Players with
  little playing time and an extreme rate are no longer rostered. *Affects:*
  replacement lines and prices in every league that scores a rate stat (#55).

* `replacement_level(multi_pos = "highest_par")`, the default, compares
  positions in z-score units, with rate stats weighted by volume, instead of
  adding up raw stats. It no longer moves so many players away from a position
  that the position can't be filled. A batter whose first listed position has no
  slot in the league starts at the first listed position that has one.
  `two_way_players` is judged on the same scale. *Affects:* leagues with
  multi-position players. Few players move, but the replacement lines of the
  positions involved change, and with them the price of everyone there (#56).

* `replacement_level(multi_pos = "highest_par")` ranks a player it moves with
  their score at the new position right away. It used to keep the score of the
  old position until the next pass, which could send the player back and forth
  without end, so the prices depended on the pass it stopped at. Players who
  displace each other in a loop now come to rest too; some of those results were
  reported as converged. *Affects:* leagues with multi-position players that
  score a rate stat. In tests with current projections, 1% of league setups did
  not settle before. About 7% of the others have a price that changes (#98).

* `zaa()`, `zar()`, and `pvm()` build their pools from rostered players only, as
  documented. Means, SDs, category counts, and share denominators used to include
  every projected player. Unrostered players keep a row and are measured against
  the rostered pool, so a `pvm_<CAT>` column sums to 1 over rostered players, not
  over all rows. *Affects:* every use of `zaa()` with a replacement object,
  `zar()`, and `pvm()`, and the dollar values built on them. League totals are
  unchanged (#54).

* `sgp()` builds each rate-stat pool from the category's own side, and leaves
  players with a missing rate out of it. `par()` leaves replacement lines out of
  the pools. *Affects:* `sgp_SO/BB`, which was measured against a pool with
  batters in it; `sgp_OPS` in leagues that also score OBP or SLG; projections
  with missing rates; and rate stats in `par()`, which shift slightly in every
  league (#49, #51).

### Leagues with particular categories or roster settings

* `sgp()`, `par()`, `zaa()`, `zar()`, and `replacement_level()` honor
  `league_config(inverse_categories = )`, for counting stats as well as rate
  stats. A declared set replaces the default list, so include ERA, WHIP, and any
  other lower-is-better category you score. *Affects:* leagues that declare
  `inverse_categories`. Categories such as L were scored backwards (#47).

* `sgp()` converts wOBA and BABIP as rate stats. They were divided like counting
  stats. *Affects:* `sgp()` and `par()` in leagues that score either (#50).

* `league_config(league_type = "NL")` keeps its DH slot; it used to be dropped
  with a warning. *Affects:* NL leagues configured with a DH, which now roster
  and price more hitters (#64).

* `league_config()` rounds near-whole numbers instead of truncating them.
  *Affects:* settings that come from a calculation. A budget of `0.57 * 100` is
  57, not 56 (#64).

* `pvm()` splits a single `pitcher_slots` number into SP and RP slots as
  `replacement_level()` does: 60/40, or
  `replacement_params$sp_rp_split_default`. It used 50/50. *Affects:* `pvm()` in
  leagues that give one number instead of `c(SP = , RP = )` (#95).

### Projections

* Every valuation function decides in the same way whether a row is a batter or a
  pitcher: from `player_type`, in any letter case, then from eligibility.
  *Affects:* `sgp()` with projections that have `player_type` but no eligibility,
  where batters no longer earn pitching categories or the reverse; and rows such
  as `"DH|SP"`, which could land on the wrong side (#48).

* Eligibility may be separated by commas or slashes as well as pipes. *Affects:*
  projections that use them. Those players were valued at 0, and now that they
  join the player pools, other players' values shift too (#48).

* A missing stat no longer spoils a whole category or position. Use 0, not `NA`,
  for a counting stat a player is projected not to earn. *Affects:* projections
  with `NA`s in scored stats or playing time:

  * `zaa()` and `zar()` scored a category as 0 for the whole pool when one player
    lacked the stat. That player now gets `NA`, and everyone else is scored
    against the players who have it (#52).
  * `replacement_level()` averages each stat over the players who have it, and
    weights rates by those players' playing time only (#57).
  * `pvm()` leaves a position without a replacement value out of the baseline
    instead of counting it as 0 (#95).

* `get_projections()` takes pitchers' `so` from projected strikeouts (`k`) when
  the source has them, instead of rebuilding it from K/9. *Affects:* sources that
  supply `K` but not `SO` (#66).

### SGP denominators and baselines

* `sgp()` takes rate-stat baselines from the most recent year that
  `sgp_denominators()` did not exclude, instead of always the latest year.
  *Affects:* rate-stat SGP and PAR when the latest season in the history is an
  excluded one, such as 2020 (#50).

* `sgp_denominators(weights = "linear")` uses each year's rank in the calibration
  window. Gaps between years could give zero or negative weights. *Affects:*
  linear weights when the window has a gap, including the default exclusion of
  2020 (#62).

* `sgp_denominators()` drops years in which all teams tie, or fewer than two teams
  have data, with a warning, under every method. *Affects:* the `"gap"`,
  `"trimmed_gap"`, and `"sd"` methods, where a tied year counted as 0 (#62).

* `cal_spec()` names are case-insensitive. *Affects:* overrides written in
  lowercase, such as `cal_spec(sb = ...)`, which were ignored (#63).

### Optional arguments

* `zar()`: `category_weight` and `weight_method` scale `total_zar`; they were
  ignored. `zaa()` and `zar()`: `category_weight` names match positions under
  every pool setting, so `c(SP = 0.8, RP = 0.8)` works with the default combined
  pool. `weight_method` counts only the categories the player's own side scores,
  and is ignored for everyone when `category_weight` is supplied. *Affects:* calls
  that use either argument (#53).

* The `rate_denominators` given to `replacement_level()` are stored on the result
  and used by `zaa()`, `zar()`, `pvm()`, `par()`, and SGP ranking. Custom rate
  stats were scored as counting stats, and overrides of built-in stats were
  ignored. For `par()` and `sort_by = "sgp"`, `league_history` needs a column for
  the stat and one for its volume. *Affects:* calls that use `rate_denominators`
  (#68, #95).

* `replacement_level(replacement_params = )` applies `cliff_threshold`,
  `sp_ip_threshold`, `convergence_eps`, and `convergence_max_iter`, which had no
  effect. The matching argument wins when it is given. *Affects:* calls that set
  these entries (#60).

* `replacement_level()` cliff detection keeps the players above the gap and drops
  those below it; it counted from the wrong end. `cliff_method = "mad"` applies
  the 1.4826 factor once, so the same `cliff_threshold` finds smaller gaps, and
  `"gap_ratio"` compares gaps with the range of the whole band. Missing values are
  ignored, equal values are not a cliff, and `cliff_magnitude` is the size of the
  gap for every method. *Affects:* calls with `band_width` of 4 or more, or a
  lower `cliff_min_n`. Detection never runs with the default settings (#58).

* `replacement_level()` with `cliff_method = "fisher_jenks"` reports a cliff only
  when the drop is at least `cliff_gap_ratio_threshold` of the band's range. It
  used to report one in about half of smooth pools. *Affects:* calls that use this
  method and change the settings so that detection runs (#103).

* `replacement_level(normalize_to_season = TRUE)` scales IP, AB, and the other
  volume columns along with the counting stats, and scales batters to 600 PA when
  `projections` has `PA`. `two_way_players` no longer depends on this argument.
  *Affects:* calls that use it (#57).

* `par(include_raw = TRUE)` reports raw SGP only for the side a player is valued
  on. *Affects:* `sgp_<CAT>` and `total_sgp` of single `"two_way"` rows, which
  included the other side. `par_<CAT>` values are unchanged (#51).

### Replacement levels from prices

* `replacement_from_prices()` weights rate stats by playing time, as
  `replacement_level()` does, so a few terrible innings no longer count as much as
  a full season. Without the volume column (`IP`, `AB`, `PA`) rates are still
  simple means, with a warning (#95).

* `replacement_from_prices()` trims batters and pitchers separately, on
  standardized stats with lower-is-better stats turned around.
  `trim_method = "kde"` cuts at the first clear trough above the median, not at
  the lowest dip. Only players at a position with a slot count toward trimming
  and `calibration_min_n` (#61).

* `replacement_from_prices()` gains `inverse_categories`, which replaces the
  default lower-is-better list, as in `league_config()`. Before,
  L, BS, and walks or home runs allowed under the names BB and HR always counted
  as higher-is-better, so trimming removed the $1 pitchers with the most losses.
  *Affects:* leagues that score those stats, once they pass the argument (#101).

### Diagnostics

These do not change values or prices.

* Positional adjustments: positive means a scarce position in every method, so
  `"posblend"` changes sign, and lower-is-better categories are flipped in all of
  them. Categories are standardized before averaging, so adjustments are smaller
  and large-valued stats no longer dominate. `"dollar"` no longer depends on the
  number of teams, and `"sgp"` counts rate stats by their effect on a team. A
  single `pitcher_slots` number is split 60/40 throughout (#59).

* `pool_diagnostics$position_sd_ratio` uses only starters for SP and only
  relievers for RP (#57).

* The `replacement_level()` help says that `positional_adjustment_method`,
  `pos_weight`, and `catcher_adjustment_method` don't affect player values or
  prices (#109).

### Tout Wars data

* `tout_wars_auctions`: two 2015 AL prices are corrected to match the roster
  files. Justin Smoak is 5 (was 6) and Koji Uehara is 15 (was 13). 2015 AL player
  names no longer end with the auction price: `"Jose Abreu 36"` is now
  `"Jose Abreu"` (#82).

* `tout_wars_auctions$team_owner` and `tout_wars_team_season$team_id` use one
  spelling per owner. See Breaking changes (#67).

## Breaking changes

* `tout_wars_auctions$team_owner` and `tout_wars_team_season$team_id` are now the
  owner's last name, with partnerships written as `COLTON/WOLF`. Values that were
  full names, such as `"MIKE PODHORZER"`, are now `"PODHORZER"`. The two datasets
  can be joined on owner, except for six teams that the auction and standings
  sources credit to different people. Rows are in a different order within each
  league-year (#67).

* `get_projections("custom")` returns the same lowercase column names as FanGraphs
  projections, such as `player_name` for `name` and `hr` for `HR`. It accepts
  `player_id` and `player_name` as well as `playerid` and `name`, adds the
  strikeout and `svhd` columns FanGraphs output has, and honors `player_type`
  (#66).

* `league_config()` aborts on non-finite numbers, duplicate categories or slots, a
  category on both sides, unknown slot names (`UT` is not a slot; use `UTIL`), and
  a side that scores categories but has no slots. `UTIL`, `MI`, and `CI` do not
  count as slots for this. `keeper = list(is_keeper = FALSE)` means no keepers
  (#64).

* `league_history()` reads factor and text years by label. It aborts on missing,
  fractional, or unreadable years, repeated team-years, column names that differ
  only in case, stats or prices that are not numeric, and unknown `player_type`
  values (#65).

* `replacement_level()` no longer accepts options that have no effect.
  `boundary_method = "playing_time"`, `seed_method = "historical_priors"`,
  `boundary_rate_method = "sgp_pool"`, `multi_pos = "all"`,
  `catcher_adjustment_method = "partial_offset"`, `trim_method`, and
  `replacement_params$calibration_min_n` abort with
  `rotostats_error_not_implemented`. `calibration_min_n` is no longer in
  `default_replacement_params`. Unknown `replacement_params` entries abort, and
  `sp_rp_split_default` must give SP and RP shares that add up to 1 (#60).

* `replacement_level()` no longer reports a cycle as convergence. When position
  assignments repeat without settling it returns `converged = FALSE` and
  `attr(x, "cycle_detected") = TRUE`, with a warning. Replacement lines and
  position assignments always come from the same pass (#56).

* `replacement_level(positional_adjustment_method = "sgp")` aborts when
  `sgp_denominators` is missing or lacks a scored category. It returned zeros
  (#59).

* `sgp()` aborts when a scored rate stat has no formula, such as ISO or a bare
  `K%`, instead of dividing it like a counting stat. It also aborts when a rate
  stat is scored on the side its formula does not cover, when both sides of a
  stat such as K% are scored but the history has only one shared column, and when
  every season in the history is excluded (#50).

* `sgp_denominators()` aborts instead of returning a denominator of zero or `Inf`,
  or one that is negative, and when a custom weight function returns anything but
  one finite, non-negative number per year (#62).

* `cal_spec()` aborts on missing or repeated names, and `sgp_denominators()` on
  names that are not scored categories. They were ignored (#63).

* `par()` aborts when `replacement` was built with `normalize_to_season = TRUE`,
  as `zaa()`, `zar()`, and `pvm()` do (#51).

* `pvm()`: `cat_pct` rejects negative, missing, and repeated weights (#54).

* `pvm()` aborts with `rotostats_error_no_replacement_stat` when a scored stat has
  no replacement level at any position. It used to measure the stat from 0. Set
  `missing_replacement = "zero"` to keep that for counting stats where more is
  better, or `"omit"` to leave the stat out. With `rate_pool = "fixed_baseline"`,
  rate stats are measured from `baseline` and don't abort (#104).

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

* `replacement_level()` with `multi_pos = "highest_par"`, the default, moves
  eligible batters to a position that too few players start at, instead of
  stopping. It moves as few as possible, never leaves another position short, and
  says who moved. If a position still can't be filled, the error names the
  positions to add players at. A position that nobody starts at is filled in the
  same way; it used to get an `NA` line (#102).

* `sgp()` gains `rate_denominators`, which names the playing-time column behind a
  custom or built-in rate stat, as in `replacement_level()` (#95).

* `zaa()` gains `rate_denominators` too, for calls without a `replacement` object.
  With one, the `rate_denominators` stored on it are used (#106).

* `dollar_values()` can price leagues that score only batting or only pitching.
  The other side's rostered players cost $1 each (#64).

* `replacement_from_prices()` accepts `SP`, `RP`, and `P` slots and whole-number
  doubles such as `c(OF = 3)`. Rows without a price are dropped with a message,
  and categories of the other side are `NA` (#61).

* `replacement_level()` drops players with no league, with a warning, instead of
  failing. This makes `get_projections(mlb_only = FALSE)` output usable (#57).

* `replacement_level()` records `multi_pos` and `sp_rp_split_default` in `params`
  (#60, #95).

* `par()` accepts a partial `baseline`, as a named vector or list (#51).

* `sgp_denominators()` with one usable season resamples teams within that season
  for `n_bootstrap`, with a warning, instead of returning `NA` intervals (#62).

* New warnings say when players are missing a scored stat
  (`rotostats_warning_missing_stat`), when a pool has to use unrostered players
  (`rotostats_warning_unrostered_in_pool`), and when a `category_weight` name
  matches no player (`rotostats_warning_unmatched_category_weight`)
  (#52, #53, #54, #57, #61).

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

* `par()`'s replacement band check covers pitchers as well as batters, and skips
  positions with too few players to reach the roster boundary (#51).

* `par()`: a player whose line equals the replacement line has a PAR of 0 even
  when the projections do not record sides (#51).

* `sgp()` no longer warns that SVHD will be `NA` when it can be derived from SV and
  holds. Column names in a custom `rate_stat_formulas` registry can be in any
  letter case. History columns such as `K%_BATTER` and `K%_PITCHER` are read when
  present (#50).

* `sgp_denominators()` gives the 2023 rule-change warning only for SB, and no
  longer infers `PA` and `TBF` history columns as scoring categories. Printed
  denominators keep at least 3 significant digits (#63).

* `replacement_level()` no longer fails for pitchers listed as `"P"` when there is
  no `IP` column; they are treated as relievers (#48). A side without scored
  categories no longer gets `NaN` ranking scores (#55).

* `replacement_from_prices(trim_method = "kde")` no longer fails when the
  overperformers are far above everyone else (#95).

* `get_projections()` gives the usual unsupported-year error for infinite or very
  large `year` values (#66).

* `print()` works for every `league_history()` object, whatever type the price
  years had (#65).

* The help for `sgp_denominators(roto_pts_col = )` no longer describes a standings
  check that was never performed (#63).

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
  FanGraphs supplies `SO` or `K`, it is used; otherwise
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
  rate-stat support beyond the hardcoded ERA / WHIP / AVG trio: see
  `rate_stat_formulas()` for the stats supported out of the box. Users can add
  custom linear rate stats by
  passing a fully-replaced registry. Override semantics are symmetric with
  `sgp_denominators()`'s `inverse_categories` argument: a user-supplied list
  defines the entire effective set, not an augmentation of the default.
  Malformed overrides abort with `rotostats_error_invalid_rate_stat_formula`;
  a scored rate stat that is not in the effective registry aborts
  with `rotostats_error_unknown_rate_stat_formula`; a missing playing-time
  column in `projections` aborts with
  `rotostats_error_missing_rate_denominator_column`.

* `sgp_denominators()` gains an `inverse_categories` argument to declare which scoring categories use a
  direction-flipped rank before OLS fitting. Leagues scoring OAVG, BB9, or
  other lower-is-better categories can now pass these names directly instead
  of modifying package source. When supplied explicitly, every element must
  appear in the effective scored-category set (otherwise aborts with
  `rotostats_error_invalid_inverse_categories`).

* `inverse_categories` infrastructure: new `inverse_categories()` accessor
  (package-level lower-is-better category list); `league_config()` gains an
  optional `inverse_categories` field (validated, uppercased, stored;
  `NULL` = inherit from package default); `sgp_denominators()` defaults
  to `NULL` with three-layer resolution (user arg >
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
  `sub_replacement`: `"clip"` (default, floor at 0; rostered players' shares sum
  to 1.0 per category) and `"negative"` (retain below-replacement players; their
  positive shares sum to 1.0). Category weights for `total_pvm` are controlled by `cat_pct`: `"auto"`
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
  single rate stat. Pass a list of the
  same shape to `sgp()` via the `rate_stat_formulas` argument to fully
  replace the default registry.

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

## Improvements

* `replacement_level()`: The multi-position convergence loop recognizes
  assignment cycles of up to `replacement_params$cycle_history_window` passes
  (default 5) instead of only 2-cycles. Longer cycles run until `max_iter`.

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
