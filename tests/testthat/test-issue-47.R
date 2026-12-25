# Issue #47: league_config(inverse_categories = ) must set the direction of a
# category in every valuation function, counting stats included.

slots_47 <- c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3)

config_47 <- function(pitching, inverse = NULL, batting = "HR") {
  # "L" is accepted but not in the canonical category list, which warns
  suppressWarnings(league_config(
    12L, slots_47, c(SP = 6, RP = 3),
    batting_categories = batting, pitcher_categories = pitching,
    inverse_categories = inverse
  ))
}

projections_47 <- function() {
  p <- make_projections_data(200)
  pit <- p$pos_eligibility %in% c("SP", "RP")
  p$L <- NA_real_
  p$L[pit] <- withr::with_seed(3, stats::rpois(sum(pit), 7))
  p
}

history_47 <- list(team_season = data.frame(
  year = rep(2023:2025, each = 12), team_id = rep(LETTERS[1:12], 3),
  HR = 250, K = 1300, L = 80, ERA = 3.9, WHIP = 1.24, IP = 1350, AB = 6500
))

denoms_47 <- function(cfg) {
  gaps <- c(HR = 8, SO = 50, K = 30, L = 3, ERA = 0.07, WHIP = 0.012)
  rate_denoms(cfg$categories, unname(gaps[cfg$categories]))
}

sgp_47 <- function(p, cfg, ...) {
  suppressMessages(sgp(
    p, denoms_47(cfg), history_47, league_config = cfg, ...
  ))
}

# Values from all four functions for one projection set and config
value_all_47 <- function(p, cfg) {
  suppressMessages(suppressWarnings({
    r <- replacement_level(p, cfg)
    list(
      sgp = sgp_47(p, cfg),
      par = par(r, denoms_47(cfg), league_history = history_47),
      zaa = zaa(replacement = r),
      zar = zar(r),
      zar_split = zar(r, pitcher_pool = "split")
    )
  }))
}

test_that(".effective_inverse_categories() uses the config, else the default", {
  expect_equal(
    .effective_inverse_categories(config_47(c("K", "L"), "l")), "L"
  )
  expect_equal(
    .effective_inverse_categories(config_47(c("K", "L"))), inverse_categories()
  )
  expect_equal(.effective_inverse_categories(NULL), inverse_categories())
})

test_that("values fall as an inverse counting stat rises", {
  p <- projections_47()
  out <- value_all_47(p, config_47(c("K", "L"), "L"))

  for (nm in names(out)) {
    x <- out[[nm]]
    col <- paste0(sub("_split$", "", nm), "_L")
    losses <- p$L[match(x$player_id, p$player_id)]
    # replacement level differs by role, so compare within SP and RP
    for (role in c("SP", "RP")) {
      in_role <- p$pos_eligibility[match(x$player_id, p$player_id)] == role
      expect_equal(
        stats::cor(x[[col]][in_role], losses[in_role]), -1,
        info = paste(nm, role)
      )
    }
  }
})

test_that("zar() is positive only for pitchers with fewer losses than replacement", {
  # The player and replacement z-scores must be flipped together.
  p <- projections_47()
  p$L[p$pos_eligibility == "SP"] <- rep(c(9, 11), length.out = 80)
  r <- replacement_level(p, config_47(c("K", "L"), "L"))
  z <- zar(r)
  repl_l <- r$replacement_stats$L[r$replacement_stats$position == "SP"]
  sp <- z$player_id %in% p$player_id[p$pos_eligibility == "SP"]
  losses <- p$L[match(z$player_id, p$player_id)]
  expect_equal(sign(z$zar_L[sp]), sign(repl_l - losses[sp]))
})

test_that("adding losses to one starter lowers that starter's total", {
  p <- projections_47()
  cfg <- config_47(c("K", "L"), "L")
  sp <- p$player_id[p$pos_eligibility == "SP"]
  id <- sp[which.max(p$K[match(sp, p$player_id)])]
  worse <- p
  worse$L[worse$player_id == id] <- worse$L[worse$player_id == id] + 5

  before <- value_all_47(p, cfg)
  after <- value_all_47(worse, cfg)
  for (nm in names(before)) {
    total <- paste0("total_", sub("_split$", "", nm))
    pick <- function(x) x[[total]][x$player_id == id]
    expect_lt(pick(after[[nm]]), pick(before[[nm]]))
  }
})

test_that("replacement_level() rosters the pitchers with fewer losses", {
  p <- projections_47()
  pit <- p$pos_eligibility %in% c("SP", "RP")
  p$K[pit] <- 100
  cfg <- config_47(c("K", "L"), "L")
  for (sort_by in c("zscore", "sgp")) {
    r <- suppressMessages(suppressWarnings(replacement_level(
      p, cfg,
      sort_by = sort_by, sgp_denominators = denoms_47(cfg),
      league_history = history_47
    )))
    rostered <- attr(r, "rostered")
    for (role in c("SP", "RP")) {
      in_role <- p$pos_eligibility == role
      expect_lte(
        max(p$L[in_role & rostered]), min(p$L[in_role & !rostered])
      )
    }
  }
})

test_that("replacement_level() assigns positions with inverse batting stats", {
  # Catchers strike out less than first basemen, so with SO inverse a C|1B
  # player clears replacement by more at 1B.
  p <- projections_47()
  bat <- !p$pos_eligibility %in% c("SP", "RP")
  p$pos_eligibility[bat] <- sub("\\|.*", "", p$pos_eligibility[bat])
  p$HR[bat] <- 15
  p$SO <- NA_real_
  p$SO[bat] <- 120 + seq_len(sum(bat)) %% 5
  p$SO[p$pos_eligibility == "C"] <- 80 + seq_len(sum(p$pos_eligibility == "C")) %% 5
  id <- p$player_id[p$pos_eligibility == "C"][1]
  p$pos_eligibility[p$player_id == id] <- "C|1B"

  assigned <- function(inverse) {
    cfg <- config_47("K", inverse, batting = c("HR", "SO"))
    r <- suppressMessages(suppressWarnings(replacement_level(p, cfg)))
    attr(r, "position_assignments")[p$player_id == id]
  }
  expect_equal(unname(assigned("SO")), "1B")
  expect_equal(unname(assigned(NULL)), "C")
})

test_that("positional adjustments follow the declared inverse set", {
  repl <- data.frame(position = c("C", "1B"), HR = 10, SO = c(100, 150))
  adjust <- function(inverse, method) {
    cfg <- suppressWarnings(league_config(
      2L, c(C = 1L, `1B` = 1L), c(SP = 1L, RP = 1L),
      batting_categories = c("HR", "SO"), pitcher_categories = "K",
      inverse_categories = inverse
    ))
    compute_positional_adjustments(
      repl, cfg, method, "positional_default",
      sgp_denominators = rate_denoms(c("HR", "SO"), c(8, 50)), pass_number = 2L
    )
  }
  # 1B replacement strikes out more, so 1B is the scarcer position
  for (method in c("fvarz", "sgp")) {
    flipped <- adjust("SO", method)
    expect_gt(flipped[["1B"]], flipped[["C"]])
    expect_equal(flipped, -adjust(NULL, method))
  }
})

test_that("two-way players are judged with the declared inverse set", {
  p <- data.frame(PLAYER_ID = "x", POS_ELIGIBILITY = "1B|SP", HR = 30, L = 4)
  repl <- data.frame(position = c("1B", "SP"), HR = 10, L = 9)
  two_way <- function(inverse) {
    .compute_two_way_players(p, repl, "SP", "HR", "L", "SP", inverse)
  }
  expect_equal(two_way("L"), "x")
  expect_equal(two_way(inverse_categories()), character(0))
})

test_that("inverse_categories = NULL keeps the package defaults", {
  p <- projections_47()
  cats <- c("K", "L", "ERA", "WHIP")
  default <- value_all_47(p, config_47(cats))
  explicit <- value_all_47(p, config_47(cats, c("ERA", "WHIP")))
  for (nm in names(default)) {
    expect_equal(
      as.data.frame(default[[nm]]), as.data.frame(explicit[[nm]]),
      ignore_attr = TRUE
    )
  }

  sp <- p$pos_eligibility == "SP"
  expect_equal(default$sgp$sgp_L[sp], p$L[sp] / 3) # undeclared L is not flipped
  # ERA stays lower-is-better: the best ERA at a given IP has the best value
  p$IP[sp] <- 180
  era <- sgp_47(p, config_47(cats))$sgp_ERA[sp]
  expect_equal(stats::cor(era, p$ERA[sp]), -1)
})

test_that("a declared set replaces the default list in every function", {
  p <- projections_47()
  sp <- p$pos_eligibility == "SP"
  p$IP[sp] <- 180
  cfg <- config_47(c("K", "ERA", "WHIP"), "WHIP")
  out <- value_all_47(p, cfg)
  for (nm in names(out)) {
    x <- out[[nm]]
    prefix <- sub("_split$", "", nm)
    rows <- match(x$player_id, p$player_id)
    in_sp <- sp[rows]
    expect_gt(cor(x[[paste0(prefix, "_ERA")]][in_sp], p$ERA[rows][in_sp]), 0)
    expect_lt(cor(x[[paste0(prefix, "_WHIP")]][in_sp], p$WHIP[rows][in_sp]), 0)
  }
})

test_that("sgp() uses a custom registry's direction unless the config declares", {
  p <- projections_47()
  sp <- p$pos_eligibility == "SP"
  cats <- c("K", "ERA")
  registry <- rate_stat_formulas()
  registry$ERA$direction <- "standard"

  default <- sgp_47(p, config_47(cats))$sgp_ERA[sp]
  custom <- sgp_47(p, config_47(cats), rate_stat_formulas = registry)
  declared <- sgp_47(p, config_47(cats, "ERA"), rate_stat_formulas = registry)
  expect_equal(custom$sgp_ERA[sp], -default)
  expect_equal(declared$sgp_ERA[sp], default)
})

test_that("sgp() flips multi-component rate stats declared inverse", {
  p <- rate_projections()
  score <- function(inverse) {
    cfg <- league_config(
      8L, c(C = 1L, `1B` = 1L, SS = 1L, OF = 3L), c(SP = 5L, RP = 3L),
      batting_categories = "OPS", pitcher_categories = "K",
      inverse_categories = inverse
    )
    suppressMessages(suppressWarnings(sgp(
      p, rate_denoms(cfg$categories), rate_history(), league_config = cfg
    )))$sgp_OPS
  }
  expect_equal(score("OPS"), -score(NULL))
})
