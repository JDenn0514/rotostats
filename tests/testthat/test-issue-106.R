# Issue #106: zaa(stats, config) had no way to declare a custom rate stat, so it
# was scored as a counting stat. `rate_denominators` names its volume column.

stats_106 <- function(n = 12L) {
  withr::with_seed(106, {
    df <- data.frame(
      player_id = paste0("p", seq_len(4L * n)),
      pos_eligibility = rep(c("1B", "OF", "SP", "RP"), each = n),
      HR = c(sample(5:40, 2L * n, TRUE), rep(0, 2L * n)),
      AVG = c(runif(2L * n, .22, .31), rep(NA, 2L * n)),
      AB = c(runif(2L * n, 100, 600), rep(0, 2L * n)),
      K = c(rep(0, 2L * n), sample(40:220, 2L * n, TRUE)),
      ERA = c(rep(NA, 2L * n), runif(2L * n, 2.5, 5.5)),
      IP = c(rep(0, 2L * n), runif(2L * n, 40, 200))
    )
  })
  df$PA <- df$AB * rep(c(1.05, 1.15), length.out = nrow(df))
  df$MyAvg <- df$AVG
  df$MyEra <- df$ERA
  df
}

# league_config() warns that it does not know the custom names
config_106 <- function(avg = "AVG", era = "ERA") {
  suppressWarnings(classes = "rotostats_warning_unknown_category", league_config(
    n_teams = 12L, roster_slots = c("1B" = 1L, OF = 3L),
    pitcher_slots = c(SP = 5L, RP = 3L),
    batting_categories = c("HR", avg), pitcher_categories = c("K", era),
    inverse_categories = era
  ))
}

zaa_106 <- function(avg = "AVG", era = "ERA", ..., stats = stats_106()) {
  suppressMessages(zaa(stats, config_106(avg, era), ...))
}

custom_106 <- c(MyAvg = "AB", MyEra = "IP")

test_that("a copy of a built-in rate stat scores like the original", {
  pools <- list(
    list(),
    list(batter_pool = "combined", pitcher_pool = "split", weight_method = "sqrt")
  )
  for (args in pools) {
    builtin <- do.call(zaa_106, args)
    custom <- do.call(
      zaa_106, c(list("MyAvg", "MyEra", rate_denominators = custom_106), args)
    )
    expect_equal(custom$zaa_MYAVG, builtin$zaa_AVG)
    expect_equal(custom$zaa_MYERA, builtin$zaa_ERA)
    expect_equal(custom$total_zaa, builtin$total_zaa)
    expect_equal(
      unlist(attr(custom, "distribution"), use.names = FALSE),
      unlist(attr(builtin, "distribution"), use.names = FALSE)
    )
  }
})

test_that("without the argument a custom stat is still a counting stat", {
  s <- stats_106()
  x <- zaa_106("MyAvg")
  first <- s$pos_eligibility == "1B"
  expect_equal(
    x$zaa_MYAVG[first], (s$AVG[first] - mean(s$AVG[first])) / pop_sd(s$AVG[first])
  )
  expect_identical(zaa_106("MyAvg", rate_denominators = NULL), x)
  expect_identical(zaa_106("MyAvg", rate_denominators = character()), x)
})

test_that("letter case and names that are not scored do not matter", {
  expect_identical(
    zaa_106("MyAvg", "MyEra", rate_denominators = c(MYAVG = "ab", myera = "ip", X = "Y")),
    zaa_106("MyAvg", "MyEra", rate_denominators = custom_106)
  )
})

test_that("a built-in rate stat can use another volume column", {
  s <- stats_106()
  by_pa <- zaa_106(rate_denominators = c(AVG = "PA"))
  expect_equal(by_pa$zaa_AVG, zaa_106(stats = transform(s, AB = PA))$zaa_AVG)
  expect_false(isTRUE(all.equal(by_pa$zaa_AVG, zaa_106()$zaa_AVG)))
})

test_that("the volume column must be in stats", {
  expect_error(
    zaa_106("MyAvg", rate_denominators = c(MyAvg = "TBF")),
    "TBF", class = "rotostats_error_missing_column"
  )
})

test_that("rate_denominators must be a named character vector", {
  for (bad in list("AB", c(MyAvg = NA_character_), c(MyAvg = 1), list(MyAvg = "AB"))) {
    expect_error(
      zaa_106("MyAvg", rate_denominators = bad),
      "rate_denominators", class = "rotostats_error_invalid_parameter"
    )
  }
})

test_that("a replacement object's rate_denominators win", {
  s <- stats_106()
  repl <- make_repl(
    s, config_106("MyAvg", "MyEra"),
    position_assignments = stats::setNames(s$pos_eligibility, s$player_id)
  )
  attr(repl, "rate_denominators") <- c(MYAVG = "AB", MYERA = "IP")
  expect_identical(
    zaa(replacement = repl, rate_denominators = c(MyAvg = "PA")),
    zaa(replacement = repl)
  )
})
