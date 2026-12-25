# par() — per-player Points Above Replacement in SGP units

# ---------------------------------------------------------------------------
# par()
# ---------------------------------------------------------------------------

#' Compute Points Above Replacement (PAR) in SGP units
#'
#' @title Points Above Replacement (SGP Units)
#'
#' @description
#' Converts per-player projected statistics into Points Above Replacement (PAR)
#' in SGP (Standings Gain Point) units by calling [sgp()] internally and
#' subtracting the replacement-level SGP line derived from a
#' [replacement_level()] output.  A player at exactly the replacement level
#' for their position has \code{total_par} approximately equal to 0 by construction.
#'
#' @details
#' ## Algorithm
#'
#' \code{par()} runs a strict linear 13-step algorithm:
#'
#' 1. Validate that \code{replacement} carries non-NULL \code{projections} and
#'    \code{config} attributes and raw projected statistics (abort otherwise).
#' 2. Extract remaining attributes: \code{position_assignments},
#'    \code{replacement$replacement_stats}, and band parameters.
#' 3. Unpack \code{baseline} into named overrides for ERA, WHIP, AVG.
#' 4. Append the replacement rows to the player projections.
#' 5. Call \code{sgp()} once on the combined frame, with the replacement rows
#'    left out of the rate-stat pools, and split the result into player and
#'    replacement SGP.
#' 6. Validate that player SGP categories match replacement SGP categories.
#' 7. Construct a position x category replacement SGP lookup data frame.
#' 8. Map each player to their replacement SGP row via
#'    \code{match(player_positions, repl_sgp_mat$position)}.
#' 9. Subtract replacement SGP from player SGP (fully vectorized).
#' 10. Compute \code{total_par = rowSums(par_[CAT], na.rm = TRUE)} so mixed
#'     batter/pitcher pools (where batters have NA for pitcher-only categories
#'     and vice versa) sum correctly rather than producing NA.
#' 11. Band calibration check: for batters and for pitchers, the median
#'     \code{total_par} of the +/-K band around the roster boundary must be
#'     within \code{boundary_threshold} of 0.
#' 12. Assemble the output data frame (optionally prepend raw SGP columns).
#' 13. Attach output attributes.
#'
#' ## Relationship to sgp()
#'
#' \code{par()} is a thin anchoring layer on top of [sgp()].  All rate-stat
#' conversion logic (ERA/WHIP blended-pool formulas, AVG sign flip, IP/AB
#' weighting) lives entirely inside \code{sgp()}.  \code{par()} does not
#' duplicate any of that logic.  Players and replacement lines are scored in the
#' same \code{sgp()} call, against pool constants taken from the players alone,
#' so a player whose line equals the replacement line has a PAR of 0 in every
#' category.
#'
#' \code{rate_denominators} given to \code{\link{replacement_level}} are passed on
#' to \code{sgp()}, so a custom rate stat is scored as a rate.  Its column and its
#' volume column must then be in \code{league_history$team_season}.  An object
#' saved by a version that did not store them scores the stat as a counting stat.
#'
#' \code{sgp()} scores a \code{"two_way"} row on both sides, but \code{par()}
#' values each row on the side of its assigned position only.  The raw
#' \code{sgp_[CAT]} and \code{total_sgp} columns cover that side too.
#'
#' ## Replacement band check
#'
#' After computing \code{total_par}, \code{par()} checks that the median
#' \code{total_par} of the +/-K players around the roster boundary (where K is
#' \code{replacement$params$band_width}) is within \code{boundary_threshold}
#' SGP points of zero.  Batters and pitchers are checked separately, and
#' positions with too few players to reach the band are skipped.  A non-zero
#' median indicates that the replacement level is mis-calibrated: positive means replacement players look above-average
#' (threshold too conservative), negative means they look below-average
#' (threshold too aggressive).  The warning emits the observed median and
#' direction.  Do not adjust \code{boundary_threshold} to silence this warning;
#' instead, fix the upstream \code{\link{replacement_level}} call.
#'
#' @param replacement A \code{replacement_level} output object produced by
#'   \code{\link{replacement_level}}.  Must carry \code{attr(., "projections")}
#'   and \code{attr(., "config")} as non-NULL attributes.  Objects from
#'   \code{\link{replacement_from_prices}} are incompatible (their
#'   \code{projections} attribute is \code{NULL}) and will abort with
#'   \code{rotostats_error_missing_replacement_attrs}.  Must be built from raw
#'   projections: \code{normalize_to_season = TRUE} objects abort with
#'   \code{rotostats_error_stat_units_mismatch}.
#' @param denominators An \code{sgp_denominators} object produced by
#'   \code{\link{sgp_denominators}}.  Names must match scored categories.
#' @param include_raw Logical scalar.  Default \code{FALSE}.  When \code{TRUE},
#'   include \code{sgp_[CAT]} and \code{total_sgp} columns (raw SGP before
#'   replacement subtraction) in the output.  They cover only the side the row is
#'   valued on.
#' @param boundary_threshold Numeric scalar.  Default \code{1.0}.  Emit
#'   \code{rotostats_warning_band_check} when the median \code{total_par} of
#'   the +/-K replacement band exceeds this value (in SGP units, i.e.,
#'   standings places).  Do not adjust to silence the warning.
#' @param rate_conversion Character scalar.  Passed to the internal
#'   \code{\link{sgp}} call.  One of \code{"blended_pool"} (default) or
#'   \code{"fixed_baseline"}.  \code{"fixed_baseline"} currently aborts with
#'   \code{rotostats_error_not_implemented} inside \code{sgp()}.
#' @param pool_baseline Character scalar.  Passed to the internal
#'   \code{\link{sgp}} call.  Currently only \code{"projection_pool"} is
#'   implemented.
#' @param baseline Named numeric vector, named list, or \code{NULL} (default).
#'   Baseline overrides for any of \code{era}, \code{whip} and \code{avg},
#'   forwarded to \code{\link{sgp}} as \code{baseline_era},
#'   \code{baseline_whip} and \code{baseline_avg}.  \code{sgp()} uses them only
#'   when \code{rate_conversion = "fixed_baseline"}.
#' @param league_history A \code{league_history} S3 object (see
#'   \code{\link{league_history}}) or a duck-typed list with a
#'   \code{$team_season} data frame.  Required when
#'   \code{rate_conversion = "blended_pool"} (the default); \code{sgp()} aborts
#'   with \code{rotostats_error_missing_config_field} when this is \code{NULL}
#'   and \code{rate_conversion = "blended_pool"}.  Its \code{$team_season} needs
#'   the columns described in \code{\link{sgp}}.
#'
#' @return A tibble in the shared layout described in [valuation_output]:
#'   `par_<CAT>` per scored category, the player's SGP minus the
#'   replacement-level SGP at their position, then `total_par`. With
#'   `include_raw = TRUE` the [sgp()] values precede them. Categories of the
#'   other side are `NA`, and `total_par` skips `NA`s.
#'
#'   The attribute `replacement_sgp` is a list keyed by position; each element
#'   is a named vector of replacement-level SGP by category.
#'
#' @section Warnings:
#'
#' \subsection{rotostats_warning_band_check}{
#'   The median \code{total_par} of the +/-K players around the roster boundary
#'   exceeds \code{boundary_threshold} in absolute value.  The warning message
#'   reports the side (batters or pitchers), the observed median and the
#'   direction of the mis-calibration.  Fix
#'   the upstream \code{\link{replacement_level}} call by tuning \code{n_teams}
#'   and roster slot counts in \code{\link{league_config}}; do not adjust
#'   \code{boundary_threshold} to silence this warning.
#' }
#'
#' \code{par()} also propagates any warnings emitted by the internal
#' \code{\link{sgp}} call (e.g.,
#' \code{rotostats_warning_missing_category_column},
#' \code{rotostats_warning_zero_playing_time}).
#'
#' @seealso
#' \code{\link{sgp}} for the underlying SGP conversion;
#' \code{\link{replacement_level}} for producing the \code{replacement} input;
#' \code{\link{sgp_denominators}} for calibrating the \code{denominators} input.
#'
#' @family valuation
#'
#' @examples
#' \dontrun{
#' # Full blended_pool pipeline (requires sgp_denominators, replacement_level,
#' # and league_history):
#' repl   <- replacement_level(projections, cfg)
#' denoms <- sgp_denominators(league_hist, scoring_categories = cfg$categories)
#' result <- par(repl, denoms, league_history = league_hist)
#' head(result)
#' }
#'
#' @importFrom stats median setNames
#' @export
par <- function(
  replacement,
  denominators,
  include_raw = FALSE,
  boundary_threshold = 1.0,
  rate_conversion = "blended_pool",
  pool_baseline = "projection_pool",
  baseline = NULL,
  league_history = NULL
) {
  # ---------------------------------------------------------------------------
  # Step 1 — Validate replacement attributes (MUST be first)
  # ---------------------------------------------------------------------------
  projections <- attr(replacement, "projections")
  config <- attr(replacement, "config")

  if (is.null(projections) || is.null(config)) {
    cli::cli_abort(
      c(
        "The {.arg replacement} object is missing required attributes.",
        "i" = "{.arg replacement} must be produced by {.fn replacement_level}.",
        "i" = paste0(
          "Objects from {.fn replacement_from_prices} are not compatible with ",
          "{.fn par} because they carry a NULL {.code projections} attribute."
        )
      ),
      class = "rotostats_error_missing_replacement_attrs"
    )
  }

  stat_units <- attr(replacement, "stat_units")
  if (!identical(stat_units, "raw_projected")) {
    cli::cli_abort(
      c(
        "The {.arg replacement} object has {.code stat_units = \"{stat_units}\"}, not {.val raw_projected}.",
        "i" = "Its replacement lines cannot be compared with raw projections.",
        "i" = "Re-run {.fn replacement_level} with {.code normalize_to_season = FALSE}."
      ),
      class = "rotostats_error_stat_units_mismatch"
    )
  }

  # ---------------------------------------------------------------------------
  # Step 2 — Extract remaining attributes
  # ---------------------------------------------------------------------------
  position_assignments <- attr(replacement, "position_assignments")
  repl_stats <- replacement$replacement_stats
  K <- replacement$params$band_width

  # ---------------------------------------------------------------------------
  # Step 1b — Validate replacement_stats covers all scored categories
  # (must be before Step 5 so NA-fill does not silently mask missing columns)
  # ---------------------------------------------------------------------------
  scored_cat_names <- names(denominators)
  repl_stat_cols <- names(repl_stats)
  missing_in_repl <- setdiff(toupper(scored_cat_names), toupper(repl_stat_cols))

  if (length(missing_in_repl) > 0L) {
    n_missing <- length(missing_in_repl)
    cli::cli_abort(
      c(
        "{n_missing} scored categor{?y/ies} {?is/are} missing from \\
        {.code replacement$replacement_stats}.",
        "i" = "Missing from {.code replacement$replacement_stats}: \\
               {.val {missing_in_repl}}",
        "i" = "Scored categories in {.arg denominators}: \\
               {.val {scored_cat_names}}",
        "i" = "Ensure {.arg replacement} was produced with the same scored \\
               categories as {.arg denominators}."
      ),
      class = "rotostats_error_category_mismatch"
    )
  }

  # ---------------------------------------------------------------------------
  # Step 3 — Unpack baseline
  # ---------------------------------------------------------------------------
  # A list returns NULL for an absent name; an atomic vector would error.
  baseline <- as.list(baseline)
  baseline_era <- baseline[["era"]]
  baseline_whip <- baseline[["whip"]]
  baseline_avg <- baseline[["avg"]]

  # ---------------------------------------------------------------------------
  # Step 4 — Append the replacement rows to the player projections
  # ---------------------------------------------------------------------------

  # sgp() keeps rows marked .is_replacement out of the rate-stat pools
  projections_marked <- projections
  projections_marked$.is_replacement <- FALSE

  # sgp() reads side-suffixed stats (K%_PITCHER) from their source column (K%).
  # Each replacement row belongs to one side, so at most one value is non-NA.
  repl_marked <- repl_stats
  for (cat in intersect(names(repl_stats), names(RATE_STAT_FORMULAS))) {
    src <- .resolve_source_col(RATE_STAT_FORMULAS, cat)
    if (src != cat) {
      repl_marked[[src]] <- dplyr::coalesce(
        if (src %in% names(repl_marked)) repl_marked[[src]] else NA_real_,
        repl_marked[[cat]]
      )
    }
  }
  repl_marked$.is_replacement <- TRUE

  # Align columns: drop extra repl columns, fill missing ones with NA
  extra_cols <- setdiff(
    names(repl_marked),
    c(names(projections_marked), ".is_replacement")
  )
  repl_marked <- repl_marked[,
    setdiff(names(repl_marked), extra_cols),
    drop = FALSE
  ]

  for (col in setdiff(names(projections_marked), names(repl_marked))) {
    repl_marked[[col]] <- NA
  }
  repl_marked <- repl_marked[, names(projections_marked)]

  combined <- rbind(projections_marked, repl_marked)

  # ---------------------------------------------------------------------------
  # Step 5 — Score players and replacement lines in one sgp() call
  # ---------------------------------------------------------------------------
  combined_sgp <- sgp(
    projections = combined,
    denominators = denominators,
    league_history = league_history,
    rate_conversion = rate_conversion,
    pool_baseline = pool_baseline,
    league_config = config,
    baseline_era = baseline_era,
    baseline_whip = baseline_whip,
    baseline_avg = baseline_avg,
    rate_denominators = attr(replacement, "rate_denominators")
  )
  sgp_out <- combined_sgp[!combined$.is_replacement, , drop = FALSE]
  repl_sgp_df <- combined_sgp[combined$.is_replacement, , drop = FALSE]
  repl_sgp_df$position <- repl_stats$position

  # ---------------------------------------------------------------------------
  # Step 6 — Validate category name consistency
  # ---------------------------------------------------------------------------
  sgp_cats <- grep("^sgp_", names(sgp_out), value = TRUE)
  repl_sgp_cats <- grep("^sgp_", names(repl_sgp_df), value = TRUE)

  if (!setequal(sgp_cats, repl_sgp_cats)) {
    cli::cli_abort(
      c(
        "Category name mismatch between player SGP and replacement SGP.",
        "i" = "Player SGP categories: {.val {sgp_cats}}",
        "i" = "Replacement SGP categories: {.val {repl_sgp_cats}}",
        "i" = "Ensure {.arg denominators} covers all scored categories in {.code config}."
      ),
      class = "rotostats_error_category_mismatch"
    )
  }

  # ---------------------------------------------------------------------------
  # Step 7 — Construct replacement SGP lookup (position x category)
  # ---------------------------------------------------------------------------
  repl_sgp_mat <- repl_sgp_df[, c("position", sgp_cats), drop = FALSE]

  # ---------------------------------------------------------------------------
  # Step 8 — Map each player to their replacement position row
  # ---------------------------------------------------------------------------
  player_positions <- .assigned_positions(
    position_assignments, projections$PLAYER_ID, .is_pitcher_row(projections)
  )

  # ---------------------------------------------------------------------------
  # Step 9 — Subtract replacement SGP per player (vectorized, no row loop)
  # ---------------------------------------------------------------------------
  scored_cats <- gsub("^sgp_", "", sgp_cats)

  # O(n) position lookup via match()
  pos_idx <- match(player_positions, repl_sgp_mat$position)

  # Side each row is valued on: that of its assigned position when there is one,
  # otherwise from POS_ELIGIBILITY.
  is_pitcher_row <- player_positions %in% c("SP", "RP", "P")
  if (any(is.na(player_positions))) {
    pos_elig_col <- names(projections)[
      toupper(names(projections)) == "POS_ELIGIBILITY"
    ]
    if (length(pos_elig_col) >= 1L) {
      na_idx <- which(is.na(player_positions))
      is_pitcher_row[na_idx] <- grepl(
        PITCHER_ELIG_REGEX,
        projections[[pos_elig_col[1L]]][na_idx]
      )
    }
  }
  is_batter_row <- !is_pitcher_row

  # sgp() scores "two_way" rows, and rows of unknown side, in every category.
  # Blank the side the row is not valued on, so a pitcher has no sgp_HR.
  batting_categories <- toupper(config$batting_categories)
  pitcher_categories <- toupper(config$pitcher_categories)
  for (cat in scored_cats) {
    col <- paste0("sgp_", cat)
    if (toupper(cat) %in% batting_categories) {
      sgp_out[[col]][is_pitcher_row] <- NA_real_
    }
    if (toupper(cat) %in% pitcher_categories) {
      sgp_out[[col]][is_batter_row] <- NA_real_
    }
  }
  sgp_out$total_sgp <- unname(rowSums(sgp_out[sgp_cats], na.rm = TRUE))

  par_cols <- lapply(sgp_cats, function(col) {
    sgp_out[[col]] - repl_sgp_mat[[col]][pos_idx]
  })
  names(par_cols) <- paste0("par_", scored_cats)

  # ---------------------------------------------------------------------------
  # Step 10 — Compute total_par
  # ---------------------------------------------------------------------------
  par_df <- as.data.frame(
    par_cols,
    row.names = seq_len(nrow(projections)),
    check.names = FALSE # keep names such as par_K%_BATTER intact
  )
  par_col_names <- paste0("par_", scored_cats)
  par_df$total_par <- rowSums(
    par_df[, par_col_names, drop = FALSE],
    na.rm = TRUE
  )

  # ---------------------------------------------------------------------------
  # Step 11 — Band calibration check
  # ---------------------------------------------------------------------------
  roster_slots <- replacement$params$roster_slots
  roster_slots <- roster_slots[roster_slots > 0L]

  # Number of players rostered at each position. `pitcher_slots` can be a single
  # total, so SP and RP take replacement_level()'s own split from its flags.
  rostered_at <- function(pos) {
    sum(.rostered_flag(replacement) & player_positions %in% pos, na.rm = TRUE)
  }
  boundary_ranks <- list(
    batters = replacement$params$n_teams * roster_slots,
    pitchers = vapply(c(SP = "SP", RP = "RP"), rostered_at, numeric(1L))
  )

  # Batters and pitchers are checked separately, so that one side cannot hide a
  # problem on the other.
  for (side in names(boundary_ranks)) {
    ranks <- boundary_ranks[[side]]
    ranks <- ranks[ranks > 0L]
    band_total_par <- unlist(lapply(names(ranks), function(pos) {
      tp_pos <- sort(par_df$total_par[player_positions %in% pos], decreasing = TRUE)
      K_eff <- min(K, floor(length(tp_pos) / 4L))
      band_lo <- max(1L, ranks[[pos]] - K_eff)
      band_hi <- min(length(tp_pos), ranks[[pos]] + K_eff)
      # Too few players to reach the boundary
      if (band_lo > band_hi) {
        return(numeric(0L))
      }
      tp_pos[seq(band_lo, band_hi)]
    }))
    if (length(band_total_par) == 0L) {
      next
    }

    band_median <- stats::median(band_total_par)
    if (abs(band_median) > boundary_threshold) {
      above <- band_median > 0
      cli::cli_warn(
        c(
          paste0(
            "Replacement band check failed for {side}: median ",
            "{.code total_par} of the +/-{.val {K}} band around the roster ",
            "boundary is {.val {round(band_median, 3)}}, which exceeds ",
            "{.code boundary_threshold} = {.val {boundary_threshold}}."
          ),
          "i" = paste0(
            "The replacement level is too ",
            if (above) "conservative" else "aggressive",
            ": PAR values for {side} are ",
            if (above) "inflated" else "deflated",
            "."
          ),
          "i" = "Check {.code n_teams} and roster slot counts in {.fn league_config}.",
          "i" = paste0(
            "Do not adjust {.arg boundary_threshold} to silence this warning ",
            "-- fix the upstream {.fn replacement_level} call instead."
          )
        ),
        class = "rotostats_warning_band_check"
      )
    }
  }

  # ---------------------------------------------------------------------------
  # Step 12 — Assemble output data frame
  # ---------------------------------------------------------------------------
  # Players without an assigned position are not valued
  assigned <- !is.na(player_positions)
  values <- c(
    if (include_raw) {
      as.list(sgp_out[c(paste0("sgp_", scored_cats), "total_sgp")])
    },
    as.list(par_df)
  )
  result <- .valuation_output(
    source = projections[assigned, , drop = FALSE],
    values = lapply(values, function(x) x[assigned]),
    config = config,
    units = "sgp",
    anchor = "replacement",
    player_type = ifelse(is_pitcher_row, "pitcher", "batter")[assigned],
    position = player_positions[assigned],
    rostered = .rostered_flag(replacement)[assigned]
  )

  # ---------------------------------------------------------------------------
  # Step 13 — Attach output attributes
  # ---------------------------------------------------------------------------
  repl_sgp_list <- lapply(
    split(repl_sgp_mat, repl_sgp_mat$position),
    function(df) {
      v <- as.numeric(df[, paste0("sgp_", scored_cats)])
      stats::setNames(v, scored_cats)
    }
  )

  attr(result, "replacement_sgp") <- repl_sgp_list

  result
}
