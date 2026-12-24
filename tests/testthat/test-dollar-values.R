ident_cols <- c("player_id", "player_name", "player_type", "position", "rostered")

dollar_attrs <- c(
  "total_budget", "budget_split", "methods",
  "batting_categories", "pitcher_categories"
)

# ---------------------------------------------------------------------------
# Prices
# ---------------------------------------------------------------------------

test_that("prices match a hand calculation", {
  # Hitters: $12 - 3 = $9 over values 6 and 2 (c is negative)
  # Pitchers: $8 - 2 = $6 over values 3 and 1; z is not rostered
  res <- dollar_values(hand_example(), hand_config(), include_cat = TRUE)
  expect_equal(res$dollars_sgp, c(7.75, 3.25, 1, 0, 5.5, 2.5, 0))
  expect_equal(
    res$dollars_sgp_HR,
    c(7.75 * 4 / 6, 3.25, 0, 0, NA, NA, NA)
  )
  expect_equal(res$dollars_sgp_SB, c(7.75 * 2 / 6, 0, 0, 0, NA, NA, NA))
  expect_equal(res$dollars_sgp_K, c(NA, NA, NA, NA, 5.5, 2.5, 0))
})

test_that("every method spends the budget, side by side", {
  x <- dollar_inputs()
  res <- dollar_values(x$valuations, x$cfg)
  bat <- res$player_type == "batter"
  expect_named(res, c(ident_cols, paste0("dollars_", names(x$valuations))))
  expect_equal(res$player_id, x$valuations$sgp$player_id)

  for (m in names(x$valuations)) {
    d <- res[[paste0("dollars_", m)]]
    expect_equal(sum(d), 8 * 260, info = m)
    expect_equal(sum(d[bat]), 8 * 260 * 0.65, info = m)
    expect_true(all(d[res$rostered] >= 1), info = m)
    expect_true(all(d[!res$rostered] == 0), info = m)

    v <- x$valuations[[m]]
    total <- v[[grep("^total_", names(v))]]
    expect_true(any(total[res$rostered] <= 0) || m != "pvm_neg")
    expect_true(all(d[res$rostered & total <= 0] == 1), info = m)
    for (side in list(bat, !bat)) {
      i <- which(side & res$rostered)
      i <- i[order(total[i])]
      expect_true(all(diff(d[i]) >= 0), info = m)
    }
  }
})

test_that("PVM follows its own category weights, not budget_split", {
  x <- dollar_inputs()
  cats <- unlist(dollar_cats, use.names = FALSE)
  weights <- stats::setNames(c(0.3, 0.1, 0.5, 0.1), cats)
  v <- suppressWarnings(list(
    custom = pvm(x$repl, cat_pct = weights),
    equal = pvm(x$repl, cat_pct = "equal")
  ))
  res <- dollar_values(v, x$cfg, include_cat = TRUE)
  bat <- res$player_type == "batter"
  expect_equal(sum(res$dollars_custom[bat]), 8 * 260 * 0.4)
  expect_equal(sum(res$dollars_equal[bat]), 8 * 260 * 0.5)
  expect_equal(sum(res$dollars_custom), 8 * 260)
  expect_equal(attr(res, "budget_split"), 0.65)

  # weights enter the attribution too
  i <- which.max(res$dollars_custom * bat)
  w <- c(v$custom$pvm_HR[i] * 0.3, v$custom[["pvm_K%_BATTER"]][i] * 0.1)
  expect_equal(
    c(res$dollars_custom_HR[i], res[["dollars_custom_K%_BATTER"]][i]),
    res$dollars_custom[i] * w / sum(w)
  )
})

test_that("a two-way player's rows are priced separately", {
  x <- dollar_inputs()
  res <- dollar_values(x$valuations, x$cfg)
  rows <- which(res$player_id == "b1")
  expect_equal(res$player_type[rows], c("batter", "pitcher"))
  expect_true(all(res$rostered[rows]))

  # renaming one side changes no price
  other <- lapply(x$valuations, function(v) {
    v$player_id[rows[2]] <- "someone else"
    v
  })
  cols <- paste0("dollars_", names(x$valuations))
  expect_equal(dollar_values(other, x$cfg)[cols], res[cols], ignore_attr = TRUE)
  for (m in names(x$valuations)) {
    v <- x$valuations[[m]]
    total <- pmax(v[[grep("^total_", names(v))]], 0)
    for (r in rows) {
      side <- v$rostered & v$player_type == v$player_type[r]
      share <- if (v$player_type[r] == "batter") 0.65 else 0.35
      expect_equal(
        res[[paste0("dollars_", m)]][r],
        1 + (8 * 260 * share - sum(side)) * total[r] / sum(total[side]),
        info = m
      )
    }
  }
})

test_that("raw columns do not affect prices", {
  x <- dollar_inputs()
  raw <- dollar_inputs(include_raw = TRUE)
  expect_true("sgp_HR" %in% names(raw$valuations$sgp))
  expect_equal(
    dollar_values(raw$valuations, x$cfg, include_cat = TRUE),
    dollar_values(x$valuations, x$cfg, include_cat = TRUE)
  )
})

# ---------------------------------------------------------------------------
# Categories and layouts
# ---------------------------------------------------------------------------

test_that("category dollars sum to the price", {
  x <- dollar_inputs()
  res <- dollar_values(x$valuations, x$cfg, include_cat = TRUE)
  bat <- res$player_type == "batter"
  cats <- unlist(dollar_cats, use.names = FALSE)
  for (m in names(x$valuations)) {
    d <- res[[paste0("dollars_", m)]]
    by_cat <- as.matrix(res[paste0("dollars_", m, "_", cats)])
    expect_true(all(is.na(by_cat[bat, 3:4])), info = m)
    expect_true(all(is.na(by_cat[!bat, 1:2])), info = m)
    expect_false(anyNA(by_cat[bat, 1:2]), info = m)
    expect_false(anyNA(by_cat[!bat, 3:4]), info = m)
    expect_true(all(by_cat >= 0, na.rm = TRUE), info = m)

    total <- rowSums(by_cat, na.rm = TRUE)
    v <- x$valuations[[m]]
    prefix <- sub("^total_", "", grep("^total_", names(v), value = TRUE))
    value <- as.matrix(v[paste0(prefix, "_", cats)])
    earned <- rowSums(value > 0, na.rm = TRUE) > 0
    expect_equal(total[earned], d[earned], info = m)
    expect_true(all(total[!earned] == 0), info = m)
    expect_true(all(d[!earned & res$rostered] == 1), info = m)
  }
})

test_that("a missing category value earns nothing", {
  v <- hand_example()
  v$par_SB[1] <- NA
  res <- dollar_values(v, hand_config(), include_cat = TRUE)
  expect_equal(res$dollars_sgp_HR[1], res$dollars_sgp[1])
  expect_equal(res$dollars_sgp_SB[1], 0)
})

test_that("the long layout holds the numbers of the wide one", {
  x <- dollar_inputs()
  methods <- names(x$valuations)
  cats <- unlist(dollar_cats, use.names = FALSE)
  for (include_cat in c(FALSE, TRUE)) {
    wide <- dollar_values(x$valuations, x$cfg, include_cat = include_cat)
    long <- dollar_values(
      x$valuations, x$cfg, include_cat = include_cat, pivot = TRUE
    )
    suffix <- if (include_cat) c("", paste0("_", cats)) else ""
    expect_s3_class(long, "tbl_df")
    expect_named(long, c(
      ident_cols, "method", "dollars",
      if (include_cat) paste0("dollars_", cats)
    ))
    expect_equal(long$method, rep(methods, each = nrow(wide)))
    for (m in methods) {
      part <- long[long$method == m, ]
      expect_equal(part[ident_cols], wide[ident_cols], ignore_attr = TRUE)
      for (s in suffix) {
        expect_equal(
          part[[paste0("dollars", s)]], wide[[paste0("dollars_", m, s)]],
          info = paste(m, s)
        )
      }
    }
    expect_equal(attributes(long)[dollar_attrs], attributes(wide)[dollar_attrs])
  }
})

test_that("a single valuation uses its default label in both layouts", {
  x <- dollar_inputs()
  for (m in c("sgp", "zscore", "pvm")) {
    wide <- dollar_values(x$valuations[[m]], x$cfg)
    expect_named(wide, c(ident_cols, paste0("dollars_", m)))
    long <- dollar_values(x$valuations[[m]], x$cfg, pivot = TRUE)
    expect_equal(unique(long$method), m)
    expect_equal(long$dollars, wide[[paste0("dollars_", m)]])
  }
  expect_equal(attributes(wide)[dollar_attrs], list(
    total_budget = 8L * 260L, budget_split = 0.65, methods = "pvm",
    batting_categories = dollar_cats$bat, pitcher_categories = dollar_cats$pit
  ))
})

# ---------------------------------------------------------------------------
# Errors and warnings
# ---------------------------------------------------------------------------

expect_abort <- function(expr, class) {
  expect_error(expr, class = paste0("rotostats_error_", class))
}

test_that("an unnamed list is labeled A, B, C with a warning", {
  v <- hand_example()
  expect_warning(
    res <- dollar_values(list(v, v, v), hand_config()),
    class = "rotostats_warning_unnamed_valuation_list"
  )
  expect_equal(attr(res, "methods"), c("A", "B", "C"))
  expect_equal(res$dollars_C, res$dollars_A)
})

test_that("flags and list names are checked", {
  v <- hand_example()
  cfg <- hand_config()
  for (bad in list(1, NA, "TRUE", c(TRUE, FALSE), NULL)) {
    expect_abort(dollar_values(v, cfg, include_cat = bad), "invalid_parameter")
    expect_abort(dollar_values(v, cfg, pivot = bad), "invalid_parameter")
  }
  expect_abort(dollar_values(list(a = v, v), cfg), "invalid_parameter")
  expect_abort(dollar_values(list(a = v, a = v), cfg), "invalid_parameter")
  # two labels that would share a column
  expect_abort(
    dollar_values(list(a = v, a_HR = v), cfg, include_cat = TRUE),
    "invalid_parameter"
  )
})

test_that("config is checked", {
  v <- hand_example()
  expect_abort(dollar_values(v, list(budget = 10)), "missing_config_field")
  for (field in c("budget", "n_teams", "budget_split")) {
    cfg <- hand_config()
    cfg[[field]] <- NULL
    expect_abort(dollar_values(v, cfg), "missing_config_field")
  }
  for (bad in list(0, 1, 1.2, NA_real_)) {
    cfg <- hand_config()
    cfg$budget_split <- bad
    expect_abort(dollar_values(v, cfg), "invalid_budget_split")
  }
})

test_that("valuations are checked", {
  v <- hand_example()
  cfg <- hand_config()
  for (bad in list(NULL, list(), 5, list(a = v, b = 5), v[0, ])) {
    expect_abort(dollar_values(bad, cfg), "invalid_valuation")
  }

  bad <- v
  attr(bad, "units") <- NULL
  expect_abort(dollar_values(bad, cfg), "invalid_valuation_units")
  attr(bad, "units") <- "wins"
  expect_abort(dollar_values(list(a = v, b = bad), cfg), "invalid_valuation_units")

  for (col in c("player_id", "rostered", "par_SB", "total_par")) {
    bad <- v
    bad[[col]] <- NULL
    expect_abort(dollar_values(bad, cfg), "invalid_valuation")
  }
  bad <- v
  bad$rostered[1] <- NA
  expect_abort(dollar_values(bad, cfg), "invalid_valuation")
  bad <- v
  bad$total_par[1] <- NA
  expect_abort(dollar_values(bad, cfg), "invalid_valuation")
  bad <- v
  bad$player_type[1] <- "two_way"
  expect_abort(dollar_values(bad, cfg), "invalid_valuation")
})

test_that("pvm() output needs its category weights", {
  x <- dollar_inputs()
  bad <- x$valuations$pvm
  attr(bad, "cat_pct") <- NULL
  expect_abort(dollar_values(bad, x$cfg), "invalid_valuation")
})

test_that("sgp() and zaa() output is rejected by its anchor", {
  x <- dollar_inputs()
  expect_abort(dollar_values(zaa(replacement = x$repl), x$cfg), "invalid_anchor")
  bad <- x$valuations$sgp
  attr(bad, "anchor") <- "none"
  expect_abort(dollar_values(bad, x$cfg), "invalid_anchor")
})

test_that("categories must match the config", {
  cfg <- league_config(
    n_teams = 2L, budget = 10L, roster_slots = c(OF = 2L),
    pitcher_slots = c(SP = 1L),
    batting_categories = c("HR", "RBI"), pitcher_categories = "K"
  )
  expect_abort(dollar_values(hand_example(), cfg), "category_mismatch")
})

test_that("valuations in a list must describe the same players", {
  v <- hand_example()
  cfg <- hand_config()
  flipped <- v
  flipped$rostered[1] <- FALSE
  renamed <- v
  renamed$player_id[1] <- "q"
  for (bad in list(v[7:1, ], v[-1, ], flipped, renamed)) {
    expect_abort(dollar_values(list(a = v, b = bad), cfg), "valuation_mismatch")
  }
})

test_that("each side must be able to pay $1 per player", {
  v <- hand_example()
  # hitters get $3 for 3 players; then pitchers get $2 for 2
  expect_abort(
    dollar_values(v, hand_config(budget_split = 0.15)),
    "negative_allocatable_budget"
  )
  expect_abort(
    dollar_values(v, hand_config(budget_split = 0.9)),
    "negative_allocatable_budget"
  )
})

test_that("a side without value cannot be priced", {
  for (cols in list(1:3, 5:6)) {
    v <- hand_example()
    v$total_par[cols] <- -1
    expect_abort(dollar_values(v, hand_config()), "zero_pool")
  }
})
