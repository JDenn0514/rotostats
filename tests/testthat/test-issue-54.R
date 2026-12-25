# Issue #54: pools in zaa(), zar() and pvm() included unrostered players, and
# pvm() accepted negative, missing and repeated `cat_pct` weights.

quiet_54 <- function(x) suppressWarnings(suppressMessages(x))

config_54 <- function(batting = c("HR", "AVG"), pitching = c("K", "ERA")) {
  league_config(
    2L, c(C = 1, `1B` = 1), c(SP = 1, RP = 1),
    batting_categories = batting, pitcher_categories = pitching
  )
}

# Two rostered players and one unrostered (ending in "x") per position. Built by
# hand, so nothing here depends on replacement_level().
players_54 <- function() {
  data.frame(
    PLAYER_ID = c("C1", "C2", "Cx", "B1", "B2", "Bx",
                  "S1", "S2", "Sx", "R1", "R2", "Rx"),
    POS_ELIGIBILITY = rep(c("C", "1B", "SP", "RP"), each = 3),
    HR = c(30, 10, 0, 40, 20, 35, rep(NA, 6)),
    AVG = c(0.300, 0.260, 0.290, 0.280, 0.240, 0.200, rep(NA, 6)),
    AB = c(500, 400, 100, 600, 500, 300, rep(NA, 6)),
    K = c(rep(NA, 6), 200, 160, 100, 80, 40, 60),
    ERA = c(rep(NA, 6), 2.5, 4, 2, 3.5, 4, 6),
    IP = c(rep(NA, 6), 200, 160, 50, 60, 60, 40)
  )
}

flag_54 <- c(TRUE, TRUE, FALSE)

repl_54 <- function(p = players_54(), cfg = config_54(), rostered = flag_54) {
  r <- make_repl(
    p, cfg,
    position_assignments = stats::setNames(p$POS_ELIGIBILITY, p$PLAYER_ID)
  )
  attr(r, "rostered") <- if (!is.null(rostered)) rep_len(rostered, nrow(p))
  r$params <- list(multi_pos = "highest_par")
  r$replacement_stats <- data.frame(
    position = c("C", "1B", "SP", "RP"),
    HR = c(10, 20, NA, NA), AVG = c(0.250, 0.250, NA, NA), AB = c(400, 400, NA, NA),
    K = c(NA, NA, 140, 40), ERA = c(NA, NA, 4, 4), IP = c(NA, NA, 150, 50)
  )
  r
}

# Projections of the issue's example
league_54 <- function() {
  p <- make_projections_data(200)
  pit <- p$pos_eligibility %in% c("SP", "RP")
  for (v in c("W", "SV")) p[[v]][pit & is.na(p[[v]])] <- 0
  cfg <- league_config(
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3),
    c(SP = 6, RP = 3),
    batting_categories = c("HR", "R", "RBI", "SB", "AVG"),
    pitcher_categories = c("W", "K", "SV", "ERA", "WHIP"),
    keeper = TRUE
  )
  list(config = cfg, replacement = quiet_54(replacement_level(p, cfg)))
}

unrostered_warning <- "rotostats_warning_unrostered_in_pool"

test_that("zaa() scores everyone against the rostered players of the pool", {
  expect_no_warning(z <- zaa(replacement = repl_54()))
  expect_equal(z$player_id, players_54()$PLAYER_ID)
  # HR: C mean 20, SD 10; 1B mean 30, SD 10
  expect_equal(z$zaa_HR[1:6], c(1, -1, -2, 1, -1, 0.5))
  # AVG at C: mean .280, SD .020, so raw z 1, -1, 0.5; times AB 500, -400, 50;
  # SD of 500 and -400 is 450
  expect_equal(z$zaa_AVG[1:3], c(500, -400, 50) / 450)
  # K over all pitchers: rostered 200, 160, 80, 40 have mean 120, SD sqrt(4000)
  expect_equal(z$zaa_K[7:12], c(80, 40, -20, -40, -80, -60) / sqrt(4000))
  # (Mean ERA 3.5 - ERA) times IP; the raw SD cancels out
  zv <- c(200, -80, 75, 0, -30, -100)
  expect_equal(z$zaa_ERA[7:12], zv / pop_sd(zv[c(1, 2, 4, 5)]))

  d <- attr(z, "distribution")
  expect_equal(d$batter$C$HR, list(mean = 20, sd = 10))
  expect_equal(d$batter$C$AVG$sd_vol, 450)
  expect_equal(d$pitcher$K$mean, 120)
})

test_that("combined and split pools use rostered players only", {
  z <- zaa(
    replacement = repl_54(), batter_pool = "combined", pitcher_pool = "split"
  )
  # HR: 30, 10, 40, 20 have mean 25, SD sqrt(125)
  expect_equal(z$zaa_HR[1:6], c(5, -15, -25, 15, -5, 10) / sqrt(125))
  # K: SP mean 180, SD 20; RP mean 60, SD 20
  expect_equal(z$zaa_K[7:12], c(1, -1, -4, 1, -1, 0))
})

test_that("unrostered stats never move rostered values", {
  other <- players_54()
  x <- !rep_len(flag_54, 12L)
  other$HR[x] <- other$HR[x] * 3 + 5
  other$AVG[x] <- other$AVG[x] + 0.1
  other$K[x] <- 500
  other$ERA[x] <- 9
  other[x, c("AB", "IP")] <- 700
  for (f in list(
    function(r) zar(r, include_raw = TRUE),
    function(r) zar(r, include_raw = TRUE, pitcher_pool = "split",
                    batter_pool = "combined"),
    function(r) pvm(r),
    function(r) pvm(r, rate_pool = "pool_average"),
    function(r) pvm(r, rate_pool = "fixed_baseline",
                    baseline = c(AVG = .25, ERA = 4)),
    function(r) pvm(r, sub_replacement = "negative")
  )) {
    before <- quiet_54(f(repl_54()))
    after <- quiet_54(f(repl_54(other)))
    expect_equal(after[!x, ], before[!x, ])
    expect_false(isTRUE(all.equal(after[x, ], before[x, ])))
  }
})

test_that("zar() scores the replacement line against the same pool", {
  z <- zar(repl_54(), include_raw = TRUE)
  # Replacement HR: C (10 - 20) / 10 = -1; 1B (20 - 30) / 10 = -1
  expect_equal(z$zar_HR[1:6], z$zaa_HR[1:6] + 1)
  # Replacement K: SP 140 is 20 above the mean, RP 40 is 80 below
  expect_equal(
    z$zar_K[7:12], z$zaa_K[7:12] - rep(c(20, -80), each = 3) / sqrt(4000)
  )
  expect_equal(z$rostered, rep_len(flag_54, 12L))
})

test_that("rostered shares sum to 1 and unrostered ones use the same pool", {
  r <- repl_54()
  v <- quiet_54(pvm(r))
  # Replacement HR is 15 over both positions: 15 + 25 + 5 over it, plus Bx's 20
  expect_equal(v$pvm_HR[1:6], c(15, 0, 0, 25, 5, 20) / 45)
  # Mean AB of the rostered is 500; .250 is replacement level for AVG
  expect_equal(
    v$pvm_AVG[1:6], c(.05 * 500, .01 * 400, .04 * 100, .03 * 600, 0, 0) / 47
  )
  # Mean AVG of the rostered players above replacement is .280
  avg <- quiet_54(pvm(r, rate_pool = "pool_average"))
  expect_equal(avg$pvm_AVG[1:6], c(10, 0, 1, 0, 0, 0) / 10)

  for (pool in c("ip_weighted", "pool_average", "fixed_baseline")) {
    for (sub in c("clip", "negative")) {
      v <- quiet_54(pvm(
        r, rate_pool = pool, sub_replacement = sub,
        baseline = c(AVG = .25, ERA = 4)
      ))
      shares <- as.matrix(v[v$rostered, grep("^pvm_", names(v))])
      expect_equal(unname(colSums(pmax(shares, 0), na.rm = TRUE)), rep(1, 4))
    }
  }
})

test_that("category counts of weight_method use rostered players", {
  p <- players_54()
  # Only an unrostered catcher steals bases, so catchers contribute to 1 of the
  # 2 categories that batters contribute to
  p$SB <- c(0, 0, 5, 10, 20, 0, rep(NA, 6))
  r <- repl_54(p, config_54(c("HR", "SB")))
  r$replacement_stats$SB <- c(0, 5, NA, NA)
  z <- quiet_54(zar(r, include_raw = TRUE, weight_method = "linear"))
  m <- c(0.5, 0.5, 0.5, rep(1, 9))
  for (prefix in c("zaa", "zar")) {
    cats <- as.matrix(z[startsWith(names(z), paste0(prefix, "_"))])
    expect_equal(
      z[[paste0("total_", prefix)]], unname(rowSums(cats, na.rm = TRUE)) * m
    )
  }

  p$K[p$PLAYER_ID != "Sx" & !is.na(p$K)] <- 0
  expect_warning(
    zaa(replacement = repl_54(p), weight_method = "linear"),
    "having 1 non-zero categories",
    class = "rotostats_warning_auto_weight_combined_pool"
  )
})

test_that("weight_method does nothing when rostered batters contribute nothing", {
  p <- players_54()
  # Only the unrostered batters have home runs or hits
  p[c(1, 2, 4, 5), c("HR", "AVG")] <- 0
  z <- quiet_54(zaa(replacement = repl_54(p), weight_method = "linear"))
  expect_equal(attr(z, "multiplier"), rep(1, 12))
})

test_that("a rostered pool without spread gives 0, and without the stat NA", {
  p <- players_54()
  # Only the unrostered catcher differs
  p$HR[1:3] <- c(0.1, 0.1, 9)
  p$AVG[1:2] <- 0.3
  p$HR[4:5] <- NA
  z <- quiet_54(zar(repl_54(p), include_raw = TRUE))
  expect_equal(z$zaa_HR[1:3], c(0, 0, 0))
  expect_equal(z$zar_HR[1:3], c(0, 0, 0))
  expect_equal(z$zaa_AVG[1:3], c(0, 0, 0))
  # Bx has home runs, but no rostered 1B does, so there is no pool to use
  expect_true(all(is.na(z$zaa_HR[4:6])))
  expect_true(all(is.na(z$zar_HR[4:6])))
  expect_true(all(is.finite(z$total_zar)))

  # Same for a rate stat nobody rostered has
  p <- players_54()
  p$AVG[4:5] <- NA
  z <- quiet_54(zaa(replacement = repl_54(p)))
  expect_true(all(is.na(z$zaa_AVG[4:6])))
})

test_that("population SD of equal values is exactly 0", {
  for (n in 2:50) {
    expect_identical(.pop_sd(rep(0.1, n)), 0)
  }
})

test_that("a missing stat is still reported for unrostered players", {
  p <- players_54()
  p$HR[3] <- NA
  expect_warning(
    z <- zar(repl_54(p)), "\"HR\": 1 batter",
    class = "rotostats_warning_missing_stat"
  )
  expect_true(is.na(z$zar_HR[3]))
  expect_equal(z$zar_HR[-3], zar(repl_54())$zar_HR[-3])
})

test_that("a pool with fewer than two rostered players uses all its players", {
  p <- players_54()
  for (catchers in list(c(TRUE, FALSE, FALSE), c(FALSE, FALSE, FALSE))) {
    r <- repl_54(rostered = c(catchers, rep(flag_54, 3)))
    expect_warning(
      z <- zaa(replacement = r), "\"C\": [01] of 3",
      class = unrostered_warning
    )
    hr <- p$HR[1:3]
    expect_equal(z$zaa_HR[1:3], (hr - mean(hr)) / pop_sd(hr))
    # other pools are unaffected
    usual <- zaa(replacement = repl_54())
    expect_equal(z$total_zaa[4:12], usual$total_zaa[4:12])
  }
  # In a combined pool the catchers join the other batters
  expect_no_warning(
    zaa(replacement = r, batter_pool = "combined"), class = unrostered_warning
  )
  # A player alone at the position has nobody to add
  lone <- p[-(2:3), ]
  expect_no_warning(
    z <- zaa(replacement = repl_54(lone, rostered = TRUE)),
    class = unrostered_warning
  )
  expect_equal(z$zaa_HR[1], 0)
})

test_that("pvm() uses all players of a side without rostered players", {
  r <- repl_54(rostered = c(rep(flag_54, 2), rep(FALSE, 6)))
  expect_warning(
    v <- pvm(r), "\"pitcher\": 0 of 6", class = unrostered_warning
  )
  expect_equal(sum(v$pvm_K[7:12]), 1)
  expect_equal(sum(v$pvm_HR[1:6][flag_54]), 1)
  # One rostered player is enough for a share
  r <- repl_54(rostered = c(rep(flag_54, 2), TRUE, rep(FALSE, 5)))
  expect_no_warning(v <- pvm(r), class = unrostered_warning)
  expect_equal(v$pvm_K[7], 1)
})

test_that("a side that scores no category does not warn", {
  cfg <- config_54(pitching = character(0))
  r <- repl_54(cfg = cfg, rostered = c(rep(flag_54, 2), rep(FALSE, 6)))
  expect_no_warning(z <- zar(r), class = unrostered_warning)
  expect_no_warning(v <- pvm(r), class = unrostered_warning)
  expect_equal(z$zar_HR, zar(repl_54())$zar_HR)
  expect_equal(nrow(v), 12L)
})

test_that("without a rostered flag every player counts, with a warning", {
  r <- repl_54(rostered = NULL)
  everyone <- repl_54(rostered = TRUE)
  for (f in list(function(r) zaa(replacement = r), zar, pvm)) {
    expect_warning(
      out <- f(r), "does not say who is rostered", class = unrostered_warning
    )
    same <- quiet_54(f(everyone))
    cols <- setdiff(names(out), "rostered")
    expect_equal(out[cols], same[cols])
  }
})

test_that("zaa(stats, config) uses every row and says so", {
  expect_no_warning(
    suppressMessages(z <- zaa(players_54(), config_54())),
    class = unrostered_warning
  )
  expect_message(zaa(players_54(), config_54()), "using all rows")
  expect_equal(
    z$total_zaa,
    zaa(replacement = repl_54(rostered = TRUE))$total_zaa
  )
})

test_that("two-way players count toward a pool per row", {
  p <- players_54()
  p$PLAYER_ID[c(3, 7)] <- "TW" # unrostered as catcher, rostered as SP
  p$PLAYER_TYPE <- rep(c("batter", "pitcher"), each = 6)
  expect_equal(zar(repl_54(p))$total_zar, zar(repl_54())$total_zar)
})

test_that("the issue's example pools only rostered players and prices them", {
  l <- league_54()
  v <- pvm(l$replacement)
  z <- quiet_54(zar(l$replacement, include_raw = TRUE))
  expect_gt(sum(!v$rostered), 0)
  shares <- as.matrix(v[v$rostered, grep("^pvm_", names(v))])
  expect_equal(unname(colSums(shares, na.rm = TRUE)), rep(1, 10))
  # rostered z-scores average 0 with SD 1 at every position
  hr <- split(z$zaa_HR[z$rostered], z$position[z$rostered])
  hr <- hr[!names(hr) %in% c("SP", "RP")]
  expect_equal(unname(vapply(hr, mean, 0)), rep(0, length(hr)))
  expect_equal(unname(vapply(hr, pop_sd, 0)), rep(1, length(hr)))

  # every projected player keeps a row and a finite value
  n <- nrow(attr(l$replacement, "projections"))
  expect_equal(c(nrow(v), nrow(z)), c(n, n))
  expect_true(all(is.finite(c(v$total_pvm, z$total_zar))))

  d <- quiet_54(dollar_values(list(zscore = z, pvm = v), l$config))
  for (col in c("dollars_zscore", "dollars_pvm")) {
    expect_equal(sum(d[[col]]), 12 * 260)
    expect_true(all(d[[col]][!d$rostered] == 0))
  }

  # one rostered keeper and one from outside the pool
  keep <- d[c(which(d$rostered)[1], which(!d$rostered)[1]), ]
  out <- adjust_keeper_inflation(
    d,
    data.frame(
      player_id = keep$player_id, player_type = keep$player_type,
      salary = c(5, 3)
    ),
    l$config
  )
  expect_equal(nrow(out), n)
  open <- !out$player_id %in% keep$player_id
  for (col in c("dollars_zscore_adj", "dollars_pvm_adj")) {
    expect_equal(sum(out[[col]][open]), 12 * 260 - 8)
  }
})

test_that("cat_pct rejects negative, missing and repeated weights", {
  r <- repl_54()
  bad <- function(w, pattern) {
    expect_error(
      pvm(r, cat_pct = w), pattern, class = "rotostats_error_invalid_parameter"
    )
  }
  bad(c(HR = -0.5, AVG = 0.5, K = 0.5, ERA = 0.5), "\"HR\"")
  bad(c(HR = NA, AVG = 0.5, K = 0.25, ERA = 0.25), "\"HR\"")
  bad(c(HR = NaN, AVG = 0.5, K = 0.25, ERA = Inf), "\"HR\" and \"ERA\"")
  bad(c(HR = 0.25, AVG = 0.25, K = 0.25, ERA = 0.25, HR = 0.25), "one entry")
  bad(c(HR = 0.25, AVG = 0.25, K = 0.25, ERA = 0.25, hr = 0), "one entry")

  # a weight of 0 is allowed, in any order and letter case
  v <- quiet_54(pvm(r, cat_pct = c(era = 0, k = 0.5, avg = 0.25, hr = 0.25)))
  expect_equal(attr(v, "cat_pct"), c(HR = 0.25, AVG = 0.25, K = 0.5, ERA = 0))
  # a category without a weight keeps its own class
  expect_error(
    pvm(r, cat_pct = c(HR = 0.5, AVG = 0.5)),
    class = "rotostats_error_category_mismatch"
  )
})
