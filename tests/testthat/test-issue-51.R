# Issue #51: partial `baseline` vectors, the stat-units check, replacement lines
# scored against the players' own pools, the band check, and raw SGP of two-way
# players in par().

cats_51 <- list(
  bat = c("HR", "R", "RBI", "SB", "AVG"),
  pit = c("W", "K", "SV", "ERA", "WHIP")
)

proj_51 <- function() {
  proj <- make_projections_data(200)
  pit <- proj$pos_eligibility %in% c("SP", "RP")
  for (v in c("W", "SV")) proj[[v]][pit & is.na(proj[[v]])] <- 0
  proj$player_type <- ifelse(pit, "pitcher", "batter")
  proj
}

config_51 <- function(pitcher_slots = c(SP = 6L, RP = 3L)) {
  league_config(
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3), pitcher_slots,
    batting_categories = cats_51$bat, pitcher_categories = cats_51$pit
  )
}

denoms_51 <- rate_denoms(
  unlist(cats_51, use.names = FALSE),
  c(8, 18, 18, 8, .0017, 3, 30, 7, .07, .012)
)

history_51 <- list(team_season = data.frame(
  year = rep(2023:2025, each = 12), team_id = rep(LETTERS[1:12], 3),
  HR = 250, R = 900, RBI = 900, SB = 130, AVG = .255, W = 85, K = 1300,
  SV = 60, ERA = 3.9, WHIP = 1.24, IP = 1350, AB = 6500
))

par_51 <- function(repl, ...) {
  suppressMessages(par(repl, denoms_51, league_history = history_51, ...))
}

# ---- baseline ---------------------------------------------------------------

test_that("partial baselines work as vectors and as lists", {
  repl <- replacement_level(proj_51(), config_51())
  expected <- par_51(repl)
  for (baseline in list(
    c(era = 4.1), list(era = 4.1), c(whip = 1.2, avg = .26),
    list(avg = .26), c(era = 4.1, whip = 1.2, avg = .26)
  )) {
    # blended_pool does not use the baselines
    expect_equal(par_51(repl, baseline = baseline), expected)
  }
})

test_that("each baseline entry reaches the matching sgp() argument", {
  repl <- replacement_level(proj_51(), config_51())
  seen <- NULL
  local_mocked_bindings(convert_rate_stats = function(...) {
    seen <<- list(...)[c("baseline_era", "baseline_whip", "baseline_avg")]
    stop("stub")
  })
  for (baseline in list(c(whip = 1.2, era = 4.1), list(whip = 1.2, era = 4.1))) {
    expect_error(
      par_51(repl, rate_conversion = "fixed_baseline", baseline = baseline),
      "stub"
    )
    expect_equal(
      seen,
      list(baseline_era = 4.1, baseline_whip = 1.2, baseline_avg = NULL)
    )
  }
})

# ---- stat units -------------------------------------------------------------

test_that("season-normalized replacement objects abort", {
  repl <- replacement_level(proj_51(), config_51(), normalize_to_season = TRUE)
  expect_error(par_51(repl), class = "rotostats_error_stat_units_mismatch")
})

# ---- pool constants ---------------------------------------------------------

# Give one player at each position the replacement line, then return their PAR.
par_at_replacement <- function(repl) {
  lines <- repl$replacement_stats
  positions <- attr(repl, "position_assignments")
  shared <- intersect(names(lines), names(attr(repl, "projections")))
  rows <- match(lines$position, positions)
  attr(repl, "projections")[rows, shared] <- lines[shared]
  out <- suppressWarnings(par_51(repl))
  out[rows, c("position", grep("^par_", names(out), value = TRUE))]
}

expect_zero_par <- function(repl) {
  out <- par_at_replacement(repl)
  is_pitcher <- out$position %in% c("SP", "RP")
  bat <- as.matrix(out[!is_pitcher, paste0("par_", cats_51$bat)])
  pit <- as.matrix(out[is_pitcher, paste0("par_", cats_51$pit)])
  expect_equal(dim(bat), c(6L, 5L))
  expect_equal(dim(pit), c(2L, 5L))
  expect_equal(max(abs(bat)), 0, tolerance = 1e-10)
  expect_equal(max(abs(pit)), 0, tolerance = 1e-10)
}

test_that("a player with the replacement line has a PAR of 0 in every category", {
  expect_zero_par(replacement_level(proj_51(), config_51()))
})

test_that("that holds when the players' sides are not recorded", {
  repl <- replacement_level(proj_51(), config_51())
  drop <- function(repl, cols) {
    proj <- attr(repl, "projections")
    attr(repl, "projections") <- proj[setdiff(names(proj), cols)]
    repl
  }
  expect_zero_par(drop(repl, "PLAYER_TYPE"))
  expect_zero_par(drop(repl, c("PLAYER_TYPE", "POS_ELIGIBILITY")))
})

test_that("par() is sgp() of the projections minus the replacement line", {
  repl <- replacement_level(proj_51(), config_51())
  proj <- attr(repl, "projections")
  for (cols in list(character(0), c("PLAYER_TYPE", "POS_ELIGIBILITY"))) {
    attr(repl, "projections") <- proj[setdiff(names(proj), cols)]
    raw <- suppressMessages(suppressWarnings(sgp(
      attr(repl, "projections"), denoms_51, history_51,
      league_config = config_51()
    )))
    out <- suppressWarnings(par_51(repl))
    line <- attr(out, "replacement_sgp")
    for (cat in unlist(cats_51)) {
      base <- vapply(out$position, function(p) line[[p]][[cat]], numeric(1L))
      own <- out$player_type == if (cat %in% cats_51$bat) "batter" else "pitcher"
      expect_equal(
        (out[[paste0("par_", cat)]] + base)[own],
        raw[[paste0("sgp_", cat)]][own], ignore_attr = TRUE, info = cat
      )
    }
  }
})

test_that("replacement lines are not reported as players without playing time", {
  expect_no_warning(
    par_51(replacement_level(proj_51(), config_51())),
    class = "rotostats_warning_zero_playing_time"
  )
})

# ---- band check -------------------------------------------------------------

band_warnings <- function(repl) {
  found <- character(0)
  withCallingHandlers(
    par_51(repl),
    rotostats_warning_band_check = function(w) {
      found <<- c(found, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )
  found
}

test_that("the band check covers pitchers and names the side", {
  for (slots in list(c(SP = 6L, RP = 3L), 5L)) {
    repl <- replacement_level(proj_51(), config_51(slots))
    expect_length(band_warnings(repl), 0L)

    pitchers <- repl$replacement_stats$position %in% c("SP", "RP")
    low <- repl
    low$replacement_stats$K[pitchers] <- 0.3 * low$replacement_stats$K[pitchers]
    found <- band_warnings(low)
    expect_length(found, 1L)
    expect_match(found, "failed for pitchers")

    # opposite errors on the two sides do not cancel out
    low$replacement_stats$HR[!pitchers] <- 3 * low$replacement_stats$HR[!pitchers]
    found <- band_warnings(low)
    expect_length(found, 2L)
    expect_match(found[1], "failed for batters")
    expect_match(found[2], "failed for pitchers")
  }
})

test_that("the band check skips positions too short to reach the boundary", {
  repl <- replacement_level(proj_51(), config_51())
  repl$params$roster_slots <- c(C = 1L)
  catchers <- which(attr(repl, "position_assignments") == "C")
  attr(repl, "position_assignments")[catchers[-(1:5)]] <- NA
  # even the worst of the five is far above this line
  line <- repl$replacement_stats$position == "C"
  repl$replacement_stats$HR[line] <- -100
  expect_length(band_warnings(repl), 0L)
})

# ---- raw SGP of two-way players ---------------------------------------------

raw_bat <- paste0("sgp_", cats_51$bat)
raw_pit <- paste0("sgp_", cats_51$pit)

expect_raw_matches_par <- function(out) {
  raw <- as.matrix(out[c(raw_bat, raw_pit)])
  value <- as.matrix(out[paste0("par_", unlist(cats_51))])
  expect_equal(is.na(raw), is.na(value), ignore_attr = TRUE)
  expect_equal(out$total_sgp, unname(rowSums(raw, na.rm = TRUE)))
}

test_that("raw SGP of a single two-way row covers the side it is valued on", {
  proj <- proj_51()
  i <- which(proj$pos_eligibility == "SP")[1]
  proj$pos_eligibility[i] <- "OF|SP"
  proj$player_type[i] <- "two_way"
  proj[i, c("HR", "R", "RBI", "SB", "AVG", "AB")] <- list(30, 80, 90, 10, .28, 500)
  repl <- replacement_level(proj, config_51())
  out <- par_51(repl, include_raw = TRUE)
  row <- out[i, ]

  expect_equal(row$player_type, "pitcher")
  expect_true(all(is.na(row[raw_bat])))
  expect_true(all(is.finite(unlist(row[raw_pit]))))
  expect_raw_matches_par(out)

  # sgp() itself still scores the row on both sides
  both <- suppressMessages(sgp(
    proj, denoms_51, history_51, league_config = config_51()
  ))[i, ]
  expect_equal(both$sgp_HR, 30 / 8, ignore_attr = TRUE)
  expect_equal(row[raw_pit], both[raw_pit], ignore_attr = TRUE)
  expect_equal(
    both$total_sgp - row$total_sgp, sum(unlist(both[raw_bat]))
  )
})

test_that("raw SGP of a two-way player with a row per side covers each side", {
  proj <- proj_51()
  bat <- which(proj$player_type == "batter")[1]
  pit <- which(proj$player_type == "pitcher")[1]
  proj$player_id[pit] <- proj$player_id[bat]
  out <- par_51(replacement_level(proj, config_51()), include_raw = TRUE)
  rows <- out[out$player_id == proj$player_id[bat], ]

  expect_equal(rows$player_type, c("batter", "pitcher"))
  expect_true(all(is.na(rows[1, raw_pit])) && all(is.na(rows[2, raw_bat])))
  expect_true(all(is.finite(unlist(rows[1, raw_bat]))))
  expect_true(all(is.finite(unlist(rows[2, raw_pit]))))
  expect_raw_matches_par(out)
})
