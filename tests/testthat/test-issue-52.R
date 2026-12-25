# Issue #52: one missing stat set a category to 0 for the whole pool in zaa()
# and zar(). Pool statistics must come from the players who have the stat.

config_52 <- function() {
  league_config(
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3),
    c(SP = 6, RP = 3),
    batting_categories = c("HR", "R", "RBI", "SB", "AVG"),
    pitcher_categories = c("W", "K", "SV", "ERA", "WHIP")
  )
}

projections_52 <- function() {
  p <- make_projections_data(200)
  pit <- p$pos_eligibility %in% c("SP", "RP")
  for (v in c("W", "SV")) p[[v]][pit & is.na(p[[v]])] <- 0
  p
}

# Row of the nth reliever; the 40th is outside the replacement band
reliever_52 <- function(p, n = 40L) which(p$pos_eligibility == "RP")[n]

quiet_52 <- function(x) suppressWarnings(suppressMessages(x))

repl_52 <- function(p) quiet_52(replacement_level(p, config_52()))

# Six pitchers with an even spread in every stat, for hand-computed values
pitchers_52 <- function() {
  data.frame(
    player_id = paste0("P", 1:6), pos_eligibility = rep(c("SP", "RP"), 3),
    K = c(100, 60, 120, 70, 140, 80), W = c(8, 2, 10, 3, 12, 4),
    ERA = c(3, 3.5, 4, 4.5, 5, 3.2), IP = c(150, 60, 160, 70, 180, 65)
  )
}

pitcher_config_52 <- function() make_zaa_cfg(c("K", "W", "ERA"))

zaa_52 <- function(p, cfg = pitcher_config_52(), ...) {
  p$HR <- NA_real_
  suppressMessages(zaa(p, cfg, ...))
}

test_that("one missing counting stat leaves everyone else's category scored", {
  p <- projections_52()
  i <- reliever_52(p)
  p$K[i] <- NA
  expect_warning(
    z <- zar(repl_52(p), include_raw = TRUE),
    class = "rotostats_warning_missing_stat"
  )
  row <- z$player_id == p$player_id[i]
  pitcher <- z$player_type == "pitcher"
  expect_true(is.na(z$zar_K[row]) && is.na(z$zaa_K[row]))
  expect_false(anyNA(z$zar_K[pitcher & !row]))
  expect_gt(diff(range(z$zar_K, na.rm = TRUE)), 1)

  # Pool statistics are those of the rostered pitchers who have the stat
  k <- p$K[match(z$player_id, p$player_id)]
  pool <- k[pitcher & !row & z$rostered]
  expect_equal(
    z$zaa_K[pitcher & !row], (k[pitcher & !row] - mean(pool)) / pop_sd(pool)
  )
})

test_that("a missing stat does not touch other categories or the other side", {
  p <- projections_52()
  i <- reliever_52(p)
  before <- quiet_52(zar(repl_52(p)))
  p$K[i] <- NA
  after <- quiet_52(zar(repl_52(p)))
  others <- setdiff(grep("^zar_", names(before), value = TRUE), "zar_K")
  expect_equal(after[others], before[others])
  bat <- before$player_type == "batter"
  expect_equal(after$total_zar[bat], before$total_zar[bat])

  # The player's total counts the categories the player does have
  row <- after$player_id == p$player_id[i]
  expect_equal(
    after$total_zar[row], sum(unlist(before[row, others]), na.rm = TRUE)
  )
})

test_that("a missing rate is skipped by both rate-stat steps", {
  p <- pitchers_52()
  p$ERA[2] <- NA
  expect_warning(z <- zaa_52(p), class = "rotostats_warning_missing_stat")
  era <- p$ERA[-2]
  vol <- -(era - mean(era)) / pop_sd(era) * p$IP[-2]
  expect_equal(z$zaa_ERA[-2], vol / pop_sd(vol))
  expect_true(is.na(z$zaa_ERA[2]))
  expect_equal(
    attr(z, "distribution")$pitcher$ERA,
    list(mean = mean(era), sd = pop_sd(era), sd_vol = pop_sd(vol))
  )
})

test_that("a missing batter stat only changes that position's pool", {
  # Scored without replacement_level(), which may reassign multi-position
  # players when a stat changes
  p <- projections_52()
  p <- p[!p$pos_eligibility %in% c("SP", "RP"), ]
  before <- quiet_52(zaa(p, config_52()))
  i <- which(before$position == "1B")[1L]
  p$HR[i] <- NA
  after <- quiet_52(zaa(p, config_52()))
  first <- before$position == "1B"
  expect_equal(after[!first, ], before[!first, ], ignore_attr = TRUE)
  expect_true(is.na(after$zaa_HR[i]))
  rest <- setdiff(which(first), i)
  hr <- p$HR[rest]
  expect_equal(after$zaa_HR[rest], (hr - mean(hr)) / pop_sd(hr))
})

test_that("NaN and infinite stats count as missing", {
  p <- pitchers_52()
  p$ERA[2] <- NA
  p$K[4] <- NA
  expected <- quiet_52(zaa_52(p))
  p$ERA[2] <- Inf
  p$K[4] <- NaN
  expect_warning(z <- zaa_52(p), class = "rotostats_warning_missing_stat")
  expect_equal(z$zaa_ERA, expected$zaa_ERA)
  expect_equal(z$zaa_K, expected$zaa_K)
})

test_that("one warning names every category and its number of players", {
  p <- pitchers_52()
  p$K[1:3] <- NA
  p$ERA[2] <- NA
  n <- 0L
  withCallingHandlers(
    zaa_52(p, pitcher_pool = "split"),
    rotostats_warning_missing_stat = function(w) {
      n <<- n + 1L
      text <- gsub("\"", "", cli::ansi_strip(conditionMessage(w)))
      # Counts add up over the SP and RP pools
      expect_match(text, "K: 3 pitchers", fixed = TRUE)
      expect_match(text, "ERA: 1 pitcher(?!s)", perl = TRUE)
      expect_no_match(text, "W: ", fixed = TRUE)
      invokeRestart("muffleWarning")
    }
  )
  expect_identical(n, 1L)
})

test_that("complete stats, and stats of the other side, do not warn", {
  expect_no_warning(
    zar(repl_52(projections_52())), class = "rotostats_warning_missing_stat"
  )
})

test_that("a player without playing time gets one warning, not two", {
  p <- pitchers_52()
  p[2, c("ERA", "IP")] <- list(NA, 0)
  classes <- character()
  z <- withCallingHandlers(zaa_52(p), warning = function(w) {
    classes <<- c(classes, class(w)[1L])
    invokeRestart("muffleWarning")
  })
  expect_identical(classes, "rotostats_warning_zero_playing_time")
  expect_true(is.na(z$zaa_ERA[2]))
  expect_false(anyNA(z$zaa_ERA[-2]))
  expect_gt(diff(range(z$zaa_ERA[-2])), 1)
})

test_that("a category nobody has is NA for the pool and leaves totals finite", {
  p <- projections_52()
  p[c("K", "ERA")] <- NA_real_
  expect_warning(
    z <- zar(repl_52(p), include_raw = TRUE),
    class = "rotostats_warning_missing_stat"
  )
  expect_true(all(is.na(z[c("zaa_K", "zar_K", "zaa_ERA", "zar_ERA")])))
  expect_true(all(is.finite(z$total_zar)))
  others <- c("zar_W", "zar_SV", "zar_WHIP")
  expect_equal(z$total_zar[z$player_type == "pitcher"],
               rowSums(z[z$player_type == "pitcher", others]))

  p <- pitchers_52()
  p[c("K", "ERA")] <- NA_real_
  dist <- attr(quiet_52(zaa_52(p)), "distribution")$pitcher
  expect_identical(dist$K, list(mean = NA_real_, sd = NA_real_))
  expect_identical(
    dist$ERA, list(mean = NA_real_, sd = NA_real_, sd_vol = NA_real_)
  )
})

test_that("a constant category is 0 for players and replacement alike", {
  p <- projections_52()
  pit <- p$pos_eligibility %in% c("SP", "RP")
  p$ERA[pit] <- 4.1
  p$K[pit] <- 90
  z <- quiet_52(zar(repl_52(p), include_raw = TRUE))
  z <- z[z$player_type == "pitcher", ]
  for (col in c("zaa_K", "zar_K", "zaa_ERA", "zar_ERA")) {
    expect_true(all(z[[col]] == 0), label = col)
  }
})

test_that("a constant category is still NA for a player who is missing it", {
  p <- pitchers_52()
  p$K <- c(NA, rep(90, 5))
  p$ERA <- c(4, NA, rep(4, 4))
  z <- quiet_52(zaa_52(p))
  expect_identical(z$zaa_K, c(NA, rep(0, 5)))
  expect_identical(z$zaa_ERA, c(0, NA, rep(0, 4)))

  # One player with a value has no spread either
  p$K <- c(90, rep(NA, 5))
  expect_identical(quiet_52(zaa_52(p))$zaa_K, c(0, rep(NA, 5)))
})

test_that("zar() gives NA, never 0, when the replacement line has no value", {
  p <- projections_52()
  p$W[p$pos_eligibility %in% c("SP", "RP")] <- 5 # constant category
  repl <- repl_52(p)
  complete <- quiet_52(zar(repl))
  rp_line <- repl$replacement_stats$position == "RP"
  repl$replacement_stats[rp_line, c("K", "W", "ERA")] <- NA_real_

  # No player is missing a stat, so nothing is counted as missing
  expect_no_warning(z <- zar(repl), class = "rotostats_warning_missing_stat")
  rp <- z$position == "RP"
  expect_true(all(is.na(z[rp, c("zar_K", "zar_W", "zar_ERA")])))
  expect_equal(z[!rp, ], complete[!rp, ], ignore_attr = TRUE)
  expect_true(all(is.finite(z$total_zar)))
})
