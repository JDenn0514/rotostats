# tests/testthat/test-issue-59.R
#
# Positional adjustments: one sign, inverse categories, common units, league
# size, missing denominators, and one SP/RP split.

METHODS_59 <- c("fvarz", "posblend", "dollar", "sgp")

projections_59 <- function() {
  p <- make_projections_data(200)
  pit <- p$pos_eligibility %in% c("SP", "RP")
  for (v in c("W", "SV")) p[[v]][pit & is.na(p[[v]])] <- 0
  p$L <- ifelse(pit, p$ERA * 2, NA)
  p$SO <- ifelse(pit, NA, 60 + p$HR * 3)
  p
}

config_59 <- function(n_teams = 12L, pitcher_slots = c(SP = 6L, RP = 3L),
                      batting = c("HR", "R", "RBI", "SB", "AVG"),
                      pitching = c("W", "K", "SV", "ERA", "WHIP"), ...) {
  league_config(
    n_teams, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3),
    pitcher_slots,
    batting_categories = batting, pitcher_categories = pitching, ...
  )
}

denoms_59 <- function(cats = config_59()$categories) {
  all <- c(
    HR = 8, R = 18, RBI = 18, SB = 8, AVG = .0017, SO = 40,
    W = 3, K = 30, SV = 7, ERA = .07, WHIP = .012, L = 3
  )
  rate_denoms(cats, unname(all[cats]))
}

level_59 <- function(p, cfg, method, ...) {
  replacement_level(
    p, cfg,
    positional_adjustment_method = method,
    pos_weight = if (method == "posblend") 0.4,
    sgp_denominators = if (method == "sgp") denoms_59(cfg$categories),
    ...
  )
}
adjust_59 <- function(...) level_59(...)$positional_adjustments

# Adjustments for replacement lines given directly, with every scale 1
lines_59 <- function(lines, cfg, method, ...) {
  compute_positional_adjustments(
    lines, cfg, method, "positional_default",
    pos_weight = 0.4,
    sgp_denominators = rate_denoms(cfg$categories, rep(1, length(cfg$categories))),
    pass_number = 2L, ...
  )
}

# --- sign and inverse categories -----------------------------------------------

test_that("positive means scarce in every method", {
  # Catchers and relievers are worse in every category, inverse ones included
  lines <- data.frame(
    position = c("C", "OF", "SP", "RP"),
    HR = c(5, 20, NA, NA), SO = c(150, 90, NA, NA),
    K = c(NA, NA, 150, 60), ERA = c(NA, NA, 3.5, 4.5), L = c(NA, NA, 6, 12)
  )
  cfg <- league_config(
    2L, c(C = 1, OF = 3), c(SP = 1, RP = 1),
    batting_categories = c("HR", "SO"), pitcher_categories = c("K", "ERA", "L"),
    inverse_categories = c("SO", "ERA", "L")
  )
  for (method in METHODS_59) {
    pa <- lines_59(lines, cfg, method)
    expect_true(all(pa[c("C", "RP")] > 0), info = method)
    expect_true(all(pa[c("OF", "SP")] < 0), info = method)
  }
})

test_that("a league's own inverse categories are flipped in every method", {
  lines <- data.frame(
    position = c("C", "OF", "SP", "RP"),
    HR = c(10, 10, NA, NA), SO = c(150, 90, NA, NA),
    ERA = c(NA, NA, 4, 4), L = c(NA, NA, 6, 12)
  )
  for (method in METHODS_59) {
    adjust <- function(inverse) {
      cfg <- league_config(
        2L, c(C = 1, OF = 3), c(SP = 1, RP = 1),
        batting_categories = c("HR", "SO"), pitcher_categories = c("ERA", "L"),
        inverse_categories = inverse
      )
      lines_59(lines, cfg, method)
    }
    # HR and ERA are level, so SO and L decide the sign
    flipped <- adjust(c("SO", "ERA", "L"))
    expect_gt(flipped[["C"]], 0)
    expect_gt(flipped[["RP"]], 0)
    expect_equal(flipped, -adjust("ERA"), info = method)
  }
})

test_that("ERA and WHIP are flipped by default in every method", {
  lines <- data.frame(
    position = c("OF", "SP", "RP"), HR = c(20, NA, NA),
    ERA = c(NA, 3.5, 4.5), WHIP = c(NA, 1.2, 1.4)
  )
  cfg <- league_config(
    2L, c(OF = 3), c(SP = 1, RP = 1),
    batting_categories = "HR", pitcher_categories = c("ERA", "WHIP")
  )
  for (method in METHODS_59) {
    expect_gt(lines_59(lines, cfg, method)[["RP"]], 0)
  }
})

test_that("methods agree on projections", {
  p <- projections_59()
  cfg <- config_59()
  fvarz <- adjust_59(p, cfg, "fvarz")
  expect_equal(
    replacement_level(
      p, cfg, positional_adjustment_method = "posblend", pos_weight = 0
    )$positional_adjustments,
    fvarz
  )
  for (method in METHODS_59) {
    pa <- adjust_59(p, cfg, method)
    expect_identical(sign(pa), sign(fvarz), info = method)
  }
})

# --- common units --------------------------------------------------------------

test_that("the units a stat is recorded in don't change the adjustments", {
  p <- projections_59()
  q <- p
  q$HR <- q$HR * 100
  q$AVG <- q$AVG * 1000
  q$ERA <- q$ERA / 9
  cfg <- config_59()
  for (method in c("fvarz", "posblend", "dollar")) {
    expect_equal(adjust_59(q, cfg, method), adjust_59(p, cfg, method))
  }
})

test_that("fvarz is the mean gap in standard deviations", {
  lines <- data.frame(
    position = c("1B", "OF"), HR = c(20, 12), AVG = c(.250, .270), AB = 400
  )
  cfg <- league_config(
    2L, c(`1B` = 1, OF = 1), c(SP = 1, RP = 1),
    batting_categories = c("HR", "AVG"), pitcher_categories = "K"
  )
  pa <- lines_59(
    lines, cfg, "fvarz",
    units = list(batter = list(
      rate_vols = c(AVG = "AB"), scales = c(HR = 8, AVG = 10)
    ))
  )
  # 1B: HR (16 - 20) / 8 = -0.5 and AVG (.260 - .250) * 400 / 10 = 0.4
  expect_equal(pa, c(`1B` = -0.05, OF = 0.05))
})

test_that("sgp adjustments are differences in sgp() standings points", {
  p <- projections_59()
  cfg <- config_59()
  den <- denoms_59()
  r <- level_59(p, cfg, "sgp", catcher_adjustment_method = "positional_default")
  lines <- as.data.frame(r$replacement_stats)
  hist <- list(team_season = data.frame(
    year = 2025, team_id = LETTERS[1:12], AVG = .255, ERA = 3.9, WHIP = 1.24,
    IP = 1350, AB = 6500
  ))
  sides <- list(
    batter = list(pos = c("C", "1B", "2B", "3B", "SS", "OF"),
                  slots = c(1, 1, 1, 1, 1, 3), vol = "AB",
                  cats = cfg$batting_categories),
    pitcher = list(pos = c("SP", "RP"), slots = c(6, 3), vol = "IP",
                   cats = cfg$pitcher_categories)
  )
  for (s in sides) {
    # Score the lines and their average with sgp(), at equal playing time
    stats <- as.matrix(lines[match(s$pos, lines$position), c(s$cats, s$vol)])
    average <- colSums(stats * s$slots) / sum(s$slots)
    stats[, s$vol] <- average[[s$vol]]
    rows <- p[rep(NA_integer_, nrow(stats) + 1L), ]
    rows[c(s$cats, s$vol)] <- rbind(stats, average)
    scored <- rbind(p, rows)
    scored$.is_replacement <- seq_len(nrow(scored)) > nrow(p)
    out <- suppressMessages(sgp(scored, den, hist, league_config = cfg))
    total <- out$total_sgp[scored$.is_replacement]
    expect_equal(
      unname(r$positional_adjustments[s$pos]),
      (total[length(total)] - total[-length(total)]) / length(s$cats)
    )
  }
})

test_that("replacement_from_prices() adjustments don't depend on units either", {
  prices <- withr::with_seed(1, data.frame(
    year = 2023, player_name = paste0("p", 1:60), price = 1, is_keeper = FALSE,
    pos_eligibility = rep(c("C", "OF"), 30),
    HR = rpois(60, rep(c(6, 12), 30)), AVG = rnorm(60, .25, .02)
  ))
  adjust <- function(d) {
    replacement_from_prices(
      d, 12L, c(C = 1L, OF = 3L), c("HR", "AVG"), character(0L)
    )$positional_adjustments
  }
  pa <- adjust(prices)
  expect_gt(pa[["C"]], 0)
  prices$HR <- prices$HR * 100
  expect_equal(adjust(prices), pa)
})

# --- dollar --------------------------------------------------------------------

test_that("dollar premiums don't depend on league size", {
  lines <- as.data.frame(
    replacement_level(projections_59(), config_59())$replacement_stats
  )
  expect_equal(
    lines_59(lines, config_59(24L), "dollar"),
    lines_59(lines, config_59(12L), "dollar")
  )
})

test_that("dollar premiums are fvarz premiums times the budget per slot", {
  p <- projections_59()
  for (n_teams in c(6L, 12L)) {
    cfg <- config_59(n_teams, budget = 200, budget_split = 0.7)
    ratio <- adjust_59(p, cfg, "dollar") / adjust_59(p, cfg, "fvarz")
    expect_equal(unname(ratio), rep(200 * c(0.7 / 8, 0.3 / 9), c(6, 2)))
  }
})

# --- sgp denominators ----------------------------------------------------------

test_that("sgp adjustments need a denominator for every scored category", {
  p <- projections_59()
  cfg <- config_59()
  err <- "rotostats_error_missing_sgp_denominators"
  adjust <- function(den) {
    replacement_level(
      p, cfg, positional_adjustment_method = "sgp", sgp_denominators = den
    )
  }
  expect_error(adjust(NULL), "Missing", class = err)
  expect_error(
    adjust(denoms_59(setdiff(cfg$categories, "SV"))), "Missing: \"SV\"",
    class = err
  )
  zero <- rate_denoms(cfg$categories, c(0, NA, rep(1, 8)))
  expect_error(adjust(zero), "\"HR\" and \"R\"", class = err)
  # not needed by the other methods
  expect_no_error(replacement_level(p, cfg))
})

# --- SP/RP split ---------------------------------------------------------------

test_that("a single pitcher_slots number is split the same way everywhere", {
  p <- projections_59()
  expect_equal(.pitcher_slots_by_role(9L), c(SP = 5L, RP = 4L))
  expect_equal(.pitcher_slots_by_role(c(SP = 2L, RP = 7L)), c(SP = 2L, RP = 7L))

  same <- function(total, named, ...) {
    for (method in METHODS_59) {
      a <- level_59(p, config_59(8L, total), method, ...)
      b <- level_59(p, config_59(8L, named), method, ...)
      for (el in c("replacement_stats", "positional_adjustments")) {
        expect_equal(a[[el]], b[[el]], info = method)
      }
      expect_identical(attr(a, "rostered"), attr(b, "rostered"))
    }
  }
  same(9L, c(SP = 5L, RP = 4L))
  same(
    9L, c(SP = 7L, RP = 2L),
    replacement_params = list(sp_rp_split_default = c(SP = 0.75, RP = 0.25))
  )
})

# --- missing stats and normalized lines ----------------------------------------

test_that("a stat missing at one position only drops that comparison", {
  lines <- data.frame(
    position = c("SS", "1B", "OF"), HR = c(NA, 10, 20), SB = c(20, 5, 5)
  )
  cfg <- league_config(
    2L, c(SS = 1, `1B` = 1, OF = 1), c(SP = 1, RP = 1),
    batting_categories = c("HR", "SB"), pitcher_categories = "K"
  )
  # Average HR is 15 (not 10), average SB 10. Before the shift: SS -10 from SB
  # alone, 1B (5 + 5) / 2, OF (-5 + 5) / 2
  expect_equal(
    lines_59(lines, cfg, "fvarz"),
    c(SS = -10, `1B` = 5, OF = 0) + 5 / 3
  )
  for (method in METHODS_59) {
    expect_false(anyNA(lines_59(lines, cfg, method)), info = method)
  }
})

test_that("a stat nobody has at a position doesn't break any method", {
  p <- projections_59()
  p$SB[grepl("C", p$pos_eligibility)] <- NA
  for (method in METHODS_59) {
    expect_warning(
      r <- level_59(p, config_59(), method),
      class = "rotostats_warning_missing_stat"
    )
    expect_true(is.na(r$replacement_stats$SB[1]))
    expect_true(all(is.finite(r$positional_adjustments)), info = method)
  }
})

test_that("normalize_to_season doesn't change the adjustments", {
  p <- projections_59()
  for (method in METHODS_59) {
    raw <- level_59(p, config_59(), method)
    normalized <- level_59(p, config_59(), method, normalize_to_season = TRUE)
    expect_false(identical(raw$replacement_stats, normalized$replacement_stats))
    expect_identical(raw$positional_adjustments, normalized$positional_adjustments)
  }
})

# --- downstream ----------------------------------------------------------------

test_that("the adjustment method changes nothing but the adjustments", {
  p <- projections_59()
  parts <- lapply(METHODS_59, function(method) {
    r <- level_59(p, config_59(), method)
    r$positional_adjustments <- NULL
    list(r, zar(r))
  })
  for (other in parts[-1]) expect_identical(other, parts[[1]])
})
