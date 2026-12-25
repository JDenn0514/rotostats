# Regression tests for issue #65: league_history() accepted malformed years,
# duplicate team-years, colliding columns, text stats and prices, and unknown
# player types.

i65_ts <- function(...) {
  out <- data.frame(YEAR = c(2022L, 2023L), TEAM_ID = "A", HR = c(200, 210))
  args <- list(...)
  for (nm in names(args)) out[[nm]] <- args[[nm]]
  out
}

i65_prices <- function(...) {
  out <- data.frame(
    year = c(2022L, 2023L), player_name = c("x", "y"), price = c(5, 10)
  )
  args <- list(...)
  for (nm in names(args)) out[[nm]] <- args[[nm]]
  out
}

# ---- years ------------------------------------------------------------------

test_that("factor and text years are read by label", {
  years <- list(
    factor(c(2022, 2023)), c("2022", "2023"), c(" 2022", "2023.0"),
    c(2022, 2023)
  )
  for (y in years) {
    h <- league_history(i65_ts(YEAR = y), prices = i65_prices(year = y))
    expect_identical(h$team_season$YEAR, 2022:2023)
    expect_identical(h$prices$year, 2022:2023)
  }
})

test_that("unparseable years abort even when another year is missing", {
  ts <- data.frame(
    YEAR = c("2022", NA, "foo"), TEAM_ID = c("A", "B", "C"), HR = 1:3
  )
  err <- expect_error(
    league_history(ts),
    class = "rotostats_error_invalid_team_season_year"
  )
  expect_match(conditionMessage(err), "foo")
  expect_match(conditionMessage(err), "NA")
})

test_that("missing, fractional and malformed years abort and name the value", {
  bad <- list(
    list(c(2022, NA), "NA"),
    list(c(NA, NA), "NA"),
    list(c(2022, 2022.5), "2022.5"),
    list(c("2022", "2022.5"), "2022.5"),
    list(factor(c("2022", "'23")), "'23"),
    list(c(2022, Inf), "Inf"),
    list(c(2022, 1e12), "1e\\+12"),
    list(as.Date(c("2022-04-01", "2023-04-01")), "2022-04-01")
  )
  for (case in bad) {
    expect_error(
      league_history(i65_ts(YEAR = case[[1L]])),
      regexp = case[[2L]],
      class = "rotostats_error_invalid_team_season_year"
    )
    expect_error(
      league_history(i65_ts(), prices = i65_prices(year = case[[1L]])),
      regexp = case[[2L]],
      class = "rotostats_error_invalid_prices_year"
    )
  }
})

# ---- duplicates and collisions ----------------------------------------------

test_that("duplicate team-years abort and name the pair", {
  expect_error(
    league_history(i65_ts(YEAR = 2022L)),
    regexp = "2022/A",
    class = "rotostats_error_duplicate_team_season"
  )
  # Same year once parsed.
  expect_error(
    league_history(i65_ts(YEAR = c("2022", "2022.0"))),
    class = "rotostats_error_duplicate_team_season"
  )
})

test_that("columns that collide after uppercasing abort", {
  expect_error(
    league_history(i65_ts(hr = 1:2)),
    regexp = "hr",
    class = "rotostats_error_duplicate_history_column"
  )
  expect_error(
    league_history(i65_ts(year = 2020:2021)),
    class = "rotostats_error_duplicate_history_column"
  )
  expect_error(
    league_history(i65_ts(), prices = i65_prices(PRICE = 1:2)),
    class = "rotostats_error_duplicate_history_column"
  )
})

# ---- non-numeric stats and prices -------------------------------------------

test_that("non-numeric stats abort and name the column", {
  bad <- list(
    i65_ts(HR = c("200", "210")),
    i65_ts(HR = factor(c(200, 210))),
    i65_ts(HR = c("n/a", "none")),
    i65_ts(HR = c(TRUE, FALSE))
  )
  for (ts in bad) {
    expect_error(
      league_history(ts),
      regexp = "HR",
      class = "rotostats_error_non_numeric_stat"
    )
  }
  # Stats the package has no name for are caught by their values.
  expect_error(
    league_history(i65_ts(XBH = c("1,250", "n/a"))),
    regexp = "XBH",
    class = "rotostats_error_non_numeric_stat"
  )
  expect_error(
    league_history(i65_ts(XBH_PTS = c("first", "last"))),
    regexp = "XBH_PTS",
    class = "rotostats_error_non_numeric_stat"
  )
})

test_that("text label columns are kept", {
  h <- league_history(i65_ts(LEAGUE = "al", TEAM_NAME = c("Team 1", "Team 2")))
  expect_identical(h$team_season$LEAGUE, c("al", "al"))
  expect_identical(h$team_season$TEAM_NAME, c("Team 1", "Team 2"))
})

test_that("an all-NA stat or price column counts as numeric", {
  h <- suppressWarnings(
    league_history(i65_ts(OBP = NA), prices = i65_prices(price = NA))
  )
  expect_type(h$team_season$OBP, "double")
  expect_type(h$prices$price, "double")
})

test_that("non-numeric prices abort", {
  for (p in list(c("5", "10"), c("$5", "$10"), factor(c(5, 10)))) {
    expect_error(
      league_history(i65_ts(), prices = i65_prices(price = p)),
      class = "rotostats_error_non_numeric_price"
    )
  }
})

# ---- player_type ------------------------------------------------------------

test_that("unknown player_type values abort and are named", {
  expect_error(
    league_history(
      i65_ts(),
      prices = i65_prices(player_type = c("batter", "hitter"))
    ),
    regexp = "hitter",
    class = "rotostats_error_invalid_player_type"
  )
})

test_that("valid player_type values are kept, including factors and NA", {
  expect_no_message(
    h <- league_history(
      i65_ts(),
      prices = i65_prices(player_type = factor(c("batter", NA)))
    )
  )
  expect_identical(h$prices$player_type, c("batter", NA))
})

# ---- print ------------------------------------------------------------------

test_that("print() works for text, factor and empty inputs", {
  for (y in list(c("2022", "2023"), factor(c(2022, 2023)), c(2022, 2023))) {
    h <- league_history(i65_ts(), prices = i65_prices(year = y))
    expect_output(print(h), "2 player-seasons (2022-2023)", fixed = TRUE)
  }

  h <- league_history(i65_ts()[0L, ], prices = i65_prices()[0L, ])
  expect_no_warning(out <- capture.output(print(h)))
  expect_match(out, "0 teams x 0 year(s) (no years)", fixed = TRUE, all = FALSE)
  expect_match(out, "0 player-seasons (no years)", fixed = TRUE, all = FALSE)
})
