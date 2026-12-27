# Issue #95: volume-weighted rates in replacement_from_prices(), pvm()'s SP/RP
# split and missing replacement stats, rate_denominators in sgp() and par(), and
# the options named by the multi_pos = "all" errors.

# --- item 1: replacement_from_prices() -------------------------------------------

missing_stat_95 <- "rotostats_warning_missing_stat"

prices_95 <- function(n = 20L) {
  withr::with_seed(95, data.frame(
    year = 2023, player_name = paste0("p", seq_len(4L * n)), price = 1,
    pos_eligibility = rep(c("C", "OF", "SP", "RP"), each = n),
    HR = c(sample(3:12, 2L * n, TRUE), rep(NA, 2L * n)),
    AVG = c(runif(2L * n, .22, .27), rep(NA, 2L * n)),
    AB = c(runif(2L * n, 100, 450), rep(NA, 2L * n)),
    K = c(rep(NA, 2L * n), sample(40:120, 2L * n, TRUE)),
    ERA = c(rep(NA, 2L * n), runif(2L * n, 3.5, 6)),
    IP = c(rep(NA, 2L * n), runif(2L * n, 20, 120)),
    is_keeper = FALSE
  ))
}

from_prices_95 <- function(prices, ...) {
  replacement_from_prices(
    prices, 12, c(C = 1, OF = 3, SP = 6, RP = 3), c("HR", "AVG"), c("K", "ERA"), ...
  )
}

test_that("rate lines are weighted by playing time", {
  pr <- prices_95()
  s <- expect_no_warning(from_prices_95(pr))$replacement_stats
  by_pos <- split(pr, factor(pr$pos_eligibility, s$position))
  weighted <- function(p, rate, vol) {
    unname(vapply(by_pos[p], function(d) sum(d[[rate]] * d[[vol]]) / sum(d[[vol]]), 0))
  }
  expect_equal(s$AVG, c(weighted(c("C", "OF"), "AVG", "AB"), NA, NA))
  expect_equal(s$ERA, c(NA, NA, weighted(c("SP", "RP"), "ERA", "IP")))
  expect_equal(s$K[3], mean(by_pos$SP$K)) # counting stats stay simple means
  # volumes are used, not added to the output
  expect_named(s, c("position", "HR", "AVG", "K", "ERA", "n_band_players", "cliff_detected"))
})

test_that("a few terrible innings barely move the ERA line", {
  pr <- prices_95()
  before <- from_prices_95(pr)$replacement_stats
  pr[nrow(pr), c("ERA", "IP")] <- list(54, 1 / 3)
  after <- from_prices_95(pr)$replacement_stats
  expect_lt(abs(after$ERA[4] - before$ERA[4]), 0.15)
  expect_gt(mean(pr$ERA[61:80]), before$ERA[4] + 2) # the simple mean
})

test_that("without a volume column rates are simple means, with a warning", {
  pr <- prices_95()
  expected <- mean(pr$ERA[pr$pos_eligibility == "RP"])
  unusable <- list(
    absent = NULL, empty = NA, text = "60", not_finite = Inf
  )
  for (ip in unusable) {
    pr["IP"] <- if (is.null(ip)) list(NULL) else list(rep(ip, nrow(pr)))
    expect_warning(r <- from_prices_95(pr), "ERA.*IP.*SP, RP", class = missing_stat_95)
    expect_equal(r$replacement_stats$ERA[4], expected)
    expect_false(anyNA(r$positional_adjustments))
  }
  # the other side is still weighted
  expect_equal(r$replacement_stats$AVG, from_prices_95(prices_95())$replacement_stats$AVG)
  # with trimming too
  pr[c("IP", "is_keeper")] <- NULL
  expect_warning(r <- from_prices_95(pr), "ERA", class = missing_stat_95)
  expect_equal(r$replacement_stats$ERA[4], expected)
})

test_that("a player without a volume is left out of the rate only", {
  pr <- prices_95()
  rp <- which(pr$pos_eligibility == "RP")
  pr$IP[rp[1:3]] <- NA
  expect_warning(r <- from_prices_95(pr), "3 of 20 at RP", class = missing_stat_95)
  rest <- rp[-(1:3)]
  expect_equal(
    r$replacement_stats$ERA[4], stats::weighted.mean(pr$ERA[rest], pr$IP[rest])
  )
  expect_equal(r$replacement_stats$K[4], mean(pr$K[rp]))

  # nobody at the position has one: that line is a simple mean
  pr$IP[rp] <- NA
  seen <- character()
  r <- withCallingHandlers(from_prices_95(pr), warning = function(w) {
    seen <<- c(seen, conditionMessage(w))
    invokeRestart("muffleWarning")
  })
  expect_match(seen, "no `?IP`?\\) at RP", all = FALSE)
  expect_equal(r$replacement_stats$ERA[4], mean(pr$ERA[rp]))
  sp <- pr$pos_eligibility == "SP"
  expect_equal(r$replacement_stats$ERA[3], stats::weighted.mean(pr$ERA[sp], pr$IP[sp]))
})

test_that("trimming compares rates by playing time", {
  pr <- prices_95()
  pr$is_keeper <- NULL
  n <- function(era, ip) {
    pr[61, c("ERA", "IP")] <- list(era, ip)
    r <- replacement_from_prices(pr, 12, c(RP = 3), character(0), "ERA")
    r$replacement_stats$n_band_players
  }
  full <- n(4.5, 60)
  expect_identical(n(0, 1), full) # one scoreless inning is no overperformance
  expect_identical(n(0.5, 150), full - 1L)
})

test_that("equal rates have no spread, whatever the playing time", {
  expect_identical(.weighted_contribution(rep(.255, 21), 301:321 + 0), rep(0, 21))
  expect_identical(.weighted_contribution(c(NA, 1, 3), c(5, NA, 5)), c(NA, NA, 0))
})

test_that("positional adjustments use playing time as replacement_level() does", {
  pr <- prices_95()
  r <- from_prices_95(pr)
  s <- r$replacement_stats
  pit <- pr[pr$pos_eligibility %in% c("SP", "RP"), ]
  slots <- c(SP = 6, RP = 3)
  ip <- vapply(split(pit$IP, pit$pos_eligibility), mean, 0)[names(slots)]
  premium <- function(line, scale, sign) {
    sign * (sum(line * slots) / 9 - line) / scale
  }
  pool_era <- stats::weighted.mean(pit$ERA, pit$IP)
  era <- premium(s$ERA[3:4], stats::sd((pit$ERA - pool_era) * pit$IP), -1) *
    sum(ip * slots) / 9
  k <- premium(s$K[3:4], stats::sd(pit$K), 1)
  expect_equal(unname(r$positional_adjustments[c("SP", "RP")]), (era + k) / 2)
})

test_that("kde trims a group that is far above the others", {
  x <- c(seq(-0.9, 0.3, length.out = 37), 3.19, 3.24, 3.26)
  for (shift in c(0, 1, 20, 1000)) {
    trough <- kde_trough(x + shift * (x > 1))
    expect_gt(trough, 0.3)
    expect_lt(trough, 3.19 + shift)
  }
})

# --- items 2 and 3: pvm()'s baseline ---------------------------------------------

config_95 <- function(pitcher_slots = 9L, pitching = c("K", "ERA"), batting = c("HR", "AVG")) {
  suppressWarnings(league_config(
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3), pitcher_slots,
    batting_categories = batting, pitcher_categories = pitching,
    inverse_categories = if (any(pitching %in% c("ERA", "MYE"))) {
      intersect(pitching, c("ERA", "MYE"))
    }
  ))
}

projections_95 <- function() {
  p <- make_projections_data(200, 110, 80)
  p$PA <- round(p$AB * seq(1.05, 1.2, length.out = nrow(p)))
  p$MYR <- p$AVG
  p$MYE <- p$ERA
  p
}

# The baseline behind contrib_<cat>: a player's stat minus the contribution
baseline_95 <- function(repl, cat, ...) {
  v <- suppressWarnings(
    pvm(repl, include_raw = TRUE, sub_replacement = "negative", ...)
  )
  proj <- attr(repl, "projections")
  sign <- if (cat == "ERA") -1 else 1
  gap <- proj[[cat]][match(v$player_id, proj$PLAYER_ID)] -
    sign * v[[paste0("contrib_", cat)]]
  unique(round(gap[!is.na(gap)], 8))
}

test_that("a single pitcher_slots number is split as in replacement_level()", {
  p <- projections_95()
  splits <- list(
    list(params = list(), slots = c(SP = 5, RP = 4)),
    list(params = list(sp_rp_split_default = c(SP = .7, RP = .3)), slots = c(SP = 6, RP = 3)),
    list(params = list(sp_rp_split_default = c(RP = .7, SP = .3)), slots = c(SP = 3, RP = 6)),
    list(params = list(sp_rp_split_default = c(SP = 1, RP = 0)), slots = c(SP = 9, RP = 0))
  )
  for (s in splits) {
    single <- replacement_level(p, config_95(), replacement_params = s$params)
    named <- replacement_level(p, config_95(s$slots))
    expect_equal(single$replacement_stats, named$replacement_stats)
    expect_equal(pvm(single), pvm(named), ignore_attr = "config")
    line <- single$replacement_stats
    k <- line$K[match(names(s$slots), line$position)]
    k[s$slots == 0] <- 0
    expect_equal(baseline_95(single, "K"), sum(k * s$slots) / 9, tolerance = 1e-6)
  }
})

test_that("the split is recorded, and older objects use the default one", {
  p <- projections_95()
  custom <- c(SP = .7, RP = .3)
  r <- replacement_level(
    p, config_95(), replacement_params = list(sp_rp_split_default = custom)
  )
  expect_identical(r$params$sp_rp_split_default, custom)
  old <- r
  old$params$sp_rp_split_default <- NULL
  line <- stats::setNames(old$replacement_stats$K, old$replacement_stats$position)
  expect_equal(
    baseline_95(old, "K"), (5 * line[["SP"]] + 4 * line[["RP"]]) / 9, tolerance = 1e-6
  )
})

test_that("a missing replacement stat is left out with its slots", {
  r <- replacement_level(projections_95(), config_95(c(SP = 6, RP = 3)))
  s <- r$replacement_stats
  r$replacement_stats$K[s$position == "RP"] <- NA
  r$replacement_stats$HR[s$position == "OF"] <- NaN
  expect_equal(baseline_95(r, "K"), s$K[s$position == "SP"], tolerance = 1e-6)
  others <- !s$position %in% c("OF", "SP", "RP")
  expect_equal(baseline_95(r, "HR"), mean(s$HR[others]), tolerance = 1e-6)
  # the other categories keep their baselines
  expect_equal(
    baseline_95(r, "ERA"),
    sum(s$ERA[match(c("SP", "RP"), s$position)] * c(6, 3)) / 9, tolerance = 1e-6
  )
  # missing at every position of the side: 0 on request (#104)
  r$replacement_stats$K <- NA_real_
  expect_error(baseline_95(r, "K"), class = "rotostats_error_no_replacement_stat")
  expect_equal(baseline_95(r, "K", missing_replacement = "zero"), 0)
})

# --- item 4: sgp(), par() and the SGP ranking ------------------------------------

history_95 <- function() {
  ts <- withr::with_seed(4, data.frame(
    year = rep(2022:2024, each = 12), team_id = rep(paste0("T", 1:12), 3),
    HR = rnorm(36, 230, 25), K = rnorm(36, 1300, 90),
    AVG = rnorm(36, .255, .006), ERA = rnorm(36, 3.9, .3),
    AB = rnorm(36, 5500, 100), PA = rnorm(36, 6100, 100), IP = rnorm(36, 1400, 40)
  ))
  ts$MYR <- ts$AVG
  ts$MYE <- ts$ERA
  list(team_season = ts)
}

denoms_95 <- function(rates = c("AVG", "ERA")) {
  rate_denoms(c("HR", rates[1], "K", rates[2]), c(9, .002, 35, .08))
}

custom_95 <- c(MYR = "AB", MYE = "IP")

config_rates_95 <- function(rates) {
  config_95(c(SP = 6, RP = 3), c("K", rates[2]), c("HR", rates[1]))
}

sgp_95 <- function(rates, overrides = NULL, projections = projections_95(),
                   history = history_95(), ...) {
  suppressMessages(sgp(
    projections, denoms_95(rates), history,
    league_config = config_rates_95(rates), rate_denominators = overrides, ...
  ))
}

values_95 <- function(x, prefix) {
  cols <- grep(paste0("^(", prefix, "|total)_"), names(x), value = TRUE)
  lapply(cols, function(col) x[[col]])
}

test_that("a custom rate identical to AVG or ERA has the same SGP", {
  builtin <- sgp_95(c("AVG", "ERA"))
  custom <- sgp_95(c("MYR", "MYE"), custom_95)
  expect_equal(values_95(custom, "sgp"), values_95(builtin, "sgp"))
  # letter case does not matter, and unscored names are ignored
  mixed <- sgp_95(c("MYR", "MYE"), c(myr = "ab", mYe = "Ip", other = "PA"))
  expect_identical(mixed, custom)
  # without the override it is still a counting stat
  expect_equal(sgp_95(c("MYR", "MYE"))$sgp_MYR, projections_95()$AVG / .002)
})

test_that("a custom rate identical to AVG or ERA has the same PAR", {
  level <- function(rates, overrides = NULL, ...) {
    suppressMessages(replacement_level(
      projections_95(), config_rates_95(rates), rate_denominators = overrides, ...
    ))
  }
  value <- function(repl, rates) {
    suppressWarnings(suppressMessages(
      par(repl, denoms_95(rates), include_raw = TRUE, league_history = history_95())
    ))
  }
  builtin <- level(c("AVG", "ERA"))
  custom <- level(c("MYR", "MYE"), custom_95)
  a <- value(custom, c("MYR", "MYE"))
  b <- value(builtin, c("AVG", "ERA"))
  expect_equal(values_95(a, "(sgp|par)"), values_95(b, "(sgp|par)"))
  expect_equal(
    lapply(attr(a, "replacement_sgp"), unname), lapply(attr(b, "replacement_sgp"), unname)
  )
  # an object saved without the override still works, as a counting stat
  attr(custom, "rate_denominators") <- NULL
  expect_no_error(value(custom, c("MYR", "MYE")))
  expect_gt(max(value(custom, c("MYR", "MYE"))$sgp_MYR, na.rm = TRUE), 100)

  # the ranking of sort_by = "sgp"
  ranked <- function(rates, overrides = NULL) {
    level(rates, overrides, sort_by = "sgp", sgp_denominators = denoms_95(rates),
          league_history = history_95())
  }
  a <- ranked(c("MYR", "MYE"), custom_95)
  b <- ranked(c("AVG", "ERA"))
  expect_equal(unname(as.list(a$replacement_stats)), unname(as.list(b$replacement_stats)))
  for (at in c("rostered", "position_assignments")) {
    expect_identical(attr(a, at), attr(b, at))
  }
})

test_that("an override of a built-in stat takes effect in sgp() and par()", {
  p <- projections_95()
  over_pa <- sgp_95(c("AVG", "ERA"), c(AVG = "PA"))
  expect_equal(over_pa$sgp_ERA, sgp_95(c("AVG", "ERA"))$sgp_ERA)
  # as if PA were the at-bats
  p_swapped <- p
  p_swapped$AB <- p$PA
  h_swapped <- history_95()
  h_swapped$team_season$AB <- h_swapped$team_season$PA
  swapped <- sgp_95(c("AVG", "ERA"), projections = p_swapped, history = h_swapped)
  expect_equal(over_pa$sgp_AVG, swapped$sgp_AVG)
  expect_false(isTRUE(all.equal(over_pa$sgp_AVG, sgp_95(c("AVG", "ERA"))$sgp_AVG)))

  r <- replacement_level(
    p, config_rates_95(c("AVG", "ERA")), rate_denominators = c(AVG = "PA")
  )
  v <- suppressWarnings(suppressMessages(
    par(r, denoms_95(), include_raw = TRUE, league_history = history_95())
  ))
  expect_equal(v$sgp_AVG, over_pa$sgp_AVG[match(v$player_id, over_pa$player_id)])
})

test_that("OPS changes only with a column other than PA", {
  cfg <- rate_config("OPS", "K")
  h <- rate_history()
  h$team_season$OPS <- h$team_season$OBP + h$team_season$SLG
  ops <- function(overrides) {
    suppressMessages(sgp(
      rate_projections(), rate_denoms(c("OPS", "K"), c(.01, 40)), h,
      league_config = cfg, rate_denominators = overrides
    ))$sgp_OPS
  }
  expect_identical(ops(c(OPS = "PA")), ops(NULL))
  p <- rate_projections()
  p$MYO <- p$OPS
  h$team_season$MYO <- h$team_season$OPS
  custom <- suppressMessages(sgp(
    p, rate_denoms(c("MYO", "K"), c(.01, 40)), h,
    league_config = suppressWarnings(rate_config("MYO", "K")),
    rate_denominators = c(MYO = "AB")
  ))$sgp_MYO
  expect_equal(ops(c(OPS = "AB")), custom)
})

test_that("rate_stat_formulas wins over rate_denominators", {
  formulas <- rate_stat_formulas()
  expect_identical(
    sgp_95(c("AVG", "ERA"), c(AVG = "PA"), rate_stat_formulas = formulas),
    sgp_95(c("AVG", "ERA"))
  )
  # a stat the formulas lack still gets its column
  expect_equal(
    sgp_95(c("MYR", "MYE"), custom_95, rate_stat_formulas = formulas),
    sgp_95(c("MYR", "MYE"), custom_95)
  )
})

test_that("sgp() stops when it can't compute a custom rate", {
  rates <- c("MYR", "MYE")
  h <- history_95()
  h$team_season$MYR <- NULL
  expect_error(
    sgp_95(rates, custom_95, history = h), "MYR",
    class = "rotostats_error_missing_required_column"
  )
  h <- history_95()
  h$team_season$PA <- NULL
  expect_error(
    sgp_95(c("AVG", "ERA"), c(AVG = "PA"), history = h), "PA",
    class = "rotostats_error_missing_required_column"
  )
  p <- projections_95()
  p$PA <- NULL
  expect_error(
    sgp_95(c("AVG", "ERA"), c(AVG = "PA"), projections = p), "PA",
    class = "rotostats_error_missing_rate_denominator_column"
  )
  # the league does not score MYR, so its side is unknown
  expect_error(
    suppressMessages(sgp(
      projections_95(), rate_denoms(c("HR", "MYR", "K")), history_95(),
      league_config = config_95(pitching = "K", batting = "HR"),
      rate_denominators = c(MYR = "AB")
    )),
    "MYR", class = "rotostats_error_unknown_rate_stat_formula"
  )
  expect_error(sgp_95(rates, c("AB", "IP")), "rate_denominators")
})

# --- item 5: option names --------------------------------------------------------

test_that("the multi_pos = \"all\" errors name only options that exist", {
  r <- replacement_level(projections_95(), config_95())
  r$params$multi_pos <- "all"
  for (f in list(zar, pvm)) {
    msg <- conditionMessage(expect_error(
      f(r), class = "rotostats_error_multi_pos_all_unsupported"
    ))
    expect_match(msg, "highest_par.*primary.*custom")
    expect_no_match(msg, "best")
  }
})
