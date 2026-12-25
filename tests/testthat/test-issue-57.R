# Issue #57: replacement lines with missing stats, normalized units, SP/RP
# diagnostics, and players without a league.

config_57 <- function(batting = c("HR", "R", "RBI", "SB", "AVG"),
                      pitching = c("W", "K", "SV", "ERA", "WHIP"),
                      league_type = "mixed") {
  league_config(
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3),
    c(SP = 6, RP = 3),
    batting_categories = batting, pitcher_categories = pitching,
    league_type = league_type
  )
}

projections_57 <- function() {
  p <- make_projections_data(200)
  pit <- p$pos_eligibility %in% c("SP", "RP")
  for (v in c("W", "SV")) p[[v]][pit & is.na(p[[v]])] <- 0
  p
}

line_57 <- function(r, pos) {
  as.list(r$replacement_stats[r$replacement_stats$position == pos, ])
}

# Run `expr`, returning its value and its rotostats_warning_missing_stat warnings
with_missing_warnings <- function(expr) {
  msgs <- character(0)
  value <- withCallingHandlers(
    expr,
    rotostats_warning_missing_stat = function(w) {
      msgs <<- c(msgs, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )
  list(value = value, warnings = msgs)
}

# --- compute_replacement_stat_line() ----------------------------------------

test_that("rates are weighted by the volume of players who have the rate", {
  d <- data.frame(ERA = c(4, 5, NA), IP = c(100, 300, 900))
  out <- compute_replacement_stat_line(d, "ERA", c(ERA = "IP"), "IP")
  expect_equal(out[["ERA"]], (4 * 100 + 5 * 300) / 400)
  expect_equal(out[["IP"]], mean(d$IP))

  # the issue's example
  d <- data.frame(ERA = c(4, 4, NA), IP = 100, K = c(90, 80, NA))
  out <- compute_replacement_stat_line(d, c("ERA", "K"), c(ERA = "IP"), "IP")
  expect_equal(out, c(ERA = 4, K = 85, IP = 100))
})

test_that("a missing volume is skipped too", {
  d <- data.frame(ERA = c(4, 5, 9), IP = c(100, 300, NA))
  out <- compute_replacement_stat_line(d, "ERA", c(ERA = "IP"), "IP")
  expect_equal(out, c(ERA = (4 * 100 + 5 * 300) / 400, IP = 200))
})

test_that("a stat missing for the whole band is NA, not 0 or NaN", {
  d <- data.frame(ERA = NA_real_, WHIP = 1.2, IP = c(50, 60), K = NA_real_)
  out <- compute_replacement_stat_line(
    d, c("ERA", "WHIP", "K"), c(ERA = "IP", WHIP = "IP"), "IP"
  )
  expect_identical(out[["ERA"]], NA_real_)
  expect_identical(out[["K"]], NA_real_)
  expect_equal(out[["WHIP"]], 1.2)

  d$IP <- NA_real_
  out <- compute_replacement_stat_line(d, "WHIP", c(WHIP = "IP"), "IP")
  expect_identical(unname(out), c(NA_real_, NA_real_))
  expect_false(any(is.nan(out)))
})

test_that("compute_replacement_stat_line() gives no warning", {
  # reassign_positions() calls it many times
  d <- data.frame(ERA = c(4, NA), IP = 100, K = c(NA, NA_real_))
  expect_no_condition(
    compute_replacement_stat_line(d, c("ERA", "K"), c(ERA = "IP"), "IP")
  )
})

# --- replacement_level() with missing stats ---------------------------------

test_that("no single missing reliever stat drops or distorts the RP line", {
  p <- projections_57()
  cfg <- config_57()
  full <- line_57(replacement_level(p, cfg), "RP")
  rp_era <- range(p$ERA[p$role %in% "RP"])

  # rows 284, 291, 304 and 318 made the whole line NA when K was missing
  for (i in c(284, 291, 304, 318)) {
    q <- p
    q$K[i] <- NA
    expect_warning(
      r <- replacement_level(q, cfg), class = "rotostats_warning_missing_stat"
    )
    expect_lt(abs(line_57(r, "RP")$K - full$K), 10)
  }

  # row 291's missing ERA moved the line from 4.22 to 3.42
  q <- p
  q$ERA[291] <- NA
  expect_warning(
    r <- replacement_level(q, cfg), class = "rotostats_warning_missing_stat"
  )
  expect_lt(abs(line_57(r, "RP")$ERA - full$ERA), 0.5)
  expect_equal(line_57(r, "RP")$IP, full$IP)
})

test_that("one warning per call covers every position and pass", {
  p <- projections_57()
  p$K[p$role %in% "RP"] <- NA # nobody at RP has it
  p$HR[p$pos_eligibility == "C"][1:10] <- NA
  out <- with_missing_warnings(replacement_level(p, config_57()))
  expect_gt(attr(out$value, "iterations"), 1)
  expect_length(out$warnings, 1L)
  expect_match(out$warnings, "\"K\": 7 of 7 at RP", fixed = TRUE)
  expect_match(out$warnings, "\"HR\": [0-9] of 7 at C")

  expect_identical(line_57(out$value, "RP")$K, NA_real_)
  expect_false(is.na(line_57(out$value, "SP")$K))
  expect_false(is.na(line_57(out$value, "C")$HR))
})

test_that("sort_by = \"sgp\" also warns once", {
  p <- projections_57()
  p$K[291] <- NA
  cfg <- config_57()
  den <- rate_denoms(
    cfg$categories, c(8, 18, 18, 8, .0017, 3, 30, 7, .07, .012)
  )
  hist <- list(team_season = data.frame(
    year = rep(2023:2025, each = 12), team_id = rep(LETTERS[1:12], 3),
    HR = 250, R = 900, RBI = 900, SB = 130, AVG = .255, W = 85, K = 1300,
    SV = 60, ERA = 3.9, WHIP = 1.24, IP = 1350, AB = 6500
  ))
  p$K[p$role %in% "RP"][1:20] <- NA
  out <- with_missing_warnings(replacement_level(
    p, cfg, sort_by = "sgp", sgp_denominators = den, league_history = hist
  ))
  expect_length(out$warnings, 1L)
  expect_false(is.na(line_57(out$value, "RP")$K))
})

test_that("no warning when the band is complete", {
  p <- projections_57()
  expect_no_warning(
    replacement_level(p, config_57()), class = "rotostats_warning_missing_stat"
  )
  # a gap far above replacement level does not touch a line
  best <- which(p$role %in% "SP")[order(-p$K[p$role %in% "SP"])][1L]
  p[best, c("W", "K")] <- list(25, NA)
  p[best, c("ERA", "WHIP")] <- list(2, 0.9)
  expect_no_warning(
    replacement_level(p, config_57()), class = "rotostats_warning_missing_stat"
  )
})

test_that("a rate without playing time is not reported as missing", {
  p <- data.frame(ERA = c(4, NA, NA), IP = c(50, 0, 60))
  args <- list(pitcher = list(
    scored_cats = "ERA", rate_vols = c(ERA = "IP"), aux_cols = "IP"
  ))
  warn <- function(rows) {
    .warn_missing_band_stats(p, list(RP = rows), args, call = NULL)
  }
  expect_no_warning(warn(1:2))
  expect_warning(
    warn(1:3), "\"ERA\": 1 of 3 at RP", class = "rotostats_warning_missing_stat"
  )
})

test_that("NaN and infinite values count as missing", {
  p <- projections_57()
  lines <- lapply(c(NA, NaN, Inf), function(bad) {
    p$K[291] <- bad
    p$ERA[284] <- bad
    out <- with_missing_warnings(replacement_level(p, config_57()))
    expect_length(out$warnings, 1L)
    # the caller's values are passed on as they were
    expect_identical(attr(out$value, "projections")$K[291], as.numeric(bad))
    out$value$replacement_stats
  })
  expect_identical(lines[[2]], lines[[1]])
  expect_identical(lines[[3]], lines[[1]])
})

test_that("zar() scores a category when one band player is missing it", {
  p <- projections_57()
  p$K[291] <- NA
  r <- suppressWarnings(replacement_level(p, config_57()))
  z <- suppressWarnings(zar(r))
  rp <- z$position == "RP"
  expect_identical(which(is.na(z$zar_K[rp])), match(p$player_id[291], z$player_id[rp]))
})

# --- normalize_to_season -----------------------------------------------------

test_that("IP and AB are normalized by the same factor as the stats", {
  p <- projections_57()
  raw <- replacement_level(p, config_57())
  norm <- replacement_level(p, config_57(), normalize_to_season = TRUE)
  expect_identical(attr(norm, "stat_units"), "full_season_normalized")
  expect_identical(norm$params$stat_units, "full_season_normalized")
  expect_identical(attr(raw, "stat_units"), "raw_projected")

  full <- c(SP = 200, RP = 70)
  for (pos in names(full)) {
    a <- line_57(raw, pos)
    b <- line_57(norm, pos)
    expect_equal(b$IP, full[[pos]])
    expect_equal(b$K, a$K * full[[pos]] / a$IP)
    expect_equal(b[c("ERA", "WHIP")], a[c("ERA", "WHIP")])
  }
  for (pos in c("C", "1B", "2B", "3B", "SS", "OF")) {
    a <- line_57(raw, pos)
    b <- line_57(norm, pos)
    expect_equal(b$AB, 550)
    expect_equal(b$HR, a$HR * 550 / a$AB)
    expect_equal(b$AVG, a$AVG)
  }
})

test_that("batters are scaled to 600 PA when PA is available", {
  p <- projections_57()
  p$PA <- p$AB * 1.1
  p$OBP <- p$AVG + .06
  cfg <- config_57(batting = c("HR", "R", "RBI", "SB", "OBP"))
  a <- line_57(replacement_level(p, cfg), "OF")
  b <- line_57(replacement_level(p, cfg, normalize_to_season = TRUE), "OF")
  expect_equal(b$PA, 600)
  expect_equal(b$AB, a$AB * 600 / a$PA)
  expect_equal(b$HR, a$HR * 600 / a$PA)
  expect_equal(b$OBP, a$OBP)
})

test_that("batters are normalized when no rate stat is scored", {
  p <- projections_57()
  cfg <- config_57(batting = c("HR", "SB"))
  hr <- function(...) line_57(replacement_level(p, cfg, ...), "OF")$HR
  expect_gt(hr(normalize_to_season = TRUE), hr() * 1.05) # stayed raw before

  p$AB <- NULL
  expect_error(
    hr(normalize_to_season = TRUE), class = "rotostats_error_missing_column"
  )
  expect_no_error(hr())
})

test_that("a line without playing time is NA, never left in raw units", {
  lines <- data.frame(
    position = c("RP", "SP"), K = c(50, 150), ERA = c(4, 4), IP = c(NA, 100),
    n_band_players = 1L, cliff_detected = FALSE
  )
  out <- .normalize_repl_stats(
    lines, data.frame(IP = c(NA, 100)), list(RP = 1L, SP = 2L), "ERA"
  )
  expect_equal(out$K, c(NA, 300))
  expect_equal(out$IP, c(NA, 200))
  expect_equal(out$ERA, c(4, 4))
  expect_identical(out$n_band_players, lines$n_band_players)
})

test_that("two_way_players compares raw stats with raw lines", {
  # a reliever 5 K above the raw RP line, but below the line scaled to 70 IP
  p <- projections_57()
  rp <- line_57(replacement_level(p, config_57()), "RP")
  bat <- p[which(p$pos_eligibility == "OF")[1L], ]
  bat[c("HR", "R", "RBI", "SB", "AVG")] <- list(40, 110, 110, 30, .310)
  pit <- p[which(p$role %in% "RP")[1L], ]
  pit[c("W", "SV", "ERA", "WHIP", "IP")] <- list(0, rp$SV, rp$ERA - .2, rp$WHIP, 50)
  pit$K <- rp$K + 5
  bat$player_id <- pit$player_id <- "TWP"
  p <- rbind(p, bat, pit)
  two_way <- function(...) replacement_level(p, config_57(), ...)$two_way_players
  expect_identical(two_way(), "TWP")
  expect_identical(two_way(normalize_to_season = TRUE), "TWP")
})

test_that("zar() and pvm() reject normalized lines", {
  r <- replacement_level(projections_57(), config_57(), normalize_to_season = TRUE)
  expect_error(zar(r), class = "rotostats_error_stat_units_mismatch")
  expect_error(pvm(r), class = "rotostats_error_stat_units_mismatch")
})

# --- SP and RP diagnostics ---------------------------------------------------

test_that("SP and RP diagnostics use their own players", {
  p <- projections_57()
  ratio <- replacement_level(p, config_57())$pool_diagnostics$position_sd_ratio
  for (pos in c("SP", "RP")) {
    expect_equal(
      ratio[[pos]][["K"]],
      sd(p$K[p$role %in% pos]) / sd(p$K, na.rm = TRUE)
    )
  }
  expect_false(identical(ratio$SP, ratio$RP))
})

# --- players without a league --------------------------------------------------

test_that("players without a league are dropped with a warning", {
  p <- projections_57()
  none <- c(5, 150, 210)
  for (type in c("mixed", "AL")) {
    cfg <- if (type == "mixed") {
      config_57()
    } else {
      league_config(
        2L, c(C = 1, OF = 1), c(SP = 1, RP = 1), league_type = "AL",
        batting_categories = "HR", pitcher_categories = "K"
      )
    }
    q <- p
    q$league[none] <- c(NA, "", " ")
    expect_warning(
      r <- replacement_level(q, cfg), "Dropped 3 players",
      class = "rotostats_warning_missing_league"
    )
    expect_false(any(p$player_id[none] %in% attr(r, "projections")$PLAYER_ID))
    expect_identical(
      r$replacement_stats, replacement_level(p[-none, ], cfg)$replacement_stats
    )
  }
})

test_that("a projection set without any league gives a clear error", {
  p <- projections_57()
  p$league <- NA
  expect_error(
    replacement_level(p, config_57()), "No player",
    class = "rotostats_error_empty_league_pool"
  )
  p$league <- "KBO" # other values are still rejected
  expect_error(replacement_level(p, config_57()), "LEAGUE")
})
