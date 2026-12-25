# Issue #48: every function must read a row's side from player_type first, then
# from eligibility, and must accept "," as well as "|" between positions.

config_48 <- function() {
  league_config(
    12L, c(C = 1, `1B` = 1, `2B` = 1, `3B` = 1, SS = 1, OF = 3),
    c(SP = 6, RP = 3),
    batting_categories = c("HR", "R", "RBI", "SB", "AVG"),
    pitcher_categories = c("W", "K", "SV", "ERA", "WHIP")
  )
}

projections_48 <- function() {
  p <- make_projections_data(200)
  pit <- p$pos_eligibility %in% c("SP", "RP")
  for (v in c("W", "SV")) p[[v]][pit & is.na(p[[v]])] <- 0
  p
}

denoms_48 <- function(cfg) {
  rate_denoms(cfg$categories, c(8, 18, 18, 8, .0017, 3, 30, 7, .07, .012))
}

history_48 <- list(team_season = data.frame(
  year = rep(2023:2025, each = 12), team_id = rep(LETTERS[1:12], 3),
  HR = 250, R = 900, RBI = 900, SB = 130, AVG = .255,
  W = 85, K = 1300, SV = 60, ERA = 3.9, WHIP = 1.24, IP = 1350, AB = 6500
))

quiet_48 <- function(x) suppressWarnings(suppressMessages(x))

# Projections where one player has a batter row and a pitcher row, both listing
# "DH|SP" eligibility. `sep` is the eligibility delimiter.
two_row_player_48 <- function(sep = "|") {
  p <- projections_48()
  pitches <- p$pos_eligibility %in% c("SP", "RP")
  bat <- which.max(ifelse(pitches, NA, p$HR))
  pit <- which.max(ifelse(pitches, p$K, NA))
  p$player_type <- ifelse(pitches, "pitcher", "batter")
  p$player_id[pit] <- p$player_id[bat]
  p$pos_eligibility[c(bat, pit)] <- paste("DH", "SP", sep = sep)
  list(data = p, bat = bat, pit = pit)
}

# --- helpers -----------------------------------------------------------------

test_that(".normalize_eligibility() returns pipe-delimited positions", {
  expect_identical(
    .normalize_eligibility(c(
      "1B,OF", "1B, OF", " 1B | OF ", "1B/OF", "1B,,OF,", "SP", "", " ", NA
    )),
    c(rep("1B|OF", 5), "SP", NA, NA, NA)
  )
  expect_identical(.normalize_eligibility(factor("1B,OF")), "1B|OF")
  expect_identical(.normalize_eligibility(NA), NA_character_)
})

test_that(".player_side() reads player_type first, then eligibility", {
  df <- data.frame(
    player_type = c(
      "batter", "pitcher", "Pitcher", " BATTER ", "two_way", NA, NA, "util", NA
    ),
    pos_eligibility = c(
      "DH|SP", "OF", NA, "SP", "OF|SP", "OF,SP", "1B,OF", "RP", NA
    )
  )
  side <- c(
    "batter", "pitcher", "pitcher", "batter", "two_way",
    "pitcher", "batter", "pitcher", NA
  )
  expect_identical(.player_side(df), side)
  expect_identical(.player_side(stats::setNames(df, toupper(names(df)))), side)
  expect_identical(.player_side(df["player_type"])[1:6], c(side[1:5], NA))
  expect_identical(.player_side(df["pos_eligibility"])[1:2], c("pitcher", "batter"))
  expect_identical(.player_side(data.frame(x = 1:2)), c(NA_character_, NA))
})

test_that(".is_pitcher_row() honours player_type in any case", {
  is_pit <- function(...) .is_pitcher_row(data.frame(...))
  # missing eligibility used to mean batter whatever player_type said
  expect_true(is_pit(player_type = "pitcher", pos_eligibility = NA))
  expect_true(is_pit(player_type = "Pitcher"))
  expect_false(is_pit(player_type = "batter", pos_eligibility = "DH|SP"))
  expect_false(is_pit(pos_eligibility = NA))
  # a single two-way row goes to the side it can be rostered on
  expect_true(is_pit(player_type = "two_way", pos_eligibility = "OF|SP"))
  expect_false(is_pit(player_type = "two_way", pos_eligibility = "OF"))
  expect_false(is_pit(player_type = "two_way"))
  expect_identical(is_pit(x = 1), NA)
})

test_that(".side_eligibility() keeps the positions of the row's own side", {
  expect_identical(
    .side_eligibility(
      c("DH|SP", "DH|SP", "1B|OF", "SP", "OF", NA, NA),
      c(FALSE, TRUE, FALSE, FALSE, TRUE, FALSE, TRUE)
    ),
    c("DH", "SP", "1B|OF", "DH", "P", NA, "P")
  )
})

test_that("projections are partitioned on the same rule", {
  df <- data.frame(
    id = 1:4,
    PLAYER_TYPE = c("Batter", "two_way", NA, NA),
    POS_ELIGIBILITY = c("DH|SP", "OF|SP", "SP,RP", "1B,OF")
  )
  parts <- .partition_projections_by_side(df)
  expect_identical(parts$batter$id, c(1L, 2L, 4L))
  expect_identical(parts$pitcher$id, c(2L, 3L))
})

# --- sgp() -------------------------------------------------------------------

test_that("sgp() scores each row on the side given by player_type", {
  cfg <- league_config(
    1L, c(OF = 1), c(SP = 1),
    batting_categories = "HR", pitcher_categories = "K"
  )
  value <- function(type) {
    quiet_48(sgp(
      data.frame(
        player_id = 1:2, player_type = type,
        HR = c(30, 20), K = c(150, 200), IP = c(NA, 200), AB = c(500, NA)
      ),
      rate_denoms(c("HR", "K"), c(8, 30)),
      league_history = history_48, league_config = cfg
    ))
  }
  out <- value(c("batter", "pitcher"))
  expect_equal(out$sgp_HR, c(30 / 8, NA))
  expect_equal(out$sgp_K, c(NA, 200 / 30))
  expect_equal(out$total_sgp, c(30 / 8, 200 / 30))
  expect_identical(out$player_type, c("batter", "pitcher"))
  expect_equal(value(c("Batter", "PITCHER")), out)

  # documented: a "two_way" row is scored on both sides
  both <- value(c("batter", "two_way"))
  expect_equal(both$sgp_HR, c(30, 20) / 8)
  expect_equal(both$sgp_K, c(NA, 200 / 30))
  expect_equal(both$total_sgp[2], 20 / 8 + 200 / 30)
})

test_that("player_type outranks eligibility in sgp()", {
  x <- two_row_player_48()
  cfg <- config_48()
  out <- quiet_48(sgp(
    x$data, denoms_48(cfg), league_history = history_48, league_config = cfg
  ))
  expect_identical(out$player_type, x$data$player_type)
  expect_false(is.na(out$sgp_HR[x$bat]))
  expect_true(is.na(out$sgp_K[x$bat]))
  expect_false(is.na(out$sgp_K[x$pit]))
})

# --- delimiters --------------------------------------------------------------

test_that("comma and pipe eligibility give identical results", {
  cfg <- config_48()
  den <- denoms_48(cfg)
  value_all <- function(p) {
    quiet_48({
      r <- replacement_level(p, cfg)
      list(
        repl = r,
        repl_sgp = replacement_level(
          p, cfg,
          sort_by = "sgp", sgp_denominators = den, league_history = history_48
        ),
        zar = zar(r),
        par = par(r, den, league_history = history_48),
        pvm = pvm(r),
        zaa = zaa(p, cfg),
        zaa_split = zaa(p, cfg, pitcher_pool = "split"),
        sgp = sgp(p, den, league_history = history_48, league_config = cfg)
      )
    })
  }
  pipe <- projections_48()
  expect_true(any(grepl("|", pipe$pos_eligibility, fixed = TRUE)))
  # a pitcher eligible at both roles, too
  pipe$pos_eligibility[which(pipe$pos_eligibility == "RP")[1:3]] <- "SP|RP"
  comma <- pipe
  comma$pos_eligibility <- gsub("|", ",", pipe$pos_eligibility, fixed = TRUE)

  a <- value_all(pipe)
  b <- value_all(comma)
  expect_identical(b, a)
  expect_false(any(b$zar$total_zar == 0))
})

test_that("two-way rows are read alike with either delimiter", {
  cfg <- config_48()
  value <- function(sep) zar(replacement_level(two_row_player_48(sep)$data, cfg))
  expect_identical(value(","), value("|"))
})

test_that("replacement_from_prices() accepts comma-delimited eligibility", {
  value <- function(sep) {
    replacement_from_prices(
      data.frame(
        year = 2024L, player_name = paste("Player", 1:20), price = 1,
        pos_eligibility = rep(c(paste("1B", "OF", sep = sep), "C"), 10),
        HR = 1:20
      ),
      n_teams = 1L, roster_slots = c(C = 1L, `1B` = 1L, OF = 1L),
      batting_categories = "HR", pitcher_categories = character(0)
    )
  }
  expect_identical(value(","), value("|"))
  expect_identical(value(",")$replacement_stats$n_band_players, rep(10L, 3))
})

test_that("custom projections with comma eligibility get the right side", {
  out <- get_projections("custom", data = data.frame(
    player_name = c("a", "b"), pos_eligibility = c("SP,RP", "1B,OF")
  ))
  expect_identical(out$player_type, c("pitcher", "batter"))
})

# --- zaa() without a replacement object --------------------------------------

test_that("zaa(stats, config) uses player_type when there is no eligibility", {
  p <- projections_48()
  pitches <- p$pos_eligibility %in% c("SP", "RP")
  p$pos_eligibility <- NULL
  p$player_type <- ifelse(pitches, "Pitcher", "Batter")
  out <- quiet_48(zaa(p, config_48()))
  expect_identical(out$player_type, ifelse(pitches, "pitcher", "batter"))
  expect_identical(is.na(out$zaa_K), !pitches)
  expect_identical(is.na(out$zaa_HR), pitches)
  # each side is standardized within its own pool
  expect_equal(mean(out$zaa_K[pitches]), 0)
  expect_equal(mean(out$zaa_HR[!pitches]), 0)
})

test_that("zaa(stats, config) puts a DH|SP row on the right side", {
  x <- two_row_player_48()
  cfg <- config_48()
  typed <- quiet_48(zaa(x$data, cfg))
  expect_identical(typed$player_type, x$data$player_type)
  expect_identical(typed$position[c(x$bat, x$pit)], c("DH", "SP"))
  expect_true(is.na(typed$zaa_HR[x$pit]))
  expect_false(is.na(typed$zaa_K[x$pit]))

  # without player_type, pitching eligibility makes a pitcher, as elsewhere
  untyped <- projections_48()
  untyped$pos_eligibility[x$pit] <- "DH|SP"
  out <- quiet_48(zaa(untyped, cfg))
  expect_identical(out$player_type[x$pit], "pitcher")
  expect_identical(out$position[x$pit], "SP")
})

# --- replacement_level() -----------------------------------------------------

test_that("infer_pitcher_roles() handles a bare P without an IP column", {
  # used to fail with "replacement has length zero"
  out <- infer_pitcher_roles(
    data.frame(POS_ELIGIBILITY = c("P", "SP", "OF")),
    sp_ip_threshold = 100
  )
  expect_identical(out$role, c("RP", "SP", NA))
  expect_identical(out$swingman_flag, c(FALSE, FALSE, FALSE))
})

test_that("replacement_level() works without IP or needs it by a classed error", {
  p <- projections_48()
  p$pos_eligibility[p$pos_eligibility %in% c("SP", "RP")] <- "P"
  p$IP <- NULL
  p$role <- NULL
  expect_error(
    replacement_level(p, config_48()),
    class = "rotostats_error_missing_column"
  )
  batting_only <- league_config(
    12L, c(C = 1, `1B` = 1, OF = 3), c(SP = 1, RP = 1),
    batting_categories = c("HR", "R"), pitcher_categories = character(0)
  )
  r <- quiet_48(replacement_level(p, batting_only))
  pos <- attr(r, "position_assignments")[p$pos_eligibility == "P"]
  expect_identical(unique(unname(pos)), "RP")
})

test_that("roles follow player_type, not just eligibility", {
  p <- data.frame(
    PLAYER_TYPE = c("pitcher", "pitcher", "batter", "Pitcher"),
    POS_ELIGIBILITY = c(NA, "DH", "DH|SP", "SP,RP"),
    IP = c(180, 60, NA, 100)
  )
  out <- infer_pitcher_roles(p, sp_ip_threshold = 100)
  expect_identical(out$role, c("SP", "RP", NA, "SP"))
  expect_identical(out$swingman_flag, c(FALSE, FALSE, FALSE, TRUE))
  # an explicit role applies to pitcher rows only
  p$ROLE <- "RP"
  expect_identical(infer_pitcher_roles(p, 100)$role, c("RP", "RP", NA, "RP"))
})

test_that("both DH|SP rows of a two-way player are valued on their own side", {
  cfg <- config_48()
  x <- two_row_player_48()
  rows <- c(x$bat, x$pit)
  r <- quiet_48(replacement_level(x$data, cfg))
  # DH is not a slot in this league, so the batter row takes the OF fallback
  expect_identical(unname(attr(r, "position_assignments")[rows]), c("OF", "SP"))
  expect_true(x$data$player_id[x$bat] %in% r$two_way_players)

  # same values as when each row lists only its own side's position
  plain <- x$data
  plain$pos_eligibility[rows] <- c("DH", "SP")
  r0 <- quiet_48(replacement_level(plain, cfg))
  expect_identical(r$replacement_stats, r0$replacement_stats)
  for (value in list(
    zar, pvm,
    function(r) par(r, denoms_48(cfg), league_history = history_48)
  )) {
    out <- quiet_48(value(r))
    expect_identical(out, quiet_48(value(r0)))
    expect_identical(out$player_type[rows], c("batter", "pitcher"))
  }
})

test_that("a typed pitcher without eligibility is valued as a pitcher", {
  p <- projections_48()
  sp <- which(p$pos_eligibility == "SP" & p$IP >= 120)[1]
  p$player_type <- ifelse(p$pos_eligibility %in% c("SP", "RP"), "pitcher", "batter")
  listed <- quiet_48(zar(replacement_level(p, config_48())))
  p$pos_eligibility[sp] <- NA
  expect_identical(quiet_48(zar(replacement_level(p, config_48()))), listed)
})

test_that("ranking by SGP scores a single two_way row on one side", {
  cfg <- config_48()
  p <- projections_48()
  sp <- which(p$pos_eligibility == "SP")[1]
  p$HR[sp] <- 60
  p$pos_eligibility[sp] <- "OF|SP"
  value <- function(p) {
    quiet_48(replacement_level(
      p, cfg,
      sort_by = "sgp", sgp_denominators = denoms_48(cfg),
      league_history = history_48
    ))
  }
  untyped <- value(p)
  p$player_type <- ifelse(grepl("SP|RP", p$pos_eligibility), "pitcher", "batter")
  p$player_type[sp] <- "two_way"
  typed <- value(p)
  expect_identical(typed$replacement_stats, untyped$replacement_stats)
  expect_identical(attr(typed, "rostered"), attr(untyped, "rostered"))
})
