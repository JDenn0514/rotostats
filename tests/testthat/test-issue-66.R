# Issue #66: get_projections("custom") names, player_type, year, and SO.
# FanGraphs is always mocked here.

fg_steamer <- function(player_type = "both", mlb_only = TRUE) {
  testthat::local_mocked_bindings(
    .fetch_projections_api = function(url) {
      side <- if (grepl("stats=bat", url)) "bat" else "pit"
      jsonlite::fromJSON(
        testthat::test_path("fixtures", paste0("projections-steamer-", side, ".json")),
        simplifyVector = FALSE
      )
    },
    .package = "rotostats"
  )
  suppressMessages(get_projections(
    "steamer", player_type = player_type, mlb_only = mlb_only
  ))
}

custom <- function(...) suppressMessages(get_projections("custom", ...))

test_that("custom data is accepted under both sets of identifier names", {
  ours <- data.frame(
    player_id = 1, player_name = "a", pos_eligibility = "C", HR = 1
  )
  fangraphs <- data.frame(playerid = 1, PlayerName = "a", minpos = "C", HR = 1)
  export <- data.frame(PlayerId = 1, Name = "a", POS = "C", HR = 1)
  lower <- data.frame(playerid = 1, name = "a", pos = "C", hr = 1)

  expected <- tibble::tibble(
    player_id = 1, player_name = "a", pos_eligibility = "C", hr = 1,
    player_type = "batter"
  )
  for (d in list(ours, fangraphs, export, lower)) {
    out <- custom(data = d)
    expect_setequal(names(out), names(expected))
    expect_identical(out[names(expected)], expected)
  }
})

test_that("either identifier alone is enough, and neither aborts", {
  for (id in c("player_id", "player_name", "playerid", "name")) {
    d <- stats::setNames(data.frame("a", "batter"), c(id, "player_type"))
    expect_equal(nrow(custom(data = d)), 1L, info = id)
  }
  expect_error(
    custom(data = data.frame(HR = 1, player_type = "batter")),
    class = "rotostats_error_invalid_custom_data"
  )
})

test_that("canonical columns win over their aliases", {
  out <- custom(data = data.frame(
    name = "alias", player_name = "canonical",
    pos = "DH", pos_eligibility = "SS/OF"
  ))
  expect_equal(out$player_name, "canonical")
  expect_equal(out$pos_eligibility, "SS|OF")
})

test_that("FanGraphs output passes through the custom path unchanged", {
  testthat::skip_if_not_installed("jsonlite")
  for (type in c("batters", "pitchers", "both")) {
    fg <- fg_steamer(type)
    expect_identical(custom(data = fg), fg, info = type)
  }
})

test_that("raw FanGraphs columns get the names FanGraphs output has", {
  testthat::skip_if_not_installed("jsonlite")
  raw <- .parse_projections_json(jsonlite::fromJSON(
    testthat::test_path("fixtures", "projections-steamer-pit.json"),
    simplifyVector = FALSE
  ))
  fg <- fg_steamer("pitchers", mlb_only = FALSE)
  out <- custom(data = raw)
  expect_setequal(names(out), names(fg))
  expect_equal(out[names(fg)], fg)

  both <- fg_steamer()
  names(both)[names(both) == "player_id"] <- "playerid"
  names(both)[names(both) == "player_name"] <- "name"
  names(both) <- toupper(names(both))
  expect_identical(custom(data = both), fg_steamer())
})

test_that("custom strikeouts and SVHD are filled on pitching rows only", {
  d <- data.frame(
    name = c("bat", "pit", "both"),
    player_type = c("batter", "pitcher", "two_way"),
    SO = c(150, 200, 180), SV = c(NA, 3, 0), HLD = c(NA, 4, 0)
  )
  out <- custom(data = d)
  expect_equal(out$so, c(150, 200, 180))
  expect_equal(out$k, c(NA, 200, 180))
  expect_equal(out$svhd, c(NA, 7, 0))

  # A supplied SVHD is kept, and batters alone gain no pitching columns.
  expect_equal(custom(data = cbind(d, SVHD = 9))$svhd, c(9, 9, 9))
  expect_false(any(c("k", "svhd") %in% names(custom(data = d[1, ]))))
})

test_that("player_type filters custom data", {
  d <- data.frame(
    name = c("a", "b", "c", "d"),
    player_type = c("batter", "pitcher", "two_way", NA)
  )
  expect_equal(custom(data = d, player_type = "batters")$player_name, c("a", "c"))
  expect_equal(custom(data = d, player_type = "pitchers")$player_name, c("b", "c"))
  expect_equal(custom(data = d)$player_name, d$name)

  # Also when the type is inferred
  inferred <- data.frame(name = c("a", "b"), pos = c("SS/OF", "SP/RP"))
  expect_equal(custom(data = inferred, player_type = "batters")$player_name, "a")
  expect_equal(custom(data = inferred, player_type = "pitchers")$player_name, "b")
})

test_that("years that do not fit an integer abort with the classed error", {
  cur <- .current_season_year()
  for (year in list(Inf, -Inf, NaN, NA_real_, 1e10, -1e10, cur + 0.5, cur + 1)) {
    expect_no_warning(expect_error(
      get_projections("steamer", year = year),
      class = "rotostats_error_unsupported_year"
    ))
  }
  expect_identical(.validate_year(as.numeric(cur)), cur)
})

test_that("SO comes from k when it is present", {
  df <- data.frame(k = 201, `k/9` = 9, ip = 200, check.names = FALSE)
  expect_equal(.derive_so(df)$so, 201)
  expect_equal(.derive_so(df["k"])$so, 201)
  expect_equal(.derive_so(df[c("k/9", "ip")])$so, 200)
  expect_equal(.derive_so(cbind(df, so = 202))$so, 202)

  # Through both public paths
  testthat::local_mocked_bindings(
    .fetch_projections_api = function(url) {
      lapply(fx_pitcher_json(1L), function(rec) c(rec, K = 201))
    },
    .package = "rotostats"
  )
  fg <- suppressMessages(
    get_projections("steamer", player_type = "pitchers", mlb_only = FALSE)
  )
  expect_equal(fg$so, 201)
  out <- custom(data = cbind(name = "a", player_type = "pitcher", df))
  expect_equal(out$so, 201)
})

test_that("custom output goes straight into replacement_level()", {
  proj <- make_projections_data(200)
  pit <- proj$pos_eligibility %in% c("SP", "RP")
  for (v in c("W", "SV")) proj[[v]][pit & is.na(proj[[v]])] <- 0
  cfg <- league_config(
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3),
    c(SP = 6, RP = 3),
    batting_categories = c("HR", "R", "RBI", "SB", "AVG"),
    pitcher_categories = c("W", "K", "SV", "ERA", "WHIP")
  )
  aliased <- proj
  names(aliased)[names(aliased) == "player_id"] <- "playerid"
  names(aliased)[names(aliased) == "player_name"] <- "name"
  level <- function(p) suppressMessages(suppressWarnings(replacement_level(p, cfg)))

  direct <- level(proj)
  expect_equal(level(custom(data = proj))$position_assignments, direct$position_assignments)
  expect_equal(level(custom(data = aliased))$position_assignments, direct$position_assignments)
})
