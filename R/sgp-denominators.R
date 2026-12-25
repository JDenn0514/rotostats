# sgp_denominators() — main exported function
# convert_rate_stats() — stub

# ---------------------------------------------------------------------------
# convert_rate_stats() stub
# ---------------------------------------------------------------------------

#' Convert rate statistics to counting-stat equivalents (stub)
#'
#' @description
#' This function is not yet implemented. When complete it will convert rate
#' statistics (ERA, WHIP, AVG) to counting-stat equivalents using a fixed
#' baseline approach, enabling the `rate_conversion = "fixed_baseline"` path in
#' [sgp_denominators()].
#'
#' Until then, calling this function — directly or via
#' `sgp_denominators(rate_conversion = "fixed_baseline")` — always aborts with
#' class `rotostats_error_not_implemented`. Use the default
#' `rate_conversion = "blended_pool"` instead.
#'
#' @param league_history A `league_history` S3 object or duck-typed list with
#'   a `$team_season` data.frame. Not used (stub).
#' @param baseline_era Numeric. Fixed baseline ERA. Not used (stub).
#' @param baseline_whip Numeric. Fixed baseline WHIP. Not used (stub).
#' @param baseline_avg Numeric. Fixed baseline AVG. Not used (stub).
#' @param projections Data frame of player projections. Not used (stub).
#' @param league_config League configuration object. Not used (stub).
#'
#' @return Does not return; always aborts with
#'   `rotostats_error_not_implemented`.
#'
#' @seealso [sgp_denominators()]
#' @export
convert_rate_stats <- function(
  league_history,
  baseline_era = NULL,
  baseline_whip = NULL,
  baseline_avg = NULL,
  projections = NULL,
  league_config = NULL
) {
  cli::cli_abort(
    paste0(
      "{.fn convert_rate_stats} is not yet implemented. ",
      "Use {.code rate_conversion = \"blended_pool\"} (default) for now. ",
      "See the {.arg rate_conversion} parameter in {.fn sgp_denominators} for alternatives."
    ),
    class = "rotostats_error_not_implemented"
  )
}

# ---------------------------------------------------------------------------
# sgp_denominators()
# ---------------------------------------------------------------------------

#' Compute SGP denominators for rotisserie scoring categories
#'
#' @description
#' Estimates the SGP (Standings Gain Points) denominator for each scoring
#' category by fitting OLS (or an alternative method) to historical team-season
#' standings data. The denominator for category *c* is the number of additional
#' category units required to move up one place in the standings, on average,
#' calibrated from your league's history.
#'
#' `league_history` may be a formal `league_history` S3 object (see
#' `league_history()`) or any list with a `$team_season` data.frame containing
#' `year`, `team_id`, and category columns (duck-typing).
#'
#' @param league_history A `league_history` S3 object **or** a plain list with a
#'   `$team_season` data.frame. The data.frame must contain at minimum `year`,
#'   `team_id`, and one column per scoring category. Column names are
#'   case-insensitive; they are normalized to uppercase internally. The
#'   playing-time columns `IP`, `AB`, `PA` and `TBF`, which [sgp()] reads from
#'   the same history, are never inferred as categories.
#' @param scoring_categories Character vector of category column names, or
#'   `NULL` (default) to take the categories of `config`, or without a `config`
#'   to infer them from `league_history$team_season`. Explicit
#'   specification suppresses the inference message and is recommended for
#'   production use.
#' @param n_teams Positive integer or `NULL` (default). When `NULL`, the number
#'   of teams is inferred per year from row counts; years with different counts
#'   produce a `rotostats_warning_uneven_team_counts` warning. When an integer
#'   is supplied, every year must have exactly that many rows.
#' @param years Global calibration window. One of:
#'   - `"all"` (default) — all years present in `league_history`.
#'   - An integer vector of specific years.
#'   - A year-window helper: [after()], [before()], [between()], [last()].
#'   Per-category overrides via `category_spec` take precedence. Years in
#'   `exclude_years` are removed after the window is applied.
#' @param weights Global year-weighting scheme. One of:
#'   - A weight constructor: [flat()], [linear_decay()], or [exp_decay()]
#'     (default: `exp_decay(0.9)`).
#'   - `"flat"` or `"linear"` as character shorthands.
#'   - A plain function of signature `function(years_ago)` returning one
#'     finite, non-negative number.
#'   Per-category overrides via `category_spec` take precedence.
#' @param method Character. Denominator estimation method. One of:
#'   - `"ols"` (default) — OLS slope from `standings_position ~ category_total`.
#'   - `"gap"` — mean adjacent gap between sorted team totals.
#'   - `"trimmed_gap"` — 10%-trimmed mean adjacent gap.
#'   - `"sd"` — `sd(totals) * (n - 1) / E[R_n]`, where `E[R_n]` is the
#'     expected range of `n` standard normals (see [expected_range_normal()]).
#' @param category_spec A [cal_spec()] object providing per-category overrides
#'   for `years` and/or `weights`, or `NULL` (default). Build with
#'   `cal_spec(CAT = cal(years = ..., weights = ...))`. Names are
#'   case-insensitive. A name that is not a scored category aborts with
#'   `rotostats_error_invalid_category_spec`.
#' @param outlier_filter Logical. When `TRUE`, team-season rows whose category
#'   value falls more than 1.5 × IQR outside the league median for that
#'   category-year are excluded before fitting. Default: `FALSE`.
#' @param exclude_years Integer vector of years excluded from all calibration
#'   windows. Default: `2020L` (COVID-shortened season).
#' @param inverse_categories Optional character vector. Categories whose OLS
#'   rank is direction-flipped before fitting (`n + 1 - rank(total)` replaces
#'   `rank(total)`), so that lower totals receive higher standings positions.
#'   Default `NULL` triggers three-layer resolution: (1) this explicit argument
#'   when non-NULL (full replacement — config is not consulted); (2)
#'   `config$inverse_categories` when `config` is supplied and its field is
#'   non-NULL; (3) `intersect(scoring_categories, inverse_categories())`
#'   (package default, preserves ERA/WHIP behavior). Normalized to uppercase
#'   internally. When passed explicitly, every element must be in the effective
#'   scored-category set; otherwise aborts with
#'   `rotostats_error_invalid_inverse_categories`. An empty vector
#'   (`character(0)`) may be passed as an explicit Layer-1 override that
#'   disables all direction flips (bypasses all three layers).
#' @param config Optional [`league_config`] object from [league_config()].
#'   When non-NULL, `config$inverse_categories` is consulted as Layer-2
#'   fallback when `inverse_categories` is `NULL`. Its batting and pitcher
#'   categories are used when `scoring_categories` is `NULL`. No other fields of
#'   `config` are used in this function. Default `NULL`.
#' @param rate_conversion Character. One of `"blended_pool"` (default) or
#'   `"fixed_baseline"`. The `"fixed_baseline"` path requires `league_history`
#'   to already be of class `"sgp_history_transformed"`; otherwise it calls the
#'   not-yet-implemented [convert_rate_stats()] stub and aborts with
#'   `rotostats_error_not_implemented`.
#' @param roto_pts_col Character. Column name for total roto points in
#'   `team_season`, case-insensitive. The column is ignored: it is not inferred
#'   as a scoring category or reported as unrecognized, and its values are not
#'   checked or used. Default: `"roto_pts"`.
#' @param n_bootstrap Non-negative integer. Number of year-level bootstrap
#'   replicates for CI estimation. `0L` (default) disables bootstrapping. When
#'   positive, year-level percentile bootstrap CIs are returned in
#'   `$bootstrap_ci`. A category with only one usable season resamples teams
#'   within that season instead, with a
#'   `rotostats_warning_single_season_bootstrap` warning. See the Caveats
#'   section for coverage properties.
#' @param denom_floor Positive numeric. Near-zero guard threshold. If
#'   `abs(weighted_slope) < denom_floor` under `method = "ols"`, the function
#'   aborts with `rotostats_error_invalid_denominator`. A year whose category
#'   variance is below `denom_floor` is dropped under every method. Default:
#'   `1e-9`.
#' @param ci_level Numeric in `(0, 1)`. Bootstrap CI nominal coverage level.
#'   Used only when `n_bootstrap > 0`. Default: `0.95`.
#'
#' @return An S3 object of class `c("sgp_denominators", "list")` with the
#'   following slots:
#'   \describe{
#'     \item{`$denominators`}{Named numeric vector, one entry per scored
#'       category. Names are uppercase category names.}
#'     \item{`$year_diagnostics`}{data.frame with one row per
#'       (year × category) combination. Columns: `year`, `category`,
#'       `n_teams`, `slope` (OLS only; `NA` for other methods),
#'       `r_squared` (OLS only), `weight` (normalized, sums to 1 within
#'       category), `standings_pos_source` (factor: `"category_pts"` or
#'       `"rank"`).}
#'     \item{`$bootstrap_ci`}{data.frame or `NULL`. When non-NULL: columns
#'       `category`, `ci_lower`, `ci_upper`, `ci_level`, `n_bootstrap`.}
#'     \item{`$call`}{The matched call, captured at function entry.}
#'     \item{`$meta`}{Named list: `rate_conversion`, `method`, `years_used`
#'       (integer vector of all years that entered any category's
#'       calibration), `exclude_years`, `package_version`.}
#'   }
#'   Additionally, `attr(result, "rate_conversion")` is set to the
#'   `rate_conversion` value for backward compatibility with downstream code.
#'
#' @details
#' ## Estimation methods
#'
#' **`"ols"`**: Fits `standings_position ~ category_total` via OLS for each
#' category-year. Standings position is the direction-aware rank (1 = last
#' place, `n` = first place). For inverse categories (ERA, WHIP) the rank is
#' flipped — `n + 1 - rank(total)` — so that lower totals receive higher
#' rank numbers and the OLS slope is negative. When `team_season` has a column of
#' standings points for the category, named `<CAT>_PTS` (e.g. `HR_PTS`), those
#' points replace the rank, and teams without points are left out. The
#' denominator is `1 / |weighted_mean_slope|`.
#'
#' **`"gap"`**: Mean of adjacent gaps between sorted totals,
#' `mean(diff(sort(totals)))`, equivalent to `range / (n - 1)`. No rank
#' fitting required; sign convention does not apply.
#'
#' **`"trimmed_gap"`**: Same as `"gap"` but with 10% trimming from each end
#' of the gap vector to reduce sensitivity to outliers.
#'
#' **`"sd"`**: `sd(totals) * (n - 1) / E[R_n]`, where `E[R_n]` is the
#' expected range of `n` standard normal variables (see
#' [expected_range_normal()]). This method targets a different estimand than
#' OLS — its output is approximately 12x larger for typical 12-team leagues.
#' Do not mix OLS and SD denominators across categories.
#'
#' ## Degenerate years
#'
#' A year is dropped from a category, with a warning, when the category has
#' fewer than 2 valid teams (`rotostats_warning_empty_category_year` for none,
#' `rotostats_warning_too_few_teams` for one) or when all teams are tied
#' (`rotostats_warning_zero_variance_category`). If no year is left, the
#' denominator is `NA` with a `rotostats_warning_no_valid_years` warning. A
#' denominator that would be zero, negative or infinite is never returned; the
#' function aborts with `rotostats_error_invalid_denominator`.
#'
#' The `denom_floor` guard caused zero near-zero triggers across 115,000
#' simulation runs under tested DGPs; the default is conservative, not
#' load-bearing.
#'
#' ## Backward compatibility
#' Code written against the old named-numeric-vector API continues to work
#' without modification:
#' ```r
#' denoms <- sgp_denominators(history, ...)
#' attr(denoms, "rate_conversion")  # character
#' as.numeric(denoms)               # named numeric vector
#' denoms["HR"]                     # numeric scalar
#' names(denoms)                    # character vector of category names
#' length(denoms)                   # integer
#' ```
#'
#' ## Dependency notes
#' `convert_rate_stats()` is a stub only. The
#' `rate_conversion = "fixed_baseline"` path aborts with
#' `rotostats_error_not_implemented`.
#'
#' ## Choosing weights
#'
#' Three presets cover the most common calibration regimes:
#'
#' - **`flat()`** — treat all seasons as exchangeable (i.i.d.). Lowest MSE when
#'   the scoring environment is genuinely stable across years.
#' - **`exp_decay(0.9)`** — mild decay; the default. A reasonable compromise
#'   when a structural break in the game environment is suspected but not
#'   confirmed. Intermediate MSE under both stable and break DGPs.
#' - **`exp_decay(0.7)`** — strong decay. Use when a within-year dispersion
#'   break is known or expected (e.g., rule changes that materially alter
#'   category spread). In a simulation where the spread shifted by a factor of
#'   2.5, `exp_decay(0.7)` reduced MSE by 71% versus flat weighting.
#'
#' For categories where a break year is known, the per-category override
#' combines a year cutoff with strong decay; for example, in a simulation
#' `category_spec = cal_spec(SB = cal(years = after(2005), weights = exp_decay(0.7)))`
#' reduced SB MSE by 93.5% relative to the flat baseline while HR MSE changed
#' by less than 1%, confirming that overrides are isolated to the target
#' category.
#'
#' @section Caveats:
#'
#' **Jensen's-inequality undercoverage of bootstrap CIs at small `n_years`.**
#' The OLS denominator is `d = 1 / |beta|`. Because the inverse is a convex
#' function, Jensen's inequality implies `E[1/|beta|] > 1/E[|beta|]`, producing
#' a small upward bias in the denominator estimate. At `n_years = 6` this bias
#' is approximately 1% of the true denominator (statistically confirmed by the
#' sgp-denominators Monte Carlo study).
#'
#' The **percentile bootstrap CI** is centered on the biased estimate rather
#' than on the true denominator, so the lower CI bound systematically lies above
#' the truth too often, yielding empirical coverage of approximately **84-85%**
#' at nominal 95% when `n_years <= 6`. At `n_years >= 10` coverage is
#' materially better. This is not an implementation defect — it is a known
#' property of the percentile bootstrap under upward-biased estimators.
#'
#' **Practical guidance:**
#' - For `n_years <= 6`, treat percentile bootstrap CIs as approximate
#'   (~10 percentage-point undercoverage). The point estimates remain unbiased
#'   in relative terms (bias < 2% of denominator value).
#' - If tighter coverage is required, BCa (bias-corrected and accelerated)
#'   bootstrap corrects for this bias and is a planned enhancement.
#' - For `n_years >= 10`, percentile CIs are adequate for most applications.
#'
#' **Single-season intervals.** With one usable season, the interval comes from
#' resampling teams, so it leaves out year-to-year variation. With
#' `method = "gap"` it also cannot extend above the point estimate, because a
#' resample never has a wider range than the original teams.
#'
#' @seealso [cal()], [cal_spec()], [flat()], [exp_decay()], [linear_decay()],
#'   [after()], [before()], [between()], [last()], [expected_range_normal()],
#'   [convert_rate_stats()]
#' @export
#' @examples
#' # Minimal example with a duck-typed league history:
#' history <- list(
#'   team_season = data.frame(
#'     year    = c(2022L, 2022L, 2022L, 2023L, 2023L, 2023L),
#'     team_id = rep(c("A", "B", "C"), 2),
#'     HR      = c(150, 180, 210, 155, 185, 215),
#'     stringsAsFactors = FALSE
#'   )
#' )
#' denoms <- sgp_denominators(
#'   history,
#'   scoring_categories = "HR",
#'   exclude_years      = integer(0)
#' )
#' denoms["HR"]     # numeric scalar denominator
#' names(denoms)    # "HR"
#' as.numeric(denoms)   # named numeric vector
#'
#' # Per-category override: restrict SB to post-2022, keep global window for HR:
#' \dontrun{
#' denoms2 <- sgp_denominators(
#'   history,
#'   scoring_categories = c("HR", "SB"),
#'   category_spec = cal_spec(
#'     SB = cal(years = after(2022))
#'   )
#' )
#' }
#'
#' # Bootstrap CIs (year-level percentile, 500 replicates):
#' \dontrun{
#' denoms_ci <- sgp_denominators(
#'   history,
#'   scoring_categories = "HR",
#'   exclude_years      = integer(0),
#'   n_bootstrap        = 500L
#' )
#' denoms_ci$bootstrap_ci
#' }
sgp_denominators <- function(
  league_history,
  scoring_categories = NULL,
  n_teams = NULL,
  years = "all",
  weights = exp_decay(0.9),
  method = "ols",
  category_spec = NULL,
  outlier_filter = FALSE,
  exclude_years = 2020L,
  inverse_categories = NULL,
  config = NULL,
  rate_conversion = "blended_pool",
  roto_pts_col = "roto_pts",
  n_bootstrap = 0L,
  denom_floor = 1e-9,
  ci_level = 0.95
) {
  the_call <- match.call()

  # ----- 5.1 Input Acquisition and Validation --------------------------------

  # Step 1. Extract team_season.
  ts <- league_history[["team_season"]]
  if (is.null(ts) || !is.data.frame(ts)) {
    cli::cli_abort(
      "{.code league_history$team_season} must be a non-NULL data.frame.",
      class = "rotostats_error_missing_team_season"
    )
  }

  # Step 2. Normalize column names to uppercase; emit cli_inform() if any changed.
  orig_names <- names(ts)
  upper_names <- toupper(orig_names)
  changed <- orig_names[orig_names != upper_names]
  if (length(changed) > 0L) {
    pairs <- paste(changed, toupper(changed), sep = " -> ")
    cli::cli_inform(
      "Normalizing column names to uppercase: {paste(pairs, collapse = ', ')}."
    )
  }
  names(ts) <- upper_names

  # Coerce YEAR to integer so downstream vapply(..., integer(1L)) calls never
  # see a type mismatch when callers pass bare numeric literals (e.g. 2024).
  # Guard against missing YEAR — column-presence validation follows below.
  if ("YEAR" %in% names(ts)) {
    ts$YEAR <- as.integer(ts$YEAR)
  }

  # Normalize roto_pts_col to uppercase too.
  roto_pts_col_upper <- toupper(roto_pts_col)

  # Step 3. Validate required columns.
  missing_req <- setdiff(c("YEAR", "TEAM_ID"), names(ts))
  if (length(missing_req) > 0L) {
    cli::cli_abort(
      "Required column(s) missing from {.code league_history$team_season}: {.val {missing_req}}.",
      class = "rotostats_error_missing_required_column"
    )
  }

  # Step 4. Validate rate_conversion.
  valid_rate_conversions <- c("blended_pool", "fixed_baseline")
  if (!rate_conversion %in% valid_rate_conversions) {
    cli::cli_abort(
      "{.arg rate_conversion} must be one of {.val {valid_rate_conversions}}, not {.val {rate_conversion}}.",
      class = "rotostats_error_invalid_rate_conversion"
    )
  }

  # Step 5. Handle rate_conversion = "fixed_baseline".
  if (rate_conversion == "fixed_baseline") {
    if (!inherits(league_history, "sgp_history_transformed")) {
      convert_rate_stats(league_history) # always aborts via stub
    }
  }

  # Step 6. Validate method.
  valid_methods <- c("ols", "gap", "trimmed_gap", "sd")
  if (!method %in% valid_methods) {
    cli::cli_abort(
      "{.arg method} must be one of {.val {valid_methods}}, not {.val {method}}.",
      class = "rotostats_error_invalid_method"
    )
  }

  # Step 7. Validate category_spec.
  if (!is.null(category_spec) && !inherits(category_spec, "cal_spec")) {
    cli::cli_abort(
      "{.arg category_spec} must be a {.cls cal_spec} object built with {.fn cal_spec}, or {.code NULL}.",
      class = "rotostats_error_invalid_category_spec"
    )
  }

  # Step 8. Validate n_bootstrap.
  if (
    !is.numeric(n_bootstrap) &&
      !is.integer(n_bootstrap) ||
      length(n_bootstrap) != 1L ||
      is.na(n_bootstrap) ||
      n_bootstrap < 0 ||
      n_bootstrap != floor(n_bootstrap)
  ) {
    cli::cli_abort(
      "{.arg n_bootstrap} must be a non-negative integer scalar.",
      class = "rotostats_error_invalid_parameter"
    )
  }
  n_bootstrap <- as.integer(n_bootstrap)

  pts_pattern <- "_PTS$"

  # ----- 5.4 Category Inference ----------------------------------------------

  if (is.null(scoring_categories)) {
    # Prefer config-derived categories when available: union of
    # config$batting_categories and config$pitcher_categories. This avoids
    # the column-name inference fallback in the common case where the user
    # has already declared their scored categories via league_config().
    if (!is.null(config) && inherits(config, "league_config") &&
        (!is.null(config$batting_categories) ||
           !is.null(config$pitcher_categories))) {
      scoring_categories <- toupper(c(
        config$batting_categories,
        config$pitcher_categories
      ))
      missing_cats <- setdiff(scoring_categories, names(ts))
      if (length(missing_cats) > 0L) {
        cli::cli_abort(
          "Scoring category column(s) missing from {.code league_history$team_season}: {.val {missing_cats}}.",
          class = "rotostats_error_missing_category_column"
        )
      }
    } else {
      # Existing inference fallback: numeric columns that aren't metadata,
      # roto_pts_col, or _PTS.
      pts_cols <- grep(pts_pattern, names(ts), value = TRUE)
      exclude_from_inference <- c(METADATA_COLS, roto_pts_col_upper, pts_cols)
      candidate_cols <- names(ts)[
        vapply(ts, is.numeric, logical(1L)) &
          !names(ts) %in% exclude_from_inference
      ]
      cli::cli_inform(c(
        "Inferring scoring categories from {.code league_history$team_season} columns:",
        " " = paste(candidate_cols, collapse = " "),
        "i" = "Provide {.arg scoring_categories} explicitly to suppress this message."
      ))
      scoring_categories <- candidate_cols
    }
  } else {
    # Normalize to uppercase and validate.
    scoring_categories <- toupper(scoring_categories)
    missing_cats <- setdiff(scoring_categories, names(ts))
    if (length(missing_cats) > 0L) {
      cli::cli_abort(
        "Scoring category column(s) missing from {.code league_history$team_season}: {.val {missing_cats}}.",
        class = "rotostats_error_missing_category_column"
      )
    }
  }

  # Every category_spec override must match a scored category; otherwise it
  # would be silently ignored.
  unknown_spec <- setdiff(names(category_spec), scoring_categories)
  if (length(unknown_spec) > 0L) {
    cli::cli_abort(
      c(
        "{.arg category_spec} names {length(unknown_spec)} categor{?y that is/ies that are} not scored.",
        "x" = "Not scored: {.val {unknown_spec}}.",
        "i" = "Scored categories: {.val {scoring_categories}}."
      ),
      class = "rotostats_error_invalid_category_spec"
    )
  }

  # ----- Validate config arg -------------------------------------------------

  if (!is.null(config) && !inherits(config, "league_config")) {
    cli::cli_abort(
      "{.arg config} must be a {.cls league_config} object from {.fn league_config}, or {.code NULL}.",
      class = "rotostats_error_invalid_parameter"
    )
  }

  # ----- Three-layer inverse_categories resolution ---------------------------
  #
  # Layer 1: user passed an explicit (non-NULL) value
  #          -> use it as-is (full replacement; validate against scoring_categories)
  # Layer 2: user omitted arg (NULL) AND config carries a non-NULL list
  #          -> inherit from config$inverse_categories
  # Layer 3: all else (no explicit arg, no config, or config has NULL field)
  #          -> intersect(scoring_categories, inverse_categories())
  #             This preserves today's effective ERA/WHIP behavior when scored.

  if (!is.null(inverse_categories)) {
    # Layer 1: explicit user override.
    inv_source <- "user override"

    # Must be a character vector.
    if (!is.character(inverse_categories)) {
      cli::cli_abort(
        "{.arg inverse_categories} must be a character vector, not {.cls {class(inverse_categories)}}.",
        class = "rotostats_error_invalid_inverse_categories"
      )
    }

    # Normalize to uppercase and deduplicate.
    inverse_categories <- unique(toupper(inverse_categories))

    # Membership check: every element must be in the effective scored-category set.
    bad_cats <- setdiff(inverse_categories, scoring_categories)
    if (length(bad_cats) > 0L) {
      n_bad <- length(bad_cats)
      cli::cli_abort(
        c(
          "{n_bad} element{?s} of {.arg inverse_categories} not in the effective scored-category set.",
          "x" = "Invalid: {.val {bad_cats}}",
          "i" = "Valid scored categories: {.val {scoring_categories}}"
        ),
        class = "rotostats_error_invalid_inverse_categories"
      )
    }
  } else if (!is.null(config) && !is.null(config$inverse_categories)) {
    # Layer 2: inherit from config.
    inv_source <- "from config"
    inverse_categories <- config$inverse_categories
    # config$inverse_categories is already validated and uppercased at
    # league_config() construction time; no re-validation needed here.
  } else {
    # Layer 3: package default — intersect with what the league actually scores.
    inv_source <- "package default"
    inverse_categories <- intersect(scoring_categories, inverse_categories())
  }

  # One-shot cli_inform: report effective list and its source.
  .freq_id <- paste0(
    "rotostats_sgp_denom_inverse_",
    paste(sort(inverse_categories), collapse = ",")
  )
  if (length(inverse_categories) == 0L) {
    cli::cli_inform(
      "No categories will be direction-flipped (inverse_categories is empty). ({inv_source})",
      .frequency = "once",
      .frequency_id = .freq_id
    )
  } else {
    cli::cli_inform(
      "Effective inverse categories: {.val {inverse_categories}}. ({inv_source})",
      .frequency = "once",
      .frequency_id = .freq_id
    )
  }

  # Now emit the unrecognized-column warning with full knowledge of categories.
  pts_cols_all <- grep(pts_pattern, names(ts), value = TRUE)
  known_cols_full <- c(
    METADATA_COLS,
    roto_pts_col_upper,
    pts_cols_all,
    scoring_categories
  )
  unrecognized <- setdiff(names(ts), known_cols_full)
  if (length(unrecognized) > 0L) {
    cli::cli_warn(
      "Unrecognized column(s) in {.code league_history$team_season}: {.val {unrecognized}}.",
      class = "rotostats_warning_unrecognized_column"
    )
  }

  # A mistyped roto_pts_col leaves the real points column in play.
  if (!missing(roto_pts_col) && !roto_pts_col_upper %in% names(ts)) {
    cli::cli_inform(
      "{.arg roto_pts_col} ({.val {roto_pts_col_upper}}) not found in {.code league_history$team_season}."
    )
  }

  # ----- 5.5 n_teams Validation ----------------------------------------------

  all_ts_years <- sort(unique(ts$YEAR))
  year_nrow <- vapply(
    all_ts_years,
    function(y) nrow(ts[ts$YEAR == y, ]),
    integer(1L)
  )
  names(year_nrow) <- as.character(all_ts_years)

  if (is.null(n_teams)) {
    if (length(unique(year_nrow)) > 1L) {
      affected <- paste(
        names(year_nrow)[year_nrow != year_nrow[[1L]]],
        year_nrow[year_nrow != year_nrow[[1L]]],
        sep = "="
      )
      cli::cli_warn(
        "Uneven team counts across years: {paste(affected, collapse = ', ')}.",
        class = "rotostats_warning_uneven_team_counts"
      )
    }
    n_teams_per_year <- year_nrow
  } else {
    if (
      !is.numeric(n_teams) &&
        !is.integer(n_teams) ||
        length(n_teams) != 1L ||
        n_teams != floor(n_teams) ||
        n_teams < 1L
    ) {
      cli::cli_abort(
        "{.arg n_teams} must be a positive integer scalar or {.code NULL}.",
        class = "rotostats_error_invalid_parameter"
      )
    }
    n_teams <- as.integer(n_teams)
    mismatch_years <- all_ts_years[year_nrow != n_teams]
    if (length(mismatch_years) > 0L) {
      y <- mismatch_years[[1L]]
      cli::cli_abort(
        "Year {.val {y}} has {year_nrow[[as.character(y)]]} rows but {.arg n_teams} = {n_teams}.",
        class = "rotostats_error_n_teams_mismatch"
      )
    }
    n_teams_per_year <- stats::setNames(
      rep(n_teams, length(all_ts_years)),
      as.character(all_ts_years)
    )
  }

  # ----- 5.6 Build Effective Year Sets ---------------------------------------

  global_years <- apply_year_window(all_ts_years, years)
  global_years <- sort(setdiff(global_years, exclude_years))

  # Per-category year sets.
  cat_years <- stats::setNames(
    lapply(scoring_categories, function(cat) {
      if (!is.null(category_spec) && !is.null(category_spec[[cat]])) {
        cat_win <- category_spec[[cat]]$years
        if (!is.null(cat_win)) {
          ys <- apply_year_window(all_ts_years, cat_win)
          return(sort(setdiff(ys, exclude_years)))
        }
      }
      global_years
    }),
    scoring_categories
  )

  # Warn for thin windows.
  for (cat in scoring_categories) {
    if (length(cat_years[[cat]]) < 3L) {
      cli::cli_warn(
        "Category {.val {cat}} has only {length(cat_years[[cat]])} season(s) in its calibration window (< 3).",
        class = "rotostats_warning_thin_calibration_window"
      )
    }
  }

  # ----- 5.7 Build Effective Weight Functions --------------------------------

  # Resolve global weights.
  global_weight_fn <- resolve_weight(weights)

  # Per-category weight functions.
  cat_weight_fns <- stats::setNames(
    lapply(scoring_categories, function(cat) {
      if (!is.null(category_spec) && !is.null(category_spec[[cat]])) {
        cat_wt <- category_spec[[cat]]$weights
        if (!is.null(cat_wt)) {
          return(resolve_weight(cat_wt))
        }
      }
      global_weight_fn
    }),
    scoring_categories
  )

  # ----- 5.8 SB Structural Break Warning -------------------------------------

  # The 2023 rule changes shifted stolen bases far more than any other category.
  for (cat in intersect(scoring_categories, "SB")) {
    eff_years <- cat_years[[cat]]
    eff_wfn <- cat_weight_fns[[cat]]
    spans_break <- any(eff_years <= 2022) && any(eff_years >= 2023)
    if (spans_break && inherits(eff_wfn, "flat_weight")) {
      cli::cli_warn(
        paste0(
          "Category {.val {cat}} calibration window spans pre- and post-2023 seasons ",
          "with flat weighting. The 2023 rule changes (larger bases, limits on pickoff ",
          "attempts) increased stolen bases substantially. Consider ",
          "{.code category_spec = cal_spec({cat} = cal(years = after(2022)))}."
        ),
        class = "rotostats_warning_structural_break_flat_weights"
      )
    }
  }

  # ----- 5.9 NA Handling -----------------------------------------------------

  # For each category, identify and warn about NA/NaN rows; exclude them.
  # Build per-category mask of valid rows (non-NA for that category column).
  cat_valid_rows <- stats::setNames(
    lapply(scoring_categories, function(cat) {
      vals <- ts[[cat]]
      bad <- which(is.na(vals) | is.nan(vals))
      if (length(bad) > 0L) {
        pairs <- paste(ts$YEAR[bad], ts$TEAM_ID[bad], sep = ":")
        cli::cli_warn(
          "NA/NaN values in category {.val {cat}} for team-year pair(s): {paste(pairs, collapse = ', ')}. Those rows excluded.",
          class = "rotostats_warning_na_category_value"
        )
      }
      setdiff(seq_len(nrow(ts)), bad)
    }),
    scoring_categories
  )

  # ----- 5.10 Outlier Filter (applied per category per year) -----------------
  # Stored as per-category per-year exclusion sets for use in Step 5.11.

  # Build the per-category valid row sets (intersecting outlier exclusions).
  cat_valid_rows <- if (outlier_filter) {
    stats::setNames(
      lapply(scoring_categories, function(cat) {
        valid_base <- cat_valid_rows[[cat]]
        ts_valid <- ts[valid_base, , drop = FALSE]
        exclude_local <- integer(0L)
        for (y in unique(ts_valid$YEAR)) {
          idx_in_valid <- which(ts_valid$YEAR == y)
          vals <- ts_valid[[cat]][idx_in_valid]
          q1 <- stats::quantile(vals, 0.25, names = FALSE)
          q3 <- stats::quantile(vals, 0.75, names = FALSE)
          iqr <- q3 - q1
          lo <- q1 - 1.5 * iqr
          hi <- q3 + 1.5 * iqr
          out <- idx_in_valid[vals < lo | vals > hi]
          exclude_local <- c(exclude_local, valid_base[out])
        }
        setdiff(valid_base, exclude_local)
      }),
      scoring_categories
    )
  } else {
    cat_valid_rows
  }

  # OLS fits against <CAT>_PTS when present, so a team without points is not a
  # valid team for that fit.
  if (method == "ols") {
    for (cat in scoring_categories) {
      pts <- ts[[paste0(cat, "_PTS")]]
      if (!is.null(pts)) {
        cat_valid_rows[[cat]] <- setdiff(cat_valid_rows[[cat]], which(is.na(pts)))
      }
    }
  }

  # ----- 5.11 Denominator Computation ----------------------------------------

  # We compute per-category denominators and collect year_diagnostics rows.
  all_diag_rows <- list()

  denominators <- vapply(
    scoring_categories,
    function(cat) {
      eff_years <- cat_years[[cat]]
      weight_fn <- cat_weight_fns[[cat]]
      valid_rows <- cat_valid_rows[[cat]]
      ts_cat <- ts[valid_rows, , drop = FALSE]

      # Per-year estimates.
      per_year <- lapply(eff_years, function(y) {
        ts_y <- ts_cat[ts_cat$YEAR == y, , drop = FALSE]
        n_y <- nrow(ts_y)
        n_y_i <- as.integer(n_y)

        # Zero-rows guard: no valid data for this category in this year.
        if (n_y == 0L) {
          cli::cli_warn(
            "Category {.val {cat}} has no valid rows for year {.val {y}}. Slope set to NA.",
            class = "rotostats_warning_empty_category_year"
          )
          return(list(
            year = y,
            category = cat,
            n_teams = 0L,
            slope = NA_real_,
            r_squared = NA_real_,
            raw_weight = 0,
            gap = NA_real_,
            standings_pos_source = NA_character_
          ))
        }

        # Determine standings position source.
        pts_col <- paste0(cat, "_PTS")
        if (pts_col %in% names(ts_y)) {
          standings_pos <- ts_y[[pts_col]]
          sp_source <- "category_pts"
        } else {
          # Direction-aware rank: rank 1 = worst, rank n_y = best.
          # For normal categories, raw rank() already satisfies this (lowest value = rank 1).
          # For inverse categories (ERA, WHIP), lower values are better (best team has lowest
          # ERA), so we flip: standings_pos = n_y + 1 - rank(). This makes the best team
          # (lowest ERA) receive rank n_y and produces a negative OLS slope (rank decreases
          # as total increases), consistent with rank-1=worst / rank-n=best convention.
          raw_rank <- rank(ts_y[[cat]], ties.method = "average")
          standings_pos <- if (cat %in% inverse_categories) {
            n_y + 1L - raw_rank
          } else {
            raw_rank
          }
          sp_source <- "rank"
        }
        totals <- ts_y[[cat]]

        # Diagnostics row for a year that cannot be used.
        dropped_year <- list(
          year = y,
          category = cat,
          n_teams = n_y_i,
          slope = NA_real_,
          r_squared = NA_real_,
          raw_weight = 0,
          gap = NA_real_,
          standings_pos_source = sp_source
        )

        # Too-few-teams guard: no method can estimate a spread from one team.
        if (n_y < 2L) {
          cli::cli_warn(
            "Category {.val {cat}} has fewer than 2 valid teams for year {.val {y}}. Year dropped.",
            class = "rotostats_warning_too_few_teams"
          )
          return(dropped_year)
        }

        # Zero-variance guard: teams that all tie carry no information about
        # the spread (OLS slope undefined; gap and SD estimates zero).
        if (isTRUE(stats::var(totals) < denom_floor)) {
          cli::cli_warn(
            "Zero variance in category {.val {cat}} for year {.val {y}}. Year dropped.",
            class = "rotostats_warning_zero_variance_category"
          )
          return(dropped_year)
        }

        # Compute the per-year estimate for the selected method.
        raw_w <- compute_weight(weight_fn, y, eff_years)

        if (method == "ols") {
          fit <- stats::lm(standings_pos ~ totals)
          beta_y <- stats::coef(fit)[["totals"]]
          r2_y <- summary(fit)$r.squared
          if (!is.na(r2_y) && r2_y < 0.80) {
            cli::cli_warn(
              "OLS R\u00b2 = {round(r2_y, 3)} (< 0.80) for category {.val {cat}}, year {.val {y}}.",
              class = "rotostats_warning_low_r_squared"
            )
          }
          list(
            year = y,
            category = cat,
            n_teams = n_y_i,
            slope = beta_y,
            r_squared = r2_y,
            raw_weight = raw_w,
            gap = NA_real_,
            standings_pos_source = sp_source
          )
        } else if (method == "gap") {
          tot_sorted <- sort(totals)
          gaps <- diff(tot_sorted)
          gap_y <- mean(gaps)
          list(
            year = y,
            category = cat,
            n_teams = n_y_i,
            slope = NA_real_,
            r_squared = NA_real_,
            raw_weight = raw_w,
            gap = gap_y,
            standings_pos_source = sp_source
          )
        } else if (method == "trimmed_gap") {
          tot_sorted <- sort(totals)
          gaps <- diff(tot_sorted)
          k <- floor(0.1 * length(gaps))
          gaps_tr <- if (k > 0L) gaps[(k + 1L):(length(gaps) - k)] else gaps
          gap_y <- mean(gaps_tr)
          list(
            year = y,
            category = cat,
            n_teams = n_y_i,
            slope = NA_real_,
            r_squared = NA_real_,
            raw_weight = raw_w,
            gap = gap_y,
            standings_pos_source = sp_source
          )
        } else {
          # method == "sd"
          sd_y <- stats::sd(totals)
          e_rn <- expected_range_normal(n_y)
          gap_y <- sd_y * (n_y - 1) / e_rn
          list(
            year = y,
            category = cat,
            n_teams = n_y_i,
            slope = NA_real_,
            r_squared = NA_real_,
            raw_weight = raw_w,
            gap = gap_y,
            standings_pos_source = sp_source
          )
        }
      })

      # --- Compute weighted estimate across years ---

      if (method == "ols") {
        valid_mask <- !vapply(per_year, function(r) is.na(r$slope), logical(1L))
        valid_ys <- per_year[valid_mask]
        if (length(valid_ys) == 0L) {
          cli::cli_warn(
            "No valid years remain for category {.val {cat}}. Denominator set to NA.",
            class = "rotostats_warning_no_valid_years"
          )
          # Normalize weights to NA for diagnostics.
          diag_rows <- lapply(per_year, function(r) {
            r$raw_weight <- NA_real_
            r
          })
          all_diag_rows[[cat]] <<- diag_rows
          return(NA_real_)
        }
        raw_weights_valid <- vapply(valid_ys, `[[`, numeric(1L), "raw_weight")
        norm_weights <- normalize_weights(raw_weights_valid, cat)
        slopes_valid <- vapply(valid_ys, `[[`, numeric(1L), "slope")
        beta_c <- sum(norm_weights * slopes_valid)

        # Two-sided sign check (spec §5.11 Step 6).
        # After the direction-aware rank-flip in Step 2:
        #   Normal categories: higher totals -> higher rank -> positive slope expected.
        #   Inverse categories: higher totals -> lower standings pos -> negative slope expected.
        if (cat %in% inverse_categories && beta_c > 0) {
          cli::cli_warn(
            paste0(
              "Unexpected positive OLS slope for inverse category {.val {cat}} ",
              "(\u03b2\u0302 = {round(beta_c, 4)}). ",
              "Expected negative slope after rank-flip (n+1 - rank). Check data quality."
            ),
            class = "rotostats_warning_unexpected_slope_sign"
          )
        } else if (!(cat %in% inverse_categories) && beta_c < 0) {
          cli::cli_warn(
            paste0(
              "Unexpected negative OLS slope for normal category {.val {cat}} ",
              "(\u03b2\u0302 = {round(beta_c, 4)}). ",
              "Check that data is not an inverse category mislabeled as normal."
            ),
            class = "rotostats_warning_unexpected_slope_sign"
          )
        }

        # Near-zero guard. The Inf is rejected by the check after this loop.
        d_c <- if (abs(beta_c) < denom_floor) Inf else 1 / abs(beta_c)

        # CV check: compute per-year denominator estimates and their CV.
        per_year_denoms <- 1 / abs(slopes_valid)
        if (length(per_year_denoms) > 1L) {
          cv_val <- stats::sd(per_year_denoms) / mean(per_year_denoms)
          if (!is.na(cv_val) && cv_val > 0.20) {
            cli::cli_warn(
              "High year-over-year denominator CV ({round(cv_val, 3)}) for category {.val {cat}}.",
              class = "rotostats_warning_high_denominator_cv"
            )
          }
        }

        # Build normalized diagnostics for all years (invalid years get weight=0).
        diag_rows <- lapply(per_year, function(r) {
          if (is.na(r$slope)) {
            r$norm_weight <- 0
          } else {
            idx <- which(vapply(
              valid_ys,
              function(v) v$year == r$year,
              logical(1L)
            ))
            r$norm_weight <- if (length(idx) > 0L) norm_weights[[idx]] else 0
          }
          r
        })
        all_diag_rows[[cat]] <<- diag_rows
        return(d_c)
      } else {
        # gap / trimmed_gap / sd: weighted mean of gap_y.
        valid_mask <- !vapply(per_year, function(r) is.na(r$gap), logical(1L))
        valid_ys <- per_year[valid_mask]
        if (length(valid_ys) == 0L) {
          cli::cli_warn(
            "No valid years remain for category {.val {cat}}. Denominator set to NA.",
            class = "rotostats_warning_no_valid_years"
          )
          all_diag_rows[[cat]] <<- per_year
          return(NA_real_)
        }
        raw_weights_valid <- vapply(valid_ys, `[[`, numeric(1L), "raw_weight")
        norm_weights <- normalize_weights(raw_weights_valid, cat)
        gaps_valid <- vapply(valid_ys, `[[`, numeric(1L), "gap")
        d_c <- sum(norm_weights * gaps_valid)

        # CV check.
        if (length(gaps_valid) > 1L) {
          cv_val <- stats::sd(gaps_valid) / mean(gaps_valid)
          if (!is.na(cv_val) && cv_val > 0.20) {
            cli::cli_warn(
              "High year-over-year denominator CV ({round(cv_val, 3)}) for category {.val {cat}}.",
              class = "rotostats_warning_high_denominator_cv"
            )
          }
        }

        # Build diagnostics.
        diag_rows <- lapply(per_year, function(r) {
          if (is.na(r$gap)) {
            r$norm_weight <- 0
          } else {
            idx <- which(vapply(
              valid_ys,
              function(v) v$year == r$year,
              logical(1L)
            ))
            r$norm_weight <- if (length(idx) > 0L) norm_weights[[idx]] else 0
          }
          r
        })
        all_diag_rows[[cat]] <<- diag_rows
        return(d_c)
      }
    },
    numeric(1L)
  )

  names(denominators) <- scoring_categories

  # A zero, negative or infinite denominator makes SGP infinite, reversed or
  # zero for every player. NA (no usable years) has already been warned about.
  bad_denom <- is.nan(denominators) |
    (!is.na(denominators) & (denominators <= 0 | is.infinite(denominators)))
  if (any(bad_denom)) {
    bad <- paste0(
      scoring_categories[bad_denom],
      " = ",
      denominators[bad_denom]
    )
    cli::cli_abort(
      c(
        "SGP denominators must be positive and finite.",
        "x" = "Method {.val {method}} gave: {bad}.",
        "i" = "Check these categories in {.code league_history$team_season}: most teams may be tied, or standings points may be unrelated to the totals.",
        "i" = if (method == "ols") {
          "An OLS slope smaller than {.arg denom_floor} ({denom_floor}) counts as zero."
        }
      ),
      class = "rotostats_error_invalid_denominator"
    )
  }

  # ----- Build year_diagnostics data.frame -----------------------------------

  diag_list <- unlist(all_diag_rows, recursive = FALSE)

  year_diagnostics <- data.frame(
    year = vapply(diag_list, `[[`, integer(1L), "year"),
    category = vapply(diag_list, `[[`, character(1L), "category"),
    n_teams = vapply(diag_list, `[[`, integer(1L), "n_teams"),
    slope = vapply(diag_list, `[[`, numeric(1L), "slope"),
    r_squared = vapply(diag_list, `[[`, numeric(1L), "r_squared"),
    weight = vapply(
      diag_list,
      function(r) {
        if (is.null(r$norm_weight)) NA_real_ else r$norm_weight
      },
      numeric(1L)
    ),
    standings_pos_source = factor(
      vapply(diag_list, `[[`, character(1L), "standings_pos_source"),
      levels = c("category_pts", "rank")
    ),
    stringsAsFactors = FALSE
  )

  # ----- 5.12 Bootstrap CI ---------------------------------------------------

  bootstrap_ci <- if (n_bootstrap > 0L) {
    boot_denoms <- matrix(
      NA_real_,
      nrow = n_bootstrap,
      ncol = length(scoring_categories)
    )
    colnames(boot_denoms) <- scoring_categories

    # A category with one usable year has no year-to-year variation to
    # resample, so its teams are resampled within that year instead.
    single_year <- lapply(all_diag_rows[scoring_categories], function(rows) {
      usable <- vapply(
        rows,
        function(r) !is.na(r$slope) || !is.na(r$gap),
        logical(1L)
      )
      if (sum(usable) == 1L) rows[[which(usable)]]$year else NULL
    })
    single_cats <- scoring_categories[
      !vapply(single_year, is.null, logical(1L))
    ]
    if (length(single_cats) > 0L) {
      cli::cli_warn(
        c(
          "Only one usable season for {.val {single_cats}}; bootstrapping teams within that season instead of years.",
          "i" = "These intervals do not include year-to-year variation."
        ),
        class = "rotostats_warning_single_season_bootstrap"
      )
    }

    for (b in seq_len(n_bootstrap)) {
      for (cat in scoring_categories) {
        eff_years <- cat_years[[cat]]
        weight_fn <- cat_weight_fns[[cat]]
        valid_rows <- cat_valid_rows[[cat]]
        ts_cat <- ts[valid_rows, , drop = FALSE]
        n_eff <- length(eff_years)

        if (n_eff == 0L) {
          next
        }

        # Index with sample.int(): sample(x) draws from 1:x when x has length 1.
        one_year <- single_year[[cat]]
        if (is.null(one_year)) {
          sample_years <- eff_years[sample.int(n_eff, n_eff, replace = TRUE)]
        } else {
          sample_years <- one_year
          ts_cat <- ts_cat[ts_cat$YEAR == one_year, , drop = FALSE]
          n_rows <- nrow(ts_cat)
          ts_cat <- ts_cat[
            sample.int(n_rows, n_rows, replace = TRUE),
            ,
            drop = FALSE
          ]
        }

        # Compute per-sampled-year estimates.
        slopes_b <- vapply(
          sample_years,
          function(y) {
            ts_y <- ts_cat[ts_cat$YEAR == y, , drop = FALSE]
            totals <- ts_y[[cat]]
            if (length(totals) < 2L || stats::var(totals) < denom_floor) {
              return(NA_real_)
            }
            if (method == "ols") {
              pts_col <- paste0(cat, "_PTS")
              if (pts_col %in% names(ts_y)) {
                sp <- ts_y[[pts_col]]
              } else {
                # Direction-aware rank (mirrors main computation path).
                n_y_b <- length(totals)
                raw_rank_b <- rank(totals, ties.method = "average")
                sp <- if (cat %in% inverse_categories) {
                  n_y_b + 1L - raw_rank_b
                } else {
                  raw_rank_b
                }
              }
              fit <- stats::lm(sp ~ totals)
              stats::coef(fit)[["totals"]]
            } else if (method == "gap") {
              mean(diff(sort(totals)))
            } else if (method == "trimmed_gap") {
              gaps <- diff(sort(totals))
              k <- floor(0.1 * length(gaps))
              if (k > 0L) {
                mean(gaps[(k + 1L):(length(gaps) - k)])
              } else {
                mean(gaps)
              }
            } else {
              # sd
              n_y <- length(totals)
              sd_y <- stats::sd(totals)
              e_rn <- expected_range_normal(n_y)
              sd_y * (n_y - 1) / e_rn
            }
          },
          numeric(1L)
        )

        raw_w_b <- vapply(
          sample_years,
          function(y) compute_weight(weight_fn, y, eff_years),
          numeric(1L)
        )

        valid_b <- !is.na(slopes_b)
        if (!any(valid_b)) {
          next
        }

        raw_w_v <- raw_w_b[valid_b]
        slopes_v <- slopes_b[valid_b]
        w_sum_b <- sum(raw_w_v)
        if (w_sum_b <= 0) {
          next
        }

        if (method == "ols") {
          beta_b <- sum(raw_w_v * slopes_v) / w_sum_b
          d_b <- if (abs(beta_b) < denom_floor) Inf else 1 / abs(beta_b)
        } else {
          d_b <- sum(raw_w_v * slopes_v) / w_sum_b
        }

        boot_denoms[b, cat] <- d_b
      }
    }

    alpha <- 1 - ci_level
    ci_lower <- vapply(
      scoring_categories,
      function(cat) {
        stats::quantile(
          boot_denoms[, cat],
          alpha / 2,
          names = FALSE,
          na.rm = TRUE
        )
      },
      numeric(1L)
    )
    ci_upper <- vapply(
      scoring_categories,
      function(cat) {
        stats::quantile(
          boot_denoms[, cat],
          1 - alpha / 2,
          names = FALSE,
          na.rm = TRUE
        )
      },
      numeric(1L)
    )

    data.frame(
      category = scoring_categories,
      ci_lower = ci_lower,
      ci_upper = ci_upper,
      ci_level = ci_level,
      n_bootstrap = n_bootstrap,
      stringsAsFactors = FALSE
    )
  } else {
    NULL
  }

  # ----- 5.13 Construct Return Object ----------------------------------------

  years_used <- sort(unique(unlist(cat_years)))

  meta <- list(
    rate_conversion = rate_conversion,
    method = method,
    years_used = years_used,
    exclude_years = exclude_years,
    package_version = utils::packageVersion("rotostats")
  )

  new_sgp_denominators(
    denominators = denominators,
    year_diagnostics = year_diagnostics,
    bootstrap_ci = bootstrap_ci,
    call = the_call,
    meta = meta,
    rate_conversion = rate_conversion
  )
}

# ---------------------------------------------------------------------------
# resolve_weight() — internal helper for the weights argument
# ---------------------------------------------------------------------------

#' @noRd
resolve_weight <- function(w) {
  if (identical(w, "flat")) {
    return(flat())
  }
  if (identical(w, "linear")) {
    return(linear_decay())
  }
  if (is.function(w) || inherits(w, "linear_decay_weight")) {
    return(w)
  }
  cli::cli_abort(
    paste0(
      "{.arg weights} must be a weight constructor result ({.fn flat}, {.fn linear_decay}, {.fn exp_decay}), ",
      "or the character shorthand {.val \"flat\"} or {.val \"linear\"}."
    ),
    class = "rotostats_error_invalid_weights"
  )
}
