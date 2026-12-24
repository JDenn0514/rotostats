# Shared output schema: ?valuation_output

schema_cats <- list(bat = c("HR", "K%_BATTER"), pit = c("K", "K/9"))

schema_inputs <- function() {
  proj <- rate_projections()
  # one two-way player
  proj$player_id[proj$player_id == "p1"] <- "b1"
  cfg <- league_config(
    n_teams = 8L,
    roster_slots = c(C = 1L, `1B` = 1L, SS = 1L, OF = 3L, MI = 1L, UTIL = 1L),
    pitcher_slots = c(SP = 5L, RP = 3L),
    batting_categories = schema_cats$bat, pitcher_categories = schema_cats$pit
  )
  hist <- rate_history()
  hist$team_season[["K%_BATTER"]] <- 0.22
  list(
    proj = proj, cfg = cfg, hist = hist,
    denoms = rate_denoms(unlist(schema_cats, use.names = FALSE)),
    repl = replacement_level(proj, cfg)
  )
}

schema_outputs <- function(x, ...) {
  suppressWarnings(suppressMessages(list(
    sgp = sgp(x$proj, x$denoms, league_history = x$hist, league_config = x$cfg),
    zaa = zaa(replacement = x$repl),
    zar = zar(x$repl, ...),
    par = par(x$repl, x$denoms, league_history = x$hist, ...),
    pvm = pvm(x$repl, ...)
  )))
}

test_that("all valuation functions share one layout", {
  x <- schema_inputs()
  out <- schema_outputs(x)
  cats <- unlist(schema_cats, use.names = FALSE)
  units <- c(sgp = "sgp", zaa = "zscore", zar = "zscore", par = "sgp",
             pvm = "budget_fraction")
  anchor <- c(sgp = "none", zaa = "average", zar = "replacement",
              par = "replacement", pvm = "replacement")

  for (fn in names(out)) {
    res <- out[[fn]]
    ident <- c(
      "player_id", "player_name", "player_type",
      if (fn != "sgp") "position",
      if (fn %in% c("zar", "par", "pvm")) "rostered"
    )
    total <- paste0("total_", fn)
    expect_s3_class(res, "tbl_df")
    expect_named(res, c(ident, paste0(fn, "_", cats), total), info = fn)
    expect_equal(res$player_id, x$proj$player_id, info = fn)
    expect_equal(res$player_name, x$proj$player_name, info = fn)
    expect_equal(res$player_type, x$proj$player_type, info = fn)
    expect_false(anyNA(res[[total]]), info = fn)
    expect_false(anyDuplicated(res[c("player_id", "player_type")]) > 0, info = fn)
    bat <- res$player_type == "batter"
    expect_true(all(is.na(res[bat, paste0(fn, "_", schema_cats$pit)])), info = fn)
    expect_true(all(is.na(res[!bat, paste0(fn, "_", schema_cats$bat)])), info = fn)
    expect_equal(attr(res, "units"), units[[fn]], info = fn)
    expect_equal(attr(res, "anchor"), anchor[[fn]], info = fn)
    expect_equal(attr(res, "batting_categories"), schema_cats$bat, info = fn)
    expect_equal(attr(res, "pitcher_categories"), schema_cats$pit, info = fn)
  }
  expect_equal(out$par$position, out$zar$position)
  expect_equal(out$pvm$position, out$zar$position)
  expect_equal(sum(attr(out$pvm, "cat_pct")), 1)
  expect_named(attr(out$pvm, "cat_pct"), cats)
  expect_s3_class(x$repl$replacement_stats, "tbl_df")
  expect_s3_class(x$repl$cliff_metric, "tbl_df")
})

test_that("raw columns sit between identity and value columns", {
  out <- schema_outputs(schema_inputs(), include_raw = TRUE)
  cats <- unlist(schema_cats, use.names = FALSE)
  ident <- c("player_id", "player_name", "player_type", "position", "rostered")
  raw <- list(
    zar = c(paste0("zaa_", cats), "total_zaa"),
    par = c(paste0("sgp_", cats), "total_sgp"),
    pvm = paste0("contrib_", cats)
  )
  for (fn in names(raw)) {
    expect_named(
      out[[fn]],
      c(ident, raw[[fn]], paste0(fn, "_", cats), paste0("total_", fn)),
      info = fn
    )
  }
})

test_that("rostered fills exactly the league's slots and is shared", {
  x <- schema_inputs()
  out <- schema_outputs(x)
  flag <- attr(x$repl, "rostered")
  expect_equal(sum(flag), 8L * sum(x$cfg$roster_slots, x$cfg$pitcher_slots))
  for (fn in c("zar", "par", "pvm")) {
    expect_identical(out[[fn]]$rostered, flag, info = fn)
  }
  expect_equal(sum(flag & out$zar$position == "SP"), 40L)
  expect_equal(sum(flag & out$zar$position == "C") >= 8L, TRUE)
})

test_that(".rostered_rows() fills positions, then narrow combos, then UTIL", {
  flag <- .rostered_rows(
    score = c(9, 8, 7, 6, 5, 10, 1),
    positions = c("SS", "SS", "SS", "OF", "OF", "SP", "SP"),
    eligibility = c("SS", "SS", "SS", "OF", "OF", "SP", "SP"),
    n_teams = 1L,
    roster_slots = c(UTIL = 1L, SS = 1L, OF = 1L, MI = 1L),
    pitcher_slots = c(SP = 1L)
  )
  # SS 9, OF 6, SP 10; MI takes 8; UTIL takes 7
  expect_equal(flag, c(TRUE, TRUE, TRUE, TRUE, FALSE, TRUE, FALSE))
})

test_that("identity columns the input lacks are omitted", {
  x <- schema_inputs()
  bare <- x$proj[setdiff(
    names(x$proj), c("player_id", "player_name", "player_type", "pos_eligibility")
  )]
  res <- suppressWarnings(suppressMessages(
    sgp(bare, x$denoms, league_history = x$hist, league_config = x$cfg)
  ))
  expect_equal(names(res)[1], "sgp_HR")
})

test_that("players without a custom assignment are dropped from every output", {
  x <- schema_inputs()
  keep <- x$proj$player_id != "b2"
  pos <- stats::setNames(x$proj$pos_eligibility, x$proj$player_id)[keep]
  x$repl <- replacement_level(
    x$proj, x$cfg, multi_pos = "custom", position_assignments = pos
  )
  out <- schema_outputs(x)
  for (fn in c("zaa", "zar", "par", "pvm")) {
    expect_equal(out[[fn]]$player_id, x$proj$player_id[keep], info = fn)
    expect_equal(out[[fn]]$player_type, x$proj$player_type[keep], info = fn)
  }
  for (fn in c("zar", "par", "pvm")) {
    expect_identical(out[[fn]]$rostered, attr(x$repl, "rostered")[keep], info = fn)
  }
})
