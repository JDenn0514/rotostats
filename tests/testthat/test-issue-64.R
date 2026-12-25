# Regression tests for issue #64: league_config() validation, and pricing
# leagues that score categories on one side only.

cfg64 <- function(...) {
  args <- list(
    roster_slots = c(OF = 1), pitcher_slots = c(SP = 1),
    batting_categories = "HR", pitcher_categories = "K"
  )
  new <- list(...)
  args[names(new)] <- new
  do.call(league_config, args)
}

test_that("near-whole numbers are rounded, not truncated", {
  expect_identical(cfg64(n_teams = 11.99999999)$n_teams, 12L)
  expect_identical(cfg64(budget = 0.57 * 100)$budget, 57L)
  expect_identical(
    cfg64(roster_slots = c(C = 0.99999999, OF = 3.00000001))$roster_slots,
    c(C = 1L, OF = 3L)
  )
  expect_identical(cfg64(pitcher_slots = 8.99999999)$pitcher_slots, 9L)
  expect_identical(
    cfg64(pitcher_slots = c(SP = 5.99999999, RP = 3))$pitcher_slots,
    c(SP = 6L, RP = 3L)
  )
})

test_that("values that are not whole, finite, positive integers abort", {
  # 1e-9 rounds to 0; 1e10 does not fit in an integer
  for (bad in list(Inf, -Inf, NaN, NA_real_, 11.9, 1e-9, 1e10, c(1, 2))) {
    expect_error(cfg64(n_teams = bad), class = "rotostats_error_invalid_n_teams")
    expect_error(cfg64(budget = bad), class = "rotostats_error_invalid_budget")
  }
  for (bad in c(Inf, NaN, NA_real_, 1.5, 1e10, -1)) {
    expect_error(
      cfg64(roster_slots = c(C = 1, OF = bad)),
      class = "rotostats_error_invalid_roster_slots"
    )
    expect_error(
      cfg64(pitcher_slots = c(SP = 1, RP = bad)),
      class = "rotostats_error_invalid_pitcher_slots"
    )
  }
  for (bad in c(Inf, NaN, NA_real_)) {
    expect_error(
      cfg64(budget_split = bad),
      class = "rotostats_error_invalid_budget_split"
    )
  }
})

test_that("duplicate categories abort", {
  class <- "rotostats_error_invalid_categories"
  expect_error(cfg64(batting_categories = c("HR", "HR")), "HR", class = class)
  # compared after uppercasing
  expect_error(cfg64(pitcher_categories = c("K", "W", "k")), "K", class = class)
  # one name on both sides would give two columns the same name
  expect_error(
    suppressWarnings(cfg64(batting_categories = c("HR", "K"))),
    "batting_categories",
    class = class
  )
})

test_that("duplicate and unknown slots abort", {
  bat <- "rotostats_error_invalid_roster_slots"
  pit <- "rotostats_error_invalid_pitcher_slots"
  expect_error(cfg64(roster_slots = c(OF = 1, C = 1, OF = 2)), "OF", class = bat)
  expect_error(cfg64(roster_slots = c(OF = 1, LF = 1)), "LF", class = bat)
  expect_error(cfg64(pitcher_slots = c(SP = 1, SP = 2)), "SP", class = pit)
  # every documented slot is accepted
  all_slots <- c(
    C = 1L, `1B` = 1L, `2B` = 1L, `3B` = 1L, SS = 1L, OF = 1L, DH = 1L,
    UTIL = 1L, MI = 1L, CI = 1L
  )
  expect_identical(cfg64(roster_slots = all_slots)$roster_slots, all_slots)
})

test_that("a side that scores categories needs slots", {
  # combo slots do not count toward pool sizes
  for (slots in list(c(OF = 0), c(OF = 0, UTIL = 2), c(MI = 1, CI = 1))) {
    expect_error(
      cfg64(roster_slots = slots),
      class = "rotostats_error_invalid_roster_slots"
    )
  }
  for (slots in list(0, c(SP = 0, RP = 0))) {
    expect_error(
      cfg64(pitcher_slots = slots),
      class = "rotostats_error_invalid_pitcher_slots"
    )
  }
  expect_identical(
    cfg64(pitcher_slots = 0, pitcher_categories = character(0))$pitcher_slots,
    0L
  )
  expect_identical(
    cfg64(roster_slots = c(OF = 0), batting_categories = character(0))$roster_slots,
    c(OF = 0L)
  )
})

test_that("a league with no slots at all aborts, whichever side it scores", {
  none <- character(0)
  zero <- list(roster_slots = c(OF = 0), pitcher_slots = 0)
  for (cats in list(
    list(), list(pitcher_categories = none), list(batting_categories = none)
  )) {
    expect_error(
      do.call(cfg64, c(zero, cats)),
      regexp = "at least"
    )
  }
})

test_that("is_keeper = FALSE means no keepers", {
  for (keeper in list(
    list(is_keeper = FALSE, method = "salary_adjust"),
    list(is_keeper = FALSE)
  )) {
    cfg <- cfg64(keeper = keeper)
    expect_false(cfg$keeper)
    expect_output(print(cfg), "Keeper: +no")
  }
  for (bad in list(NA, "yes", 1, c(TRUE, TRUE))) {
    expect_error(
      cfg64(keeper = list(is_keeper = bad, method = "none")),
      class = "rotostats_error_invalid_keeper_config"
    )
  }
})

test_that("dollar_values() refuses keepers when is_keeper = FALSE", {
  cfg <- hand_config(keeper = list(is_keeper = FALSE, method = "salary_adjust"))
  expect_error(
    dollar_values(
      hand_example(cfg), cfg, data.frame(player_id = "a", salary = 1)
    ),
    class = "rotostats_error_keeper_config_missing"
  )
})

test_that("NL leagues keep their DH slot and roster players in it", {
  slots <- c(C = 1L, `1B` = 1L, SS = 1L, OF = 3L, DH = 1L)
  proj <- rate_projections()
  proj$league <- "NL"
  dh <- which(proj$pos_eligibility == "OF")[1:20]
  proj$pos_eligibility[dh] <- "DH"
  make <- function(type) {
    league_config(
      n_teams = 8L, roster_slots = slots, pitcher_slots = c(SP = 5L, RP = 3L),
      batting_categories = "HR", pitcher_categories = "K", league_type = type
    )
  }
  expect_no_warning(cfg <- make("NL"))
  expect_identical(cfg$roster_slots, slots)
  expect_identical(pool_sizes(cfg)$batters, 8L * 7L)
  z <- zar(replacement_level(proj, cfg))
  expect_equal(sum(z$rostered[z$position == "DH"]), 8L)
  # the league filter keeps every row, so NL and mixed agree
  expect_equal(z, zar(replacement_level(proj, make("mixed"))))
})

test_that("combo slots do not change pool sizes", {
  slots <- c(C = 1L, OF = 3L)
  expect_identical(
    pool_sizes(cfg64(roster_slots = c(slots, UTIL = 1L, MI = 1L, CI = 1L))),
    pool_sizes(cfg64(roster_slots = slots))
  )
})

# Prices of a league that scores `scored` only, from each valuation method.
one_sided_prices <- function(scored, other_slots) {
  bat <- scored == "batter"
  roster <- c(C = 1L, `1B` = 1L, SS = 1L, OF = 3L)
  pitchers <- c(SP = 5L, RP = 3L)
  cfg <- league_config(
    n_teams = 8L,
    roster_slots = if (bat || other_slots) roster else roster * 0L,
    pitcher_slots = if (!bat || other_slots) pitchers else pitchers * 0L,
    batting_categories = if (bat) c("HR", "K%_BATTER") else character(0),
    pitcher_categories = if (bat) character(0) else c("K", "K/9")
  )
  hist <- rate_history()
  hist$team_season[["K%_BATTER"]] <- 0.22
  repl <- replacement_level(rate_projections(), cfg)
  denoms <- rate_denoms(cfg$categories, if (bat) c(8, 0.003) else c(40, 0.1))
  valuations <- suppressWarnings(suppressMessages(list(
    sgp = par(repl, denoms, league_history = hist),
    zscore = zar(repl),
    pvm = pvm(repl)
  )))
  list(cfg = cfg, prices = dollar_values(valuations, cfg, include_cat = TRUE))
}

test_that("one-sided leagues are priced: $1 on the other side, the rest here", {
  for (scored in c("batter", "pitcher")) {
    for (other_slots in c(TRUE, FALSE)) {
      x <- one_sided_prices(scored, other_slots)
      d <- x$prices
      here <- d$player_type == scored
      n_other <- if (!other_slots) 0L else if (scored == "batter") 64L else 48L
      for (m in c("sgp", "zscore", "pvm")) {
        price <- d[[paste0("dollars_", m)]]
        expect_equal(price[!here], as.numeric(d$rostered[!here]))
        expect_equal(sum(price[!here]), n_other)
        expect_equal(sum(price[here]), 8 * 260 - n_other)
        expect_true(all(price[here & d$rostered] >= 1))
        cats <- d[paste0("dollars_", m, "_", x$cfg$categories)]
        expect_true(all(is.na(cats[!here, ])))
        priced <- here & price > 1
        expect_equal(rowSums(cats)[priced], price[priced], ignore_attr = TRUE)
      }
    }
  }
})

test_that("a one-sided league must still cover $1 per rostered player", {
  cfg <- league_config(
    n_teams = 2L, budget = 2L, roster_slots = c(OF = 1L),
    pitcher_slots = c(SP = 2L),
    batting_categories = "HR", pitcher_categories = character(0)
  )
  v <- hand_valuation(
    cfg, c("a", "b", "x", "y", "z"), rep(c("batter", "pitcher"), c(2, 3)),
    rep(TRUE, 5), list(HR = c(2, 1, NA, NA, NA))
  )
  # $4 for two hitters and three pitchers
  expect_error(
    dollar_values(v, cfg),
    class = "rotostats_error_negative_allocatable_budget"
  )
})

test_that("keepers work in a one-sided league", {
  cfg <- league_config(
    n_teams = 2L, budget = 10L, roster_slots = c(OF = 2L),
    pitcher_slots = c(SP = 1L), keeper = TRUE,
    batting_categories = "HR", pitcher_categories = character(0)
  )
  v <- hand_valuation(
    cfg, c("a", "b", "c", "x", "y"), rep(c("batter", "pitcher"), c(3, 2)),
    rep(TRUE, 5), list(HR = c(3, 1, 1, NA, NA))
  )
  # $20: $1 each to x and y, $18 to hitters = $3 minimum + $15 split 3:1:1
  d <- dollar_values(v, cfg, data.frame(player_id = "a", salary = 6))
  expect_equal(d$dollars_sgp, c(10, 4, 4, 1, 1))
  # $14 left for four players: $10 above the minimum, all to b and c
  expect_equal(d$dollars_sgp_adj, c(10, 6, 6, 1, 1))
})
