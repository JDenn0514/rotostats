# league_config() — structural settings of a rotisserie league
#
# Holds only structural league settings. Algorithmic choices
# (denominator_method, rate_conversion, weights) stay as function-level
# parameters on the functions that consume them.

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

#' @noRd
CANONICAL_CATEGORIES <- c(
  CANONICAL_BATTING_CATEGORIES,
  CANONICAL_PITCHER_CATEGORIES
)

#' @noRd
PRIMARY_BATTER_SLOTS <- c("C", "1B", "2B", "3B", "SS", "OF", "DH")

#' @noRd
COMBO_BATTER_SLOTS <- c("UTIL", "MI", "CI")

#' @noRd
VALID_PITCHER_SLOT_NAMES <- c("SP", "RP")

#' @noRd
VALID_LEAGUE_TYPES <- c("mixed", "AL", "NL")

#' @noRd
VALID_KEEPER_METHODS <- c("salary_adjust", "none")

# ---------------------------------------------------------------------------
# Main constructor
# ---------------------------------------------------------------------------

#' League configuration for rotisserie valuation
#'
#' @description
#' Builds a validated S3 list that captures the structural settings of a
#' rotisserie league: team count, roster shape, scoring format, budget, and
#' keeper status. Passed as `config` to all downstream valuation functions
#' ([sgp_denominators()], `sgp()`, `replacement_level()`, `dollar_values()`,
#' `par()`). Construct once per league and reuse.
#'
#' Structural only — algorithmic choices (denominator method, rate conversion,
#' weights) remain as arguments on the functions that consume them.
#'
#' @param n_teams Positive integer. Number of teams in the league. Default 12.
#' @param roster_slots Named integer vector of batter roster slots by position:
#'   `C`, `1B`, `2B`, `3B`, `SS`, `OF`, `DH`, and the combo slots `UTIL`, `MI`,
#'   `CI`. Each name may appear once. Include the combo slots: the players who
#'   fill them are rostered and priced. They do not count toward pool sizes,
#'   because each player is valued at a position of their own, so at least one
#'   other slot is needed unless no batting categories are scored. Positions
#'   with zero slots may be omitted.
#' @param pitcher_slots Either a single integer (total pitcher slots per team;
#'   SP/RP split inferred downstream) or a named integer vector with names
#'   from `c("SP", "RP")`. The total must be at least 1 unless no pitcher
#'   categories are scored. Default `9L`.
#' @param batting_categories Character vector of scored batting categories.
#'   Normalized to uppercase. Required. Validates against
#'   `CANONICAL_BATTING_CATEGORIES`; categories belonging to the canonical
#'   pitcher list emit `rotostats_warning_category_side_mismatch`. May be
#'   `character(0)` if the league scores only pitching; see [dollar_values()]
#'   for how such a league is priced. No category may be listed twice, on one
#'   side or across both.
#' @param pitcher_categories Character vector of scored pitcher categories.
#'   Normalized to uppercase. Required. Validates against
#'   `CANONICAL_PITCHER_CATEGORIES`; categories belonging to the canonical
#'   batting list emit `rotostats_warning_category_side_mismatch`. May be
#'   `character(0)` if the league scores only batting.
#' @param inverse_categories Optional character vector of scoring category
#'   names where a lower value is better (lower-is-better categories, e.g.,
#'   ERA, WHIP, FIP). Normalized to uppercase at construction. Every element
#'   must be a scored category; unknown names abort with
#'   `rotostats_error_invalid_inverse_categories`. A declared set replaces the
#'   default list ([inverse_categories()]) in [sgp_denominators()], [sgp()],
#'   [par()], [zaa()], [zar()], [pvm()], and [replacement_level()], so include
#'   every lower-is-better category the league scores, e.g.
#'   `c("ERA", "WHIP", "L")`. `NULL` (default) uses the default list.
#'   `character(0)` is not valid.
#' @param league_type One of `"mixed"`, `"AL"`, `"NL"`. Default `"mixed"`.
#'   Controls downstream player-pool filtering: `"AL"` / `"NL"` cause
#'   [replacement_level()] to drop rows where `projections$LEAGUE` does not
#'   match before computing the replacement pool. `"mixed"` keeps both leagues.
#'   A `DH` slot is allowed in every league type.
#' @param budget Positive integer. Per-team auction budget in dollars.
#'   Default `260L`.
#' @param budget_split Numeric in `(0, 1)`. Fraction of the total league
#'   budget devoted to batters. Default `0.60`.
#' @param keeper Controls keeper handling in [dollar_values()]. `FALSE`
#'   (default) = redraft; `TRUE` = keeper league with
#'   `method = "salary_adjust"` and `salary_col = "salary"`; or a named list
#'   with
#'   \describe{
#'     \item{`is_keeper`}{`TRUE`, or `FALSE` for a redraft league, in which
#'       case the other fields are ignored. Required.}
#'     \item{`method`}{`"salary_adjust"` reprices the players still up for
#'       auction, see [adjust_keeper_inflation()]; `"none"` only marks the
#'       keepers. Required when `is_keeper = TRUE`.}
#'     \item{`salary_col`}{Column of the `keepers` table that holds contract
#'       salaries. Default `"salary"`.}
#'     \item{`keeper_col`}{Optional name of a yes/no keeper flag. Not used by
#'       `dollar_values()`.}
#'   }
#'
#' @return An S3 object of class `c("league_config", "list")` with the
#'   resolved and validated settings.
#'
#' @seealso [league_history()], [sgp_denominators()]
#' @export
#' @examples
#' lg <- league_config(
#'   n_teams            = 12L,
#'   roster_slots       = c(C = 1, "1B" = 1, "2B" = 1, "3B" = 1,
#'                          SS = 1, OF = 5, UTIL = 1),
#'   pitcher_slots      = c(SP = 6L, RP = 3L),
#'   batting_categories = c("R", "HR", "RBI", "SB", "AVG"),
#'   pitcher_categories = c("W", "K", "SV", "ERA", "WHIP")
#' )
#' print(lg)
league_config <- function(
  n_teams = 12L,
  roster_slots,
  pitcher_slots = 9L,
  batting_categories,
  pitcher_categories,
  inverse_categories = NULL,
  league_type = "mixed",
  budget = 260L,
  budget_split = 0.60,
  keeper = FALSE
) {
  n_teams       <- validate_n_teams(n_teams)
  league_type   <- validate_league_type(league_type)
  roster_slots  <- validate_roster_slots(roster_slots)
  pitcher_slots <- validate_pitcher_slots(pitcher_slots)
  budget        <- validate_budget(budget)
  budget_split  <- validate_budget_split(budget_split)

  # Required args: surface a classed error rather than R's generic
  # "missing, with no default" so callers can catch it like other category
  # validation failures.
  if (missing(batting_categories)) {
    cli::cli_abort(
      "{.arg batting_categories} is required.",
      class = "rotostats_error_invalid_categories"
    )
  }
  if (missing(pitcher_categories)) {
    cli::cli_abort(
      "{.arg pitcher_categories} is required.",
      class = "rotostats_error_invalid_categories"
    )
  }

  batting_categories <- validate_batting_categories(batting_categories)
  pitcher_categories <- validate_pitcher_categories(pitcher_categories)

  # Results have one column per category name, so a name cannot be on both sides.
  shared <- intersect(batting_categories, pitcher_categories)
  if (length(shared) > 0L) {
    cli::cli_abort(
      c(
        "{.val {shared}} {?is/are} in both {.arg batting_categories} and {.arg pitcher_categories}.",
        "i" = "Give each side its own name, e.g. {.val K%_BATTER} and {.val K%_PITCHER}."
      ),
      class = "rotostats_error_invalid_categories"
    )
  }

  # Convenience union — canonical order is batting first, then pitcher.
  categories <- c(batting_categories, pitcher_categories)

  if (length(categories) == 0L) {
    cli::cli_abort(
      c(
        "At least one scored category is required.",
        i = "Supply categories via {.arg batting_categories}, {.arg pitcher_categories}, or both."
      ),
      class = "rotostats_error_invalid_categories"
    )
  }

  check_slot_totals(
    roster_slots, pitcher_slots, batting_categories, pitcher_categories
  )

  inverse_categories <- validate_inverse_categories(
    inverse_categories,
    categories
  )
  keeper       <- resolve_keeper(keeper)

  structure(
    list(
      n_teams            = n_teams,
      roster_slots       = roster_slots,
      pitcher_slots      = pitcher_slots,
      batting_categories = batting_categories,
      pitcher_categories = pitcher_categories,
      categories         = categories,
      inverse_categories = inverse_categories,
      league_type        = league_type,
      budget             = budget,
      budget_split       = budget_split,
      keeper             = keeper
    ),
    class = c("league_config", "list")
  )
}

# ---------------------------------------------------------------------------
# Validators
# ---------------------------------------------------------------------------

# Round numbers that are whole up to floating-point error, keeping names.
#
# Returns NULL if any element is not whole, not finite, or too large for an
# integer.
#' @noRd
.as_whole <- function(x) {
  if (!is.numeric(x) || !all(is.finite(x))) {
    return(NULL)
  }
  out <- round(x)
  tol <- sqrt(.Machine$double.eps) * pmax(1, abs(x))
  if (any(abs(x - out) > tol) || any(abs(out) > .Machine$integer.max)) {
    return(NULL)
  }
  stats::setNames(as.integer(out), names(x))
}

#' @noRd
validate_n_teams <- function(n_teams) {
  out <- .as_whole(n_teams)
  if (length(out) != 1L || out <= 0L) {
    cli::cli_abort(
      "{.arg n_teams} must be a single positive integer; got {.val {n_teams}}.",
      class = "rotostats_error_invalid_n_teams"
    )
  }
  unname(out)
}

#' @noRd
validate_roster_slots <- function(roster_slots) {
  abort <- function(message) {
    cli::cli_abort(
      message,
      class = "rotostats_error_invalid_roster_slots",
      .envir = rlang::caller_env()
    )
  }
  out <- .as_whole(roster_slots)
  nms <- names(out)
  if (is.null(nms) || any(out < 0L)) {
    abort(
      "{.arg roster_slots} must be a named integer vector of non-negative slot counts."
    )
  }

  valid <- c(PRIMARY_BATTER_SLOTS, COMBO_BATTER_SLOTS)
  bad <- setdiff(nms, valid)
  if (length(bad) > 0L) {
    abort(c(
      "Unrecognized slot{?s} in {.arg roster_slots}: {.val {bad}}.",
      "i" = "Valid slots: {.val {valid}}."
    ))
  }
  repeated <- unique(nms[duplicated(nms)])
  if (length(repeated) > 0L) {
    abort(c(
      "{.arg roster_slots} lists {.val {repeated}} more than once.",
      "i" = "Give each position one total."
    ))
  }
  out
}

#' @noRd
validate_pitcher_slots <- function(pitcher_slots) {
  abort <- function(detail = NULL) {
    cli::cli_abort(
      c(
        paste0(
          "{.arg pitcher_slots} must be a single integer or a named ",
          "integer vector with names from {.val SP} / {.val RP}."
        ),
        detail
      ),
      class = "rotostats_error_invalid_pitcher_slots",
      .envir = rlang::caller_env()
    )
  }

  out <- .as_whole(pitcher_slots)
  if (is.null(out) || any(out < 0L)) {
    abort()
  }
  nms <- names(out)
  if (is.null(nms) && length(out) != 1L) {
    abort()
  }
  bad <- setdiff(nms, VALID_PITCHER_SLOT_NAMES)
  if (length(bad) > 0L) {
    abort(c("i" = "Unrecognized name{?s}: {.val {bad}}."))
  }
  repeated <- unique(nms[duplicated(nms)])
  if (length(repeated) > 0L) {
    abort(c("x" = "{.val {repeated}} is listed more than once."))
  }
  out
}

# A side that scores categories needs a player pool to value. A side that
# scores none may have no slots.
#' @noRd
check_slot_totals <- function(
  roster_slots,
  pitcher_slots,
  batting_categories,
  pitcher_categories,
  call = rlang::caller_env()
) {
  primary <- names(roster_slots) %in% PRIMARY_BATTER_SLOTS
  if (length(batting_categories) > 0L && sum(roster_slots[primary]) == 0L) {
    cli::cli_abort(
      c(
        "{.arg roster_slots} must have at least one slot at a position when batting categories are scored.",
        "i" = "Positions: {.val {PRIMARY_BATTER_SLOTS}}. {.val {COMBO_BATTER_SLOTS}} do not count toward pool sizes."
      ),
      class = "rotostats_error_invalid_roster_slots",
      call = call
    )
  }
  if (length(pitcher_categories) > 0L && sum(pitcher_slots) == 0L) {
    cli::cli_abort(
      "{.arg pitcher_slots} must total at least 1 when pitcher categories are scored.",
      class = "rotostats_error_invalid_pitcher_slots",
      call = call
    )
  }
}

#' @noRd
validate_league_type <- function(league_type) {
  if (
    !is.character(league_type) ||
      length(league_type) != 1L ||
      !(league_type %in% VALID_LEAGUE_TYPES)
  ) {
    cli::cli_abort(
      "{.arg league_type} must be one of {.val {VALID_LEAGUE_TYPES}}; got {.val {league_type}}.",
      class = "rotostats_error_invalid_league_type"
    )
  }
  league_type
}

#' @noRd
validate_budget <- function(budget) {
  out <- .as_whole(budget)
  if (length(out) != 1L || out <= 0L) {
    cli::cli_abort(
      "{.arg budget} must be a single positive integer; got {.val {budget}}.",
      class = "rotostats_error_invalid_budget"
    )
  }
  unname(out)
}

#' @noRd
validate_budget_split <- function(budget_split) {
  ok <- is.numeric(budget_split) &&
    length(budget_split) == 1L &&
    !is.na(budget_split) &&
    budget_split > 0 &&
    budget_split < 1
  if (!ok) {
    cli::cli_abort(
      "{.arg budget_split} must be a single numeric value strictly in (0, 1); got {.val {budget_split}}.",
      class = "rotostats_error_invalid_budget_split"
    )
  }
  as.numeric(budget_split)
}

#' @noRd
validate_side_categories <- function(
  cats,
  arg_name,
  canonical_for_side,
  canonical_for_other_side
) {
  if (!is.character(cats) || any(is.na(cats))) {
    cli::cli_abort(
      c(
        "{.arg {arg_name}} must be a character vector (may be empty).",
        i = "Received: {.val {cats}}."
      ),
      class = "rotostats_error_invalid_categories"
    )
  }
  cats_upper <- toupper(cats)

  repeated <- unique(cats_upper[duplicated(cats_upper)])
  if (length(repeated) > 0L) {
    cli::cli_abort(
      "{.arg {arg_name}} lists {.val {repeated}} more than once.",
      class = "rotostats_error_invalid_categories"
    )
  }

  # Side-mismatch warning: a category present here that the canonical lists
  # assign to the other side. Doesn't block — leagues can score odd combos —
  # but loudly surfaces typos like batting_categories = c("HR", "ERA").
  misplaced <- intersect(cats_upper, canonical_for_other_side)
  if (length(misplaced)) {
    cli::cli_warn(
      c(
        "{.val {misplaced}} {?is/are} normally scored on the other side; \\
         appearing in {.arg {arg_name}}.",
        i = "If this is intentional, ignore this warning."
      ),
      class = "rotostats_warning_category_side_mismatch"
    )
  }

  # Unknown-category warning: not in either canonical list.
  unknown <- setdiff(
    cats_upper,
    union(canonical_for_side, canonical_for_other_side)
  )
  if (length(unknown)) {
    cli::cli_warn(
      c(
        "Unrecognized {.arg {arg_name}}: {.val {unknown}}.",
        i = "Accepted but unvalidated against canonical lists."
      ),
      class = "rotostats_warning_unknown_category"
    )
  }

  cats_upper
}

#' @noRd
validate_batting_categories <- function(cats) {
  validate_side_categories(
    cats,
    arg_name                 = "batting_categories",
    canonical_for_side       = CANONICAL_BATTING_CATEGORIES,
    canonical_for_other_side = CANONICAL_PITCHER_CATEGORIES
  )
}

#' @noRd
validate_pitcher_categories <- function(cats) {
  validate_side_categories(
    cats,
    arg_name                 = "pitcher_categories",
    canonical_for_side       = CANONICAL_PITCHER_CATEGORIES,
    canonical_for_other_side = CANONICAL_BATTING_CATEGORIES
  )
}

#' @noRd
validate_inverse_categories <- function(x, categories) {
  # NULL is valid: user is declaring no override; downstream falls through
  # to package lookup.
  if (is.null(x)) {
    return(NULL)
  }

  # Must be a character vector.
  if (!is.character(x) || length(x) == 0L) {
    cli::cli_abort(
      paste0(
        "{.arg inverse_categories} must be a non-empty character vector or ",
        "{.code NULL}; got {.cls {class(x)}}."
      ),
      class = "rotostats_error_invalid_inverse_categories"
    )
  }

  # Normalize to uppercase.
  x_upper <- toupper(x)

  # Membership check: every element must appear in config$categories.
  bad <- setdiff(x_upper, categories)
  if (length(bad) > 0L) {
    n_bad <- length(bad)
    cli::cli_abort(
      c(
        "{n_bad} element{?s} of {.arg inverse_categories} not in {.arg categories}.",
        "x" = "Invalid: {.val {bad}}",
        "i" = "Valid categories: {.val {categories}}"
      ),
      class = "rotostats_error_invalid_inverse_categories"
    )
  }

  unique(x_upper)
}

#' @noRd
resolve_keeper <- function(keeper) {
  if (isFALSE(keeper)) {
    return(FALSE)
  }

  if (isTRUE(keeper)) {
    return(list(
      is_keeper = TRUE,
      method = "salary_adjust",
      keeper_col = "is_keeper",
      salary_col = "salary"
    ))
  }

  if (!is.list(keeper)) {
    cli::cli_abort(
      "{.arg keeper} must be {.val FALSE}, {.val TRUE}, or a named list.",
      class = "rotostats_error_invalid_keeper_config"
    )
  }

  # nothing else in the list matters without keepers
  if (isFALSE(keeper[["is_keeper"]])) {
    return(FALSE)
  }

  required <- c("is_keeper", "method")
  missing <- setdiff(required, names(keeper))
  if (length(missing) > 0L) {
    cli::cli_abort(
      c(
        "{.arg keeper} list is missing required field{?s}: {.val {missing}}.",
        "i" = "Required fields: {.val {required}}."
      ),
      class = "rotostats_error_invalid_keeper_config"
    )
  }

  if (!isTRUE(keeper[["is_keeper"]])) {
    cli::cli_abort(
      "{.arg keeper$is_keeper} must be {.val {TRUE}} or {.val {FALSE}}; got {.val {keeper[['is_keeper']]}}.",
      class = "rotostats_error_invalid_keeper_config"
    )
  }

  if (!isTRUE(keeper$method %in% VALID_KEEPER_METHODS)) {
    cli::cli_abort(
      "{.arg keeper$method} must be one of {.val {VALID_KEEPER_METHODS}}; got {.val {keeper$method}}.",
      class = "rotostats_error_invalid_keeper_config"
    )
  }

  if (is.null(keeper$salary_col)) {
    keeper$salary_col <- "salary"
  }
  if (
    !rlang::is_string(keeper$salary_col) ||
      is.na(keeper$salary_col) ||
      !nzchar(keeper$salary_col)
  ) {
    cli::cli_abort(
      c(
        "{.arg keeper$salary_col} must be a single column name.",
        "i" = "It names the column of the {.arg keepers} table that holds contract salaries."
      ),
      class = "rotostats_error_missing_keeper_salary_col"
    )
  }

  keeper
}

# ---------------------------------------------------------------------------
# Internal helper: pool_sizes()
# ---------------------------------------------------------------------------

#' @noRd
pool_sizes <- function(config) {
  primary <- intersect(names(config$roster_slots), PRIMARY_BATTER_SLOTS)
  list(
    pitchers = as.integer(config$n_teams * sum(config$pitcher_slots)),
    batters = as.integer(config$n_teams * sum(config$roster_slots[primary]))
  )
}

# ---------------------------------------------------------------------------
# Print method
# ---------------------------------------------------------------------------

#' Print method for league_config objects
#'
#' @param x A `league_config` object from [league_config()].
#' @param ... Ignored.
#'
#' @return `x`, invisibly.
#'
#' @method print league_config
#' @export
print.league_config <- function(x, ...) {
  cat("League configuration\n")
  cat(sprintf(
    "  Teams:      %d | Budget: $%d | Type: %s\n",
    x$n_teams,
    x$budget,
    x$league_type
  ))
  batter_txt <- paste(
    sprintf("%s=%d", names(x$roster_slots), x$roster_slots),
    collapse = ", "
  )
  cat(sprintf("  Batters:    %s (%d slots)\n", batter_txt, sum(x$roster_slots)))
  p_total <- sum(x$pitcher_slots)
  pitcher_txt <- if (!is.null(names(x$pitcher_slots))) {
    paste(
      sprintf("%s=%d", names(x$pitcher_slots), x$pitcher_slots),
      collapse = ", "
    )
  } else {
    sprintf("total=%d", p_total)
  }
  cat(sprintf("  Pitchers:   %s (%d slots)\n", pitcher_txt, p_total))
  cat(sprintf(
    "  Batting:    %s  (%d)\n",
    paste(x$batting_categories, collapse = " "),
    length(x$batting_categories)
  ))
  cat(sprintf(
    "  Pitching:   %s  (%d)\n",
    paste(x$pitcher_categories, collapse = " "),
    length(x$pitcher_categories)
  ))
  inv_txt <- if (is.null(x$inverse_categories)) {
    "(none declared)"
  } else {
    paste(x$inverse_categories, collapse = " ")
  }
  cat(sprintf("  Inverse:    %s\n", inv_txt))
  keeper_txt <- if (isFALSE(x$keeper)) {
    "no"
  } else {
    sprintf("yes (method = %s)", x$keeper$method)
  }
  cat(sprintf("  Keeper:     %s\n", keeper_txt))
  invisible(x)
}
