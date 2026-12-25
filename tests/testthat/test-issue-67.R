# Regression tests for issue #67: Tout Wars owner spellings, fractional prices,
# "$" handling and 0 IP pitcher rows.

# One entry per owner or partnership in tout_wars_auctions. If this fails after
# new data is added, add the new spelling to `.tw_owner_aliases` or
# `.tw_owner_token_aliases`, or add the new owner here.
auction_owners <- c(
  "ADLER", "ADLER/HERTZ", "ALBRIGHT", "ANDERSON", "ANDRES", "BEHRENS",
  "BENDER", "BERRY", "BLESSING", "BLOOMFIELD", "CARTER", "CARTY",
  "CHAMBERLAIN", "CHU", "CIELY", "COCKCROFT", "COHEN/ENGEL", "COLLETTE",
  "COLTON/WOLF", "DAVITT", "DE LEONARDIS", "DENNIS", "DIFINO", "ENGEL",
  "ERICKSON", "FELDMAN", "FLOWERS", "GARDNER", "GIANELLA", "GONOS",
  "GRAHAM", "GUILFOYLE", "HALTERMAN", "HEANEY", "HERSHEY", "HERTZ",
  "KAHN", "KALTENBACH", "KARABELL", "KIRBY", "KREUTZER", "LEIBOWITZ",
  "LISS", "MACK", "MAHSEREJIAN", "MASON", "MCCAFFREY", "MCLEOD",
  "MELCHIOR", "MELNICK", "MICHAELS", "MINNIX", "MISH", "MOYER",
  "PETERSON", "PIANOWSKI", "PISAPIA", "PODHORZER", "POLLACK",
  "PRIOR/WILDERMAN", "RABE", "RATHBURN", "RAVITZ", "SAMULSKI", "SAYRE",
  "SCHECHTER", "SCHWARTZ", "SEDLER", "SHANDLER", "SHEEHAN", "SHORT",
  "SIANO", "SIMIONE", "SINGMAN", "STAMPFL", "STEINHORN", "SWANAY",
  "TARTER", "THORNE", "TRACHTMAN", "TUMA", "VANRIPER", "WALTON",
  "WILDERMAN", "WINICK", "ZIMMERMAN", "ZINKIE", "ZOLA"
)

# Owners that appear only in tout_wars_team_season, and only in
# tout_wars_auctions.
season_only_owners <- c("ANDERSON/CARTER", "GRECO/MELNICK", "GREY")
auction_only_owners <- c(
  "ADLER/HERTZ", "COHEN/ENGEL", "DE LEONARDIS", "SHORT", "TARTER", "WINICK"
)

test_that("each owner in tout_wars_auctions has one spelling", {
  expect_setequal(unique(tout_wars_auctions$team_owner), auction_owners)
})

test_that("tout_wars_team_season uses the same owner spellings", {
  expect_setequal(
    unique(tout_wars_team_season$team_id),
    c(setdiff(auction_owners, auction_only_owners), season_only_owners)
  )
})

test_that("merging spellings never merges two teams of one league-year", {
  teams <- unique(tout_wars_auctions[c("year", "league", "team_owner")])
  n_teams <- dplyr::count(teams, .data$year, .data$league)
  expected <- ifelse(n_teams$league == "mixed", 15L, 12L)
  expected[n_teams$year == 2012 & n_teams$league == "nl"] <- 13L
  expect_equal(n_teams$n, expected)
})

test_that("the owner variants named in the issue collapse", {
  canon <- function(x) vapply(x, .canonicalize_tw_owner, "", USE.NAMES = FALSE)
  colton_wolf <- c(
    "COLTON/WOLF", "COLTON WOLF", "COLTON AND THE WOLFMAN",
    "COLTON AND WOLF", "GLENN COLTON/RICK WOLF", "Rick Wolf/Glenn Colton",
    "Wolf and Colton", "Rick/Glenn"
  )
  expect_identical(unique(canon(colton_wolf)), "COLTON/WOLF")
  expect_identical(unique(canon(c("SHECHTER", "Larry Schechter"))), "SCHECHTER")
  expect_identical(unique(canon(c("CARDNER", "Steve Gardner"))), "GARDNER")
  expect_identical(unique(canon(c("MIKE CARTER X", "Mike Carter"))), "CARTER")
  expect_identical(unique(canon(c("PODHORZER", "Mike  Podhorzer"))), "PODHORZER")
  expect_identical(unique(canon(c("Derek Van Riper", "VAN RIPER"))), "VANRIPER")
})

test_that("aliases apply inside partnerships, which stay separate teams", {
  expect_identical(.canonicalize_tw_owner("Scott Wilderman/Tim Prior"), "PRIOR/WILDERMAN")
  expect_identical(.canonicalize_tw_owner("Lenny Melnick & Paul Greco"), "GRECO/MELNICK")
  expect_identical(.canonicalize_tw_owner("Doug Anderson - Mike Carter"), "ANDERSON/CARTER")
})

test_that("an unknown full name is not shortened by a last-word rule", {
  expect_identical(.canonicalize_tw_owner("Pat Podhorzer"), "PAT PODHORZER")
})

test_that("alias tables are well formed", {
  for (tbl in list(.tw_owner_aliases, .tw_owner_token_aliases)) {
    expect_identical(names(tbl), toupper(names(tbl)))
    expect_false(anyDuplicated(names(tbl)) > 0)
    # Canonical spellings map to themselves.
    values <- unique(unname(tbl))
    expect_identical(
      vapply(values, .canonicalize_tw_owner, "", USE.NAMES = FALSE), values
    )
  }
})

# One small file per parser layout, two rows (C and P/SP) of three teams, with
# `price` as the first team's catcher price.
parser_cases <- list(
  standard = function(path, price) {
    writeLines(c(
      ",O1,,O2,,O3,",
      ",Left to Spend,0,Left to Spend,0,Left to Spend,0",
      ",Players Needed,0,Players Needed,0,Players Needed,0",
      ",Max Bid,1,Max Bid,1,Max Bid,1",
      paste0("C,A1,", price, ",A2,11,A3,12"),
      "P,B1,20,B2,21,B3,22"
    ), path)
    .parse_tw_auction_standard(path, expected_teams = 3L)
  },
  `2012_mixed` = function(path, price) {
    writeLines(c(
      ",,,,,,,",
      ",,O1,,O2,,O3,",
      ",,Left to Spend,0,Left to Spend,0,Left to Spend,0",
      ",,Players Needed,0,Players Needed,0,Players Needed,0",
      ",,Max Bid,1,Max Bid,1,Max Bid,1",
      paste0(",C,A1,", price, ",A2,11,A3,12"),
      ",P,B1,20,B2,21,B3,22"
    ), path)
    .parse_tw_auction_2012_mixed(path, expected_teams = 3L)
  },
  `2012_alnl` = function(path, price) {
    writeLines(c(
      "O1,,O2,,O3,,,",
      ",,Left to Spend,0,Left to Spend,0,Left to Spend,0",
      ",,Players Needed,0,Players Needed,0,Players Needed,0",
      ",,Max Bid,1,Max Bid,1,Max Bid,1",
      paste0(",C,A1,", price, ",A2,11,A3,12"),
      ",P,B1,20,B2,21,B3,22"
    ), path)
    .parse_tw_auction_2012_alnl(path, expected_teams = 3L)
  },
  `2021_al` = function(path, price) {
    writeLines(c(
      ",,O1,,O2,,O3,",
      paste0(",C,A1,", price, ",A2,11,A3,12"),
      ",P,B1,20,B2,21,B3,22"
    ), path)
    .parse_tw_auction_2021_al(path, expected_teams = 3L)
  }
)

for (parser in names(parser_cases)) {
  test_that(paste("fractional prices abort in the", parser, "parser"), {
    tf <- withr::local_tempfile(fileext = ".csv")
    for (price in c("9.5", "$9.5", "0.99")) {
      expect_error(
        parser_cases[[parser]](tf, price),
        class = "rotostats_error_auction_price"
      )
    }
  })

  test_that(paste("a leading $ is stripped in the", parser, "parser"), {
    tf <- withr::local_tempfile(fileext = ".csv")
    plain <- parser_cases[[parser]](tf, "9")
    expect_identical(plain$price[plain$player_name == "A1"], 9L)
    expect_identical(parser_cases[[parser]](tf, "$9"), plain)
  })
}

test_that(".parse_tw_price accepts whole dollars and rejects the rest", {
  expect_identical(
    .parse_tw_price(c("0", " 9 ", "$10", "$ 11", "12.0"), "x.csv"),
    c(0L, 9L, 10L, 11L, 12L)
  )
  for (bad in list("-1", "$-1", "$$1", "$", "", NA_character_, "abc", "1e3", "99999999999")) {
    expect_error(
      .parse_tw_price(c("1", bad), "x.csv"),
      class = "rotostats_error_auction_price"
    )
  }
})

test_that("a pitcher with 0 IP keeps the walks; a position player does not", {
  pit <- tibble::tibble(
    year = 2014L, league = "al", team = "Owner1",
    position = c("P", "P", "CI"),
    ip   = c(200, 0, 0),
    bb   = c(50L, 3L, 42L),
    era  = c(3.60, 0, 0),
    whip = c(1.20, 0, 0)
  )
  out <- .aggregate_team_pitching(pit)
  expect_equal(out$ip, 200)
  expect_equal(out$bb_pit, 53L)
  expect_equal(out$er_eq, 80L)
  # Hits come from the first pitcher only: 200 * 1.20 - 50. The unknown hits of
  # the 0 IP pitcher count as 0, not as minus 3.
  expect_equal(out$h_pit_eq, 190L)
})

test_that("2015 AL SHANDLER totals $260, after the issue #82 correction", {
  # The source sheet has Justin Smoak at $6, for $261 and -1 left to spend. The
  # roster file and the number in his name cell both say $5.
  shandler <- tout_wars_auctions$year == 2015 & tout_wars_auctions$league == "al" &
    tout_wars_auctions$team_owner == "SHANDLER"
  expect_equal(sum(tout_wars_auctions$price[shandler]), 260L)
})
