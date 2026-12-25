# zar.R — Z-Scores Above Replacement
#
# Exports:
#   zar()  — per-player, per-category z-scores above the replacement level
#
# Internal helpers: none (delegates to zaa())

# ---------------------------------------------------------------------------
# Exported function: zar()
# ---------------------------------------------------------------------------

#' Z-Scores Above Replacement
#'
#' @title Z-Scores Above Replacement
#'
#' @description
#' Computes per-player, per-category z-scores above the replacement level by
#' calling [zaa()] internally and subtracting the replacement-band z-score for
#' each player's assigned position. A player at exactly the replacement level
#' for their position has \code{total_zar} approximately equal to 0 by
#' construction.
#'
#' The replacement-band z-score is derived by applying the distribution
#' parameters stored in \code{attr(zaa_result, "distribution")} (mean, sd,
#' sd_vol) directly to the band-average stat line from
#' \code{replacement$replacement_stats}. Rate stats (ERA/WHIP family and AVG)
#' use volume weighting (IP for ERA/WHIP-family; AB for AVG) identical to the
#' treatment in [zaa()]. The replacement player is never passed through
#' [zaa()] — the distribution is computed once from the rostered players.
#' Unrostered players are scored against the same distribution and replacement
#' line, so they keep a row and a value. See Pool definition in [zaa()] for what
#' happens when `replacement` does not say who is rostered or a pool has fewer
#' than two rostered players.
#'
#' SP and RP always use separate replacement baselines regardless of
#' \code{pitcher_pool}. \code{pitcher_pool} controls the z-score normalization
#' pool in [zaa()]; it does NOT affect replacement player identification.
#'
#' @section Missing stats:
#' As in [zaa()], a player missing a scored stat gets \code{NA} in that
#' category, is left out of the pool's mean and SD, and is counted in a
#' \code{rotostats_warning_missing_stat} warning. A category that is constant
#' among a pool's rostered players is 0 for everyone who has it, and one that all
#' of them are missing is \code{NA} for the whole pool. A category is also \code{NA} for every player at
#' a position whose replacement line has no value for it.
#'
#' @param replacement A \code{replacement_level} output object produced by
#'   [replacement_level()]. Must carry \code{attr(., "projections")} and
#'   \code{attr(., "config")} as non-NULL attributes. Must NOT have been
#'   produced with \code{multi_pos = "all"}.
#' @param include_raw Logical scalar. Default \code{FALSE}. When \code{TRUE},
#'   include \code{zaa_<cat>} and \code{total_zaa} columns (raw z-scores above
#'   average, before replacement subtraction) in the output. Column order is
#'   \code{zaa_*} first, then \code{zar_*}.
#' @param pitcher_pool Character scalar. One of \code{"combined"} (default),
#'   \code{"split"}, or \code{"none"}. Forwarded unchanged to the internal
#'   [zaa()] call. Controls whether SP and RP share a z-score normalization
#'   pool. Does NOT affect which replacement stat line is used for each role.
#' @param batter_pool Character scalar. One of \code{"positional"} (default)
#'   or \code{"combined"}. Forwarded unchanged to the internal [zaa()] call.
#'   Controls whether batter z-scores are computed within each position or
#'   across all batters together.
#' @param category_weight Named numeric vector of manual multipliers for
#'   \code{total_zar} (and \code{total_zaa}), named by position, e.g.
#'   \code{c(SP = 0.8, RP = 0.8)}, or \code{NULL} (default). See [zaa()].
#' @param weight_method Character scalar. One of \code{"none"} (default),
#'   \code{"linear"}, or \code{"sqrt"}. Scales \code{total_zar} (and
#'   \code{total_zaa}) by category count, as described in [zaa()]. Ignored when
#'   \code{category_weight} is supplied.
#' @param ... Reserved for future use. Forwarded to the internal [zaa()] call.
#'
#' @return A tibble in the shared layout described in [valuation_output]:
#'   `zar_<CAT>` per scored category, then `total_zar`. With
#'   `include_raw = TRUE` the [zaa()] values precede them. Categories of the
#'   other side are `NA`, and `total_zar` skips `NA`s. With `category_weight` or
#'   `weight_method`, `total_zar` is the sum of the `zar_<CAT>` columns times the
#'   player's multiplier; the `zar_<CAT>` columns themselves are not scaled.
#'
#' @section Sign convention:
#' Lower-is-better categories, rate or counting, are negated as in [zaa()]: the
#' config's `inverse_categories` when declared, else [inverse_categories()]. A
#' positive value always means a positive standings contribution. Column names do
#' not encode direction; consumers must respect this convention.
#'
#' @section Rate-stat volume weighting:
#' Replacement-band z-scores for ERA/WHIP-family stats use the band-average
#' IP from \code{replacement$replacement_stats}. Replacement-band z-scores for
#' AVG use the band-average AB. This mirrors the volume-weighting treatment
#' applied by [zaa()] to individual players.
#'
#' @examples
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
#' # proj   <- <data frame of projections>
#' # repl   <- replacement_level(proj, cfg)
#' # result <- zar(repl)
#' # result <- replacement_level(proj, cfg) |> zar()   # pipe-compatible
#'
#' @seealso [zaa()] for the underlying z-score computation;
#'   [replacement_level()] for producing the \code{replacement} input;
#'   [par()] for the SGP-units analog.
#'
#' @family valuation
#'
#' @export
zar <- function(
  replacement,
  include_raw = FALSE,
  pitcher_pool = "combined",
  batter_pool = "positional",
  category_weight = NULL,
  weight_method = "none",
  ...
) {
  # ---------------------------------------------------------------------------
  # Step V1 — include_raw validation (explicit-path only)
  # ---------------------------------------------------------------------------

  if (!missing(include_raw)) {
    tryCatch(
      checkmate::assert_flag(include_raw),
      error = function(e) {
        cli::cli_abort(
          c(
            "{.arg include_raw} must be a logical scalar (TRUE or FALSE).",
            "i" = "You supplied: {.cls {class(include_raw)}}"
          ),
          class = "rotostats_error_invalid_parameter",
          call = rlang::caller_env()
        )
      }
    )
  }

  # ---------------------------------------------------------------------------
  # Step V2 — Attribute extraction (replacement must carry projections + config)
  # ---------------------------------------------------------------------------

  projections <- attr(replacement, "projections")
  config <- attr(replacement, "config")

  if (is.null(projections) || is.null(config)) {
    cli::cli_abort(
      c(
        "The {.arg replacement} object is missing required attributes.",
        "i" = "Use {.fn replacement_level} to build the {.arg replacement} object."
      ),
      class = "rotostats_error_missing_replacement_attrs",
      call = rlang::caller_env()
    )
  }

  # ---------------------------------------------------------------------------
  # Step V3 — multi_pos = "all" guard
  # ---------------------------------------------------------------------------

  if (identical(replacement$params$multi_pos, "all")) {
    cli::cli_abort(
      c(
        "{.fn zar} does not support {.code multi_pos = \"all\"} replacement objects.",
        "i" = paste0(
          "Re-run {.fn replacement_level} with {.code multi_pos = \"best\"} (or ",
          "{.val highest_par}, {.val primary}, or {.val custom})."
        )
      ),
      class = "rotostats_error_multi_pos_all_unsupported",
      call = rlang::caller_env()
    )
  }

  # ---------------------------------------------------------------------------
  # Step V4 — Extract remaining attributes
  # ---------------------------------------------------------------------------

  position_assignments <- attr(replacement, "position_assignments")
  replacement_stats <- replacement$replacement_stats

  # ---------------------------------------------------------------------------
  # Step 1 — Compute within-position z-scores via zaa()
  #
  # Validation of pitcher_pool, batter_pool, weight_method, category_weight,
  # stat_units, column presence, and column types are all delegated to zaa().
  # ---------------------------------------------------------------------------

  zaa_result <- zaa(
    replacement = replacement,
    pitcher_pool = pitcher_pool,
    batter_pool = batter_pool,
    category_weight = category_weight,
    weight_method = weight_method,
    ...
  )

  # ---------------------------------------------------------------------------
  # Step 2 — Extract distribution parameters and compute replacement-band
  #           z-scores per position
  # ---------------------------------------------------------------------------

  distribution <- attr(zaa_result, "distribution")
  batting_categories <- config$batting_categories
  pitcher_categories <- config$pitcher_categories
  categories <- config$categories
  inverse_cats <- .effective_inverse_categories(config)

  # Identify which positions are in replacement_stats
  repl_positions <- unique(replacement_stats$position)

  # Build zar_repl: named list keyed by position, each entry a named numeric
  # vector keyed by category. Cross-side categories (e.g. K for a batter
  # position) stay NA — they are never overwritten — so the per-row
  # subtraction propagates NA into the cross-side cells of zar_matrix.
  zar_repl <- vector("list", length(repl_positions))
  names(zar_repl) <- repl_positions

  for (pos in repl_positions) {
    # Determine the distribution extraction path for this position.
    # Phase 4 schema: distribution is keyed by side first (batter/pitcher),
    # then either flat (cat) for combined pools or nested (pool -> cat) for
    # positional/split pools.
    is_pitcher_pos <- pos %in% c("SP", "RP", "P")
    side_key <- if (is_pitcher_pos) "pitcher" else "batter"
    side_dist <- distribution[[side_key]]

    if (is_pitcher_pos) {
      use_nested <- identical(pitcher_pool, "split")
    } else {
      use_nested <- identical(batter_pool, "positional")
    }

    # Per-side categories: only iterate the side's own scored categories so
    # cross-side cells (e.g. zar_K for a batter row) stay NA.
    side_categories <- if (is_pitcher_pos) {
      pitcher_categories
    } else {
      batting_categories
    }

    side_rate_vols <- .rate_volume_cols(
      toupper(side_categories), side_key,
      attr(replacement, "rate_denominators")
    )

    # Get the replacement stat row for this position (use toupper for safety)
    repl_row <- replacement_stats[
      toupper(replacement_stats$position) == toupper(pos),
      ,
      drop = FALSE
    ]

    repl_z_vec <- stats::setNames(
      rep(NA_real_, length(categories)),
      categories
    )

    for (cat in side_categories) {
      cat_upper <- toupper(cat)

      # Extract distribution entry for this category / pool from the
      # side-keyed schema established by zaa() in Phase 4.
      if (use_nested) {
        dist_entry <- side_dist[[pos]][[cat]]
      } else {
        dist_entry <- side_dist[[cat]]
      }

      # Get the replacement-band stat value (use toupper for column lookup)
      repl_stat_col <- names(repl_row)[toupper(names(repl_row)) == cat_upper]
      if (length(repl_stat_col) == 0L) {
        # Category column absent from replacement_stats for this position
        # (e.g., batter-only stat for a pitcher position) — skip; leave NA
        repl_z_vec[cat] <- NA_real_
        next
      }
      repl_c <- repl_row[[repl_stat_col[1L]]]

      # No replacement value: no baseline, so the category stays NA
      if (is.na(repl_c)) {
        next
      }

      if (
        is.null(dist_entry) ||
          is.null(dist_entry$sd) ||
          is.na(dist_entry$sd) ||
          dist_entry$sd == 0
      ) {
        # SD = 0 or missing: pool is degenerate; replacement z-score = 0
        repl_z_vec[cat] <- 0
        next
      }

      z_raw_repl <- (repl_c - dist_entry$mean) / dist_entry$sd
      if (cat_upper %in% inverse_cats) {
        # Lower is better: negate, matching zaa()
        z_raw_repl <- -z_raw_repl
      }

      vol_col <- unname(side_rate_vols[cat_upper])
      if (!is.na(vol_col)) {
        # ---- Rate stat: volume-weight ----
        repl_vol_col <- names(repl_row)[toupper(names(repl_row)) == vol_col]
        if (length(repl_vol_col) == 0L) {
          # Volume absent for this position row — propagate NA
          repl_z_vec[cat] <- NA_real_
          next
        }
        repl_vol <- repl_row[[repl_vol_col[1L]]]

        z_vol_repl <- z_raw_repl * repl_vol

        if (
          is.null(dist_entry$sd_vol) ||
            is.na(dist_entry$sd_vol) ||
            dist_entry$sd_vol == 0
        ) {
          repl_z_vec[cat] <- if (is.na(z_vol_repl)) NA_real_ else 0
        } else {
          repl_z_vec[cat] <- z_vol_repl / dist_entry$sd_vol
        }
      } else {
        # ---- Counting stat: unweighted z-score ----
        repl_z_vec[cat] <- z_raw_repl
      }
    }

    zar_repl[[pos]] <- repl_z_vec
  }

  # ---------------------------------------------------------------------------
  # Step 3 — Identify each player's valuation position
  # ---------------------------------------------------------------------------

  player_positions <- zaa_result$position

  # ---------------------------------------------------------------------------
  # Step 4 — Subtract replacement-band z-score per player, per category
  #           (vectorized — no row-wise loop over players)
  # ---------------------------------------------------------------------------

  zaa_col_names <- grep("^zaa_", names(zaa_result), value = TRUE)
  n_players <- nrow(zaa_result)

  # Build a per-player replacement z-score matrix (n_players x n_cats)
  # using position_assignments to look up the replacement z-score per position.
  # The vapply below iterates over categories (small), not over players.
  repl_z_matrix <- matrix(NA_real_, nrow = n_players, ncol = length(categories))
  colnames(repl_z_matrix) <- categories

  for (ci in seq_along(categories)) {
    cat <- categories[ci]
    repl_z_matrix[, ci] <- vapply(
      player_positions,
      function(pos) {
        if (is.na(pos) || is.null(zar_repl[[pos]])) {
          return(NA_real_)
        }
        val <- zar_repl[[pos]][cat]
        if (is.null(val) || length(val) == 0L) NA_real_ else val
      },
      numeric(1L)
    )
  }

  # Subtract: zar[i, c] = zaa[i, c] - repl_z[i, c]
  zar_col_names <- sub("^zaa_", "zar_", zaa_col_names)
  zar_matrix <- as.matrix(zaa_result[, zaa_col_names, drop = FALSE]) -
    repl_z_matrix
  colnames(zar_matrix) <- zar_col_names

  # ---------------------------------------------------------------------------
  # Step 5 — Compute total_zar
  #
  # na.rm = TRUE so cross-side NAs (batter categories for pitchers and vice
  # versa) contribute 0 rather than propagating to total_zar. Matches par()'s
  # convention (see R/par.R total_par).
  # ---------------------------------------------------------------------------

  total_zar <- rowSums(zar_matrix, na.rm = TRUE)

  # Weights scale the player and the replacement at their position alike, so
  # the multiplier of total_zaa applies to the difference. NULL without weights.
  multiplier <- attr(zaa_result, "multiplier")
  if (!is.null(multiplier)) {
    total_zar <- total_zar * multiplier
  }

  # ---------------------------------------------------------------------------
  # Step 6 — Assemble output data frame
  # ---------------------------------------------------------------------------

  # zaa() leaves out unassigned players; drop them from the flag too
  assigned <- !is.na(.assigned_positions(
    position_assignments, projections$PLAYER_ID, .is_pitcher_row(projections)
  ))

  .valuation_output(
    source = zaa_result,
    values = c(
      if (include_raw) as.list(zaa_result[c(zaa_col_names, "total_zaa")]),
      .value_columns(zar_matrix, "zar", categories),
      list(total_zar = total_zar)
    ),
    config = config,
    units = "zscore",
    anchor = "replacement",
    player_type = zaa_result$player_type,
    position = player_positions,
    rostered = .rostered_flag(replacement)[assigned]
  )
}
