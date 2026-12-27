# Issue #103: cliff_method = "fisher_jenks" found cliffs in smooth pools.

# The band around rank `rank` of a pool: `width` players and the boundary player
# above, `width` players below.
detect_103 <- function(values, rank, width, ratio = 0.375,
                       method = "fisher_jenks") {
  v <- sort(values, decreasing = TRUE)
  upper <- v[(rank - width):rank]
  lower <- v[rank + seq_len(width)]
  detect_cliff(lower, c(upper, lower), method, 1.5, ratio, 4L)
}

test_that("fisher_jenks finds no cliff in evenly declining pools", {
  for (width in 4:8) {
    # equal steps, and the quantiles of a normal distribution
    expect_false(detect_103(1:60, 24L, width)$cliff_detected)
    expect_false(detect_103(qnorm(ppoints(60)), 24L, width)$cliff_detected)
  }
})

test_that("fisher_jenks rarely finds a cliff in random smooth pools", {
  withr::local_seed(103)
  found <- replicate(
    200, detect_103(rnorm(60), 24L, 6L)$cliff_detected
  )
  expect_lt(mean(found), 0.1)
})

test_that("fisher_jenks still finds a clear cliff in random pools", {
  withr::local_seed(103)
  # everyone from three places below the boundary on is 3 SD worse
  r <- replicate(200, simplify = FALSE, {
    v <- sort(rnorm(60), decreasing = TRUE)
    v[27:60] <- v[27:60] - 3
    detect_103(v, 24L, 6L)
  })
  expect_true(all(vapply(r, `[[`, logical(1), "cliff_detected")))
  expect_true(all(vapply(r, `[[`, integer(1), "cliff_location") == 3L))
})

test_that("fisher_jenks needs a drop of the given share of the band's range", {
  # the largest drop is 4 of a range of 10
  values <- c(20, 19, 18, 17, 16, 15, 11, 10.5, 10)
  detected <- function(ratio) detect_103(values, 5L, 4L, ratio)$cliff_detected
  expect_true(detected(0.375))
  expect_true(detected(0.4)) # a drop of exactly the threshold counts
  expect_false(detected(0.41))
  # also when the whole lower half would be dropped
  values <- c(20, 19, 18, 17, 16, 12, 11.5, 11, 10)
  expect_identical(detect_103(values, 5L, 4L, 0.4)$cliff_location, 1L)
  expect_false(detect_103(values, 5L, 4L, 0.41)$cliff_detected)
})

test_that("replacement_level() applies the threshold to fisher_jenks", {
  # 20 one-slot teams, so ranks 16 to 24 are the band
  run <- function(hr, ...) {
    n <- length(hr)
    p <- data.frame(
      player_id = paste0("P", seq_len(3 * n)),
      player_name = paste0("Player_", seq_len(3 * n)),
      pos_eligibility = rep(c("SS", "SP", "RP"), each = n),
      team = "BOS", league = "AL",
      HR = c(hr, rep(NA, 2 * n)),
      AB = c(rep(500, n), rep(NA, 2 * n)),
      ERA = c(rep(NA, n), rep(2 + seq_len(n) / 10, 2)),
      IP = c(rep(NA, n), rep(180, n), rep(60, n))
    )
    cfg <- league_config(
      20L, c(SS = 1L), c(SP = 1L, RP = 1L),
      batting_categories = "HR", pitcher_categories = "ERA",
      league_type = "AL"
    )
    suppressWarnings(
      replacement_level(
        p, cfg, band_width = 4L, cliff_method = "fisher_jenks", ...
      ),
      classes = "rotostats_warning_missing_stat"
    )
  }

  smooth <- run(60 - seq_len(30))
  expect_false(any(smooth$cliff_metric$cliff_detected))
  expect_equal(smooth$replacement_stats$HR[
    smooth$replacement_stats$position == "SS"
  ], mean(44:36))

  # 40 for rank 21, then a drop of 6 in a range of 13
  hr <- c(60:41, 40, 34, 33, 32, 31:26)
  found <- function(...) {
    m <- run(hr, ...)$cliff_metric
    m$cliff_detected[m$position == "SS"]
  }
  expect_true(found())
  expect_false(found(cliff_gap_ratio_threshold = 0.5))
  expect_error(run(hr, cliff_gap_ratio_threshold = 2), "cliff_gap_ratio_threshold")
})
