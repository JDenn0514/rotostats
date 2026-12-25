# Regression tests for issue #56: multi_pos = "highest_par" compares positions
# on a common scale, never strands or starves a position, and reports cycles
# separately from convergence.

slots56 <- c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3)

cfg56 <- function(slots = slots56) {
  league_config(
    12L, slots, c(SP = 6, RP = 3),
    batting_categories = c("HR", "R", "RBI", "SB", "AVG"),
    pitcher_categories = c("W", "K", "SV", "ERA", "WHIP")
  )
}

proj56 <- function(n = 200L, seed = 42L) {
  p <- make_projections_data(n, seed = seed)
  pit <- p$pos_eligibility %in% c("SP", "RP")
  for (v in c("W", "SV")) p[[v]][pit & is.na(p[[v]])] <- 0
  p
}

# Turn `n` more batters into multi-position players
add_multi56 <- function(p, n, seed) {
  withr::with_seed(seed, {
    i <- sample(which(!p$pos_eligibility %in% c("SP", "RP")), n)
    extra <- sample(c("1B", "2B", "3B", "SS", "OF"), n, replace = TRUE)
  })
  p$pos_eligibility[i] <- paste(p$pos_eligibility[i], extra, sep = "|")
  p
}

n_at56 <- function(r) {
  table(factor(attr(r, "position_assignments"), names(slots56)))
}

# A small batters-only problem for reassign_positions(): HR and AVG only
reassign56 <- function(assign, elig, stats, n_rostered, K = 0L) {
  reassign_positions(
    assignments = assign,
    eligible = strsplit(elig, "|", fixed = TRUE),
    projections = stats,
    score = stats$HR,
    n_rostered = n_rostered,
    par_args = list(
      scored_cats = "HR", inverse_cats = character(0),
      rate_vols = character(0), scales = c(HR = 1)
    ),
    K = K, cliff_vals = NULL,
    cliff_args = list(
      cliff_method = "mad", cliff_threshold = 1.5,
      cliff_gap_ratio_threshold = 0.375, cliff_min_n = 4L
    )
  )
}

test_that("positions are compared on a common scale, not raw units", {
  # the issue's example: one run must not outweigh 50 points of average
  p <- data.frame(R = 80, AVG = .300, AB = 500)
  par_at <- function(repl) {
    compute_par_at_pos(
      p, repl, c("R", "AVG"), character(0),
      rate_vols = c(AVG = "AB"), scales = c(R = 20, AVG = 11)
    )
  }
  by_run <- par_at(data.frame(R = 75, AVG = .300))
  by_avg <- par_at(data.frame(R = 76, AVG = .250))
  expect_equal(by_run, 5 / 20)
  expect_equal(by_avg, 4 / 20 + .050 * 500 / 11)
  expect_gt(by_avg, by_run)
})

test_that("rate stats count by volume and inverse categories are flipped", {
  p <- data.frame(ERA = c(3, 3, 5), IP = c(200, 50, 100), K = c(150, NA, 90))
  par <- compute_par_at_pos(
    p, data.frame(ERA = 4, K = 100), c("ERA", "K"), "ERA",
    rate_vols = c(ERA = "IP"), scales = c(ERA = 100, K = 50)
  )
  expect_equal(par, c(200 / 100 + 1, 50 / 100, -100 / 100 - 0.2))
})

test_that("category_scales() is the ranking pool's SD, by contribution for rates", {
  p <- data.frame(HR = c(10, 20, 30, 99), AVG = c(.3, .2, .25, .9),
                  AB = c(500, 400, 300, 1))
  s <- category_scales(p, 2L, c("HR", "AVG"), 1L, "AB", c(AVG = "AB"))
  mean_avg <- (150 + 80 + 75) / 1200
  expect_equal(
    s,
    c(HR = 10, AVG = sd((c(.3, .2, .25) - mean_avg) * c(500, 400, 300)))
  )
  # no spread: the unit is 1, as in compute_pool_zscores()
  p$HR <- 5
  expect_equal(category_scales(p, 2L, "HR", 1L, "AB", character(0)), c(HR = 1))
})

test_that("a player moves to the position with the lower replacement line", {
  # 2B line 20, SS line 10; the 2B|SS player is worth more at SS
  stats <- data.frame(HR = c(30, 20, 20, 15, 10))
  out <- reassign56(
    c("2B", "2B", "2B", "SS", "SS"), c("2B|SS", "2B", "2B", "SS", "SS"),
    stats, c(`2B` = 2, SS = 2)
  )
  expect_equal(out, c("SS", "2B", "2B", "SS", "SS"))
})

test_that("a move that gains nothing once made is not made", {
  # SS looks better (line 18 against 19), but with the player there its line is
  # 25, so simultaneous reassignment would move the player back on the next pass
  stats <- data.frame(HR = c(26, 19, 19, 25, 18))
  start <- c("2B", "2B", "2B", "SS", "SS")
  out <- reassign56(
    start, c("2B|SS", "2B", "2B", "SS", "SS"), stats, c(`2B` = 2, SS = 2)
  )
  expect_equal(out, start)
})

test_that("a position at its roster minimum is not left short", {
  stats <- data.frame(HR = c(30, 20, 15, 10))
  start <- c("2B", "2B", "SS", "SS")
  elig <- c("2B|SS", "2B|SS", "SS", "SS")
  expect_equal(reassign56(start, elig, stats, c(`2B` = 2, SS = 2)), start)
  # with one spare player exactly one of the two may leave
  out <- reassign56(start, elig, stats, c(`2B` = 1, SS = 2))
  expect_equal(sum(out == "2B"), 1)
})

test_that("reassignment never empties a position the start could fill", {
  # On develop these pools abort with rotostats_error_pool_too_small
  for (seed in c(1:6, 42L)) {
    p <- add_multi56(proj56(seed = seed), 60L, seed)
    start <- table(factor(sub("\\|.*", "", p$pos_eligibility), names(slots56)))
    expect_true(all(start >= 12 * slots56))
    r <- suppressWarnings(replacement_level(p, cfg56()))
    expect_true(all(n_at56(r) >= 12 * slots56))
  }
})

test_that("a player with one active position is assigned to it", {
  p <- proj56()
  p$pos_eligibility[p$pos_eligibility == "3B"] <- "3B|1B"
  only_1b <- p$pos_eligibility == "3B|1B"
  cfg <- cfg56(slots56[names(slots56) != "3B"])
  start <- setNames(sub("\\|.*", "", p$pos_eligibility), p$player_id)

  results <- list(
    replacement_level(p, cfg),
    replacement_level(p, cfg, multi_pos = "primary"),
    # also when the caller starts them at the missing position
    replacement_level(p, cfg, position_assignments = start)
  )
  for (r in results) {
    pos <- attr(r, "position_assignments")
    expect_true(all(pos[only_1b] == "1B"))
    expect_true(all(pos[only_1b] %in% r$replacement_stats$position))
  }
  # "custom" keeps the caller's assignments
  r <- replacement_level(
    p, cfg, multi_pos = "custom", position_assignments = start
  )
  expect_equal(attr(r, "position_assignments"), start)
})

test_that("resolve_seed_pos() takes the first position with a slot", {
  seed <- function(elig, slots) resolve_seed_pos(elig, names(slots), slots)
  slots <- c(C = 1L, `1B` = 1L, OF = 3L)
  expect_equal(seed("3B|1B", slots), "1B")
  expect_equal(seed("3B|OF|1B", slots), "OF")
  expect_equal(seed("1B|OF", slots), "1B")
  expect_equal(seed("DH|1B", slots), "1B")
  expect_equal(seed("DH", slots), "OF")
  expect_equal(seed("DH|1B", c(slots, DH = 1L)), "DH")
  expect_equal(seed("SP", slots), "SP")
})

test_that("converged results are fixed points of the reassignment", {
  passes <- list()
  real <- reassign_positions
  local_mocked_bindings(
    reassign_positions = function(assignments, ...) {
      out <- real(assignments, ...)
      passes[[length(passes) + 1L]] <<- list(before = assignments, after = out)
      out
    }
  )
  for (seed in c(1:4, 42L)) {
    passes <- list()
    expect_no_warning(r <- replacement_level(proj56(seed = seed), cfg56()))
    expect_true(attr(r, "converged"))
    expect_false(attr(r, "cycle_detected"))
    expect_equal(attr(r, "delta"), 0)
    # the first reassignment moves players, the last one moves nobody
    expect_false(identical(passes[[1]]$before, passes[[1]]$after))
    last <- passes[[length(passes)]]
    expect_identical(last$after, last$before)
    expect_identical(unname(attr(r, "position_assignments")), last$before)
  }
})

test_that("a cycle is reported as a cycle, not as convergence", {
  p <- proj56()
  i <- which(p$pos_eligibility == "2B")[1]
  p$pos_eligibility[i] <- "2B|SS"
  calls <- 0L
  # one player who never settles
  local_mocked_bindings(
    reassign_positions = function(assignments, ...) {
      calls <<- calls + 1L
      assignments[i] <- if (assignments[i] == "2B") "SS" else "2B"
      assignments
    }
  )
  expect_warning(
    r <- replacement_level(p, cfg56()),
    class = "rotostats_warning_assignment_cycle"
  )
  expect_true(attr(r, "cycle_detected"))
  expect_false(attr(r, "converged"))
  expect_false(r$params$converged)
  # the first repeat only holds the pool means and SDs (#98), the second is a cycle
  expect_equal(calls, 4L)
  # code that handles non-convergence also sees a cycle
  expect_warning(
    replacement_level(p, cfg56()),
    class = "rotostats_warning_convergence_not_reached"
  )
  # max_iter is a different outcome
  w <- expect_warning(r1 <- replacement_level(p, cfg56(), max_iter = 1L))
  expect_false(inherits(w, "rotostats_warning_assignment_cycle"))
  expect_false(attr(r1, "cycle_detected"))
})

test_that("stats, assignments and roster flags come from the same pass", {
  p <- proj56()
  i <- which(p$pos_eligibility == "2B")[1:3]
  local_mocked_bindings(
    reassign_positions = function(assignments, ...) {
      assignments[i] <- if (assignments[i[1]] == "2B") "SS" else "2B"
      assignments
    }
  )
  lines <- list()
  real <- boundary_band
  local_mocked_bindings(
    boundary_band = function(rows, ...) {
      lines[[length(lines) + 1L]] <<- rows
      real(rows, ...)
    }
  )
  for (max_iter in c(2L, 3L, 25L)) { # stopped by max_iter, and by the cycle
    lines <- list()
    r <- suppressWarnings(replacement_level(p, cfg56(), max_iter = max_iter))
    pos <- unname(attr(r, "position_assignments"))
    # the last pass built its lines from exactly the returned assignments
    last <- tail(lines, 8)
    for (k in 1:6) {
      expect_equal(last[[k]], which(pos == names(slots56)[k]))
    }
    expect_equal(
      sum(attr(r, "rostered") & pos == "SS"), 12
    )
  }
})

test_that("both sort methods settle with every spot fillable", {
  p <- proj56()
  den <- rate_denoms(
    cfg56()$categories, c(8, 18, 18, 8, .0017, 3, 30, 7, .07, .012)
  )
  hist <- list(team_season = data.frame(
    year = rep(2023:2025, each = 12), team_id = rep(LETTERS[1:12], 3),
    HR = 250, R = 900, RBI = 900, SB = 130, AVG = .255, W = 85, K = 1300,
    SV = 60, ERA = 3.9, WHIP = 1.24, IP = 1350, AB = 6500
  ))
  r <- suppressMessages(suppressWarnings(replacement_level(
    p, cfg56(), sort_by = "sgp", sgp_denominators = den, league_history = hist
  )))
  expect_true(attr(r, "converged"))
  expect_true(all(n_at56(r) >= 12 * slots56))
})

test_that("two-way players are judged on the common scale", {
  # Two runs above replacement but .050 below it in average over 500 AB: the raw
  # sum is positive, the player is clearly below replacement
  p <- data.frame(
    PLAYER_ID = "x", POS_ELIGIBILITY = "1B|SP", R = 72, AVG = .220, AB = 500,
    K = 200
  )
  repl <- data.frame(position = c("1B", "SP"), R = 70, AVG = .270, K = 150)
  two_way <- function(...) {
    .compute_two_way_players(
      p, repl, "SP", c("R", "AVG"), "K", "SP", character(0), ...
    )
  }
  expect_equal(two_way(), "x") # raw units
  expect_equal(
    two_way(
      rate_vols = list(batter = c(AVG = "AB"), pitcher = character(0)),
      scales = list(batter = c(R = 20, AVG = 11), pitcher = c(K = 30))
    ),
    character(0)
  )

  # replacement_level() passes the scales on
  seen <- NULL
  real <- .compute_two_way_players
  local_mocked_bindings(
    .compute_two_way_players = function(...) {
      seen <<- list(...)
      real(...)
    }
  )
  replacement_level(proj56(), cfg56())
  expect_equal(seen$rate_vols$batter, c(AVG = "AB"))
  expect_equal(names(seen$scales$pitcher), c("W", "K", "SV", "ERA", "WHIP"))
  expect_true(all(unlist(seen$scales) > 0))
})
