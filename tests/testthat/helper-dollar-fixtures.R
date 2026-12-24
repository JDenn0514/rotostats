# Valuations of one simulated league, for dollar_values() and its keepers.

dollar_cats <- list(bat = c("HR", "K%_BATTER"), pit = c("K", "K/9"))

# 8 teams x (8 batters + 8 pitchers), combo slots, and one two-way player "b1"
dollar_inputs <- function(..., keeper = FALSE) {
  proj <- rate_projections()
  # the best pitcher by K shares b1's ID; b1 gets the power to be worth money
  pit <- which.max(ifelse(proj$player_type == "pitcher", proj$K, NA))
  proj$player_id[pit] <- "b1"
  proj$HR[1] <- max(proj$HR, na.rm = TRUE)
  cfg <- league_config(
    n_teams = 8L,
    roster_slots = c(C = 1L, `1B` = 1L, SS = 1L, OF = 3L, MI = 1L, UTIL = 1L),
    pitcher_slots = c(SP = 5L, RP = 3L),
    batting_categories = dollar_cats$bat,
    pitcher_categories = dollar_cats$pit,
    budget_split = 0.65,
    keeper = keeper
  )
  hist <- rate_history()
  hist$team_season[["K%_BATTER"]] <- 0.22
  repl <- replacement_level(proj, cfg)
  # categories on comparable scales, so that none decides the price alone
  denoms <- rate_denoms(
    unlist(dollar_cats, use.names = FALSE), c(8, 0.003, 40, 0.1)
  )
  valuations <- suppressWarnings(suppressMessages(list(
    sgp = par(repl, denoms, league_history = hist, ...),
    zscore = zar(repl, ...),
    pvm = pvm(repl, ...),
    pvm_neg = pvm(repl, sub_replacement = "negative", ...)
  )))
  list(cfg = cfg, repl = repl, valuations = valuations)
}

# A valuation written out by hand: `total` and `cats` are given directly.
hand_valuation <- function(cfg, id, type, rostered, cats, units = "sgp") {
  prefix <- VALUATION_UNITS[[units]]$prefix
  total <- rowSums(as.data.frame(cats), na.rm = TRUE)
  values <- c(
    stats::setNames(cats, paste0(prefix, "_", names(cats))),
    stats::setNames(list(total), paste0("total_", prefix))
  )
  .valuation_output(
    data.frame(player_id = id, player_name = paste("Player", id)),
    values, cfg, units, "replacement",
    player_type = type,
    position = ifelse(type == "batter", "OF", "SP"),
    rostered = rostered
  )
}

# 2 teams x $10; 3 rostered batters, 2 rostered pitchers
hand_config <- function(...) {
  league_config(
    n_teams = 2L, budget = 10L, roster_slots = c(OF = 2L),
    pitcher_slots = c(SP = 1L),
    batting_categories = c("HR", "SB"), pitcher_categories = "K", ...
  )
}

hand_example <- function(cfg = hand_config()) {
  hand_valuation(
    cfg,
    id = c("a", "b", "c", "d", "x", "y", "z"),
    type = rep(c("batter", "pitcher"), c(4, 3)),
    rostered = c(TRUE, TRUE, TRUE, FALSE, TRUE, TRUE, FALSE),
    cats = list(
      HR = c(4, 3, -2, 1, NA, NA, NA),
      SB = c(2, -1, 0, 0, NA, NA, NA),
      K = c(NA, NA, NA, NA, 3, 1, 5)
    )
  )
}
