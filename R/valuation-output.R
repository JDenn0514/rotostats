# valuation-output.R — shared output schema of sgp(), zaa(), zar(), par(), pvm()
#
# Columns: player_id, player_name, player_type, position, rostered, raw columns,
# value columns, total. See ?valuation_output.

#' Output schema of the valuation functions
#'
#' @description
#' [sgp()], [zaa()], [zar()], [par()], and [pvm()] return tibbles with the same
#' layout, so their results can be joined and compared.
#'
#' @section Columns:
#' In this order:
#' \describe{
#'   \item{`player_id`, `player_name`}{Copied from the projections; omitted when
#'     the input does not have them.}
#'   \item{`player_type`}{`"batter"` or `"pitcher"`: the side the row is valued
#'     on. `sgp()` omits it when the input gives no way to tell, and returns a
#'     supplied `"two_way"` unchanged.}
#'   \item{`position`}{Position the player is valued at, such as `"SS"` or
#'     `"SP"`. Not returned by `sgp()`; `zaa()` omits it when neither
#'     `replacement` nor eligibility is supplied.}
#'   \item{`rostered`}{(`zar()`, `par()`, `pvm()`) `TRUE` for players inside the
#'     league's roster spots. Set once by [replacement_level()], so it is the
#'     same for every method.}
#'   \item{raw columns}{(with `include_raw = TRUE`) `zaa_<CAT>`, `sgp_<CAT>`, or
#'     `contrib_<CAT>`, and their total where there is one.}
#'   \item{`<prefix>_<CAT>`}{Value in one category. `<CAT>` is the category as
#'     stored by [league_config()], so names such as `` `par_K/9` `` need
#'     backticks. `NA` for categories of the other side.}
#'   \item{`total_<prefix>`}{Sum over the player's own categories.}
#' }
#'
#' @section Rows:
#' One row per player and side, in the order of the projections. A two-way
#' player has two rows, so use `player_id` and `player_type` together as the
#' key. `zaa()`, `zar()`, `par()`, and `pvm()` leave out players that custom
#' `position_assignments` give no position.
#'
#' @section Attributes:
#' \describe{
#'   \item{`units`}{`"sgp"`, `"zscore"`, or `"budget_fraction"`.}
#'   \item{`anchor`}{`"none"` for `sgp()`, `"average"` for `zaa()`,
#'     `"replacement"` for the others.}
#'   \item{`batting_categories`, `pitcher_categories`}{Scored categories.}
#' }
#'
#' @name valuation_output
#' @family valuation
NULL

# Build a valuation tibble.
#
# Args:
#   source       data frame holding the identity columns, aligned with `values`
#   values       named list of numeric vectors, already prefixed and ordered
#   config       league_config
#   units, anchor  character scalars
#   player_type, position, rostered   vectors, or NULL to omit the column
#' @noRd
.valuation_output <- function(
  source,
  values,
  config,
  units,
  anchor,
  player_type = NULL,
  position = NULL,
  rostered = NULL
) {
  from_source <- function(col) {
    i <- match(col, toupper(names(source)))
    if (is.na(i)) NULL else source[[i]]
  }
  cols <- list(
    player_id = from_source("PLAYER_ID"),
    player_name = from_source("PLAYER_NAME"),
    player_type = player_type,
    position = position,
    rostered = rostered
  )
  cols <- c(cols[!vapply(cols, is.null, logical(1L))], values)
  out <- tibble::new_tibble(lapply(cols, unname), nrow = nrow(source))
  attr(out, "units") <- units
  attr(out, "anchor") <- anchor
  attr(out, "batting_categories") <- config$batting_categories
  attr(out, "pitcher_categories") <- config$pitcher_categories
  out
}

# Columns of a matrix as a list named <prefix>_<CAT>, for `values` above.
#' @noRd
.value_columns <- function(mat, prefix, cats) {
  out <- lapply(seq_along(cats), function(j) unname(mat[, j]))
  stats::setNames(out, paste0(prefix, "_", cats))
}

# Rows inside the league's roster spots.
#
# Takes the best n_teams x slots players at each position, then fills combo
# slots (MI, CI, then any others such as UTIL) from the best remaining batters.
#
# Args:
#   score          composite ranking score, one per row
#   positions      assigned position, one per row
#   eligibility    "|"-separated eligibility, one per row
#   n_teams        integer
#   roster_slots   named batter slots, including combo slots
#   pitcher_slots  named SP / RP slots
#
# Returns: logical vector aligned with `score`.
#' @noRd
.rostered_rows <- function(
  score,
  positions,
  eligibility,
  n_teams,
  roster_slots,
  pitcher_slots
) {
  rostered <- rep(FALSE, length(score))
  take <- function(candidates, n) {
    idx <- which(candidates & !rostered & !is.na(positions))
    idx <- idx[order(score[idx], decreasing = TRUE, na.last = TRUE)]
    rostered[head(idx, n)] <<- TRUE
  }

  slots <- c(roster_slots, pitcher_slots)
  slots <- slots[slots > 0]
  is_combo <- !names(slots) %in% c(PRIMARY_BATTER_SLOTS, "SP", "RP")
  for (pos in names(slots)[!is_combo]) {
    take(positions == pos, n_teams * slots[[pos]])
  }

  tokens <- strsplit(eligibility, "|", fixed = TRUE)
  eligible_at <- function(pos) {
    vapply(tokens, function(t) any(t %in% pos), logical(1L))
  }
  is_batter <- !positions %in% PITCHER_POSITIONS
  combos <- names(slots)[is_combo]
  # Narrow combo slots first, so UTIL does not use up their candidates
  for (pos in c(intersect(c("MI", "CI"), combos), setdiff(combos, c("MI", "CI")))) {
    candidates <- switch(pos,
      MI = is_batter & eligible_at(c("2B", "SS")),
      CI = is_batter & eligible_at(c("1B", "3B")),
      is_batter
    )
    take(candidates, n_teams * slots[[pos]])
  }
  rostered
}

# The replacement object's per-row flag; NA when it was built without one.
#' @noRd
.rostered_flag <- function(replacement) {
  flag <- attr(replacement, "rostered")
  n <- nrow(attr(replacement, "projections"))
  if (length(flag) == n) flag else rep(NA, n)
}
