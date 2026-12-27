# Regression tests for issue #104: pvm() when a stat has no replacement level at
# any position of its side.

batting_104 <- c("HR", "AVG")
pitching_104 <- c("K", "ERA", "L")

# A replacement_level() result whose line lacks `missing` at every position
repl_104 <- function(missing = character(0)) {
  p <- make_projections_data(200, 110, 80)
  p$PA <- round(p$AB * 1.1)
  p$L <- ifelse(is.na(p$IP), NA, 4 + seq_len(nrow(p)) %% 9)
  cfg <- suppressWarnings(league_config(
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3), c(SP = 6, RP = 3),
    batting_categories = batting_104, pitcher_categories = pitching_104,
    inverse_categories = c("ERA", "L")
  ))
  r <- replacement_level(p, cfg)
  r$replacement_stats[missing] <- NA_real_
  r
}

pvm_104 <- function(missing, ...) {
  suppressWarnings(
    pvm(repl_104(missing), ...),
    classes = "rotostats_warning_pvm_concentration"
  )
}

no_level <- "rotostats_error_no_replacement_stat"

test_that("by default a stat without a replacement level stops, naming it", {
  for (cat in c(batting_104, pitching_104)) {
    for (pool in c("ip_weighted", "pool_average")) {
      err <- expect_error(pvm_104(cat, rate_pool = pool), class = no_level)
      expect_match(conditionMessage(err), paste0("\"", cat, "\""), fixed = TRUE)
      expect_match(conditionMessage(err), "missing_replacement", fixed = TRUE)
    }
  }
  err <- expect_error(pvm_104(c("HR", "K")), class = no_level)
  expect_match(conditionMessage(err), "\"HR\" and \"K\"", fixed = TRUE)
  expect_error(pvm_104("HR", missing_replacement = "error"), class = no_level)
})

test_that("projections that lack the stat near replacement level reach the error", {
  p <- make_projections_data(200, 110, 80)
  # only five pitchers are projected for strikeouts
  p$K[rank(-p$K, na.last = TRUE) > 5] <- NA
  cfg <- suppressWarnings(league_config(
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3), c(SP = 6, RP = 3),
    batting_categories = "HR", pitcher_categories = c("K", "ERA")
  ))
  r <- suppressWarnings(
    replacement_level(p, cfg), classes = "rotostats_warning_missing_stat"
  )
  expect_true(all(is.na(r$replacement_stats$K)))
  expect_error(pvm(r), class = no_level)
})

test_that("\"zero\" measures a counting stat from 0", {
  v <- pvm_104("K", missing_replacement = "zero", include_raw = TRUE)
  proj <- attr(repl_104(), "projections")
  k <- proj$K[match(v$player_id, proj$PLAYER_ID)]
  pitcher <- v$player_type == "pitcher"
  expect_equal(v$contrib_K[pitcher], k[pitcher])
  expect_equal(v$pvm_K[pitcher], k[pitcher] / sum(k[pitcher & v$rostered]))
  # the others are untouched
  full <- pvm_104(character(0))
  expect_equal(v$pvm_ERA, full$pvm_ERA)
  expect_equal(v$pvm_HR, full$pvm_HR)
})

test_that("\"zero\" still stops for rates and for lower-is-better stats", {
  for (cat in c("AVG", "ERA", "L")) {
    err <- expect_error(
      pvm_104(c("K", cat), missing_replacement = "zero"), class = no_level
    )
    expect_match(conditionMessage(err), paste0("\"", cat, "\""), fixed = TRUE)
    expect_no_match(conditionMessage(err), "\"K\"", fixed = TRUE)
  }
})

test_that("\"omit\" leaves the stat out of every column and the total", {
  full <- pvm_104(character(0))
  for (cat in c(batting_104, pitching_104)) {
    for (pool in c("ip_weighted", "pool_average")) {
      for (sub in c("clip", "negative")) {
        run <- function(missing, ...) {
          pvm_104(
            missing, rate_pool = pool, sub_replacement = sub, include_raw = TRUE, ...
          )
        }
        v <- run(cat, missing_replacement = "omit")
        ref <- run(character(0))
        own <- paste0(c("contrib_", "pvm_"), cat)
        expect_true(all(is.na(v[own])), info = paste(cat, pool, sub))
        expect_false(any(is.nan(as.matrix(v[own]))))
        kept <- setdiff(names(v), c(own, "total_pvm"))
        expect_equal(v[kept], ref[kept], ignore_attr = TRUE)
        share <- ref[[paste0("pvm_", cat)]]
        share[is.na(share)] <- 0
        weight <- attr(ref, "cat_pct")[[cat]]
        expect_equal(v$total_pvm, ref$total_pvm - weight * share)
        expect_identical(attr(v, "cat_pct"), attr(ref, "cat_pct"))
      }
    }
  }
})

test_that("dollar_values() still spends each side's budget after \"omit\"", {
  cfg <- attr(repl_104(), "config")
  spent <- function(v) {
    d <- dollar_values(v, cfg)
    price <- grep("dollar", names(d), value = TRUE)[1]
    tapply(d[[price]][d$rostered], d$player_type[d$rostered], sum)
  }
  expect_equal(
    spent(pvm_104("K", missing_replacement = "omit")), spent(pvm_104(character(0)))
  )
})

test_that("a fixed baseline stands in for a rate stat's replacement level", {
  base <- c(AVG = 0.250, ERA = 4.2)
  run <- function(missing) {
    pvm_104(missing, rate_pool = "fixed_baseline", baseline = base, include_raw = TRUE)
  }
  v <- run("ERA")
  ref <- run(character(0))
  expect_equal(v$pvm_ERA, ref$pvm_ERA)
  expect_equal(v$total_pvm, ref$total_pvm)
  expect_true(all(is.na(v$contrib_ERA)))
  expect_error(run("K"), class = no_level)
})

test_that("the choice has no effect when every stat has a replacement level", {
  default <- pvm_104(character(0))
  expect_identical(pvm_104(character(0), missing_replacement = "zero"), default)
  expect_identical(pvm_104(character(0), missing_replacement = "omit"), default)
})

test_that("an invalid missing_replacement errors", {
  for (bad in list("skip", NA_character_, 0, NULL, c("zero", "omit"))) {
    expect_error(
      pvm(repl_104(), missing_replacement = bad),
      class = "rotostats_error_invalid_parameter"
    )
  }
})
