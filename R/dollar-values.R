# dollar-values.R — auction prices from above-replacement valuations
#
# Exports:
#   dollar_values()  — divide the league budget in proportion to value

# Total and category columns of each valuation, by its `units` attribute.
#' @noRd
VALUATION_UNITS <- list(
  sgp = list(label = "sgp", prefix = "par"),
  zscore = list(label = "zscore", prefix = "zar"),
  budget_fraction = list(label = "pvm", prefix = "pvm")
)

#' Auction dollar values
#'
#' @description
#' Converts above-replacement valuations into auction prices by dividing the
#' league's budget in proportion to value. Several methods can be priced side
#' by side.
#'
#' @details
#' Every rostered row costs at least $1. The rest of each side's budget is
#' divided among that side's rostered rows in proportion to their positive
#' value above replacement, so prices sum to `n_teams * budget`, and rows at or
#' below replacement cost exactly $1. Rows outside the league's roster spots
#' (`rostered = FALSE`) are priced at $0.
#'
#' Hitters receive `config$budget_split` of the money. [pvm()] is the
#' exception: its category weights already state each side's share, so hitters
#' receive the sum of the batting weights in `attr(valuation, "cat_pct")`.
#'
#' In a league that scores no categories on one side, that side's rostered rows
#' cost $1 each and the other side gets the rest of the money, whatever
#' `budget_split` or [pvm()]'s weights say.
#'
#' A two-way player has a batter row and a pitcher row, each priced on its own
#' side.
#'
#' Prices are linear in value. Real auctions pay a premium for stars and less
#' near replacement, so treat the dollar levels as approximate. Where methods
#' disagree on a player, the price is uncertain.
#'
#' With `keepers`, [adjust_keeper_inflation()] also gives the price of each
#' player in the auction that remains. Category dollars always describe the
#' unadjusted price.
#'
#' @param valuation Output of [par()], [zar()], or [pvm()], or a list of them
#'   built from one [replacement_level()] result. The names of a list label the
#'   price columns; an unnamed list is labeled `A`, `B`, `C`, and so on, with a
#'   warning. A single valuation is labeled `sgp`, `zscore`, or `pvm`.
#' @param config A [league_config()] object. Its categories must be those the
#'   valuations were made with.
#' @param keepers Optional table of kept players and their salaries; see
#'   [adjust_keeper_inflation()]. Needs a `config` made with `keeper = TRUE` or
#'   a list of keeper settings.
#' @param include_cat `TRUE` to add the part of each price attributed to each
#'   category. Default `FALSE`.
#' @param pivot `TRUE` to return one row per player row and method instead of
#'   one column per method. Default `FALSE`.
#'
#' @return A tibble with the valuation's rows in the same order: the identity
#'   columns described in [valuation_output] (`player_id` through `rostered`),
#'   then
#'   \describe{
#'     \item{`dollars_<label>`}{Price under each method.}
#'     \item{`dollars_<label>_<CAT>`}{(with `include_cat = TRUE`) Part of that
#'       price attributed to the category, in proportion to the player's
#'       positive value in it. They sum to the price, except that a $1 player
#'       with no positive category gets 0 in each. `NA` for categories of the
#'       other side, and in every category for a side that scores none. These
#'       are attributions, not the price of buying a category.}
#'   }
#'   With `pivot = TRUE` the identity columns are followed by `method`,
#'   `dollars`, and `dollars_<CAT>`, ordered by method and then by row.
#'
#'   `keepers` adds the columns listed in [adjust_keeper_inflation()] at the
#'   end. In the long layout the last two are named `dollars_adj` and `surplus`.
#'
#'   Attributes: `total_budget`, `budget_split` (from `config`), `methods` (the
#'   labels), `batting_categories`, and `pitcher_categories`.
#'
#' @seealso [par()], [zar()], and [pvm()] for the valuations;
#'   [adjust_keeper_inflation()] for keeper leagues;
#'   [replacement_level()], which decides who is rostered.
#' @family valuation
#' @export
#' @examples
#' set.seed(1)
#' projections <- data.frame(
#'   player_id = 1:80,
#'   player_name = paste("Player", 1:80),
#'   pos_eligibility = rep(c("C", "OF", "SP", "RP"), each = 20),
#'   player_type = rep(c("batter", "pitcher"), each = 40),
#'   league = "AL",
#'   HR = c(rpois(40, 20), rep(NA, 40)),
#'   SB = c(rpois(40, 10), rep(NA, 40)),
#'   K = c(rep(NA, 40), rpois(40, 120)),
#'   W = c(rep(NA, 40), rpois(40, 8)),
#'   AB = c(rep(500, 40), rep(NA, 40)),
#'   IP = c(rep(NA, 40), rep(c(170, 60), each = 20))
#' )
#' cfg <- league_config(
#'   n_teams = 4,
#'   roster_slots = c(C = 1, OF = 2),
#'   pitcher_slots = c(SP = 2, RP = 1),
#'   batting_categories = c("HR", "SB"),
#'   pitcher_categories = c("K", "W")
#' )
#' repl <- replacement_level(projections, cfg)
#' prices <- dollar_values(list(z = zar(repl), pvm = pvm(repl)), cfg)
#' head(prices[order(-prices$dollars_z), ])
dollar_values <- function(
  valuation,
  config,
  keepers = NULL,
  include_cat = FALSE,
  pivot = FALSE
) {
  .check_flag(include_cat, "include_cat")
  .check_flag(pivot, "pivot")
  unnamed <- !is.data.frame(valuation) &&
    is.list(valuation) &&
    is.null(names(valuation))
  if (!is.data.frame(valuation) && !unnamed) {
    .check_method_labels(names(valuation))
  }
  .check_dollar_config(config)
  valuations <- .check_valuations(valuation, config)
  if (is.data.frame(valuation)) {
    names(valuations) <- VALUATION_UNITS[[attr(valuation, "units")]]$label
  } else if (unnamed) {
    labels <- c(LETTERS, outer(LETTERS, LETTERS, function(b, a) paste0(a, b)))
    names(valuations) <- labels[seq_along(valuations)]
    cli::cli_warn(
      c(
        "{.arg valuation} is an unnamed list; labeling its methods {.val {names(valuations)}}.",
        "i" = "Name the elements to choose the labels, e.g. {.code list(sgp = ..., pvm = ...)}."
      ),
      class = "rotostats_warning_unnamed_valuation_list"
    )
  }

  first <- valuations[[1L]]
  ident <- intersect(
    c("player_id", "player_name", "player_type", "position", "rostered"),
    names(first)
  )
  prices <- lapply(
    valuations, .price_rows,
    config = config, call = rlang::current_env()
  )
  names(prices) <- paste0("dollars_", names(valuations))
  cat_prices <- list()
  if (include_cat) {
    cat_prices <- Map(.price_categories, valuations, prices)
    cat_prices <- unlist(
      unname(Map(
        function(x, col) stats::setNames(x, paste0(col, "_", names(x))),
        cat_prices, names(prices)
      )),
      recursive = FALSE
    )
  }

  cols <- c(as.list(first)[ident], prices, cat_prices)
  if (anyDuplicated(names(cols))) {
    clash <- unique(names(cols)[duplicated(names(cols))])
    cli::cli_abort(
      c(
        "The names of {.arg valuation} give two columns the same name: {.val {clash}}.",
        "i" = "Choose different names."
      ),
      class = "rotostats_error_invalid_parameter"
    )
  }
  out <- tibble::new_tibble(lapply(cols, unname), nrow = nrow(first))
  attr(out, "total_budget") <- config$n_teams * config$budget
  attr(out, "budget_split") <- config$budget_split
  attr(out, "methods") <- names(valuations)
  attr(out, "batting_categories") <- config$batting_categories
  attr(out, "pitcher_categories") <- config$pitcher_categories

  if (!is.null(keepers)) {
    out <- adjust_keeper_inflation(out, keepers, config)
  }
  if (pivot) .pivot_dollars(out, ident, include_cat) else out
}

# ---------------------------------------------------------------------------
# Input checks
# ---------------------------------------------------------------------------

#' @noRd
.check_flag <- function(x, arg, call = rlang::caller_env()) {
  if (!checkmate::test_flag(x)) {
    cli::cli_abort(
      "{.arg {arg}} must be {.code TRUE} or {.code FALSE}, not {.obj_type_friendly {x}}.",
      class = "rotostats_error_invalid_parameter",
      call = call
    )
  }
}

#' @noRd
.check_method_labels <- function(labels, call = rlang::caller_env()) {
  if (anyNA(labels) || any(!nzchar(trimws(labels))) || anyDuplicated(labels)) {
    cli::cli_abort(
      c(
        "The names of {.arg valuation} must be unique and not blank.",
        "x" = "Names: {.val {labels}}."
      ),
      class = "rotostats_error_invalid_parameter",
      call = call
    )
  }
}

#' @noRd
.check_dollar_config <- function(config, call = rlang::caller_env()) {
  if (!inherits(config, "league_config")) {
    cli::cli_abort(
      "{.arg config} must be made by {.fn league_config}, not {.obj_type_friendly {config}}.",
      class = "rotostats_error_missing_config_field",
      call = call
    )
  }
  missing <- Filter(
    function(field) is.null(config[[field]]),
    c("budget", "n_teams", "budget_split")
  )
  if (length(missing) > 0L) {
    cli::cli_abort(
      "{.arg config} is missing {.field {missing}}.",
      class = "rotostats_error_missing_config_field",
      call = call
    )
  }
  validate_budget_split(config$budget_split)
}

# Check every valuation and return them as a list.
#
# Each check covers all elements before the next one starts, so the error
# reported does not depend on the order of the list.
#' @noRd
.check_valuations <- function(valuation, config, call = rlang::caller_env()) {
  abort <- function(message, class) {
    cli::cli_abort(
      message,
      class = paste0("rotostats_error_", class),
      call = call,
      .envir = rlang::caller_env()
    )
  }
  from <- "Pass unmodified {.fn par}, {.fn zar}, or {.fn pvm} output."

  valuations <- if (is.data.frame(valuation)) list(valuation) else valuation
  ok <- is.list(valuations) &&
    length(valuations) > 0L &&
    all(vapply(
      valuations,
      function(v) is.data.frame(v) && nrow(v) > 0L,
      logical(1L)
    ))
  if (!ok) {
    abort(
      c(
        "{.arg valuation} must be a non-empty valuation or a list of them.",
        "i" = from
      ),
      "invalid_valuation"
    )
  }

  for (v in valuations) {
    units <- attr(v, "units")
    if (!rlang::is_string(units) || !units %in% names(VALUATION_UNITS)) {
      abort(
        c(
          "The {.code units} attribute of {.arg valuation} must be one of {.val {names(VALUATION_UNITS)}}.",
          "x" = if (is.null(units)) "It is missing." else "It is {.val {units}}.",
          "i" = "Subsetting or joining can drop the attribute.",
          "i" = from
        ),
        "invalid_valuation_units"
      )
    }
  }
  for (v in valuations) {
    anchor <- attr(v, "anchor")
    if (!identical(anchor, "replacement")) {
      abort(
        c(
          "The {.code anchor} attribute of {.arg valuation} must be {.val replacement}.",
          "x" = if (is.null(anchor)) "It is missing." else "It is {.val {anchor}}.",
          "i" = "Use {.fn par} instead of {.fn sgp}, and {.fn zar} instead of {.fn zaa}."
        ),
        "invalid_anchor"
      )
    }
  }
  for (v in valuations) {
    problem <- .valuation_problem(v)
    if (!is.null(problem)) {
      abort(
        c("{.arg valuation} cannot be priced.", "x" = "{problem}", "i" = from),
        "invalid_valuation"
      )
    }
  }
  for (v in valuations) {
    for (side in c("batting_categories", "pitcher_categories")) {
      if (!setequal(attr(v, side), config[[side]])) {
        abort(
          c(
            "The {.field {side}} of {.arg valuation} and {.arg config} differ.",
            "x" = "Valuation: {.val {attr(v, side)}}.",
            "x" = "Config: {.val {config[[side]]}}."
          ),
          "category_mismatch"
        )
      }
    }
  }
  key <- function(v) {
    lapply(as.list(v)[c("player_id", "player_type", "rostered")], unname)
  }
  for (v in valuations[-1L]) {
    if (!identical(key(v), key(valuations[[1L]]))) {
      abort(
        c(
          "The valuations differ in players, row order, or {.field rostered}.",
          "i" = "Build all of them from one {.fn replacement_level} result."
        ),
        "valuation_mismatch"
      )
    }
  }
  valuations
}

# Why a valuation cannot be priced, or NULL if it can.
#' @noRd
.valuation_problem <- function(v) {
  units <- attr(v, "units")
  prefix <- VALUATION_UNITS[[units]]$prefix
  cats <- c(attr(v, "batting_categories"), attr(v, "pitcher_categories"))
  total <- paste0("total_", prefix)
  # player_name is optional in the projections, so it is not required here
  needed <- c(
    "player_id", "player_type", "position", "rostered",
    if (length(cats) > 0L) paste0(prefix, "_", unique(cats)),
    total
  )
  missing <- setdiff(needed, names(v))
  if (length(missing) > 0L) {
    return(paste("Missing columns:", paste(missing, collapse = ", ")))
  }
  if (!is.logical(v$rostered) || anyNA(v$rostered)) {
    return("Column rostered must be TRUE or FALSE in every row.")
  }
  if (!all(v$player_type %in% c("batter", "pitcher"))) {
    return("Column player_type must be \"batter\" or \"pitcher\" in every row.")
  }
  if (!is.numeric(v[[total]]) || !all(is.finite(v[[total]]))) {
    return(paste("Column", total, "must be a finite number in every row."))
  }
  if (units == "budget_fraction") {
    cat_pct <- attr(v, "cat_pct")
    if (!is.numeric(cat_pct) || !all(cats %in% names(cat_pct))) {
      return("Attribute cat_pct, the category weights, is missing or incomplete.")
    }
  }
  NULL
}

# ---------------------------------------------------------------------------
# Pricing
# ---------------------------------------------------------------------------

# Price of each row: $1 per rostered row, plus a share of the rest of its
# side's budget in proportion to positive value.
#' @noRd
.price_rows <- function(valuation, config, call = rlang::caller_env()) {
  units <- attr(valuation, "units")
  total <- valuation[[paste0("total_", VALUATION_UNITS[[units]]$prefix)]]
  split <- if (units == "budget_fraction") {
    sum(attr(valuation, "cat_pct")[attr(valuation, "batting_categories")])
  } else {
    config$budget_split
  }
  total_budget <- config$n_teams * config$budget
  scored <- c(
    batter = length(attr(valuation, "batting_categories")) > 0L,
    pitcher = length(attr(valuation, "pitcher_categories")) > 0L
  )
  sides <- list(
    batter = list(name = "hitters", budget = total_budget * split),
    pitcher = list(name = "pitchers", budget = total_budget * (1 - split))
  )
  rows <- lapply(
    stats::setNames(nm = names(sides)),
    function(side) valuation$rostered & valuation$player_type == side
  )

  # Rows of a side without categories have no value, so they cost the $1 minimum
  # and the other side gets the rest.
  for (side in names(scored)[!scored]) {
    minimum <- sum(rows[[side]])
    sides[[side]]$budget <- minimum
    sides[[setdiff(names(sides), side)]]$budget <- total_budget - minimum
  }

  for (side in names(scored)[scored]) {
    name <- sides[[side]]$name
    budget <- sides[[side]]$budget
    n <- sum(rows[[side]])
    if (budget - n <= 0) {
      cli::cli_abort(
        c(
          "The budget for {name} does not cover $1 per rostered player.",
          "x" = "Budget: ${round(budget, 2)}; rostered {name}: {n}.",
          "i" = "Raise {.field budget}, or change {.field budget_split} (for {.fn pvm}, {.arg cat_pct})."
        ),
        class = "rotostats_error_negative_allocatable_budget",
        call = call
      )
    }
  }

  dollars <- numeric(nrow(valuation))
  for (side in names(sides)) {
    i <- rows[[side]]
    if (!scored[[side]]) {
      dollars[i] <- 1
      next
    }
    val <- pmax(total[i], 0)
    if (sum(val) == 0) {
      cli::cli_abort(
        c(
          "No rostered {sides[[side]]$name} have value above replacement, so their budget cannot be divided.",
          "i" = "Check the projections and the replacement level."
        ),
        class = "rotostats_error_zero_pool",
        call = call
      )
    }
    dollars[i] <- 1 + (sides[[side]]$budget - sum(i)) * val / sum(val)
  }
  dollars
}

# Split each price over the row's own categories by positive value.
#
# Returns a list of columns named by category.
#' @noRd
.price_categories <- function(valuation, dollars) {
  units <- attr(valuation, "units")
  prefix <- VALUATION_UNITS[[units]]$prefix
  cats <- list(
    batter = attr(valuation, "batting_categories"),
    pitcher = attr(valuation, "pitcher_categories")
  )
  all_cats <- unique(unlist(cats, use.names = FALSE))
  out <- matrix(
    NA_real_, nrow(valuation), length(all_cats),
    dimnames = list(NULL, all_cats)
  )
  for (side in names(cats)) {
    i <- valuation$player_type == side
    if (length(cats[[side]]) == 0L || !any(i)) {
      next
    }
    value <- as.matrix(valuation[i, paste0(prefix, "_", cats[[side]])])
    if (units == "budget_fraction") {
      value <- sweep(value, 2L, attr(valuation, "cat_pct")[cats[[side]]], "*")
    }
    # a category the player has no value for counts as 0
    w <- pmax(value, 0, na.rm = TRUE)
    # rows with no positive category keep 0 in each
    out[i, cats[[side]]] <- dollars[i] * w / pmax(rowSums(w), .Machine$double.xmin)
  }
  lapply(stats::setNames(nm = all_cats), function(cat) unname(out[, cat]))
}

# One row per player row and method. Keeper columns, if any, come last.
#' @noRd
.pivot_dollars <- function(wide, ident, include_cat) {
  methods <- attr(wide, "methods")
  cats <- if (include_cat) {
    unique(c(
      attr(wide, "batting_categories"),
      attr(wide, "pitcher_categories")
    ))
  }
  stack <- function(cols) unlist(as.list(wide)[cols], use.names = FALSE)
  cols <- c(
    lapply(as.list(wide)[ident], rep, times = length(methods)),
    list(
      method = rep(methods, each = nrow(wide)),
      dollars = stack(paste0("dollars_", methods))
    ),
    lapply(
      stats::setNames(cats, if (include_cat) paste0("dollars_", cats)),
      function(cat) stack(paste0("dollars_", methods, "_", cat))
    )
  )
  keeper_cols <- intersect(c("is_keeper", "keeper_salary"), names(wide))
  cols <- c(cols, lapply(as.list(wide)[keeper_cols], rep, length(methods)))
  adj_cols <- paste0("dollars_", methods, "_adj")
  if (length(keeper_cols) > 0L && all(adj_cols %in% names(wide))) {
    cols$dollars_adj <- stack(adj_cols)
    cols$surplus <- stack(paste0("surplus_", methods))
  }
  out <- tibble::new_tibble(cols, nrow = nrow(wide) * length(methods))
  keep <- c(
    "total_budget", "budget_split", "methods",
    "batting_categories", "pitcher_categories"
  )
  attributes(out)[keep] <- attributes(wide)[keep]
  out
}
