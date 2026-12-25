# Issue #95: volume-weighted rates in replacement_from_prices(), pvm()'s SP/RP
# split and missing replacement stats, rate_denominators in sgp() and par(), and
# the options named by the multi_pos = "all" errors.

config_95 <- function(pitcher_slots = 9L, pitching = c("K", "ERA"), batting = c("HR", "AVG")) {
  suppressWarnings(league_config(
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3), pitcher_slots,
    batting_categories = batting, pitcher_categories = pitching,
    inverse_categories = if (any(pitching %in% c("ERA", "MYE"))) {
      intersect(pitching, c("ERA", "MYE"))
    }
  ))
}

projections_95 <- function() {
  p <- make_projections_data(200, 110, 80)
  p$PA <- round(p$AB * seq(1.05, 1.2, length.out = nrow(p)))
  p$MYR <- p$AVG
  p$MYE <- p$ERA
  p
}

# --- item 5: option names --------------------------------------------------------

test_that("the multi_pos = \"all\" errors name only options that exist", {
  r <- replacement_level(projections_95(), config_95())
  r$params$multi_pos <- "all"
  for (f in list(zar, pvm)) {
    msg <- conditionMessage(expect_error(
      f(r), class = "rotostats_error_multi_pos_all_unsupported"
    ))
    expect_match(msg, "highest_par.*primary.*custom")
    expect_no_match(msg, "best")
  }
})
