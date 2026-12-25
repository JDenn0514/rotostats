# replacement_params.R — exported defaults and rate-stat denominator lookup
#
# Exports:
#   default_replacement_params  (named list)
#   rate_stat_denominators()    (function; returns RATE_STAT_DENOMINATORS)

# ---------------------------------------------------------------------------
# Internal constant
# ---------------------------------------------------------------------------

#' @noRd
RATE_STAT_DENOMINATORS <- c(
  AVG = "AB",
  OBP = "PA",
  SLG = "AB",
  OPS = "PA",
  ERA = "IP",
  WHIP = "IP",
  "K/9" = "IP",
  "BB/9" = "IP",
  "HR/9" = "IP",
  SVHD = "G",
  QS = "GS",
  "K%" = "PA",
  "BB%" = "PA",
  wOBA = "PA",
  xFIP = "IP",
  SIERA = "IP",
  FIP = "IP",
  xERA = "IP",
  "SO/9" = "IP",
  "SO/BB" = "BB",
  "K%_BATTER" = "PA",
  "K%_PITCHER" = "TBF",
  "BB%_BATTER" = "PA",
  "BB%_PITCHER" = "TBF",
  "SO%_BATTER" = "PA",
  "SO%_PITCHER" = "TBF",
  BABIP = "AB"
)

# Entries in RATE_STAT_DENOMINATORS that are season totals, not rates. They are
# never volume-weighted.
#' @noRd
NON_RATE_DENOMINATOR_ENTRIES <- c("SVHD", "QS")

# ---------------------------------------------------------------------------
# Internal helpers shared by replacement_level(), zaa(), zar(), pvm(), par()
# ---------------------------------------------------------------------------

# Volume (playing-time) column for each scored rate stat.
#
# Args:
#   cats        character vector of uppercase category names from one side
#   side        "batter" or "pitcher"; only matters for the bare K% / BB% names,
#               whose denominator is PA for batters and TBF for pitchers
#   overrides   optional named character vector (uppercase names), e.g. the
#               user's `rate_denominators`
#
# Returns: named character vector, one element per rate stat in `cats`.
# Counting stats are absent from the result.
#' @noRd
.rate_volume_cols <- function(cats, side, overrides = NULL) {
  lookup <- RATE_STAT_DENOMINATORS
  names(lookup) <- toupper(names(lookup))
  lookup <- lookup[!names(lookup) %in% NON_RATE_DENOMINATOR_ENTRIES]
  if (identical(side, "pitcher")) {
    lookup[c("K%", "BB%")] <- "TBF"
  }
  lookup[names(overrides)] <- toupper(overrides)
  lookup[intersect(cats, names(lookup))]
}

# Add a category-named column (e.g. K%_BATTER) copied from the projection
# column that holds it (e.g. K%) when only the latter is present.
#' @noRd
.add_rate_source_cols <- function(df, cats) {
  for (cat in toupper(cats)) {
    src <- .resolve_source_col(RATE_STAT_FORMULAS, cat)
    df_cols <- toupper(names(df))
    if (src != cat && !cat %in% df_cols && src %in% df_cols) {
      df[[cat]] <- df[[which(df_cols == src)[1L]]]
    }
  }
  df
}

# Component rates of scored multi-component stats (OBP and SLG for OPS) with
# their volume columns, as a named character vector. sgp() needs these on
# replacement rows even when the components are not scored themselves.
#' @noRd
.rate_component_cols <- function(cats) {
  out <- character(0L)
  for (cat in cats) {
    comps <- RATE_STAT_FORMULAS[[cat]]$components
    for (nm in names(comps)) out[nm] <- comps[[nm]]$denominator_col
  }
  out
}

# ---------------------------------------------------------------------------
# Exported list: default_replacement_params
# ---------------------------------------------------------------------------

#' Default parameters for replacement_level()
#'
#' @description
#' Named list of the numeric constants used by `replacement_level()`.
#' Override specific entries via `replacement_params = list(band_width_K = 2L)`.
#'
#' @format A named list with nine elements.  Those marked with an argument name
#'   can also be set by that argument of `replacement_level()`, which wins when
#'   both are given.
#'   \describe{
#'     \item{`band_width_K`}{Integer, default 3L.  Band half-width K
#'       (`band_width`).}
#'     \item{`cliff_threshold`}{Numeric, default 1.5.  Smallest gap that counts
#'       as a cliff with `cliff_method = "mad"`, in MADs (`cliff_threshold`).}
#'     \item{`cliff_min_n`}{Integer, default 4L.  Fewest players below the
#'       boundary for cliff detection to run.}
#'     \item{`sp_ip_threshold`}{Numeric, default 100.  IP cutoff for SP vs. RP
#'       inference (`sp_ip_threshold`).}
#'     \item{`sp_rp_split_default`}{Named numeric, default
#'       `c(SP = 0.60, RP = 0.40)`; must add up to 1.  Splits `pitcher_slots`
#'       when the league gives a single number.}
#'     \item{`ip_ab_divergence_tol`}{Numeric, default 0.15.  How far, as a
#'       fraction, projected team IP or AB may be from `league_history` before
#'       `verbose = TRUE` warns about it.}
#'     \item{`convergence_eps`}{Numeric, default 0.01.  Convergence tolerance
#'       (`tol`).}
#'     \item{`convergence_max_iter`}{Integer, default 25L.  Maximum passes
#'       (`max_iter`).}
#'     \item{`cycle_history_window`}{Integer from 2 to 50, default 5L.  How many
#'       passes back repeated position assignments are looked for.}
#'   }
#'
#' @seealso `replacement_level()`, `rate_stat_denominators()`
#'
#' @export
default_replacement_params <- list(
  band_width_K = 3L,
  cliff_threshold = 1.5,
  cliff_min_n = 4L,
  sp_ip_threshold = 100,
  sp_rp_split_default = c(SP = 0.60, RP = 0.40),
  ip_ab_divergence_tol = 0.15,
  convergence_eps = 0.01,
  convergence_max_iter = 25L,
  cycle_history_window = 5L
)

# replacement_level() arguments that set an entry of default_replacement_params
#' @noRd
REPLACEMENT_PARAM_ARGS <- c(
  band_width_K = "band_width",
  cliff_threshold = "cliff_threshold",
  sp_ip_threshold = "sp_ip_threshold",
  convergence_max_iter = "max_iter",
  convergence_eps = "tol"
)

# Defaults with the caller's `replacement_params` and the top-level arguments
# applied, in that order.
#
# Args:
#   replacement_params  named list from the caller
#   given               list keyed by argument name; NULL for an argument that
#                       was not given
#   call                environment errors are reported from
#
# Returns: list with the entries of default_replacement_params, all valid
#' @noRd
.resolve_replacement_params <- function(replacement_params, given, call) {
  checkmate::assert_list(replacement_params)
  entries <- names(replacement_params)
  if (is.null(entries)) {
    entries <- rep("", length(replacement_params))
  }
  known <- names(default_replacement_params)
  unknown <- setdiff(entries, known)
  if (length(unknown) > 0L || anyDuplicated(entries)) {
    problem <- if (length(unknown) == 0L) {
      "Repeated: {.val {unique(entries[duplicated(entries)])}}."
    } else if ("" %in% unknown) {
      "Every entry needs a name."
    } else {
      "Unknown: {.val {unknown}}."
    }
    cli::cli_abort(
      c(
        "{.arg replacement_params} must be a list of named {.fn replacement_level} parameters.",
        "x" = problem,
        "i" = "Available: {.val {known}}."
      ),
      class = "rotostats_error_invalid_parameter",
      call = call
    )
  }

  params <- default_replacement_params
  params[entries] <- replacement_params
  labels <- stats::setNames(paste0("replacement_params$", known), known)
  for (entry in names(REPLACEMENT_PARAM_ARGS)) {
    arg <- REPLACEMENT_PARAM_ARGS[[entry]]
    if (!is.null(given[[arg]])) {
      params[[entry]] <- given[[arg]]
      labels[[entry]] <- arg
    }
  }

  check <- function(entry, assertion, ...) {
    assertion(params[[entry]], ..., .var.name = labels[[entry]])
  }
  check("band_width_K", checkmate::assert_int, lower = 1L)
  check("cliff_threshold", checkmate::assert_number, lower = 0)
  check("cliff_min_n", checkmate::assert_int, lower = 1L)
  check("sp_ip_threshold", checkmate::assert_number, lower = 0, finite = TRUE)
  check("ip_ab_divergence_tol", checkmate::assert_number, lower = 0)
  check("convergence_eps", checkmate::assert_number, lower = 0)
  check("convergence_max_iter", checkmate::assert_int, lower = 1L)
  check("cycle_history_window", checkmate::assert_int, lower = 2L, upper = 50L)

  split <- params$sp_rp_split_default
  check(
    "sp_rp_split_default", checkmate::assert_numeric,
    lower = 0, upper = 1, any.missing = FALSE, len = 2L
  )
  if (!setequal(names(split), c("SP", "RP")) || abs(sum(split) - 1) > 1e-8) {
    cli::cli_abort(
      c(
        "{.code replacement_params$sp_rp_split_default} must give the {.val SP} and {.val RP} shares, adding up to 1.",
        "i" = "For example {.code c(SP = 0.7, RP = 0.3)}."
      ),
      class = "rotostats_error_invalid_parameter",
      call = call
    )
  }
  params
}

# ---------------------------------------------------------------------------
# Exported function: rate_stat_denominators()
# ---------------------------------------------------------------------------

#' Built-in rate-stat denominator lookup
#'
#' @description
#' Returns the named character vector mapping rate-stat category names to
#' their denominator column (e.g., `ERA -> "IP"`, `AVG -> "AB"`). Supply
#' `rate_denominators` to [replacement_level()] to add or override entries.
#'
#' @details
#' The built-in lookup covers all standard rotisserie rate stats and is shared
#' by [replacement_level()], [replacement_from_prices()], [zaa()], [zar()], and
#' [pvm()]. A scored category that is not in the lookup is treated as a counting
#' stat; supply `rate_denominators = c(MyStat = "PA")` to [replacement_level()]
#' to have it weighted by volume there and in the functions that use the result.
#' For pitchers, the bare names `K%` and `BB%` use `TBF` instead of `PA`.
#' `SVHD` and `QS` are listed for reference but are season totals. They are not
#' volume-weighted unless `rate_denominators` names them.
#'
#' @return A named character vector. Names are rate-stat category names;
#'   values are the denominator column name in the `projections` data frame.
#'
#' @seealso [replacement_level()], [default_replacement_params],
#'   [rate_stat_formulas()] for the formulas [sgp()] and [par()] use
#'
#' @examples
#' rate_stat_denominators()
#'
#' @export
rate_stat_denominators <- function() {
  RATE_STAT_DENOMINATORS
}
