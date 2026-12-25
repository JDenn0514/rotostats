# Regression tests for issue #82: prices inside the 2015 AL player names, and
# two 2015 AL prices that disagree with the roster files.

al_2015 <- function() {
  tout_wars_auctions[
    tout_wars_auctions$year == 2015 & tout_wars_auctions$league == "al",
  ]
}

picks <- function(player_name, price, team_owner = "SHANDLER") {
  tibble::tibble(
    team_owner = team_owner, position_slot = "P", player_type = "pitcher",
    player_name = player_name, price = as.integer(price), is_keeper = FALSE
  )
}

source_file <- function(...) {
  path <- test_path("..", "..", "data-raw", "sources", "tout-wars", ...)
  # data-raw/ is not in the built package, so R CMD check cannot see it.
  skip_if_not(file.exists(path), "data-raw/ not present")
  path
}

test_that("no player name in tout_wars_auctions ends with a number", {
  expect_identical(
    grep("[0-9]\\s*$", tout_wars_auctions$player_name, value = TRUE),
    character()
  )
})

test_that("2015 AL names lose the price and nothing else", {
  al <- al_2015()
  expect_equal(nrow(al), 276L)
  expect_equal(al$price[al$player_name == "Jose Abreu"], 36L)
  # Internal punctuation survives, and so does the one name without a number.
  expect_true(all(
    c("J.J. Hardy", "Wei-Yin Chen", "Darren O'Day", "Nick Swisher") %in%
      al$player_name
  ))
})

test_that("the Smoak and Uehara prices match the roster files", {
  al <- al_2015()
  price_of <- function(player, owner) {
    al$price[al$player_name == player & al$team_owner == owner]
  }
  expect_equal(price_of("Justin Smoak", "SHANDLER"), 5L)
  expect_equal(price_of("Koji Uehara", "PODHORZER"), 15L)

  totals <- tapply(al$price, al$team_owner, sum)
  expect_equal(totals[["SHANDLER"]], 260L)
  expect_equal(totals[["PODHORZER"]], 259L)
  expect_true(all(totals <= 260L))
})

test_that("the recorded corrections agree with the roster files", {
  roster_salary <- function(file, player, owner) {
    roster <- utils::read.csv(source_file("rosters", file))
    unique(roster$salary[
      sub("^\\*", "", roster$player_name) == player & roster$team == owner
    ])
  }
  expect_equal(
    roster_salary("2015-al-batters.csv", "Justin Smoak", "Ron Shandler"), 5
  )
  expect_equal(
    roster_salary("2015-al-pitchers.csv", "Koji Uehara", "Mike Podhorzer"), 15
  )
})

test_that("importing the 2015 AL file reports both disagreements", {
  path <- source_file("auctions", "2015-al.csv")
  messages <- capture_messages(
    out <- .normalize_tw_auction(path, year = 2015L, league = "al")
  )
  text <- paste(messages, collapse = " ")
  expect_match(text, "Corrected 2 prices")
  expect_match(text, "Justin Smoak, SHANDLER: name says $5, price cell says $6", fixed = TRUE)
  expect_match(text, "Koji Uehara, PODHORZER: name says $15, price cell says $13", fixed = TRUE)

  al <- al_2015()
  expect_equal(out$player_name, al$player_name)
  expect_equal(out$price, al$price)
})

test_that("a trailing number is removed only when it is the price", {
  out <- expect_silent(.fix_tw_names_and_prices(
    picks(c("Jose Abreu 36", "Player1", "Nick Swisher"), c(36, 1, 1)),
    key = "2018-al", path = "x.csv"
  ))
  expect_equal(out$player_name, c("Jose Abreu", "Player1", "Nick Swisher"))
  expect_equal(out$price, c(36L, 1L, 1L))
})

test_that("an unexplained disagreement warns and changes nothing", {
  input <- picks(c("Player A 12", "Player B 9"), c(12, 7))
  expect_warning(
    out <- .fix_tw_names_and_prices(input, key = "2018-al", path = "x.csv"),
    regexp = "Player B, SHANDLER: name says \\$9, price cell says \\$7",
    class = "rotostats_warning_auction_name_price_mismatch"
  )
  expect_equal(out$player_name, c("Player A", "Player B 9"))
  expect_equal(out$price, c(12L, 7L))
})

test_that("a correction that no longer matches the source file aborts", {
  expect_error(
    .fix_tw_names_and_prices(
      picks("Justin Smoak 5", 5), key = "2015-al", path = "x.csv"
    ),
    class = "rotostats_error_auction_price_correction"
  )
})
