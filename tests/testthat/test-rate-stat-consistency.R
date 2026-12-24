# Every rate stat in RATE_STAT_FORMULAS must work through the whole valuation
# stack, not just sgp().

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

rate_denoms <- function(cats) {
  new_sgp_denominators(
    denominators = stats::setNames(rep(0.01, length(cats)), cats),
    year_diagnostics = data.frame(), bootstrap_ci = NULL,
    call = quote(sgp_denominators()),
    meta = list(rate_conversion = "blended_pool", method = "ols",
                years_used = 2025L, exclude_years = integer(0),
                package_version = "0.0.0.9000"),
    rate_conversion = "blended_pool"
  )
}

test_that("shared lookups agree with the sgp() rate-stat registry", {
  lookup <- rate_stat_denominators()
  names(lookup) <- toupper(names(lookup))
  for (cat in names(RATE_STAT_FORMULAS)) {
    entry <- RATE_STAT_FORMULAS[[cat]]
    if (is.null(entry$components)) {
      expect_equal(unname(lookup[cat]), entry$denominator_col, info = cat)
    } else {
      expect_true(cat %in% names(lookup), info = cat)
    }
    expect_equal(
      cat %in% inverse_categories(),
      identical(entry$direction, "inverse"),
      info = cat
    )
  }
})

test_that("season totals are not treated as rates", {
  expect_length(.rate_volume_cols(c("SVHD", "QS", "K"), "pitcher"), 0L)
  expect_equal(.rate_volume_cols("K%", "pitcher"), c("K%" = "TBF"))
  expect_equal(.rate_volume_cols("K%", "batter"), c("K%" = "PA"))
})

test_that("every newer rate stat is valued end to end", {
  cases <- list(
    c("OBP", "K/9"), c("SLG", "SO/BB"), c("OPS", "SO/9"),
    c("K%_BATTER", "BB%_PITCHER"), c("BB%_BATTER", "K%_PITCHER")
  )
  proj <- rate_projections()
  hist <- rate_history()
  hist$team_season[["SO/9"]] <- hist$team_season[["K/9"]]
  for (case in cases) {
    lbl <- paste(case, collapse = " + ")
    repl <- replacement_level(proj, rate_config(c("HR", case[1]), c("K", case[2])))
    rs <- repl$replacement_stats
    expect_true(all(case %in% names(rs)), info = lbl)
    expect_false(anyNA(rs[rs$position %in% c("C", "OF"), case[1]]), info = lbl)
    expect_false(anyNA(rs[rs$position %in% c("SP", "RP"), case[2]]), info = lbl)

    p <- suppressWarnings(suppressMessages(par(
      repl, rate_denoms(c("HR", case[1], "K", case[2])), league_history = hist
    )))
    p_raw <- suppressWarnings(suppressMessages(par(
      repl, rate_denoms(c("HR", case[1], "K", case[2])),
      league_history = hist, include_raw = TRUE
    )))
    expect_true(all(names(p) %in% names(p_raw)), info = lbl)
    outs <- list(zar = zar(repl), pvm = suppressWarnings(pvm(repl)), par = p)
    for (fn in names(outs)) {
      vals <- outs[[fn]][grepl(paste0("^", fn, "_"), names(outs[[fn]]))]
      expect_length(vals, 4L)
      expect_true(all(colSums(!is.na(vals)) > 0L), info = paste(fn, lbl))
    }
  }
})

test_that("replacement and z-scores weight OBP by PA", {
  proj <- rate_projections()
  repl <- replacement_level(proj, rate_config(c("HR", "OBP"), "K"))
  z <- zaa(replacement = repl, batter_pool = "combined")
  up <- attr(repl, "projections")
  bat <- match(z$player_id[z$player_type == "batter"], up$PLAYER_ID)
  obp <- up$OBP[bat]
  pop_sd <- function(x) sqrt(mean((x - mean(x))^2))
  zv <- (obp - mean(obp)) / pop_sd(obp) * up$PA[bat]
  expect_equal(z$zaa_OBP[z$player_type == "batter"], zv / pop_sd(zv))
})

test_that("a lower pitcher BB% and batter K% are worth more", {
  proj <- rate_projections()
  repl <- replacement_level(proj, rate_config("K%_BATTER", "BB%_PITCHER"))
  z <- zaa(replacement = repl, batter_pool = "combined")
  up <- attr(repl, "projections")
  rate <- up[["K%"]][match(z$player_id, up$PLAYER_ID)]
  bb <- up[["BB%"]][match(z$player_id, up$PLAYER_ID)]
  is_b <- z$player_type == "batter"
  expect_lt(cor(z[["zaa_K%_BATTER"]][is_b], rate[is_b]), -0.7)
  expect_lt(cor(z[["zaa_BB%_PITCHER"]][!is_b], bb[!is_b]), -0.5)
})

test_that("pvm() extras reward a higher K/9", {
  proj <- rate_projections()
  repl <- replacement_level(proj, rate_config("HR", c("K", "K/9")))
  for (pool in c("pool_average", "fixed_baseline")) {
    v <- suppressWarnings(pvm(
      repl, rate_pool = pool, sub_replacement = "negative",
      baseline = if (pool == "fixed_baseline") c("K/9" = 8)
    ))
    k9 <- attr(repl, "projections")[["K/9"]]
    expect_equal(nrow(v), length(k9))
    pit <- which(v$player_type == "pitcher")
    expect_gt(cor(v[["pvm_K/9"]][pit], k9[pit]), 0.7)
    if (pool == "fixed_baseline") {
      expect_equal(v[["pvm_K/9"]][pit] > 0, k9[pit] > 8)
    }
  }
})

test_that("sgp_OPS is unaffected by players outside the pool", {
  proj <- rate_projections()
  names(proj) <- toupper(names(proj))
  names(proj)[names(proj) == "PLAYER_TYPE"] <- "player_type"
  cfg <- rate_config("OPS", "K")
  value <- function(p) {
    suppressMessages(sgp(p, rate_denoms("OPS"), rate_history(), league_config = cfg))
  }
  proj <- proj[proj$player_type == "batter", ]
  pool <- proj[order(proj$PA, decreasing = TRUE)[1:60], ]
  extra <- pool
  extra$PA <- extra$AB <- 1
  # 60 batters cover the 8-team, 6-slot pool; one-PA players change nothing
  expect_equal(value(rbind(pool, extra))$sgp_OPS[1:60], value(pool)$sgp_OPS)
  # an average pool hitter is worth about nothing, not hugely negative
  expect_lt(abs(mean(value(pool)$sgp_OPS[1:48])), 0.05)
})

test_that("missing volume columns abort", {
  proj <- rate_projections()
  proj$PA <- NULL
  expect_error(
    replacement_level(proj, rate_config(c("HR", "OBP"), "K")),
    class = "rotostats_error_missing_column"
  )
})

test_that("sgp() zero-playing-time warning ignores the other side", {
  proj <- rate_projections()
  names(proj) <- toupper(names(proj))
  names(proj)[names(proj) == "PLAYER_TYPE"] <- "player_type"
  cfg <- rate_config("OBP", "K/9")
  run <- function(p) suppressMessages(sgp(
    p, rate_denoms(c("OBP", "K/9")), rate_history(), league_config = cfg
  ))
  expect_no_warning(run(proj))
  proj$IP[proj$PLAYER_ID == "p1"] <- 0
  expect_warning(run(proj), class = "rotostats_warning_zero_playing_time")
})

test_that("rate-stat SGP blends a player into one team's pool", {
  # An average team: 9 pitchers x 150 IP x 4.00 ERA = 1350 IP and 600 ER.
  # The scored pitcher has 149 IP, so he is just outside the pool.
  era_sgp <- function(n_teams, n_pool = n_teams * 9L) {
    proj <- data.frame(
      ERA = c(rep(4, n_pool), 2.5),
      IP = c(rep(150, n_pool), 149),
      AB = 0
    )
    cfg <- league_config(
      n_teams = n_teams, roster_slots = c(C = 1L), pitcher_slots = 9L,
      batting_categories = "HR", pitcher_categories = "ERA"
    )
    hist <- list(team_season = data.frame(
      YEAR = 2025L, TEAM_ID = c("a", "b"), ERA = 4, IP = 1350, AB = 5500
    ))
    out <- suppressMessages(
      sgp(proj, rate_denoms("ERA"), hist, league_config = cfg)
    )
    out$sgp_ERA[n_pool + 1L]
  }
  expected <- (4 - 9 * (600 + 2.5 * 149 / 9) / (1350 + 149)) / 0.01
  expect_equal(era_sgp(12L), expected)
  # one player's effect on one team does not depend on league size
  expect_equal(era_sgp(8L), expected)
})

test_that("a short projection list still implies a full team's volume", {
  # 12 teams x 9 slots = 108 pitchers rostered, but only 20 projected
  pool <- .team_pool(data.frame(IP = rep(150, 20)), "IP", 108L, 12L)
  expect_equal(pool$denom_total, 9 * 150)
  full <- .team_pool(data.frame(IP = rep(150, 200)), "IP", 108L, 12L)
  expect_equal(full$team_share, 1 / 12)
  expect_equal(full$denom_total, 9 * 150)
})
