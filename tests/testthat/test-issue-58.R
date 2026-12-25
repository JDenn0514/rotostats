# Issue #58: cliff detection in replacement_level().

detect_58 <- function(lower, upper = c(36, 35.5, 35), method = "mad",
                      threshold = 1.5, ratio = 0.375, min_n = 4L) {
  detect_cliff(lower, c(upper, lower), method, threshold, ratio, min_n)
}
methods_58 <- c("mad", "fisher_jenks", "gap_ratio")

# 20 one-slot teams, so K = 4 puts ranks 16 to 20 above the boundary and ranks
# 21 to 24 below it. Playing time is constant: with one category per side,
# players rank by that stat. `hr` and `era` are listed best to worst.
league_58 <- function(hr = 60 - seq_len(30), era = 2 + seq_len(30) / 10,
                      ...) {
  n <- 30L
  p <- data.frame(
    player_id = paste0("P", seq_len(3 * n)),
    player_name = paste0("Player_", seq_len(3 * n)),
    pos_eligibility = rep(c("SS", "SP", "RP"), each = n),
    team = "BOS", league = "AL",
    HR = c(hr, rep(NA, 2 * n)),
    AB = c(rep(500, n), rep(NA, 2 * n)),
    ERA = c(rep(NA, n), era, era),
    IP = c(rep(NA, n), rep(180, n), rep(60, n))
  )
  cfg <- league_config(
    20L, c(SS = 1L), c(SP = 1L, RP = 1L),
    batting_categories = "HR",
    pitcher_categories = "ERA", league_type = "AL"
  )
  suppressWarnings(
    replacement_level(p, cfg, ...),
    classes = "rotostats_warning_missing_stat"
  )
}
cliff_58 <- function(r, pos) {
  as.list(r$cliff_metric[r$cliff_metric$position == pos, ])
}
stat_58 <- function(r, pos, stat) {
  r$replacement_stats[[stat]][r$replacement_stats$position == pos]
}

# --- Truncation --------------------------------------------------------------

test_that("the players above the gap are kept (issue example)", {
  lower <- c(34, 20, 19.8, 19.6, 19.4, 19.2)
  for (m in methods_58) {
    r <- detect_58(lower, method = m)
    expect_true(r$cliff_detected)
    expect_identical(r$cliff_location, 2L)
    expect_equal(lower[seq_len(r$cliff_location - 1)], 34)
  }
})

test_that("replacement_level() keeps the better players, higher is better", {
  # below the boundary: 40, then a gap of 30
  hr <- c(60:41, 40, 10, 9, 8, 7:2)
  for (m in methods_58) {
    r <- league_58(hr = hr, band_width = 4L, cliff_method = m)
    cl <- cliff_58(r, "SS")
    expect_true(cl$cliff_detected)
    expect_identical(cl$cliff_location, 2L)
    expect_equal(cl$cliff_magnitude, 30)
    expect_identical(cl$n_band_players, 6L)
    expect_equal(stat_58(r, "SS", "HR"), mean(45:40))
  }
})

test_that("replacement_level() keeps the better players, lower is better", {
  # below the boundary: 4.1 and 4.2, then a gap of 3
  era <- c(seq(2.1, 4, by = 0.1), 4.1, 4.2, 7.2, 7.3, seq(7.4, 7.9, by = 0.1))
  for (m in methods_58) {
    r <- league_58(era = era, band_width = 4L, cliff_method = m)
    for (pos in c("SP", "RP")) {
      cl <- cliff_58(r, pos)
      expect_true(cl$cliff_detected)
      expect_identical(cl$cliff_location, 3L)
      expect_equal(cl$cliff_magnitude, 3)
      expect_identical(cl$n_band_players, 7L)
      expect_equal(stat_58(r, pos, "ERA"), mean(era[16:22]))
    }
  }
})

test_that("players are dropped by their value when ranked on other stats", {
  # rank 21 has little power, but ranks ahead of the other three
  hr <- c(60:41, 10, 40, 39, 38, 7:2)
  rows <- 1:30
  band <- boundary_band(
    rows, score = -rows, n_rostered = 20L, K = 4L, cliff_vals = hr,
    cliff_args = list(
      cliff_method = "mad", cliff_threshold = 1.5,
      cliff_gap_ratio_threshold = 0.375, cliff_min_n = 4L
    )
  )
  expect_identical(band$rows, c(16:20, 22:24))
  expect_identical(band$cliff$cliff_location, 4L)
})

# --- Values that do not vary -------------------------------------------------

test_that("no cliff is reported when values do not vary", {
  for (m in methods_58) {
    expect_no_warning(r <- detect_58(rep(5, 4), rep(5, 5), method = m))
    expect_false(r$cliff_detected)
    expect_identical(r$cliff_magnitude, NA_real_)
    # also when every gap would be large enough
    r <- detect_58(rep(5, 4), 9:5, method = m, threshold = 0, ratio = 0)
    expect_false(r$cliff_detected)
  }
  r <- league_58(hr = rep(20, 30), band_width = 4L)
  expect_false(cliff_58(r, "SS")$cliff_detected)
  expect_identical(cliff_58(r, "SS")$n_band_players, 9L)
})

test_that("a MAD of 0 is no scale to judge a gap by", {
  expect_equal(mad(c(rep(5, 8), 4)), 0)
  expect_false(detect_58(c(5, 5, 5, 4), rep(5, 5))$cliff_detected)
})

# --- Magnitude ---------------------------------------------------------------

test_that("all methods report the gap as the magnitude", {
  for (m in methods_58) {
    expect_equal(
      detect_58(c(34, 20, 19.8, 19.6, 19.4, 19.2), method = m)$cliff_magnitude,
      14
    )
  }
  # fisher_jenks can drop the whole lower half: gap from the boundary player
  r <- detect_58(c(12, 11, 10, 9), method = "fisher_jenks")
  expect_identical(r$cliff_location, 1L)
  expect_equal(r$cliff_magnitude, 35 - 12)
})

test_that("fisher_jenks needs players below the boundary on the worse side", {
  # the split is within the upper half
  expect_false(
    detect_58(c(12, 11, 10, 9), c(40, 39, 13), "fisher_jenks")$cliff_detected
  )
  # the only player on the worse side is above the boundary
  expect_false(
    detect_58(c(34, 33, 32, 31), c(36, 5, 35), "fisher_jenks")$cliff_detected
  )
})

# --- Scale and when detection runs -------------------------------------------

test_that("the 1.4826 factor is applied once", {
  # the MAD stays the same whatever the last value is
  upper <- c(20, 19, 18, 17, 16)
  below <- function(gap) c(15, 14, 13, 13 - gap)
  scale <- mad(c(upper, below(6)))
  expect_equal(scale, 2 * 1.4826)
  r <- detect_58(below(1.51 * scale), upper)
  expect_identical(r$cliff_location, 4L)
  expect_false(detect_58(below(1.49 * scale), upper)$cliff_detected)
})

test_that("gap_ratio compares gaps with the range of the whole band", {
  lower <- c(10, 8, 7, 6) # largest gap: 1/2 of the lower half, 1/7 of the band
  expect_false(detect_58(lower, c(20, 15, 11), "gap_ratio")$cliff_detected)
  expect_true(
    detect_58(lower, c(20, 15, 11), "gap_ratio", ratio = 0.14)$cliff_detected
  )
})

test_that("detection runs only with enough players below the boundary", {
  hr <- c(60:41, 40, 10, 9, 8, 7:2)
  detected <- function(...) cliff_58(league_58(hr = hr, ...), "SS")$cliff_detected
  for (m in methods_58) {
    expect_false(detected(cliff_method = m)) # default K = 3
    expect_true(detected(
      cliff_method = m, replacement_params = list(cliff_min_n = 3L)
    ))
    expect_true(detected(cliff_method = m, band_width = 4L))
    expect_false(detected(
      cliff_method = m, band_width = 4L,
      replacement_params = list(cliff_min_n = 5L)
    ))
  }
  # one slot, 12 teams: capped at 3 below the boundary whatever `band_width` is
  expect_length(compute_band_indices(12L, 100L, 10L)$band_lower, 3L)
  expect_length(compute_band_indices(16L, 100L, 10L)$band_lower, 4L)
})

# --- Missing values ----------------------------------------------------------

test_that("a missing value does not decide whether a cliff is found", {
  lower <- c(34, 33.8, 33.6, 20, 19.8, 19.6)
  upper <- c(36, 35.5, 35, 34.8, 34.6)
  for (m in methods_58) {
    for (i in seq_along(upper)) {
      expect_no_warning(
        r <- detect_58(lower, replace(upper, i, NA), method = m)
      )
      expect_identical(r, detect_58(lower, upper[-i], method = m))
      expect_identical(r$cliff_location, 4L)
    }
    for (i in seq_along(lower)) {
      expect_no_warning(
        r <- detect_58(replace(lower, i, NA), upper, method = m)
      )
      expect_identical(r, detect_58(lower[-i], upper, method = m))
      expect_true(r$cliff_detected)
    }
    expect_true(detect_58(lower, rep(NA_real_, 5), "gap_ratio")$cliff_detected)
  }
})

test_that("too few values after leaving out missing ones: no detection", {
  for (m in methods_58) {
    expect_no_warning(r <- detect_58(c(34, 20, NA, 19.6), method = m))
    expect_false(r$cliff_detected)
    expect_false(detect_58(rep(NA_real_, 4), method = m)$cliff_detected)
  }
})

test_that("a player missing the stat stays in the band", {
  hr <- c(60:41, 40, NA, 10, 9, 8, 7)
  for (m in methods_58) {
    band <- boundary_band(
      1:26, score = -(1:26), n_rostered = 20L, K = 5L, cliff_vals = hr,
      cliff_args = list(
        cliff_method = m, cliff_threshold = 1.5,
        cliff_gap_ratio_threshold = 0.375, cliff_min_n = 4L
      )
    )
    expect_identical(band$rows, 15:22)
    expect_identical(band$cliff$cliff_location, 2L)
  }
})

test_that("replacement_level() finds the cliff with a missing ERA in the band", {
  era <- c(seq(2.1, 4, by = 0.1), 4.1, 4.2, 7.2, 7.3, seq(7.4, 7.9, by = 0.1))
  era[18] <- NA
  for (m in methods_58) {
    r <- league_58(era = era, band_width = 5L, cliff_method = m)
    expect_true(cliff_58(r, "SP")$cliff_detected)
    expect_equal(cliff_58(r, "SP")$cliff_magnitude, 3)
    expect_lt(stat_58(r, "SP", "ERA"), 4.21)
  }
})
