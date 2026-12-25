# Wide dollar_values() output with given prices, all rostered batters.
priced <- function(dollars, cfg, method = "sgp") {
  out <- tibble::tibble(
    player_id = seq_along(dollars),
    player_name = paste("Player", seq_along(dollars)),
    player_type = "batter", position = "OF", rostered = TRUE
  )
  out[[paste0("dollars_", method)]] <- dollars
  attr(out, "total_budget") <- cfg$n_teams * cfg$budget
  attr(out, "methods") <- method
  out
}

keeper_config <- function(...) hand_config(keeper = TRUE, ...)

expect_abort <- function(expr, class) {
  expect_error(expr, class = paste0("rotostats_error_", class))
}

# Open prices plus all salaries spend the budget; nobody open is under $1.
expect_budget_spent <- function(res, salaries, methods, budget = 8 * 260) {
  open <- res$rostered & !res$is_keeper
  for (m in methods) {
    adj <- res[[paste0("dollars_", m, "_adj")]]
    expect_equal(sum(adj[open]) + sum(salaries), budget, info = m)
    expect_true(all(adj[open] >= 1), info = m)
    expect_true(all(adj[!res$rostered & !res$is_keeper] == 0), info = m)
    expect_equal(
      adj[res$is_keeper], res[[paste0("dollars_", m)]][res$is_keeper],
      info = m
    )
  }
}

# The best `n` single-row players of each side by SGP price.
top_players <- function(prices, n) {
  one_row <- prices[prices$player_id != "b1", ]
  one_row <- one_row[order(-one_row$dollars_sgp), ]
  rbind(
    head(one_row[one_row$player_type == "batter", ], n),
    head(one_row[one_row$player_type == "pitcher", ], n)
  )
}

# ---------------------------------------------------------------------------
# Adjusted prices
# ---------------------------------------------------------------------------

test_that("the worked example in the spec holds", {
  cfg <- league_config(
    n_teams = 12L, budget = 260L,
    roster_slots = c(OF = 14L), pitcher_slots = c(SP = 9L),
    batting_categories = "HR", pitcher_categories = "K", keeper = TRUE
  )
  # 20 keepers worth $500; open players: one $30, one $1, 254 sharing the rest
  open <- c(30, 1, rep((3120 - 500 - 31) / 254, 254))
  dollars <- priced(c(rep(25, 20), open), cfg)
  keepers <- data.frame(player_id = 1:20, salary = 15)
  res <- adjust_keeper_inflation(dollars, keepers, cfg)
  mult <- 2564 / 2364
  expect_equal(res$dollars_sgp_adj[21], 1 + 29 * mult)
  expect_equal(round(res$dollars_sgp_adj[21], 2), 32.45)
  expect_equal(res$dollars_sgp_adj[22], 1)
  expect_equal(res$surplus_sgp[1:20], rep(10, 20))
  expect_true(all(is.na(res$surplus_sgp[-(1:20)])))
  expect_equal(sum(res$dollars_sgp_adj[-(1:20)]) + 300, 3120)
})

test_that("league_config(keeper = TRUE) works with several methods", {
  x <- dollar_inputs(keeper = TRUE)
  methods <- names(x$valuations)
  plain <- dollar_values(x$valuations, x$cfg)
  top <- top_players(plain, 5)
  keepers <- data.frame(player_id = top$player_id, salary = top$dollars_sgp / 2)
  res <- dollar_values(x$valuations, x$cfg, keepers)

  expect_named(res, c(
    names(plain), "is_keeper", "keeper_salary",
    paste0("dollars_", methods, "_adj"), paste0("surplus_", methods)
  ))
  expect_equal(res[names(plain)], plain, ignore_attr = TRUE)
  kept_attrs <- c("total_budget", "budget_split", "methods",
                  "batting_categories", "pitcher_categories")
  expect_equal(attributes(res)[kept_attrs], attributes(plain)[kept_attrs])
  expect_equal(sort(res$player_id[res$is_keeper]), sort(top$player_id))
  expect_budget_spent(res, keepers$salary, methods)

  open <- res$rostered & !res$is_keeper
  mult <- vapply(methods, function(m) {
    old <- res[[paste0("dollars_", m)]]
    new <- res[[paste0("dollars_", m, "_adj")]]
    big <- which(open & old > 1.5)
    ratio <- (new[big] - 1) / (old[big] - 1)
    expect_equal(ratio, rep(ratio[1], length(ratio)), info = m)
    ratio[1]
  }, numeric(1))
  expect_equal(anyDuplicated(round(mult, 6)), 0L)
  expect_gt(mult[["sgp"]], 1)

  i <- match(keepers$player_id, res$player_id)
  expect_equal(res$keeper_salary[i], keepers$salary)
  expect_equal(res$surplus_sgp[i], keepers$salary)
  expect_true(all(is.na(res$keeper_salary[!res$is_keeper])))
})

test_that("overpaid keepers lower the other prices, never below $1", {
  x <- dollar_inputs(keeper = TRUE)
  plain <- dollar_values(x$valuations["sgp"], x$cfg)
  top <- top_players(plain, 4)
  keepers <- data.frame(player_id = top$player_id, salary = top$dollars_sgp * 2)
  expect_warning(
    res <- dollar_values(x$valuations["sgp"], x$cfg, keepers),
    class = "rotostats_warning_negative_inflation"
  )
  expect_budget_spent(res, keepers$salary, "sgp")
  open <- res$rostered & !res$is_keeper & res$dollars_sgp > 1
  expect_true(all(res$dollars_sgp_adj[open] < res$dollars_sgp[open]))
})

test_that("keepers paid exactly their price change nothing", {
  x <- dollar_inputs(keeper = TRUE)
  plain <- dollar_values(x$valuations["sgp"], x$cfg)
  top <- top_players(plain, 6)
  keepers <- data.frame(player_id = top$player_id, salary = top$dollars_sgp)
  expect_no_warning(
    res <- dollar_values(x$valuations["sgp"], x$cfg, keepers)
  )
  expect_equal(res$dollars_sgp_adj, res$dollars_sgp)
  expect_equal(res$surplus_sgp[res$is_keeper], rep(0, 12))
  # an empty table keeps nobody
  expect_no_warning(
    res <- dollar_values(x$valuations["sgp"], x$cfg, keepers[0, ])
  )
  expect_equal(res$dollars_sgp_adj, res$dollars_sgp)
  expect_false(any(res$is_keeper))
})

test_that("salaries of unrostered and unknown keepers still count", {
  x <- dollar_inputs(keeper = TRUE)
  plain <- dollar_values(x$valuations["sgp"], x$cfg)
  bench <- plain$player_id[!plain$rostered][1]
  keepers <- data.frame(
    player_id = c(bench, "nobody", "no one"), salary = c(5, 7, 0)
  )
  expect_warning(
    expect_warning(
      res <- dollar_values(x$valuations["sgp"], x$cfg, keepers),
      class = "rotostats_warning_keeper_player_not_found"
    ),
    class = "rotostats_warning_negative_inflation"
  )
  expect_equal(sum(res$is_keeper), 1L)
  expect_budget_spent(res, keepers$salary, "sgp")
  i <- which(res$is_keeper)
  expect_equal(res$surplus_sgp[i], -5)
  expect_equal(res$dollars_sgp_adj[i], 0)
})

test_that("the not-found warning names the players", {
  cfg <- keeper_config()
  keepers <- data.frame(player_id = c("a", "nobody"), salary = 1)
  expect_warning(
    dollar_values(hand_example(), cfg, keepers), "nobody",
    class = "rotostats_warning_keeper_player_not_found"
  )
})

# ---------------------------------------------------------------------------
# Two-way players
# ---------------------------------------------------------------------------

test_that("one side of a two-way player can be kept", {
  x <- dollar_inputs(keeper = TRUE)
  keepers <- data.frame(player_id = "b1", player_type = "pitcher", salary = 5)
  res <- dollar_values(x$valuations, x$cfg, keepers)
  bat <- which(res$player_id == "b1" & res$player_type == "batter")
  pit <- which(res$player_id == "b1" & res$player_type == "pitcher")
  expect_equal(which(res$is_keeper), pit)
  expect_true(is.na(res$surplus_sgp[bat]))
  expect_equal(res$surplus_sgp[pit], res$dollars_sgp[pit] - 5)
  # the batter is still up for auction, at a higher price
  expect_gt(res$dollars_sgp_adj[bat], res$dollars_sgp[bat])
  expect_budget_spent(res, 5, names(x$valuations))
})

test_that("both sides can be kept at different salaries", {
  x <- dollar_inputs(keeper = TRUE)
  keepers <- data.frame(
    player_id = "b1", player_type = c("pitcher", "batter"), salary = c(5, 9)
  )
  res <- dollar_values(x$valuations["sgp"], x$cfg, keepers)
  rows <- which(res$player_id == "b1")
  expect_equal(res$player_type[rows], c("batter", "pitcher"))
  expect_equal(res$keeper_salary[rows], c(9, 5))
  expect_equal(which(res$is_keeper), rows)
  expect_budget_spent(res, c(5, 9), "sgp")
})

test_that("a two-way keeper needs player_type", {
  x <- dollar_inputs(keeper = TRUE)
  keep <- function(keepers) dollar_values(x$valuations["sgp"], x$cfg, keepers)
  expect_abort(
    keep(data.frame(player_id = "b1", salary = 5)), "missing_keeper_columns"
  )
  expect_error(keep(data.frame(player_id = "b1", salary = 5)), "b1")
  # player_type may stay blank for everyone else
  res <- keep(data.frame(
    player_id = c("b1", "b2"), player_type = c("batter", NA), salary = 1
  ))
  expect_equal(sum(res$is_keeper), 2L)
  expect_abort(
    keep(data.frame(
      player_id = c("b1", "b2"), player_type = c(NA, "batter"), salary = 1
    )),
    "missing_keeper_columns"
  )
})

# ---------------------------------------------------------------------------
# Settings and layouts
# ---------------------------------------------------------------------------

test_that("the long layout holds the numbers of the wide one", {
  x <- dollar_inputs(keeper = TRUE)
  keepers <- data.frame(player_id = "b1", player_type = "batter", salary = 1)
  for (method in c("salary_adjust", "none")) {
    x$cfg$keeper$method <- method
    wide <- dollar_values(x$valuations, x$cfg, keepers, include_cat = TRUE)
    long <- dollar_values(
      x$valuations, x$cfg, keepers, include_cat = TRUE, pivot = TRUE
    )
    expect_equal(names(long)[1:7], c(
      "player_id", "player_name", "player_type", "position", "rostered",
      "method", "dollars"
    ))
    expect_equal(tail(names(long), -11), c(
      "is_keeper", "keeper_salary",
      if (method == "salary_adjust") c("dollars_adj", "surplus")
    ))
    for (m in names(x$valuations)) {
      part <- long[long$method == m, ]
      expect_equal(part$is_keeper, wide$is_keeper)
      expect_equal(part$keeper_salary, wide$keeper_salary)
      expect_equal(part$dollars, wide[[paste0("dollars_", m)]], info = m)
      if (method == "salary_adjust") {
        expect_equal(part$dollars_adj, wide[[paste0("dollars_", m, "_adj")]])
        expect_equal(part$surplus, wide[[paste0("surplus_", m)]])
      }
    }
  }
})

test_that("method = 'none' only marks keepers", {
  cfg <- hand_config(keeper = list(
    is_keeper = TRUE, method = "none", salary_col = "cost"
  ))
  plain <- dollar_values(hand_example(), cfg)
  res <- dollar_values(
    hand_example(), cfg, data.frame(player_id = "a", cost = 1000)
  )
  expect_named(res, c(names(plain), "is_keeper", "keeper_salary"))
  expect_equal(res$keeper_salary[1], 1000)
})

test_that("numeric IDs match integers and text", {
  cfg <- keeper_config()
  v <- hand_example()
  v$player_id <- c(600000, 2:7)
  for (id in list(600000, 600000L, "600000")) {
    res <- dollar_values(v, cfg, data.frame(player_id = id, salary = 2))
    expect_equal(which(res$is_keeper), 1L)
  }
})

# ---------------------------------------------------------------------------
# Errors
# ---------------------------------------------------------------------------

test_that("keepers need keeper settings and columns", {
  v <- hand_example()
  keepers <- data.frame(player_id = "a", salary = 2)
  expect_abort(dollar_values(v, hand_config(), keepers), "keeper_config_missing")
  cfg <- keeper_config()
  for (bad in list(keepers["player_id"], keepers["salary"], "a")) {
    expect_abort(dollar_values(v, cfg, bad), "missing_keeper_columns")
  }
})

test_that("bad keeper rows abort", {
  keep <- function(...) {
    dollar_values(hand_example(), keeper_config(), data.frame(...))
  }
  for (salary in list(NA_real_, -1, "2")) {
    expect_abort(keep(player_id = "a", salary = salary), "invalid_parameter")
  }
  expect_abort(keep(player_id = c("a", "a"), salary = 1), "invalid_parameter")
  expect_abort(
    keep(player_id = "a", player_type = c("batter", NA), salary = 1),
    "invalid_parameter"
  )
  expect_abort(
    keep(player_id = c("nobody", "nobody"), salary = 1), "invalid_parameter"
  )
  expect_abort(
    keep(player_id = "a", player_type = "hitter", salary = 1),
    "invalid_parameter"
  )
})

test_that("salaries must leave $1 per open player", {
  # $20 budget, 4 open players
  keep <- function(salary) {
    dollar_values(
      hand_example(), keeper_config(), data.frame(player_id = "a", salary = salary)
    )
  }
  expect_abort(keep(16), "negative_allocatable_budget")
  expect_warning(keep(15.5), class = "rotostats_warning_negative_inflation")
})

test_that("someone open must be priced above $1", {
  cfg <- keeper_config()
  dollars <- priced(c(17, 1, 1, 1), cfg)
  keepers <- data.frame(player_id = 1, salary = 5)
  expect_abort(adjust_keeper_inflation(dollars, keepers, cfg), "zero_pool")
})

test_that("adjust_keeper_inflation() needs wide output", {
  cfg <- keeper_config()
  keepers <- data.frame(player_id = "a", salary = 2)
  long <- dollar_values(hand_example(), cfg, pivot = TRUE)
  expect_abort(adjust_keeper_inflation(long, keepers, cfg), "invalid_valuation")
  expect_abort(
    adjust_keeper_inflation(hand_example(), keepers, cfg), "invalid_valuation"
  )
  v <- list(z = hand_example(), z_adj = hand_example())
  expect_abort(dollar_values(v, cfg, keepers), "invalid_parameter")
})
