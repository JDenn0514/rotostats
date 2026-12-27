# zaa.R — Z-Scores Above Average
#
# Exports:
#   zaa()    — per-player, per-category z-scores within the rostered pool
#
# Internal helpers (not exported):
#   .pop_sd()          — population SD (denominator n)
#   .pool_members()    — rows that define each pool (also used by pvm())
#   .warn_missing_stats() — one warning for all scored stats with gaps
#   .count_scored()    — categories a group of players contributes to
#   .manual_multiplier() — per-row multiplier from `category_weight`
#   .auto_multiplier() — per-row multiplier from `weight_method`

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

# Population SD of the non-missing values; NA when there are none.
#' @noRd
.pop_sd <- function(x) {
  x <- x[!is.na(x)]
  if (length(x) == 0L) {
    return(NA_real_)
  }
  # Exactly 0, so rounding error is never used as a divisor
  if (min(x) == max(x)) {
    return(0)
  }
  sqrt(mean((x - mean(x))^2))
}

# Which rows define their pool: the rostered ones.
#
# A pool with fewer than `min_rostered` of them is defined by all its rows, as
# is every pool when nobody has a flag. Either case warns.
#
# Args:
#   rostered      logical, one per row; NA when unknown (see .rostered_flag())
#   pools         pool label, one per row; NA for rows whose side scores nothing
#   min_rostered  fewest rostered rows that can define a pool
#' @noRd
.pool_members <- function(rostered, pools, min_rostered, call) {
  if (all(is.na(rostered))) {
    cli::cli_warn(
      c(
        "{.arg replacement} does not say who is rostered, so every player counts toward the pools.",
        "i" = "Rebuild it with {.fn replacement_level} to use rostered players only."
      ),
      class = "rotostats_warning_unrostered_in_pool",
      call = call
    )
    return(rep(TRUE, length(pools)))
  }
  members <- rostered %in% TRUE
  n_rostered <- tapply(members, pools, sum)
  n_all <- tapply(members, pools, length)
  short <- names(n_all)[n_rostered < min_rostered & n_all > n_rostered]
  if (length(short) > 0L) {
    lines <- sprintf(
      "{.val %s}: %d of %d players rostered", short, n_rostered[short], n_all[short]
    )
    cli::cli_warn(
      c(
        "Too few rostered players to define a pool, so all of its players count toward it.",
        stats::setNames(lines, rep("*", length(lines)))
      ),
      class = "rotostats_warning_unrostered_in_pool",
      call = call
    )
  }
  members | pools %in% short
}

# Warn once about players without a value for a stat their side scores.
#
# `n_missing` is a list keyed by side; each element is a named integer vector,
# category -> number of players missing it.
#' @noRd
.warn_missing_stats <- function(n_missing, call) {
  lines <- unlist(lapply(names(n_missing), function(side) {
    n <- n_missing[[side]]
    n <- n[n > 0L]
    sprintf(
      "{.val %s}: %d %s%s", names(n), n, side, ifelse(n == 1L, "", "s")
    )
  }))
  if (length(lines) == 0L) {
    return(invisible())
  }
  cli::cli_warn(
    c(
      "Some players are missing a scored stat.",
      stats::setNames(lines, rep("*", length(lines))),
      "i" = "Their z-score in that category is NA, and pool means and SDs skip them.",
      "i" = "Use 0 instead of NA if the player is projected for none."
    ),
    class = "rotostats_warning_missing_stat",
    call = call
  )
}

# Number of `categories` in which at least one row of `stats` has a non-zero
# value. Pass only the categories the rows' own side scores.
#' @noRd
.count_scored <- function(stats, categories) {
  sum(vapply(
    categories,
    function(cat) {
      x <- .column_ci(stats, cat)
      any(is.finite(x) & x != 0)
    },
    logical(1L)
  ))
}

# Multiplier of each row under a manual `category_weight`; 1 where no name
# applies. A position name works whichever pool the z-scores came from. The
# label of a shared pool ("ALL_PITCHERS") covers its remaining rows.
#' @noRd
.manual_multiplier <- function(category_weight, positions, pool_labels, call) {
  known <- unique(c(positions, pool_labels))
  known <- known[!is.na(known)]
  unmatched <- setdiff(names(category_weight), known)
  if (length(unmatched) > 0L) {
    cli::cli_warn(
      c(
        "{.arg category_weight} name{?s} {.val {unmatched}} match{?es/} no player, so {?its/their} weight{?s} {?is/are} not used.",
        "i" = "Labels in this player pool: {.val {known}}."
      ),
      class = "rotostats_warning_unmatched_category_weight",
      call = call
    )
  }
  i <- match(positions, names(category_weight))
  by_pool <- is.na(i)
  i[by_pool] <- match(pool_labels[by_pool], names(category_weight))
  ifelse(is.na(i), 1, unname(category_weight)[i])
}

# Multiplier of each row under `weight_method` "linear" or "sqrt": categories
# its pool contributes to, over categories batters contribute to. Each side is
# counted on its own categories only, over the `in_pool` rows.
#' @noRd
.auto_multiplier <- function(
  weight_method,
  stats,
  pool_labels,
  is_pitcher,
  in_pool,
  batting_categories,
  pitcher_categories
) {
  out <- rep(1, nrow(stats))
  n_batter <- if (all(is_pitcher)) {
    length(batting_categories)
  } else {
    .count_scored(stats[!is_pitcher & in_pool, , drop = FALSE], batting_categories)
  }
  if (n_batter == 0L) {
    return(out)
  }
  for (rows in split(seq_along(pool_labels), pool_labels)) {
    side <- if (is_pitcher[rows[1L]]) pitcher_categories else batting_categories
    members <- rows[in_pool[rows]]
    out[rows] <- .count_scored(stats[members, , drop = FALSE], side) / n_batter
  }
  if (weight_method == "sqrt") sqrt(out) else out
}

# ---------------------------------------------------------------------------
# Exported function: zaa()
# ---------------------------------------------------------------------------

#' Z-Scores Above Average
#'
#' @description
#' Computes per-player, per-category z-scores above the within-position average
#' for rotisserie baseball projection data. The anchor is the mean of the
#' rostered players at the position: a player at that mean gets `total_zaa = 0`.
#'
#' Rate stats (ERA, WHIP, AVG, and the rest of [rate_stat_denominators()]) receive a
#' two-step volume-weighted treatment: a raw z-score is computed from the
#' unweighted mean and SD, then multiplied by the player's volume statistic
#' (such as IP for ERA, AB for AVG or PA for OBP) and re-standardized using the
#' population SD of those volume-weighted values within the pool. A rate stat
#' outside that lookup is treated this way only when `rate_denominators` names its
#' volume column, here or in the [replacement_level()] call that built
#' `replacement`; otherwise it counts as a counting stat.
#'
#' Counting stats (HR, R, RBI, SB, K, W, SV, HLD, QS, SVHD, etc.) use the
#' unweighted population mean and SD directly.
#'
#' Lower-is-better categories are negated so that positive z = positive
#' standings contribution (see Sign convention).
#'
#' @section Missing stats:
#' A player whose value for a scored category is missing (`NA`, `NaN` or
#' infinite) gets `NA` in that category and is left out of the pool's mean and
#' SD. One `rotostats_warning_missing_stat` warning lists each affected category
#' and how many players are missing it. Players without playing time are
#' reported by `rotostats_warning_zero_playing_time` instead. Use 0, not `NA`,
#' for a counting stat the player is projected not to earn, such as a starter's
#' saves.
#'
#' When every rostered player in a pool has the same value, or only one has a
#' value, there is no spread to measure against and everyone with a value gets 0,
#' unrostered players included. When no rostered player in a pool has a value,
#' the category is `NA` for the whole pool.
#'
#' @param stats A data frame of full-season projected or actual statistics.
#'   Must include all `config$categories` columns and, for each scored rate stat,
#'   its volume column ([rate_stat_denominators()]) as a full-season total.
#'   Optional `player_type`
#'   (`"batter"` / `"pitcher"`) sets the side of each row; without it, rows
#'   whose `pos_eligibility` includes SP, RP or P are pitchers. Each row is
#'   scored on one side, at its first eligible position there: a single
#'   `"two_way"` row with pitching eligibility is scored as a pitcher, so give
#'   two-way players one row per side. Superseded by
#'   `attr(replacement, "projections")` when `replacement` is supplied.
#' @param config A `league_config` object from [league_config()]. Superseded by
#'   `attr(replacement, "config")` when `replacement` is supplied.
#' @param replacement Optional. A `replacement_level()` output object. When
#'   supplied, pool means and SDs come from the players it marks as rostered,
#'   and it provides `stats` and `config` via attributes. When `NULL`, all rows
#'   in `stats` are used and a notice is emitted. See Pool definition.
#' @param pitcher_pool Character. One of `"combined"` (default), `"split"`, or
#'   `"none"`. Controls whether SP and RP share a z-score pool.
#'   `"combined"`: all pitchers in one pool (LPP/FanGraphs approach).
#'   `"split"`: SP and RP form separate pools (FVARz/BIGz approach).
#'   `"none"`: all pitchers in one pool, no SP/RP distinction.
#' @param batter_pool Character. One of `"positional"` (default) or
#'   `"combined"`. Controls whether batter z-scores are computed within each
#'   position (`"positional"`) or across all batters together (`"combined"`).
#' @param category_weight Named numeric vector of manual multipliers for
#'   `total_zaa`, named by position (e.g., `c(SP = 0.8, RP = 0.8)`). Positions
#'   are those in the output's `position` column and work under every
#'   `pitcher_pool` and `batter_pool`. A label from `attr(result,
#'   "pool_labels")`, such as `"ALL_PITCHERS"`, covers the players in that pool
#'   whose position is not named. Everyone else keeps a multiplier of 1, and a
#'   name that matches no player gives a
#'   `rotostats_warning_unmatched_category_weight` warning. Overrides
#'   `weight_method` when supplied.
#' @param weight_method Character. One of `"none"` (default), `"linear"`, or
#'   `"sqrt"`. Auto-computes category-count normalization for `total_zaa`:
#'   `"linear"` multiplies it by the number of categories the player's pool
#'   contributes to, divided by the number batters contribute to; `"sqrt"` uses
#'   the square root of that ratio. Each side is counted on its own scored
#'   categories, leaving out any that are 0 or missing for all its rostered
#'   players.
#'   Ignored when `category_weight` is supplied.
#' @param rate_denominators Named character vector or `NULL` (the default).
#'   Volume column of custom or built-in rate stats, e.g. `c(MyStat = "PA")`, as
#'   in [replacement_level()]. The column must be in `stats`. Letter case does not
#'   matter, and names that are not scored are ignored. A lower-is-better custom
#'   rate must also be in the config's `inverse_categories`. Superseded by the
#'   ones given to [replacement_level()] when `replacement` is supplied.
#' @param ... Reserved for future use.
#'
#' @return A tibble in the shared layout described in [valuation_output]:
#'   `zaa_<CAT>` per scored category, then `total_zaa`. Each side is normalized
#'   only against its own pool, so categories of the other side are `NA`, and
#'   `total_zaa` skips `NA`s. Further attributes:
#'   \describe{
#'     \item{`attr(result, "pool_labels")`}{Per-row pool used for the z-scores.}
#'     \item{`attr(result, "distribution")`}{List keyed by side
#'       (`batter`, `pitcher`); each side maps either category -> entry
#'       (flat schema, used for combined pools) or pool-label ->
#'       category -> entry (nested schema, used for positional/split
#'       pools). Each entry is `list(mean, sd)` for counting stats; rate
#'       stats add `sd_vol` (the population SD of volume-weighted
#'       z-scores; Step 2b denominator) used by `zar()` to score
#'       replacement lines without re-running `zaa()`. Inner schema:
#'       nested (pool-keyed -> category-keyed) when
#'       `batter_pool = "positional"`; flat (category-keyed) when
#'       `batter_pool = "combined"`. Pitchers: nested when
#'       `pitcher_pool = "split"`, flat otherwise.}
#'     \item{`attr(result, "multiplier")`}{Per-row multiplier applied to
#'       `total_zaa`. Set only when `category_weight` or `weight_method` is
#'       used. The `zaa_<CAT>` columns are never scaled.}
#'   }
#'
#' @section Sign convention:
#' Lower-is-better categories, rate or counting, are negated: a positive z-score
#' always means a positive contribution to standings. They are the config's
#' `inverse_categories` when declared in [league_config()] (which replaces the
#' default list), else [inverse_categories()]. Column names do not encode
#' direction; consumers must respect this convention.
#'
#' @section Pool definition:
#' When `replacement` is supplied, means, SDs and category counts come from the
#' rostered players only: those inside the league's roster spots, as marked by
#' [replacement_level()]. Every player with an assigned position gets a row,
#' and unrostered players are scored against that same rostered pool.
#'
#' All players of a pool count toward it in three cases:
#' * `replacement = NULL`: nobody is marked as rostered, so all rows in `stats`
#'   are used and within-position SD may be inflated by marginal players.
#' * `replacement` does not say who is rostered, because it was built by hand or
#'   by an older version of the package.
#' * Fewer than two players of the pool are rostered, which is too few for an
#'   SD. Other pools are not affected.
#'
#' The last two give a `rotostats_warning_unrostered_in_pool` warning.
#'
#' @examples
#' # Minimal example with explicit stats and config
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
#'   pitcher_slots = 9,
#'   budget = 260L,
#'   budget_split = 0.67,
#'   batting_categories = c("HR", "R"),
#'   pitcher_categories = character(0L)
#' )
#' # proj <- <data frame of projections>
#' # result <- zaa(stats = proj, config = cfg)
#'
#' @seealso [par()], [zar()], [sgp()], [replacement_level()], [league_config()],
#'   [inverse_categories()]
#'
#' @importFrom stats setNames
#' @export
zaa <- function(
  stats = NULL,
  config = NULL,
  replacement = NULL,
  pitcher_pool = "combined",
  batter_pool = "positional",
  category_weight = NULL,
  weight_method = "none",
  rate_denominators = NULL,
  ...
) {
  # ---------------------------------------------------------------------------
  # Step V1 — Parameter membership (user-supplied non-default values only)
  # ---------------------------------------------------------------------------

  if (!missing(pitcher_pool)) {
    tryCatch(
      checkmate::assert_choice(pitcher_pool, c("combined", "split", "none")),
      error = function(e) {
        cli::cli_abort(
          c(
            "{.arg pitcher_pool} must be one of {.val combined}, {.val split}, or {.val none}.",
            "i" = "You supplied: {.val {pitcher_pool}}"
          ),
          class = "rotostats_error_invalid_parameter",
          call = rlang::caller_env()
        )
      }
    )
  }

  if (!missing(batter_pool)) {
    tryCatch(
      checkmate::assert_choice(batter_pool, c("positional", "combined")),
      error = function(e) {
        cli::cli_abort(
          c(
            "{.arg batter_pool} must be one of {.val positional} or {.val combined}.",
            "i" = "You supplied: {.val {batter_pool}}"
          ),
          class = "rotostats_error_invalid_parameter",
          call = rlang::caller_env()
        )
      }
    )
  }

  if (!missing(weight_method)) {
    tryCatch(
      checkmate::assert_choice(weight_method, c("none", "linear", "sqrt")),
      error = function(e) {
        cli::cli_abort(
          c(
            "{.arg weight_method} must be one of {.val none}, {.val linear}, or {.val sqrt}.",
            "i" = "You supplied: {.val {weight_method}}"
          ),
          class = "rotostats_error_invalid_parameter",
          call = rlang::caller_env()
        )
      }
    )
  }

  if (!is.null(rate_denominators)) {
    tryCatch(
      checkmate::assert_character(
        rate_denominators, names = "named", any.missing = FALSE
      ),
      error = function(e) {
        cli::cli_abort(
          c(
            "{.arg rate_denominators} must be a named character vector without missing values.",
            "i" = "Example: {.code c(MyStat = \"PA\")}"
          ),
          class = "rotostats_error_invalid_parameter",
          call = rlang::caller_env()
        )
      }
    )
  }

  # ---------------------------------------------------------------------------
  # Step V2 — Replacement attribute extraction (when replacement is non-NULL)
  # ---------------------------------------------------------------------------

  if (!is.null(replacement)) {
    projections_from_repl <- attr(replacement, "projections")
    config_from_repl <- attr(replacement, "config")

    if (is.null(projections_from_repl) || is.null(config_from_repl)) {
      cli::cli_abort(
        c(
          "The {.arg replacement} object is missing required attributes.",
          "i" = "Use {.fn replacement_level} to build the {.arg replacement} object."
        ),
        class = "rotostats_error_missing_replacement_attrs",
        call = rlang::caller_env()
      )
    }

    stat_units <- attr(replacement, "stat_units")
    if (!identical(stat_units, "raw_projected")) {
      cli::cli_abort(
        c(
          "The {.arg replacement} object has {.code stat_units = \"{stat_units}\"}, not {.val raw_projected}.",
          "i" = "Ensure the replacement level is built from raw projected statistics."
        ),
        class = "rotostats_error_stat_units_mismatch",
        call = rlang::caller_env()
      )
    }
  }

  # ---------------------------------------------------------------------------
  # Step V3 — Argument superseding and required-arg check
  # ---------------------------------------------------------------------------

  if (!is.null(replacement)) {
    working_stats <- projections_from_repl
    working_config <- config_from_repl
    rate_denominators <- attr(replacement, "rate_denominators")
  } else {
    if (is.null(stats)) {
      cli::cli_abort(
        c(
          "Required argument missing: supply {.arg stats} (or {.arg replacement} with a {.code projections} attribute)."
        ),
        class = "rotostats_error_invalid_parameter",
        call = rlang::caller_env()
      )
    }
    if (is.null(config)) {
      cli::cli_abort(
        c(
          "Required argument missing: supply {.arg config} (or {.arg replacement} with a {.code config} attribute)."
        ),
        class = "rotostats_error_invalid_parameter",
        call = rlang::caller_env()
      )
    }
    working_stats <- stats
    working_config <- config
    if (!is.null(rate_denominators)) {
      names(rate_denominators) <- toupper(names(rate_denominators))
    }

    # Step V6a — Unrestricted-pool inform
    cli::cli_inform(
      c(
        "i" = "No {.arg replacement} object supplied; using all rows in {.arg stats} as the player pool.",
        " " = "Within-position SD may be inflated by marginal players.",
        " " = "For tighter distributions, supply a {.cls replacement_level} object from {.fn replacement_level}."
      )
    )
  }

  # ---------------------------------------------------------------------------
  # Step V4 — working_stats shape checks
  # ---------------------------------------------------------------------------

  if (!is.data.frame(working_stats)) {
    cli::cli_abort(
      c(
        "{.arg stats} must be a data frame.",
        "i" = "Got: {.cls {class(working_stats)}}"
      ),
      class = "rotostats_error_not_data_frame",
      call = rlang::caller_env()
    )
  }

  # Side-scoped category vectors (Phase 2). The union (`categories`) is kept
  # for whole-frame validations (column presence, type checks) and for output
  # column emission; per-side z-score computation in Step 2 below uses
  # `batting_categories` against batter pools and `pitcher_categories`
  # against pitcher pools so cross-side cells stay NA.
  batting_categories <- working_config$batting_categories
  pitcher_categories <- working_config$pitcher_categories
  categories <- working_config$categories
  working_stats <- .add_rate_source_cols(working_stats, categories)
  stats_cols <- toupper(names(working_stats))
  cat_upper <- toupper(categories)
  missing_cats <- categories[!cat_upper %in% stats_cols]

  if (length(missing_cats) > 0) {
    cli::cli_abort(
      c(
        "The following scored categories are missing from {.arg stats}: {.val {missing_cats}}.",
        "i" = "All elements of {.code config$categories} must be columns in {.arg stats}."
      ),
      class = "rotostats_error_missing_column",
      call = rlang::caller_env()
    )
  }

  # Volume column behind each scored rate stat (e.g. ERA -> IP, OBP -> PA)
  rate_vols <- list(
    batter  = .rate_volume_cols(
      toupper(batting_categories), "batter", rate_denominators
    ),
    pitcher = .rate_volume_cols(
      toupper(pitcher_categories), "pitcher", rate_denominators
    )
  )
  missing_vols <- setdiff(
    unlist(rate_vols, use.names = FALSE),
    toupper(names(working_stats))
  )
  if (length(missing_vols) > 0L) {
    cli::cli_abort(
      c(
        "Column{?s} {.code {missing_vols}} {?is/are} required for rate-stat scoring but absent from {.arg stats}.",
        "i" = "Add full-season projected {missing_vols} to {.arg stats}."
      ),
      class = "rotostats_error_missing_column",
      call = rlang::caller_env()
    )
  }

  # Numeric type check for scored categories
  # Resolve actual column names (case-insensitive match)
  col_map <- stats::setNames(
    names(working_stats),
    toupper(names(working_stats))
  )
  for (cat in categories) {
    actual_col <- col_map[toupper(cat)]
    if (!is.numeric(working_stats[[actual_col]])) {
      cli::cli_abort(
        c(
          "Column {.code {actual_col}} must be numeric.",
          "i" = "Got: {.cls {class(working_stats[[actual_col]])}}"
        ),
        class = "rotostats_error_wrong_column_type",
        call = rlang::caller_env()
      )
    }
  }

  # ---------------------------------------------------------------------------
  # Step V5 — category_weight shape (only when non-NULL)
  # ---------------------------------------------------------------------------

  if (!is.null(category_weight)) {
    tryCatch(
      checkmate::assert_numeric(category_weight, names = "named"),
      error = function(e) {
        cli::cli_abort(
          c(
            "{.arg category_weight} must be a named numeric vector.",
            "i" = "Example: {.code c(SP = 0.8, RP = 0.8, C = 1.0)}"
          ),
          class = "rotostats_error_invalid_parameter",
          call = rlang::caller_env()
        )
      }
    )
  }

  # ---------------------------------------------------------------------------
  # Step V6b — Pool construction
  # ---------------------------------------------------------------------------

  # Build a column-name lookup (uppercase key -> actual column name in working_stats)
  upper_col_map <- stats::setNames(
    names(working_stats),
    toupper(names(working_stats))
  )

  # Determine position_assignments
  if (!is.null(replacement)) {
    position_assignments <- attr(replacement, "position_assignments")
    row_pools <- .assigned_positions(
      position_assignments,
      working_stats[[upper_col_map["PLAYER_ID"]]],
      .is_pitcher_row(working_stats)
    )
    # Players without an assigned position are not valued
    keep <- !is.na(row_pools)
    working_stats <- working_stats[keep, , drop = FALSE]
    row_pools <- row_pools[keep]
    rostered <- .rostered_flag(replacement)[keep]
  } else {
    # No replacement: use the first position on the row's own side
    pos_col <- .column_ci(working_stats, "POS_ELIGIBILITY")
    is_pitcher <- .is_pitcher_row(working_stats) %in% TRUE
    row_pools <- if (!is.null(pos_col)) {
      own <- .side_eligibility(.normalize_eligibility(pos_col), is_pitcher)
      sub("[|].*", "", own)
    } else {
      # No positions: one pool per side
      ifelse(is_pitcher, "ALL_PITCHERS", "ALL")
    }
  }

  n_players <- nrow(working_stats)
  if (n_players == 0L) {
    # Return empty data frame with correct structure
    empty <- matrix(numeric(0), 0L, length(categories))
    result <- .valuation_output(
      source = working_stats,
      values = c(
        .value_columns(empty, "zaa", categories),
        list(total_zaa = numeric(0))
      ),
      config = working_config,
      units = "zscore",
      anchor = "average",
      player_type = character(0),
      position = character(0)
    )
    # Distribution attribute keeps the new side-keyed schema even when the
    # frame is empty so consumers can rely on a stable shape.
    attr(result, "distribution") <- list(batter = list(), pitcher = list())
    return(result)
  }

  # Classify each player row as batter or pitcher
  # SP / RP are pitcher slots; all others are batters
  is_pitcher <- row_pools %in% c("SP", "RP", "P", "ALL_PITCHERS")
  is_batter <- !is_pitcher

  # Finalize pool labels given pitcher_pool and batter_pool settings
  pool_labels <- character(n_players)

  # Batters
  if (batter_pool == "combined") {
    pool_labels[is_batter] <- "ALL_BATTERS"
  } else {
    # positional — use row_pools directly for batters
    pool_labels[is_batter] <- row_pools[is_batter]
  }

  # Pitchers
  if (pitcher_pool == "split") {
    # Use SP / RP labels directly from row_pools
    pool_labels[is_pitcher] <- row_pools[is_pitcher]
    # If row_pools for pitchers didn't give SP/RP (e.g., already "ALL_PITCHERS"),
    # keep them as-is so they still get processed
    is_empty <- is_pitcher & (is.na(pool_labels) | pool_labels == "")
    if (any(is_empty)) {
      pool_labels[is_empty] <- "ALL_PITCHERS"
    }
  } else {
    # combined or none: all pitchers in one pool
    pool_labels[is_pitcher] <- "ALL_PITCHERS"
  }

  # Fill any remaining blanks or NAs (players whose row_pools didn't classify above)
  blank_labels <- is.na(pool_labels) | pool_labels == ""
  if (any(blank_labels)) {
    pool_labels[blank_labels] <- row_pools[blank_labels]
  }

  # Players who set the pool means, SDs and category counts. Everyone else is
  # scored against them.
  in_pool <- if (is.null(replacement)) {
    rep(TRUE, n_players)
  } else {
    side_scored <- ifelse(
      is_pitcher, length(pitcher_categories) > 0L, length(batting_categories) > 0L
    )
    .pool_members(
      rostered,
      ifelse(side_scored, pool_labels, NA_character_),
      min_rostered = 2L,
      call = rlang::caller_env()
    )
  }

  # ---------------------------------------------------------------------------
  # Step V7 — Warning: weight_method x pitcher_pool = "combined" interaction
  # ---------------------------------------------------------------------------

  if (
    weight_method != "none" &&
      pitcher_pool == "combined" &&
      is.null(category_weight)
  ) {
    n_pitcher_cats <- .count_scored(
      working_stats[is_pitcher & in_pool, , drop = FALSE], pitcher_categories
    )
    cli::cli_warn(
      c(
        "!" = paste0(
          "Auto-computed {.arg weight_method} weights treat all pitchers as having ",
          n_pitcher_cats,
          " non-zero categories."
        ),
        " " = "SPs contribute ~0 to saves/holds; RPs contribute ~0 to wins.",
        " " = "The normalization factor may overstate for both groups.",
        "i" = paste0(
          "Use {.code pitcher_pool = \"split\"} for per-group normalization, ",
          "or supply {.arg category_weight} for precise control."
        )
      ),
      class = "rotostats_warning_auto_weight_combined_pool",
      call = rlang::caller_env()
    )
  }

  # ---------------------------------------------------------------------------
  # Step 2 — Within-pool z-scores
  # ---------------------------------------------------------------------------

  # Initialize z-score matrix (players x categories). Cells stay NA when
  # a row's side does not score that category (e.g. batter rows are NA for
  # zaa_K / zaa_SV / zaa_ERA; pitcher rows are NA for zaa_HR / zaa_R / zaa_SB).
  zaa_col_names <- paste0("zaa_", categories)
  zaa_matrix <- matrix(
    NA_real_,
    nrow = n_players,
    ncol = length(categories),
    dimnames = list(NULL, zaa_col_names)
  )

  # Distribution attribute storage. Keyed by side first
  # (`distribution$batter`, `distribution$pitcher`); inner shape preserves
  # the legacy nested-vs-flat schema described in the function's @return.
  distribution <- list(batter = list(), pitcher = list())

  # Position-aligned column-name lookup keyed by category-upper.
  # Same shape as zaa_col_names so we can index by category index.
  zaa_col_by_cat <- stats::setNames(zaa_col_names, categories)

  inverse_cats <- .effective_inverse_categories(working_config)

  # Get unique pool labels
  unique_pools <- unique(pool_labels)

  # Players missing each scored stat, summed over the side's pools
  n_missing <- lapply(
    list(batter = batting_categories, pitcher = pitcher_categories),
    function(cats) stats::setNames(integer(length(cats)), cats)
  )

  for (pool_lbl in unique_pools) {
    pool_rows <- which(pool_labels == pool_lbl)
    pool_data <- working_stats[pool_rows, , drop = FALSE]
    member <- in_pool[pool_rows]
    n_pool <- length(pool_rows)

    if (n_pool == 0L) {
      next
    }

    # Side scoping: a pool is either a batter pool or a pitcher pool, and
    # only the side's own categories get z-scores against this pool. Cells
    # for cross-side cats stay NA (initial fill of zaa_matrix).
    is_pitcher_pool <- pool_lbl %in% c("ALL_PITCHERS", "SP", "RP", "P")
    side_key <- if (is_pitcher_pool) "pitcher" else "batter"
    side_categories <- if (is_pitcher_pool) {
      pitcher_categories
    } else {
      batting_categories
    }

    for (ci in seq_along(side_categories)) {
      cat <- side_categories[ci]
      cat_upper_i <- toupper(cat)
      col_name <- upper_col_map[cat_upper_i]
      zaa_col <- zaa_col_by_cat[[cat]]
      # Volume column for rate stats; NA for counting stats.
      denom_col_upper <- unname(rate_vols[[side_key]][cat_upper_i])
      cat_values <- pool_data[[col_name]]
      cat_values[!is.finite(cat_values)] <- NA_real_
      is_inverse <- cat_upper_i %in% inverse_cats

      # Pool statistics come from the pool members who have the stat
      no_stat <- is.na(cat_values)
      known <- cat_values[member & !no_stat]
      mean_c <- if (length(known) == 0L) NA_real_ else mean(known)
      sd_c <- .pop_sd(known)

      if (!is.na(denom_col_upper)) {
        # ------------------------------------------------------------------
        # Step 2a — Rate stat: raw z-score (unweighted)
        # ------------------------------------------------------------------
        # No member has the stat (NA) or no spread to score against (0)
        if (is.na(sd_c)) {
          z_raw <- rep(NA_real_, n_pool)
        } else if (sd_c == 0) {
          z_raw <- ifelse(no_stat, NA_real_, 0)
        } else {
          if (is_inverse) {
            # Lower is better: negate so positive z = positive standings
            z_raw <- -(cat_values - mean_c) / sd_c
          } else {
            # Higher is better, no negation
            z_raw <- (cat_values - mean_c) / sd_c
          }
        }

        # ------------------------------------------------------------------
        # Step 2b — Volume-weight and re-standardize
        # ------------------------------------------------------------------
        denom_col <- upper_col_map[denom_col_upper]
        denom_values <- pool_data[[denom_col]]

        # Zero/NA volume check — accumulate IDs, emit one summary per (side, cat)
        zero_vol <- is.na(denom_values) | denom_values == 0
        if (any(zero_vol)) {
          zero_pt_ids <- if ("PLAYER_ID" %in% toupper(names(pool_data))) {
            as.character(pool_data[[upper_col_map["PLAYER_ID"]]][zero_vol])
          } else {
            as.character(pool_rows[zero_vol])
          }
          n_zero <- length(zero_pt_ids)
          sample_ids <- head(zero_pt_ids, 5L)
          cli::cli_warn(
            c(
              "{n_zero} {side_key} player{cli::qty(n_zero)}{?s} {?has/have} zero \\
               playing time for {.val {cat}}; their {.val {cat}} z-score is NA.",
              i = "Sample IDs: {.val {sample_ids}}{cli::qty(n_zero)}{?./...}"
            ),
            class = "rotostats_warning_zero_playing_time",
            call = rlang::caller_env()
          )
        }

        # Set z_raw to NA for zero-volume players (NA propagates through z_vol)
        z_raw[zero_vol] <- NA_real_
        # The warning above already covers players without volume
        no_stat <- no_stat & !zero_vol

        # Volume-weight
        z_vol <- z_raw * denom_values

        # Re-standardize: population SD of members' non-NA volume-weighted
        # z-scores
        sd_vol_c <- .pop_sd(z_vol[member])

        if (is.na(sd_vol_c)) {
          final_z <- rep(NA_real_, n_pool)
        } else if (sd_vol_c == 0) {
          # Cannot re-standardize: 0 for non-NA entries, NA preserved
          final_z <- ifelse(is.na(z_vol), NA_real_, 0)
        } else {
          final_z <- z_vol / sd_vol_c
        }

        zaa_matrix[pool_rows, zaa_col] <- final_z

        # Distribution entry includes sd_vol (present for rate stats only)
        dist_entry <- list(mean = mean_c, sd = sd_c, sd_vol = sd_vol_c)
      } else {
        # ------------------------------------------------------------------
        # Step 2 — Counting stat: unweighted z-score
        # ------------------------------------------------------------------
        if (is.na(sd_c)) {
          # No member has the stat: the category stays NA for the whole pool
        } else if (sd_c == 0) {
          # Constant among members (e.g. all zeros)
          zaa_matrix[pool_rows, zaa_col] <- ifelse(no_stat, NA_real_, 0)
        } else {
          z <- (cat_values - mean_c) / sd_c
          # Lower is better: negate so positive z = positive standings
          zaa_matrix[pool_rows, zaa_col] <- if (is_inverse) -z else z
        }

        # sd_vol intentionally absent for counting stats
        dist_entry <- list(mean = mean_c, sd = sd_c)
      }

      n_missing[[side_key]][cat] <- n_missing[[side_key]][cat] + sum(no_stat)

      # Store in distribution with correct schema. Outer key is the side
      # (`batter` / `pitcher`); inner shape preserves the legacy
      # nested-vs-flat schema:
      #   - Nested (position-keyed -> category-keyed) under
      #     positional/split pool settings.
      #   - Flat (category-keyed) under combined pool settings.
      use_nested <- if (is_pitcher_pool) {
        pitcher_pool == "split"
      } else {
        batter_pool == "positional"
      }

      if (use_nested) {
        if (is.null(distribution[[side_key]][[pool_lbl]])) {
          distribution[[side_key]][[pool_lbl]] <- list()
        }
        distribution[[side_key]][[pool_lbl]][[cat]] <- dist_entry
      } else {
        distribution[[side_key]][[cat]] <- dist_entry
      }
    }
  }

  .warn_missing_stats(n_missing, call = rlang::caller_env())

  # ---------------------------------------------------------------------------
  # Step 3 — Sum across all scored categories (total_zaa)
  # ---------------------------------------------------------------------------

  # na.rm = TRUE: cross-side NAs (e.g. zaa_HR for a pitcher row, zaa_K for a
  # batter row) contribute 0 instead of propagating to total_zaa, so each
  # side's intra-side total stays well-defined. NAs from same-side reasons
  # (a missing stat, or zero playing time) still fall under na.rm = TRUE
  # here; consumers that want strict propagation can recompute from the
  # per-cat columns.
  total_zaa <- rowSums(zaa_matrix, na.rm = TRUE)

  # ---------------------------------------------------------------------------
  # Step 4 — Apply weight_method or category_weight to total_zaa
  # ---------------------------------------------------------------------------

  # NULL without weights. zar() applies the same multiplier to total_zar.
  multiplier <- if (!is.null(category_weight)) {
    .manual_multiplier(
      category_weight, row_pools, pool_labels, rlang::caller_env()
    )
  } else if (weight_method != "none") {
    .auto_multiplier(
      weight_method, working_stats, pool_labels, is_pitcher, in_pool,
      batting_categories, pitcher_categories
    )
  }
  if (!is.null(multiplier)) {
    total_zaa <- total_zaa * multiplier
  }

  # ---------------------------------------------------------------------------
  # Step 5 — Output construction
  # ---------------------------------------------------------------------------

  has_position <- !is.null(replacement) || !is.null(pos_col)
  result <- .valuation_output(
    source = working_stats,
    values = c(
      .value_columns(zaa_matrix, "zaa", categories),
      list(total_zaa = total_zaa)
    ),
    config = working_config,
    units = "zscore",
    anchor = "average",
    player_type = ifelse(is_pitcher, "pitcher", "batter"),
    position = if (has_position) as.character(row_pools)
  )
  attr(result, "distribution") <- distribution
  # pool_labels: per-row zaa pool label (e.g. "ALL_BATTERS", "ALL_PITCHERS",
  # or positional labels under positional/split pools) used for the
  # within-pool z-score computation.
  attr(result, "pool_labels") <- pool_labels
  attr(result, "multiplier") <- multiplier

  result
}
