# Issue #50: sgp() baseline year, rate stats without a formula, the SVHD warning,
# registry column case, and side-specific history columns.

config_50 <- function(batting = "HR", pitching = "K") {
  suppressWarnings(
    rate_config(batting, pitching),
    classes = "rotostats_warning_unknown_category"
  )
}

denoms_50 <- function(cats, exclude_years = 2020L) {
  d <- rate_denoms(cats)
  d$meta["exclude_years"] <- list(exclude_years)
  d
}

sgp_50 <- function(proj = rate_projections(), batting = "HR", pitching = "K",
                   history = rate_history(), exclude_years = 2020L, ...) {
  cfg <- config_50(batting, pitching)
  suppressMessages(sgp(
    proj, denoms_50(cfg$categories, exclude_years),
    league_history = history, league_config = cfg, ...
  ))
}

shifted_history <- function(by) {
  h <- rate_history()
  h$team_season$year <- h$team_season$year + by
  h
}

# ---- Baseline year ----------------------------------------------------------

test_that("the baseline skips the years the denominators excluded", {
  h <- shifted_history(-5) # 2018 to 2020
  without_2020 <- h
  without_2020$team_season <- subset(h$team_season, year != 2020)
  run <- function(history, ...) sgp_50(batting = "OBP", history = history, ...)

  expect_equal(run(h), run(without_2020))
  expect_equal(run(h, exclude_years = 2019:2020)$sgp_OBP, {
    only_2018 <- h
    only_2018$team_season <- subset(h$team_season, year == 2018)
    run(only_2018)$sgp_OBP
  })
})

test_that("the baseline year follows sgp_denominators(exclude_years =)", {
  h <- shifted_history(-5)
  cfg <- config_50("OBP", "K")
  baseline_message <- function(...) {
    d <- suppressWarnings(suppressMessages(
      sgp_denominators(h, scoring_categories = cfg$categories, ...)
    ))
    msgs <- testthat::capture_messages(
      sgp(rate_projections(), d, h, league_config = cfg)
    )
    grep("baseline year", msgs, value = TRUE)
  }
  expect_match(baseline_message(), "2019")
  expect_match(baseline_message(exclude_years = integer(0)), "2020")
  expect_match(baseline_message(exclude_years = NULL), "2020")
})

test_that("denominators that do not record excluded years skip 2020", {
  d <- rate_denoms("OBP")
  d$meta$exclude_years <- NULL
  expect_equal(.baseline_exclude_years(d), 2020L)
})

test_that("sgp() aborts when every history year is excluded", {
  h <- rate_history()
  expect_error(
    sgp_50(batting = "OBP", history = h, exclude_years = 2023:2025),
    class = "rotostats_error_no_valid_years"
  )
  # Counting stats and OPS need no history baseline
  counting <- sgp_50(batting = c("HR", "OPS"), history = h, exclude_years = 2023:2025)
  expect_equal(counting, sgp_50(batting = c("HR", "OPS"), history = h))
})

# ---- Rate stats without a formula -------------------------------------------

test_that("wOBA and BABIP are converted as rate stats", {
  for (stat in list(c("wOBA", "OBP", "PA"), c("BABIP", "SLG", "AB"))) {
    proj <- rate_projections()
    hist <- rate_history()
    # Copies of a registered stat with the same volume column
    proj[[stat[1]]] <- proj[[stat[2]]]
    hist$team_season[[stat[1]]] <- hist$team_season[[stat[2]]]
    out <- sgp_50(proj, batting = c(stat[1:2]), history = hist)
    col <- paste0("sgp_", toupper(stat[1]))
    expect_true(all(is.finite(out[[col]][1:200])))
    expect_equal(out[[col]], out[[paste0("sgp_", stat[2])]])
    expect_equal(
      rate_stat_formulas()[[toupper(stat[1])]]$denominator_col, stat[3]
    )
  }
})

test_that("rate stats without a formula abort", {
  proj <- rate_projections()
  for (cat in c("K%", "BB%", "SO%", "LOB%", "ISO", "xwOBA", "H/9")) {
    proj[[cat]] <- 0.2
    expect_error(
      sgp_50(proj, batting = cat),
      class = "rotostats_error_unknown_rate_stat_formula", info = cat
    )
  }
  expect_error(sgp_50(batting = "K%"), "K%_BATTER.*K%_PITCHER")
})

test_that("a registry override that drops a scored rate stat aborts", {
  for (cat in c("OBP", "OPS")) {
    expect_error(
      sgp_50(batting = cat, rate_stat_formulas = rate_stat_formulas()["ERA"]),
      class = "rotostats_error_unknown_rate_stat_formula", info = cat
    )
  }
})

test_that("every rate stat in the package lookup has a formula or is rejected", {
  lookup <- setdiff(
    toupper(names(rate_stat_denominators())), NON_RATE_DENOMINATOR_ENTRIES
  )
  expect_true(all(.is_known_rate_stat(lookup)))
  expect_setequal(setdiff(lookup, names(rate_stat_formulas())), c("K%", "BB%"))
})

test_that("counting stats are not mistaken for rate stats", {
  counting <- c("HR", "R", "RBI", "SB", "W", "K", "SO", "SV", "HLD", "QS",
                "SVHD", "SV+HLD", "SV/HLD", "L", "BB", "TB", "IP")
  expect_false(any(.is_known_rate_stat(counting)))
})

test_that("a rate stat scored on the side its formula does not cover aborts", {
  proj <- rate_projections()
  proj$BABIP <- 0.3
  hist <- rate_history()
  hist$team_season$BABIP <- 0.3
  expect_error(
    sgp_50(proj, pitching = "BABIP", history = hist),
    class = "rotostats_error_unknown_rate_stat_formula"
  )
  allowed <- rate_stat_formulas()["BABIP"]
  allowed$BABIP[c("denominator_col", "direction", "pool_type")] <-
    list("TBF", "inverse", "pitcher")
  out <- sgp_50(
    proj, pitching = "BABIP", history = hist, rate_stat_formulas = allowed
  )
  expect_equal(out$sgp_BABIP[201:400], rep(0, 200))
  expect_true(all(is.na(out$sgp_BABIP[1:200])))
})

# ---- SVHD -------------------------------------------------------------------

test_that("no missing-column warning when SVHD can be derived", {
  # The derivation message shows once per session; leave it for other tests
  withr::defer(rlang::reset_message_verbosity("sgp_svhd_derivation"))
  proj <- rate_projections()
  proj$SV <- seq_len(nrow(proj))
  for (hold_col in c("HLD", "HD")) {
    p <- proj
    p[[hold_col]] <- 3
    expect_no_warning(out <- sgp_50(p, pitching = "SVHD"))
    expect_equal(out$sgp_SVHD[201:400], (201:400 + 3) / 0.01)
  }
  expect_warning(
    out <- sgp_50(proj, pitching = "SVHD"), # no holds column
    class = "rotostats_warning_missing_category_column"
  )
  expect_true(all(is.na(out$sgp_SVHD)))
})

# ---- Registry column case ---------------------------------------------------

test_that("registry column names are case-insensitive", {
  cats <- list(batting = c("OBP", "OPS"), pitching = "K/9")
  run <- function(f) {
    sgp_50(batting = cats$batting, pitching = cats$pitching, rate_stat_formulas = f)
  }
  upper <- rate_stat_formulas()[unlist(cats)]
  expected <- run(upper)

  source <- upper
  source$OBP$source_col <- "obp"
  expect_no_warning(expect_equal(run(source), expected))

  denominator <- upper
  denominator$OBP$denominator_col <- "pa"
  denominator[["K/9"]]$denominator_col <- "Ip"
  expect_equal(run(denominator), expected)

  components <- upper
  names(components$OPS$components) <- c("obp", "Slg")
  components$OPS$components$obp$denominator_col <- "pa"
  expect_no_warning(expect_equal(run(components), expected))
})

# ---- Side-specific history columns ------------------------------------------

test_that("side-specific history columns set each side's own baseline", {
  bat <- c("K%_BATTER", "BB%_BATTER")
  pit <- c("K%_PITCHER", "BB%_PITCHER")
  hist <- rate_history()
  means <- c(0.21, 0.09, 0.25, 0.07)
  hist$team_season[c(bat, pit)] <- as.list(means)
  bare <- hist
  bare$team_season[c(bat, pit)] <- NULL
  hist$team_season[c("K%", "BB%")] <- NULL
  both <- sgp_50(batting = bat, pitching = pit, history = hist)

  for (i in 1:4) {
    cat <- c(bat, pit)[i]
    rows <- if (i <= 2) 1:200 else 201:400
    # One side alone, with that side's rate in the bare column
    one <- bare
    one$team_season[c("K%", "BB%")] <- means[i]
    alone <- if (i <= 2) {
      sgp_50(batting = cat, history = one)
    } else {
      sgp_50(pitching = cat, history = one)
    }
    col <- paste0("sgp_", cat)
    expect_true(all(is.finite(both[[col]][rows])))
    expect_equal(both[[col]], alone[[col]], info = cat)
  }
})

test_that("one bare history column cannot serve both sides", {
  for (stat in c("K%", "BB%")) {
    cols <- paste0(stat, c("_BATTER", "_PITCHER"))
    err <- expect_error(
      sgp_50(batting = cols[1], pitching = cols[2]),
      class = "rotostats_error_missing_required_column"
    )
    for (col in cols) expect_match(conditionMessage(err), col, fixed = TRUE)
  }
})
