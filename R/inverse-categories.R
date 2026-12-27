# inverse-categories.R — package-level lower-is-better category lookup
#
# Exports:
#   inverse_categories()    (function; returns INVERSE_CATEGORIES)
#
# Internal:
#   .effective_inverse_categories()  (a league's lower-is-better set)

# ---------------------------------------------------------------------------
# Internal constant
# ---------------------------------------------------------------------------

#' @noRd
INVERSE_CATEGORIES <- c(
  "ERA",
  "WHIP",
  "FIP",
  "XFIP",
  "SIERA",
  "XERA",
  "BB/9",
  "HR/9",
  "BB%_PITCHER",
  "K%_BATTER",
  "SO%_BATTER"
)

# ---------------------------------------------------------------------------
# Exported function: inverse_categories()
# ---------------------------------------------------------------------------

#' Built-in inverse-category lookup
#'
#' @description
#' Returns the character vector of scoring categories where a lower value
#' corresponds to better standings performance (lower-is-better categories).
#' Used wherever [league_config()] declares no set of its own.
#'
#' @details
#' The built-in list covers pitcher ratio stats (ERA, WHIP, FIP, XFIP,
#' SIERA, XERA, BB/9, HR/9, BB%_PITCHER) and batter strikeout rates
#' (K%_BATTER, SO%_BATTER). Higher-is-better categories (K/9, K%_PITCHER,
#' BB%_BATTER) are NOT included. All names are uppercase to match the
#' package-wide category-normalization convention; user-supplied mixed-case
#' inputs (e.g. "xFIP") are uppercased by [league_config()] and
#' [sgp_denominators()] before matching against this list. Declare a
#' custom set via
#' [league_config()]'s `inverse_categories` argument. A declared set replaces
#' this list in [sgp_denominators()], [sgp()], [par()], [zaa()], [zar()],
#' [pvm()] and [replacement_level()], so include every lower-is-better
#' category the league scores (e.g. `c("ERA", "WHIP", "L")`).
#' [replacement_from_prices()] takes no configuration; it has an
#' `inverse_categories` argument that replaces this list in the same way.
#'
#' @return A character vector of category names (all uppercase). The exact
#'   contents are the package's current starter list; use [league_config()]
#'   to override for a specific league.
#'
#' @seealso [league_config()], [sgp_denominators()]
#'
#' @examples
#' inverse_categories()
#'
#' @export
inverse_categories <- function() INVERSE_CATEGORIES

# ---------------------------------------------------------------------------
# .effective_inverse_categories()
# ---------------------------------------------------------------------------

# Lower-is-better categories for a league: `config$inverse_categories` when
# declared (a full replacement), else the package default. Uppercase.
#' @noRd
.effective_inverse_categories <- function(config) {
  declared <- config$inverse_categories
  if (length(declared) > 0L) toupper(declared) else INVERSE_CATEGORIES
}
