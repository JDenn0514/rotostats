# tests/testthat/test-issue-60.R
#
# replacement_level() options and replacement_params entries either change the
# result or abort; none is accepted and ignored.

# 200 players with every scored stat
proj_60 <- function() {
  p <- make_projections_data(200)
  pit <- p$pos_eligibility %in% c("SP", "RP")
  for (v in c("W", "SV")) p[[v]][pit & is.na(p[[v]])] <- 0
  p
}

cfg_60 <- function(n_teams = 12L, pitcher_slots = c(SP = 6, RP = 3)) {
  league_config(
    n_teams, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3),
    pitcher_slots,
    batting_categories = c("HR", "R", "RBI", "SB", "AVG"),
    pitcher_categories = c("W", "K", "SV", "ERA", "WHIP")
  )
}

level_60 <- function(..., p = proj_60(), cfg = cfg_60()) {
  replacement_level(p, cfg, ...)
}

# Result without the caller's projections, to compare two calls
result_60 <- function(...) {
  r <- level_60(...)
  attr(r, "projections") <- NULL
  r
}

history_60 <- function() {
  p <- proj_60()
  list(
    team_season = data.frame(
      year = rep(2023:2025, each = 12), team_id = rep(LETTERS[1:12], 3),
      IP = sum(p$IP, na.rm = TRUE) / 12 * 1.5,
      AB = sum(p$AB, na.rm = TRUE) / 12
    ),
    prices = data.frame(year = 2024L, player_name = p$player_name[1:40], price = 1)
  )
}

not_implemented <- "rotostats_error_not_implemented"

test_that("options that are not built abort", {
  options <- list(
    list(boundary_method = "playing_time"),
    list(seed_method = "historical_priors"),
    list(boundary_rate_method = "sgp_pool"),
    list(multi_pos = "all"),
    list(catcher_adjustment_method = "partial_offset"),
    list(trim_method = "iqr"),
    list(trim_method = "mad"),
    list(trim_method = "kde"),
    list(replacement_params = list(calibration_min_n = 20L))
  )
  for (opt in options) {
    err <- expect_error(do.call(level_60, opt), class = not_implemented)
    name <- sub("replacement_params.", "", names(unlist(opt)), fixed = TRUE)
    expect_match(conditionMessage(err), name, fixed = TRUE)
  }
})

test_that("the not-implemented error comes before errors about their inputs", {
  bad <- proj_60()
  bad$player_id <- NULL
  fixed <- structure(c(ERA = 0.5), rate_conversion = "fixed_baseline")
  expect_error(
    level_60(seed_method = "historical_priors", p = bad), class = not_implemented
  )
  expect_error(
    level_60(boundary_rate_method = "sgp_pool", sgp_denominators = fixed, p = bad),
    class = not_implemented
  )
  expect_error(
    level_60(boundary_rate_method = "sgp_pool", sort_by = "sgp"),
    class = not_implemented
  )
})

test_that("several options that are not built are named in one error", {
  err <- expect_error(
    level_60(multi_pos = "all", boundary_method = "playing_time"),
    class = not_implemented
  )
  expect_match(conditionMessage(err), "multi_pos")
  expect_match(conditionMessage(err), "playing_time")
})

test_that("the defaults of those options can be given, and other values abort", {
  expect_identical(
    result_60(
      boundary_method = "head_count", seed_method = "hierarchy",
      boundary_rate_method = "raw_ip", multi_pos = "highest_par"
    ),
    result_60()
  )
  for (arg in c("boundary_method", "seed_method", "boundary_rate_method",
                "multi_pos", "catcher_adjustment_method")) {
    expect_error(do.call(level_60, stats::setNames(list("best"), arg)), arg)
  }
})

test_that("params records multi_pos and downstream values do not depend on it", {
  p <- proj_60()
  cfg <- cfg_60()
  start <- attr(level_60(multi_pos = "primary"), "position_assignments")
  den <- rate_denoms(
    cfg$categories, c(8, 18, 18, 8, .0017, 3, 30, 7, .07, .012)
  )
  hist <- list(team_season = data.frame(
    year = rep(2023:2025, each = 12), team_id = rep(LETTERS[1:12], 3),
    HR = 250, R = 900, RBI = 900, SB = 130, AVG = .255, W = 85, K = 1300,
    SV = 60, ERA = 3.9, WHIP = 1.24, IP = 1350, AB = 6500
  ))
  for (m in c("highest_par", "primary", "custom")) {
    r <- level_60(multi_pos = m, position_assignments = if (m == "custom") start)
    expect_identical(r$params$multi_pos, m)

    before <- r
    before$params$multi_pos <- NULL
    values <- function(r) {
      suppressMessages(
        list(zar(r), pvm(r), par(r, den, league_history = hist))
      )
    }
    drop_attrs <- function(x) lapply(x, function(v) as.data.frame(as.list(v)))
    expect_identical(drop_attrs(values(r)), drop_attrs(values(before)))
  }
})

test_that("each replacement_params entry with its own argument does the same", {
  p <- proj_60()
  p$role <- NULL # so that bare "P" pitchers are classified by IP
  p$pos_eligibility[p$pos_eligibility %in% c("SP", "RP")] <- "P"

  # entry, argument, a value that changes the result, and other settings needed
  cases <- list(
    list("band_width_K", "band_width", 1L),
    list("cliff_threshold", "cliff_threshold", 0.1, list(cliff_min_n = 2L)),
    list("sp_ip_threshold", "sp_ip_threshold", 150),
    list("convergence_max_iter", "max_iter", 1L),
    list("convergence_eps", "tol", 1e9)
  )
  expect_setequal(vapply(cases, `[[`, "", 1L), names(REPLACEMENT_PARAM_ARGS))
  run <- function(params, args = list()) {
    suppressWarnings(
      do.call(result_60, c(list(replacement_params = params, p = p), args)),
      classes = "rotostats_warning_convergence_not_reached"
    )
  }
  for (case in cases) {
    entry <- case[[1L]]
    others <- if (length(case) > 3L) case[[4L]] else list()
    as_entry <- c(others, stats::setNames(case[3L], entry))
    as_arg <- stats::setNames(case[3L], case[[2L]])
    default <- stats::setNames(default_replacement_params[entry], case[[2L]])

    by_entry <- run(as_entry)
    expect_false(identical(by_entry, run(others)), label = entry)
    expect_identical(by_entry, run(others, as_arg), label = entry)
    # A given argument wins, also when it is given its default value
    expect_identical(run(as_entry, default), run(others), label = entry)
  }
})

test_that("params reports the cliff_threshold in use", {
  r <- level_60(replacement_params = list(cliff_threshold = 9))
  expect_identical(r$params$cliff_threshold, 9)
  r <- level_60(
    cliff_threshold = 1.5, replacement_params = list(cliff_threshold = 9)
  )
  expect_identical(r$params$cliff_threshold, 1.5)
})

test_that("the other replacement_params entries have an effect", {
  expect_false(identical(
    result_60(replacement_params = list(cliff_min_n = 2L)), result_60()
  ))

  small <- cfg_60(8L, 9L) # 9 slots: 5 SP and 4 RP, or 6 and 3
  split <- list(sp_rp_split_default = c(SP = 0.7, RP = 0.3))
  expect_false(identical(
    result_60(cfg = small, replacement_params = split), result_60(cfg = small)
  ))

  divergence <- "rotostats_warning_team_total_divergence"
  expect_warning(
    level_60(league_history = history_60(), verbose = TRUE), class = divergence
  )
  expect_no_warning(
    level_60(
      league_history = history_60(), verbose = TRUE,
      replacement_params = list(ip_ab_divergence_tol = 1)
    ),
    class = divergence
  )
})

test_that("cycle_history_window sets the longest cycle that is recognised", {
  # Every pass moves one player on through three positions: a cycle of 3 passes
  local_mocked_bindings(
    reassign_positions = function(assignments, eligible, ...) {
      i <- which(lengths(eligible) == 3L)
      e <- eligible[[i]]
      assignments[i] <- e[match(assignments[i], e) %% 3L + 1L]
      assignments
    }
  )
  p <- proj_60()
  p$pos_eligibility[1L] <- "1B|OF|3B"
  run <- function(window) {
    suppressWarnings(level_60(
      p = p, max_iter = 12L,
      replacement_params = list(cycle_history_window = window)
    ))
  }
  expect_true(attr(run(3L), "cycle_detected"))
  expect_false(attr(run(2L), "cycle_detected"))
})

test_that("replacement_params with unknown, unnamed or repeated entries abort", {
  bad <- list(
    list(clif_threshold = 9),
    list(9),
    list(band_width_K = 2L, 9),
    list(cliff_min_n = 3L, cliff_min_n = 4L)
  )
  for (params in bad) {
    expect_error(
      level_60(replacement_params = params),
      class = "rotostats_error_invalid_parameter"
    )
  }
  expect_error(level_60(replacement_params = list(clif = 9)), "clif")
})

test_that("invalid replacement_params values abort and name the entry", {
  bad <- list(
    band_width_K = 0L, cliff_threshold = -1, cliff_min_n = 0L,
    sp_ip_threshold = "x", ip_ab_divergence_tol = NA_real_,
    convergence_eps = -1, convergence_max_iter = 0L, cycle_history_window = 1L,
    sp_rp_split_default = c(SP = 0.6, RP = 1.2)
  )
  expect_setequal(names(bad), names(default_replacement_params))
  for (entry in names(bad)) {
    expect_error(level_60(replacement_params = bad[entry]), entry)
    expect_error(
      level_60(replacement_params = stats::setNames(list(NULL), entry)), entry
    )
  }
  expect_error(level_60(max_iter = 0L), "max_iter")
  # The RP share used to be ignored
  expect_error(
    level_60(
      replacement_params = list(sp_rp_split_default = c(SP = 0.6, RP = 0.3))
    ),
    class = "rotostats_error_invalid_parameter"
  )
})

test_that("default_replacement_params can be passed whole", {
  expect_identical(
    result_60(replacement_params = default_replacement_params), result_60()
  )
})
