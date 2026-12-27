# pvm.R — Percentage Valuation Method
#
# Exports:
#   pvm()  — per-player, per-category proportional pool shares in budget-fraction
#             units, anchored at replacement level

# ---------------------------------------------------------------------------
# Internal constants
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Exported function: pvm()
# ---------------------------------------------------------------------------

#' Percentage Valuation Method (PVM)
#'
#' @title Percentage Valuation Method (Budget-Fraction Units)
#'
#' @description
#' Computes per-player, per-category proportional shares of above-replacement
#' production, returning a data frame in \code{units = "budget_fraction"} with
#' columns \code{pvm_[CAT]} and \code{total_pvm}. Consumes a
#' \code{\link{replacement_level}} output (carrying \code{projections} and
#' \code{config} as attributes). A player at exactly the replacement level
#' receives \code{pvm_[CAT] = 0} in every category and
#' \code{total_pvm = 0}.
#'
#' @details
#' ## Pipe usage
#'
#' The canonical usage pattern is:
#' \preformatted{
#'   replacement_level(projections, cfg) |> pvm()
#' }
#'
#' ## Algorithm outline
#'
#' \enumerate{
#'   \item \strong{Above-replacement contribution.} For each player
#'     \eqn{i} and scored category \eqn{c}:
#'     \itemize{
#'       \item Higher-is-better stats: \eqn{contrib = PS[i,c] - RS[c]}.
#'       \item Lower-is-better stats such as ERA: \eqn{contrib = RS[c] - PS[i,c]},
#'         so an ERA below the replacement ERA is a positive contribution. They are
#'         the config's \code{inverse_categories} when declared, else
#'         \code{\link{inverse_categories}()}.
#'       \item Under \code{sub_replacement = "clip"} (default): sub-replacement
#'         contributions are floored at 0.
#'       \item Under \code{sub_replacement = "negative"}: sub-replacement
#'         contributions are retained as-is.
#'     }
#'   \item \strong{Pool denominator \eqn{Pool[c]}.} Summed over rostered
#'     players only (see The rostered pool). Depends on \code{rate_pool}:
#'     \itemize{
#'       \item \code{"ip_weighted"} (default): counting stats use the simple
#'         sum of clipped contributions; rate stats use volume-weighted
#'         contributions. The weight is the player's volume over the rostered
#'         mean: IP for ERA and WHIP, AB for AVG, PA for OBP and OPS (see
#'         \code{\link{rate_stat_denominators}}).
#'       \item \code{"pool_average"} (Zola extras): rate-stat extras are
#'         computed relative to the mean stat of above-replacement rostered players,
#'         using \eqn{IP \times (mean\_ERA - player\_ERA) / 9} for ERA and
#'         \eqn{IP \times (mean\_WHIP - player\_WHIP)} for WHIP. The pool
#'         denominator is the sum of positive extras. This is endogenous — the
#'         baseline shifts with the pool composition each call.
#'       \item \code{"fixed_baseline"} (counting-equivalent): same extras
#'         formula as \code{"pool_average"} but the reference point is a
#'         user-supplied constant vector passed via \code{baseline}. The
#'         \code{baseline} argument is required (non-NULL) whenever any scored
#'         rate stat is present.
#'     }
#'   \item \strong{Proportional shares.} \eqn{pvm[i,c] = contrib\_vol[i,c] / Pool[c]}.
#'     Under \code{"clip"}: rostered players' shares sum to 1.0 per category
#'     within 1e-10. Under \code{"negative"}: their positive shares do.
#'   \item \strong{Category-weighted total.}
#'     \eqn{total\_pvm[i] = \sum_c pvm[i,c] \times CAT\%[c]}, where
#'     \eqn{CAT\%[c]} comes from the \code{cat_pct} argument. Sub-role NA
#'     values (pitchers have NA for batter categories and vice-versa) are
#'     treated as 0 in this weighted sum.
#' }
#'
#' ## The replacement baseline
#'
#' \eqn{RS[c]} is the average of the positions' replacement lines, weighted by
#' roster slots.  A single \code{pitcher_slots} number is split into SP and RP
#' as \code{\link{replacement_level}} split it, including a custom
#' \code{replacement_params$sp_rp_split_default}; objects saved by a version that
#' did not record the split use the default, 60 percent SP.  A position whose
#' line is \code{NA} is left out of that category, for its stat and its slots.
#' When no position with roster slots has the stat, \code{missing_replacement}
#' says what to do. The baseline of a rate stat under
#' \code{rate_pool = "fixed_baseline"} is the one in \code{baseline}, so there
#' only its \code{contrib_[CAT]} column needs the replacement line, and is
#' \code{NA} without it.
#'
#' ## The rostered pool
#'
#' Pool denominators, mean volumes and pool means come from rostered players
#' only: those inside the league's roster spots, as marked by
#' \code{\link{replacement_level}}. Unrostered players keep a row, and their
#' shares are measured against the same denominators, so they come on top of the
#' rostered players' total of 1.
#'
#' If \code{replacement} does not say who is rostered (built by hand or by an
#' older version of the package), or a side has no rostered player, every player
#' on the side counts toward its pools and a
#' \code{rotostats_warning_unrostered_in_pool} warning is given.
#'
#' ## Attribute input contract
#'
#' \code{pvm()} extracts \code{projections} and \code{config} from
#' \code{attr(replacement, "projections")} and \code{attr(replacement,
#' "config")} respectively. The rostered player pool and replacement stat
#' line are inherited from the \code{\link{replacement_level}} call;
#' \code{pvm()} does not recompute the roster boundary. The function aborts
#' with \code{rotostats_error_missing_replacement_attrs} if either attribute
#' is absent, and with \code{rotostats_error_stat_units_mismatch} if
#' \code{attr(replacement, "stat_units") != "raw_projected"}.
#'
#' @param replacement A \code{replacement_level} output object produced by
#'   \code{\link{replacement_level}}. Must carry non-NULL
#'   \code{attr(., "projections")} and \code{attr(., "config")} attributes
#'   with \code{attr(., "stat_units") == "raw_projected"}.
#'   Objects from \code{\link{replacement_from_prices}} carry
#'   \code{NULL} \code{projections} and are not compatible.
#' @param include_raw Logical scalar (\code{TRUE} or \code{FALSE}).
#'   Default \code{FALSE}. When \code{TRUE}, prepends one
#'   \code{contrib_[CAT]} column per scored category containing the raw
#'   above-replacement contribution before normalization (after clipping or
#'   sign-retention per \code{sub_replacement}).
#' @param cat_pct One of \code{"auto"} (default), \code{"equal"}, or a named
#'   numeric vector summing to 1.0. Controls the per-category weight used to
#'   compute \code{total_pvm}.
#'   \itemize{
#'     \item \code{"auto"}: weights derived from \code{config$budget_split}
#'       (default 0.60). Batter categories each receive
#'       \eqn{budget\_split / n\_batter\_cats}; pitcher categories each
#'       receive \eqn{(1 - budget\_split) / n\_pitcher\_cats}. For a standard
#'       5x5 league with \code{budget_split = 0.60}: each batter category
#'       gets 0.12, each pitcher category gets 0.08.
#'     \item \code{"equal"}: all scored categories receive equal weight
#'       \eqn{1 / n\_scored\_cats}.
#'     \item Named numeric vector: used directly. Names must cover all scored
#'       categories (abort with \code{rotostats_error_category_mismatch} if
#'       any category is missing); values must sum to 1.0 within 1e-10 (abort
#'       with \code{rotostats_error_cat_pct_sum} otherwise). Names coverage is
#'       checked before the sum. Repeated names (ignoring letter case) and
#'       negative or missing weights abort with
#'       \code{rotostats_error_invalid_parameter}.
#'   }
#' @param rate_pool Character scalar. One of \code{"ip_weighted"} (default),
#'   \code{"pool_average"}, or \code{"fixed_baseline"}. Controls how the pool
#'   denominator is computed for rate stats (ERA, WHIP, AVG, OPS).
#'   \itemize{
#'     \item \code{"ip_weighted"}: rate-stat contributions are volume-weighted
#'       by the player's volume over the rostered mean, e.g.
#'       \eqn{PS[i,IP] / mean\_rostered\_IP} (ERA, WHIP),
#'       \eqn{PS[i,AB] / mean\_rostered\_AB} (AVG), or PA (OBP, OPS); see
#'       [rate_stat_denominators()], or the `rate_denominators` given to
#'       [replacement_level()]. Applied before summing into
#'       the pool. Stays in raw stat space — no SGP infrastructure required.
#'     \item \code{"pool_average"}: Zola extras method. For each rate stat,
#'       an extras value is computed relative to the mean stat of
#'       above-replacement rostered players:
#'       \eqn{IP \times (mean\_pool\_ERA - player\_ERA) / 9} for ERA;
#'       \eqn{IP \times (mean\_pool\_WHIP - player\_WHIP)} for WHIP;
#'       \eqn{AB \times (player\_AVG - mean\_pool\_AVG)} for AVG.
#'       Pool denominator = sum of positive extras.
#'     \item \code{"fixed_baseline"}: same extras formula as
#'       \code{"pool_average"} but using user-supplied constants from the
#'       \code{baseline} argument instead of an endogenous pool mean.
#'       Requires \code{baseline} to be non-NULL when any scored rate stat is
#'       present (abort with \code{rotostats_error_missing_config_field}
#'       otherwise).
#'   }
#'   The three options produce structurally different denominators and are
#'   not interchangeable; Monte Carlo thresholds are calibrated per-option.
#' @param sub_replacement One of \code{"clip"} (default) or
#'   \code{"negative"}. Controls treatment of players who project below the
#'   replacement stat line in a given category.
#'   \itemize{
#'     \item \code{"clip"}: sub-replacement contributions are floored at 0.
#'       Rostered players' \code{pvm_[CAT]} values are in \eqn{[0, 1]} and
#'       sum to exactly 1.0 per category (within 1e-10).
#'     \item \code{"negative"}: sub-replacement contributions are retained as
#'       negative values. Rostered players' positive \code{pvm_[CAT]} values
#'       sum to 1.0; sub-replacement players carry strictly negative shares.
#'       The rostered total per category is less than 1.0.
#'   }
#' @param baseline Named numeric vector or \code{NULL} (default). Used only
#'   when \code{rate_pool = "fixed_baseline"}.
#'   Names must be scored categories, in any letter case, and must cover every
#'   scored rate stat; values are the fixed reference statistics (e.g.,
#'   \code{c(ERA = 4.20, WHIP = 1.30, AVG = 0.265)}). Names that are not
#'   scored categories abort with \code{rotostats_error_category_mismatch}.
#' @param missing_replacement What to do with a stat that has no replacement
#'   level at any position, usually because the projections lack it for the
#'   players near replacement level. See The replacement baseline.
#'   \itemize{
#'     \item \code{"error"} (default): abort with
#'       \code{rotostats_error_no_replacement_stat}, naming the stat.
#'     \item \code{"zero"}: use 0 as the replacement level, so all production
#'       counts as above replacement. For counting stats where more is better
#'       only: a rate stat, or a counting stat where less is better, still
#'       aborts.
#'     \item \code{"omit"}: leave the stat out, as \code{\link{zar}} and
#'       \code{\link{par}} do. Its columns are \code{NA} and it adds nothing to
#'       \code{total_pvm}. The weights of the other categories don't change, so
#'       totals are smaller, but \code{\link{dollar_values}} still divides each
#'       side's whole budget.
#'   }
#' @return A tibble in the shared layout described in [valuation_output]:
#'   `pvm_<CAT>` per scored category, the player's share of the rostered pool,
#'   then `total_pvm`, the weighted sum of those shares. With
#'   `sub_replacement = "clip"` rostered players' shares lie in \[0, 1\] and
#'   sum to 1 per category; with `"negative"` their positive shares sum to 1.
#'   Unrostered players' shares are not part of those sums. With
#'   `include_raw = TRUE`, `contrib_<CAT>` columns (contribution above
#'   replacement before volume weighting) precede them. Categories of the
#'   other side are `NA`, as are those left out by
#'   `missing_replacement = "omit"`.
#'
#'   The attribute `cat_pct` holds the category weights used for `total_pvm`.
#'
#' @section Warnings:
#'
#' \subsection{rotostats_warning_pvm_sum}{
#'   Fires when the sum invariant deviates from 1.0 by more than 1e-10 for
#'   any scored category. The positive shares of the rostered players are
#'   summed. Typically indicates floating-point
#'   accumulation with an unusually large or unbalanced projection pool, or a
#'   DGP that violates the above-replacement assumption.
#' }
#'
#' \subsection{rotostats_warning_pvm_concentration}{
#'   Fires when any single rostered player's \code{pvm_[CAT]} exceeds 0.25 (a 25 percent
#'   share) in any scored category. Indicates that one player dominates the
#'   above-replacement pool for that category. Consider widening the player pool
#'   or reviewing the projection inputs.
#' }
#'
#' @seealso
#' \code{\link{replacement_level}} for producing the \code{replacement} input.
#' \code{\link{par}} for the SGP-units analog (Points Above Replacement).
#' \code{\link{zar}} for the z-score analog (Z-Scores Above Replacement).
#' \code{\link{zaa}} for within-pool z-scores (the building block used by
#' \code{\link{zar}}).
#'
#' @family valuation
#'
#' @examples
#' cfg <- league_config(
#'   n_teams       = 10L,
#'   roster_slots  = c(C = 1L, "1B" = 1L, "2B" = 1L, "3B" = 1L,
#'                     SS = 1L, OF = 3L, UTIL = 1L),
#'   pitcher_slots = c(SP = 5L, RP = 3L),
#'   budget        = 260L,
#'   budget_split  = 0.67,
#'   batting_categories = c("HR", "R", "RBI", "SB", "AVG"),
#'   pitcher_categories = c("W", "K", "SV", "ERA", "WHIP")
#' )
#' # proj   <- <data frame with player projections and PLAYER_ID column>
#' # repl   <- replacement_level(proj, cfg)
#' # result <- pvm(repl)
#' # result <- replacement_level(proj, cfg) |> pvm()   # pipe-compatible
#' #
#' # With raw contributions and equal category weights:
#' # result <- pvm(repl, include_raw = TRUE, cat_pct = "equal")
#' #
#' # Using a fixed baseline for rate stats:
#' # result <- pvm(repl,
#' #               rate_pool = "fixed_baseline",
#' #               baseline  = c(ERA = 4.20, WHIP = 1.30, AVG = 0.265))
#'
#' @importFrom stats setNames
#' @export
pvm <- function(
  replacement,
  include_raw = FALSE,
  cat_pct = "auto",
  rate_pool = "ip_weighted",
  sub_replacement = "clip",
  baseline = NULL,
  missing_replacement = c("error", "zero", "omit")
) {
  # ---------------------------------------------------------------------------
  # Step V1 — Validate replacement attributes (MUST be first)
  # ---------------------------------------------------------------------------
  projections <- attr(replacement, "projections")
  config      <- attr(replacement, "config")

  if (is.null(projections) || is.null(config)) {
    cli::cli_abort(
      c(
        "The {.arg replacement} object is missing required attributes.",
        "i" = "{.arg replacement} must be produced by {.fn replacement_level}.",
        "i" = paste0(
          "Objects from {.fn replacement_from_prices} are not compatible with ",
          "{.fn pvm} because they carry a NULL {.code projections} attribute."
        )
      ),
      class = "rotostats_error_missing_replacement_attrs",
      call  = rlang::caller_env()
    )
  }

  # ---------------------------------------------------------------------------
  # Step V2 — Validate stat_units attribute
  # ---------------------------------------------------------------------------
  stat_units <- attr(replacement, "stat_units")

  if (!identical(stat_units, "raw_projected")) {
    cli::cli_abort(
      c(
        "{.arg replacement} has {.code stat_units = {.val {stat_units}}}, but
         {.fn pvm} requires {.val raw_projected}.",
        "i" = "Ensure {.fn replacement_level} was called with raw projections."
      ),
      class = "rotostats_error_stat_units_mismatch",
      call  = rlang::caller_env()
    )
  }

  # ---------------------------------------------------------------------------
  # Step V3 — multi_pos = "all" guard
  # ---------------------------------------------------------------------------
  if (identical(replacement$params$multi_pos, "all")) {
    cli::cli_abort(
      c(
        "{.fn pvm} does not support {.code multi_pos = \"all\"} replacement objects.",
        "i" = paste0(
          "Re-run {.fn replacement_level} with {.code multi_pos = \"highest_par\"} ",
          "(or {.val primary} or {.val custom})."
        )
      ),
      class = "rotostats_error_multi_pos_all_unsupported",
      call  = rlang::caller_env()
    )
  }

  # ---------------------------------------------------------------------------
  # Step V4 — Validate parameter types and values
  # ---------------------------------------------------------------------------

  # include_raw
  tryCatch(
    checkmate::assert_flag(include_raw),
    error = function(e) {
      cli::cli_abort(
        c(
          "{.arg include_raw} must be a logical scalar ({.code TRUE} or {.code FALSE}).",
          "i" = "You supplied: {.cls {class(include_raw)}}"
        ),
        class = "rotostats_error_invalid_parameter",
        call  = rlang::caller_env()
      )
    }
  )

  # rate_pool
  valid_rate_pool <- c("ip_weighted", "pool_average", "fixed_baseline")
  if (
    !is.character(rate_pool) ||
      length(rate_pool) != 1L ||
      is.na(rate_pool) ||
      !(rate_pool %in% valid_rate_pool)
  ) {
    cli::cli_abort(
      c(
        "{.arg rate_pool} must be one of {.val {valid_rate_pool}}.",
        "i" = "You supplied: {.val {rate_pool}}"
      ),
      class = "rotostats_error_invalid_parameter",
      call  = rlang::caller_env()
    )
  }

  # sub_replacement
  valid_sub_replacement <- c("clip", "negative")
  if (
    !is.character(sub_replacement) ||
      length(sub_replacement) != 1L ||
      is.na(sub_replacement) ||
      !(sub_replacement %in% valid_sub_replacement)
  ) {
    cli::cli_abort(
      c(
        "{.arg sub_replacement} must be one of {.val {valid_sub_replacement}}.",
        "i" = "You supplied: {.val {sub_replacement}}"
      ),
      class = "rotostats_error_invalid_parameter",
      call  = rlang::caller_env()
    )
  }

  # baseline
  if (!is.null(baseline)) {
    if (!is.numeric(baseline) || is.null(names(baseline))) {
      cli::cli_abort(
        c(
          "{.arg baseline} must be a named numeric vector or {.code NULL}.",
          "i" = "You supplied: {.cls {class(baseline)}}"
        ),
        class = "rotostats_error_invalid_parameter",
        call  = rlang::caller_env()
      )
    }
  }

  # missing_replacement; the untouched default means its first value
  valid_missing <- c("error", "zero", "omit")
  if (identical(missing_replacement, valid_missing)) {
    missing_replacement <- valid_missing[1L]
  }
  if (
    !is.character(missing_replacement) ||
      length(missing_replacement) != 1L ||
      !(missing_replacement %in% valid_missing)
  ) {
    cli::cli_abort(
      c(
        "{.arg missing_replacement} must be one of {.val {valid_missing}}.",
        "i" = "You supplied: {.val {missing_replacement}}"
      ),
      class = "rotostats_error_invalid_parameter",
      call  = rlang::caller_env()
    )
  }

  # ---------------------------------------------------------------------------
  # Step 1 — Extract inputs from replacement object
  # ---------------------------------------------------------------------------
  repl_stats         <- replacement$replacement_stats
  batting_categories <- toupper(config$batting_categories)
  pitcher_categories <- toupper(config$pitcher_categories)
  scored_cats        <- c(batting_categories, pitcher_categories)

  # Volume column behind each scored rate stat (e.g. ERA -> IP, OBP -> PA)
  rate_denominators <- attr(replacement, "rate_denominators")
  rate_vols <- c(
    .rate_volume_cols(batting_categories, "batter", rate_denominators),
    .rate_volume_cols(pitcher_categories, "pitcher", rate_denominators)
  )
  scored_rate_cats <- names(rate_vols)

  # Validate baseline names against scored categories
  if (!is.null(baseline)) {
    bl_names_upper <- toupper(names(baseline))
    names(baseline) <- bl_names_upper
    bad_bl_names <- setdiff(bl_names_upper, scored_cats)
    if (length(bad_bl_names) > 0L) {
      cli::cli_abort(
        c(
          "{.arg baseline} contains name{?s} not in scored categories: {.val {bad_bl_names}}.",
          "i" = "Scored categories are: {.val {scored_cats}}"
        ),
        class = "rotostats_error_category_mismatch",
        call  = rlang::caller_env()
      )
    }
  }

  # Inverse categories: lower-is-better (ERA, WHIP, etc.)
  inverse_cats <- intersect(.effective_inverse_categories(config), scored_cats)

  # ---------------------------------------------------------------------------
  # Step 2 — Validate fixed_baseline completeness
  # ---------------------------------------------------------------------------
  if (identical(rate_pool, "fixed_baseline")) {
    if (length(scored_rate_cats) > 0L) {
      missing_rate_cats <- character(0L)
      for (cat in scored_rate_cats) {
        if (is.null(baseline) || !(cat %in% toupper(names(baseline)))) {
          missing_rate_cats <- c(missing_rate_cats, cat)
        }
      }
      if (length(missing_rate_cats) > 0L) {
        cli::cli_abort(
          c(
            "{.fn pvm} with {.code rate_pool = \"fixed_baseline\"} requires explicit
             {.arg baseline} constants for all scored rate stats.",
            "i" = "Missing baseline for: {.val {missing_rate_cats}}",
            "i" = paste0(
              "Supply a named numeric vector via {.arg baseline}, e.g. ",
              "{.code baseline = c(ERA = 4.20, WHIP = 1.30, AVG = 0.265)}."
            )
          ),
          class = "rotostats_error_missing_config_field",
          call  = rlang::caller_env()
        )
      }
    }
  }

  # ---------------------------------------------------------------------------
  # Step 3 — Validate and resolve cat_pct
  # ---------------------------------------------------------------------------
  if (is.character(cat_pct) && length(cat_pct) == 1L && !is.na(cat_pct)) {
    if (cat_pct == "auto") {
      batter_cats  <- batting_categories
      pitcher_cats <- pitcher_categories
      bsplit       <- config$budget_split
      if (is.null(bsplit) || !is.numeric(bsplit) || length(bsplit) != 1L) {
        bsplit <- 0.60
      }
      cat_weights <- c(
        if (length(batter_cats) > 0L) {
          stats::setNames(
            rep(bsplit / length(batter_cats), length(batter_cats)),
            batter_cats
          )
        } else {
          numeric(0L)
        },
        if (length(pitcher_cats) > 0L) {
          stats::setNames(
            rep((1 - bsplit) / length(pitcher_cats), length(pitcher_cats)),
            pitcher_cats
          )
        } else {
          numeric(0L)
        }
      )
    } else if (cat_pct == "equal") {
      cat_weights <- stats::setNames(
        rep(1.0 / length(scored_cats), length(scored_cats)),
        scored_cats
      )
    } else {
      cli::cli_abort(
        c(
          "{.arg cat_pct} must be {.val auto}, {.val equal}, or a named numeric vector.",
          "i" = "You supplied the string {.val {cat_pct}}."
        ),
        class = "rotostats_error_invalid_parameter",
        call  = rlang::caller_env()
      )
    }
  } else if (is.numeric(cat_pct) && !is.null(names(cat_pct))) {
    # Named numeric vector path
    cat_pct_names_upper <- toupper(names(cat_pct))
    names(cat_pct) <- cat_pct_names_upper
    repeated <- unique(cat_pct_names_upper[duplicated(cat_pct_names_upper)])
    if (length(repeated) > 0L) {
      cli::cli_abort(
        c(
          "{.arg cat_pct} has more than one entry for {.val {repeated}}.",
          "i" = "Give each category one weight. Letter case does not matter."
        ),
        class = "rotostats_error_invalid_parameter",
        call  = rlang::caller_env()
      )
    }
    # Names coverage check (fires before sum check)
    missing_cats <- setdiff(scored_cats, cat_pct_names_upper)
    if (length(missing_cats) > 0L) {
      cli::cli_abort(
        c(
          "{.arg cat_pct} is missing name{?s} for scored categor{?y/ies}: {.val {missing_cats}}.",
          "i" = "All scored categories must be present in {.arg cat_pct}."
        ),
        class = "rotostats_error_category_mismatch",
        call  = rlang::caller_env()
      )
    }
    invalid <- cat_pct_names_upper[!is.finite(cat_pct) | cat_pct < 0]
    if (length(invalid) > 0L) {
      cli::cli_abort(
        c(
          "{.arg cat_pct} weights must be 0 or more and not missing.",
          "x" = "Invalid weight for {.val {invalid}}."
        ),
        class = "rotostats_error_invalid_parameter",
        call  = rlang::caller_env()
      )
    }
    # Sum check
    cat_pct_sum <- sum(cat_pct[scored_cats])
    if (abs(cat_pct_sum - 1.0) >= 1e-10) {
      cli::cli_abort(
        c(
          "{.arg cat_pct} values sum to {.val {cat_pct_sum}}, not 1.0.",
          "i" = "Deviation from 1.0: {.val {abs(cat_pct_sum - 1.0)}}",
          "i" = "Rescale {.arg cat_pct} so values sum to 1.0."
        ),
        class = "rotostats_error_cat_pct_sum",
        call  = rlang::caller_env()
      )
    }
    cat_weights <- cat_pct[scored_cats]
  } else {
    cli::cli_abort(
      c(
        "{.arg cat_pct} must be {.val auto}, {.val equal}, or a named numeric vector.",
        "i" = "You supplied: {.cls {class(cat_pct)}}"
      ),
      class = "rotostats_error_invalid_parameter",
      call  = rlang::caller_env()
    )
  }

  # ---------------------------------------------------------------------------
  # Step 1 (continued) — Identify valued players and the rostered pool
  # ---------------------------------------------------------------------------
  position_assignments <- attr(replacement, "position_assignments")

  player_positions <- .assigned_positions(
    position_assignments, projections$PLAYER_ID, .is_pitcher_row(projections)
  )
  assigned <- !is.na(player_positions)
  valued   <- projections[assigned, , drop = FALSE]
  n_valued <- nrow(valued)

  # Per-row side classification (mirrors par() / zar() convention).
  # Derives side from assigned valuation position; falls back to POS_ELIGIBILITY.
  positions      <- player_positions[assigned]
  is_pitcher_row <- positions %in% c("SP", "RP", "P")
  if (any(is.na(positions))) {
    pos_elig_col <- names(valued)[toupper(names(valued)) == "POS_ELIGIBILITY"]
    if (length(pos_elig_col) >= 1L) {
      na_idx <- which(is.na(positions))
      is_pitcher_row[na_idx] <- grepl(
        PITCHER_ELIG_REGEX,
        valued[[pos_elig_col[1L]]][na_idx]
      )
    }
  }
  is_batter_row <- !is_pitcher_row

  # Players who set each side's pool totals and mean volume. Everyone else is
  # measured against them.
  rostered <- .rostered_flag(replacement)[assigned]
  in_pool  <- .pool_members(
    rostered,
    ifelse(
      is_pitcher_row,
      if (length(pitcher_categories) > 0L) "pitcher" else NA_character_,
      if (length(batting_categories) > 0L) "batter" else NA_character_
    ),
    min_rostered = 1L,
    call = rlang::caller_env()
  )

  # Blank a column for rows of the other side. Projections can carry such
  # stats, e.g. home runs allowed for pitchers or strikeouts for batters; they
  # must not count toward the category's pool.
  own_side <- function(x, cat) {
    if (!cat %in% pitcher_categories) {
      x[is_pitcher_row] <- NA_real_
    } else if (!cat %in% batting_categories) {
      x[is_batter_row] <- NA_real_
    }
    x
  }

  # ---------------------------------------------------------------------------
  # Compute position-weighted replacement stat line RS[c]
  # ---------------------------------------------------------------------------
  # repl_stats has columns: position, [cats...], IP, AB (optionally)
  # Weight each position by its roster slots

  batter_pos_names <- intersect(names(config$roster_slots), PRIMARY_BATTER_SLOTS)
  # A single pitcher_slots number is split as replacement_level() split it.
  # Objects that don't record the split get the default one.
  sp_rp_split <- replacement$params$sp_rp_split_default
  if (is.null(sp_rp_split)) {
    sp_rp_split <- default_replacement_params$sp_rp_split_default
  }
  pitcher_slots <- .pitcher_slots_by_role(config$pitcher_slots, sp_rp_split)

  RS <- stats::setNames(numeric(length(scored_cats)), scored_cats)
  for (cat in scored_cats) {
    if (!(cat %in% names(repl_stats))) {
      RS[cat] <- NA_real_
      next
    }

    # Determine if this is a batter or pitcher category to pick slot weights
    is_pitcher_cat <- cat %in% pitcher_categories
    if (is_pitcher_cat) {
      relevant_pos <- intersect(repl_stats$position, names(pitcher_slots))
      slot_weights <- vapply(relevant_pos, function(p) {
        as.numeric(pitcher_slots[[p]])
      }, numeric(1L))
    } else {
      relevant_pos <- intersect(repl_stats$position, batter_pos_names)
      slot_weights <- vapply(relevant_pos, function(p) {
        as.numeric(config$roster_slots[[p]])
      }, numeric(1L))
    }

    if (length(relevant_pos) == 0L) {
      # Fall back to simple mean across all positions
      RS[cat] <- mean(repl_stats[[cat]], na.rm = TRUE)
    } else {
      repl_rows   <- repl_stats[repl_stats$position %in% relevant_pos, , drop = FALSE]
      # Align slot_weights to repl_rows order
      sw <- slot_weights[match(repl_rows$position, relevant_pos)]
      # A position without the stat is left out, together with its slots
      has_stat <- !is.na(repl_rows[[cat]])
      if (sum(sw) == 0) {
        RS[cat] <- mean(repl_rows[[cat]], na.rm = TRUE)
      } else if (sum(sw[has_stat]) == 0) {
        RS[cat] <- NA_real_ # no position has it
      } else {
        RS[cat] <- sum(repl_rows[[cat]][has_stat] * sw[has_stat]) /
          sum(sw[has_stat])
      }
    }
  }

  # Stats without a replacement level. Under "fixed_baseline" a rate stat is
  # measured against `baseline` instead, so it doesn't need one.
  RS[is.na(RS)] <- NA_real_ # NaN from an empty mean
  no_level <- scored_cats[is.na(RS)]
  if (identical(rate_pool, "fixed_baseline")) {
    no_level <- setdiff(no_level, scored_rate_cats)
  }
  # 0 is no baseline for a rate, and nobody can beat it where less is better
  zero_ok <- setdiff(no_level, c(scored_rate_cats, inverse_cats))
  unresolved <- switch(
    missing_replacement,
    error = no_level,
    zero = setdiff(no_level, zero_ok),
    omit = character(0L)
  )
  if (length(unresolved) > 0L) {
    can_zero <- missing_replacement == "error" && length(zero_ok) > 0L
    cli::cli_abort(
      c(
        "No position has a replacement level for {.val {unresolved}}.",
        "i" = "The projections lack {cli::qty(unresolved)}{?this stat/these stats} for the players near replacement level.",
        "x" = if (missing_replacement == "zero") {
          "{.code missing_replacement = \"zero\"} only works for counting stats where more is better."
        },
        "i" = "Fill in the projections and run {.fn replacement_level} again.",
        "i" = "Or set {.code missing_replacement = \"omit\"} to leave {cli::qty(unresolved)}{?it/them} out.",
        "i" = if (can_zero) {
          "Or set {.code missing_replacement = \"zero\"} to measure {.val {zero_ok}} from 0."
        }
      ),
      class = "rotostats_error_no_replacement_stat",
      call  = rlang::caller_env()
    )
  }
  if (missing_replacement == "zero") {
    RS[zero_ok] <- 0
  }
  # Categories that are valued; the others stay NA
  valued_cats <- if (missing_replacement == "omit") {
    setdiff(scored_cats, no_level)
  } else {
    scored_cats
  }

  # ---------------------------------------------------------------------------
  # Step 4 — Compute above-replacement contributions (vectorized)
  # ---------------------------------------------------------------------------
  # raw_contrib[i, c]: sign-flipped for inverse cats
  raw_contrib <- matrix(NA_real_, nrow = n_valued, ncol = length(scored_cats))
  colnames(raw_contrib) <- scored_cats

  for (cat in scored_cats) {
    player_stat <- valued[[cat]]
    if (is.null(player_stat)) player_stat <- rep(NA_real_, n_valued)
    player_stat <- own_side(player_stat, cat)
    if (cat %in% inverse_cats) {
      # ERA, WHIP: lower is better → RS[c] - PS[i,c]
      raw_contrib[, cat] <- RS[cat] - player_stat
    } else {
      # Counting + AVG + OPS: higher is better → PS[i,c] - RS[c]
      raw_contrib[, cat] <- player_stat - RS[cat]
    }
  }

  # Apply sub_replacement handling
  if (sub_replacement == "clip") {
    contrib <- pmax(raw_contrib, 0)
  } else {
    contrib <- raw_contrib
  }

  # ---------------------------------------------------------------------------
  # Step 5 — Compute volume vectors
  # ---------------------------------------------------------------------------
  # Per-player volume, and volume relative to the mean over pool members with
  # positive volume. Per spec §6 stability note: if the mean is undefined,
  # use 1.
  volume_of <- function(cat) {
    vol <- valued[[rate_vols[[cat]]]]
    if (is.null(vol)) rep(NA_real_, n_valued) else own_side(vol, cat)
  }
  volume_weight <- function(vol) {
    pos <- in_pool & !is.na(vol) & vol > 0
    w <- vol / (if (any(pos)) mean(vol[pos]) else 1.0)
    w[is.na(w)] <- 0
    w
  }

  # Season-total value of beating `reference` (positive = better), e.g. runs
  # saved for ERA or hits gained for AVG.
  rate_extras <- function(cat, reference) {
    scale <- RATE_STAT_FORMULAS[[cat]]$scale
    if (is.null(scale)) scale <- 1
    sign <- if (cat %in% inverse_cats) -1 else 1
    ex <- volume_of(cat) * sign * (valued[[cat]] - reference) / scale
    ex[is.na(ex)] <- 0
    ex
  }

  # ---------------------------------------------------------------------------
  # Step 5 (continued) — Compute Pool[c] and volume-weighted contrib
  # ---------------------------------------------------------------------------

  # contrib_vol: volume-adjusted contribution (for ip_weighted numerator)
  contrib_vol <- matrix(NA_real_, nrow = n_valued, ncol = length(scored_cats))
  colnames(contrib_vol) <- scored_cats

  Pool <- stats::setNames(numeric(length(scored_cats)), scored_cats)

  if (identical(rate_pool, "ip_weighted")) {
    # ------- Option A: ip_weighted -------
    for (cat in scored_cats) {
      if (cat %in% scored_rate_cats) {
        contrib_vol[, cat] <- contrib[, cat] * volume_weight(volume_of(cat))
      } else {
        contrib_vol[, cat] <- contrib[, cat]
      }
    }

    # Only positive contributions enter Pool; "clip" has no others
    Pool <- colSums(pmax(contrib_vol[in_pool, , drop = FALSE], 0), na.rm = TRUE)
  } else if (identical(rate_pool, "pool_average")) {
    # ------- Option B: pool_average -------
    # For rate stats, extras can be negative for above-replacement players who
    # are worse than the pool mean.  Pool is computed as sum of POSITIVE extras
    # only (sum(pmax(ex, 0))) so that the denominator is always non-negative and
    # the pvm numerator (contrib_vol) sums to Pool, guaranteeing sum-to-1.
    # Under "clip": contrib_vol = pmax(ex, 0)  → pvm in [0,1], sums to 1.
    # Under "negative": contrib_vol = ex        → positive pvm values sum to 1.
    for (cat in scored_cats) {
      if (cat %in% scored_rate_cats) {
        vol <- volume_of(cat)
        pos_mask <- in_pool & contrib[, cat] > 0 & !is.na(vol) & vol > 0
        reference <- if (any(pos_mask, na.rm = TRUE)) {
          mean(valued[[cat]][pos_mask], na.rm = TRUE)
        } else {
          RS[cat] # fallback
        }
        ex <- rate_extras(cat, reference)
        # Pool = sum of positive extras; guarantees Pool > 0 whenever any
        # player beats the pool mean and avoids cancellation.
        Pool[cat] <- sum(pmax(ex[in_pool], 0), na.rm = TRUE)
        contrib_vol[, cat] <- if (sub_replacement == "clip") pmax(ex, 0) else ex
      } else {
        # Counting stats: same as ip_weighted
        contrib_vol[, cat] <- contrib[, cat]
        Pool[cat] <- sum(pmax(contrib[in_pool, cat], 0), na.rm = TRUE)
      }
    }
  } else {
    # ------- Option C: fixed_baseline -------
    # Same correction as pool_average: Pool = sum(pmax(ex, 0)) to prevent
    # cancellation when above-replacement players straddle the fixed baseline.
    # contrib_vol = pmax(ex, 0) under clip; raw ex under negative.
    for (cat in scored_cats) {
      if (cat %in% scored_rate_cats) {
        ex <- rate_extras(cat, baseline[[cat]])
        Pool[cat]          <- sum(pmax(ex[in_pool], 0), na.rm = TRUE)
        contrib_vol[, cat] <- if (sub_replacement == "clip") pmax(ex, 0) else ex
      } else {
        contrib_vol[, cat] <- contrib[, cat]
        Pool[cat] <- sum(pmax(contrib[in_pool, cat], 0), na.rm = TRUE)
      }
    }
  }

  # Zero-pool check — must fire before division
  pool_ok   <- is.finite(Pool) & Pool > 0
  zero_cats <- intersect(scored_cats[!pool_ok], valued_cats)
  if (length(zero_cats) > 0L) {
    cli::cli_abort(
      c(
        "Pool size is zero for categor{?y/ies} {.val {zero_cats}}.",
        "i" = "All rostered players are sub-replacement in these categories.",
        "i" = "Widen the player pool, lower replacement level, or check projections."
      ),
      class = "rotostats_error_zero_pool",
      call  = rlang::caller_env()
    )
  }

  # ---------------------------------------------------------------------------
  # Step 6 — Compute per-player proportional shares pvm[i, c] (vectorized)
  # ---------------------------------------------------------------------------
  # For all rate_pool options, the numerator is contrib_vol (which equals
  # contrib for counting stats, and volume-weighted contrib / extras for
  # rate stats). Denominator is Pool[c].
  pvm_mat <- matrix(NA_real_, nrow = n_valued, ncol = length(scored_cats))
  colnames(pvm_mat) <- scored_cats

  for (cat in valued_cats) {
    pvm_mat[, cat] <- contrib_vol[, cat] / Pool[cat]
  }

  # Gate cross-side cells to NA: batting cats → NA for pitchers; pitcher cats →
  # NA for batters. Mirrors par() / zar() side-scoped gating.
  for (cat in batting_categories) {
    if (cat %in% colnames(pvm_mat)) pvm_mat[is_pitcher_row, cat] <- NA_real_
  }
  for (cat in pitcher_categories) {
    if (cat %in% colnames(pvm_mat)) pvm_mat[is_batter_row, cat] <- NA_real_
  }

  # ---------------------------------------------------------------------------
  # Step 7 — Sum invariant check (mode-aware warning)
  # ---------------------------------------------------------------------------
  pool_pvm <- pvm_mat[in_pool, , drop = FALSE]
  dev      <- abs(
    colSums(pmax(pool_pvm[, valued_cats, drop = FALSE], 0), na.rm = TRUE) - 1.0
  )

  if (any(dev > 1e-10)) {
    bad_cats <- valued_cats[dev > 1e-10]
    cli::cli_warn(
      c(
        "PVM sum invariant violated for categor{?y/ies}: {.val {bad_cats}}.",
        "i" = "Maximum deviation from 1.0: {.val {max(dev[dev > 1e-10])}}",
        "i" = "Check inputs for floating-point accumulation errors."
      ),
      class = "rotostats_warning_pvm_sum"
    )
  }

  # ---------------------------------------------------------------------------
  # Step 8 — Concentration warning
  # ---------------------------------------------------------------------------
  high_mask <- pool_pvm > 0.25
  if (any(high_mask, na.rm = TRUE)) {
    cli::cli_warn(
      c(
        "{.fn pvm}: {sum(high_mask, na.rm = TRUE)} player-category share{?s} exceed 0.25.",
        "i" = "Maximum share: {.val {max(pool_pvm, na.rm = TRUE)}}",
        "i" = "Review category concentration; consider rebalancing the projection pool."
      ),
      class = "rotostats_warning_pvm_concentration"
    )
  }

  # ---------------------------------------------------------------------------
  # Step 9 — Compute total_pvm (vectorized matrix multiply)
  # ---------------------------------------------------------------------------
  cw_vec      <- as.numeric(cat_weights[scored_cats])
  pvm_mat_for_total <- pvm_mat[, scored_cats, drop = FALSE]
  pvm_mat_for_total[is.na(pvm_mat_for_total)] <- 0
  total_pvm_vec <- as.numeric(pvm_mat_for_total %*% cw_vec)

  # ---------------------------------------------------------------------------
  # Step 10 — Assemble output data frame
  # ---------------------------------------------------------------------------
  result <- .valuation_output(
    source = valued,
    values = c(
      if (include_raw) .value_columns(contrib, "contrib", scored_cats),
      .value_columns(pvm_mat, "pvm", scored_cats),
      list(total_pvm = total_pvm_vec)
    ),
    config = config,
    units = "budget_fraction",
    anchor = "replacement",
    player_type = ifelse(is_pitcher_row, "pitcher", "batter"),
    position = positions,
    rostered = rostered
  )
  # Category weights behind total_pvm; they sum to 1
  attr(result, "cat_pct") <- stats::setNames(cw_vec, scored_cats)

  result
}
