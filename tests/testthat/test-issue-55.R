# Regression tests for issue #55: replacement_level() ranks rate stats by
# volume-weighted contribution, (rate - replacement rate) x IP or AB.

cfg55 <- function(bat = c("HR", "R", "RBI", "SB", "AVG"),
                  pit = c("W", "K", "SV", "ERA", "WHIP")) {
  league_config(
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3),
    c(SP = 6, RP = 3),
    batting_categories = bat, pitcher_categories = pit
  )
}

proj55 <- function(seed = 42L) {
  p <- make_projections_data(200, 90, 50, seed = seed)
  pit <- p$pos_eligibility %in% c("SP", "RP")
  for (v in c("W", "SV")) p[[v]][pit & is.na(p[[v]])] <- 0
  p
}

test_that("a 1 IP, 0.00 ERA pitcher is not rostered over a full-season starter", {
  p <- make_projections_data(200) # the issue's data
  pit <- p$pos_eligibility %in% c("SP", "RP")
  for (v in c("W", "SV")) p[[v]][pit & is.na(p[[v]])] <- 0
  i <- which(p$pos_eligibility == "SP")[1]
  p[i, c("IP", "ERA", "WHIP", "K", "W")] <- list(1, 0, 0, 1, 0)

  for (multi_pos in c("highest_par", "primary")) {
    rostered <- attr(
      replacement_level(p, cfg55(), multi_pos = multi_pos), "rostered"
    )
    expect_false(rostered[i])
    # the spot goes to a full-season starter
    expect_equal(sum(rostered & p$pos_eligibility == "SP"), 72)
  }
  # pass 1 alone, before any replacement rate exists
  expect_warning(
    r1 <- replacement_level(p, cfg55(), max_iter = 1L),
    class = "rotostats_warning_convergence_not_reached"
  )
  expect_false(attr(r1, "rostered")[i])
})

test_that("a 1 AB, 1.000 AVG batter is not rostered", {
  p <- proj55()
  i <- which(p$pos_eligibility == "OF")[1]
  p[i, c("HR", "R", "RBI", "SB", "AVG", "AB")] <- list(0, 0, 0, 0, 1, 1)
  expect_false(attr(replacement_level(p, cfg55()), "rostered")[i])
})

test_that("rate_contribution() is (rate - baseline) x volume", {
  era <- c(3, 5, 0, 4)
  ip <- c(200, 100, 1, 50)
  # against replacement rates, one per player
  expect_equal(
    rate_contribution(era, ip, c(4.5, 4.5, 4, 4), 1:4),
    c(-300, 50, -4, 0)
  )
  # no replacement rates: the volume-weighted mean rate of the pool
  mean_era <- (3 * 200 + 5 * 100) / 300
  expect_equal(
    rate_contribution(era, ip, NULL, 1:2),
    (era - mean_era) * ip
  )
  # a player without a replacement rate falls back to the same mean
  expect_equal(
    rate_contribution(era, ip, c(4.5, NA, 4, 4), 1:2),
    c(-300, (5 - mean_era) * 100, -4, 0)
  )
  # no volume contributes 0, a missing rate stays missing
  expect_equal(
    rate_contribution(c(3, 9, NA, NA), c(NA, 0, 0, 100), rep(4, 4), 1:4),
    c(0, 0, 0, NA)
  )
})

test_that("volume helps a good rate and hurts a bad one", {
  p <- data.frame(ERA = c(3, 3, 6, 6), IP = c(200, 100, 200, 100))
  z <- compute_pool_zscores(
    p, 4L, "ERA", 1L, "IP",
    inverse_cats = "ERA", rate_vols = c(ERA = "IP"),
    repl_rates = data.frame(ERA = rep(4.5, 4))
  )
  expect_equal(order(z, decreasing = TRUE), c(1, 2, 4, 3))
})

test_that("a user-supplied rate denominator is used for ranking", {
  p <- proj55()
  p$MYRATE <- p$AVG
  p$G <- p$AB / 4
  i <- which(p$pos_eligibility == "OF")[1]
  p[i, c("HR", "MYRATE", "G")] <- list(0, 1, 1)
  expect_warning(cfg <- cfg55(bat = c("HR", "MYRATE")), "Unrecognized")
  weighted <- replacement_level(p, cfg, rate_denominators = c(MYRATE = "G"))
  expect_false(attr(weighted, "rostered")[i])
  # without a denominator the stat is a total, and 1 is far above the rest
  expect_true(attr(replacement_level(p, cfg), "rostered")[i])
})

test_that("pass 1 has no baseline; later passes use pass 1's lines by position", {
  p <- proj55()
  first <- suppressWarnings(
    replacement_level(p, cfg55(), multi_pos = "primary", max_iter = 1L)
  )$replacement_stats

  real <- compute_pool_zscores
  passes <- list()
  local_mocked_bindings(
    compute_pool_zscores = function(..., repl_rates) {
      passes[[length(passes) + 1L]] <<- list(repl_rates)
      real(..., repl_rates = repl_rates)
    }
  )
  r <- replacement_level(p, cfg55(), multi_pos = "primary")
  expect_equal(length(passes), 2 * attr(r, "iterations")) # batters, pitchers
  expect_null(passes[[1]][[1]])
  expect_null(passes[[2]][[1]])

  sp <- p$pos_eligibility[p$pos_eligibility %in% c("SP", "RP")]
  for (k in seq(4, length(passes), by = 2)) {
    expect_equal(
      passes[[k]][[1]]$ERA, first$ERA[match(sp, first$position)]
    )
  }
})

test_that("ranking on replacement rates still converges", {
  # Pools with a wide spread of playing time. Re-estimating the baseline on
  # every pass makes most of these oscillate until max_iter.
  for (seed in 1:6) {
    p <- proj55(seed)
    set.seed(seed)
    p$IP <- p$IP * runif(nrow(p), 0.3, 1.2)
    p$AB <- p$AB * runif(nrow(p), 0.3, 1.3)
    expect_no_warning(
      r <- replacement_level(p, cfg55(), multi_pos = "primary")
    )
    expect_true(attr(r, "converged"))
    expect_equal(attr(r, "delta"), 0)
  }
})

test_that("a side with no scored categories gives 0, not NaN", {
  p <- proj55()
  expect_identical(
    compute_pool_zscores(
      p[1:5, ], 3L, character(0L), 1L, "AB",
      inverse_cats = character(0L), rate_vols = character(0L)
    ),
    rep(0, 5)
  )
  # a player with no value in any scored category has no score
  z <- compute_pool_zscores(
    data.frame(HR = c(10, NA, 20)), 3L, "HR", 1L, "HR",
    inverse_cats = character(0L), rate_vols = character(0L)
  )
  expect_true(is.na(z[2]) && !is.nan(z[2]))

  for (cfg in list(cfg55(pit = character(0L)), cfg55(bat = character(0L)))) {
    r <- replacement_level(p, cfg)
    rostered <- attr(r, "rostered")
    is_pit <- p$pos_eligibility %in% c("SP", "RP")
    expect_equal(sum(rostered[is_pit]), 108)
    expect_equal(sum(rostered[!is_pit]), 96)
    nums <- unlist(r$replacement_stats[vapply(r$replacement_stats, is.numeric, NA)])
    expect_false(any(is.nan(nums)))
    expect_false(anyNA(r$positional_adjustments))
  }
})
