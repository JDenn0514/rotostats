# Issue #53: category_weight and weight_method were ignored by zar(), ignored
# for SP / RP under combined pools in zaa(), and counted the other side's
# categories.

config_53 <- function(pitching = c("W", "K", "SV", "ERA")) {
  league_config(
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3),
    c(SP = 6, RP = 3),
    batting_categories = c("HR", "R", "RBI", "SB", "AVG"),
    pitcher_categories = pitching
  )
}

projections_53 <- function() {
  p <- make_projections_data(200)
  pit <- p$pos_eligibility %in% c("SP", "RP")
  for (v in c("W", "SV")) p[[v]][pit & is.na(p[[v]])] <- 0
  p
}

quiet_53 <- function(x) suppressWarnings(suppressMessages(x))

repl_53 <- function(p = projections_53(), cfg = config_53()) {
  quiet_53(replacement_level(p, cfg))
}

# The total as the documented multiplier times the sum of the category columns
expect_multiplier <- function(result, prefix, multiplier) {
  cats <- as.matrix(result[startsWith(names(result), paste0(prefix, "_"))])
  expect_equal(
    result[[paste0("total_", prefix)]],
    unname(rowSums(cats, na.rm = TRUE) * multiplier)
  )
}

pools_53 <- expand.grid(
  pitcher = c("combined", "split", "none"),
  batter = c("positional", "combined"),
  stringsAsFactors = FALSE
)

test_that("category_weight scales totals by position under every pool", {
  r <- repl_53()
  w <- c(SP = 0.5, RP = 0.7, C = 1.2, OF = 0.9)
  for (k in seq_len(nrow(pools_53))) {
    call <- function(...) {
      zar(r, include_raw = TRUE, pitcher_pool = pools_53$pitcher[k],
          batter_pool = pools_53$batter[k], ...)
    }
    plain <- quiet_53(call())
    out <- quiet_53(call(category_weight = w))
    m <- ifelse(out$position %in% names(w), w[out$position], 1)
    expect_setequal(m, c(w, 1))
    expect_multiplier(out, "zar", m)
    expect_multiplier(out, "zaa", m)
    expect_equal(out$total_zar, plain$total_zar * m)

    # only the totals are scaled
    totals <- c("total_zaa", "total_zar")
    expect_identical(
      out[setdiff(names(out), totals)], plain[setdiff(names(plain), totals)]
    )

    raw <- quiet_53(zaa(
      replacement = r, pitcher_pool = pools_53$pitcher[k],
      batter_pool = pools_53$batter[k], category_weight = w
    ))
    expect_identical(raw$total_zaa, out$total_zaa)
    expect_equal(attr(raw, "multiplier"), unname(m))
  }
})

test_that("weight_method scales total_zar by 4 pitching over 5 batting categories", {
  r <- repl_53()
  for (method in c("linear", "sqrt")) {
    m <- c(linear = 4 / 5, sqrt = sqrt(4 / 5))[[method]]
    out <- quiet_53(zar(r, include_raw = TRUE, weight_method = method))
    m <- ifelse(out$player_type == "pitcher", m, 1)
    expect_multiplier(out, "zar", m)
    expect_multiplier(out, "zaa", m)
  }
})

test_that("the replacement line is scaled like the player", {
  # The baseline subtracted from every SP is halved along with their own total
  r <- repl_53()
  out <- quiet_53(zar(r, include_raw = TRUE, category_weight = c(SP = 0.5)))
  plain <- quiet_53(zar(r, include_raw = TRUE))
  sp <- out$position == "SP"
  baseline <- (plain$total_zaa - plain$total_zar)[sp]
  expect_equal(diff(range(baseline)), 0)
  expect_gt(abs(baseline[1]), 0.1)
  expect_equal((out$total_zaa - out$total_zar)[sp], 0.5 * baseline)
  expect_equal(out$total_zar[!sp], plain$total_zar[!sp])
})

test_that("category counts ignore the other side's columns", {
  p <- projections_53()
  pit <- p$pos_eligibility %in% c("SP", "RP")
  with_other <- p
  with_other$K[!pit] <- 100
  with_other$W[!pit] <- 1
  with_other$HR[pit] <- 3
  for (method in c("linear", "sqrt")) {
    for (pool in c("combined", "split")) {
      totals <- function(p) {
        r <- repl_53(p)
        list(
          quiet_53(zaa(replacement = r, weight_method = method,
                       pitcher_pool = pool))$total_zaa,
          quiet_53(zar(r, weight_method = method,
                       pitcher_pool = pool))$total_zar
        )
      }
      expect_equal(totals(with_other), totals(p))
    }
  }

  # The combined-pool warning reports the same count
  expect_warning(
    zaa(replacement = repl_53(with_other), weight_method = "linear"),
    "having 4 non-zero categories",
    class = "rotostats_warning_auto_weight_combined_pool"
  )
})

test_that("without batters, pitchers are compared with the batting categories", {
  p <- projections_53()
  p <- p[p$pos_eligibility == "SP", ]
  p$SV <- 1
  out <- quiet_53(zaa(p, config_53(), weight_method = "linear",
                      pitcher_pool = "split"))
  expect_equal(attr(out, "multiplier"), rep(4 / 5, nrow(p)))
})

test_that("unmatched category_weight names warn", {
  r <- repl_53()
  expect_warning(
    out <- zar(r, category_weight = c(sp = 0.5, UTIL = 2, RP = 0.5)),
    '"sp" and "UTIL"',
    class = "rotostats_warning_unmatched_category_weight"
  )
  m <- ifelse(out$position == "RP", 0.5, 1)
  expect_multiplier(out, "zar", m)
  expect_warning(
    zaa(replacement = r, category_weight = c(XX = 1)),
    class = "rotostats_warning_unmatched_category_weight"
  )
  expect_no_warning(
    zar(r, category_weight = c(SP = 0.5, RP = 0.5, C = 1.2)),
    class = "rotostats_warning_unmatched_category_weight"
  )
})

test_that("a pool label covers the players whose position is not named", {
  out <- quiet_53(zaa(
    replacement = repl_53(), category_weight = c(ALL_PITCHERS = 0.5, SP = 0.8)
  ))
  m <- ifelse(
    out$position == "SP", 0.8, ifelse(out$position == "RP", 0.5, 1)
  )
  expect_multiplier(out, "zaa", m)
})

test_that("category_weight replaces weight_method for every player", {
  r <- repl_53()
  only <- quiet_53(zar(r, category_weight = c(SP = 0.5)))
  both <- quiet_53(
    zar(r, category_weight = c(SP = 0.5), weight_method = "linear")
  )
  expect_identical(both, only)
})

test_that("default output is unchanged", {
  r <- repl_53(cfg = config_53(c("W", "K", "SV", "ERA", "WHIP")))
  z <- quiet_53(zar(r, include_raw = TRUE))
  a <- quiet_53(zaa(replacement = r))
  expect_multiplier(z, "zar", 1)
  expect_multiplier(a, "zaa", 1)
  expect_null(attr(a, "multiplier"))
  expect_identical(z, quiet_53(
    zar(r, include_raw = TRUE, category_weight = NULL, weight_method = "none")
  ))

  # Values from before the fix
  i <- match(c("P1", "P76", "P201", "P281"), z$player_id)
  expect_identical(z$position[i], c("C", "OF", "SP", "RP"))
  expect_equal(
    z$total_zaa[i], c(0.4806580025, 0.6642326649, 3.063409798, 0.4789985402),
    tolerance = 1e-8
  )
  expect_equal(
    z$total_zar[i], c(1.979303021, -0.3365647912, 4.475194537, 4.159904966),
    tolerance = 1e-8
  )
})
