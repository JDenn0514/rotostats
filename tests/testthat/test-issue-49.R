# Issue #49: rate-stat pools must hold only the category's own side, use the same
# players for numerator and denominator, and not depend on the other categories.

sgp_49 <- function(proj, batting = "HR", pitching = "K", history = rate_history()) {
  cfg <- rate_config(batting, pitching)
  suppressWarnings(suppressMessages(sgp(
    proj, rate_denoms(cfg$categories),
    league_history = history, league_config = cfg
  )))
}

test_that("sgp_OPS does not depend on which other categories are scored", {
  proj <- rate_projections()
  alone <- sgp_49(proj, c("HR", "OPS"))$sgp_OPS
  expect_true(all(is.finite(alone[proj$player_type == "batter"])))
  for (extra in list("OBP", "SLG", c("OBP", "SLG"), c("K%_BATTER", "BB%_BATTER"))) {
    expect_equal(
      sgp_49(proj, c("HR", extra, "OPS"))$sgp_OPS, alone,
      info = paste(extra, collapse = " + ")
    )
  }
})

test_that("the SO/BB pool holds pitchers only", {
  proj <- rate_projections()
  names(proj) <- toupper(names(proj))
  pool <- .team_pool(proj, "BB", 64L, 8L, side = "pitcher")
  expect_equal(nrow(pool$players), 64L)
  expect_setequal(pool$players$PLAYER_TYPE, "pitcher")
  walks <- sort(proj$BB[proj$PLAYER_TYPE == "pitcher"], decreasing = TRUE)
  expect_equal(pool$denom_total, sum(walks[1:64]) / 8)
})

test_that("pitchers' sgp_SO/BB ignores batters' walks", {
  proj <- rate_projections()
  is_batter <- proj$player_type == "batter"
  before <- sgp_49(proj, pitching = "SO/BB")[["sgp_SO/BB"]]
  no_walks <- proj
  no_walks$BB[is_batter] <- NA
  expect_equal(sgp_49(no_walks, pitching = "SO/BB")[["sgp_SO/BB"]], before)

  # exact value for one pitcher
  pit <- proj[!is_batter, ]
  pool <- pit[order(pit$BB, decreasing = TRUE)[1:64], ]
  hist <- rate_history()$team_season
  hist <- hist[hist$year == 2025, ]
  blended <- (sum(pool$K) / 8 + pit$K[1]) / (sum(pool$BB) / 8 + pit$BB[1])
  expect_equal(before[201], (blended - mean(hist[["SO/BB"]])) / 0.01)
})

test_that("both sides can use the same denominator column", {
  # A batter rate weighted by BB, next to SO/BB, which is also weighted by BB
  formulas <- rate_stat_formulas()[c("SO/BB", "OBP")]
  formulas$OBP$denominator_col <- "BB"
  proj <- rate_projections()
  hist <- rate_history()
  run <- function(cats) {
    suppressWarnings(suppressMessages(sgp(
      proj, rate_denoms(cats), hist,
      league_config = rate_config("OBP", "SO/BB"),
      rate_stat_formulas = formulas
    )))
  }
  both <- run(c("OBP", "SO/BB"))
  expect_equal(both$sgp_OBP, run("OBP")$sgp_OBP)
  expect_equal(both[["sgp_SO/BB"]], run("SO/BB")[["sgp_SO/BB"]])
})

test_that("pool players with a missing rate count in neither sum", {
  proj <- rate_projections()
  is_pitcher <- proj$player_type == "pitcher"
  hist <- rate_history()
  hist$team_season$ERA <- 4
  hist$team_season$WHIP <- 1.2
  proj$ERA <- ifelse(is_pitcher, 4, NA)
  proj$WHIP <- ifelse(is_pitcher, 1.2, NA)
  top <- order(ifelse(is_pitcher, proj$IP, NA), decreasing = TRUE)[1:10]
  proj$ERA[top] <- NA

  # Everyone matches the baseline, so everyone is worth nothing.
  out <- sgp_49(proj, pitching = c("ERA", "WHIP"), history = hist)
  rated <- is_pitcher & !is.na(proj$ERA)
  expect_equal(out$sgp_ERA[rated], rep(0, sum(rated)))
  expect_true(all(is.na(out$sgp_ERA[top])))
  # The other category on the same pool keeps all its players.
  expect_equal(out$sgp_WHIP[is_pitcher], rep(0, sum(is_pitcher)))
})

test_that("OPS components drop pool players with a missing rate", {
  proj <- rate_projections()
  bat <- proj$player_type == "batter"
  proj$OBP[bat] <- 0.33
  proj$SLG[bat] <- 0.43
  proj$SLG[order(ifelse(bat, proj$AB, NA), decreasing = TRUE)[1:10]] <- NA
  ops <- sgp_49(proj, "OPS")$sgp_OPS
  rated <- bat & !is.na(proj$SLG)
  expect_equal(ops[rated], rep(0, sum(rated)))
})

test_that("a missing rate still leaves a full team's volume", {
  players <- data.frame(IP = rep(150, 108), ERA = c(rep(NA, 54), rep(4, 54)))
  totals <- .rate_totals(
    .team_pool(players, "IP", 108L, 12L), "ERA", "IP",
    RATE_STAT_FORMULAS$ERA$numerator_fn
  )
  expect_equal(totals, list(num = 9 * 150 * 4 / 9, denom = 9 * 150))
})

test_that("rows of unknown side join a pool only when no row is on that side", {
  players <- data.frame(
    PLAYER_TYPE = c("batter", "two_way", "pitcher", NA),
    BB = c(90, 50, 40, 80)
  )
  walks <- function(df, side) .team_pool(df, "BB", 10L, 2L, side)$players$BB
  expect_equal(walks(players, "pitcher"), c(50, 40))
  expect_equal(walks(players, "batter"), c(90, 50))
  expect_equal(walks(players[c(1, 4), ], "pitcher"), 80)
  expect_equal(walks(players["BB"], "pitcher"), c(90, 80, 50, 40))
})

test_that("replacement rows do not shift the pool par() measures against", {
  # Batters' replacement rows carry walks when BB is a batting category.
  proj <- rate_projections()
  hist <- rate_history()
  value <- function(batting) {
    repl <- replacement_level(proj, rate_config(batting, c("K", "SO/BB")))
    out <- suppressWarnings(suppressMessages(par(
      repl, rate_denoms(c(batting, "K", "SO/BB")), league_history = hist
    )))
    out[["par_SO/BB"]]
  }
  expect_equal(value(c("HR", "BB")), value("HR"))
})
