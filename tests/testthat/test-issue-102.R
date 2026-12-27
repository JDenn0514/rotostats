# Regression tests for issue #102: multi_pos = "highest_par" moves eligible
# players to fill a position that too few players start at.

cfg102 <- function(slots = c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3)) {
  league_config(
    12L, slots, c(SP = 6, RP = 3),
    batting_categories = c("HR", "R", "RBI", "SB", "AVG"),
    pitcher_categories = c("W", "K", "SV", "ERA", "WHIP")
  )
}

# The issue's example: all but `keep` shortstops are listed as "1B|SS"
proj102 <- function(keep = 3L, listed = "1B|SS", seed = 42L) {
  p <- make_projections_data(200L, seed = seed)
  pit <- p$pos_eligibility %in% c("SP", "RP")
  for (v in c("W", "SV")) p[[v]][pit & is.na(p[[v]])] <- 0
  ss <- which(p$pos_eligibility == "SS")
  p$pos_eligibility[ss[seq_along(ss) > keep]] <- listed
  p
}

n_at102 <- function(r) {
  slots <- attr(r, "config")$roster_slots
  table(factor(attr(r, "position_assignments"), names(slots)))
}

test_that("a position that too few players start at is filled", {
  p <- proj102()
  expect_message(r <- replacement_level(p, cfg102()), "Moved 6 players")
  expect_true(attr(r, "converged"))
  expect_true(all(n_at102(r) >= 12 * cfg102()$roster_slots))
  expect_false(anyNA(r$replacement_stats$HR[r$replacement_stats$position == "SS"]))
  # nobody plays where they are not eligible
  pos <- attr(r, "position_assignments")
  bat <- !p$pos_eligibility %in% c("SP", "RP", "DH")
  expect_true(all(mapply(
    function(at, elig) at %in% strsplit(elig, "|", fixed = TRUE)[[1]],
    pos[bat], p$pos_eligibility[bat]
  )))
})

fill102 <- function(start, elig, score, n_rostered) {
  fill_short_positions(
    start, strsplit(elig, "|", fixed = TRUE), score, n_rostered
  )
}

test_that("only as many players move as the position needs", {
  out <- fill102(
    c("1B", "1B", "1B", "1B", "SS"), c(rep("1B|SS", 4), "SS"),
    c(5, 4, 3, 2, 1), c(`1B` = 2, SS = 2)
  )
  # the best player 1B has no roster spot for
  expect_equal(out$moved, 3L)
  expect_equal(out$assignments, c("1B", "1B", "SS", "1B", "SS"))
  expect_length(out$short, 0)
})

test_that("nobody moves when every position can be filled from the start", {
  start <- c("1B", "1B", "SS")
  out <- fill102(start, c("1B|SS", "1B", "SS"), 3:1, c(`1B` = 1, SS = 1))
  expect_equal(out$assignments, start)
  expect_length(out$moved, 0)
  expect_no_message(replacement_level(proj102(keep = 200L), cfg102()))
})

test_that("a chain of moves fills a position without leaving another short", {
  # 1B can spare nobody, but a 2B can take the place of the one who goes to SS
  out <- fill102(
    c("1B", "2B", "2B", "SS"), c("1B|SS", "2B|1B", "2B", "SS"),
    4:1, c(`1B` = 1, `2B` = 1, SS = 2)
  )
  expect_equal(out$assignments, c("SS", "1B", "2B", "SS"))
  # a direct move is preferred, although the player is needed less elsewhere
  out <- fill102(
    c("1B", "2B", "2B", "SS", "OF"), c("1B|SS", "2B|1B", "2B", "SS", "OF|SS"),
    5:1, c(`1B` = 1, `2B` = 1, SS = 2, OF = 0)
  )
  expect_equal(out$moved, 5L)
})

test_that("the fewest players move, and a position is short only if it must be", {
  slots <- c(A = 2, B = 2, C = 1)
  sets <- list("A", "B", "C", c("A", "B"), c("B", "C"), c("A", "C"), names(slots))
  n_filled <- 0L
  for (seed in 1:150) {
    withr::with_seed(seed, {
      elig <- sample(sets, 7L, replace = TRUE)
      start <- vapply(elig, function(e) e[sample.int(length(e), 1L)], "")
      score <- stats::rnorm(7L)
    })
    out <- fill_short_positions(start, elig, score, slots)
    expect_true(all(mapply(`%in%`, out$assignments, elig)))
    expect_equal(out$moved, which(out$assignments != start))

    # every possible assignment
    all_ways <- as.matrix(expand.grid(elig, stringsAsFactors = FALSE))
    ok <- rowSums(all_ways == "A") >= 2 & rowSums(all_ways == "B") >= 2 &
      rowSums(all_ways == "C") >= 1
    expect_equal(length(out$short) == 0L, any(ok))
    if (any(ok)) {
      n_filled <- n_filled + 1L
      n_at <- table(factor(out$assignments, names(slots)))
      expect_true(all(n_at >= slots))
      n_moves <- rowSums(all_ways != rep(start, each = nrow(all_ways)))
      expect_equal(length(out$moved), min(n_moves[ok]))
    }
  }
  expect_gt(n_filled, 30L)
  expect_lt(n_filled, 150L)
})

test_that("the message names every player who moved, and where", {
  p <- proj102(keep = 0L)
  p$player_name <- paste0("{Name} ", seq_len(nrow(p)))
  msg <- NULL
  withCallingHandlers(
    replacement_level(p, cfg102()),
    message = function(m) {
      msg <<- conditionMessage(m)
      invokeRestart("muffleMessage")
    }
  )
  n <- as.integer(sub(".*Moved (\\d+) players.*", "\\1", gsub("\n", " ", msg)))
  expect_gt(n, 5L)
  expect_match(msg, "SS: {Name}", fixed = TRUE)
  expect_equal(lengths(regmatches(msg, gregexpr("(from ", msg, fixed = TRUE))), n)
})

test_that("a position nobody starts at is filled too", {
  p <- proj102(keep = 0L)
  p$pos_eligibility[startsWith(p$pos_eligibility, "SS")] <- "1B|SS"
  expect_message(r <- replacement_level(p, cfg102()), "Moved 12 players")
  expect_gte(n_at102(r)[["SS"]], 12)
  expect_false(anyNA(r$replacement_stats$HR[r$replacement_stats$position == "SS"]))
})

test_that("starting positions given by the caller are filled as well", {
  p <- proj102(keep = 200L)
  start <- setNames(sub("\\|.*", "", p$pos_eligibility), p$player_id)
  p$pos_eligibility[p$pos_eligibility == "SS"] <- "SS|2B"
  start[start == "SS"] <- "2B"
  expect_message(
    r <- replacement_level(p, cfg102(), position_assignments = start), "Moved"
  )
  expect_true(all(n_at102(r) >= 12 * cfg102()$roster_slots))
})

test_that("an unfillable position stops with the positions to add players at", {
  # 22 players for 24 spots at 1B and SS, each position with enough eligible
  p <- proj102(keep = 200L)
  p$pos_eligibility <- gsub("\\|(1B|SS)", "", p$pos_eligibility)
  either <- which(p$pos_eligibility %in% c("1B", "SS") |
    grepl("^(1B|SS)\\|", p$pos_eligibility))
  p$pos_eligibility[either] <- "1B|SS"
  p <- p[-either[-(1:22)], ]
  err <- expect_error(
    replacement_level(p, cfg102()), class = "rotostats_error_pool_too_small"
  )
  msg <- gsub("\\s+", " ", conditionMessage(err))
  expect_match(msg, "2 short")
  expect_match(msg, "Add 2 more players eligible at 1B or SS")
})

test_that("\"primary\" and \"custom\" still stop, and say what to do", {
  for (mp in c("primary", "custom")) {
    err <- expect_error(
      replacement_level(proj102(), cfg102(), multi_pos = mp),
      class = "rotostats_error_pool_too_small"
    )
    expect_match(conditionMessage(err), "highest_par")
  }
})
