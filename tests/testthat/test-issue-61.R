# tests/testthat/test-issue-61.R
#
# replacement_from_prices(): pitcher slots, whole-number doubles, missing prices,
# trimming per side on standardized stats, and categories of the other side.

suppressed <- "rotostats_warning_calibration_suppressed"
missing_stat <- "rotostats_warning_missing_stat"

# $1 players; `...` are the stat columns
prices_61 <- function(pos, ..., price = 1) {
  data.frame(
    year = 2023, player_name = paste0("p", seq_along(pos)), price = price,
    pos_eligibility = pos, ...
  )
}

# 40 batters and 40 pitchers, each with the stats and playing time of their side.
# The stats are spread evenly, so no trim_method finds an overperformer.
both_sides_61 <- function() {
  spread <- function(from, to) sample(seq(from, to, length.out = 40))
  pos <- rep(c("C", "1B", "OF", "OF", "SP", "SP", "RP", "RP"), 10)
  pit <- pos %in% c("SP", "RP")
  pr <- prices_61(pos, HR = NA_real_, AVG = NA_real_, K = NA_real_, ERA = NA_real_)
  withr::with_seed(61, {
    pr$HR[!pit] <- spread(4, 12)
    pr$AVG[!pit] <- spread(.225, .275)
    pr$K[pit] <- spread(70, 110)
    pr$ERA[pit] <- spread(3.9, 5.1)
    pr$AB <- pr$IP <- NA_real_
    pr$AB[!pit] <- spread(300, 400)
    pr$IP[pit] <- spread(60, 80)
  })
  pr
}

from_prices_61 <- function(prices, slots, bat = c("HR", "AVG"),
                           pit = c("K", "ERA"), min_n = 5L, ...) {
  replacement_from_prices(prices, 12, slots, bat, pit, calibration_min_n = min_n, ...)
}

# Rates are weighted by playing time (#95)
line_61 <- function(players, stat) {
  volume <- c(AVG = "AB", ERA = "IP")[stat]
  if (is.na(volume)) {
    return(mean(players[[stat]], na.rm = TRUE))
  }
  stats::weighted.mean(players[[stat]], players[[volume]], na.rm = TRUE)
}

n_players <- function(result) {
  s <- result$replacement_stats
  stats::setNames(s$n_band_players, s$position)
}

# --- kinds of roster -----------------------------------------------------------

test_that("the issue's example works with SP slots and with double slots", {
  pr <- prices_61(rep(c("OF", "SP"), 20), HR = rep(c(8, NA), 20), ERA = rep(c(NA, 4.5), 20),
                  IP = rep(c(NA, 60), 20))
  both <- from_prices_61(pr, c(OF = 3L, SP = 6L), "HR", "ERA")$replacement_stats
  expect_identical(both$position, c("OF", "SP"))
  expect_identical(both$HR, c(8, NA))
  expect_identical(both$ERA, c(NA, 4.5))
  expect_identical(both$n_band_players, c(20L, 20L))

  expect_identical(
    from_prices_61(pr, c(OF = 3), "HR", "ERA"),
    from_prices_61(pr, c(OF = 3L), "HR", "ERA")
  )
})

test_that("roster_slots must still be whole, named, known and non-negative", {
  pr <- both_sides_61()
  for (slots in list(c(OF = 2.5), 3, c(OF = -1), c(OF = NA_real_), c(OF = "3"))) {
    expect_error(from_prices_61(pr, slots), "roster_slots")
  }
})

test_that("SP and RP lines are the means of their own players", {
  pr <- both_sides_61()
  pr$is_keeper <- FALSE # no trimming
  r <- from_prices_61(pr, c(C = 1, `1B` = 1, OF = 3, SP = 6, RP = 3))
  s <- r$replacement_stats
  expect_identical(s$position, c("C", "1B", "OF", "SP", "RP"))
  for (i in seq_len(nrow(s))) {
    at_pos <- pr[pr$pos_eligibility == s$position[i], ]
    own <- if (s$position[i] %in% c("SP", "RP")) c("K", "ERA") else c("HR", "AVG")
    expect_equal(unlist(s[i, own]), vapply(own, line_61, 0, players = at_pos))
    expect_true(all(is.na(s[i, setdiff(c("HR", "AVG", "K", "ERA"), own)])))
  }
  expect_named(r$positional_adjustments, s$position)
  expect_false(anyNA(r$positional_adjustments))
  expect_identical(r$params$roster_slots, c(C = 1L, `1B` = 1L, OF = 3L, SP = 6L, RP = 3L))
})

test_that("the scarcer pitcher role gets the higher adjustment", {
  pr <- both_sides_61()
  rp <- pr$pos_eligibility == "RP"
  pr$ERA[rp] <- pr$ERA[rp] + 1
  pr$K[rp] <- pr$K[rp] - 20
  pa <- from_prices_61(pr, c(OF = 3, SP = 6, RP = 3))$positional_adjustments
  expect_gt(pa[["RP"]], 0)
  expect_equal(6 * pa[["SP"]] + 3 * pa[["RP"]], 0)
})

test_that("a side's lines don't depend on the other side being in the league", {
  pr <- both_sides_61()
  both <- from_prices_61(pr, c(C = 1, OF = 3, SP = 6, RP = 3))
  for (slots in list(c(C = 1, OF = 3), c(SP = 6, RP = 3))) {
    one <- from_prices_61(pr, slots)
    in_one <- both$replacement_stats$position %in% names(slots)
    expect_equal(one$replacement_stats, both$replacement_stats[in_one, ])
    expect_equal(one$positional_adjustments, both$positional_adjustments[names(slots)])
  }
})

test_that("leagues with only SP or only RP slots work", {
  pr <- both_sides_61()
  for (slots in list(c(OF = 3, SP = 9), c(OF = 3, RP = 9), c(OF = 3, SP = 9, RP = 0))) {
    r <- from_prices_61(pr, slots)
    role <- names(slots)[2]
    expect_identical(r$replacement_stats$position, c("OF", role))
    expect_false(is.na(r$replacement_stats$ERA[2]))
    expect_identical(r$positional_adjustments[[role]], 0)
  }
})

test_that("P slots take every pitcher", {
  pr <- both_sides_61()
  pr$pos_eligibility[pr$pos_eligibility == "RP"][1:5] <- "P"
  pr$is_keeper <- FALSE
  s <- from_prices_61(pr, c(OF = 3, P = 9))$replacement_stats
  expect_identical(s$n_band_players, c(20L, 40L))
  expect_equal(s$ERA[2], line_61(pr[!is.na(pr$ERA), ], "ERA"))
})

test_that("positions with few or no $1 players don't disturb the others", {
  pr <- both_sides_61()
  pr <- pr[pr$pos_eligibility != "RP", ]
  pr <- pr[-which(pr$pos_eligibility == "C")[-1], ]
  pr$is_keeper <- FALSE
  r <- expect_no_warning(from_prices_61(pr, c(C = 1, SS = 1, OF = 3, SP = 6, RP = 3)))
  s <- r$replacement_stats
  expect_identical(n_players(r), c(C = 1L, SS = 0L, OF = 20L, SP = 20L, RP = 0L))
  expect_equal(s$HR[1], pr$HR[pr$pos_eligibility == "C"])
  expect_true(all(is.na(s[s$position %in% c("SS", "RP"), c("HR", "AVG", "K", "ERA")])))
  # NA, not NaN
  expect_false(any(is.nan(unlist(s[c("HR", "AVG", "K", "ERA")]))))
  expect_identical(r$positional_adjustments[["RP"]], 0)
  expect_false(anyNA(r$positional_adjustments))
})

test_that("players without a position the league uses don't count", {
  pr <- both_sides_61()
  slots <- c(`1B` = 1, OF = 3, SP = 6)
  # DH, P (no SP/RP inference) and no eligibility, all with extreme stats
  extra <- prices_61(rep(c("DH", "P", NA), 20), HR = 60, AVG = .4, K = 300, ERA = 1,
                     AB = 600, IP = 200)
  expect_equal(from_prices_61(rbind(pr, extra), slots), from_prices_61(pr, slots))
  expect_warning(
    expect_null(from_prices_61(extra, slots, min_n = 1L)),
    class = suppressed
  )
})

test_that("a side without categories has no players", {
  pr <- both_sides_61()
  expect_warning(
    expect_null(from_prices_61(pr, c(C = 1, SP = 6), pit = character(0), min_n = 15L)),
    class = suppressed
  )
})

test_that("each row counts on its own side only", {
  pr <- both_sides_61()
  pr$player_type <- ifelse(pr$pos_eligibility %in% c("SP", "RP"), "pitcher", "batter")
  pr$is_keeper <- FALSE
  base <- from_prices_61(pr, c(OF = 3, SP = 6))
  # a two-way player: one batter row and one pitcher row, both listing OF and SP
  of <- which(pr$pos_eligibility == "OF")[1]
  sp <- which(pr$pos_eligibility == "SP")[1]
  pr$pos_eligibility[c(of, sp)] <- "OF|SP"
  expect_equal(from_prices_61(pr, c(OF = 3, SP = 6)), base)
})

# --- categories of the other side ----------------------------------------------

test_that("categories of the other side are NA even when the players have them", {
  pr <- both_sides_61()
  clean <- from_prices_61(pr, c(OF = 3, SP = 6))
  bat <- pr$pos_eligibility %in% c("C", "1B", "OF")
  pr$ERA[bat] <- 27
  pr$K[bat] <- 150
  pr$HR[!bat] <- 30
  pr$AVG[!bat] <- .1
  r <- from_prices_61(pr, c(OF = 3, SP = 6))
  expect_equal(r, clean)
  expect_true(all(is.na(r$replacement_stats[1, c("K", "ERA")])))
  expect_true(all(is.na(r$replacement_stats[2, c("HR", "AVG")])))
})

test_that("a category scored on both sides is on both lines", {
  pr <- both_sides_61()
  pr$HR[is.na(pr$HR)] <- 20
  s <- from_prices_61(pr, c(OF = 3, SP = 6), "HR", c("HR", "ERA"))$replacement_stats
  expect_identical(sum(names(s) == "HR"), 1L)
  expect_false(anyNA(s$HR))
  expect_equal(s$HR[2], 20)
})

# --- missing prices --------------------------------------------------------------

test_that("rows without a price are dropped with a message", {
  pr <- both_sides_61()
  slots <- c(OF = 3, SP = 6)
  unsold <- prices_61(rep("OF", 7), HR = 50, AVG = .3, K = NA, ERA = NA, AB = 500, IP = NA,
                      price = NA)
  expect_message(r <- from_prices_61(rbind(pr, unsold), slots), "Dropped 7 rows")
  expect_equal(r, expect_no_message(from_prices_61(pr, slots)))
})

test_that("rows without a price don't count toward calibration_min_n", {
  pr <- both_sides_61()
  pr$price <- NA
  expect_warning(
    expect_null(suppressMessages(from_prices_61(pr, c(OF = 3, SP = 6)))),
    class = suppressed
  )
})

test_that("calibration_min_n sets the smallest pool that is used", {
  pr <- prices_61(rep("OF", 12), HR = 1:12)
  expect_identical(n_players(from_prices_61(pr, c(OF = 3), "HR", character(0), 12L)), c(OF = 12L))
  expect_warning(
    expect_null(from_prices_61(pr, c(OF = 3), "HR", character(0), 13L)),
    class = suppressed
  )
})

# --- trimming --------------------------------------------------------------------

# Batters and pitchers with a group of `n_out` clear overperformers on each side.
# Overperforming pitchers have a lower ERA and more strikeouts.
outliers_61 <- function(n_out = 3L) {
  pr <- both_sides_61()
  bat <- pr$pos_eligibility %in% c("C", "1B", "OF")
  top_b <- which(bat)[seq_len(n_out)]
  top_p <- which(!bat)[seq_len(n_out)]
  pr$HR[top_b] <- 45
  pr$AVG[top_b] <- .330
  pr$K[top_p] <- 260
  pr$ERA[top_p] <- 1.9
  list(prices = pr, out = c(top_b, top_p))
}

test_that("every trim_method removes the overperformers of each side", {
  slots <- c(C = 1, `1B` = 1, OF = 3, SP = 6, RP = 3)
  o <- outliers_61()
  known <- o$prices
  known$is_keeper <- seq_len(nrow(known)) %in% o$out
  expected <- from_prices_61(known, slots)
  for (method in c("iqr", "mad", "kde")) {
    expect_equal(from_prices_61(o$prices, slots, trim_method = method), expected)
  }
})

test_that("trimming doesn't depend on the units of a stat", {
  slots <- c(OF = 3, SP = 6)
  o <- outliers_61()$prices
  scaled <- o
  scaled$HR <- o$HR * 1000
  scaled$ERA <- o$ERA / 1000
  for (method in c("iqr", "mad", "kde")) {
    expect_identical(
      n_players(from_prices_61(scaled, slots, trim_method = method)),
      n_players(from_prices_61(o, slots, trim_method = method))
    )
  }
})

test_that("a high ERA is not overperformance and a low one is", {
  pr <- both_sides_61()
  slots <- c(SP = 6)
  sp <- which(pr$pos_eligibility == "SP")
  n <- function(era) {
    pr$ERA[sp[1]] <- era
    n_players(from_prices_61(pr, slots, pit = "ERA"))[["SP"]]
  }
  expect_identical(n(4.5) - n(0.2), 1L)
  expect_identical(n(4.5), n(12))
})

test_that("a missing stat neither drops nor keeps a player", {
  score <- function(d) .overperformance_score(d, "ERA")
  d <- withr::with_seed(3, data.frame(
    HR = rnorm(40), R = rnorm(40), RBI = rnorm(40), SB = rnorm(40)
  ))
  full <- score(d)
  expect_equal(full, as.vector(scale(rowMeans(scale(d)))))

  # Judged on one stat: compared with everyone on that stat alone
  gap <- d
  gap[1, c("R", "RBI", "SB")] <- NA
  expect_equal(score(gap)[1], as.vector(scale(d$HR))[1])
  # An outlier in the only stat he has still stands out
  gap$HR[1] <- 12
  expect_false(.within_trim_limit(score(gap), "iqr", "batter")[1])
  # Average in the stats he has: kept, although others lack stats too
  gap[1, ] <- list(NA, 0, NA, NA)
  gap[2:10, "R"] <- NA
  for (method in c("iqr", "mad")) {
    expect_true(.within_trim_limit(score(gap), method, "batter")[1])
  }
  # No stat at all: nothing to trim on
  gap[1, ] <- NA
  expect_identical(score(gap)[1], NA_real_)
  expect_true(.within_trim_limit(score(gap), "iqr", "batter")[1])
})

test_that("trimming works for every method when stats are missing", {
  o <- outliers_61()$prices
  o$HR[o$pos_eligibility == "C"][4:6] <- NA
  o$ERA[o$pos_eligibility == "SP"][4:6] <- NA
  o[o$pos_eligibility == "RP", c("K", "ERA")][7, ] <- NA
  slots <- c(C = 1, `1B` = 1, OF = 3, SP = 6, RP = 3)
  for (method in c("iqr", "mad", "kde")) {
    expect_warning(
      r <- from_prices_61(o, slots, trim_method = method), class = missing_stat
    )
    expect_identical(sum(n_players(r)), 74L) # 80 minus three outliers per side
    expect_false(any(is.nan(unlist(r$replacement_stats[c("HR", "AVG", "K", "ERA")]))))
  }
})

test_that("a stat without spread neither drops nor keeps a player", {
  o <- outliers_61()$prices
  slots <- c(OF = 3, SP = 6)
  flat <- cbind(o, SB = ifelse(is.na(o$HR), NA, 0.1), SV = ifelse(is.na(o$K), NA, 0.1))
  flat$SB[which(flat$pos_eligibility == "OF")[5]] <- NA
  for (method in c("iqr", "mad", "kde")) {
    expect_identical(
      n_players(suppressWarnings(from_prices_61(
        flat, slots, c("HR", "AVG", "SB"), c("K", "ERA", "SV"), trim_method = method
      ))),
      n_players(from_prices_61(o, slots, trim_method = method))
    )
  }
})

test_that("identical players are all kept", {
  same <- prices_61(rep("OF", 21), HR = 8, AVG = .255, AB = 301:321)
  for (method in c("iqr", "mad")) {
    r <- from_prices_61(same, c(OF = 3), pit = character(0), trim_method = method)
    expect_identical(n_players(r), c(OF = 21L))
  }
})

test_that("a tie among most players doesn't make everyone above it an outlier", {
  # Saves: 32 of 40 have none, so both the IQR and the MAD are 0
  sv <- c(rep(0, 32), 1:7, 40)
  pr <- prices_61(rep("RP", 40), SV = sv)
  for (method in c("iqr", "mad")) {
    r <- from_prices_61(pr, c(RP = 3), character(0), "SV", trim_method = method)
    expect_identical(n_players(r), c(RP = 39L)) # only the 40
  }
})

test_that("kde ignores dips below the bulk of the players", {
  x <- withr::with_seed(5, c(-8, rnorm(60), rnorm(8, 7, .4)))
  expect_gt(kde_trough(x), 2)
  expect_lt(kde_trough(x), 6)
  # Only a weak player is apart from the rest: nothing to trim
  expect_error(kde_trough(c(-8, 1:20)), class = "rotostats_error_kde_no_trough")
  expect_error(kde_trough(1), class = "rotostats_error_kde_no_trough")
})

test_that("kde without a trough says which side", {
  pr <- both_sides_61() # no group apart among the pitchers
  pr$HR <- outliers_61()$prices$HR
  expect_error(
    from_prices_61(pr, c(OF = 3, SP = 6), trim_method = "kde"),
    "pitcher", class = "rotostats_error_kde_no_trough"
  )
})

test_that("trim_method is ignored with is_keeper", {
  o <- outliers_61()$prices
  o$is_keeper <- c(TRUE, NA, rep(FALSE, nrow(o) - 2))
  r <- lapply(c("iqr", "mad", "kde"), function(m) {
    from_prices_61(o, c(C = 1, `1B` = 1, OF = 3, SP = 6, RP = 3), trim_method = m)
  })
  expect_identical(r[[1]], r[[2]])
  expect_identical(r[[1]], r[[3]])
  expect_identical(sum(n_players(r[[1]])), 79L)
})

# --- missing stats ---------------------------------------------------------------

test_that("missing stats are skipped with a warning", {
  pr <- both_sides_61()
  pr$is_keeper <- FALSE
  sp <- which(pr$pos_eligibility == "SP")
  pr$ERA[sp[1:3]] <- c(NA, NaN, Inf)
  expect_warning(
    r <- from_prices_61(pr, c(OF = 3, SP = 6)),
    "3 of 20 at SP", class = missing_stat
  )
  expect_equal(r$replacement_stats$ERA[2], line_61(pr[sp[-(1:3)], ], "ERA"))
})

test_that("a scored category without a column is NA with a warning", {
  expect_warning(
    r <- from_prices_61(both_sides_61(), c(OF = 3, SP = 6), c("HR", "AVG", "SB")),
    "SB", class = missing_stat
  )
  expect_identical(r$replacement_stats$SB, c(NA_real_, NA_real_))
  expect_false(anyNA(r$positional_adjustments))
})

test_that("a rate without playing time is left out without a warning", {
  pr <- both_sides_61()
  pr$is_keeper <- FALSE
  pr$IP <- ifelse(is.na(pr$K), NA, 60)
  sp <- which(pr$pos_eligibility == "SP")
  pr$ERA[sp[1]] <- 0
  pr$IP[sp[1]] <- 0
  r <- expect_no_warning(from_prices_61(pr, c(OF = 3, SP = 6)))
  expect_equal(r$replacement_stats$ERA[2], mean(pr$ERA[sp[-1]]))
  expect_equal(r$replacement_stats$K[2], mean(pr$K[sp]))
})

test_that("a stat column must be numeric", {
  pr <- both_sides_61()
  pr$HR <- as.character(pr$HR)
  expect_error(
    from_prices_61(pr, c(OF = 3)), class = "rotostats_error_wrong_column_type"
  )
})

# --- package data ----------------------------------------------------------------

test_that("tout_wars_auctions lacks eligibility and stats", {
  slots <- c(C = 1, `1B` = 1, OF = 3, P = 9)
  expect_error(
    replacement_from_prices(tout_wars_auctions, 12, slots, "HR", "ERA"),
    "pos_eligibility", class = "rotostats_error_missing_column"
  )
  tw <- tout_wars_auctions
  tw$pos_eligibility <- tw$position_slot
  expect_warning(
    r <- replacement_from_prices(tw, 12, slots, "HR", "ERA"), class = missing_stat
  )
  expect_true(all(r$replacement_stats$n_band_players > 0))
  expect_true(all(is.na(r$replacement_stats[c("HR", "ERA")])))
})
