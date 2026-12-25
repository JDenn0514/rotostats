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
#' Named list of all numeric constants used by `replacement_level()`.
#' Override specific entries via `replacement_params = list(band_width_K = 2L)`.
#'
#' @format A named list with ten elements: `band_width_K` (integer, default
#'   3L, band half-width K), `cliff_threshold` (numeric, default 1.5, MAD
#'   threshold multiplier), `cliff_min_n` (integer, default 4L, minimum lower
#'   band players for cliff detection), `sp_ip_threshold` (numeric, default
#'   100, IP cutoff for SP vs. RP inference), `sp_rp_split_default` (named
#'   numeric, default c(SP=0.60, RP=0.40)), `ip_ab_divergence_tol` (numeric,
#'   default 0.15, fractional IP/AB divergence tolerance),
#'   `calibration_min_n` (integer, default 15L, minimum dollar-one pool
#'   size), `convergence_eps` (numeric, default 0.01, SGP convergence
#'   tolerance), `convergence_max_iter` (integer, default 25L, max passes),
#'   `cycle_history_window` (integer, default 5L, rolling assignment-hash
#'   history window depth for higher-order cycle detection).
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
  calibration_min_n = 15L,
  convergence_eps = 0.01,
  convergence_max_iter = 25L,
  cycle_history_window = 5L
)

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
#' by [replacement_level()], [zaa()], [zar()], and [pvm()]. A scored category
#' that is not in the lookup is treated as a counting stat (simple mean);
#' supply `rate_denominators = c(MyStat = "PA")` to [replacement_level()] to
#' have its replacement line volume-weighted. `SVHD` and `QS` are listed for
#' reference but are season totals and are never volume-weighted.
#'
#' @return A named character vector. Names are rate-stat category names;
#'   values are the denominator column name in the `projections` data frame.
#'
#' @seealso [replacement_level()], [default_replacement_params]
#'
#' @examples
#' rate_stat_denominators()
#'
#' @export
rate_stat_denominators <- function() {
  RATE_STAT_DENOMINATORS
}
