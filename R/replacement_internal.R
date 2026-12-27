# replacement_internal.R — internal helpers for replacement_level() and
# replacement_from_prices()
#
# Nothing here is exported.  Three mandated shared helpers plus additional
# helpers for band computation, cliff detection, rate-stat ranking, role
# inference, name normalisation, z-score computation, and pool-size delegation.

# ---------------------------------------------------------------------------
# Pitcher-eligibility regex
#
# Matches a POS_ELIGIBILITY string whose tokens include any of
# `SP`, `RP`, or a bare `P` (the get_projections() fallback for FanGraphs
# pitchers, which return no position field). Tokens may be separated by the
# canonical "|" or by "," or "/", so input that has not been through
# .normalize_eligibility() is read the same way. Anchored on the delimiters
# so batter tokens containing the letter "P" (e.g. a hypothetical "1P") do not
# match, and so substrings like "SPA" / "XP" are not false positives.
#
# To tell batter rows from pitcher rows use .player_side() or .is_pitcher_row()
# (R/player-rows.R), which read `player_type` first; this only tests eligibility.
# ---------------------------------------------------------------------------

#' @noRd
PITCHER_ELIG_REGEX <- "(^|[|,/])\\s*(SP|RP|P)\\s*([|,/]|$)"

# ---------------------------------------------------------------------------
# §7.1  Mandated shared helpers
# ---------------------------------------------------------------------------

# format_replacement_output()
# Construct and lightly validate the output list returned by both exported
# functions.  Caller attaches attributes after this returns.
#
# Args:
#   replacement_stats        data.frame (position × stat)
#   positional_adjustments   named numeric vector or NULL
#   cliff_metric             data.frame
#   two_way_players          character vector
#   pool_diagnostics         list
#   method                   character scalar ("boundary_band" | "prices")
#   params                   named list
#
# Returns: named list

#' @noRd
format_replacement_output <- function(
  replacement_stats,
  positional_adjustments,
  cliff_metric,
  two_way_players,
  pool_diagnostics,
  method,
  params
) {
  list(
    replacement_stats = replacement_stats,
    positional_adjustments = positional_adjustments,
    cliff_metric = cliff_metric,
    two_way_players = two_way_players,
    pool_diagnostics = pool_diagnostics,
    method = method,
    params = params
  )
}

# ---------------------------------------------------------------------------

# .abort_not_implemented()
# Abort when replacement_level() is asked for an option that is designed but not
# built. All such options in the call are named at once.
#
# Args:
#   boundary_method, ..., multi_pos  the replacement_level() arguments
#   trim_method          only NULL, the default, works
#   replacement_params   the caller's list; only looked at for entries that are
#                        not built
#   call                 environment the error is reported from

#' @noRd
.abort_not_implemented <- function(
  boundary_method,
  seed_method,
  boundary_rate_method,
  catcher_adjustment_method,
  multi_pos,
  trim_method,
  replacement_params,
  call
) {
  requested <- c(
    if (identical(boundary_method, "playing_time")) {
      "{.code boundary_method = \"playing_time\"}: use {.val head_count}."
    },
    if (identical(seed_method, "historical_priors")) {
      "{.code seed_method = \"historical_priors\"}: use {.val hierarchy}."
    },
    if (identical(boundary_rate_method, "sgp_pool")) {
      "{.code boundary_rate_method = \"sgp_pool\"}: use {.val raw_ip}."
    },
    if (identical(catcher_adjustment_method, "partial_offset")) {
      "{.code catcher_adjustment_method = \"partial_offset\"}: use {.val split_pool}, {.val positional_default} or {.val none}."
    },
    if (identical(multi_pos, "all")) {
      "{.code multi_pos = \"all\"}: use {.val highest_par}, {.val primary} or {.val custom}."
    },
    if (!is.null(trim_method)) {
      "{.arg trim_method}: leave it out."
    },
    if ("calibration_min_n" %in% names(replacement_params)) {
      "{.code replacement_params$calibration_min_n}: leave it out."
    }
  )
  if (length(requested) == 0L) {
    return(invisible())
  }
  cli::cli_abort(
    c(
      "{.fn replacement_level} does not support {cli::qty(length(requested))}{?this option/these options} yet.",
      stats::setNames(requested, rep("x", length(requested)))
    ),
    class = "rotostats_error_not_implemented",
    call = call
  )
}

# ---------------------------------------------------------------------------

# .pitcher_slots_by_role()
# SP and RP slots per team. A single total is split by `split`, rounded to whole
# SP slots, with the rest going to RP. Everything in replacement_level() that
# needs the two numbers uses this.
#
# Args:
#   pitcher_slots  `pitcher_slots` of a league_config: a total, or named SP / RP
#   split          named numeric, share of SP and RP slots
#
# Returns: named vector; `pitcher_slots` itself when it already has names

#' @noRd
.pitcher_slots_by_role <- function(
  pitcher_slots,
  split = default_replacement_params$sp_rp_split_default
) {
  if (!is.null(names(pitcher_slots))) {
    return(pitcher_slots)
  }
  stopifnot(length(pitcher_slots) == 1L)
  n_sp <- as.integer(round(pitcher_slots * split[["SP"]]))
  c(SP = n_sp, RP = as.integer(pitcher_slots) - n_sp)
}

# ---------------------------------------------------------------------------

# compute_positional_adjustments()
# Scarcity premium of each position: how much worse its replacement line is than
# the average replacement line on the same side. Positive always means scarce.
#
# In each category the gap between the two lines is signed so that a worse line
# is positive, put on a common scale, and averaged over the categories the
# position has a value for. The methods differ only in the scale and the average:
#   "fvarz"     standard deviations (`scales`); slot-weighted average line
#   "posblend"  as "fvarz", but `pos_weight` moves the average line from the
#               slot-weighted to the unweighted mean of the positions
#   "dollar"    "fvarz" times the budget per slot on that side
#   "sgp"       standings points
# Batter premiums are then shifted so that they sum to zero over roster slots.
#
# Args:
#   replacement_stats              data.frame with column `position` and stat columns
#   config                         league_config object
#   positional_adjustment_method   character scalar
#   catcher_adjustment_method      character scalar
#   pos_weight                     numeric or NULL
#   sgp_denominators               sgp_denominators object or NULL
#   pass_number                    integer
#   verbose                        logical
#   pitcher_slots                  named SP / RP slots per team
#   units                          list keyed by side ("batter", "pitcher"):
#     rate_vols    named character vector, rate stat -> volume column. A rate gap
#                  counts times the average line's volume
#     scales       named numeric vector, size of one standard deviation: of the
#                  stat, or of rate x volume; NULL for raw units
#     team_volume  named numeric vector, a team's total per volume column; "sgp"
#                  only
#
# Returns: named numeric vector, one element per position, or NULL for "sgp" on
# pass 1. 0 for a position without any value to compare.

#' @noRd
compute_positional_adjustments <- function(
  replacement_stats,
  config,
  positional_adjustment_method,
  catcher_adjustment_method,
  pos_weight = NULL,
  sgp_denominators = NULL,
  pass_number = 1L,
  verbose = FALSE,
  pitcher_slots = .pitcher_slots_by_role(config$pitcher_slots),
  units = list()
) {
  method <- positional_adjustment_method
  if (method == "sgp" && pass_number == 1L) {
    return(NULL)
  }

  # Inform if sgp_denominators supplied but method != "sgp"
  if (!is.null(sgp_denominators) && method != "sgp" && verbose) {
    cli::cli_inform(
      "{.arg sgp_denominators} supplied but {.arg positional_adjustment_method} is {.val {method}}, not {.val sgp}. Denominators unused."
    )
  }

  positions <- replacement_stats$position
  premiums <- stats::setNames(numeric(length(positions)), positions)

  # Premiums of the positions on one side. `slots` is named by position.
  side_premiums <- function(slots, cats, rate_vols, scales, team_volume) {
    lines <- as.matrix(replacement_stats[
      match(names(slots), positions),
      setdiff(names(replacement_stats), "position"),
      drop = FALSE
    ])
    cats <- intersect(toupper(cats), colnames(lines))

    # Average line. A position without a stat doesn't count towards it, instead
    # of pulling it to 0.
    average <- colSums(lines * slots, na.rm = TRUE) /
      colSums((!is.na(lines)) * slots)
    reference <- average
    if (method == "posblend") {
      reference <- pos_weight * colMeans(lines, na.rm = TRUE) +
        (1 - pos_weight) * average
    }

    gaps <- vapply(cats, function(cat) {
      gap <- reference[[cat]] - lines[, cat]
      if (cat %in% .effective_inverse_categories(config)) {
        gap <- -gap
      }
      if (cat %in% names(rate_vols)) {
        volume <- average[[rate_vols[[cat]]]]
        # In SGP a rate gap is the change in the team's rate, as in sgp()
        gap <- gap * if (method == "sgp") {
          volume / (team_volume[[rate_vols[[cat]]]] + volume)
        } else {
          volume
        }
      }
      if (is.null(scales)) gap else gap / scales[[cat]]
    }, numeric(length(slots)))
    dim(gaps) <- c(length(slots), length(cats))

    out <- rowMeans(gaps, na.rm = TRUE)
    out[is.nan(out)] <- 0
    out
  }

  sgp_scales <- if (method == "sgp") {
    stats::setNames(as.numeric(sgp_denominators), names(sgp_denominators))
  }
  slots <- list(
    batter = config$roster_slots[
      intersect(positions, PRIMARY_BATTER_SLOTS)
    ],
    pitcher = if (any(c("SP", "RP") %in% positions)) {
      pitcher_slots[intersect(positions, c("SP", "RP"))]
    }
  )
  cats <- list(
    batter = config$batting_categories,
    pitcher = config$pitcher_categories
  )
  for (side in names(slots)) {
    if (length(slots[[side]]) == 0L) {
      next
    }
    premiums[names(slots[[side]])] <- side_premiums(
      slots[[side]],
      cats[[side]],
      rate_vols = units[[side]]$rate_vols,
      scales = if (method == "sgp") sgp_scales else units[[side]]$scales,
      team_volume = units[[side]]$team_volume
    )
  }

  if (method == "dollar") {
    # One team's budget over one team's slots, so league size cancels out
    per_slot <- config$budget * c(
      batter = config$budget_split / sum(slots$batter),
      pitcher = (1 - config$budget_split) / sum(slots$pitcher)
    )
    for (side in names(slots)) {
      pos <- names(slots[[side]])
      premiums[pos] <- premiums[pos] * per_slot[[side]]
    }
  }

  # Shift batters so that slots x premium sums to zero. With "split_pool"
  # catchers are a separate pool and keep their premium; with "none" theirs is
  # 0. Otherwise they are part of the sum.
  zero_sum <- slots$batter
  if (catcher_adjustment_method %in% c("split_pool", "none")) {
    zero_sum <- zero_sum[names(zero_sum) != "C"]
  }
  if (sum(zero_sum) > 0) {
    pos <- names(zero_sum)
    premiums[pos] <- premiums[pos] - sum(zero_sum * premiums[pos]) / sum(zero_sum)
  }
  if (catcher_adjustment_method == "none" && "C" %in% positions) {
    premiums[["C"]] <- 0
  }

  premiums
}

# ---------------------------------------------------------------------------

# assert_replacement_output_contract()
# Validate the complete output object against the contract.
# Aborts with informative message if any required element is missing or
# mis-typed.
#
# Args:
#   result   named list produced by format_replacement_output()

#' @noRd
assert_replacement_output_contract <- function(result) {
  required_elements <- c(
    "replacement_stats",
    "positional_adjustments",
    "cliff_metric",
    "two_way_players",
    "pool_diagnostics",
    "method",
    "params"
  )
  missing_els <- setdiff(required_elements, names(result))
  if (length(missing_els) > 0L) {
    cli::cli_abort(
      c(
        "Output list is missing required element{?s}: {.val {missing_els}}.",
        "i" = "This is an internal bug in {.fn format_replacement_output}."
      )
    )
  }

  rs <- result$replacement_stats
  if (!is.data.frame(rs)) {
    cli::cli_abort("result$replacement_stats must be a data.frame.")
  }
  if (!"position" %in% names(rs)) {
    cli::cli_abort("result$replacement_stats must contain a 'position' column.")
  }
  if (!"n_band_players" %in% names(rs)) {
    cli::cli_abort(
      "result$replacement_stats must contain an 'n_band_players' column."
    )
  }
  if (!"cliff_detected" %in% names(rs)) {
    cli::cli_abort(
      "result$replacement_stats must contain a 'cliff_detected' column."
    )
  }

  cm <- result$cliff_metric
  if (!is.data.frame(cm)) {
    cli::cli_abort("result$cliff_metric must be a data.frame.")
  }
  cm_required <- c(
    "position",
    "cliff_detected",
    "cliff_location",
    "cliff_magnitude",
    "swingman",
    "n_band_players"
  )
  cm_missing <- setdiff(cm_required, names(cm))
  if (length(cm_missing) > 0L) {
    cli::cli_abort(
      "result$cliff_metric is missing column{?s}: {.val {cm_missing}}."
    )
  }

  params <- result$params
  if (!is.list(params)) {
    cli::cli_abort("result$params must be a list.")
  }
  params_required <- c(
    "converged",
    "iterations",
    "delta",
    "n_teams",
    "roster_slots",
    "band_width",
    "cliff_threshold",
    "sort_by",
    "stat_units",
    "catcher_adjustment_method",
    "method"
  )
  params_missing <- setdiff(params_required, names(params))
  if (length(params_missing) > 0L) {
    cli::cli_abort(
      "result$params is missing key{?s}: {.val {params_missing}}."
    )
  }

  pa <- result$positional_adjustments
  if (!is.null(pa)) {
    if (!is.numeric(pa) || is.null(names(pa))) {
      cli::cli_abort(
        "result$positional_adjustments must be a named numeric vector or NULL."
      )
    }
  }

  su <- attr(result, "stat_units")
  if (!is.null(su)) {
    valid_su <- c("raw_projected", "full_season_normalized")
    if (!su %in% valid_su) {
      cli::cli_abort(
        "attr(result, 'stat_units') must be one of {.val {valid_su}}, not {.val {su}}."
      )
    }
  }

  invisible(result)
}

# ---------------------------------------------------------------------------
# §7.2  Additional internal helpers
# ---------------------------------------------------------------------------

# infer_pitcher_roles()
# Infer SP/RP role for pitcher rows and flag swingmen BEFORE role assignment.
# Swingman = 80 <= IP <= 120 (computed before role classification per spec §5.2).
#
# Args:
#   projections      data.frame (uppercase column names)
#   sp_ip_threshold  numeric
#
# Returns: list(role = character vector, swingman_flag = logical vector)
#   Vectors are length nrow(projections); non-pitchers get role = NA and
#   swingman_flag = FALSE. Without an IP column no one is a swingman and
#   pitchers without an SP or RP token are "RP", as for a missing IP value.

#' @noRd
infer_pitcher_roles <- function(projections, sp_ip_threshold) {
  is_pitcher <- .is_pitcher_row(projections)
  ip <- .column_ci(projections, "IP")
  if (is.null(ip)) {
    ip <- rep(NA_real_, nrow(projections))
  }

  # Swingman flag: computed from IP for every identified pitcher row, BEFORE
  # role assignment (per spec §5.2).
  swingman_flag <- is_pitcher &
    !is.na(ip) &
    ip >= 80 &
    ip <= 120

  if ("ROLE" %in% names(projections)) {
    # Caller provided explicit ROLE column — honor it for pitcher rows.
    role <- as.character(projections$ROLE)
    role[!is_pitcher] <- NA_character_
  } else {
    # Token-aware classification:
    #   - Explicit "SP" anywhere in the eligibility list  -> "SP"
    #   - Explicit "RP" anywhere in the eligibility list  -> "RP" (unless SP
    #     was already matched; SP wins for hybrid "SP|RP" tokens)
    #   - No explicit SP/RP token (e.g. bare "P") -> infer from IP vs. threshold
    elig <- .normalize_eligibility(.column_ci(projections, "POS_ELIGIBILITY"))
    has_sp <- grepl("(^|\\|)SP(\\||$)", elig)
    has_rp <- grepl("(^|\\|)RP(\\||$)", elig)
    has_bare_p <- is_pitcher & !has_sp & !has_rp

    role <- rep(NA_character_, length(is_pitcher))
    role[is_pitcher & has_sp] <- "SP"
    role[is_pitcher & !has_sp & has_rp] <- "RP"
    role[has_bare_p] <- ifelse(
      !is.na(ip[has_bare_p]) & ip[has_bare_p] >= sp_ip_threshold,
      "SP",
      "RP"
    )
  }

  list(role = role, swingman_flag = swingman_flag)
}

# ---------------------------------------------------------------------------

# resolve_seed_pos()
# Resolve a player row's seed position to a label that matches a key in
# `replacement_stats`.
#
# The first listed position that has a slot in this league wins, so a "3B|1B"
# player is a 1B where there is no 3B slot. When none of the listed positions
# has a slot:
#   - a DH goes to the least scarce batter position (most roster slots), so the
#     seed is a key in replacement_stats;
#   - any other row keeps its first position. This covers pitcher rows ("SP",
#     "RP", "P"), whose role is set by the caller.
#
# Args:
#   pos_elig           character scalar ("DH", "DH|OF", "1B|3B", "P", ...)
#   active_batter_pos  character vector of active batter slot names
#   roster_slots       named integer vector from league_config
#
# Returns: character scalar — the resolved seed position.

#' @noRd
resolve_seed_pos <- function(pos_elig, active_batter_pos, roster_slots) {
  parts <- strsplit(pos_elig, "|", fixed = TRUE)[[1]]
  first <- parts[1L]

  active <- intersect(parts, active_batter_pos)
  if (length(active) > 0L) {
    return(active[1L])
  }
  if (!identical(first, "DH")) {
    return(first)
  }

  hit_slots <- roster_slots[names(roster_slots) %in% active_batter_pos]
  if (length(hit_slots) == 0L) {
    return(first)
  }
  names(hit_slots)[which.max(hit_slots)]
}

# ---------------------------------------------------------------------------

# compute_band_indices()
# Compute effective K and band indices for a sorted pool.
#
# Args:
#   n_rostered_pos   integer — total players rostered at this position
#   pool_size        integer — actual number of players in the pool
#   K                integer — requested band half-width
#
# Returns: list(K_eff, b, band_upper, band_lower, B_all)
#   b          = n_rostered_pos (boundary index)
#   band_upper = indices from max(1, b - K_eff) to b (clamped)
#   band_lower = indices from (b + 1) to min(pool_size, b + K_eff) (clamped)
#   B_all      = c(band_upper, band_lower)

#' @noRd
compute_band_indices <- function(n_rostered_pos, pool_size, K) {
  K_eff <- min(K, floor(n_rostered_pos / 4L))
  b <- n_rostered_pos

  upper_start <- max(1L, b - K_eff)
  upper_end <- min(b, pool_size)
  band_upper <- if (upper_start <= upper_end) {
    seq(upper_start, upper_end)
  } else {
    integer(0L)
  }

  lower_start <- b + 1L
  lower_end <- min(pool_size, b + K_eff)
  band_lower <- if (lower_start <= lower_end) {
    seq(lower_start, lower_end)
  } else {
    integer(0L)
  }

  list(
    K_eff = K_eff,
    b = b,
    band_upper = band_upper,
    band_lower = band_lower,
    B_all = c(band_upper, band_lower)
  )
}

# ---------------------------------------------------------------------------

# boundary_band()
# Players averaged into one position's replacement line: the band around the
# roster boundary, cut short where a cliff is detected.
#
# Args:
#   rows         integer row indices of the players at the position
#   score        numeric ranking score, one per projection row
#   n_rostered   integer, players rostered at the position
#   K            integer, requested band half-width
#   cliff_vals   numeric, the stat used for cliff detection, one per projection
#                row, signed so that higher is better; NULL when there is none
#   cliff_args   list of the remaining detect_cliff() arguments
#
# Returns: list(rows, cliff, full_rows): row indices in the band, the
# detect_cliff() result, and the band before truncation
#
# Players are ranked by `score`, not by the cliff stat, so the players below the
# cliff are found by their value. Players without a value stay in the band.

#' @noRd
boundary_band <- function(rows, score, n_rostered, K, cliff_vals, cliff_args) {
  sorted <- rows[order(score[rows], decreasing = TRUE, na.last = TRUE)]
  band <- compute_band_indices(n_rostered, length(sorted), K)
  upper <- sorted[band$band_upper]
  lower <- sorted[band$band_lower]

  lower_vals <- as.numeric(cliff_vals[lower])
  cliff <- do.call(detect_cliff, c(
    list(
      B_lower_values = lower_vals,
      band_all_values = as.numeric(cliff_vals[c(upper, lower)])
    ),
    cliff_args
  ))
  kept <- if (cliff$cliff_detected) {
    first_below <- sort(lower_vals, decreasing = TRUE)[cliff$cliff_location]
    lower[is.na(lower_vals) | lower_vals > first_below]
  } else {
    lower
  }
  list(rows = c(upper, kept), cliff = cliff, full_rows = c(upper, lower))
}

# ---------------------------------------------------------------------------

# detect_cliff()
# Look for a cliff (a large gap between neighbouring values) in the lower half
# of the band for a single stat. Missing values are ignored, and nothing is
# reported when fewer than `cliff_min_n` values are left in the lower half.
#
# Args:
#   B_lower_values            numeric vector, stat values of the players below the
#                             boundary; higher must be better
#   band_all_values           numeric vector, stat values of the entire band: the
#                             upper half ending with the boundary player, then
#                             `B_lower_values`
#   cliff_method              character scalar
#   cliff_threshold           numeric, "mad": smallest gap that counts, in MADs
#                             (stats::mad(), which already includes 1.4826)
#   cliff_gap_ratio_threshold numeric, "gap_ratio" and "fisher_jenks": smallest
#                             gap that counts, as a share of the band's range
#   cliff_min_n               integer, minimum values below the boundary
#
# Returns: list(cliff_detected, cliff_location, cliff_magnitude)
#   cliff_location   with the lower half sorted best to worst, the place of the
#                    first player below the cliff; the better ones are kept.
#                    When several gaps count, the one nearest the best value.
#   cliff_magnitude  size of the gap there, in units of the stat

#' @noRd
detect_cliff <- function(
  B_lower_values,
  band_all_values,
  cliff_method,
  cliff_threshold,
  cliff_gap_ratio_threshold,
  cliff_min_n
) {
  no_cliff <- list(
    cliff_detected = FALSE,
    cliff_location = NA_integer_,
    cliff_magnitude = NA_real_
  )

  n_upper <- length(band_all_values) - length(B_lower_values)
  upper <- band_all_values[seq_len(n_upper)]
  upper <- upper[!is.na(upper)]
  lower <- sort(B_lower_values, decreasing = TRUE) # drops missing values
  band <- c(upper, lower)

  if (length(lower) < max(cliff_min_n, 1L) || diff(range(band)) == 0) {
    return(no_cliff)
  }
  min_range_gap <- cliff_gap_ratio_threshold * diff(range(band))

  if (cliff_method == "fisher_jenks") {
    if (!requireNamespace("classInt", quietly = TRUE)) {
      cli::cli_abort(
        c(
          "{.pkg classInt} is required for {.code cliff_method = \"fisher_jenks\"}.",
          "i" = "Install it with {.code install.packages(\"classInt\")}."
        )
      )
    }
    # classInt warns when there are only two distinct values
    split_point <- suppressWarnings(
      classInt::classIntervals(band, n = 2, style = "fisher")
    )$brks[2]
    # The boundary player, or the next better one who has a value
    boundary <- if (length(upper) > 0L) upper[length(upper)] else lower[1L]
    if (boundary < split_point || all(lower > split_point)) {
      return(no_cliff)
    }
    location <- which(lower < split_point)[1L]
    magnitude <- c(boundary, lower)[location] - lower[location]
    # The best split exists even in a smooth decline
    if (magnitude < min_range_gap) {
      return(no_cliff)
    }
  } else {
    gaps <- -diff(lower)
    min_gap <- if (cliff_method == "mad") {
      # A MAD of 0 (over half the band tied) gives no scale to judge a gap by
      mad_val <- stats::mad(band)
      if (mad_val > 0) cliff_threshold * mad_val else Inf
    } else {
      min_range_gap
    }
    j <- which(gaps > 0 & gaps >= min_gap)[1L]
    if (is.na(j)) {
      return(no_cliff)
    }
    location <- j + 1L
    magnitude <- gaps[j]
  }

  list(
    cliff_detected = TRUE,
    cliff_location = as.integer(location),
    cliff_magnitude = magnitude
  )
}

# ---------------------------------------------------------------------------

# compute_replacement_stat_line()
# Compute the replacement stat line for band players at a single position.
# Counting stats: simple mean.  Rate stats: weighted by their volume column.
# Each stat uses the players who have it (for a rate: the rate and its volume);
# it is NA when nobody in the band does. Gives no warning, because
# reassign_positions() calls it many times; see .warn_missing_band_stats().
#
# Args:
#   band_df      data.frame — rows for band players (projections subset)
#   scored_cats  character vector — category names
#   rate_vols    named character vector — rate stat -> volume column, for the
#                scored rate stats and any unscored components to report
#   aux_cols     character vector — volume columns to report as band means
#
# Returns: named numeric vector of replacement stats

#' @noRd
compute_replacement_stat_line <- function(
  band_df,
  scored_cats,
  rate_vols,
  aux_cols
) {
  stat_cols <- union(scored_cats, names(rate_vols))
  out <- stats::setNames(rep(NA_real_, length(stat_cols)), stat_cols)

  for (cat in stat_cols) {
    if (!cat %in% names(band_df)) {
      next
    }
    vol_col <- unname(rate_vols[cat])
    if (!is.na(vol_col) && vol_col %in% names(band_df)) {
      vol <- band_df[[vol_col]]
      vol[is.na(band_df[[cat]])] <- NA
      vol_sum <- sum(vol, na.rm = TRUE)
      if (vol_sum > 0) {
        out[cat] <- sum(band_df[[cat]] * vol, na.rm = TRUE) / vol_sum
      }
    } else {
      out[cat] <- mean(band_df[[cat]], na.rm = TRUE)
    }
  }

  for (col in setdiff(intersect(aux_cols, names(band_df)), stat_cols)) {
    out[col] <- mean(band_df[[col]], na.rm = TRUE)
  }

  out[is.nan(out)] <- NA_real_ # nobody has the stat
  out
}

# ---------------------------------------------------------------------------

# .warn_missing_band_stats()
# Warn once about stats missing for players averaged into the replacement lines.
# A rate stat of a player without playing time is not missing, and a missing
# volume is reported under its own name only.
#
# Args:
#   projections  data.frame (uppercase column names)
#   band_rows    list keyed by position: projection rows behind each line
#   line_args    list keyed by side ("batter", "pitcher") of the
#                compute_replacement_stat_line() arguments
#   call         environment the warning is reported from

#' @noRd
.warn_missing_band_stats <- function(projections, band_rows, line_args, call) {
  gaps <- list() # stat -> "1 of 7 at RP", ...
  for (pos in names(band_rows)) {
    args <- line_args[[if (pos %in% PITCHER_POSITIONS) "pitcher" else "batter"]]
    if (length(args$scored_cats) == 0L) {
      next
    }
    band <- projections[band_rows[[pos]], , drop = FALSE]
    stats <- unique(c(args$scored_cats, names(args$rate_vols), args$aux_cols))
    for (stat in intersect(stats, names(band))) {
      no_stat <- is.na(band[[stat]])
      vol_col <- unname(args$rate_vols[stat])
      if (!is.na(vol_col) && vol_col %in% names(band)) {
        no_stat <- no_stat & !is.na(band[[vol_col]]) & band[[vol_col]] > 0
      }
      if (any(no_stat)) {
        gaps[[stat]] <- c(
          gaps[[stat]],
          sprintf("%d of %d at %s", sum(no_stat), length(no_stat), pos)
        )
      }
    }
  }
  if (length(gaps) == 0L) {
    return(invisible())
  }
  lines <- sprintf(
    "{.val %s}: %s", names(gaps),
    vapply(gaps, paste, character(1L), collapse = ", ")
  )
  cli::cli_warn(
    c(
      "Some players around replacement level are missing a stat.",
      stats::setNames(lines, rep("*", length(lines))),
      "i" = "Replacement lines skip them. A line is NA where nobody has the stat.",
      "i" = "Use 0 instead of NA if the player is projected for none."
    ),
    class = "rotostats_warning_missing_stat",
    call = call
  )
}

# ---------------------------------------------------------------------------

# rate_contribution()
# Volume-weighted contribution of one rate stat: (rate - baseline) x volume,
# e.g. (ERA - replacement ERA) x IP. The sign is the raw one; callers negate
# lower-is-better categories.
#
# Args:
#   rate       numeric vector, one value per player
#   volume     numeric vector, the stat's volume (IP, AB, ...) per player
#   baseline   numeric vector of replacement rates per player, or NULL on pass 1.
#              Where it is NULL or NA, the pool's volume-weighted mean rate is used
#   in_pool    integer indices of the players in the ranking pool
#
# Returns: numeric vector. 0 for players with no volume (zero or missing); NA
# for players with volume but no rate.

#' @noRd
rate_contribution <- function(rate, volume, baseline, in_pool) {
  volume[is.na(volume)] <- 0
  counted <- in_pool[!is.na(rate[in_pool]) & volume[in_pool] > 0]
  pool_rate <- sum(rate[counted] * volume[counted]) / sum(volume[counted])

  if (is.null(baseline)) {
    baseline <- rep(NA_real_, length(rate))
  }
  baseline[is.na(baseline)] <- pool_rate

  ifelse(volume > 0, (rate - baseline) * volume, 0)
}

# ---------------------------------------------------------------------------

# .weighted_contribution()
# rate_contribution() against the players' own volume-weighted mean rate, for
# comparing players with each other. NA for a player missing the rate or the
# volume. Differences within rounding error are 0, so that equal rates have no
# spread.
#' @noRd
.weighted_contribution <- function(rate, volume) {
  out <- rate_contribution(rate, volume, NULL, seq_along(rate))
  out[abs(out) <= 1e-9 * abs(rate * volume)] <- 0
  out[is.na(rate) | is.na(volume)] <- NA_real_
  out
}

# ---------------------------------------------------------------------------

# Row indices of the ranking pool: the pool_size + K players with the most
# playing time.
#' @noRd
ranking_pool <- function(projections, pool_size, K, order_col) {
  n <- nrow(projections)
  order_vals <- if (order_col %in% names(projections)) {
    projections[[order_col]]
  } else {
    rep(0, n)
  }
  order(order_vals, decreasing = TRUE)[seq_len(min(n, pool_size + K))]
}

# Standard deviation used to scale a category; 1 when it is zero or undefined.
#' @noRd
pool_sd <- function(x) {
  sg <- stats::sd(x, na.rm = TRUE)
  if (is.na(sg) || sg == 0) 1.0 else sg
}

# ---------------------------------------------------------------------------

# category_scales()
# Size of one z-score unit in each category: the ranking pool's standard
# deviation, in stat units for counting stats and in volume-weighted
# contribution for rate stats. Dividing by it lets categories be added up.
# Computed once, against the pool's mean rates, so it is the same on every pass.
#
# Args: as for compute_pool_zscores()
# Returns: named numeric vector, one element per scored category

#' @noRd
category_scales <- function(
  projections,
  pool_size,
  scored_cats,
  K,
  order_col,
  rate_vols
) {
  in_pool <- ranking_pool(projections, pool_size, K, order_col)
  vapply(scored_cats, function(cat) {
    vals <- projections[[cat]]
    if (cat %in% names(rate_vols)) {
      vals <- rate_contribution(
        vals, projections[[rate_vols[[cat]]]], NULL, in_pool
      )
    }
    pool_sd(vals[in_pool])
  }, numeric(1L))
}

# ---------------------------------------------------------------------------

# compute_pool_zscores()
# Compute z-scores within the unified batter or pitcher pool.
#
# Pool is sized to pool_size + K players.  Z-scores are computed within the
# unified pool — not per position — to avoid SD compression at thin positions.
# Counting stats are z-scored as they are, rate stats as volume-weighted
# contributions (see rate_contribution()).
#
# Args:
#   projections   data.frame (uppercase column names)
#   pool_size     integer — n_teams × sum(roster_slots[pos_set])
#   scored_cats   character vector
#   K             integer — band half-width
#   order_col     character — column to order pool by initially
#   inverse_cats  character vector — lower-is-better categories (negated)
#   rate_vols     named character vector — rate stat -> volume column
#   repl_rates    data.frame aligned with the rows of `projections` holding each
#                 player's replacement line, or NULL on pass 1
#   scale_rates   like `repl_rates`: the lines the pool mean and SD are measured
#                 with. Differs from `repl_rates` only in position_scores()
#
# Returns: numeric vector of composite z-scores, length = nrow(projections).
# 0 for every player when no category is scored; NA for a player who has no
# value in any scored category.

#' @noRd
compute_pool_zscores <- function(
  projections,
  pool_size,
  scored_cats,
  K,
  order_col,
  inverse_cats,
  rate_vols,
  repl_rates = NULL,
  scale_rates = repl_rates
) {
  n <- nrow(projections)
  if (length(scored_cats) == 0L) {
    return(rep(0, n))
  }
  in_pool <- ranking_pool(projections, pool_size, K, order_col)

  z_matrix <- matrix(0.0, nrow = n, ncol = length(scored_cats))
  colnames(z_matrix) <- scored_cats

  for (cat in scored_cats) {
    if (!cat %in% names(projections)) {
      next
    }
    all_vals <- scale_vals <- projections[[cat]]
    if (cat %in% names(rate_vols)) {
      volume <- projections[[rate_vols[[cat]]]]
      scale_vals <- rate_contribution(
        all_vals, volume, scale_rates[[cat]], in_pool
      )
      all_vals <- rate_contribution(
        all_vals, volume, repl_rates[[cat]], in_pool
      )
    }

    pool_vals <- scale_vals[in_pool]
    mu <- mean(pool_vals, na.rm = TRUE)
    sg <- pool_sd(pool_vals)

    z <- (all_vals - mu) / sg

    if (cat %in% inverse_cats) {
      z <- -z
    }

    z_matrix[, cat] <- z
  }

  composite <- rowMeans(z_matrix, na.rm = TRUE)
  composite[is.nan(composite)] <- NA_real_
  composite
}

# ---------------------------------------------------------------------------

# position_scores()
# Ranking score of every batter at every position. Rate stats count against the
# replacement rate of the position, so a player's score depends on where they
# are. All scores share the pool means and SDs that `scale_rates` gives, which
# makes a player's score at their own position the one they are ranked with.
#
# Args:
#   projections  data.frame (uppercase column names)
#   lines        data.frame of replacement lines, one row per position
#   scale_rates  as for compute_pool_zscores()
#   ...          its remaining arguments
#
# Returns: numeric matrix, one row per player and one column per row of `lines`

#' @noRd
position_scores <- function(projections, lines, scale_rates, ...) {
  n <- nrow(projections)
  scores <- vapply(seq_len(nrow(lines)), function(k) {
    compute_pool_zscores(
      projections, ...,
      repl_rates = lines[rep(k, n), , drop = FALSE],
      scale_rates = scale_rates
    )
  }, numeric(n))
  matrix(scores, nrow = n)
}

# ---------------------------------------------------------------------------

# normalize_player_name()
# Normalize player names for fuzzy matching:
#   1. NFD decomposition
#   2. Strip combining diacriticals
#   3. Lowercase
#   4. Remove non-alphanumeric, non-space
#   5. Collapse multiple spaces
#
# Args:
#   x   character vector
#
# Returns: character vector of normalised names

#' @noRd
normalize_player_name <- function(x) {
  x <- stringi::stri_trans_nfd(x)
  x <- stringi::stri_replace_all_regex(x, "\\p{Mn}", "")
  x <- tolower(x)
  x <- gsub("[^a-z0-9 ]", "", x)
  x <- trimws(gsub("\\s+", " ", x))
  x
}

# ---------------------------------------------------------------------------

# get_pool_sizes()
# Delegate to pool_sizes() from R/league-config.R.
# Returns list(pitchers, batters).

#' @noRd
get_pool_sizes <- function(config) {
  pool_sizes(config)
}

# ---------------------------------------------------------------------------

# assert_zero_sum()
# Assert that the zero-sum property holds for positional adjustments.
# Violations are internal computation bugs.
#
# Args:
#   scarcity_premium          named numeric vector
#   config                    league_config object
#   catcher_adjustment_method character scalar
#   primary_batter_slots      character vector

#' @noRd
assert_zero_sum <- function(
  scarcity_premium,
  config,
  catcher_adjustment_method,
  primary_batter_slots
) {
  zero_sum_positions <- if (catcher_adjustment_method == "split_pool") {
    setdiff(primary_batter_slots, "C")
  } else {
    primary_batter_slots
  }

  roster_slots <- config$roster_slots
  zero_sum_positions <- intersect(
    zero_sum_positions,
    names(roster_slots[roster_slots > 0])
  )

  if (length(zero_sum_positions) == 0L) {
    return(invisible(NULL))
  }

  prem_vals <- scarcity_premium[zero_sum_positions]
  slot_vals <- as.numeric(roster_slots[zero_sum_positions])

  check_val <- sum(slot_vals * prem_vals, na.rm = TRUE)

  if (abs(check_val) > 1e-6) {
    cli::cli_abort(
      c(
        "Zero-sum assertion failed for positional adjustments.",
        "i" = "sum(roster_slots * scarcity_premium) = {check_val}; must be < 1e-6.",
        "i" = "This is an internal computation bug."
      ),
      class = "rotostats_error_zero_sum_violation",
      call = rlang::caller_env()
    )
  }

  invisible(NULL)
}

# ---------------------------------------------------------------------------

# compute_par_at_pos()
# Composite PAR of players at a candidate position, on a scale that is common to
# all categories: each category's difference from the replacement line is
# divided by `scales`. Rate stats count as (rate - replacement rate) x volume.
#
# Args:
#   player_rows   data.frame (player stats, uppercase cols), one row per player
#   repl_row      one-row data.frame (replacement stats for pos)
#   scored_cats   character vector of categories
#   inverse_cats  character vector — lower-is-better categories
#   rate_vols     named character vector — rate stat -> volume column
#   scales        named numeric vector from category_scales(); NULL for raw units
#
# Returns: numeric vector, one per player (sum of per-category signed
# differences; a category missing for the player or the line adds 0)

#' @noRd
compute_par_at_pos <- function(
  player_rows,
  repl_row,
  scored_cats,
  inverse_cats,
  rate_vols = character(0L),
  scales = NULL
) {
  total <- numeric(nrow(player_rows))
  for (cat in scored_cats) {
    value <- player_rows[[cat]]
    repl <- as.numeric(repl_row[[cat]])
    gain <- if (cat %in% names(rate_vols)) {
      rate_contribution(
        value, player_rows[[rate_vols[[cat]]]], rep(repl, length(value)),
        in_pool = integer(0L)
      )
    } else {
      value - repl
    }
    if (cat %in% inverse_cats) {
      gain <- -gain
    }
    if (!is.null(scales)) {
      gain <- gain / scales[[cat]]
    }
    gain[is.na(gain)] <- 0
    total <- total + gain
  }
  total
}

# ---------------------------------------------------------------------------

# fill_short_positions()
# Move eligible batters to positions that too few players start at.
#
# As few players as possible change position. Filling one position may take a
# chain (a 1B|SS player goes to SS and a 2B|1B player takes their place), so each
# step adds the cheapest chain, from a position with a spare player to a short
# one. That is the successive shortest path algorithm for minimum-cost flow: the
# result has the fewest moves, and a position stays short only when no assignment
# fills them all.
#
# Among equally short solutions, players outside their starting position's roster
# spots go first, best score first, and then those inside, worst score first.
#
# Args:
#   assignments  character vector, starting position of each projection row
#   eligible     list, one per row: active batter positions the row may play
#   score        numeric ranking score, one per row
#   n_rostered   named integer vector, players rostered at each batter position
#
# Returns: list(assignments, moved, short, linked)
#   moved   row indices of the players whose position changed
#   short   named integer vector, players still missing at each position that
#           can't be filled; empty when all are
#   linked  positions where another eligible player would help fill `short`

#' @noRd
fill_short_positions <- function(assignments, eligible, score, n_rostered) {
  positions <- names(n_rostered)
  n_pos <- length(positions)
  outside <- n_pos + 1L # node of the players who are at none of the positions
  start <- match(assignments, positions, nomatch = outside)
  at <- start
  spare <- function() {
    c(tabulate(at, outside)[seq_len(n_pos)] - unname(n_rostered), Inf)
  }

  can_move <- which(lengths(eligible) > 0L)
  if (all(spare() >= 0) || length(can_move) == 0L) {
    short <- pmax(0, -spare()[seq_len(n_pos)])
    names(short) <- positions
    short <- short[short > 0]
    return(list(
      assignments = assignments, moved = integer(0L),
      short = short, linked = names(short)
    ))
  }

  # Cost of having a player away from their start: 1, plus a tie-breaker whose
  # sum over all players stays below 1
  n <- length(assignments)
  place <- stats::ave(-score, start, FUN = function(x) {
    rank(x, ties.method = "first", na.last = TRUE)
  })
  surplus <- place > c(n_rostered, 0)[start]
  preference <- order(order(!surplus, ifelse(surplus, place, -place)))
  away_cost <- 1 + preference / (n * (n + 1))

  can_play <- t(vapply(
    eligible, function(e) positions %in% e, logical(n_pos)
  ))
  dim(can_play) <- c(n, n_pos)

  # Cheapest player to move between each two nodes: `cost` and `who`
  move_table <- function() {
    cost <- matrix(Inf, outside, n_pos)
    who <- matrix(NA_integer_, outside, n_pos)
    for (from in seq_len(outside)) {
      rows <- can_move[at[can_move] == from]
      for (to in setdiff(seq_len(n_pos), from)) {
        i <- rows[can_play[rows, to]]
        if (length(i) > 0L) {
          change <- away_cost[i] * ((start[i] != to) - (start[i] != from))
          cost[from, to] <- min(change)
          who[from, to] <- i[which.min(change)]
        }
      }
    }
    list(cost = cost, who = who)
  }

  repeat {
    room <- spare()
    if (all(room >= 0)) {
      break
    }
    moves <- move_table()

    # Bellman-Ford from every position that can spare a player. Costs can be
    # negative (a player moving back), but there is no negative cycle.
    dist <- ifelse(room > 0, 0, Inf)
    via <- rep(NA_integer_, outside)
    for (round in seq_len(outside)) {
      changed <- FALSE
      for (from in which(is.finite(dist))) {
        for (to in seq_len(n_pos)) {
          d <- dist[from] + moves$cost[from, to]
          if (d < dist[to] - 1e-12) {
            dist[to] <- d
            via[to] <- from
            changed <- TRUE
          }
        }
      }
      if (!changed) {
        break
      }
    }

    reachable <- which(room < 0 & is.finite(dist))
    if (length(reachable) == 0L) {
      break
    }
    to <- reachable[which.min(dist[reachable])]
    while (!is.na(via[to])) {
      from <- via[to]
      at[moves$who[from, to]] <- to
      to <- from
    }
  }

  short <- stats::setNames(pmax(0, -spare()[seq_len(n_pos)]), positions)
  linked <- short > 0
  if (any(linked)) {
    # Walk back over the possible moves into a short position
    feeds <- is.finite(move_table()$cost[seq_len(n_pos), , drop = FALSE])
    repeat {
      more <- linked | rowSums(feeds[, linked, drop = FALSE]) > 0
      if (identical(more, linked)) {
        break
      }
      linked <- more
    }
  }

  moved <- which(at != start)
  assignments[moved] <- positions[at[moved]]
  list(
    assignments = assignments, moved = moved,
    short = short[short > 0], linked = positions[linked]
  )
}

# ---------------------------------------------------------------------------

# reassign_positions()
# Move multi-eligible batters to the position where their PAR is highest.
#
# Players move one at a time, and both replacement lines are updated after each
# move. Every category raises PAR where the replacement line is lower, so moving
# everyone at once would send them all to the same position and back again on the
# next pass.
#
# A moved player is ranked with their score at the new position right away. With
# the score of the old one, the next pass would rank them differently and could
# send them back, forever.
#
# Two or more players can still displace each other in a loop. When the
# assignments return to earlier ones, gains up to the smallest in that loop no
# longer count, so the moves always come to an end.
#
# A player moves only when:
#   - PAR at the new position, with the player counted there, is higher than PAR
#     at the current one; and
#   - the current position still has enough players to fill its roster spots.
#
# Args:
#   assignments   character vector, current position of each projection row
#   eligible      list, one per row: active batter positions the row may play;
#                 rows with fewer than two never move
#   projections   data.frame (uppercase column names)
#   score         numeric ranking score at the current position, one per row
#   n_rostered    named integer vector, players rostered at each batter position
#   par_args      list of scored_cats, inverse_cats, rate_vols and scales for
#                 compute_par_at_pos()
#   K, cliff_vals, cliff_args  as for boundary_band()
#   score_at      numeric matrix from position_scores(), one column per element
#                 of `n_rostered`; NULL when `score` is the same everywhere
#
# Returns: `assignments` with the moves applied

#' @noRd
reassign_positions <- function(
  assignments,
  eligible,
  projections,
  score,
  n_rostered,
  par_args,
  K,
  cliff_vals,
  cliff_args,
  score_at = NULL
) {
  movers <- which(lengths(eligible) > 1L)
  if (length(movers) == 0L) {
    return(assignments)
  }
  stats_needed <- unique(c(par_args$scored_cats, par_args$rate_vols))
  projections <- projections[, stats_needed, drop = FALSE]
  mover_stats <- projections[movers, , drop = FALSE]
  positions <- names(n_rostered)
  if (is.null(score_at)) {
    score_at <- matrix(score, length(score), length(positions))
  }

  # PAR of the given players against the line formed by the players in `rows`
  par_against <- function(players, rows, pos, score) {
    if (length(rows) == 0L) {
      return(rep(-Inf, nrow(players))) # no replacement line to compare with
    }
    band <- boundary_band(
      rows, score, n_rostered[[pos]], K, cliff_vals, cliff_args
    )$rows
    line <- compute_replacement_stat_line(
      projections[band, , drop = FALSE],
      par_args$scored_cats, par_args$rate_vols, character(0L)
    )
    do.call(compute_par_at_pos, c(list(players, as.list(line)), par_args))
  }

  # PAR of each mover (row) at each position (column); -Inf where not eligible
  can_play <- t(vapply(
    eligible[movers], function(e) positions %in% e, logical(length(positions))
  ))
  par_at <- function(pos) {
    out <- par_against(mover_stats, which(assignments %in% pos), pos, score)
    out[!can_play[, match(pos, positions)]] <- -Inf
    out
  }
  par <- vapply(positions, par_at, numeric(length(movers)))
  dim(par) <- c(length(movers), length(positions))

  placement <- function() paste(assignments[movers], collapse = "|")
  seen <- placement() # after each move
  gains <- numeric(0L) # of those moves
  min_gain <- 1e-9

  repeat {
    current <- match(assignments[movers], positions)
    par_now <- par[cbind(seq_along(movers), current)]
    par_now[is.na(current)] <- -Inf
    n_at <- tabulate(match(assignments, positions), length(positions))
    can_leave <- is.na(current) | (n_at > n_rostered)[current]

    gain <- par - par_now
    gain[is.nan(gain) | !can_leave[row(gain)]] <- -Inf # NaN: -Inf at both
    options <- which(gain > 0)
    options <- options[order(gain[options], decreasing = TRUE)]

    moved <- FALSE
    for (opt in options) {
      m <- row(gain)[opt]
      to <- positions[col(gain)[opt]]
      i <- movers[m]
      with_player <- sort(c(which(assignments %in% to), i))
      moved_score <- replace(score, i, score_at[i, col(gain)[opt]])
      par_after <- par_against(
        mover_stats[m, , drop = FALSE], with_player, to, moved_score
      )
      if (par_after - par_now[m] > min_gain) {
        from <- assignments[[i]]
        assignments[[i]] <- to
        score <- moved_score
        for (pos in intersect(c(from, to), positions)) {
          par[, match(pos, positions)] <- par_at(pos)
        }
        gains <- c(gains, par_after - par_now[m])
        loop_start <- match(placement(), seen)
        if (is.na(loop_start)) {
          seen <- c(seen, placement())
        } else {
          min_gain <- min(gains[loop_start:length(gains)]) + 1e-9
          seen <- placement()
          gains <- numeric(0L)
        }
        moved <- TRUE
        break
      }
    }
    if (!moved) {
      break
    }
  }
  assignments
}

# ---------------------------------------------------------------------------

# .overperformance_score()
# How far each $1 player on one side is above the others, for trimming.
#
# Each stat is put in standard deviations of these players, signed so that
# higher is better, and averaged. That average varies more for a player with
# fewer stats, so it is put in standard deviations as well: those of the players
# who have the same stats, averaged over the same stats. A missing stat therefore
# makes a player neither easier nor harder to trim, and with complete data the
# last step changes nothing. Stats without spread are left out.
#
# Args:
#   stats         data.frame of numeric columns, one row per player
#   inverse_cats  character vector, lower-is-better columns
#
# Returns: numeric vector; NA for a player without any stat that varies

#' @noRd
.overperformance_score <- function(stats, inverse_cats) {
  # NA where there is no spread; below 1e-9 of the size is rounding error
  standardize <- function(x, size) {
    sg <- stats::sd(x, na.rm = TRUE)
    if (is.na(sg) || sg <= 1e-9 * size) {
      return(rep(NA_real_, length(x)))
    }
    (x - mean(x, na.rm = TRUE)) / sg
  }

  z <- vapply(names(stats), function(cat) {
    x <- stats[[cat]]
    if (all(is.na(x))) {
      return(rep(NA_real_, length(x)))
    }
    z <- standardize(x, size = max(abs(x), na.rm = TRUE))
    if (cat %in% inverse_cats) -z else z
  }, numeric(nrow(stats)))
  dim(z) <- dim(stats)

  has <- !is.na(z)
  score <- rep(NA_real_, nrow(z))
  for (i in which(!duplicated(has) & rowSums(has) > 0)) {
    cols <- has[i, ]
    peers <- which(rowSums(has[, cols, drop = FALSE]) == sum(cols))
    same_stats <- rowSums(has[peers, , drop = FALSE]) == sum(cols)
    peer_score <- standardize(rowMeans(z[peers, cols, drop = FALSE]), size = 1)
    peer_score[is.na(peer_score)] <- 0 # nothing sets these players apart
    score[peers[same_stats]] <- peer_score[same_stats]
  }
  score
}

# ---------------------------------------------------------------------------

# .within_trim_limit()
# Which $1 players on one side are kept by `trim_method`.
#
# When over half of the scores are tied, the IQR or MAD can be 0, which would
# drop everyone above the tie by any amount. The standard deviation takes its
# place then, scaled to equal it for normal data.
#
# Args:
#   score        numeric vector from .overperformance_score()
#   trim_method  "iqr", "mad" or "kde"
#   side         "batter" or "pitcher", for the error message
#
# Returns: logical vector; TRUE for a missing score

#' @noRd
.within_trim_limit <- function(score, trim_method, side) {
  known <- score[!is.na(score)]
  if (length(known) == 0L) {
    return(rep(TRUE, length(score)))
  }
  sg <- if (length(known) > 1L) stats::sd(known) else 0
  spread_or <- function(spread, fallback) if (spread > 1e-9) spread else fallback

  limit <- switch(
    trim_method,
    iqr = stats::quantile(known, 0.75, names = FALSE) +
      1.5 * spread_or(stats::IQR(known), 2 * stats::qnorm(0.75) * sg),
    mad = stats::median(known) + 3 * spread_or(stats::mad(known), sg),
    kde = kde_trough(known, paste("$1", side))
  )
  is.na(score) | score <= limit + 1e-9 # allow for rounding error in ties
}

# ---------------------------------------------------------------------------

# kde_trough()
# Detect the trough between the genuine $1 players and the overperformers above
# them via KDE: the first one that is
#   - above the median. Overperformers are taken to be the smaller group. A dip
#     further down only sets weak players apart, and cutting there would keep
#     them alone;
#   - at most half as high as the density's peaks on both sides. Shallower dips
#     are noise within one group.
# Aborts with rotostats_error_kde_no_trough if no trough is found.
#
# Args:
#   x     numeric vector without missing values
#   pool  character scalar, the players in `x`, for the error message

#' @noRd
kde_trough <- function(x, pool = "$1 player") {
  no_trough <- function() {
    cli::cli_abort(
      c(
        "No trough detectable in the KDE of the {pool} pool.",
        "i" = "Use {.code trim_method = \"iqr\"} or {.code \"mad\"} instead."
      ),
      class = "rotostats_error_kde_no_trough"
    )
  }
  if (length(x) < 2L) {
    no_trough()
  }
  dens <- stats::density(x, adjust = 0.5)
  y <- dens$y
  x_grid <- dens$x
  n <- length(y)

  # A local minimum: lower than what is on both sides. Between groups that are
  # far apart the density is a flat 0; its middle counts as the minimum then.
  flat <- rle(y)
  level <- flat$values
  k <- length(level)
  is_min <- c(
    FALSE,
    level[2L:(k - 1L)] < level[1L:(k - 2L)] & level[2L:(k - 1L)] < level[3L:k],
    FALSE
  )
  middle <- cumsum(flat$lengths) - flat$lengths %/% 2L
  is_trough <- seq_len(n) %in% middle[is_min]

  lower_peak <- pmin(cummax(y), rev(cummax(rev(y))))
  is_deep <- y <= lower_peak / 2
  trough_x <- x_grid[is_trough & is_deep]
  trough_x <- trough_x[trough_x > stats::median(x) & trough_x < max(x)]

  if (length(trough_x) == 0L) {
    no_trough()
  }

  min(trough_x)
}

# ---------------------------------------------------------------------------
# §  Projection pool partitioning
# ---------------------------------------------------------------------------

#' Split a projections data frame into batter and pitcher subsets
#'
#' @param df A data frame of projections with a `player_type` or
#'   `pos_eligibility` column, read by `.player_side()`.
#'
#' @return A named list with elements `batter` and `pitcher`, each a subset
#'   of `df`.  Two-way players (when identified via `player_type`) appear in
#'   both subsets.
#'
#' @noRd
.partition_projections_by_side <- function(df) {
  stopifnot(is.data.frame(df))

  if (!any(c("PLAYER_TYPE", "POS_ELIGIBILITY") %in% toupper(names(df)))) {
    cli::cli_abort(
      c(
        "Cannot partition projections by side.",
        i = "Need either {.field player_type} or {.field pos_eligibility} column.",
        i = "Columns present: {.val {names(df)}}."
      ),
      class = "rotostats_error_missing_column"
    )
  }
  side <- .player_side(df)
  list(
    batter  = df[side %in% c("batter", "two_way"), , drop = FALSE],
    pitcher = df[side %in% c("pitcher", "two_way"), , drop = FALSE]
  )
}
