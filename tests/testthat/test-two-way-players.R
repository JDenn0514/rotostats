# A two-way player has a batter row and a pitcher row with the same player_id.
# Sharing the ID must not change the value of either row.

two_way_inputs <- function() {
  proj <- rate_projections()
  bat <- which.max(ifelse(proj$player_type == "batter", proj$HR, NA))
  pit <- which.max(ifelse(proj$player_type == "pitcher", proj$K, NA))
  shared <- proj
  shared$player_id[pit] <- shared$player_id[bat]
  list(distinct = proj, shared = shared, rows = c(bat, pit))
}

test_that("a shared player_id does not change either row's value", {
  x <- two_way_inputs()
  cfg <- rate_config(c("HR", "AVG"), c("K", "ERA"))
  hist <- rate_history()
  hist$team_season$AVG <- 0.26
  hist$team_season$ERA <- 4
  value <- function(proj) {
    repl <- replacement_level(proj, cfg)
    list(
      repl = repl,
      par = suppressWarnings(suppressMessages(par(
        repl, rate_denoms(c("HR", "AVG", "K", "ERA")), league_history = hist
      ))),
      pvm = suppressWarnings(pvm(repl)),
      zar = zar(repl)
    )
  }
  a <- value(x$distinct)
  b <- value(x$shared)
  expect_equal(b$repl$replacement_stats, a$repl$replacement_stats)
  for (fn in c("par", "pvm", "zar")) {
    total <- paste0("total_", fn)
    expect_equal(b[[fn]][[total]], a[[fn]][[total]], info = fn)
    expect_equal(b[[fn]]$player_type[x$rows], c("batter", "pitcher"), info = fn)
  }
  expect_true(x$shared$player_id[x$rows[1]] %in% b$repl$two_way_players)
})

test_that("position assignments resolve by player and side", {
  ids <- c("a", "o", "o", "b")
  pit <- c(FALSE, FALSE, TRUE, TRUE)
  # row order is used directly
  expect_equal(
    .assigned_positions(c(a = "C", o = "DH", o = "SP", b = "RP"), ids, pit),
    c("C", "DH", "SP", "RP")
  )
  # any other order matches on side; order of the two entries is irrelevant
  expect_equal(
    .assigned_positions(c(o = "SP", b = "RP", o = "DH"), ids, pit),
    c(NA, "DH", "SP", "RP")
  )
  # one entry for a two-row player never spills onto the other side
  expect_equal(
    .assigned_positions(c(a = "C", o = "DH"), ids, pit),
    c("C", "DH", NA, NA)
  )
})
