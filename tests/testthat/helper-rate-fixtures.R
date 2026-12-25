# Fixtures covering every registry rate stat, for cross-function tests.

rate_projections <- function() {
  withr::with_seed(1, {
    nb <- 200L
    np <- 200L
    ab <- round(runif(nb, 100, 600))
    bb <- round(ab * runif(nb, 0.05, 0.15))
    pa <- ab + bb
    avg <- rnorm(nb, 0.255, 0.02)
    bat <- data.frame(
      player_id = paste0("b", seq_len(nb)),
      player_name = paste("Batter", seq_len(nb)),
      pos_eligibility = rep(c("C", "1B", "SS", "OF"), length.out = nb),
      league = rep(c("AL", "NL"), nb / 2),
      player_type = "batter",
      HR = rpois(nb, ab / 25), AVG = avg, OBP = (avg * ab + bb) / pa,
      SLG = avg + rnorm(nb, 0.16, 0.04), AB = ab, PA = pa, BB = bb,
      `K%` = runif(nb, 0.12, 0.32), `BB%` = bb / pa,
      check.names = FALSE
    )
    bat$OPS <- bat$OBP + bat$SLG
    ip <- c(round(runif(100, 101, 200)), round(runif(100, 30, 80)))
    tbf <- round(ip * 4.2)
    pbb <- round(tbf * runif(np, 0.05, 0.12))
    k <- round(tbf * runif(np, 0.15, 0.32))
    pit <- data.frame(
      player_id = paste0("p", seq_len(np)),
      player_name = paste("Pitcher", seq_len(np)),
      pos_eligibility = rep(c("SP", "RP"), each = 100),
      league = rep(c("AL", "NL"), np / 2),
      player_type = "pitcher",
      K = k, ERA = rnorm(np, 4, 0.5), IP = ip, TBF = tbf, BB = pbb,
      `K/9` = 9 * k / ip, `SO/9` = 9 * k / ip, `SO/BB` = k / pbb,
      `K%` = k / tbf, `BB%` = pbb / tbf,
      check.names = FALSE
    )
    dplyr::bind_rows(bat, pit)
  })
}

rate_config <- function(batting, pitching) {
  league_config(
    n_teams = 8L,
    roster_slots = c(C = 1L, `1B` = 1L, SS = 1L, OF = 3L),
    pitcher_slots = c(SP = 5L, RP = 3L),
    batting_categories = batting,
    pitcher_categories = pitching
  )
}

rate_history <- function() {
  withr::with_seed(2, {
    n <- 36L
    ts <- data.frame(
      year = rep(2023:2025, each = 12L), team_id = rep(paste0("T", 1:12), 3L),
      HR = rnorm(n, 250, 30), K = rnorm(n, 1300, 100),
      OBP = rnorm(n, 0.33, 0.006), SLG = rnorm(n, 0.43, 0.01),
      `K/9` = rnorm(n, 9, 0.3), `SO/BB` = rnorm(n, 2.8, 0.1),
      `K%` = rnorm(n, 0.23, 0.01), `BB%` = rnorm(n, 0.08, 0.005),
      IP = 1350, AB = 5500, PA = 6100, TBF = 5600, BB = 450,
      check.names = FALSE
    )
    list(team_season = ts)
  })
}

rate_denoms <- function(cats, values = rep(0.01, length(cats))) {
  new_sgp_denominators(
    denominators = stats::setNames(values, cats),
    year_diagnostics = data.frame(), bootstrap_ci = NULL,
    call = quote(sgp_denominators()),
    meta = list(rate_conversion = "blended_pool", method = "ols",
                years_used = 2025L, exclude_years = integer(0),
                package_version = "0.0.0.9000"),
    rate_conversion = "blended_pool"
  )
}
