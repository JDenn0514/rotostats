# replacement.R — exported functions replacement_level() and
# replacement_from_prices()
#
# Internal helpers live in R/replacement_internal.R.
# Constants live in R/replacement_params.R.

# Suppress R CMD check notes for package-internal symbols that are
# not imported via NAMESPACE (they live in the same package namespace).
utils::globalVariables(c("PRIMARY_BATTER_SLOTS", "pool_sizes", "sgp"))

# ---------------------------------------------------------------------------
# replacement_level()
# ---------------------------------------------------------------------------

#' Per-position replacement-level stat lines
#'
#' @description
#' Computes per-position replacement-level stat lines that serve as the
#' zero-dollar baseline for PAR (Points Above Replacement) — the direct
#' analog of WAR in rotisserie auction valuation.  A player who projects to
#' exactly replacement level at their position has $0 value; positive PAR
#' drives auction dollar values.
#'
#' The roster boundary at each position is the player at rank
#' `n_teams × roster_slots[pos]` in the sorted projection pool.  A symmetric
#' boundary band of ±K players around the boundary smooths cliff effects from
#' individual projection outliers.  Cliff detection can truncate the band at a
#' large talent gap; it does not run with the default settings.  Rankings,
#' position assignments and replacement lines depend on one another, so the
#' calculation is repeated until they settle (see `max_iter` and `tol`).
#'
#' @param projections A data frame with one row per projected player.
#'   Required columns: `player_id`, `player_name`, `pos_eligibility`,
#'   `league`, plus one column per scored category in `config$categories`.  Also
#'   `IP` when pitcher categories are scored, `AB` when a batter rate stat is
#'   scored, and the volume column behind each scored rate stat, such as `PA` for
#'   `OBP` ([rate_stat_denominators()]).  Column names are matched in any letter
#'   case.  `pos_eligibility` is pipe-delimited
#'   (`"C"`, `"1B|3B"`, `"SP|RP"`); commas and slashes are converted to pipes.
#'   The first entry is the primary position.
#'   `league` must be `"AL"` or `"NL"`.  Rows with no league (`NA` or blank),
#'   such as free agents and minor leaguers from
#'   `get_projections(mlb_only = FALSE)`, are dropped with a
#'   `rotostats_warning_missing_league` warning, for every `league_type`.
#'   Optional `player_type` column (`"batter"` / `"pitcher"`, any letter case)
#'   sets the side of a row; without it, rows eligible at SP, RP or P are
#'   pitchers.  A batter row ignores its pitching eligibility and a pitcher row
#'   its batting eligibility.  A single `"two_way"` row is valued as a pitcher
#'   when it has pitching eligibility; use one row per side to value both.
#'   Optional `role` column (`"SP"` / `"RP"`) overrides IP-based inference
#'   for pitcher rows.
#' @param config A `league_config` object from `league_config()`.  Categories in
#'   its `inverse_categories` (else [inverse_categories()]) count as
#'   lower-is-better when players are ranked and assigned positions, and in
#'   positional adjustments.  When `pitcher_slots` is a single number, it is
#'   split into SP and RP slots by `replacement_params$sp_rp_split_default`
#'   (60% SP, rounded to whole slots, and the rest RP: 9 gives 5 SP and 4 RP).
#' @param sort_by Character scalar.  `"zscore"` (default) — composite z-score
#'   across projected stats; or `"sgp"` — total SGP from `sgp()`.  When
#'   `sort_by = "sgp"`, `sgp_denominators` is required.
#' @param sgp_denominators An `sgp_denominators` S3 object from
#'   `sgp_denominators()`.  Required when `sort_by = "sgp"`, and when
#'   `positional_adjustment_method = "sgp"`, where it must cover every scored
#'   category.
#' @param boundary_method Character scalar.  `"head_count"`: the boundary is at
#'   `n_teams × roster_slots[pos]` players.  The only method available.
#' @param seed_method Character scalar.  `"hierarchy"`: on the first pass each
#'   player is at the first listed position that has a slot in the league, unless
#'   `position_assignments` says otherwise.  The only method available.
#' @param positional_adjustment_method Character scalar.
#'   `"fvarz"` (default), `"sgp"`, `"dollar"`, or `"posblend"`.  Controls
#'   how scarcity premiums are computed; see the section on positional
#'   adjustments.  **Does not affect player values or prices**: it only changes
#'   `positional_adjustments` in the result, which no valuation function uses.
#' @param pos_weight Numeric in `[0, 1]` or `NULL`.  Required when
#'   `positional_adjustment_method = "posblend"`.  0 compares positions with
#'   their slot-weighted average, 1 with their unweighted average.
#' @param boundary_rate_method Character scalar.  `"raw_ip"`:
#'   rate stats are ranked by volume-weighted contribution, such as
#'   `(replacement ERA - ERA) * IP` or `(AVG - replacement AVG) * AB`, so a
#'   great rate over a few innings counts for little.  The first pass measures
#'   against the pool's average rate; later passes measure against the first
#'   pass's replacement rate at the player's position.  The only method available.
#' @param cliff_method Character scalar.  `"mad"` (default), `"fisher_jenks"`,
#'   or `"gap_ratio"`.  How a cliff is found; see the section on cliff
#'   detection.
#' @param cliff_gap_ratio_threshold Numeric in `(0, 1)`.  Smallest gap that
#'   counts as a cliff with `cliff_method = "gap_ratio"` or `"fisher_jenks"`, as
#'   a share of the band's range (default `0.375`).
#' @param catcher_adjustment_method Character scalar.  How the catcher's
#'   positional adjustment is treated.  `"split_pool"` (default): catchers are a
#'   separate pool, left out of the shift to a zero sum.
#'   `"positional_default"`: treated like any other batter.  `"none"`: 0.
#'   **Does not affect player values or prices**, for catchers or anyone else:
#'   it only changes `positional_adjustments` in the result, which no valuation
#'   function uses.
#' @param sp_ip_threshold Numeric.  Projected IP from which a pitcher counts as
#'   an SP (default `100`).  Used for pitchers whose eligibility lists neither SP
#'   nor RP, when there is no `role` column.  Overrides
#'   `replacement_params$sp_ip_threshold` when given.
#' @param normalize_to_season Logical.  If `TRUE`, normalize counting stats
#'   and playing time to full-season baselines (batters 600 PA, or 550 AB when
#'   `projections` has no `PA`; SP 200 IP; RP 70 IP).  All counting stats and
#'   volume columns on a line are scaled by the same factor; rate stats do not
#'   change.  Batters need an `AB` or `PA` column.  Only `replacement_stats` is
#'   normalized, not the projections, so the result can't be used with [zaa()],
#'   [zar()], [pvm()] or [par()].  `positional_adjustments` are the same as with
#'   `FALSE`.  Default `FALSE`.
#' @param band_width Integer or `NULL`.  Band half-width K.  Overrides
#'   `replacement_params$band_width_K` when non-NULL.
#' @param cliff_threshold Numeric.  Smallest gap that counts as a cliff with
#'   `cliff_method = "mad"`, in units of the band's [stats::mad()] (default
#'   `1.5`).  Overrides `replacement_params$cliff_threshold` when given.
#' @param rate_denominators Named character vector or `NULL`.  Extends or
#'   overrides the built-in rate-stat denominator lookup (see
#'   [rate_stat_denominators()]), e.g. `c(MyStat = "PA")`.  Letter case does not
#'   matter.  Stored on the result, so [zaa()], [zar()], [pvm()] and [par()]
#'   weight the stat by the same volume column.  Also passed to [sgp()] when
#'   `sort_by = "sgp"`; `league_history` then needs a column for the stat and one
#'   for its volume.
#' @param league_history A `league_history` object from `league_history()`
#'   or `NULL`.  Required when `sort_by = "sgp"`, which passes it to [sgp()].  With
#'   `verbose = TRUE`, also used to warn when the projections' team IP or AB is
#'   far from the league's past seasons, or when names in its `prices` are not in
#'   `projections`.
#' @param trim_method Not available yet; leave it out.
#' @param multi_pos Character scalar.  `"highest_par"` (default), `"primary"`,
#'   or `"custom"`.  Controls multi-eligible position assignment.
#'   `"highest_par"` moves a multi-eligible batter to the position where the
#'   player is worth most over replacement.  Categories are added up in z-score
#'   units, with rate stats weighted by volume, for either `sort_by`.  A move
#'   that would leave a position with too few players for its roster spots is not
#'   made.  When players keep displacing each other, gains too small to end that
#'   are ignored.  See the section on short positions for what happens when too
#'   few players start at a position.  `"primary"` uses the first listed position
#'   that has a slot in the league.
#' @param position_assignments Named character vector (`player_id` → position)
#'   or `NULL` (default).  Starting positions; `multi_pos = "custom"` keeps them
#'   unchanged and `"primary"` ignores them.  Without them, `"custom"` gives the
#'   same positions as `"primary"`.  With `"highest_par"`, a batter with only one
#'   eligible position that has a slot is always assigned to it.
#' @param replacement_params Named list.  Override specific entries of
#'   [default_replacement_params] (e.g., `list(band_width_K = 2L)`).  Any other
#'   name is an error.  Where an entry has its own argument (`band_width`,
#'   `cliff_threshold`, `sp_ip_threshold`, `max_iter`, `tol`), the argument wins
#'   when it is given.
#'   `cycle_history_window` (integer, default 5L): depth of the rolling
#'   assignment-hash history window used to detect assignments that repeat
#'   without settling (cycles of 2 through N passes) in the
#'   `multi_pos = "highest_par"` loop.  Longer cycles run until `max_iter`.
#' @param max_iter Positive integer.  Maximum convergence passes (default `25L`).
#'   Overrides `replacement_params$convergence_max_iter` when given.
#' @param tol Numeric.  Convergence tolerance: the largest change in any
#'   replacement stat between two passes, in units of the stat (default `0.01`).
#'   Overrides `replacement_params$convergence_eps` when given.
#' @param verbose Logical.  If `TRUE`, emit diagnostic messages and
#'   verbose-gated warnings.  Default `FALSE`.
#'
#' @section Not available yet:
#' `boundary_method = "playing_time"`, `seed_method = "historical_priors"`,
#' `boundary_rate_method = "sgp_pool"`, `multi_pos = "all"`,
#' `catcher_adjustment_method = "partial_offset"`, any `trim_method`, and
#' `replacement_params$calibration_min_n` are planned but not implemented.  They
#' stop with an error of class `rotostats_error_not_implemented`.
#'
#' @section Short positions:
#' Too few players may start at a position to fill its roster spots, for example
#' when most shortstops are listed as `"1B|SS"`.  With
#' `multi_pos = "highest_par"`, eligible batters are then moved there before the
#' first pass: as few as possible, and never so that another position is left
#' short.  Players their starting position has no roster spot for go first, best
#' first.  A message lists who moved and where.  Later passes can move them again.
#'
#' If that can't fill every position, the function stops with an error of class
#' `rotostats_error_pool_too_small`.  `multi_pos = "primary"` and `"custom"` don't
#' move anyone, so they stop with it whenever a position has too few players; a
#' position without any player gets an `NA` line instead.
#'
#' @section Missing stats:
#' A replacement line is the average of the players around the roster boundary
#' (the band).  A player whose value is missing (`NA`, `NaN` or infinite) is left
#' out of that stat only, and a rate stat is weighted by the playing time of the
#' players who have the rate.  When nobody in the band has a value, the line is
#' `NA`.  One `rotostats_warning_missing_stat` warning lists the affected stats
#' and positions.  Use 0, not `NA`, for a counting stat the player is projected
#' not to earn, such as a starter's saves.
#'
#' @section Cliff detection:
#' A cliff is a large gap in one stat between players just below the roster
#' boundary.  Players below the gap are left out of the replacement line; players
#' above it, and players missing the stat, stay in.  The stat is HR for batters
#' and ERA for pitchers, or the first category on that side if those are not
#' scored.
#'
#' **Detection does not run with the default settings.**  A position needs at
#' least `replacement_params$cliff_min_n` (4) players below the boundary who have
#' the stat, and the band holds at most
#' `min(band_width, floor(n_teams * slots / 4))` of them.  So it needs
#' `band_width` of 4 or more and at least 16 rostered players at the position
#' (never at a one-slot position in a 12-team league), or a lower `cliff_min_n`.
#' Otherwise the whole band is used and `cliff_detected` is `FALSE`.
#'
#' The methods differ in which gaps count:
#' \describe{
#'   \item{`"mad"`}{A gap of at least `cliff_threshold` times the band's
#'     [stats::mad()], which already includes the 1.4826 factor.  None is
#'     reported when the MAD is 0, that is, when over half the band is tied.}
#'   \item{`"gap_ratio"`}{A gap of at least `cliff_gap_ratio_threshold` times
#'     the band's range.}
#'   \item{`"fisher_jenks"`}{The best split of the band into two groups, if the
#'     boundary player is in the better group and someone below the boundary is
#'     in the worse one.  The gap at the split must also be at least
#'     `cliff_gap_ratio_threshold` times the band's range.}
#' }
#'
#' @section Positional adjustments:
#' A positional adjustment (scarcity premium) says how much worse the replacement
#' player at a position is than the average replacement player on the same side.
#' **Positive always means scarce, with every method**; for a lower-is-better
#' category, a higher replacement value is worse.  The adjustments are
#' informational: [par()], [zar()], [pvm()] and [dollar_values()] do not use them,
#' so `positional_adjustment_method`, `pos_weight` and `catcher_adjustment_method`
#' have no effect on prices.  Position scarcity is still priced, because each
#' player is compared with the replacement line at their own position.
#'
#' Each category's gap is put on a common scale, and the premium is the mean over
#' the categories.  The methods differ in the scale:
#' \describe{
#'   \item{`"fvarz"`}{Standard deviations of the ranking pool.  Rate stats count
#'     as rate times playing time, as when players are ranked.}
#'   \item{`"posblend"`}{As `"fvarz"`, but the average that positions are compared
#'     with depends on `pos_weight`.  It only affects SP, RP and, with
#'     `catcher_adjustment_method = "split_pool"`, C: for the other positions the
#'     shift to a zero sum cancels it.}
#'   \item{`"dollar"`}{The `"fvarz"` premium times the average budget per slot:
#'     a team's batter budget over its batter slots (combo slots such as UTIL not
#'     counted), or its pitcher budget over its pitcher slots.  The number of
#'     teams doesn't matter.}
#'   \item{`"sgp"`}{Standings points, from `sgp_denominators`.  A rate stat counts
#'     by how much it moves the team's rate, as in [sgp()].}
#' }
#' Batter premiums are shifted so that they sum to zero over the roster slots.
#'
#' A category without a replacement value at a position (see the section on
#' missing stats) is left out of that position's mean and of the average the
#' other positions are compared with.  A position without any value gets 0 before
#' the shift.  With `normalize_to_season = TRUE` the adjustments still come from
#' the raw lines: the standard deviations and SGP denominators are in raw units,
#' and less playing time at a position is part of its scarcity.
#'
#' @return A named list with elements:
#'   \describe{
#'     \item{`replacement_stats`}{Tibble with one row per position (positions
#'       with `roster_slots > 0`, plus SP and RP).  Columns: `position`,
#'       one column per scored category, the volume columns behind the scored
#'       rate stats (`IP` for pitcher rows; `AB`, `PA`, `TBF`, `BB` as
#'       needed; see [rate_stat_denominators()]), `OBP` and `SLG` when `OPS`
#'       is scored, `n_band_players`, `cliff_detected`.}
#'     \item{`positional_adjustments`}{Named numeric vector of scarcity
#'       premiums by position; positive means scarce.  `NULL` when
#'       `positional_adjustment_method = "sgp"` and `max_iter = 1`.}
#'     \item{`cliff_metric`}{Tibble with one row per position and columns
#'       `position`, `cliff_detected`, `cliff_location`, `cliff_magnitude`,
#'       `swingman`, `n_band_players`.  With the players below the boundary
#'       sorted best to worst on the cliff stat, `cliff_location` is the place of
#'       the first one below the cliff.  `cliff_magnitude` is the size of the
#'       gap in units of the stat, for every `cliff_method`.}
#'     \item{`two_way_players`}{Character vector of `player_id`s with PAR > 0
#'       in both batter and pitcher roles.}
#'     \item{`pool_diagnostics`}{List with `position_sd_ratio`: a list by
#'       position of within-position SD / global SD per scored category.  SP and
#'       RP each use the pitchers in that role.}
#'     \item{`method`}{`"boundary_band"`.}
#'     \item{`params`}{Named list — convergence info, band/cliff settings,
#'       iteration count, stat_units, `multi_pos`, and `sp_rp_split_default`, the
#'       shares that split a single `pitcher_slots` number into SP and RP.}
#'   }
#'   Attributes: `stat_units`, `config`, `projections`, `position_assignments`
#'   (one per projection row), `rostered` (logical, one per row: inside the
#'   league's roster spots, combo slots included), `converged`, `iterations`,
#'   `delta`, `cycle_detected`, and `rate_denominators` (uppercase) when that
#'   argument was given.
#'
#'   `converged` is `TRUE` only when neither the assignments nor the replacement
#'   lines change any more.  When the assignments repeat, the means and SDs behind
#'   the player ranking are held from then on.  Should they still repeat,
#'   `cycle_detected` is `TRUE`, `converged` is `FALSE`, and a warning of class
#'   `rotostats_warning_assignment_cycle` is given.  The replacement lines,
#'   `position_assignments` and `rostered` always come from the same pass.
#'
#' @seealso `replacement_from_prices()`, `default_replacement_params`,
#'   `rate_stat_denominators()`, `league_config()`, `sgp_denominators()`
#'
#' @examples
#' \dontrun{
#' cfg <- league_config(
#'   n_teams       = 2L,
#'   roster_slots  = c(C = 1L, `1B` = 1L),
#'   pitcher_slots = c(SP = 1L, RP = 1L),
#'   batting_categories = c("HR", "RBI"),
#'   pitcher_categories = character(0L),
#'   budget        = 260L
#' )
#'
#' proj <- data.frame(
#'   player_id       = paste0("p", 1:8),
#'   player_name     = paste0("Player", 1:8),
#'   pos_eligibility = c("C", "C", "C", "1B", "1B", "1B", "SP", "RP"),
#'   team            = rep("TM", 8),
#'   league          = rep("AL", 8),
#'   HR              = c(15, 12, 9, 30, 28, 25, 10, 3),
#'   RBI             = c(50, 45, 40, 90, 88, 85, 35, 15),
#'   IP              = c(NA, NA, NA, NA, NA, NA, 180, 65),
#'   AB              = c(350, 320, 300, 500, 490, 480, NA, NA),
#'   stringsAsFactors = FALSE
#' )
#'
#' result <- replacement_level(proj, cfg)
#' result$replacement_stats
#' }
#'
#' @importFrom stats setNames sd mad density weighted.mean
#' @importFrom utils head tail
#' @export
replacement_level <- function(
  projections,
  config,
  sort_by = "zscore",
  sgp_denominators = NULL,
  boundary_method = "head_count",
  seed_method = "hierarchy",
  positional_adjustment_method = "fvarz",
  pos_weight = NULL,
  boundary_rate_method = "raw_ip",
  cliff_method = "mad",
  cliff_gap_ratio_threshold = 0.375,
  catcher_adjustment_method = "split_pool",
  sp_ip_threshold = 100,
  normalize_to_season = FALSE,
  band_width = NULL,
  cliff_threshold = 1.5,
  rate_denominators = NULL,
  league_history = NULL,
  trim_method = NULL,
  multi_pos = "highest_par",
  position_assignments = NULL,
  replacement_params = list(),
  max_iter = 25L,
  tol = 0.01,
  verbose = FALSE
) {
  call_env <- rlang::caller_env()

  # -------------------------------------------------------------------------
  # §4.1  Input validation
  # -------------------------------------------------------------------------

  checkmate::assert_data_frame(projections, min.rows = 1L)
  checkmate::assert_class(config, "league_config")

  # Before any check of inputs that only these options would need
  .abort_not_implemented(
    boundary_method = boundary_method,
    seed_method = seed_method,
    boundary_rate_method = boundary_rate_method,
    catcher_adjustment_method = catcher_adjustment_method,
    multi_pos = multi_pos,
    trim_method = trim_method,
    replacement_params = replacement_params,
    call = call_env
  )

  checkmate::assert_choice(sort_by, c("zscore", "sgp"))

  if (sort_by == "sgp" && is.null(sgp_denominators)) {
    cli::cli_abort(
      c(
        "{.arg sgp_denominators} is required when {.code sort_by = \"sgp\"}.",
        "i" = "Supply a {.cls sgp_denominators} object from {.fn sgp_denominators}."
      ),
      class = "rotostats_error_missing_sgp_denominators",
      call = call_env
    )
  }

  checkmate::assert_choice(boundary_method, "head_count")
  checkmate::assert_choice(seed_method, "hierarchy")

  checkmate::assert_choice(
    positional_adjustment_method,
    c("fvarz", "sgp", "dollar", "posblend")
  )

  if (positional_adjustment_method == "posblend" && is.null(pos_weight)) {
    cli::cli_abort(
      c(
        "{.arg pos_weight} is required when {.code positional_adjustment_method = \"posblend\"}.",
        "i" = "Provide a numeric value in [0, 1]."
      ),
      class = "rotostats_error_missing_pos_weight",
      call = call_env
    )
  }

  if (positional_adjustment_method == "posblend" && !is.null(pos_weight)) {
    checkmate::assert_number(pos_weight, lower = 0, upper = 1)
  }

  if (positional_adjustment_method == "sgp") {
    denoms <- stats::setNames(
      as.numeric(sgp_denominators), names(sgp_denominators)
    )
    usable <- names(denoms)[is.finite(denoms) & denoms != 0]
    no_denominator <- setdiff(
      toupper(c(config$batting_categories, config$pitcher_categories)), usable
    )
    if (length(no_denominator) > 0L) {
      cli::cli_abort(
        c(
          "{.code positional_adjustment_method = \"sgp\"} needs {.arg sgp_denominators} for every scored category.",
          "x" = "Missing: {.val {no_denominator}}.",
          "i" = "Supply an {.cls sgp_denominators} object from {.fn sgp_denominators}."
        ),
        class = "rotostats_error_missing_sgp_denominators",
        call = call_env
      )
    }
  }

  checkmate::assert_choice(boundary_rate_method, "raw_ip")
  checkmate::assert_choice(cliff_method, c("mad", "fisher_jenks", "gap_ratio"))

  if (cliff_method %in% c("gap_ratio", "fisher_jenks")) {
    checkmate::assert_number(cliff_gap_ratio_threshold, lower = 0, upper = 1)
  }

  checkmate::assert_choice(
    catcher_adjustment_method,
    c("split_pool", "positional_default", "none")
  )

  checkmate::assert_flag(normalize_to_season)

  if (!is.null(rate_denominators)) {
    checkmate::assert_character(rate_denominators, names = "named")
  }

  checkmate::assert_choice(multi_pos, c("highest_par", "primary", "custom"))
  checkmate::assert_flag(verbose)

  # -------------------------------------------------------------------------
  # §5.1  Parameter resolution
  # An argument left at its default gives way to `replacement_params`.
  # -------------------------------------------------------------------------
  params <- .resolve_replacement_params(
    replacement_params,
    given = list(
      band_width = band_width,
      cliff_threshold = if (!missing(cliff_threshold)) cliff_threshold,
      sp_ip_threshold = if (!missing(sp_ip_threshold)) sp_ip_threshold,
      max_iter = if (!missing(max_iter)) max_iter,
      tol = if (!missing(tol)) tol
    ),
    call = call_env
  )
  K <- as.integer(params$band_width_K)
  cliff_thr <- params$cliff_threshold
  sp_ip_threshold <- params$sp_ip_threshold
  max_iter <- params$convergence_max_iter
  tol <- params$convergence_eps

  # -------------------------------------------------------------------------
  # §4.1 steps 27-32: Column validation
  # -------------------------------------------------------------------------

  # Step 27: Normalize column names to uppercase
  names(projections) <- toupper(names(projections))

  if (!is.null(rate_denominators)) {
    rate_denominators <- stats::setNames(
      toupper(rate_denominators), toupper(names(rate_denominators))
    )
  }

  if ("POS_ELIGIBILITY" %in% names(projections)) {
    projections$POS_ELIGIBILITY <- .normalize_eligibility(
      projections$POS_ELIGIBILITY
    )
  }

  # Determine required columns
  batting_cats_upper <- toupper(config$batting_categories)
  pitcher_cats_upper <- toupper(config$pitcher_categories)
  inverse_cats <- .effective_inverse_categories(config)
  cats_upper         <- c(batting_cats_upper, pitcher_cats_upper)

  # Volume column behind each scored rate stat (e.g. ERA -> IP, OBP -> PA)
  batter_rate_vols  <- .rate_volume_cols(
    batting_cats_upper, "batter", rate_denominators
  )
  pitcher_rate_vols <- .rate_volume_cols(
    pitcher_cats_upper, "pitcher", rate_denominators
  )
  projections <- .add_rate_source_cols(projections, cats_upper)

  batter_vol_cols <- unique(c(
    if (length(batter_rate_vols) > 0L) "AB",
    batter_rate_vols
  ))
  pitcher_vol_cols <- unique(c(
    if (length(pitcher_cats_upper) > 0L) "IP",
    pitcher_rate_vols
  ))
  stats_required <- unique(c(cats_upper, pitcher_vol_cols, batter_vol_cols))

  # Unscored components of multi-component stats (OBP/SLG for OPS). Carried on
  # the replacement lines for par(); optional in `projections`.
  .component_vols <- function(cats) {
    comp <- .rate_component_cols(cats)
    comp[
      !names(comp) %in% cats_upper &
        names(comp) %in% names(projections) &
        comp %in% names(projections)
    ]
  }
  batter_comp_vols  <- .component_vols(batting_cats_upper)
  pitcher_comp_vols <- .component_vols(pitcher_cats_upper)
  id_cols_required <- c("PLAYER_ID", "PLAYER_NAME", "POS_ELIGIBILITY", "LEAGUE")

  # Step 29: Check for missing columns
  all_required <- union(id_cols_required, stats_required)
  missing_cols <- setdiff(all_required, names(projections))
  if (length(missing_cols) > 0L) {
    cli::cli_abort(
      c(
        "{.arg projections} is missing required column{?s}: {.val {missing_cols}}.",
        "i" = "Ensure the data frame includes all required columns."
      ),
      class = "rotostats_error_missing_column",
      call = call_env
    )
  }

  if (
    normalize_to_season &&
      length(batting_cats_upper) > 0L &&
      !any(c("AB", "PA") %in% names(projections))
  ) {
    cli::cli_abort(
      c(
        "{.code normalize_to_season = TRUE} needs an {.val AB} or {.val PA} column in {.arg projections}.",
        "i" = "Batter lines are scaled to a full season by their playing time."
      ),
      class = "rotostats_error_missing_column",
      call = call_env
    )
  }

  # Step 30: Type check on category columns
  for (cat in cats_upper) {
    if (cat %in% names(projections) && !is.numeric(projections[[cat]])) {
      cli::cli_abort(
        c(
          "Column {.val {cat}} in {.arg projections} must be numeric, not {.cls {class(projections[[cat]])[1]}}.",
          "i" = "Convert the column to numeric before calling {.fn replacement_level}."
        ),
        class = "rotostats_error_wrong_column_type",
        call = call_env
      )
    }
  }

  # Step 31: league values. Players without a league belong to no AL/NL pool.
  no_league <- is.na(projections$LEAGUE) |
    !nzchar(trimws(projections$LEAGUE))
  if (any(no_league)) {
    if (all(no_league)) {
      cli::cli_abort(
        c(
          "No player in {.arg projections} has a {.field league}.",
          "i" = "Set {.field league} to {.val AL} or {.val NL}."
        ),
        class = "rotostats_error_empty_league_pool",
        call = call_env
      )
    }
    cli::cli_warn(
      c(
        "Dropped {sum(no_league)} player{?s} with no {.field league} from {.arg projections}.",
        "i" = "Set {.field league} to {.val AL} or {.val NL} to keep a player, such as a free agent."
      ),
      class = "rotostats_warning_missing_league",
      call = call_env
    )
    projections <- projections[!no_league, , drop = FALSE]
  }
  checkmate::assert_subset(projections$LEAGUE, c("AL", "NL"))

  # Step 31b: league_type pool filter
  # When config$league_type is "AL" or "NL", restrict the pool to that league.
  # "mixed" keeps both leagues. Filtering here means stored_projections (and
  # therefore attr(result, "projections")) carry the filtered set, so all
  # downstream consumers (zaa, zar, par, pvm) see only the matching league.
  if (config$league_type %in% c("AL", "NL")) {
    keep <- projections$LEAGUE == config$league_type
    if (!any(keep)) {
      cli::cli_abort(
        c(
          "No rows in {.arg projections} have {.code LEAGUE == {.val {config$league_type}}}.",
          "i" = "Check the projection source's league coverage, or set {.code league_type = \"mixed\"} in {.fn league_config}."
        ),
        class = "rotostats_error_empty_league_pool",
        call = call_env
      )
    }
    if (verbose) {
      n_dropped <- sum(!keep)
      if (n_dropped > 0L) {
        cli::cli_inform(
          "Filtered {.arg projections}: dropped {n_dropped} row{?s} not in league {.val {config$league_type}}."
        )
      }
    }
    projections <- projections[keep, , drop = FALSE]
  }

  # -------------------------------------------------------------------------
  # §5.2  SP/RP role inference and swingman flagging
  # -------------------------------------------------------------------------
  role_info <- infer_pitcher_roles(projections, sp_ip_threshold)
  role <- role_info$role
  is_pitcher <- .is_pitcher_row(projections)
  swingman_flag <- role_info$swingman_flag

  # -------------------------------------------------------------------------
  # §5.3  Strip projections attribute for loop
  # -------------------------------------------------------------------------
  stored_projections <- projections

  # From here on a missing stat is always NA, also where it was NaN or infinite.
  # `stored_projections` keeps the caller's values.
  stat_cols_in <- intersect(
    c(stats_required, names(batter_comp_vols), batter_comp_vols,
      names(pitcher_comp_vols), pitcher_comp_vols, "AB", "PA"),
    names(projections)
  )
  for (col in stat_cols_in) {
    if (is.numeric(projections[[col]])) {
      projections[[col]][!is.finite(projections[[col]])] <- NA
    }
  }

  # -------------------------------------------------------------------------
  # §5.12 League history validation (upfront)
  # -------------------------------------------------------------------------
  if (!is.null(league_history)) {
    .validate_league_history_inputs(
      projections = projections,
      league_history = league_history,
      config = config,
      params = params,
      verbose = verbose,
      call_env = call_env
    )
  }

  # -------------------------------------------------------------------------
  # Pool size computation
  # -------------------------------------------------------------------------
  ps <- get_pool_sizes(config)
  pool_size_b <- ps$batters
  pool_size_p <- ps$pitchers

  # Determine positions with slots > 0
  active_batter_pos <- names(config$roster_slots[config$roster_slots > 0])
  active_batter_pos <- intersect(active_batter_pos, PRIMARY_BATTER_SLOTS)

  # SP/RP positions
  pitcher_slots_named <- .pitcher_slots_by_role(
    config$pitcher_slots, params$sp_rp_split_default
  )

  active_pitcher_pos <- names(pitcher_slots_named[pitcher_slots_named > 0])

  all_positions <- c(active_batter_pos, active_pitcher_pos)

  # Pool too small check
  for (pos in active_batter_pos) {
    n_rostered <- config$n_teams * config$roster_slots[pos]
    pool_players <- sum(
      !is_pitcher &
        grepl(paste0("(^|\\|)", pos, "(\\||$)"), projections$POS_ELIGIBILITY)
    )
    if (pool_players < n_rostered) {
      cli::cli_abort(
        c(
          "Position {.val {pos}} has {pool_players} eligible players but requires {n_rostered} rostered.",
          "i" = "Expand the player pool or adjust {.arg config$roster_slots}."
        ),
        class = "rotostats_error_pool_too_small",
        call = call_env
      )
    }
  }

  # -------------------------------------------------------------------------
  # §5.4  Pass 1 seed
  # -------------------------------------------------------------------------
  # Seed: assign each player to a primary position that matches a key in
  # replacement_stats. resolve_seed_pos() handles the DH-only-in-no-DH-
  # league fallback so batter labels always match replacement_stats keys.
  # For pitcher rows, the role inferred by infer_pitcher_roles() ("SP"/
  # "RP") then overrides the seed so that bare-"P" eligibility (the
  # get_projections() fallback for FanGraphs pitchers) is propagated as
  # a valid position label rather than the literal "P".
  primary_pos <- vapply(
    .side_eligibility(projections$POS_ELIGIBILITY, is_pitcher),
    resolve_seed_pos,
    character(1L),
    active_batter_pos = active_batter_pos,
    roster_slots = config$roster_slots,
    USE.NAMES = FALSE
  )
  pitcher_seed <- !is.na(role)
  primary_pos[pitcher_seed] <- role[pitcher_seed]
  seed_assignments <- stats::setNames(primary_pos, projections$PLAYER_ID)

  # Assignments are aligned with the rows of `projections` from here on, so the
  # two rows of a two-way player keep separate positions.
  # "primary" ignores the caller's assignments from pass 1 on, because the rate
  # baseline is taken from pass 1.
  current_assignments <- if (
    is.null(position_assignments) || multi_pos == "primary"
  ) {
    seed_assignments
  } else {
    stats::setNames(
      .assigned_positions(
        position_assignments, projections$PLAYER_ID, is_pitcher
      ),
      projections$PLAYER_ID
    )
  }

  # Active batter positions each batter row may play; empty for pitcher rows
  eligible_pos <- lapply(
    strsplit(projections$POS_ELIGIBILITY, "|", fixed = TRUE),
    intersect, active_batter_pos
  )
  eligible_pos[is_pitcher] <- list(character(0L))

  # A player with one active position has nothing to choose, whatever the caller
  # started with ("custom" keeps the caller's assignments as they are)
  if (multi_pos == "highest_par") {
    one_pos <- lengths(eligible_pos) == 1L
    current_assignments[one_pos] <- unlist(eligible_pos[one_pos])
  }

  # -------------------------------------------------------------------------
  # §5.5  Iteration loop
  # -------------------------------------------------------------------------
  batter_rows <- which(!is_pitcher)
  pitcher_rows_idx <- which(is_pitcher)
  order_col_h <- if ("AB" %in% names(projections)) "AB" else cats_upper[1]
  order_col_p <- "IP"

  # Positions are compared in z-score units, for either `sort_by`
  par_scales <- list(
    batter = category_scales(
      projections[batter_rows, , drop = FALSE],
      pool_size_b, batting_cats_upper, K, order_col_h, batter_rate_vols
    ),
    pitcher = category_scales(
      projections[pitcher_rows_idx, , drop = FALSE],
      pool_size_p, pitcher_cats_upper, K, order_col_p, pitcher_rate_vols
    )
  )

  # Units in which compute_positional_adjustments() compares the lines
  adjustment_units <- list(
    batter = list(rate_vols = batter_rate_vols, scales = par_scales$batter),
    pitcher = list(rate_vols = pitcher_rate_vols, scales = par_scales$pitcher)
  )
  if (positional_adjustment_method == "sgp") {
    for (side in names(adjustment_units)) {
      pool_size <- if (side == "batter") pool_size_b else pool_size_p
      vols <- unique(unname(adjustment_units[[side]]$rate_vols))
      adjustment_units[[side]]$team_volume <- vapply(
        stats::setNames(vols, vols),
        function(col) {
          .team_pool(
            projections[is_pitcher == (side == "pitcher"), , drop = FALSE],
            col, pool_size, config$n_teams
          )$denom_total
        },
        numeric(1L)
      )
    }
  }

  # Stat used for cliff detection on each side
  cliff_cat_h <- if ("HR" %in% batting_cats_upper) "HR" else batting_cats_upper[1L]
  cliff_cat_p <- if ("ERA" %in% pitcher_cats_upper) "ERA" else pitcher_cats_upper[1L]
  # Signed so that higher is better
  cliff_vals <- function(cat) {
    if (!is.na(cat)) {
      projections[[cat]] * if (cat %in% inverse_cats) -1 else 1
    }
  }
  cliff_vals_h <- cliff_vals(cliff_cat_h)
  cliff_vals_p <- cliff_vals(cliff_cat_p)
  cliff_args <- list(
    cliff_method = cliff_method,
    cliff_threshold = cliff_thr,
    cliff_gap_ratio_threshold = cliff_gap_ratio_threshold,
    cliff_min_n = params$cliff_min_n
  )

  # What each side's replacement lines report, as compute_replacement_stat_line()
  # arguments
  line_args <- list(
    batter = list(
      scored_cats = batting_cats_upper,
      rate_vols = c(batter_rate_vols, batter_comp_vols),
      aux_cols = c(batter_vol_cols, batter_comp_vols)
    ),
    pitcher = list(
      scored_cats = pitcher_cats_upper,
      rate_vols = c(pitcher_rate_vols, pitcher_comp_vols),
      aux_cols = c("IP", pitcher_vol_cols, pitcher_comp_vols)
    )
  )

  converged <- FALSE
  cycle_detected <- FALSE
  pass <- 1L
  assignment_hash_history <- character(0L) # rolling window of assignment hashes
  cycle_window <- params$cycle_history_window
  old_repl_stats_vec <- NULL
  delta <- NA_real_
  sgp_result <- NULL
  rate_baseline <- NULL # pass-1 replacement lines, set at the end of pass 1
  score_at <- NULL # batters' ranking scores at each position
  held_rates <- NULL # set when assignments repeat; see "Cycle detection"

  repeat {
    # -----------------------------------------------------------------------
    # A. Sort players into position pools using current assignments
    # -----------------------------------------------------------------------

    # Compute composite z-scores for batters and pitchers
    # Only recompute on pass 1 or when sort_by = "zscore"
    if (pass == 1L || sort_by == "zscore") {
      # Rate stats are ranked against the replacement line at each row's
      # position. Pass 1 has none and uses the pool mean instead.
      repl_rates <- if (!is.null(rate_baseline)) {
        rate_baseline[
          match(current_assignments, rate_baseline$position), ,
          drop = FALSE
        ]
      }

      # Pool means and SDs depend a little on where everyone is, so they are
      # measured again on every pass until `held_rates` holds them
      scale_rates <- if (is.null(held_rates)) repl_rates else held_rates

      z_batters <- compute_pool_zscores(
        projections[batter_rows, , drop = FALSE],
        pool_size_b,
        batting_cats_upper,
        K,
        order_col_h,
        inverse_cats = inverse_cats,
        rate_vols = batter_rate_vols,
        repl_rates = repl_rates[batter_rows, , drop = FALSE],
        scale_rates = scale_rates[batter_rows, , drop = FALSE]
      )
      if (multi_pos == "highest_par" && pass >= 2L) {
        score_at <- matrix(
          NA_real_, nrow(projections), length(active_batter_pos)
        )
        score_at[batter_rows, ] <- position_scores(
          projections[batter_rows, , drop = FALSE],
          lines = rate_baseline[
            match(active_batter_pos, rate_baseline$position), ,
            drop = FALSE
          ],
          scale_rates = scale_rates[batter_rows, , drop = FALSE],
          pool_size = pool_size_b,
          scored_cats = batting_cats_upper,
          K = K,
          order_col = order_col_h,
          inverse_cats = inverse_cats,
          rate_vols = batter_rate_vols
        )
      }
      z_pitchers <- compute_pool_zscores(
        projections[pitcher_rows_idx, , drop = FALSE],
        pool_size_p,
        pitcher_cats_upper,
        K,
        order_col_p,
        inverse_cats = inverse_cats,
        rate_vols = pitcher_rate_vols,
        repl_rates = repl_rates[pitcher_rows_idx, , drop = FALSE]
      )

      # Assign composite scores back (length = all players)
      composite_score <- rep(NA_real_, nrow(projections))
      composite_score[batter_rows] <- z_batters
      composite_score[pitcher_rows_idx] <- z_pitchers
    }

    if (pass >= 2L && sort_by == "sgp") {
      # Step F: Call sgp() internally to get total_sgp. Each row is ranked on
      # one side only, so a "two_way" row must not be scored on both.
      sgp_input <- projections
      sgp_input$PLAYER_TYPE <- ifelse(is_pitcher, "pitcher", "batter")
      sgp_result <- sgp(
        projections = sgp_input,
        denominators = sgp_denominators,
        league_history = league_history,
        league_config = config,
        rate_denominators = rate_denominators
      )
      composite_score <- rep(NA_real_, nrow(projections))
      composite_score[batter_rows] <- sgp_result$total_sgp[batter_rows]
      composite_score[pitcher_rows_idx] <- sgp_result$total_sgp[
        pitcher_rows_idx
      ]
    }

    # The starting positions may leave a position short
    if (pass == 1L && multi_pos == "highest_par") {
      current_assignments[] <- .fill_starting_positions(
        assignments = unname(current_assignments),
        eligible = eligible_pos,
        score = composite_score,
        n_rostered = config$n_teams * config$roster_slots[active_batter_pos],
        player_names = projections$PLAYER_NAME,
        call = call_env
      )
    }

    # -----------------------------------------------------------------------
    # B. Compute replacement stat line per position
    # -----------------------------------------------------------------------
    repl_stats_list <- vector("list", length(all_positions))
    cliff_rows_list <- vector("list", length(all_positions))
    band_rows <- list() # projection rows averaged into each position's line
    names(repl_stats_list) <- all_positions
    names(cliff_rows_list) <- all_positions

    for (pos in all_positions) {
      is_pitcher_pos <- pos %in% c("SP", "RP")

      # Filter pool to players assigned to this position
      if (is_pitcher_pos) {
        # Pitchers assigned to SP or RP based on role (role set by
        # infer_pitcher_roles() — bare "P" was already classified to SP/RP).
        pos_mask <- is_pitcher &
          !is.na(role) &
          role == pos
      } else {
        pos_mask <- current_assignments %in% pos
      }

      pos_indices <- which(pos_mask)

      if (length(pos_indices) == 0L) {
        # No players at this position — create empty row
        empty_stats <- stats::setNames(
          rep(NA_real_, length(cats_upper)),
          cats_upper
        )
        repl_stats_list[[pos]] <- c(
          empty_stats,
          list(
            n_band_players = 0L,
            cliff_detected = FALSE
          )
        )
        cliff_rows_list[[pos]] <- list(
          position = pos,
          cliff_detected = FALSE,
          cliff_location = NA_integer_,
          cliff_magnitude = NA_real_,
          swingman = FALSE,
          n_band_players = 0L
        )
        next
      }

      n_rostered_pos <- if (is_pitcher_pos) {
        config$n_teams * pitcher_slots_named[pos]
      } else {
        config$n_teams * config$roster_slots[pos]
      }

      # Guard: pool must be at least n_rostered_pos
      if (length(pos_indices) < n_rostered_pos) {
        cli::cli_abort(
          if (is_pitcher_pos) {
            c(
              "Position {.val {pos}}: only {length(pos_indices)} eligible players but {n_rostered_pos} need to be rostered.",
              "i" = "Expand the player pool or adjust league configuration."
            )
          } else {
            c(
              "Position {.val {pos}}: only {length(pos_indices)} players are assigned to it but {n_rostered_pos} need to be rostered.",
              "i" = "{.code multi_pos = \"{multi_pos}\"} does not move players. Use {.code multi_pos = \"highest_par\"} to fill the position with eligible players.",
              "i" = "Or assign more players to it with {.code multi_pos = \"custom\"} and {.arg position_assignments}."
            )
          },
          class = "rotostats_error_pool_too_small",
          call = call_env
        )
      }

      # Boundary band, truncated at a cliff
      band <- boundary_band(
        rows = pos_indices,
        score = composite_score,
        n_rostered = n_rostered_pos,
        K = K,
        cliff_vals = if (is_pitcher_pos) cliff_vals_p else cliff_vals_h,
        cliff_args = cliff_args
      )
      B_final <- band$rows
      cliff_result <- band$cliff

      # Check for swingman in band
      has_swingman <- any(swingman_flag[band$full_rows])

      # Verbose: swingman band ERA/WHIP shift check
      if (verbose && has_swingman && is_pitcher_pos) {
        sw_in_band <- swingman_flag[B_final]
        if (
          any(sw_in_band) &&
            "ERA" %in% names(projections) &&
            "IP" %in% names(projections)
        ) {
          era_of <- function(rows) {
            compute_replacement_stat_line(
              projections[rows, , drop = FALSE], "ERA", c(ERA = "IP"),
              character(0L)
            )[["ERA"]]
          }
          if (!all(sw_in_band)) {
            era_w <- era_of(B_final)
            era_wo <- era_of(B_final[!sw_in_band])
            if (!is.na(era_w) && !is.na(era_wo) && abs(era_w - era_wo) > 0.10) {
              cli::cli_inform(
                "Swingman in {pos} band shifts mean ERA by {round(abs(era_w - era_wo), 3)}."
              )
            }
          }
        }
      }

      # Compute replacement stat line for B_final
      band_rows[[pos]] <- B_final
      repl_line <- do.call(compute_replacement_stat_line, c(
        list(band_df = projections[B_final, , drop = FALSE]),
        line_args[[if (is_pitcher_pos) "pitcher" else "batter"]]
      ))

      n_band <- length(B_final)

      repl_stats_list[[pos]] <- c(
        as.list(repl_line),
        list(
          n_band_players = as.integer(n_band),
          cliff_detected = cliff_result$cliff_detected
        )
      )

      cliff_rows_list[[pos]] <- list(
        position = pos,
        cliff_detected = cliff_result$cliff_detected,
        cliff_location = cliff_result$cliff_location,
        cliff_magnitude = cliff_result$cliff_magnitude,
        swingman = has_swingman,
        n_band_players = as.integer(n_band)
      )
    }

    # Determine which aux columns exist across all position rows
    aux_cols_all <- setdiff(
      unique(unlist(lapply(repl_stats_list, names))),
      c(cats_upper, "n_band_players", "cliff_detected")
    )
    aux_cols_all <- c(
      intersect(c("IP", "AB"), aux_cols_all),
      setdiff(aux_cols_all, c("IP", "AB"))
    )

    # Assemble replacement_stats data frame with uniform columns
    repl_stats_df <- do.call(
      rbind,
      lapply(names(repl_stats_list), function(pos) {
        row <- repl_stats_list[[pos]]
        # Build a one-row data.frame with a fixed column set
        # category stats
        vals <- lapply(cats_upper, function(cat) {
          if (cat %in% names(row)) as.numeric(row[[cat]]) else NA_real_
        })
        names(vals) <- cats_upper
        # aux cols
        for (ac in aux_cols_all) {
          vals[[ac]] <- if (ac %in% names(row)) {
            as.numeric(row[[ac]])
          } else {
            NA_real_
          }
        }
        vals[["n_band_players"]] <- as.integer(row[["n_band_players"]])
        vals[["cliff_detected"]] <- as.logical(row[["cliff_detected"]])
        vals[["position"]] <- pos
        # check.names = FALSE keeps names such as "K/9" intact
        as.data.frame(vals, stringsAsFactors = FALSE, check.names = FALSE)
      })
    )

    # Reorder columns: position first, then cats, then IP, AB, n_band, cliff
    stat_cols <- cats_upper
    col_order <- c(
      "position",
      stat_cols,
      aux_cols_all,
      "n_band_players",
      "cliff_detected"
    )
    col_order <- intersect(col_order, names(repl_stats_df))
    repl_stats_df <- repl_stats_df[, col_order, drop = FALSE]
    rownames(repl_stats_df) <- NULL

    # Later passes rank rate stats against the pass-1 lines, not the latest
    # ones: a band is a handful of players, so its ERA moves a lot when one
    # player crosses the boundary, and feeding that back into the ranking makes
    # the loop oscillate. Fixed lines leave the assignments as the only state,
    # which is also what the cycle detection below assumes.
    if (is.null(rate_baseline)) {
      rate_baseline <- repl_stats_df
    }

    # Assemble cliff_metric data frame
    cliff_metric_df <- do.call(
      rbind,
      lapply(cliff_rows_list, function(r) {
        as.data.frame(r, stringsAsFactors = FALSE)
      })
    )
    rownames(cliff_metric_df) <- NULL

    # -----------------------------------------------------------------------
    # C/D. Compute positional adjustments
    # -----------------------------------------------------------------------
    scarcity_premium <- compute_positional_adjustments(
      replacement_stats = repl_stats_df,
      config = config,
      positional_adjustment_method = positional_adjustment_method,
      catcher_adjustment_method = catcher_adjustment_method,
      pos_weight = pos_weight,
      sgp_denominators = sgp_denominators,
      pass_number = pass,
      verbose = verbose,
      pitcher_slots = pitcher_slots_named,
      units = adjustment_units
    )

    # -----------------------------------------------------------------------
    # E. Zero-sum assertion (if adjustments computed)
    # -----------------------------------------------------------------------
    if (!is.null(scarcity_premium)) {
      active_primary_batter_pos <- intersect(
        active_batter_pos,
        PRIMARY_BATTER_SLOTS
      )
      assert_zero_sum(
        scarcity_premium = scarcity_premium,
        config = config,
        catcher_adjustment_method = catcher_adjustment_method,
        primary_batter_slots = active_primary_batter_pos
      )
    }

    # -----------------------------------------------------------------------
    # G. Multi-position reassignment (multi_pos = "highest_par")
    # -----------------------------------------------------------------------
    new_assignments <- current_assignments

    if (multi_pos == "highest_par" && pass >= 2L) {
      new_assignments[] <- reassign_positions(
        assignments = unname(current_assignments),
        eligible = eligible_pos,
        projections = projections,
        score = composite_score,
        n_rostered = config$n_teams * config$roster_slots[active_batter_pos],
        par_args = list(
          scored_cats = batting_cats_upper,
          inverse_cats = inverse_cats,
          rate_vols = batter_rate_vols,
          scales = par_scales$batter
        ),
        K = K,
        cliff_vals = cliff_vals_h,
        cliff_args = cliff_args,
        score_at = score_at
      )
    }
    # "primary" keeps the seed and "custom" the caller's assignments

    # -----------------------------------------------------------------------
    # H. Convergence check
    # -----------------------------------------------------------------------
    # Flatten repl_stats to numeric vector for delta computation
    new_repl_stats_vec <- unlist(
      repl_stats_df[,
        intersect(c(cats_upper, aux_cols_all), names(repl_stats_df)),
        drop = FALSE
      ],
      use.names = FALSE
    )
    new_repl_stats_vec <- as.numeric(new_repl_stats_vec)

    assignments_stable <- identical(new_assignments, current_assignments)

    stats_converged <- !is.null(old_repl_stats_vec) &&
      length(new_repl_stats_vec) == length(old_repl_stats_vec) &&
      max(abs(new_repl_stats_vec - old_repl_stats_vec), na.rm = TRUE) < tol

    if (
      !is.null(old_repl_stats_vec) &&
        length(new_repl_stats_vec) == length(old_repl_stats_vec)
    ) {
      delta <- max(abs(new_repl_stats_vec - old_repl_stats_vec), na.rm = TRUE)
    }

    if (assignments_stable && stats_converged) {
      converged <- TRUE
      break
    }

    # Cycle detection: assignments that changed back to ones used on an earlier
    # pass repeat from there on without ever settling. A canonical hash (sorted
    # by player ID) is compared with those of the last `cycle_window` passes.
    # Unchanged assignments are not a cycle, they only wait for the stats.
    hash_order <- order(names(current_assignments))
    assignment_hash <- function(a) {
      paste(names(a)[hash_order], a[hash_order], collapse = "|")
    }
    assignment_hash_history <- tail(
      c(assignment_hash_history, assignment_hash(current_assignments)),
      cycle_window
    )
    if (
      !assignments_stable &&
        assignment_hash(new_assignments) %in% assignment_hash_history
    ) {
      # The pool means and SDs also change with the assignments. Hold them from
      # the first repeat on, so that the same assignments always give the same
      # scores; only a repeat after that is a cycle. SGP scores never change.
      if (sort_by == "sgp" || !is.null(held_rates)) {
        cycle_detected <- TRUE
        break
      }
      held_rates <- repl_rates
      assignment_hash_history <- character(0L)
    }

    if (pass >= max_iter) {
      break
    }

    old_repl_stats_vec <- new_repl_stats_vec
    current_assignments <- new_assignments
    pass <- pass + 1L
  } # end repeat

  # Convergence warnings (unconditional, not gated by verbose)
  if (cycle_detected) {
    cli::cli_warn(
      c(
        "Position assignments did not settle: they repeat in a cycle.",
        "i" = "Returning the result of pass {pass} with {.code converged = FALSE}.",
        "i" = "A few multi-eligible players are worth about the same at two positions."
      ),
      class = c(
        "rotostats_warning_assignment_cycle",
        "rotostats_warning_convergence_not_reached"
      )
    )
  } else if (!converged) {
    cli::cli_warn(
      c(
        "Convergence not reached after {max_iter} iteration{?s}.",
        "i" = "Returning best-so-far result with {.code converged = FALSE}.",
        "i" = "Consider increasing {.arg max_iter} or loosening {.arg tol}."
      ),
      class = "rotostats_warning_convergence_not_reached"
    )
  }

  # From here on use `current_assignments`, which this pass's replacement lines
  # and scores were computed from. `new_assignments` belong to a pass that was
  # never run, unless the loop converged and the two are the same.

  .warn_missing_band_stats(
    projections = projections,
    band_rows = band_rows,
    line_args = line_args,
    call = call_env
  )

  # -------------------------------------------------------------------------
  # Two-way player computation
  # Before normalizing: projections and lines must be in the same units.
  # -------------------------------------------------------------------------
  two_way_players <- .compute_two_way_players(
    projections = projections,
    repl_stats_df = repl_stats_df,
    current_assignments = current_assignments,
    batting_cats_upper = batting_cats_upper,
    pitcher_cats_upper = pitcher_cats_upper,
    role = role,
    inverse_cats = inverse_cats,
    rate_vols = list(batter = batter_rate_vols, pitcher = pitcher_rate_vols),
    scales = par_scales
  )

  # -------------------------------------------------------------------------
  # normalize_to_season
  # -------------------------------------------------------------------------
  stat_units <- "raw_projected"

  if (normalize_to_season) {
    stat_units <- "full_season_normalized"
    repl_stats_df <- .normalize_repl_stats(
      repl_stats_df,
      projections = projections,
      band_rows = band_rows,
      rate_cats = unlist(lapply(unname(line_args), function(a) names(a$rate_vols)))
    )
  }

  # -------------------------------------------------------------------------
  # Pool diagnostics
  # -------------------------------------------------------------------------
  pool_diagnostics <- .compute_pool_diagnostics(
    projections = projections,
    repl_stats_df = repl_stats_df,
    cats_upper = cats_upper,
    active_batter_pos = active_batter_pos,
    active_pitcher_pos = active_pitcher_pos,
    current_assignments = current_assignments,
    role = role
  )

  # -------------------------------------------------------------------------
  # Construct output
  # -------------------------------------------------------------------------
  params_out <- list(
    converged = converged,
    iterations = pass,
    delta = delta,
    n_teams = config$n_teams,
    roster_slots = config$roster_slots,
    band_width = K,
    cliff_threshold = cliff_thr,
    sort_by = sort_by,
    multi_pos = multi_pos,
    sp_rp_split_default = params$sp_rp_split_default,
    stat_units = stat_units,
    catcher_adjustment_method = catcher_adjustment_method,
    method = "boundary_band"
  )

  result <- format_replacement_output(
    replacement_stats = tibble::as_tibble(repl_stats_df),
    positional_adjustments = scarcity_premium,
    cliff_metric = tibble::as_tibble(cliff_metric_df),
    two_way_players = two_way_players,
    pool_diagnostics = pool_diagnostics,
    method = "boundary_band",
    params = params_out
  )

  # Attach output attributes
  attr(result, "stat_units") <- stat_units
  attr(result, "config") <- config
  attr(result, "projections") <- stored_projections
  attr(result, "position_assignments") <- current_assignments
  attr(result, "rostered") <- .rostered_rows(
    score = composite_score,
    positions = unname(current_assignments),
    eligibility = projections$POS_ELIGIBILITY,
    n_teams = config$n_teams,
    roster_slots = config$roster_slots,
    pitcher_slots = pitcher_slots_named
  )
  attr(result, "converged") <- converged
  attr(result, "cycle_detected") <- cycle_detected
  attr(result, "iterations") <- pass
  attr(result, "delta") <- delta
  # Read by zaa(), zar(), pvm() and par(). NULL sets no attribute.
  attr(result, "rate_denominators") <- rate_denominators

  assert_replacement_output_contract(result)

  result
}

# ---------------------------------------------------------------------------
# replacement_from_prices()
# ---------------------------------------------------------------------------

#' Replacement-level stat lines derived from historical $1 auction prices
#'
#' @description
#' Computes replacement-level stat lines from historical $1 auction data
#' rather than from projections.  Returns the same output schema as
#' `replacement_level()`, but carries no projections, so [par()], [zar()], and
#' [pvm()] do not accept it.
#'
#' The algorithm: filter prices to `price <= 1`, exclude known keepers
#' (via `is_keeper` flag when present, else statistical trimming), and
#' compute the average end-of-season stat line for each position.  Counting
#' stats are simple means; rate stats are weighted by playing time (see the
#' section on rate stats).  No projection
#' pool, no sorting, no band, no cliff detection, no SP/RP inference.
#'
#' Only players eligible at a position with a slot count.  A player counts at
#' every such position on their own side: batters at batter positions,
#' pitchers at `SP`, `RP` and `P`.  A side without scored categories has no
#' players.  Rows without a price are dropped with a message.
#'
#' Most useful as a validation layer on `replacement_level()` output or as
#' the primary method in leagues with 5+ seasons of low-keeper-density
#' auction history.
#'
#' @section Rate stats:
#' As in [replacement_level()], rate stats are weighted by their volume column
#' ([rate_stat_denominators()]: `IP` for ERA and WHIP, `AB` for AVG, `PA` for
#' OBP), so a few terrible innings don't count as much as a full season.
#' Trimming and positional adjustments weight them too.
#'
#' A player with a rate but no volume is left out of that rate.  Where no player
#' at a position has both, because `prices` has no such column, or it is empty or
#' not numeric, the line is the simple mean of the players' rates.  Either case
#' gives a `rotostats_warning_missing_stat` warning.
#'
#' @section Trimming:
#' Batters and pitchers are trimmed separately.  Each scored stat is put in
#' standard deviations of the $1 players on that side, with lower-is-better
#' stats turned around, and averaged into one score per
#' player.  A rate stat counts as its distance from the average rate times playing
#' time, or as it is when the volume column is missing.  `trim_method` then removes
#' players whose score is too high.
#'
#' A player missing a stat is compared with the other players on the stats they
#' do have, and a stat that is the same for everyone is ignored.  Players
#' without any scored stat are never trimmed.  Where the IQR or MAD of the
#' scores is 0, their standard deviation sets the limit instead.
#'
#' @section Lower-is-better stats:
#' Trimming and positional adjustments treat the stats in the
#' `inverse_categories` argument as lower-is-better.  Without it they use the
#' default list, [inverse_categories()], which leaves out L, BS, and walks or home
#' runs allowed under the names BB and HR, so a league that scores those has to
#' pass the argument.  Replacement lines are averages, so direction only affects
#' them through which players are trimmed.
#'
#' @param prices A data frame of historical auction results.  Required columns:
#'   `year`, `player_name`, `price`, `pos_eligibility` (pipe-delimited,
#'   e.g., `"1B|3B"`; commas and slashes are converted), and one numeric column
#'   per scored category.  Optional: `player_id`, `is_keeper` (logical), and
#'   `player_type` (`"batter"` or `"pitcher"`), which otherwise follows from
#'   eligibility.  Add the volume column behind each scored rate stat, such as
#'   `IP` for ERA; without it, that rate is averaged without weighting.  A rate
#'   stat of a player whose volume is 0 counts as missing.
#'   When `player_id` is absent, matching falls back to Unicode-normalized
#'   name matching.
#' @param n_teams Positive integer.  Number of teams in the league.
#' @param roster_slots Named vector of whole numbers.  Roster slots per
#'   position, pitchers included, e.g. `c(C = 1, OF = 3, SP = 6, RP = 3)`.  Use
#'   `P` instead of `SP` and `RP` for slots that any pitcher can fill.
#' @param batting_categories Character vector of scored batter categories.
#'   May be empty (`character(0L)`) for pitcher-only leagues.
#' @param pitcher_categories Character vector of scored pitcher categories.
#'   May be empty (`character(0L)`) for batter-only leagues.
#' @param trim_method Character scalar.  `"iqr"` (default) — remove above
#'   Q3 + 1.5×IQR; `"mad"` — remove above median + 3×MAD; `"kde"` — remove
#'   above the first clear trough past the median in a kernel density estimate
#'   (errors if either side has none).  Ignored when `is_keeper` is present in
#'   `prices`.
#' @param calibration_min_n Positive integer.  Minimum number of $1 players
#'   remaining after trimming, batters and pitchers together.  If fewer remain,
#'   emits `rotostats_warning_calibration_suppressed` and returns `NULL`.
#'   Default `15L`.
#' @param verbose Logical.  If `TRUE`, emit name-match failure warnings.
#'   Default `FALSE`.
#' @param inverse_categories Optional character vector of scored categories where
#'   a lower value is better, in any case.  As in [league_config()], it replaces
#'   the default list ([inverse_categories()]), so include every lower-is-better
#'   category the league scores, e.g. `c("ERA", "WHIP", "L")`.  A name scored for
#'   both batters and pitchers counts as lower-is-better for both.  Names that
#'   aren't scored, and `character(0)`, abort with
#'   `rotostats_error_invalid_inverse_categories`.  `NULL` (default) uses the
#'   default list.
#'
#' @return Same named list schema as `replacement_level()` with
#'   `method = "prices"` in `params`, or `NULL` when calibration is
#'   suppressed.  `attr(result, "projections")` is `NULL`.
#'
#'   Batter positions have `NA` in pitcher categories and the other way round.
#'   A position without any $1 player has `NA` in every category and
#'   `n_band_players = 0`.  A scored stat that some players are missing is
#'   averaged over the others, with `rotostats_warning_missing_stat`.
#'
#' @seealso `replacement_level()`
#'
#' @examples
#' prices_df <- data.frame(
#'   year            = c(2023L, 2023L, 2023L, 2023L),
#'   player_name     = c("Smith J", "Jones M", "Brown K", "White R"),
#'   price           = c(1L, 1L, 1L, 1L),
#'   pos_eligibility = c("1B", "SS", "OF", "C"),
#'   HR              = c(5, 4, 6, 3),
#'   RBI             = c(22, 18, 24, 15),
#'   stringsAsFactors = FALSE
#' )
#'
#' \dontrun{
#' result <- replacement_from_prices(
#'   prices             = prices_df,
#'   n_teams            = 12L,
#'   roster_slots       = c(C = 1L, `1B` = 1L, SS = 1L, OF = 3L),
#'   batting_categories = c("HR", "RBI"),
#'   pitcher_categories = character(0L)
#' )
#' result$replacement_stats
#' }
#'
#' @importFrom stats setNames
#' @export
replacement_from_prices <- function(
  prices,
  n_teams,
  roster_slots,
  batting_categories,
  pitcher_categories,
  trim_method = "iqr",
  calibration_min_n = 15L,
  verbose = FALSE,
  inverse_categories = NULL
) {
  call_env <- rlang::caller_env()

  # -------------------------------------------------------------------------
  # §4.2  Input validation
  # -------------------------------------------------------------------------
  checkmate::assert_data_frame(prices, min.rows = 1L)
  checkmate::assert_int(n_teams, lower = 1L)
  checkmate::assert_integerish(
    roster_slots, names = "named", lower = 0, any.missing = FALSE
  )
  roster_slots <- .as_whole(roster_slots)
  checkmate::assert_character(batting_categories, min.len = 0L)
  checkmate::assert_character(pitcher_categories, min.len = 0L)
  stopifnot(length(batting_categories) + length(pitcher_categories) >= 1L)
  categories <- c(batting_categories, pitcher_categories)

  required_price_cols <- c("year", "player_name", "price", "pos_eligibility")
  missing_price_cols <- setdiff(required_price_cols, names(prices))
  if (length(missing_price_cols) > 0L) {
    cli::cli_abort(
      c(
        "{.arg prices} is missing required column{?s}: {.val {missing_price_cols}}.",
        "i" = "The {.fn replacement_from_prices} function requires: {.val {required_price_cols}}."
      ),
      class = "rotostats_error_missing_column",
      call = call_env
    )
  }

  checkmate::assert_choice(trim_method, c("iqr", "mad", "kde"))
  checkmate::assert_int(calibration_min_n, lower = 1L)
  checkmate::assert_flag(verbose)

  # Normalize column names to uppercase
  names(prices) <- toupper(names(prices))
  prices$POS_ELIGIBILITY <- .normalize_eligibility(prices$POS_ELIGIBILITY)
  cats_upper <- unique(toupper(categories))
  inverse_categories <- validate_inverse_categories(inverse_categories, cats_upper)
  side_cats <- list(
    batter = unique(toupper(batting_categories)),
    pitcher = unique(toupper(pitcher_categories))
  )
  rate_vols <- list(
    batter = .rate_volume_cols(side_cats$batter, "batter"),
    pitcher = .rate_volume_cols(side_cats$pitcher, "pitcher")
  )
  prices <- .add_rate_source_cols(prices, cats_upper)
  for (cat in cats_upper) {
    vals <- prices[[cat]]
    if (!is.numeric(vals) && !all(is.na(vals))) {
      cli::cli_abort(
        "Column {.val {cat}} in {.arg prices} must be numeric, not {.cls {class(vals)[1]}}.",
        class = "rotostats_error_wrong_column_type",
        call = call_env
      )
    }
    # Missing stats are always NA from here on; an absent column is all missing
    vals <- if (is.null(vals)) rep(NA_real_, nrow(prices)) else as.numeric(vals)
    vals[!is.finite(vals)] <- NA
    prices[[cat]] <- vals
  }

  if (verbose && !("PLAYER_ID" %in% names(prices))) {
    raw_names <- prices$PLAYER_NAME
    norm_names <- normalize_player_name(raw_names)

    # For each normalized name, count distinct raw spellings
    # Use split() to group raw spellings by normalized key (vectorized, no loop)
    raw_by_norm <- split(raw_names, norm_names)
    n_distinct_raw <- vapply(
      raw_by_norm,
      function(raws) length(unique(raws)),
      integer(1L)
    )
    collision_keys <- names(n_distinct_raw[n_distinct_raw > 1L])

    if (length(collision_keys) > 0L) {
      n_collisions <- length(collision_keys)
      sample_keys <- head(collision_keys, 3L)

      cli::cli_warn(
        c(
          "{n_collisions} normalized player name{?s} in {.arg prices} correspond to multiple raw spellings.",
          "i" = "Sample normalized key{?s}: {.val {sample_keys}}.",
          "i" = "These entries would be merged under name-based deduplication.",
          "i" = "Supply a {.field player_id} column to use exact identity matching.",
          "i" = "This is a diagnostic warning only \u2014 the stat-line computation is unchanged."
        ),
        class = "rotostats_warning_name_match_failure"
      )
    }
  }

  # -------------------------------------------------------------------------
  # §8 Algorithm
  # -------------------------------------------------------------------------

  # Step 2: Filter to price <= 1
  no_price <- is.na(prices$PRICE)
  if (any(no_price)) {
    cli::cli_inform(
      "Dropped {sum(no_price)} row{?s} without a {.field price} from {.arg prices}."
    )
  }
  dollar_pool <- prices[!no_price & prices$PRICE <= 1, , drop = FALSE]

  # Step 2b: Players who count at a position with a slot, on their own side only
  positions <- names(roster_slots[roster_slots > 0])
  pos_side <- ifelse(positions %in% PITCHER_POSITIONS, "pitcher", "batter")
  is_pitcher <- .is_pitcher_row(dollar_pool)
  eligible <- strsplit(
    .side_eligibility(dollar_pool$POS_ELIGIBILITY, is_pitcher), "|", fixed = TRUE
  )
  plays <- vapply(seq_along(positions), function(j) {
    if (length(side_cats[[pos_side[j]]]) == 0L) {
      rep(FALSE, nrow(dollar_pool))
    } else if (positions[j] == "P") {
      is_pitcher # a P slot takes any pitcher
    } else {
      vapply(eligible, function(e) positions[j] %in% e, logical(1L))
    }
  }, logical(nrow(dollar_pool)))
  dim(plays) <- c(nrow(dollar_pool), length(positions))
  in_use <- rowSums(plays) > 0

  # Step 2c: A rate without playing time (an ERA in 0 IP) is a missing stat
  for (side in names(rate_vols)) {
    on_side <- is_pitcher == (side == "pitcher")
    for (cat in names(rate_vols[[side]])) {
      volume <- dollar_pool[[rate_vols[[side]][[cat]]]]
      if (!is.null(volume)) {
        dollar_pool[[cat]][on_side & volume %in% 0] <- NA
      }
    }
  }
  # Volumes that can't be used as weights are missing
  for (col in intersect(unlist(rate_vols), names(dollar_pool))) {
    volume <- dollar_pool[[col]]
    dollar_pool[[col]] <- if (is.numeric(volume)) {
      replace(as.numeric(volume), !is.finite(volume), NA)
    } else {
      rep(NA_real_, nrow(dollar_pool))
    }
  }
  # The rate stats among `rows` that can be weighted, with their volume columns
  weighted_rates <- function(side, rows) {
    vols <- rate_vols[[side]]
    vols[vapply(names(vols), function(cat) {
      vols[[cat]] %in% names(dollar_pool) &&
        any(!is.na(dollar_pool[[cat]][rows]) & !is.na(dollar_pool[[vols[[cat]]]][rows]))
    }, logical(1L))]
  }
  # Scored stats of the players in `rows`, on a scale where players can be
  # compared: a rate is its volume-weighted contribution where it can be weighted
  comparable_stats <- function(side, rows) {
    vols <- weighted_rates(side, rows)
    stats <- dollar_pool[rows, side_cats[[side]], drop = FALSE]
    stats[names(vols)] <- lapply(names(vols), function(cat) {
      .weighted_contribution(stats[[cat]], dollar_pool[[vols[[cat]]]][rows])
    })
    stats
  }

  # Step 3: Exclude keepers or apply trim_method to each side
  keep <- in_use
  if ("IS_KEEPER" %in% names(dollar_pool)) {
    keep <- keep & !dollar_pool$IS_KEEPER %in% TRUE
  } else {
    for (side in names(side_cats)) {
      rows <- which(in_use & is_pitcher == (side == "pitcher"))
      if (length(rows) == 0L) {
        next
      }
      score <- .overperformance_score(
        comparable_stats(side, rows),
        .effective_inverse_categories(list(inverse_categories = inverse_categories))
      )
      keep[rows] <- .within_trim_limit(score, trim_method, side)
    }
  }
  dollar_pool <- dollar_pool[keep, , drop = FALSE]
  is_pitcher <- is_pitcher[keep]
  plays <- plays[keep, , drop = FALSE]

  # Step 4: Calibration suppression guard
  if (nrow(dollar_pool) < calibration_min_n) {
    cli::cli_warn(
      c(
        "Calibration pool has only {nrow(dollar_pool)} player{?s} after trimming (minimum: {calibration_min_n}).",
        "i" = "Suppressing calibration.  Returning {.code NULL}.",
        "i" = "Consider lowering {.arg calibration_min_n} or supplying more historical seasons."
      ),
      class = "rotostats_warning_calibration_suppressed"
    )
    return(NULL)
  }

  # Step 5: Per-position mean stat line, with rates weighted by playing time.
  # Categories of the other side stay NA.
  pos_rows <- stats::setNames(
    lapply(seq_along(positions), function(j) which(plays[, j])), positions
  )
  side_rows <- list(batter = which(!is_pitcher), pitcher = which(is_pitcher))
  side_vols <- lapply(stats::setNames(nm = names(side_rows)), function(side) {
    weighted_rates(side, side_rows[[side]])
  })
  .warn_missing_band_stats(
    dollar_pool,
    band_rows = pos_rows,
    line_args = lapply(stats::setNames(nm = names(side_rows)), function(side) {
      list(
        scored_cats = side_cats[[side]], rate_vols = side_vols[[side]],
        aux_cols = unname(side_vols[[side]])
      )
    }),
    call = call_env
  )

  n_players <- lengths(pos_rows, use.names = FALSE)
  repl_stats_df <- data.frame(position = positions)
  repl_stats_df[cats_upper] <- NA_real_
  # The same lines with the mean volumes, for the positional adjustments
  lines_with_volume <- repl_stats_df
  unweighted <- list() # rate -> positions where it had to be a simple mean
  for (j in seq_along(positions)) {
    side <- pos_side[j]
    cats <- side_cats[[side]]
    vols <- weighted_rates(side, pos_rows[[j]])
    line <- compute_replacement_stat_line(
      dollar_pool[pos_rows[[j]], , drop = FALSE],
      cats,
      rate_vols = vols,
      aux_cols = unname(side_vols[[side]])
    )
    repl_stats_df[j, cats] <- as.list(line[cats])
    lines_with_volume[j, names(line)] <- as.list(line)
    for (cat in setdiff(names(rate_vols[[side]]), names(vols))) {
      if (!is.na(line[[cat]])) {
        label <- paste0("{.val ", cat, "} (no {.field ", rate_vols[[side]][[cat]], "})")
        unweighted[[label]] <- c(unweighted[[label]], positions[j])
      }
    }
  }
  if (length(unweighted) > 0L) {
    cli::cli_warn(
      c(
        "Some rate stats could not be weighted by playing time.",
        stats::setNames(
          paste0(
            names(unweighted), " at ",
            vapply(unweighted, paste, character(1L), collapse = ", ")
          ),
          rep("*", length(unweighted))
        ),
        "i" = "Their lines are simple means, so a few innings or at-bats count as much as a full season.",
        "i" = "Add the volume column to {.arg prices} to weight them."
      ),
      class = "rotostats_warning_missing_stat",
      call = call_env
    )
  }
  repl_stats_df$n_band_players <- n_players
  repl_stats_df$cliff_detected <- FALSE

  cliff_metric_df <- data.frame(
    position = positions,
    cliff_detected = FALSE,
    cliff_location = NA_integer_,
    cliff_magnitude = NA_real_,
    swingman = FALSE,
    n_band_players = n_players
  )

  # Step 6: Compute positional adjustments (minimal config-like object)
  # Build a minimal config substitute for compute_positional_adjustments
  fake_config <- list(
    n_teams = as.integer(n_teams),
    roster_slots = roster_slots[!names(roster_slots) %in% PITCHER_POSITIONS],
    pitcher_slots = roster_slots[names(roster_slots) %in% PITCHER_POSITIONS],
    budget = 260L,
    budget_split = 0.67,
    batting_categories = batting_categories,
    pitcher_categories = pitcher_categories
  )
  fake_config$inverse_categories <- inverse_categories # NULL adds no field
  class(fake_config) <- c("league_config", "list")

  # Categories are compared in standard deviations of the $1 players on each side
  adjustment_units <- lapply(stats::setNames(nm = names(side_rows)), function(side) {
    list(
      rate_vols = side_vols[[side]],
      scales = vapply(
        comparable_stats(side, side_rows[[side]]), pool_sd, numeric(1L)
      )
    )
  })

  scarcity_premium <- compute_positional_adjustments(
    replacement_stats = lines_with_volume,
    config = fake_config,
    positional_adjustment_method = "fvarz",
    catcher_adjustment_method = "split_pool",
    pos_weight = NULL,
    sgp_denominators = NULL,
    pass_number = 1L,
    verbose = verbose,
    units = adjustment_units
  )

  # Params
  params_out <- list(
    converged = TRUE,
    iterations = 1L,
    delta = 0.0,
    n_teams = as.integer(n_teams),
    roster_slots = roster_slots,
    band_width = NA_integer_,
    cliff_threshold = NA_real_,
    sort_by = NA_character_,
    stat_units = "raw_projected",
    catcher_adjustment_method = "split_pool",
    method = "prices"
  )

  # Step 7: Construct output
  result <- format_replacement_output(
    replacement_stats = tibble::as_tibble(repl_stats_df),
    positional_adjustments = scarcity_premium,
    cliff_metric = tibble::as_tibble(cliff_metric_df),
    two_way_players = character(0L),
    pool_diagnostics = list(position_sd_ratio = NULL),
    method = "prices",
    params = params_out
  )

  # Step 9: Attach attributes
  attr(result, "stat_units") <- "raw_projected"
  attr(result, "config") <- fake_config
  attr(result, "projections") <- NULL
  attr(result, "position_assignments") <- NULL
  attr(result, "converged") <- TRUE
  attr(result, "iterations") <- 1L
  attr(result, "delta") <- 0.0

  # Step 8: Validate contract
  assert_replacement_output_contract(result)

  result
}

# ---------------------------------------------------------------------------
# Private helpers used only by replacement_level()
# ---------------------------------------------------------------------------

# Fill starting positions that too few players start at, say who moved, and abort
# when that is not possible. Arguments as for fill_short_positions().
#' @noRd
.fill_starting_positions <- function(
  assignments,
  eligible,
  score,
  n_rostered,
  player_names,
  call
) {
  filled <- fill_short_positions(assignments, eligible, score, n_rostered)

  if (length(filled$short) > 0L) {
    missing <- paste0(names(filled$short), " (", filled$short, " short)")
    linked <- cli::cli_vec(filled$linked, list("vec-sep2" = " or ", "vec-last" = ", or "))
    cli::cli_abort(
      c(
        "Too few eligible players to fill every batter position.",
        "x" = "Still short after moving players who can play elsewhere: {missing}.",
        "i" = "Add {sum(filled$short)} more player{?s} eligible at {linked}, or lower {.arg n_teams} or {.arg roster_slots} in {.fn league_config}."
      ),
      class = "rotostats_error_pool_too_small",
      call = call
    )
  }

  moved <- filled$moved
  if (length(moved) > 0L) {
    from <- assignments[moved]
    to <- filled$assignments[moved]
    who <- paste0(
      player_names[moved],
      ifelse(is.na(from), " (had no position)", paste0(" (from ", from, ")"))
    )
    lines <- vapply(intersect(names(n_rostered), to), function(pos) {
      paste0(pos, ": ", paste(who[to == pos], collapse = ", "))
    }, character(1L))
    # Player names are data: a brace in one must not be evaluated
    lines <- gsub("}", "}}", gsub("{", "{{", lines, fixed = TRUE), fixed = TRUE)
    cli::cli_inform(
      c(
        "Moved {length(moved)} player{?s} to fill starting positions that were short.",
        stats::setNames(lines, rep("*", length(lines))),
        "i" = "Later passes can move them again. See {.code attr(result, \"position_assignments\")} for final positions."
      )
    )
  }
  filled$assignments
}

#' @noRd
.validate_league_history_inputs <- function(
  projections,
  league_history,
  config,
  params,
  verbose,
  call_env
) {
  # Prices are only checked for columns and, when verbose, unmatched names
  if (!is.null(league_history$prices)) {
    prices_df <- league_history$prices
    names(prices_df) <- toupper(names(prices_df))

    # Missing required columns
    req_cols <- c("YEAR", "PLAYER_NAME", "PRICE")
    miss_cols <- setdiff(req_cols, names(prices_df))
    if (length(miss_cols) > 0L) {
      cli::cli_abort(
        "league_history$prices is missing column{?s}: {.val {miss_cols}}.",
        class = "rotostats_error_missing_column",
        call = call_env
      )
    }

    if (verbose) {
      norm_prices_names <- normalize_player_name(prices_df$PLAYER_NAME)
      norm_proj_names <- normalize_player_name(projections$PLAYER_NAME)
      unmatched_names <- setdiff(norm_prices_names, norm_proj_names)

      if (length(unmatched_names) > 0L) {
        n_unmatched <- length(unmatched_names)
        sample_names <- head(unmatched_names, 3L)

        cli::cli_warn(
          c(
            "{n_unmatched} player name{?s} in {.arg league_history$prices} could not be matched to {.arg projections} after name normalization.",
            "i" = "Sample: {.val {sample_names}}.",
            "i" = "Check for spelling differences between your prices history and projections source.",
            "i" = "This is a diagnostic warning only \u2014 calibration output is unchanged."
          ),
          class = "rotostats_warning_name_match_failure"
        )
      }
    }
  }

  # IP/AB divergence check
  if (!is.null(league_history$team_season)) {
    ts <- league_history$team_season
    names(ts) <- toupper(names(ts))

    if ("IP" %in% names(ts) && "IP" %in% names(projections)) {
      proj_team_ip <- sum(projections$IP, na.rm = TRUE) / config$n_teams
      hist_team_ip <- mean(ts$IP, na.rm = TRUE)
      if (!is.na(hist_team_ip) && hist_team_ip > 0) {
        if (
          abs(proj_team_ip - hist_team_ip) / hist_team_ip >
            params$ip_ab_divergence_tol
        ) {
          if (verbose) {
            cli::cli_warn(
              c(
                "Projected team IP ({round(proj_team_ip, 1)}) diverges from historical mean ({round(hist_team_ip, 1)}) by more than {params$ip_ab_divergence_tol * 100}%.",
                "i" = "This may indicate a stale projection vintage or unusual league history."
              ),
              class = "rotostats_warning_team_total_divergence"
            )
          }
        }
      }
    }

    if ("AB" %in% names(ts) && "AB" %in% names(projections)) {
      proj_team_ab <- sum(projections$AB, na.rm = TRUE) / config$n_teams
      hist_team_ab <- mean(ts$AB, na.rm = TRUE)
      if (!is.na(hist_team_ab) && hist_team_ab > 0) {
        if (
          abs(proj_team_ab - hist_team_ab) / hist_team_ab >
            params$ip_ab_divergence_tol
        ) {
          if (verbose) {
            cli::cli_warn(
              c(
                "Projected team AB ({round(proj_team_ab, 1)}) diverges from historical mean ({round(hist_team_ab, 1)}) by more than {params$ip_ab_divergence_tol * 100}%.",
                "i" = "This may indicate a stale projection vintage or unusual league history."
              ),
              class = "rotostats_warning_team_total_divergence"
            )
          }
        }
      }
    }
  }

  invisible(NULL)
}

# Scale each line to a full season: 200 IP for SP, 70 IP for RP, and 600 PA for
# batters (550 AB when PA is unavailable).
#
# Playing time is the band's mean, read from the projections because a line only
# carries the volume columns its rate stats need. Every column except the rates
# is multiplied by the same factor, IP and AB included, so rate x volume stays in
# the same units as the counting stats. A line without any playing time becomes
# NA rather than staying in raw units.
#
# Args:
#   repl_stats_df  data.frame, one row per position
#   projections    data.frame (uppercase column names)
#   band_rows      list keyed by position: projection rows behind each line
#   rate_cats      character vector of rate stats on the lines
#' @noRd
.normalize_repl_stats <- function(
  repl_stats_df,
  projections,
  band_rows,
  rate_cats
) {
  scaled_cols <- setdiff(
    names(repl_stats_df),
    c("position", rate_cats, "n_band_players", "cliff_detected")
  )
  for (i in seq_len(nrow(repl_stats_df))) {
    pos <- repl_stats_df$position[i]
    full_season <- switch(
      pos,
      SP = c(IP = 200),
      RP = c(IP = 70),
      c(PA = 600, AB = 550)
    )
    full_season <- full_season[names(full_season) %in% names(projections)]
    played <- vapply(names(full_season), function(col) {
      mean(projections[[col]][band_rows[[pos]]], na.rm = TRUE)
    }, numeric(1L))
    factors <- (full_season / played)[!is.na(played) & played > 0]
    repl_stats_df[i, scaled_cols] <- repl_stats_df[i, scaled_cols] *
      c(factors, NA_real_)[[1L]]
  }
  repl_stats_df
}

#' @noRd
.compute_two_way_players <- function(
  projections,
  repl_stats_df,
  current_assignments,
  batting_cats_upper,
  pitcher_cats_upper,
  role,
  inverse_cats,
  rate_vols = list(),
  scales = list()
) {
  # Two-way players: those with PAR > 0 in both batter and pitcher roles. They
  # appear either as one batter row plus one pitcher row with the same ID, or as
  # a single row with both kinds of eligibility (e.g. "OF|SP"), unless its
  # player_type puts it on one side. `rate_vols` and `scales` hold the
  # compute_par_at_pos() arguments of each side.
  side_par <- function(i, pos, side) {
    repl_row <- repl_stats_df[repl_stats_df$position %in% pos, , drop = FALSE]
    if (nrow(repl_row) == 0L) {
      return(0)
    }
    compute_par_at_pos(
      projections[i, , drop = FALSE], repl_row,
      if (side == "batter") batting_cats_upper else pitcher_cats_upper,
      inverse_cats,
      rate_vols = rate_vols[[side]], scales = scales[[side]]
    )
  }

  ids <- as.character(projections$PLAYER_ID)
  elig <- strsplit(projections$POS_ELIGIBILITY, "|", fixed = TRUE)
  type <- .player_side(projections["PLAYER_TYPE" == names(projections)])
  has_bat <- ifelse(
    type %in% c("batter", "pitcher"),
    type %in% "batter",
    vapply(elig, function(p) any(!p %in% PITCHER_POSITIONS), logical(1L))
  )
  has_pit <- !is.na(role) & role %in% c("SP", "RP")

  two_way_ids <- character(0L)
  for (pid in intersect(ids[has_bat], ids[has_pit])) {
    pit <- which(ids == pid & has_pit)[1L]
    bat <- which(ids == pid & has_bat)
    bat <- c(setdiff(bat, pit), bat)[1L] # prefer a separate batter row
    bat_pos <- if (bat == pit) {
      # a single row is assigned its pitching role; bat at the first listed slot
      intersect(elig[[bat]], setdiff(repl_stats_df$position, PITCHER_POSITIONS))[1L]
    } else {
      current_assignments[[bat]]
    }

    if (
      isTRUE(side_par(bat, bat_pos, "batter") > 0) &&
        isTRUE(side_par(pit, role[pit], "pitcher") > 0)
    ) {
      two_way_ids <- c(two_way_ids, pid)
    }
  }

  two_way_ids
}

#' @noRd
.compute_pool_diagnostics <- function(
  projections,
  repl_stats_df,
  cats_upper,
  active_batter_pos,
  active_pitcher_pos,
  current_assignments,
  role
) {
  # position_sd_ratio: per-category ratio of within-position SD to global SD
  positions <- c(active_batter_pos, active_pitcher_pos)

  sd_ratios <- vector("list", length(positions))
  names(sd_ratios) <- positions

  for (pos in positions) {
    is_pitcher_pos <- pos %in% c("SP", "RP")
    if (is_pitcher_pos) {
      pos_mask <- role %in% pos
    } else {
      pos_mask <- current_assignments %in% pos
    }

    pos_df <- projections[pos_mask, , drop = FALSE]

    ratios <- vapply(
      cats_upper,
      function(cat) {
        if (!cat %in% names(projections)) {
          return(NA_real_)
        }
        global_vals <- projections[[cat]]
        pos_vals <- pos_df[[cat]]
        global_sd <- stats::sd(global_vals, na.rm = TRUE)
        pos_sd <- stats::sd(pos_vals, na.rm = TRUE)
        if (is.na(global_sd) || global_sd == 0) {
          return(NA_real_)
        }
        if (is.na(pos_sd)) {
          return(NA_real_)
        }
        pos_sd / global_sd
      },
      numeric(1L)
    )

    sd_ratios[[pos]] <- ratios
  }

  list(position_sd_ratio = sd_ratios)
}
