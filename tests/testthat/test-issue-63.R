# Regression tests for issue #63: silently ignored cal_spec() names, misplaced
# 2023 rule-change warning, K%/BB% histories, and rounding in print().

quiet_63 <- function(expr) suppressMessages(suppressWarnings(expr))

hist_63 <- function(...) {
  withr::with_seed(1, {
    ts <- data.frame(
      YEAR = rep(2015:2025, each = 12L),
      TEAM_ID = rep(paste0("T", 1:12), 11L),
      SB = round(rnorm(132, 120, 20)),
      HR = round(rnorm(132, 250, 30)),
      AVG = rnorm(132, 0.255, 0.0055),
      ERA = rnorm(132, 3.9, 0.25)
    )
    list(team_season = cbind(ts, ...))
  })
}

# History as sgp() needs it for K% / BB%: side-specific rates, PA and TBF.
hist_rates_63 <- function() {
  ts <- withr::with_seed(2, data.frame(
    YEAR = rep(2023:2025, each = 12L),
    TEAM_ID = rep(paste0("T", 1:12), 3L),
    HR = rnorm(36, 250, 30),
    `K%_BATTER` = rnorm(36, 0.21, 0.01),
    `K%_PITCHER` = rnorm(36, 0.25, 0.01),
    `BB%_BATTER` = rnorm(36, 0.09, 0.005),
    `BB%_PITCHER` = rnorm(36, 0.07, 0.005),
    IP = 1350, AB = 5500, PA = 6100, TBF = 5600,
    check.names = FALSE
  ))
  list(team_season = ts)
}

warnings_63 <- function(expr, class) {
  found <- character(0)
  suppressMessages(withCallingHandlers(
    expr,
    warning = function(w) {
      if (inherits(w, class)) found <<- c(found, cli::ansi_strip(conditionMessage(w)))
      invokeRestart("muffleWarning")
    }
  ))
  gsub("\\s+", " ", found)
}

messages_63 <- function(expr) {
  found <- character(0)
  suppressWarnings(withCallingHandlers(
    expr,
    message = function(m) {
      found <<- c(found, conditionMessage(m))
      invokeRestart("muffleMessage")
    }
  ))
  found
}

# ---- cal_spec() names -------------------------------------------------------

test_that("cal_spec() names are case-insensitive", {
  h <- hist_63()
  run <- function(spec) {
    quiet_63(sgp_denominators(h, "SB", category_spec = spec))$denominators
  }
  upper <- run(cal_spec(SB = cal(years = after(2022))))
  expect_identical(run(cal_spec(sb = cal(years = after(2022)))), upper)
  expect_identical(run(cal_spec(Sb = cal(years = after(2022)))), upper)
  expect_false(identical(run(NULL), upper))
  expect_named(cal_spec(sb = cal(), `k%_batter` = cal()), c("SB", "K%_BATTER"))
})

test_that("cal_spec() rejects missing and repeated names", {
  expect_error(
    cal_spec(cal(years = after(2022))),
    "1 entry has no name",
    class = "rotostats_error_invalid_category_spec"
  )
  expect_error(
    cal_spec(SB = cal(), cal(), cal()),
    "2 entries have no name",
    class = "rotostats_error_invalid_category_spec"
  )
  expect_error(
    cal_spec(SB = cal(), sb = cal()),
    "SB",
    class = "rotostats_error_invalid_category_spec"
  )
  expect_s3_class(cal_spec(), "cal_spec")
})

test_that("sgp_denominators() rejects category_spec names that are not scored", {
  h <- hist_63()
  spec <- cal_spec(SB = cal(years = after(2022)), HRR = cal(weights = flat()))
  expect_error(
    quiet_63(sgp_denominators(h, c("SB", "HR"), category_spec = spec)),
    "HRR",
    class = "rotostats_error_invalid_category_spec"
  )
  # Also when the categories are inferred, and for an unscored column.
  expect_error(
    quiet_63(sgp_denominators(h, category_spec = spec)),
    class = "rotostats_error_invalid_category_spec"
  )
  expect_error(
    quiet_63(sgp_denominators(h, "HR", category_spec = cal_spec(SB = cal()))),
    class = "rotostats_error_invalid_category_spec"
  )
})

# ---- 2023 rule-change warning -----------------------------------------------

test_that("the 2023 rule-change warning is limited to stolen bases", {
  h <- hist_63()
  cls <- "rotostats_warning_structural_break_flat_weights"
  w <- warnings_63(
    sgp_denominators(h, c("HR", "SB", "AVG", "ERA"), weights = flat()),
    cls
  )
  expect_length(w, 1L)
  expect_match(w, "\"SB\"", fixed = TRUE)
  expect_match(w, "larger bases, limits on pickoff attempts", fixed = TRUE)
  expect_match(w, "cal_spec(SB = cal(years = after(2022)))", fixed = TRUE)
  expect_no_match(w, "shift")

  expect_length(
    warnings_63(sgp_denominators(h, c("HR", "ERA"), weights = flat()), cls),
    0L
  )
})

# ---- K% / BB% histories -----------------------------------------------------

test_that("PA and TBF in the history are playing time, not categories", {
  h <- hist_rates_63()
  cats <- c("HR", "K%_BATTER", "K%_PITCHER", "BB%_BATTER", "BB%_PITCHER")

  inferred <- quiet_63(sgp_denominators(h))
  expect_named(inferred, cats)
  expect_length(
    warnings_63(
      sgp_denominators(h, cats),
      "rotostats_warning_unrecognized_column"
    ),
    0L
  )
  expect_equal(
    inferred$denominators,
    quiet_63(sgp_denominators(h, cats))$denominators
  )
})

# ---- print() ----------------------------------------------------------------

test_that("print() keeps at least 3 significant digits", {
  shown <- function(values) {
    out <- withr::with_options(
      list(digits = 3),
      capture.output(print(rate_denoms(names(values), unname(values))))
    )
    line <- out[grep("Categories", out) + 2L]
    as.numeric(strsplit(trimws(line), "\\s+")[[1L]])
  }
  for (values in list(
    c(HR = 8.12345, AVG = 0.00153),
    c(K = 1234.5678, AVG = 0.00153, WHIP = 0.0104),
    c(HR = 8, X = 0.0000123456)
  )) {
    expect_equal(signif(shown(values), 3), signif(unname(values), 3))
  }
  expect_equal(shown(c(HR = 8.12346, SB = 4.37061)), c(8.1235, 4.3706))
})

test_that("print() handles missing denominators", {
  expect_no_warning(
    expect_output(print(rate_denoms(c("HR", "AVG"), c(NA, 0.00153))), "0.00153")
  )
  expect_no_warning(expect_output(print(rate_denoms("HR", NA_real_)), "NA"))
})

# ---- roto_pts_col -----------------------------------------------------------

test_that("roto_pts_col only excludes the points column", {
  h <- hist_63(TOTAL = 1)
  cats <- c("SB", "HR", "AVG", "ERA")

  msgs <- messages_63(res <- sgp_denominators(h, roto_pts_col = "total"))
  expect_named(res, cats)
  expect_false(any(grepl("not found", msgs)))
  expect_length(
    warnings_63(
      sgp_denominators(h, cats, roto_pts_col = "total"),
      "rotostats_warning_unrecognized_column"
    ),
    0L
  )

  # No message claims a standings check, and a mistyped column is reported.
  expect_false(any(grepl("alidation", messages_63(sgp_denominators(h, cats)))))
  msgs <- messages_63(sgp_denominators(h, cats, roto_pts_col = "totl"))
  expect_true(any(grepl("TOTL.*not found", msgs)))
})
