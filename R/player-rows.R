# player-rows.R — row identity shared by the valuation functions
#
# A two-way player has one batter row and one pitcher row with the same
# player_id. Positions must therefore be resolved per row, never by ID alone.

#' @noRd
PITCHER_POSITIONS <- c("SP", "RP", "P")

# Canonical eligibility: "|" between positions ("1B|OF"). Commas and slashes are
# converted, spaces and empty entries dropped, and blank strings become NA.
#' @noRd
.normalize_eligibility <- function(eligibility) {
  out <- gsub("[[:space:]]*[|,/][|,/[:space:]]*", "|", trimws(eligibility))
  out <- gsub("^\\||\\|$", "", out)
  out[out %in% ""] <- NA_character_
  out
}

# Column of `df` by case-insensitive name; NULL when absent.
#' @noRd
.column_ci <- function(df, name) {
  i <- match(toupper(name), toupper(names(df)))
  if (is.na(i)) NULL else df[[i]]
}

# Side of each row: "batter", "pitcher", "two_way", or NA when unknown.
#
# `player_type` decides (any letter case). Where it is absent, missing or not
# one of those three values, eligibility decides: "pitcher" when any position is
# SP, RP or P, else "batter". Only `player_type` can say "two_way".
#
# `df` may have upper- or lowercase column names and any eligibility delimiter.
#' @noRd
.player_side <- function(df) {
  side <- rep(NA_character_, nrow(df))
  type <- .column_ci(df, "PLAYER_TYPE")
  if (!is.null(type)) {
    type <- tolower(trimws(type))
    known <- type %in% c("batter", "pitcher", "two_way")
    side[known] <- type[known]
  }
  elig <- .column_ci(df, "POS_ELIGIBILITY")
  if (!is.null(elig)) {
    elig <- .normalize_eligibility(elig)
    infer <- is.na(side) & !is.na(elig)
    side[infer] <- ifelse(
      grepl(PITCHER_ELIG_REGEX, elig[infer]), "pitcher", "batter"
    )
  }
  side
}

# Is each row a pitcher row? For code that values a row on one side only: a
# single "two_way" row is a pitcher row when it is eligible at SP, RP or P. Rows
# of unknown side count as batters; NA if neither column is present.
#' @noRd
.is_pitcher_row <- function(df) {
  elig <- .column_ci(df, "POS_ELIGIBILITY")
  if (is.null(elig) && is.null(.column_ci(df, "PLAYER_TYPE"))) {
    return(rep(NA, nrow(df)))
  }
  side <- .player_side(df)
  can_pitch <- if (is.null(elig)) FALSE else grepl(PITCHER_ELIG_REGEX, elig)
  side %in% "pitcher" | (side %in% "two_way" & can_pitch)
}

# Eligibility limited to the row's own side: "DH|SP" is "DH" for a batter row
# and "SP" for a pitcher row. A row with nothing listed on its side gets "DH" or
# "P"; a batter row without eligibility stays NA.
#
# Args:
#   eligibility  canonical ("|"-separated) eligibility, one per row
#   is_pitcher   logical, one per row
#' @noRd
.side_eligibility <- function(eligibility, is_pitcher) {
  tokens <- strsplit(eligibility, "|", fixed = TRUE)
  own <- vapply(seq_along(tokens), function(i) {
    on_side <- (tokens[[i]] %in% PITCHER_POSITIONS) == is_pitcher[i]
    paste(tokens[[i]][on_side], collapse = "|")
  }, character(1L))
  own[own == ""] <- "DH"
  own[is.na(eligibility)] <- NA_character_
  no_role <- is_pitcher & !grepl(PITCHER_ELIG_REGEX, own)
  own[no_role] <- "P"
  own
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
