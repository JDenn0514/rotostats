# Regression tests for issue #98: multi-position assignments settle instead of
# moving players back and forth.

cats98 <- c("HR", "AVG")

cfg98 <- function(pos) {
  league_config(
    4L, stats::setNames(rep(1L, length(pos)), pos), c(SP = 1L, RP = 1L),
    batting_categories = cats98, pitcher_categories = "K"
  )
}

# Batters P1, P2, ... plus enough pitchers for cfg98()
proj98 <- function(elig, AB, HR, AVG) {
  n <- length(elig)
  data.frame(
    player_id = c(paste0("b", seq_len(n)), paste0("p", 1:12)),
    player_name = c(paste0("P", seq_len(n)), paste0("Pitcher", 1:12)),
    pos_eligibility = c(elig, rep(c("SP", "RP"), 6)),
    league = "AL",
    AB = c(rep_len(AB, n), rep(NA, 12)), HR = c(HR, rep(NA, 12)), AVG = c(AVG, rep(NA, 12)),
    IP = c(rep(NA, n), 101:112), K = c(rep(NA, n), 101:112)
  )
}

# replacement_level() with the arguments and result of every reassignment
run98 <- function(p, cfg, ...) {
  passes <- list()
  real <- reassign_positions
  local_mocked_bindings(
    reassign_positions = function(...) {
      out <- real(...)
      passes[[length(passes) + 1L]] <<- c(list(...), list(after = out))
      out
    }
  )
  r <- replacement_level(p, cfg, ...)
  list(r = r, passes = passes)
}

# Every single move the rule allows, with what the player gains by it. Written
# out separately from reassign_positions().
open_gains98 <- function(pass) {
  a <- pass$after
  pos <- names(pass$n_rostered)
  own <- pass$score_at[cbind(seq_along(a), match(a, pos))]
  par_at <- function(i, p, a, score) {
    band <- boundary_band(
      which(a %in% p), score, pass$n_rostered[[p]], pass$K, pass$cliff_vals,
      pass$cliff_args
    )$rows
    line <- compute_replacement_stat_line(
      pass$projections[band, ], pass$par_args$scored_cats,
      pass$par_args$rate_vols, character(0L)
    )
    do.call(compute_par_at_pos, c(
      list(pass$projections[i, ], as.list(line)), pass$par_args
    ))
  }
  gains <- numeric(0L)
  for (i in which(lengths(pass$eligible) > 1L)) {
    if (sum(a %in% a[i]) <= pass$n_rostered[[a[i]]]) next
    for (p in setdiff(pass$eligible[[i]], a[i])) {
      gains <- c(gains, par_at(i, p, replace(a, i, p), replace(
        own, i, pass$score_at[i, match(p, pos)]
      )) - par_at(i, a[i], a, own))
    }
  }
  gains
}

expect_settled98 <- function(x, n_batters, max_gain = 1e-8) {
  expect_true(attr(x$r, "converged"))
  expect_false(attr(x$r, "cycle_detected"))
  last <- x$passes[[length(x$passes)]]
  pos <- unname(attr(x$r, "position_assignments"))
  expect_identical(last$after, pos)
  expect_true(all(open_gains98(last) <= max_gain))
  counts <- table(factor(pos, names(last$n_rostered)))
  expect_true(all(counts >= last$n_rostered))
}

# One multi-position player: P9 looked better at 3B with the score he had in the
# outfield, and better in the outfield with the one he had at 3B.
one_mover98 <- function() {
  proj98(
    c(rep("3B", 4), rep("OF", 4), "OF|3B"), 500,
    c(24, 17, 12, 28, 30, 8, 30, 14, 23),
    c(.250, .255, .260, .249, .248, .248, .246, .275, .279)
  )
}

test_that("one multi-position player settles", {
  expect_no_warning(x <- run98(one_mover98(), cfg98(c("3B", "OF"))))
  expect_settled98(x)
})

test_that("a moved player is ranked with the score at the new position", {
  x <- run98(one_mover98(), cfg98(c("3B", "OF")))
  first <- x$passes[[1L]]
  # the score depends on the position, through its replacement AVG
  expect_gt(abs(diff(first$score_at[9, ])), 0.01)
  # and the score a player is ranked with is the one at their own position
  for (pass in x$passes) {
    at <- match(pass$assignments, names(pass$n_rostered))
    batter <- !is.na(at)
    expect_equal(
      pass$score_at[cbind(which(batter), at[batter])], pass$score[batter]
    )
  }
})

test_that("a loop inside one pass is not reported as convergence", {
  # P13 and P14 went from SS to 3B and back, and the pass ended where it began
  p <- proj98(
    c(rep(c("2B", "SS", "3B"), each = 4), "SS|3B", "SS|3B"),
    c(550, 450, 450, 450, 500, 450, 350, 350, 600, 250, 250, 550, 350, 550),
    c(29, 9, 13, 10, 19, 18, 27, 23, 30, 12, 12, 18, 15, 22),
    c(.280, .266, .256, .259, .260, .261, .271, .266, .253, .284, .277, .281,
      .253, .289)
  )
  expect_no_warning(x <- run98(p, cfg98(c("2B", "3B", "SS"))))
  expect_settled98(x)
})

test_that("players who displace each other in a loop come to rest", {
  p <- proj98(
    c(rep(c("2B", "SS", "3B"), each = 5), "SS|3B", rep("3B|2B", 3), "SS|3B"),
    c(350, 400, 250, 350, 550, 450, 500, 200, 200, 500, 400, 600, 500, 450, 550,
      550, 500, 400, 400, 300),
    c(22, 29, 15, 31, 10, 31, 15, 29, 22, 15, 19, 26, 27, 15, 25, 22, 13, 23,
      29, 28),
    c(.263, .280, .261, .247, .284, .286, .280, .270, .273, .271, .251, .260,
      .247, .263, .249, .285, .279, .287, .289, .262)
  )
  expect_no_warning(x <- run98(p, cfg98(c("2B", "3B", "SS"))))
  # somebody could still gain, but no more than the smallest gain in the loop
  expect_settled98(x, max_gain = 0.081)
  expect_gt(max(open_gains98(x$passes[[length(x$passes)]])), 1e-6)
})

test_that("pool means and SDs are held once assignments repeat", {
  p <- proj98(
    c(rep(c("2B", "SS", "3B"), each = 5), rep("SS|3B", 3), "3B|2B", "3B|2B",
      "2B|SS", "3B|2B"),
    c(550, 600, 200, 250, 400, 450, 550, 150, 150, 400, 150, 550, 550, 450, 150,
      550, 400, 300, 250, 150, 450, 150),
    c(19, 25, 32, 27, 27, 25, 31, 18, 15, 16, 27, 31, 21, 30, 10, 32, 12, 13,
      25, 25, 16, 20),
    c(.271, .284, .248, .275, .252, .281, .266, .278, .265, .255, .267, .246,
      .289, .250, .287, .283, .273, .273, .267, .279, .254, .285)
  )
  expect_no_warning(x <- run98(p, cfg98(c("2B", "3B", "SS"))))
  expect_settled98(x)
  before <- lapply(x$passes, `[[`, "assignments")
  after <- lapply(x$passes, `[[`, "after")
  scores <- lapply(x$passes, `[[`, "score_at")
  n <- length(x$passes)
  # the case it is for: a pass went back to the assignments of an earlier one
  went_back <- vapply(seq_len(n), function(k) {
    !identical(after[[k]], before[[k]]) && after[k] %in% before[seq_len(k)]
  }, logical(1L))
  expect_true(any(went_back))
  k <- which(went_back)[1L]
  expect_false(identical(scores[[1L]], scores[[k]]))
  for (later in seq(k + 1L, n)) expect_identical(scores[[later]], scores[[k]])
})

test_that("pools with many multi-position players settle", {
  cfg <- league_config(
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3),
    c(SP = 6, RP = 3),
    batting_categories = c("HR", "R", "RBI", "SB", "AVG"),
    pitcher_categories = c("W", "K", "SV", "ERA", "WHIP")
  )
  for (seed in 1:12) {
    p <- make_projections_data(200, seed = seed)
    pit <- p$pos_eligibility %in% c("SP", "RP")
    for (v in c("W", "SV")) p[[v]][pit & is.na(p[[v]])] <- 0
    withr::with_seed(seed, {
      i <- sample(which(!pit), 60)
      extra <- sample(c("1B", "2B", "3B", "SS", "OF"), 60, replace = TRUE)
    })
    add <- !mapply(grepl, extra, p$pos_eligibility[i], fixed = TRUE)
    p$pos_eligibility[i[add]] <- paste(
      p$pos_eligibility[i[add]], extra[add], sep = "|"
    )
    expect_no_warning(r <- replacement_level(p, cfg))
    expect_true(attr(r, "converged"))
  }
})
