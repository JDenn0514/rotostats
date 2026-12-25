# sgp() — per-player Standings-Gain-Point converter

# ---------------------------------------------------------------------------
# sgp()
# ---------------------------------------------------------------------------

#' Convert projected stats into SGP units per player
#'
#' @description
#' Converts per-player projected statistics into SGP (Standings Gain Points)
#' units using pre-calibrated denominators from [sgp_denominators()].  Each
#' category SGP measures how many standings places that player's projected
#' contribution is worth in your league.
#'
#' @details
#' ## Counting categories
#'
#' For every non-rate scored category `c`, the conversion is a simple vectorized
#' division applied across all players at once:
#'
#' \deqn{SGP[i, c] = projected[i, c] \;/\; denominator[c]}
#'
#' Lower-is-better counting categories (e.g. L) are negated, so more of the stat
#' always means a lower SGP. See Category direction.
#'
#' No player-level loop is used; computation is fully vectorized.
#'
#' ## Rate categories — blended-pool method
#'
#' With `rate_conversion = "blended_pool"` and
#' `pool_baseline = "projection_pool"` (the defaults), rate-stat SGP is
#' computed via the *blended-pool* marginal-contribution formula. Supported
#' rate stats are defined by the formula registry exposed via
#' [rate_stat_formulas()], and users can supply a custom registry via the
#' `rate_stat_formulas` argument (see below). A scored rate stat with no
#' registry entry is an error; it is never divided like a counting stat.
#'
#' Pool constants are derived once from the top-`pool_size_p` pitchers (for
#' entries with `pool_type = "pitcher"`) or top-`pool_size_b` batters (for
#' entries with `pool_type = "batter"`) by the registry's `denominator_col`.
#' Only players on the category's own side are eligible, so batters' walks never
#' enter the SO/BB pool. Players whose side is unknown join a pool only when no
#' player is known to be on that side.
#' Pool sizes come from `pool_sizes(league_config)` and therefore reflect
#' the league's roster structure. Pool players with a missing rate are left out
#' of both sums below. The pool is then scaled to one average team, because SGP
#' denominators measure gaps between teams.
#'
#' For each scored rate stat c with registry entry f the per-player formula
#' is:
#'
#' \preformatted{
#'   player_num = f$numerator_fn(projections[[c]], projections[[f$denominator_col]])
#'   team_share = slots_per_team / pool players with a rate and playing time
#'   pool_num   = team_share * sum( f$numerator_fn(pool[[c]], pool[[f$denominator_col]]) )
#'   pool_denom = team_share * sum( pool[[f$denominator_col]] )
#'   blended    = (pool_num + player_num) * f$scale / (pool_denom + player_denom)
#'   SGP[i, c]  = ( baseline_c - blended ) / denominators[c]    if f$direction == "inverse"
#'             or ( blended - baseline_c ) / denominators[c]    if f$direction == "standard"
#' }
#'
#' `baseline_c` is the weighted mean of `league_history$team_season[[c]]`
#' using `team_season[[f$denominator_col]]` as weights, computed from the
#' most recent year in `league_history` that `denominators` did not exclude
#' (the `exclude_years` argument of [sgp_denominators()], 2020 by default). A
#' `cli_inform()` message names the year used.
#'
#' For stats scored on both sides, such as `K%_BATTER` and `K%_PITCHER`, the
#' history column named after the category is used when present, otherwise the
#' bare column (`K%`). Scoring both sides needs both side-specific columns.
#'
#' The direction flag encodes whether higher or lower rate values
#' help the team (ERA / WHIP / FIP / xFIP / SIERA / xERA / BB/9 / HR/9 are
#' `"inverse"`; AVG and K/9 are `"standard"`).
#'
#' OPS is the sum of two such marginals, OBP weighted by PA and SLG weighted by
#' AB. Each is measured against its own pool's average rather than against
#' `league_history`, whether or not OBP or SLG is also scored.
#'
#' ## Custom denominators
#'
#' `rate_denominators` names the playing-time column behind a stat. It changes
#' `denominator_col` of a built-in entry, or turns a category without an entry
#' into a rate stat with `scale = 1` and `numerator = rate * volume`, scored on
#' the side where `league_config` lists it. A custom rate that is a copy of AVG or
#' ERA therefore gets the same SGP. Its direction follows the rules below, so a
#' lower-is-better custom rate must be in `inverse_categories`.
#'
#' The stat and its volume column must both be in `projections` and in
#' `league_history$team_season`, which supplies the baseline. OPS with any column
#' but PA, its usual one, is one rate weighted by that column instead of OBP plus
#' SLG.
#'
#' `rate_stat_formulas` wins when both are given: a stat with an entry there is
#' computed by that entry, and `rate_denominators` only adds the stats it lacks.
#'
#' ## Category direction
#'
#' When `league_config` declares `inverse_categories`, that set alone decides
#' which categories, rate or counting, are lower-is-better, and it takes
#' precedence over the registry's `direction`. Include ERA, WHIP and the like in
#' it if the league scores them. Otherwise rate stats use the registry's
#' `direction` and counting stats use [inverse_categories()].
#'
#' ## Column names
#'
#' Value columns are `sgp_<CAT>` with the category exactly as scored, so
#' names containing `/` or `%` need backticks: `` x$`sgp_K/9` ``.
#'
#' ## `total_sgp`
#'
#' `total_sgp` is the sum of the player's `sgp_<CAT>` values. Missing values are
#' skipped, so a missing category adds nothing and `total_sgp` is never `NA`.
#' Look at the `sgp_<CAT>` columns to see which categories a total leaves out.
#'
#' ## Missing values
#'
#' `sgp_<CAT>` is `NA` when
#' * the category belongs to the other side;
#' * the player has no value for the stat, which gives no warning;
#' * the stat is a rate and the player has 0 or missing playing time
#'   (`rotostats_warning_zero_playing_time`); or
#' * `projections` has no column for the stat. The category is then `NA` for
#'   everyone (`rotostats_warning_missing_category_column`).
#'
#' ## Validation order
#'
#' Checks are applied in this order so that the most specific error wins:
#' 1. \code{pool_baseline} must be \code{"projection_pool"} (else
#'    \code{rotostats_error_invalid_pool_baseline}). This check fires before
#'    any other validation, regardless of \code{rate_conversion}.
#' 2. \code{rate_conversion} must be one of the five recognized values (else
#'    \code{rotostats_error_invalid_rate_conversion}).
#' 3. When \code{rate_conversion = "blended_pool"}, \code{attr(denominators,
#'    "rate_conversion")} must also be \code{"blended_pool"} — mismatched units
#'    abort with \code{rotostats_error_invalid_rate_conversion}.
#' 4. \code{"per_player"}, \code{"universal_constants"},
#'    \code{"team_ip_normalized"} abort with
#'    \code{rotostats_error_not_implemented}.
#' 5. \code{"fixed_baseline"} delegates to \code{convert_rate_stats()} (stub;
#'    also aborts with \code{rotostats_error_not_implemented}).
#' 6. Required inputs (\code{league_history}, \code{league_config}) are
#'    validated only after the method is confirmed.
#'
#' ## SVHD handling
#'
#' If `"SVHD"` is a scored category but the column is absent from `projections`,
#' `sgp()` attempts to derive it as `SV + HLD` (also accepts `HD` as the holds
#' column name).  A one-time informational message is emitted via
#' `rlang::inform()` asking the caller to verify the definition matches their
#' league's hold rules.
#'
#' ## Upstream helper
#'
#' `sgp()` consumes the output of [sgp_denominators()].  See that function for
#' how denominators are calibrated from historical team-season standings data.
#'
#' @param projections A data frame with one row per player. Should include a
#'   column for each scored category in `names(denominators)`. Must include the
#'   playing-time column behind each scored rate stat, such as `IP` for ERA, `AB`
#'   for AVG or `PA` for OBP (the `denominator_col` in [rate_stat_formulas()]).
#'   OPS needs `OBP`, `SLG`, `PA` and `AB`. Column names are matched in any letter
#'   case.
#'   Optional `player_type` (`"batter"`, `"pitcher"` or `"two_way"`, any letter
#'   case) sets the side each row is scored on; `"two_way"` rows are scored on
#'   both. Without it, rows whose `pos_eligibility` includes SP, RP or P are
#'   pitchers and other rows batters. With neither, every row is scored in
#'   every category.
#' @param denominators An `sgp_denominators` S3 object produced by
#'   [sgp_denominators()]. The scored categories are `names(denominators)`.
#'   **Important:** `attr(denominators, "rate_conversion")` is read from the
#'   outer S3 object — not from `denominators$denominators` — and must match
#'   the `rate_conversion` argument when `rate_conversion = "blended_pool"`.
#' @param league_history A `league_history` S3 object (see [league_history()])
#'   or a duck-typed list with a `$team_season` data frame.  Required when
#'   `rate_conversion = "blended_pool"`.  `$team_season` must always contain `IP`
#'   and `AB`, and for each scored rate stat except OPS a column for the stat and
#'   one for its playing time, from which the baseline is computed.
#' @param rate_conversion Character scalar.  One of `"blended_pool"` (default),
#'   `"fixed_baseline"`, `"per_player"`, `"universal_constants"`, or
#'   `"team_ip_normalized"`.  The last three abort with
#'   `rotostats_error_not_implemented`.  `"fixed_baseline"` delegates to
#'   [convert_rate_stats()] (stub; also aborts).  When `"blended_pool"`,
#'   `attr(denominators, "rate_conversion")` must equal `"blended_pool"` or
#'   `sgp()` aborts with `rotostats_error_invalid_rate_conversion`.
#' @param pool_baseline Character scalar. Determines how pool constants are
#'   constructed for the blended-pool rate-stat formulas. Currently only
#'   \code{"projection_pool"} (the default) is implemented; any other value
#'   aborts with \code{rotostats_error_invalid_pool_baseline}. The other
#'   documented values (\code{"per_player"}, \code{"universal_constants"}) are
#'   not yet implemented.
#' @param league_config A `league_config` S3 object from [league_config()].
#'   Required when `rate_conversion = "blended_pool"` and
#'   `pool_baseline = "projection_pool"`.  Passed to `pool_sizes()` (an
#'   internal helper in `R/league-config.R`) to derive `pool_size_p` and
#'   `pool_size_b` from the league's roster structure rather than hard-coding
#'   roster depth.
#' @param baseline_era Numeric scalar or `NULL`.  Explicit ERA baseline used
#'   only when `rate_conversion = "fixed_baseline"`.  Passed through to
#'   [convert_rate_stats()]; ignored for `"blended_pool"`.
#' @param baseline_whip Numeric scalar or `NULL`.  Explicit WHIP baseline.
#'   See `baseline_era`.
#' @param baseline_avg Numeric scalar or `NULL`.  Explicit AVG baseline.
#'   See `baseline_era`.
#' @param rate_stat_formulas A named list of blended-pool formula descriptors
#'   in the shape returned by [rate_stat_formulas()], or `NULL` (the default)
#'   to use the package registry. When supplied, the user list **fully
#'   replaces** the package default — every rate stat the league scores must
#'   have an entry here or in `rate_denominators`. This is symmetric with
#'   [sgp_denominators()]'s `inverse_categories` argument. A scored rate stat with no matching
#'   registry entry aborts with `rotostats_error_unknown_rate_stat_formula`;
#'   a malformed override aborts with `rotostats_error_invalid_rate_stat_formula`.
#' @param rate_denominators Named character vector or `NULL` (the default).
#'   Volume column of custom or built-in rate stats, e.g. `c(MyStat = "PA")`, as
#'   in [replacement_level()]. Letter case does not matter, and names that are
#'   not scored are ignored. See Custom denominators. [par()] passes on the ones
#'   given to [replacement_level()].
#'
#' @return A tibble in the shared layout described in [valuation_output]:
#'   `sgp_<CAT>` per scored category in the order of `names(denominators)`, then
#'   `total_sgp`. A category is `NA` for the other side, when its column is
#'   missing, or when a rate stat has no projected playing time; `total_sgp`
#'   skips `NA`s.
#'
#' @seealso
#' \code{sgp_denominators()} for calibrating the denominators consumed by
#' this function; [league_config()] for constructing the league configuration
#' object; [league_history()] for the historical data object.
#'
#' @examples
#' # Toy example: two counting categories, three players
#' history <- list(
#'   team_season = data.frame(
#'     year = c(2022L, 2022L, 2022L, 2023L, 2023L, 2023L),
#'     team_id = rep(c("A", "B", "C"), 2),
#'     HR = c(150, 180, 210, 155, 185, 215),
#'     R = c(650, 700, 740, 660, 710, 750),
#'     IP = c(1350, 1380, 1410, 1360, 1390, 1420),
#'     AB = c(5400, 5500, 5600, 5420, 5520, 5620),
#'     stringsAsFactors = FALSE
#'   )
#' )
#'
#' config <- league_config(
#'   n_teams = 12L,
#'   roster_slots = c(
#'     "C" = 1,
#'     "1B" = 1,
#'     "2B" = 1,
#'     "3B" = 1,
#'     "SS" = 1,
#'     "OF" = 3,
#'     "DH" = 1
#'   ),
#'   pitcher_slots = 9L,
#'   budget = 260L,
#'   budget_split = 0.67,
#'   batting_categories = c("HR", "R"),
#'   pitcher_categories = character(0L)
#' )
#'
#' denoms <- sgp_denominators(
#'   history,
#'   scoring_categories = c("HR", "R"),
#'   exclude_years = integer(0)
#' )
#'
#' projections <- data.frame(
#'   HR = c(40L, 25L, 10L),
#'   R = c(90L, 80L, 70L),
#'   IP = c(0L, 0L, 0L), # pitching not scored — zeroes are fine
#'   AB = c(500L, 450L, 400L)
#' )
#'
#' \dontrun{
#'   # blended_pool requires league_history and league_config:
#'   result <- sgp(
#'     projections   = projections,
#'     denominators  = denoms,
#'     league_history = history,
#'     league_config  = config
#'   )
#'   result  # data frame: sgp_HR, sgp_R, total_sgp
#' }
#'
#' @importFrom utils head
#' @export
sgp <- function(
  projections,
  denominators,
  league_history = NULL,
  rate_conversion = "blended_pool",
  pool_baseline = "projection_pool",
  league_config = NULL,
  baseline_era = NULL,
  baseline_whip = NULL,
  baseline_avg = NULL,
  rate_stat_formulas = NULL,
  rate_denominators = NULL
) {
  # -------------------------------------------------------------------------
  # Step 1 — Normalize projections column names to uppercase (silent)
  # -------------------------------------------------------------------------
  names(projections) <- toupper(names(projections))

  # Internal hook for par(): rows marked `.is_replacement` are replacement stat
  # lines. They are scored like players, but are not part of the player pool.
  is_replacement <- if (".IS_REPLACEMENT" %in% names(projections)) {
    projections$.IS_REPLACEMENT
  } else {
    rep(FALSE, nrow(projections))
  }

  # -------------------------------------------------------------------------
  # Step 1b — Validate pool_baseline
  # -------------------------------------------------------------------------
  valid_pool_baselines <- "projection_pool"
  if (!pool_baseline %in% valid_pool_baselines) {
    cli::cli_abort(
      "{.arg pool_baseline} must be {.val projection_pool}, not {.val {pool_baseline}}. \\
       Other documented values ({.val per_player}, {.val universal_constants}) are not \\
       yet implemented.",
      class = "rotostats_error_invalid_pool_baseline"
    )
  }

  # -------------------------------------------------------------------------
  # Step 2 — Validate rate_conversion (value check)
  # -------------------------------------------------------------------------
  valid_rate_conversions <- c(
    "blended_pool",
    "fixed_baseline",
    "per_player",
    "universal_constants",
    "team_ip_normalized"
  )
  if (!rate_conversion %in% valid_rate_conversions) {
    cli::cli_abort(
      "{.arg rate_conversion} must be one of {.val {valid_rate_conversions}}, not {.val {rate_conversion}}.",
      class = "rotostats_error_invalid_rate_conversion"
    )
  }

  # -------------------------------------------------------------------------
  # Step 3 — Validate denominator compatibility (blended_pool only)
  # -------------------------------------------------------------------------
  if (rate_conversion == "blended_pool") {
    denom_rc <- attr(denominators, "rate_conversion")
    if (!identical(denom_rc, "blended_pool")) {
      cli::cli_abort(
        paste0(
          "{.arg denominators} was calibrated under {.val {denom_rc}} but ",
          "{.arg rate_conversion} = {.val \"blended_pool\"}. ",
          "Re-run {.fn sgp_denominators} with {.code rate_conversion = \"blended_pool\"} ",
          "or change {.arg rate_conversion} to match."
        ),
        class = "rotostats_error_invalid_rate_conversion"
      )
    }
  }

  # -------------------------------------------------------------------------
  # Step 4 — Abort for not-implemented methods
  # -------------------------------------------------------------------------
  if (
    rate_conversion %in%
      c("per_player", "universal_constants", "team_ip_normalized")
  ) {
    cli::cli_abort(
      paste0(
        "{.code rate_conversion = \"{rate_conversion}\"} is not yet implemented. ",
        "Use {.code rate_conversion = \"blended_pool\"} (default) or ",
        "{.code \"fixed_baseline\"}."
      ),
      class = "rotostats_error_not_implemented"
    )
  }

  # -------------------------------------------------------------------------
  # Step 5 — Delegate for rate_conversion = "fixed_baseline"
  # -------------------------------------------------------------------------
  if (rate_conversion == "fixed_baseline") {
    convert_rate_stats(
      league_history = league_history,
      baseline_era = baseline_era,
      baseline_whip = baseline_whip,
      baseline_avg = baseline_avg,
      projections = projections,
      league_config = league_config
    )
    # convert_rate_stats() always aborts — this line is never reached.
  }

  # -------------------------------------------------------------------------
  # Step 6 — Validate required inputs for blended_pool
  # (Only reached when rate_conversion == "blended_pool")
  # -------------------------------------------------------------------------

  # 6a. league_history required
  if (is.null(league_history)) {
    cli::cli_abort(
      "{.arg league_history} is required when {.code rate_conversion = \"blended_pool\"}.",
      class = "rotostats_error_missing_config_field"
    )
  }

  # 6b. league_config required for projection_pool
  if (is.null(league_config)) {
    cli::cli_abort(
      "{.arg league_config} is required when {.code pool_baseline = \"projection_pool\"}.",
      class = "rotostats_error_missing_config_field"
    )
  }

  # 6c. Validate league_history$team_season
  ts <- league_history[["team_season"]]
  if (is.null(ts) || !is.data.frame(ts)) {
    cli::cli_abort(
      "{.code league_history$team_season} must be a non-NULL data.frame.",
      class = "rotostats_error_missing_team_season"
    )
  }

  # 6d. Normalize ts column names to uppercase
  names(ts) <- toupper(names(ts))

  # 6e. Validate ts contains IP and AB
  ts_missing_cols <- setdiff(c("IP", "AB"), names(ts))
  if (length(ts_missing_cols) > 0L) {
    cli::cli_abort(
      "{.code league_history$team_season} must contain {.val IP} and {.val AB} columns to derive rate-stat baselines.",
      class = "rotostats_error_missing_required_column"
    )
  }

  # -------------------------------------------------------------------------
  # Step 7 — Derive scored_cats, rate_cats, count_cats
  # -------------------------------------------------------------------------
  scored_cats <- names(denominators) # dispatches names.sgp_denominators()

  # Resolve effective rate-stat formula registry. NULL = package default;
  # a user override fully replaces the registry (symmetric with
  # sgp_denominators()'s inverse_categories override).
  effective_registry <- if (is.null(rate_stat_formulas)) {
    RATE_STAT_FORMULAS
  } else {
    .validate_rate_stat_formulas(rate_stat_formulas)
  }
  if (!is.null(rate_denominators)) {
    checkmate::assert_character(
      rate_denominators, names = "named", any.missing = FALSE
    )
    names(rate_denominators) <- toupper(names(rate_denominators))
    # Of a repeated name the last one counts, as in replacement_level()
    rate_denominators <- rate_denominators[
      !duplicated(names(rate_denominators), fromLast = TRUE)
    ]
    if (!is.null(rate_stat_formulas)) {
      rate_denominators <- rate_denominators[
        !names(rate_denominators) %in% names(effective_registry)
      ]
    }
    effective_registry <- .apply_rate_denominators(
      effective_registry, rate_denominators, scored_cats, league_config
    )
  }

  # Per-category side: "pitcher" or "batter".
  # Rate stats: read pool_type from the registry entry.
  # Counting stats: fall back to .classify_category_side() (which returns
  # "batter"/"pitcher").
  .cat_side <- function(cat) {
    entry <- effective_registry[[cat]]
    if (!is.null(entry) && !is.null(entry$pool_type)) {
      return(entry$pool_type)
    }
    .classify_category_side(cat)
  }

  # Rate stats are the scored categories with a registry entry; the rest are
  # counting stats.
  registry_names <- names(effective_registry)
  rate_cats <- intersect(scored_cats, registry_names)
  count_cats <- setdiff(scored_cats, rate_cats)

  # A league-declared inverse set overrides the registry's directions; without
  # one, the registry (package default or user-supplied) decides for rate stats.
  inverse_cats <- .effective_inverse_categories(league_config)
  if (length(league_config$inverse_categories) > 0L) {
    for (cat in rate_cats) {
      effective_registry[[cat]]$direction <-
        if (cat %in% inverse_cats) "inverse" else "standard"
    }
  }

  # A rate stat without a registry entry must not be divided like a counting
  # stat, whether the package has no formula for it or an override dropped it.
  unknown_rate_stats <- count_cats[.is_known_rate_stat(count_cats)]
  if (length(unknown_rate_stats) > 0L) {
    two_sided <- grep("^(K|BB|SO)%$", unknown_rate_stats, value = TRUE)
    cli::cli_abort(
      c(
        "Scored rate stat(s) {.val {unknown_rate_stats}} have no entry in the effective {.arg rate_stat_formulas} registry.",
        "i" = "Add entries for the missing rate stat(s), drop them from {.code config$categories}, or pass {.arg rate_stat_formulas = NULL} to use the package default.",
        if (length(two_sided) > 0L) {
          c("i" = "Batters and pitchers are scored separately: use {.val {paste0(two_sided, '_BATTER')}} or {.val {paste0(two_sided, '_PITCHER')}}.")
        }
      ),
      class = "rotostats_error_unknown_rate_stat_formula"
    )
  }

  # A formula written for one side cannot score the other (e.g. BABIP allowed).
  for (cat in rate_cats) {
    formula_side <- .cat_side(cat)
    config_side <- c(
      batter = cat %in% league_config$batting_categories,
      pitcher = cat %in% league_config$pitcher_categories
    )
    if (any(config_side) && !config_side[[formula_side]]) {
      cli::cli_abort(
        c(
          "{.val {cat}} is scored as a {names(which(config_side))} category, but its rate-stat formula is for {formula_side}s.",
          "i" = "Move it to the other side of {.arg league_config}, or supply an entry with the right {.field pool_type} in {.arg rate_stat_formulas}."
        ),
        class = "rotostats_error_unknown_rate_stat_formula"
      )
    }
  }

  # -------------------------------------------------------------------------
  # Step 8 — Derive SVHD as SV + HLD (or HD) when projections lack it
  # -------------------------------------------------------------------------
  hld_col <- intersect(c("HLD", "HD"), names(projections))
  if (
    "SVHD" %in% scored_cats &&
      !"SVHD" %in% names(projections) &&
      "SV" %in% names(projections) &&
      length(hld_col) > 0L
  ) {
    hld_col <- hld_col[[1L]]
    projections$SVHD <- projections$SV + projections[[hld_col]]
    rlang::inform(
      paste0(
        "SVHD derived as SV + ",
        hld_col,
        ". ",
        "Verify that this definition matches your league's hold rules."
      ),
      .frequency = "once",
      .frequency_id = "sgp_svhd_derivation"
    )
  }

  # -------------------------------------------------------------------------
  # Step 9 — Detect and warn about missing scored category columns
  # -------------------------------------------------------------------------
  missing_cats <- character(0L)
  for (cat in scored_cats) {
    f_check <- effective_registry[[cat]]
    # Multi-component entries (e.g., OPS) have no single source column.
    # Their component columns are checked later in .compute_multicomponent_sgp().
    if (!is.null(f_check) && !is.null(f_check$components)) next
    src_col_for_check <- .resolve_source_col(effective_registry, cat)
    if (!src_col_for_check %in% names(projections)) {
      col_name <- paste0("sgp_", cat)
      cli::cli_warn(
        paste0(
          "Scored category {.val {cat}} requires column {.val {src_col_for_check}} ",
          "in {.arg projections}; not found. ",
          "{.code ",
          col_name,
          "} will be {.code NA} for all players."
        ),
        class = "rotostats_warning_missing_category_column"
      )
      missing_cats <- c(missing_cats, cat)
    }
  }

  # -------------------------------------------------------------------------
  # Step 10 — Compute baseline year and pool-weighted averages
  # -------------------------------------------------------------------------

  # Validate ts has each scored rate stat's rate column and denominator column.
  # Rate stats in missing_cats are skipped — their SGP columns are NA-filled.
  # Multi-component entries (e.g., OPS) derive their baselines from the
  # projection pool rather than league_history, so they are skipped here.
  baseline_cats <- Filter(
    function(cat) is.null(effective_registry[[cat]]$components),
    setdiff(rate_cats, missing_cats)
  )
  # History column holding each rate stat.
  history_cols <- vapply(
    baseline_cats,
    function(cat) .history_rate_col(effective_registry, cat, names(ts)),
    character(1L)
  )
  # One history column cannot be the baseline for both batters and pitchers.
  for (col in unique(history_cols)) {
    sharing <- baseline_cats[history_cols == col]
    sides <- vapply(sharing, .cat_side, character(1L))
    if (length(unique(sides)) > 1L) {
      cli::cli_abort(
        c(
          "{.code league_history$team_season} must contain separate {.val {sharing}} columns.",
          "x" = "A single {.val {col}} column cannot be the baseline for both batters and pitchers."
        ),
        class = "rotostats_error_missing_required_column"
      )
    }
  }

  for (cat in baseline_cats) {
    needed_in_ts <- c(
      history_cols[[cat]],
      effective_registry[[cat]]$denominator_col
    )
    ts_missing <- setdiff(needed_in_ts, names(ts))
    if (length(ts_missing) > 0L) {
      cli::cli_abort(
        "{.code league_history$team_season} must contain {.val {needed_in_ts}} columns to derive the {.val {cat}} rate-stat baseline.",
        class = "rotostats_error_missing_required_column"
      )
    }
  }

  # 10a. Identify baseline_year: the most recent year that the denominators'
  # calibration did not exclude.
  exclude_years <- .baseline_exclude_years(denominators)
  usable_years <- sort(setdiff(as.integer(ts$YEAR), exclude_years))
  if (length(usable_years) == 0L && length(baseline_cats) > 0L) {
    cli::cli_abort(
      c(
        "{.code league_history$team_season} has no year to use as the rate-stat baseline.",
        "i" = "Excluded year(s): {.val {exclude_years}}. Add another season, or change {.arg exclude_years} in {.fn sgp_denominators}."
      ),
      class = "rotostats_error_no_valid_years"
    )
  }
  baseline_year <- utils::tail(usable_years, 1L)

  if (length(baseline_year) > 0L) {
    cli::cli_inform(
      "Using {.val {baseline_year}} as the baseline year for rate-stat pool averages."
    )
  }

  # 10b. Filter ts to baseline_year
  ts_base <- ts[as.integer(ts$YEAR) %in% baseline_year, , drop = FALSE]

  # 10c. Compute weighted means for each scored rate stat.
  # Multi-component entries (e.g., OPS) are skipped here; their component
  # baselines always come from the projection pool, even when a component is
  # itself scored, so that sgp_OPS does not depend on the other categories.
  baselines <- list()
  for (cat in baseline_cats) {
    baselines[[cat]] <- stats::weighted.mean(
      ts_base[[history_cols[[cat]]]],
      ts_base[[effective_registry[[cat]]$denominator_col]]
    )
  }

  # -------------------------------------------------------------------------
  # Step 11 — Build pool constants (blended_pool + projection_pool)
  # -------------------------------------------------------------------------

  # 11a. Get pool sizes
  ps <- pool_sizes(league_config)
  pool_size_p <- ps$pitchers
  pool_size_b <- ps$batters

  # Validate that each scored rate stat's denominator column is present in
  # projections. Skipped for rate stats whose rate column is entirely absent
  # (already handled via Step 9's missing_cats NA-fill).
  # Multi-component entries (e.g., OPS) have no single denominator_col;
  # their component columns are validated in .compute_multicomponent_sgp().
  for (cat in setdiff(rate_cats, missing_cats)) {
    f <- effective_registry[[cat]]
    if (!is.null(f$components)) next
    if (!f$denominator_col %in% names(projections)) {
      cli::cli_abort(
        "{.arg projections} must contain a {.val {f$denominator_col}} column when {.val {cat}} is a scored rate stat.",
        class = "rotostats_error_missing_rate_denominator_column"
      )
    }
  }

  # 11b. One pool per side and denominator column: both sides can share a
  # column name (BB is walks drawn for batters, walks allowed for pitchers).
  pools <- list()
  # Per-team numerator and denominator totals, keyed by category. Multi-component
  # entries (e.g., OPS) hold one set of totals per component.
  pool_totals <- list()

  for (cat in setdiff(rate_cats, missing_cats)) {
    f <- effective_registry[[cat]]
    parts <- if (is.null(f$components)) {
      stats::setNames(list(f), .resolve_source_col(effective_registry, cat))
    } else {
      f$components
    }

    totals <- list()
    for (rate_col in names(parts)) {
      part <- parts[[rate_col]]
      denom_col <- part$denominator_col
      # Absent component columns are reported by .compute_multicomponent_sgp().
      if (!all(c(rate_col, denom_col) %in% names(projections))) next
      key <- paste(f$pool_type, denom_col)
      if (is.null(pools[[key]])) {
        pools[[key]] <- .team_pool(
          projections[!is_replacement, , drop = FALSE],
          denom_col,
          if (identical(f$pool_type, "pitcher")) pool_size_p else pool_size_b,
          league_config$n_teams,
          side = f$pool_type
        )
      }
      totals[[rate_col]] <- .rate_totals(
        pools[[key]], rate_col, denom_col, part$numerator_fn
      )
    }
    pool_totals[[cat]] <- if (is.null(f$components)) totals[[1L]] else totals
  }

  # -------------------------------------------------------------------------
  # Step 12 — Detect zero IP/AB for individual players (rate stats)
  # Warnings emitted in Step 14 where computations occur.
  # -------------------------------------------------------------------------

  # -------------------------------------------------------------------------
  # Steps 13-14 — Compute per-category SGP columns
  # Collect into a list, then assemble the data frame in Step 15.
  # -------------------------------------------------------------------------

  n_players <- nrow(projections)

  # Side classification per row: "batter", "pitcher", "two_way", or NA.
  # Used to NA-fill cross-side sgp cells. Rows with NA classification (e.g.,
  # par()'s replacement rows, which lack player_type / pos_eligibility) are
  # skipped by the cross-side mask so their SGP values are preserved.
  row_side <- .player_side(projections)

  # Pre-allocate named list of SGP vectors keyed by sanitized column name.
  sgp_col_names <- paste0("sgp_", scored_cats)
  sgp_cols <- stats::setNames(
    vector("list", length(scored_cats)),
    sgp_col_names
  )

  # ---- Counting stats (Step 13) -------------------------------------------
  for (cat in count_cats) {
    col_sgp <- paste0("sgp_", cat)
    if (cat %in% missing_cats) {
      sgp_cols[[col_sgp]] <- rep(NA_real_, n_players)
    } else {
      sign <- if (cat %in% inverse_cats) -1 else 1
      sgp_cols[[col_sgp]] <- sign * projections[[cat]] / denominators[cat]
    }
    # NA-fill rows whose side disagrees with the category's side.
    side <- .cat_side(cat)
    if (!is.na(side) && !all(is.na(row_side))) {
      cross <- !is.na(row_side) & row_side != "two_way" & row_side != side
      sgp_cols[[col_sgp]][cross] <- NA_real_
    }
  }

  # ---- Rate stats (Step 14) ------------------------------------------------
  # Iterate over scored rate stats in registry order. Emit a single
  # zero-playing-time warning per denominator column so that scoring
  # multiple rate stats that share a denominator (e.g., ERA + WHIP both
  # depending on IP) doesn't produce duplicate warnings.
  warned_denom_cols <- character(0L)

  for (cat in rate_cats) {
    col_sgp <- paste0("sgp_", cat)

    if (cat %in% missing_cats) {
      sgp_cols[[col_sgp]] <- rep(NA_real_, n_players)
      next
    }

    f <- effective_registry[[cat]]

    # Multi-component entries (e.g., OPS) are handled by a dedicated helper.
    if (!is.null(f$components)) {
      sgp_cols[[col_sgp]] <- unname(.compute_multicomponent_sgp(
        cat          = cat,
        entry        = f,
        projections  = projections,
        totals       = pool_totals[[cat]],
        denominators = denominators,
        n_players    = n_players,
        row_side     = row_side
      ))
      next
    }

    denom_col <- f$denominator_col
    player_denom <- projections[[denom_col]]
    zero_denom <- player_denom == 0 | is.na(player_denom)

    # Only players on the category's own side: batters have no IP by design.
    cat_side <- .cat_side(cat)
    off_side <- !is.na(cat_side) & !is.na(row_side) &
      row_side != "two_way" & row_side != cat_side
    warn_rows <- zero_denom & !off_side & !is_replacement

    if (any(warn_rows) && !denom_col %in% warned_denom_cols) {
      zero_names <- if ("NAME" %in% names(projections)) {
        projections$NAME[warn_rows]
      } else {
        which(warn_rows)
      }
      cli::cli_warn(
        paste0(
          "Player(s) with 0 or NA projected ",
          denom_col,
          ": ",
          paste(zero_names, collapse = ", "),
          ". Rate-stat SGP for {.val ",
          denom_col,
          "}-denominated categories set to {.code NA}."
        ),
        class = "rotostats_warning_zero_playing_time"
      )
      warned_denom_cols <- c(warned_denom_cols, denom_col)
    }

    src_col <- .resolve_source_col(effective_registry, cat)
    player_rate <- projections[[src_col]]
    player_num <- f$numerator_fn(player_rate, player_denom)
    denom_total <- pool_totals[[cat]]$denom
    num_total <- pool_totals[[cat]]$num

    blended <- (num_total + player_num) * f$scale / (denom_total + player_denom)
    baseline <- baselines[[cat]]

    sgp_vec <- if (identical(f$direction, "standard")) {
      (blended - baseline) / denominators[cat]
    } else {
      (baseline - blended) / denominators[cat]
    }
    sgp_vec[zero_denom] <- NA_real_

    sgp_cols[[col_sgp]] <- unname(sgp_vec)

    # NA-fill rows whose side disagrees with the category's side.
    side <- .cat_side(cat)
    if (!is.na(side) && !all(is.na(row_side))) {
      cross <- !is.na(row_side) & row_side != "two_way" & row_side != side
      sgp_cols[[col_sgp]][cross] <- NA_real_
    }
  }

  # -------------------------------------------------------------------------
  # Step 15 — Assemble result data frame
  # -------------------------------------------------------------------------
  total <- rowSums(do.call(cbind, sgp_cols), na.rm = TRUE)

  # total_sgp uses na.rm = TRUE so cross-side NAs (and absent-stat NAs) do not
  # poison the total. Matches zaa()/zar()/par()/pvm() design.
  .valuation_output(
    source = projections,
    values = c(sgp_cols, list(total_sgp = total)),
    config = league_config,
    units = "sgp",
    anchor = "none",
    player_type = if (!all(is.na(row_side))) row_side
  )
}

# Formula registry with the `rate_denominators` overrides of the scored
# categories applied.
#
# rate x volume with scale 1 is enough for any volume-weighted mean: a scale such
# as ERA's 9 cancels out. A new entry takes its side from the league, and starts
# with the package's direction.
#' @noRd
.apply_rate_denominators <- function(registry, overrides, scored_cats, config) {
  for (cat in intersect(scored_cats, names(overrides))) {
    volume_col <- toupper(overrides[[cat]])
    entry <- registry[[cat]]
    if (!is.null(entry$denominator_col)) {
      registry[[cat]]$denominator_col <- volume_col
      next
    }
    # OPS by its usual column is no change
    if (!is.null(entry) &&
        identical(volume_col, .rate_volume_cols(cat, "batter")[[cat]])) {
      next
    }
    side <- if (cat %in% toupper(config$batting_categories)) {
      "batter"
    } else if (cat %in% toupper(config$pitcher_categories)) {
      "pitcher"
    } else {
      cli::cli_abort(
        c(
          "Can't tell whether {.val {cat}} is a batter or a pitcher stat.",
          "i" = "Score it in {.arg league_config}, or supply an entry with a {.field pool_type} in {.arg rate_stat_formulas}."
        ),
        class = "rotostats_error_unknown_rate_stat_formula",
        call = rlang::caller_env()
      )
    }
    registry[[cat]] <- list(
      denominator_col = volume_col,
      scale = 1,
      numerator_fn = function(rate, denom) rate * denom,
      direction = if (cat %in% INVERSE_CATEGORIES) "inverse" else "standard",
      pool_type = side
    )
  }
  registry
}

# ---------------------------------------------------------------------------
# Baseline helpers
# ---------------------------------------------------------------------------

# Years left out when sgp_denominators() calibrated `denominators`. Objects that
# do not record them get the sgp_denominators() default.
#' @noRd
.baseline_exclude_years <- function(denominators) {
  meta <- if (is.list(denominators)) denominators$meta
  if ("exclude_years" %in% names(meta)) {
    meta$exclude_years
  } else {
    eval(formals(sgp_denominators)$exclude_years)
  }
}

# League-history column for a rate stat. Projections hold one side per row, so
# both sides share K%; a team-season row covers both sides, so its rates carry
# the category's own name (K%_BATTER) when both are recorded.
#' @noRd
.history_rate_col <- function(registry, cat, history_cols) {
  if (cat %in% history_cols) cat else .resolve_source_col(registry, cat)
}

# ---------------------------------------------------------------------------
# .team_pool() — average team's playing-time pool
# ---------------------------------------------------------------------------

# Select the league-wide pool (top `pool_size` players by `volume_col`) and
# scale it to one average team. SGP denominators are gaps between teams, so a
# player's marginal effect must be measured on a single team's rate.
#
# `side` ("batter" or "pitcher") limits the pool to rows scored on that side,
# "two_way" rows included. Rows of unknown side are used only when no row is
# known to be on `side`. sgp() leaves par()'s replacement rows out beforehand.
#
# Returns: list(players, team_slots, team_share, denom_total); denom_total is
# per team.
#' @noRd
.team_pool <- function(projections, volume_col, pool_size, n_teams,
                       side = NULL) {
  if (!is.null(side)) {
    row_side <- .player_side(projections)
    eligible <- row_side %in% c(side, "two_way")
    if (!any(eligible)) eligible <- is.na(row_side)
    projections <- projections[eligible, , drop = FALSE]
  }
  top <- head(order(projections[[volume_col]], decreasing = TRUE), pool_size)
  .scale_to_team(
    projections[top, , drop = FALSE], volume_col, pool_size / n_teams
  )
}

# team_share is slots-per-team / players-in-pool: 1 / n_teams when the pool is
# full, and still a full team's volume when fewer players are projected.
#' @noRd
.scale_to_team <- function(players, volume_col, team_slots) {
  volume <- players[[volume_col]]
  n_players <- sum(!is.na(volume) & volume > 0)
  team_share <- if (n_players > 0L) team_slots / n_players else 0
  list(
    players = players,
    team_slots = team_slots,
    team_share = team_share,
    denom_total = sum(volume, na.rm = TRUE) * team_share
  )
}

# Per-team numerator and denominator of one rate stat over a .team_pool().
# Players with a missing rate are dropped from both; the rest are scaled back up
# to a full team's volume.
#' @noRd
.rate_totals <- function(pool, rate_col, volume_col, numerator_fn) {
  num <- numerator_fn(pool$players[[rate_col]], pool$players[[volume_col]])
  used <- !is.na(num)
  scaled <- .scale_to_team(
    pool$players[used, , drop = FALSE], volume_col, pool$team_slots
  )
  list(num = sum(num[used]) * scaled$team_share, denom = scaled$denom_total)
}

# ---------------------------------------------------------------------------
# .compute_multicomponent_sgp() — internal helper for OPS-style rate stats
# ---------------------------------------------------------------------------

#' Compute SGP for a multi-component rate stat (e.g., OPS = OBP + SLG)
#'
#' Each component's blended-pool marginal is computed independently, then
#' summed and divided by the top-level denominator (from `denominators`).
#' `totals` holds each component's .rate_totals(), named by component. Each
#' component's baseline is its own pool average.
#'
#' @noRd
.compute_multicomponent_sgp <- function(cat, entry, projections, totals,
                                        denominators, n_players, row_side) {
  marginal_total <- rep(0, n_players)

  for (child_name in names(entry$components)) {
    child     <- entry$components[[child_name]]
    denom_col <- child$denominator_col

    if (!(child_name %in% names(projections))) {
      cli::cli_warn(
        "Multi-component category {.val {cat}} requires column {.val {child_name}} in {.arg projections}; not found. SGP for {.val {cat}} set to NA.",
        class = "rotostats_warning_missing_category_column"
      )
      return(rep(NA_real_, n_players))
    }
    if (!(denom_col %in% names(projections))) {
      cli::cli_warn(
        "Multi-component category {.val {cat}} requires denominator column {.val {denom_col}} in {.arg projections}; not found. SGP for {.val {cat}} set to NA.",
        class = "rotostats_warning_missing_category_column"
      )
      return(rep(NA_real_, n_players))
    }

    player_rate  <- projections[[child_name]]
    player_denom <- projections[[denom_col]]
    player_num   <- child$numerator_fn(player_rate, player_denom)

    num_total   <- totals[[child_name]]$num
    denom_total <- totals[[child_name]]$denom

    blended  <- (num_total + player_num) * child$scale /
                  (denom_total + player_denom)
    baseline <- num_total * child$scale / denom_total

    marginal_total <- marginal_total + (blended - baseline)
  }

  if (identical(entry$direction, "inverse")) {
    sgp_vec <- -marginal_total / denominators[cat]
  } else {
    sgp_vec <- marginal_total / denominators[cat]
  }

  # NA rows where any component denominator is zero or NA
  for (child_name in names(entry$components)) {
    denom_col <- entry$components[[child_name]]$denominator_col
    pd <- projections[[denom_col]]
    sgp_vec[is.na(pd) | pd == 0] <- NA_real_
  }

  # NA-fill rows whose side disagrees with the entry's pool_type
  side_for_pool <- entry$pool_type  # "batter" or "pitcher"
  if (!all(is.na(row_side))) {
    cross <- !is.na(row_side) & row_side != "two_way" & row_side != side_for_pool
    sgp_vec[cross] <- NA_real_
  }

  sgp_vec
}
