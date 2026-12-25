# league_history() — historical league data
#
# Holds only historical data (team-season totals and optional auction prices).
# Structural league settings live in league_config(). Window and exclusion
# decisions live as arguments on sgp_denominators() / replacement_level().

# ---------------------------------------------------------------------------
# Main constructor
# ---------------------------------------------------------------------------

#' Historical league data for rotisserie valuation
#'
#' @description
#' Builds a validated S3 list that holds team-season category totals and,
#' optionally, historical auction prices. Passed as `league_history` to
#' [sgp_denominators()], [sgp()], [par()] and [replacement_level()]. Construct
#' once and reuse.
#'
#' Holds only historical data. Window and exclusion choices remain as
#' arguments on the consumer (`exclude_years`, `outlier_filter`, `years`).
#' The exception is `prices`: no window parameter is provided, so the caller
#' must pre-filter prices to the desired years (e.g., exclude 2020).
#'
#' @param team_season A data frame in wide format, one row per team-year, with
#'   columns `year`, `team_id`, and one column per scored category. Column
#'   names are normalized to uppercase at construction and must still be unique
#'   afterwards. Each `year` and `team_id` pair may appear only once. Stat
#'   columns must be numeric; see Details for text label columns.
#' @param prices Optional data frame of historical auction results with
#'   columns `year`, `player_name`, `price`, and optional `player_id`,
#'   `is_keeper`, `player_type`. `price` must be numeric. `player_type` must
#'   be `"batter"` or `"pitcher"` in any case, or `NA` when not recorded.
#'   Column names must be unique when case is ignored.
#'
#' @details
#' `year` in both data frames is stored as integer. Factor and text years are
#' read by their label, so `factor("2022")` becomes `2022L`. Missing,
#' fractional and unreadable years are errors.
#'
#' `team_season` may carry text label columns, such as `league` in
#' [tout_wars_team_season]. A non-numeric column is an error when it is named
#' after a stat the package knows (or ends in `_pts`), or when any of its values
#' reads as a number. A column that is entirely logical `NA` counts as a numeric
#' column with no data.
#'
#' @return An S3 object of class `c("league_history", "list")` with
#'   components `$team_season` and `$prices` (NULL if not supplied).
#'
#' @seealso [league_config()], [sgp_denominators()]
#' @export
#' @examples
#' ts <- data.frame(
#'   year    = rep(2022:2023, each = 2),
#'   team_id = rep(c("A", "B"), 2),
#'   HR      = c(180, 210, 190, 220)
#' )
#' h <- league_history(team_season = ts)
#' print(h)
league_history <- function(team_season, prices = NULL) {
  team_season <- validate_team_season(team_season)
  team_season <- normalize_history_columns(team_season)
  check_team_counts(team_season)
  check_na_stat_values(team_season)
  maybe_inform_2020(team_season)

  prices <- validate_prices(prices)

  structure(
    list(
      team_season = team_season,
      prices = prices
    ),
    class = c("league_history", "list")
  )
}

# ---------------------------------------------------------------------------
# team_season validators
# ---------------------------------------------------------------------------

#' @noRd
validate_team_season <- function(ts) {
  if (!is.data.frame(ts)) {
    cli::cli_abort(
      "{.arg team_season} must be a data frame.",
      class = "rotostats_error_invalid_team_season"
    )
  }

  nm_lower <- tolower(names(ts))
  missing <- setdiff(c("year", "team_id"), nm_lower)
  if (length(missing) > 0L) {
    cli::cli_abort(
      "{.arg team_season} is missing required column{?s}: {.val {missing}}.",
      class = "rotostats_error_missing_team_season_column"
    )
  }

  check_history_column_collisions(ts, "team_season")

  year_idx <- match("year", nm_lower)
  ts[[year_idx]] <- parse_history_year(
    ts[[year_idx]],
    arg = "team_season",
    class = "rotostats_error_invalid_team_season_year"
  )

  team_idx <- match("team_id", nm_lower)
  team_raw <- ts[[team_idx]]
  if (is.factor(team_raw)) {
    ts[[team_idx]] <- as.character(team_raw)
  } else if (!is.character(team_raw)) {
    cli::cli_abort(
      "{.arg team_season$team_id} must be character (or factor).",
      class = "rotostats_error_invalid_team_season_team_id"
    )
  }

  check_duplicate_team_years(ts[[year_idx]], ts[[team_idx]])

  stat_idx <- setdiff(seq_along(ts), c(year_idx, team_idx))
  validate_stat_columns(ts, stat_idx)
}

# Consumers uppercase column names, so names that differ only in case would
# leave two columns with the same name.
#' @noRd
check_history_column_collisions <- function(df, arg) {
  upper <- toupper(names(df))
  clash <- names(df)[upper %in% upper[duplicated(upper)]]
  if (length(clash) > 0L) {
    cli::cli_abort(
      c(
        "Column names in {.arg {arg}} must be unique when case is ignored.",
        "x" = "Colliding columns: {.val {clash}}.",
        "i" = "Rename or drop the extra columns."
      ),
      class = "rotostats_error_duplicate_history_column"
    )
  }
  invisible(NULL)
}

# Convert a year column to integer. Factors and text are read by label. Aborts,
# naming the offending values, on anything that is not a whole number.
#' @noRd
parse_history_year <- function(year, arg, class) {
  if (is.numeric(year)) {
    value <- as.numeric(year)
  } else {
    label <- trimws(as.character(year))
    label[!grepl("^[0-9]+([.][0-9]*)?$", label)] <- NA_character_
    value <- as.numeric(label)
  }

  bad <- !is.finite(value) |
    value != floor(value) |
    abs(value) > .Machine$integer.max
  if (any(bad)) {
    bad_values <- unique(as.character(year[bad]))
    n_rows <- sum(bad)
    cli::cli_abort(
      c(
        "{.code {arg}$year} must hold whole years with no missing values.",
        "x" = "Invalid value{cli::qty(length(bad_values))}{?s}: {.val {bad_values}} ({n_rows} row{?s}).",
        "i" = "Supply years such as {.val {2023L}}."
      ),
      class = class
    )
  }
  as.integer(value)
}

#' @noRd
check_duplicate_team_years <- function(year, team_id) {
  dup <- duplicated(data.frame(year = year, team_id = team_id))
  if (any(dup)) {
    pairs <- unique(paste(year[dup], team_id[dup], sep = "/"))
    cli::cli_abort(
      c(
        "{.arg team_season} must have one row per team and year.",
        "x" = "Duplicated team-year{cli::qty(length(pairs))}{?s}: {.val {pairs}}.",
        "i" = "Drop repeated rows. Build a separate history for each league."
      ),
      class = "rotostats_error_duplicate_team_season"
    )
  }
  invisible(NULL)
}

# TRUE when any value of a non-numeric column reads as a number, allowing for
# "$", "%" and thousands separators.
#' @noRd
has_numeric_text <- function(x) {
  text <- gsub("[$%,]", "", as.character(x))
  any(!is.na(suppressWarnings(as.numeric(text))))
}

# Abort on non-numeric stat columns, keeping text label columns such as LEAGUE.
# Returns `ts` with all-NA logical columns converted to numeric.
#' @noRd
validate_stat_columns <- function(ts, stat_idx) {
  known_stats <- toupper(c(
    CANONICAL_BATTING_CATEGORIES,
    CANONICAL_PITCHER_CATEGORIES,
    names(RATE_STAT_DENOMINATORS),
    RATE_STAT_DENOMINATORS
  ))

  bad <- character(0L)
  for (i in stat_idx) {
    col <- ts[[i]]
    if (is.numeric(col)) {
      next
    }
    if (is.logical(col) && all(is.na(col))) {
      ts[[i]] <- as.numeric(col)
      next
    }
    name <- toupper(names(ts)[i])
    if (name %in% known_stats || endsWith(name, "_PTS") ||
          has_numeric_text(col)) {
      bad <- c(bad, names(ts)[i])
    }
  }

  if (length(bad) > 0L) {
    cli::cli_abort(
      c(
        "Stat columns in {.arg team_season} must be numeric.",
        "x" = "Not numeric: {.val {bad}}.",
        "i" = "Convert these columns to numeric, or drop them if they are not stats."
      ),
      class = "rotostats_error_non_numeric_stat"
    )
  }
  ts
}

#' @noRd
normalize_history_columns <- function(ts) {
  original <- names(ts)
  upper <- toupper(original)
  if (!identical(original, upper)) {
    changed <- original != upper
    cli::cli_inform(
      c(
        "Normalizing {sum(changed)} column name{?s} to uppercase.",
        "i" = "{.val {original[changed]}} -> {.val {upper[changed]}}"
      ),
      class = "rotostats_info_history_column_normalized"
    )
    names(ts) <- upper
  }
  ts
}

#' @noRd
check_team_counts <- function(ts) {
  counts <- table(ts$YEAR)
  if (length(counts) <= 1L) {
    return(invisible(NULL))
  }
  if (length(unique(counts)) > 1L) {
    years <- names(counts)
    pairs <- paste0(years, "=", as.integer(counts), collapse = ", ")
    cli::cli_warn(
      c(
        "Team count varies across years in {.arg team_season}.",
        "i" = "Per-year team counts: {pairs}."
      ),
      class = "rotostats_warning_inconsistent_team_count"
    )
  }
  invisible(NULL)
}

#' @noRd
check_na_stat_values <- function(ts) {
  id_cols <- c("YEAR", "TEAM_ID")
  stat_cols <- setdiff(names(ts), id_cols)
  if (length(stat_cols) == 0L) {
    return(invisible(NULL))
  }
  na_mask <- vapply(ts[stat_cols], anyNA, logical(1L))
  if (!any(na_mask)) {
    return(invisible(NULL))
  }
  bad_cols <- stat_cols[na_mask]
  rows <- which(
    Reduce(`|`, lapply(ts[bad_cols], is.na))
  )
  pairs <- paste(
    sprintf("%s/%s", ts$YEAR[rows], ts$TEAM_ID[rows]),
    collapse = ", "
  )
  cli::cli_warn(
    c(
      "NA values in stat column{?s} {.val {bad_cols}}.",
      "i" = "Affected team-year{?s}: {pairs}."
    ),
    class = "rotostats_warning_na_stat_value"
  )
  invisible(NULL)
}

#' @noRd
maybe_inform_2020 <- function(ts) {
  if (!(2020L %in% ts$YEAR)) {
    return(invisible(NULL))
  }
  cli::cli_inform(
    c(
      "{.val 2020} present in {.arg team_season$year}.",
      "i" = "Consider {.code exclude_years = 2020L} in {.fn sgp_denominators}."
    ),
    class = "rotostats_info_2020_present"
  )
  invisible(NULL)
}

# ---------------------------------------------------------------------------
# prices validators
# ---------------------------------------------------------------------------

#' @noRd
validate_prices <- function(prices) {
  if (is.null(prices)) {
    return(NULL)
  }

  if (!is.data.frame(prices)) {
    cli::cli_abort(
      "{.arg prices} must be a data frame or {.code NULL}.",
      class = "rotostats_error_invalid_prices"
    )
  }

  required <- c("year", "player_name", "price")
  missing <- setdiff(required, names(prices))
  if (length(missing) > 0L) {
    cli::cli_abort(
      "{.arg prices} is missing required column{?s}: {.val {missing}}.",
      class = "rotostats_error_missing_prices_column"
    )
  }

  check_history_column_collisions(prices, "prices")

  prices$year <- parse_history_year(
    prices$year,
    arg = "prices",
    class = "rotostats_error_invalid_prices_year"
  )

  if (is.logical(prices$price) && all(is.na(prices$price))) {
    prices$price <- as.numeric(prices$price)
  }
  if (!is.numeric(prices$price)) {
    cli::cli_abort(
      c(
        "{.code prices$price} must be numeric, not {.cls {class(prices$price)}}.",
        "i" = "Remove symbols such as {.val $} and convert to numeric."
      ),
      class = "rotostats_error_non_numeric_price"
    )
  }

  if (any(is.finite(prices$price) & prices$price < 0)) {
    bad <- which(is.finite(prices$price) & prices$price < 0)
    n_bad <- length(bad)
    cli::cli_warn(
      c(
        "Negative {.field price} in {.arg prices}: {n_bad} row{?s}.",
        "i" = "Row indices: {.val {bad}}."
      ),
      class = "rotostats_warning_negative_price"
    )
  }

  if ("player_type" %in% names(prices)) {
    raw <- as.character(prices$player_type)
    lower <- tolower(raw)
    unknown <- unique(raw[!lower %in% c("batter", "pitcher", NA)])
    if (length(unknown) > 0L) {
      cli::cli_abort(
        c(
          "{.code prices$player_type} must be {.val batter} or {.val pitcher}.",
          "x" = "Unknown value{?s}: {.val {unknown}}."
        ),
        class = "rotostats_error_invalid_player_type"
      )
    }
    if (!identical(raw, lower)) {
      cli::cli_inform(
        c(
          "Normalizing {.field player_type} values to lowercase.",
          "i" = "Accepted values: {.val batter}, {.val pitcher}."
        ),
        class = "rotostats_info_player_type_normalized"
      )
    }
    prices$player_type <- lower
  }

  prices
}

# ---------------------------------------------------------------------------
# Print method
# ---------------------------------------------------------------------------

#' Print method for league_history objects
#'
#' @param x A `league_history` object from [league_history()].
#' @param ... Ignored.
#'
#' @return `x`, invisibly.
#'
#' @method print league_history
#' @export
print.league_history <- function(x, ...) {
  cat("League history\n")
  ts <- x$team_season
  years <- sort(unique(ts$YEAR))
  n_teams <- length(unique(ts$TEAM_ID))
  cat(sprintf(
    "  Team seasons: %d teams x %d year(s) (%s)\n",
    n_teams,
    length(years),
    format_year_span(years)
  ))
  stat_cols <- setdiff(names(ts), c("YEAR", "TEAM_ID"))
  cat(sprintf(
    "  Stat columns: %s  (%d cols)\n",
    paste(stat_cols, collapse = " "),
    length(stat_cols)
  ))
  if (!is.null(x$prices)) {
    cat(sprintf(
      "  Prices:       %s player-seasons (%s)\n",
      format(nrow(x$prices), big.mark = ","),
      format_year_span(x$prices$year)
    ))
  }
  if (2020L %in% years) {
    cat("  Note:         2020 present - consider exclude_years = 2020L\n")
  }
  invisible(x)
}

#' @noRd
format_year_span <- function(years) {
  years <- unique(years)
  if (length(years) == 0L) {
    return("no years")
  }
  if (length(years) == 1L) {
    return(as.character(years))
  }
  sprintf("%d-%d", min(years), max(years))
}
