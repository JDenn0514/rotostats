# Regression tests for issue #62: sgp_denominators() year weights,
# single-season bootstrap and degenerate years.

methods_62 <- c("ols", "gap", "trimmed_gap", "sd")

hist_62 <- function(years, sd = 30, n = 12L) {
  withr::with_seed(1, {
    list(
      team_season = data.frame(
        YEAR = rep(as.integer(years), each = n),
        TEAM_ID = rep(paste0("T", seq_len(n)), length(years)),
        HR = round(rnorm(n * length(years), 250, sd))
      )
    )
  })
}

quiet_62 <- function(expr) suppressMessages(suppressWarnings(expr))

# Runs `expr`, returning its value and the classes of all warnings it raised.
catch_62 <- function(expr) {
  classes <- character(0)
  value <- suppressMessages(withCallingHandlers(
    expr,
    warning = function(w) {
      classes <<- c(classes, class(w))
      invokeRestart("muffleWarning")
    }
  ))
  list(value = value, warnings = classes)
}

# ---- Linear weights ---------------------------------------------------------

test_that("linear weights are year_rank / n_years whatever the gaps", {
  windows <- list(
    c(2012, 2013, 2024, 2025),
    setdiff(2015:2025, 2020),
    2021:2025
  )
  for (ys in windows) {
    res <- quiet_62(sgp_denominators(hist_62(ys), "HR", weights = "linear"))
    w <- res$year_diagnostics$weight
    n <- length(ys)
    expect_equal(w, seq_len(n) / sum(seq_len(n)))
    expect_true(all(w > 0))
    expect_true(all(diff(w) > 0))
  }
})

test_that("linear weights do not depend on the row order of the history", {
  h <- hist_62(c(2012, 2013, 2024, 2025))
  rev_h <- list(team_season = h$team_season[rev(seq_len(48)), ])
  expect_equal(
    quiet_62(sgp_denominators(rev_h, "HR", weights = "linear"))$denominators,
    quiet_62(sgp_denominators(h, "HR", weights = "linear"))$denominators
  )
})

test_that("exp_decay weights still use calendar years ago", {
  res <- quiet_62(sgp_denominators(
    hist_62(c(2021, 2025)), "HR", weights = exp_decay(0.9)
  ))
  expect_equal(res$year_diagnostics$weight, c(0.9^4, 1) / (0.9^4 + 1))
})

test_that("custom weights that are negative, non-finite or all zero abort", {
  bad <- list(
    function(years_ago) 1 - years_ago,
    function(years_ago) NA_real_,
    function(years_ago) 0
  )
  for (wfn in bad) {
    for (m in methods_62) {
      expect_error(
        quiet_62(sgp_denominators(
          hist_62(2022:2025), "HR", weights = wfn, method = m
        )),
        class = "rotostats_error_invalid_weights"
      )
    }
  }
})

# ---- Bootstrap --------------------------------------------------------------

test_that("one-season bootstrap gives a finite interval and a classed warning", {
  for (m in methods_62) {
    out <- withr::with_seed(62, catch_62(
      sgp_denominators(hist_62(2025), "HR", method = m, n_bootstrap = 200L)
    ))
    ci <- out$value$bootstrap_ci
    expect_true(
      "rotostats_warning_single_season_bootstrap" %in% out$warnings,
      label = m
    )
    expect_true(is.finite(ci$ci_lower) && is.finite(ci$ci_upper), label = m)
    expect_true(ci$ci_lower > 0 && ci$ci_lower < ci$ci_upper, label = m)
  }
})

test_that("one usable season in a longer window also resamples teams", {
  h <- hist_62(2024:2025)
  h$team_season$HR[h$team_season$YEAR == 2024L] <- 250
  out <- withr::with_seed(62, catch_62(
    sgp_denominators(h, "HR", n_bootstrap = 100L)
  ))
  ci <- out$value$bootstrap_ci
  expect_true("rotostats_warning_single_season_bootstrap" %in% out$warnings)
  expect_true(ci$ci_lower < ci$ci_upper)
})

test_that("single-season resampling is confined to the affected category", {
  h <- hist_62(2023:2025)
  h$team_season$SB <- rev(h$team_season$HR)
  spec <- cal_spec(SB = cal(years = 2025L))
  w <- NULL
  res <- withr::with_seed(62, suppressMessages(withCallingHandlers(
    sgp_denominators(
      h, c("HR", "SB"), category_spec = spec, n_bootstrap = 50L
    ),
    warning = function(cnd) {
      if (inherits(cnd, "rotostats_warning_single_season_bootstrap")) {
        w <<- conditionMessage(cnd)
      }
      invokeRestart("muffleWarning")
    }
  )))
  expect_match(w, "SB")
  expect_no_match(w, "HR")
  expect_true(all(is.finite(res$bootstrap_ci$ci_lower)))
})

test_that("multi-season bootstrap still resamples years, without the warning", {
  h <- hist_62(2023:2025)
  out <- withr::with_seed(62, catch_62(
    sgp_denominators(h, "HR", weights = "flat", method = "gap",
                     n_bootstrap = 40L)
  ))
  expect_false("rotostats_warning_single_season_bootstrap" %in% out$warnings)

  by_year <- tapply(h$team_season$HR, h$team_season$YEAR,
                    function(x) diff(range(x)) / 11)
  expected <- withr::with_seed(62, replicate(
    40, mean(by_year[as.character(sample(2023:2025, 3, replace = TRUE))])
  ))
  expect_equal(
    c(out$value$bootstrap_ci$ci_lower, out$value$bootstrap_ci$ci_upper),
    quantile(expected, c(.025, .975), names = FALSE)
  )
})

# ---- Degenerate years -------------------------------------------------------

test_that("a year with one valid team is dropped with a warning", {
  full <- hist_62(2022:2025)
  one <- full
  one$team_season$HR[2:12] <- NA
  without <- list(team_season = full$team_season[-(1:12), ])

  for (m in methods_62) {
    out <- catch_62(sgp_denominators(one, "HR", method = m, n_bootstrap = 10L))
    expect_true("rotostats_warning_too_few_teams" %in% out$warnings, label = m)
    expect_equal(
      out$value$denominators,
      quiet_62(sgp_denominators(without, "HR", method = m))$denominators
    )
    diag <- out$value$year_diagnostics
    expect_equal(diag$weight[diag$year == 2022L], 0)
    expect_equal(diag$n_teams[diag$year == 2022L], 1L)
  }
})

test_that("teams without standings points do not count as valid for OLS", {
  h <- hist_62(2022:2025)
  h$team_season$HR_PTS <- ave(h$team_season$HR, h$team_season$YEAR, FUN = rank)
  without <- list(team_season = h$team_season[-(1:12), ])
  expected <- quiet_62(sgp_denominators(without, "HR"))$denominators

  h$team_season$HR_PTS[2:12] <- NA
  out <- catch_62(sgp_denominators(h, "HR"))
  expect_true("rotostats_warning_too_few_teams" %in% out$warnings)
  expect_equal(out$value$denominators, expected)

  h$team_season$HR_PTS[1] <- NA
  out <- catch_62(sgp_denominators(h, "HR"))
  expect_true("rotostats_warning_empty_category_year" %in% out$warnings)
  expect_equal(out$value$denominators, expected)
})

test_that("tied years are dropped under every method", {
  h <- hist_62(2022:2025)
  without <- list(team_season = h$team_season[-(1:12), ])
  h$team_season$HR[1:12] <- 250
  for (m in methods_62) {
    out <- catch_62(sgp_denominators(h, "HR", method = m))
    expect_true(
      "rotostats_warning_zero_variance_category" %in% out$warnings,
      label = m
    )
    expect_equal(
      out$value$denominators,
      quiet_62(sgp_denominators(without, "HR", method = m))$denominators
    )
  }
})

test_that("no variance in any year gives NA with a warning, never 0", {
  for (m in methods_62) {
    out <- catch_62(sgp_denominators(
      hist_62(2023:2025, sd = 0), "HR", method = m, n_bootstrap = 5L
    ))
    expect_true("rotostats_warning_no_valid_years" %in% out$warnings, label = m)
    expect_identical(out$value$denominators, c(HR = NA_real_))
  }
})

# ---- Zero and infinite denominators -----------------------------------------

test_that("a zero trimmed-gap denominator aborts", {
  # Only the lowest and highest teams differ, so trimming leaves all-zero gaps.
  h <- list(team_season = data.frame(
    YEAR = rep(2023:2025, each = 12), TEAM_ID = rep(LETTERS[1:12], 3),
    HR = rep(c(200, rep(250, 10), 300), 3)
  ))
  expect_error(
    quiet_62(sgp_denominators(h, "HR", method = "trimmed_gap")),
    class = "rotostats_error_invalid_denominator"
  )
  gap <- quiet_62(sgp_denominators(h, "HR", method = "gap"))
  expect_equal(gap$denominators, c(HR = 100 / 11))
})

test_that("an infinite OLS denominator aborts and names the category", {
  h <- hist_62(2023:2025)
  h$team_season$SB <- h$team_season$HR
  h$team_season$SB_PTS <- 6.5
  expect_error(
    quiet_62(sgp_denominators(h, c("HR", "SB"))),
    regexp = "SB = Inf",
    class = "rotostats_error_invalid_denominator"
  )
})
