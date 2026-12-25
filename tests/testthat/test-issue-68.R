# Issue #68: zaa(), zar() and pvm() use replacement_level()'s rate_denominators.
# MYR and MYE are copies of AVG and ERA under names the package does not know.

projections_68 <- function() {
  p <- make_projections_data(200)
  p$PA <- round(p$AB * seq(1.05, 1.2, length.out = nrow(p)))
  p$MYR <- p$AVG
  p$MYE <- p$ERA
  p
}

level_68 <- function(batting, pitching, overrides = NULL,
                     projections = projections_68()) {
  cfg <- suppressWarnings(league_config( # custom names are "unrecognized"
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3),
    c(SP = 6, RP = 3),
    batting_categories = c("HR", batting),
    pitcher_categories = c("K", pitching),
    inverse_categories = pitching
  ))
  suppressMessages(
    replacement_level(projections, cfg, rate_denominators = overrides)
  )
}

overrides_68 <- c(MYR = "AB", MYE = "IP")

# Values and attributes with the custom names turned into the built-in ones
as_builtin_68 <- function(x) {
  swap <- function(s) {
    s <- gsub("MYR", "AVG", s, ignore.case = TRUE)
    gsub("MYE", "ERA", s, ignore.case = TRUE)
  }
  if (is.character(x)) {
    x[] <- swap(x)
  }
  if (is.list(x)) {
    x[] <- lapply(x, as_builtin_68)
  }
  if (!is.null(names(x))) {
    names(x) <- swap(names(x))
  }
  for (a in setdiff(names(attributes(x)), c("names", "row.names", "class"))) {
    attr(x, a) <- as_builtin_68(attr(x, a))
  }
  x
}

expect_same_values <- function(custom, builtin) {
  expect_equal(as_builtin_68(custom), builtin)
}

test_that("the override is stored in uppercase, and only when given", {
  r <- level_68("MYR", "MYE", c(myr = "ab", MyE = "Ip"))
  expect_identical(attr(r, "rate_denominators"), overrides_68)
  expect_null(attr(level_68("AVG", "ERA"), "rate_denominators"))
})

test_that("a custom rate identical to AVG or ERA is valued like it", {
  builtin <- level_68("AVG", "ERA")
  custom <- level_68("MYR", "MYE", overrides_68)
  for (bp in c("positional", "combined")) {
    for (pp in c("combined", "split", "none")) {
      expect_same_values(
        zaa(replacement = custom, pitcher_pool = pp, batter_pool = bp),
        zaa(replacement = builtin, pitcher_pool = pp, batter_pool = bp)
      )
      expect_same_values(
        zar(custom, include_raw = TRUE, pitcher_pool = pp, batter_pool = bp),
        zar(builtin, include_raw = TRUE, pitcher_pool = pp, batter_pool = bp)
      )
    }
  }
  for (rp in c("ip_weighted", "pool_average", "fixed_baseline")) {
    for (sub in c("clip", "negative")) {
      expect_same_values(
        pvm(custom, include_raw = TRUE, rate_pool = rp, sub_replacement = sub,
            baseline = c(MYR = 0.26, MYE = 4)),
        pvm(builtin, include_raw = TRUE, rate_pool = rp, sub_replacement = sub,
            baseline = c(AVG = 0.26, ERA = 4))
      )
    }
  }
})

test_that("a custom rate counts as a rate stat in pvm()'s fixed baseline", {
  custom <- level_68("MYR", "MYE", overrides_68)
  expect_error(
    pvm(custom, rate_pool = "fixed_baseline", baseline = c(MYE = 4)),
    class = "rotostats_error_missing_config_field"
  )
})

test_that("category weights apply to custom rates as to built-in ones", {
  builtin <- level_68("AVG", "ERA")
  custom <- level_68("MYR", "MYE", overrides_68)
  for (args in list(
    list(category_weight = c(SP = 0.8, C = 1.2)),
    list(weight_method = "linear", pitcher_pool = "split")
  )) {
    expect_same_values(
      do.call(zaa, c(list(replacement = custom), args)),
      do.call(zaa, c(list(replacement = builtin), args))
    )
    expect_same_values(
      do.call(zar, c(list(custom), args)), do.call(zar, c(list(builtin), args))
    )
  }
  expect_same_values(
    pvm(custom, cat_pct = c(HR = .2, myr = .3, K = .1, mye = .4)),
    pvm(builtin, cat_pct = c(HR = .2, AVG = .3, K = .1, ERA = .4))
  )
})

test_that("letter case of overrides, categories and columns does not matter", {
  p <- projections_68()
  names(p)[match(c("MYR", "MYE", "AB"), names(p))] <- c("MyR", "mye", "ab")
  mixed <- level_68("myR", "MyE", c(MYr = "Ab", mYe = "ip"), p)
  builtin <- level_68("AVG", "ERA")
  for (f in list(function(r) zaa(replacement = r), zar, pvm)) {
    a <- f(mixed)
    b <- f(builtin)
    values <- grep("^(zaa|zar|pvm|total)_", names(b))
    expect_equal(
      unlist(a[values], use.names = FALSE), unlist(b[values], use.names = FALSE)
    )
  }
})

test_that("players without the stat or without volume are handled alike", {
  p <- projections_68()
  top_bat <- order(-p$HR)[1:2]
  top_pit <- order(-p$K)[1:2]
  p[top_bat[1], c("AVG", "MYR")] <- NA
  p[top_pit[1], c("ERA", "MYE")] <- NA
  p$AB[top_bat[2]] <- 0
  p$IP[top_pit[2]] <- 0
  classes <- function(expr) {
    seen <- character(0L)
    value <- withCallingHandlers(expr, warning = function(w) {
      seen <<- c(seen, class(w)[1L])
      invokeRestart("muffleWarning")
    })
    list(value = value, warnings = seen)
  }
  builtin <- classes(level_68("AVG", "ERA", projections = p))$value
  custom <- classes(level_68("MYR", "MYE", overrides_68, p))$value
  for (f in list(function(r) zaa(replacement = r), zar, pvm)) {
    a <- classes(f(custom))
    b <- classes(f(builtin))
    expect_same_values(a$value, b$value)
    expect_identical(a$warnings, b$warnings)
  }
  expect_true(
    "rotostats_warning_zero_playing_time" %in% classes(zar(custom))$warnings
  )
})

test_that("an override can change a built-in stat's denominator", {
  # Same players, assignments and lines behind both: AB replaced by PA
  p <- projections_68()
  over_pa <- level_68("AVG", "ERA", c(avg = "PA"), p)
  p_swapped <- p
  p_swapped$AB <- p$PA
  swapped <- level_68("AVG", "ERA", NULL, p_swapped)
  # AB orders the pool in replacement_level(); score both on the same one
  for (a in c("position_assignments", "rostered")) {
    attr(swapped, a) <- attr(over_pa, a)
  }
  swapped$replacement_stats$AVG <- over_pa$replacement_stats$AVG
  swapped$replacement_stats$AB <- over_pa$replacement_stats$PA

  plain <- over_pa
  attr(plain, "rate_denominators") <- NULL
  for (f in list(function(r) zaa(replacement = r), zar, pvm)) {
    a <- f(over_pa)
    col <- grep("^(zaa|zar|pvm)_AVG$", names(a), value = TRUE)
    expect_equal(a[[col]], f(swapped)[[col]])
    expect_false(isTRUE(all.equal(a[[col]], f(plain)[[col]])))
  }

  # by hand: rostered batters in one pool
  z <- zaa(replacement = over_pa, batter_pool = "combined")
  proj <- attr(over_pa, "projections")
  bat <- !is.na(proj$AVG)
  pool <- bat & attr(over_pa, "rostered")
  pop_sd <- function(x) sqrt(mean((x - mean(x))^2))
  vol <- (proj$AVG - mean(proj$AVG[pool])) / pop_sd(proj$AVG[pool]) * proj$PA
  ids <- match(proj$PLAYER_ID[bat], z$player_id)
  expect_equal(z$zaa_AVG[ids], (vol / pop_sd(vol[pool]))[bat])
})

test_that("an object without a stored override uses the built-in lookup", {
  # such as one saved by an older version of the package
  old <- level_68("MYR", "MYE", overrides_68)
  attr(old, "rate_denominators") <- NULL
  z <- zaa(replacement = old, batter_pool = "combined")
  dist <- attr(z, "distribution")
  expect_named(dist$batter$MYR, c("mean", "sd")) # a counting stat: no sd_vol
  expect_named(dist$pitcher$MYE, c("mean", "sd"))
  expect_no_error(zar(old))
  expect_no_error(pvm(old))
})

test_that("replacement_from_prices() objects are still refused", {
  p <- projections_68()
  p$price <- 1
  p$year <- 2024L
  r <- suppressWarnings(suppressMessages(replacement_from_prices(
    p, 12L, c(C = 1, `1B` = 1, SS = 1, OF = 3, SP = 6, RP = 3),
    batting_categories = "AVG", pitcher_categories = "ERA"
  )))
  expect_null(attr(r, "rate_denominators"))
  for (f in list(function(r) zaa(replacement = r), zar, pvm)) {
    expect_error(f(r), class = "rotostats_error_missing_replacement_attrs")
  }
})
