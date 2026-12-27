# Regression tests for issue #101: replacement_from_prices() can be told which
# stats are lower-is-better.

# $1 pitchers with ordinary stats, plus one whose `cat` is far too good and one
# whose `cat` is far too bad for a replacement player
prices101 <- function(cat, best, worst) {
  p <- data.frame(
    year = 2024L,
    player_name = c(paste("Pitcher", 1:20), "Best", "Worst"),
    price = 1,
    pos_eligibility = rep(c("SP", "RP"), 11),
    IP = 100
  )
  p[[cat]] <- c(10 + stats::qnorm(stats::ppoints(20)), best, worst)
  p
}

run101 <- function(p, cats, ...) {
  replacement_from_prices(
    p, n_teams = 4L, roster_slots = c(SP = 2L, RP = 1L),
    batting_categories = character(0), pitcher_categories = cats, ...
  )
}

# Mean of `cat` over every pitcher that was kept (Best is SP, Worst is RP)
kept_line <- function(p, cat, drop, pos) {
  mean(p[[cat]][p$player_name != drop & p$pos_eligibility == pos])
}

test_that("trimming removes the pitcher with too few losses, not too many", {
  for (cat in c("L", "BS", "BB", "HR")) {
    p <- prices101(cat, best = 0, worst = 22)
    for (method in c("iqr", "mad", "kde")) {
      lines <- run101(
        p, cat, inverse_categories = cat, trim_method = method
      )$replacement_stats
      expect_equal(lines$n_band_players, c(10, 11), info = paste(cat, method))
      expect_equal(
        lines[[cat]],
        c(kept_line(p, cat, "Best", "SP"), kept_line(p, cat, "Best", "RP")),
        info = paste(cat, method)
      )
    }
  }
})

test_that("a position whose $1 pitchers lose more gets the larger adjustment", {
  p <- prices101("L", best = 10, worst = 10)
  p$L <- p$L + 5 * (p$pos_eligibility == "RP")
  p$is_keeper <- FALSE
  higher <- run101(p, "L")$positional_adjustments
  lower <- run101(p, "L", inverse_categories = "L")$positional_adjustments
  expect_gt(lower[["RP"]], lower[["SP"]])
  expect_equal(lower, -higher)
})

test_that("results without the argument don't change", {
  p <- prices101("ERA", best = 0.5, worst = 25)
  default <- run101(p, "ERA")
  # ERA is on the default list, so the low ERA is the one removed
  expect_equal(default$replacement_stats$n_band_players, c(10, 11))
  expect_identical(run101(p, "ERA", inverse_categories = NULL), default)
  expect_false("inverse_categories" %in% names(attr(default, "config")))
  same <- run101(p, "ERA", inverse_categories = "ERA")
  expect_equal(same$replacement_stats, default$replacement_stats)
  expect_equal(same$positional_adjustments, default$positional_adjustments)
})

test_that("a declared set replaces the default list and ignores case", {
  p <- prices101("ERA", best = 0.5, worst = 25)
  p$L <- 10 # the same for everyone, so ignored in trimming
  # Without ERA in the set, a high ERA counts as good
  only_l <- run101(p, c("ERA", "L"), inverse_categories = "l")
  expect_equal(only_l$replacement_stats$n_band_players, c(11, 10))
  expect_identical(attr(only_l, "config")$inverse_categories, "L")
})

test_that("a set that isn't made of scored categories errors", {
  p <- prices101("L", best = 0, worst = 22)
  for (bad in list("BS", character(0), 1, NA_character_)) {
    expect_error(
      run101(p, "L", inverse_categories = bad),
      class = "rotostats_error_invalid_inverse_categories"
    )
  }
})
