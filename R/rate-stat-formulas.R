# rate-stat-formulas.R — registry + accessor for blended-pool rate-stat formulas
#
# Exports:
#   rate_stat_formulas()   (function; returns RATE_STAT_FORMULAS)
#
# Internal:
#   RATE_STAT_FORMULAS         (named list of formula descriptors)
#   .validate_rate_stat_formulas() (override validator)

# ---------------------------------------------------------------------------
# Internal constant
# ---------------------------------------------------------------------------

#' @noRd
RATE_STAT_FORMULAS <- list(
  ERA = list(
    denominator_col = "IP",
    scale = 9,
    numerator_fn = function(rate, denom) rate * denom / 9,
    direction = "inverse",
    pool_type = "pitcher"
  ),
  WHIP = list(
    denominator_col = "IP",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "inverse",
    pool_type = "pitcher"
  ),
  AVG = list(
    denominator_col = "AB",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "standard",
    pool_type = "batter"
  ),
  FIP = list(
    denominator_col = "IP",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "inverse",
    pool_type = "pitcher"
  ),
  XFIP = list(
    denominator_col = "IP",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "inverse",
    pool_type = "pitcher"
  ),
  SIERA = list(
    denominator_col = "IP",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "inverse",
    pool_type = "pitcher"
  ),
  XERA = list(
    denominator_col = "IP",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "inverse",
    pool_type = "pitcher"
  ),
  "K/9" = list(
    denominator_col = "IP",
    scale = 9,
    numerator_fn = function(rate, denom) rate * denom / 9,
    direction = "standard",
    pool_type = "pitcher"
  ),
  "BB/9" = list(
    denominator_col = "IP",
    scale = 9,
    numerator_fn = function(rate, denom) rate * denom / 9,
    direction = "inverse",
    pool_type = "pitcher"
  ),
  "HR/9" = list(
    denominator_col = "IP",
    scale = 9,
    numerator_fn = function(rate, denom) rate * denom / 9,
    direction = "inverse",
    pool_type = "pitcher"
  ),
  OBP = list(
    source_col = "OBP",
    denominator_col = "PA",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "standard",
    pool_type = "batter"
  ),
  SLG = list(
    source_col = "SLG",
    denominator_col = "AB",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "standard",
    pool_type = "batter"
  ),
  WOBA = list(
    denominator_col = "PA",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "standard",
    pool_type = "batter"
  ),
  BABIP = list(
    denominator_col = "AB",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "standard",
    pool_type = "batter"
  ),
  OPS = list(
    components = list(
      OBP = list(
        denominator_col = "PA",
        scale = 1,
        numerator_fn = function(rate, denom) rate * denom
      ),
      SLG = list(
        denominator_col = "AB",
        scale = 1,
        numerator_fn = function(rate, denom) rate * denom
      )
    ),
    combine = "sum",
    direction = "standard",
    pool_type = "batter"
  ),
  "SO/9" = list(
    source_col = "SO/9",
    denominator_col = "IP",
    scale = 9,
    numerator_fn = function(rate, denom) rate * denom / 9,
    direction = "standard",
    pool_type = "pitcher"
  ),
  "SO/BB" = list(
    source_col = "SO/BB",
    denominator_col = "BB",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "standard",
    pool_type = "pitcher"
  ),
  "K%_BATTER" = list(
    source_col = "K%",
    denominator_col = "PA",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "inverse",
    pool_type = "batter"
  ),
  "K%_PITCHER" = list(
    source_col = "K%",
    denominator_col = "TBF",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "standard",
    pool_type = "pitcher"
  ),
  "BB%_BATTER" = list(
    source_col = "BB%",
    denominator_col = "PA",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "standard",
    pool_type = "batter"
  ),
  "BB%_PITCHER" = list(
    source_col = "BB%",
    denominator_col = "TBF",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "inverse",
    pool_type = "pitcher"
  ),
  "SO%_BATTER" = list(
    source_col = "SO%",
    denominator_col = "PA",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "inverse",
    pool_type = "batter"
  ),
  "SO%_PITCHER" = list(
    source_col = "SO%",
    denominator_col = "TBF",
    scale = 1,
    numerator_fn = function(rate, denom) rate * denom,
    direction = "standard",
    pool_type = "pitcher"
  )
)

# Rate stats with no built-in formula, listed so that sgp() rejects them instead
# of dividing them like counting stats. .is_known_rate_stat() adds the ones it
# can recognize by name (K%, LOB%, H/9).
#' @noRd
RATE_STATS_WITHOUT_FORMULA <- c(
  "ISO", "XBA", "XSLG", "XOBP", "XWOBA", "K/BB", "BB/K", "GB/FB", "HR/FB",
  "WRC+", "WRC_PLUS", "OPS+", "ERA+", "ERA-", "FIP-", "XFIP-"
)

# ---------------------------------------------------------------------------
# Exported function: rate_stat_formulas()
# ---------------------------------------------------------------------------

#' Built-in blended-pool rate-stat formula registry
#'
#' @description
#' Returns the named list of formulas that [sgp()] uses to turn rate stats into
#' standings points. Each entry says which playing-time column weights the rate,
#' how to blend a player into an average team, and whether higher or lower is
#' better.
#'
#' @details
#' ## Single-rate entries
#'
#' Every entry except OPS is a list with these fields. All but `source_col` are
#' required.
#'
#' \describe{
#'   \item{`denominator_col`}{Character scalar. Name of the playing-time
#'     column in `projections` used both as numerator weight and as pool
#'     denominator (e.g., `"IP"` for ERA, `"AB"` for AVG, `"PA"` for OBP).}
#'   \item{`scale`}{Numeric scalar. Multiplicative factor applied when
#'     recomposing the blended rate from the summed numerator and summed
#'     denominator. For ERA and the per-9 stats the scale is `9`; for all others
#'     it is `1`.}
#'   \item{`numerator_fn`}{Function `function(rate, denom) -> numeric`.
#'     Turns a player's rate and playing-time values into the poolable
#'     numerator (e.g., `ER = ERA * IP / 9`).}
#'   \item{`direction`}{Character scalar. Either `"inverse"` (lower is
#'     better, such as ERA) or `"standard"` (higher is better, such as AVG).
#'     `inverse_categories` in [league_config()] overrides it when declared.}
#'   \item{`pool_type`}{Character scalar. Either `"pitcher"` or `"batter"`: the
#'     side the stat is scored on. The pool holds the players on that side with
#'     the most `denominator_col`, as many as the league rosters.}
#'   \item{`source_col`}{Optional character scalar. The column of `projections`
#'     that holds the rate, when it is not named after the category. For example
#'     `K%_BATTER` and `K%_PITCHER` both read `"K%"`.}
#' }
#' Column names are matched in any letter case.
#'
#' ## Multi-component entries
#'
#' OPS is a sum of rates with different denominators, so its entry has
#' `components` in place of `denominator_col`, `scale` and `numerator_fn`. An
#' entry of this kind needs all four fields:
#' \describe{
#'   \item{`components`}{Named list with one element per component. Each name is
#'     the component's column in `projections` (`OBP` and `SLG`), and each element
#'     is a list of that component's own `denominator_col`, `scale` and
#'     `numerator_fn`.}
#'   \item{`combine`}{How the components are put together. Must be `"sum"`.}
#'   \item{`direction`, `pool_type`}{As above, for the stat as a whole.}
#' }
#' [sgp()] computes each component's effect on the team and adds them up. The
#' stat's own column is not read.
#'
#' ## Approximate weights
#'
#' wOBA is weighted by PA and BABIP by AB, as in [rate_stat_denominators()].
#' Both are close to, but not exactly, the stat's own denominator. The built-in
#' entries for both are for batters.
#'
#' ## Custom registries
#'
#' Pass a list of the same shape as `rate_stat_formulas` to [sgp()] to
#' **fully replace** the default registry (for instance to add a custom
#' linear rate stat). The replacement semantics are intentionally symmetric
#' with [sgp_denominators()]'s `inverse_categories` argument: a user override
#' defines the entire effective set, not an augmentation of the package
#' default. Pass `NULL` (the default) to use the package registry.
#'
#' @return A named list. Names are uppercase rate-stat category names, such as
#'   `ERA`, `K/9` and `K%_BATTER`; values are lists as described in Details.
#'
#' @seealso [sgp()], [rate_stat_denominators()]
#'
#' @examples
#' rate_stat_formulas()[["ERA"]]
#'
#' # source_col: the category and its column have different names
#' rate_stat_formulas()[["K%_BATTER"]]$source_col
#'
#' # components: OPS is OBP weighted by PA plus SLG weighted by AB
#' names(rate_stat_formulas()[["OPS"]]$components)
#'
#' @export
rate_stat_formulas <- function() {
  RATE_STAT_FORMULAS
}

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

# Validate a user-supplied rate_stat_formulas override. Aborts with
# rotostats_error_invalid_rate_stat_formula if any entry is malformed.
# Returns the override with names uppercased (preserving slashes).
#' @noRd
.validate_rate_stat_formulas <- function(rsf) {
  if (!is.list(rsf) || is.null(names(rsf)) || any(!nzchar(names(rsf)))) {
    cli::cli_abort(
      "{.arg rate_stat_formulas} must be a named list.",
      class = "rotostats_error_invalid_rate_stat_formula"
    )
  }

  for (cat in names(rsf)) {
    entry <- rsf[[cat]]
    if (!is.list(entry)) {
      cli::cli_abort(
        "Entry {.val {cat}} in {.arg rate_stat_formulas} must be a list, not {.cls {class(entry)[1L]}}.",
        class = "rotostats_error_invalid_rate_stat_formula"
      )
    }

    has_components <- !is.null(entry$components)
    has_denom      <- !is.null(entry$denominator_col)

    if (has_components && has_denom) {
      cli::cli_abort(
        "Entry {.val {cat}}: must not have both {.field components} and {.field denominator_col}.",
        class = "rotostats_error_invalid_rate_stat_formula"
      )
    }

    if (has_components) {
      .validate_multicomponent_entry(cat, entry)
    } else {
      .validate_single_component_entry(cat, entry)
    }
  }

  names(rsf) <- toupper(names(rsf))
  lapply(rsf, .uppercase_formula_cols)
}

# Projection and history column names are uppercased before lookup, so the
# column names in a registry entry must be too.
#' @noRd
.uppercase_formula_cols <- function(entry) {
  for (field in intersect(c("source_col", "denominator_col"), names(entry))) {
    if (is.character(entry[[field]])) {
      entry[[field]] <- toupper(entry[[field]])
    }
  }
  if (!is.null(entry$components)) {
    names(entry$components) <- toupper(names(entry$components))
    entry$components <- lapply(entry$components, .uppercase_formula_cols)
  }
  entry
}

#' @noRd
.validate_single_component_entry <- function(cat, entry) {
  required <- c("denominator_col", "scale", "numerator_fn", "direction", "pool_type")
  missing_fields <- setdiff(required, names(entry))
  if (length(missing_fields) > 0L) {
    cli::cli_abort(
      "Entry {.val {cat}} is missing required field(s): {.val {missing_fields}}.",
      class = "rotostats_error_invalid_rate_stat_formula"
    )
  }
  if (!is.character(entry$denominator_col) ||
      length(entry$denominator_col) != 1L ||
      !nzchar(entry$denominator_col)) {
    cli::cli_abort(
      "Entry {.val {cat}}: {.field denominator_col} must be a non-empty character scalar.",
      class = "rotostats_error_invalid_rate_stat_formula"
    )
  }
  if (!is.numeric(entry$scale) || length(entry$scale) != 1L || !is.finite(entry$scale)) {
    cli::cli_abort(
      "Entry {.val {cat}}: {.field scale} must be a finite numeric scalar.",
      class = "rotostats_error_invalid_rate_stat_formula"
    )
  }
  if (!is.function(entry$numerator_fn)) {
    cli::cli_abort(
      "Entry {.val {cat}}: {.field numerator_fn} must be a function.",
      class = "rotostats_error_invalid_rate_stat_formula"
    )
  }
  if (!identical(entry$direction, "inverse") && !identical(entry$direction, "standard")) {
    cli::cli_abort(
      "Entry {.val {cat}}: {.field direction} must be {.val inverse} or {.val standard}, not {.val {entry$direction}}.",
      class = "rotostats_error_invalid_rate_stat_formula"
    )
  }
  if (!identical(entry$pool_type, "pitcher") && !identical(entry$pool_type, "batter")) {
    cli::cli_abort(
      "Entry {.val {cat}}: {.field pool_type} must be {.val pitcher} or {.val batter}, not {.val {entry$pool_type}}.",
      class = "rotostats_error_invalid_rate_stat_formula"
    )
  }
  if (!is.null(entry$source_col)) {
    if (!is.character(entry$source_col) ||
        length(entry$source_col) != 1L ||
        !nzchar(entry$source_col)) {
      cli::cli_abort(
        "Entry {.val {cat}}: {.field source_col} must be a non-empty character scalar when supplied.",
        class = "rotostats_error_invalid_rate_stat_formula"
      )
    }
  }
  invisible(NULL)
}

#' @noRd
.validate_multicomponent_entry <- function(cat, entry) {
  required_top <- c("components", "combine", "direction", "pool_type")
  missing_fields <- setdiff(required_top, names(entry))
  if (length(missing_fields) > 0L) {
    cli::cli_abort(
      "Multi-component entry {.val {cat}} is missing required field(s): {.val {missing_fields}}.",
      class = "rotostats_error_invalid_rate_stat_formula"
    )
  }
  if (!identical(entry$combine, "sum")) {
    cli::cli_abort(
      "Multi-component entry {.val {cat}}: {.field combine} must be {.val sum}, not {.val {entry$combine}}.",
      class = "rotostats_error_invalid_rate_stat_formula"
    )
  }
  if (!identical(entry$direction, "inverse") && !identical(entry$direction, "standard")) {
    cli::cli_abort(
      "Multi-component entry {.val {cat}}: {.field direction} must be {.val inverse} or {.val standard}.",
      class = "rotostats_error_invalid_rate_stat_formula"
    )
  }
  if (!identical(entry$pool_type, "pitcher") && !identical(entry$pool_type, "batter")) {
    cli::cli_abort(
      "Multi-component entry {.val {cat}}: {.field pool_type} must be {.val pitcher} or {.val batter}.",
      class = "rotostats_error_invalid_rate_stat_formula"
    )
  }
  if (!is.list(entry$components) || is.null(names(entry$components)) ||
      any(!nzchar(names(entry$components)))) {
    cli::cli_abort(
      "Multi-component entry {.val {cat}}: {.field components} must be a named list.",
      class = "rotostats_error_invalid_rate_stat_formula"
    )
  }
  required_child <- c("denominator_col", "scale", "numerator_fn")
  for (child_name in names(entry$components)) {
    child <- entry$components[[child_name]]
    if (!is.list(child)) {
      cli::cli_abort(
        "Multi-component entry {.val {cat}}: child {.val {child_name}} must be a list.",
        class = "rotostats_error_invalid_rate_stat_formula"
      )
    }
    miss_child <- setdiff(required_child, names(child))
    if (length(miss_child) > 0L) {
      cli::cli_abort(
        "Multi-component entry {.val {cat}}: child {.val {child_name}} is missing field(s): {.val {miss_child}}.",
        class = "rotostats_error_invalid_rate_stat_formula"
      )
    }
  }
  invisible(NULL)
}

#' @noRd
.resolve_source_col <- function(rsf, cat) {
  entry <- rsf[[cat]]
  if (!is.null(entry$source_col) && nzchar(entry$source_col)) {
    return(entry$source_col)
  }
  cat
}

# Whether each uppercase category name is a rate stat, with or without a formula.
#' @noRd
.is_known_rate_stat <- function(cats) {
  known <- c(
    names(RATE_STAT_FORMULAS),
    names(.rate_volume_cols(toupper(names(RATE_STAT_DENOMINATORS)), "batter")),
    RATE_STATS_WITHOUT_FORMULA
  )
  cats %in% known | grepl("%|/9$", cats)
}
