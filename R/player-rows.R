# player-rows.R — row identity shared by the valuation functions
#
# A two-way player has one batter row and one pitcher row with the same
# player_id. Positions must therefore be resolved per row, never by ID alone.

#' @noRd
PITCHER_POSITIONS <- c("SP", "RP", "P")

# Is each row a pitcher row? Uses eligibility, then player_type; NA if neither
# column is present.
#' @noRd
.is_pitcher_row <- function(df) {
  cols <- toupper(names(df))
  elig <- match("POS_ELIGIBILITY", cols)
  if (!is.na(elig)) {
    return(grepl(PITCHER_ELIG_REGEX, df[[elig]]))
  }
  type <- match("PLAYER_TYPE", cols)
  if (!is.na(type)) {
    return(df[[type]] == "pitcher")
  }
  rep(NA, nrow(df))
}

# Resolve position assignments to one label per row.
#
# Args:
#   position_assignments  named character vector (player_id -> position), or a
#                         data frame with `player_id` and `pool_label`
#   ids                   player_id of each row
#   is_pitcher            logical, side of each row (NA when unknown)
#
# Returns: character vector aligned with `ids`; NA for unassigned rows.
#
# Assignments already in row order are used as they are. Otherwise rows match
# on player_id plus side; ID alone is used only for IDs with a single row.
#' @noRd
.assigned_positions <- function(position_assignments, ids, is_pitcher) {
  if (is.data.frame(position_assignments)) {
    pa_ids <- as.character(position_assignments$player_id)
    labels <- as.character(position_assignments$pool_label)
  } else {
    pa_ids <- names(position_assignments)
    labels <- as.character(position_assignments)
  }
  ids <- as.character(ids)
  if (identical(pa_ids, ids)) {
    return(labels)
  }

  pos <- labels[match(
    paste(ids, is_pitcher),
    paste(pa_ids, labels %in% PITCHER_POSITIONS)
  )]
  single_row <- !ids %in% ids[duplicated(ids)]
  by_id <- is.na(pos) & single_row
  pos[by_id] <- labels[match(ids[by_id], pa_ids)]
  pos
}
