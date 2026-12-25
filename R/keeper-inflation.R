# keeper-inflation.R — auction prices once keepers are off the board
#
# Exports:
#   adjust_keeper_inflation()  — reprice open players for the money that is left

#' Adjust auction prices for keepers
#'
#' @description
#' Players kept below market value leave more money to chase everyone else,
#' which raises the other players' prices. This function marks the keepers and
#' reprices the open players for the auction that remains.
#' [dollar_values()] calls it when given `keepers`.
#'
#' @details
#' Every open rostered player still costs at least $1. For each method, the
#' part of their prices above $1 is multiplied by one factor, chosen so that
#' the open players' prices and all keeper salaries together sum to the league
#' budget. The factor is above 1 when keepers are paid less than they are worth.
#'
#' The sides of a two-way player are kept separately. Keeping one leaves the
#' other in the auction; keeping both takes two rows of `keepers`, each with its
#' own salary.
#'
#' Salaries of keepers who are not rostered, or who are not in `dollars` at
#' all, count against the budget too. The number of priced players is not
#' reduced to make room for them; about one extra player near $1 stays priced
#' for each.
#'
#' @param dollars Wide output of [dollar_values()], made without `pivot`.
#' @param keepers Data frame with one row per kept player: `player_id`, the
#'   salary column named by `config$keeper$salary_col` (default `salary`), and
#'   optionally `player_type`, `"batter"` or `"pitcher"`. `player_type` is
#'   required for a player with a row on each side.
#' @param config The [league_config()] object behind `dollars`, made with
#'   `keeper = TRUE` or a list of keeper settings. The budget is taken from
#'   `dollars`.
#'
#' @return `dollars` with these columns added. With
#'   `config$keeper$method = "none"` only the first two are.
#'   \describe{
#'     \item{`is_keeper`}{`TRUE` for kept rows.}
#'     \item{`keeper_salary`}{Contract price of keepers; `NA` for others.}
#'     \item{`dollars_<label>_adj`}{Price in the auction that remains. Equal to
#'       `dollars_<label>` for keepers and 0 for other unrostered rows.}
#'     \item{`surplus_<label>`}{`dollars_<label>` minus the salary for keepers;
#'       `NA` for others.}
#'   }
#'
#' @seealso [league_config()] for the keeper settings.
#' @family valuation
#' @export
#' @examples
#' \dontrun{
#' cfg <- league_config(..., keeper = TRUE)
#' keepers <- data.frame(
#'   player_id = c("19755", "19755", "25764"),
#'   player_type = c("batter", "pitcher", "batter"),
#'   salary = c(30, 12, 18)
#' )
#' dollar_values(par(repl, denoms, league_history = hist), cfg, keepers)
#' }
adjust_keeper_inflation <- function(dollars, keepers, config) {
  .check_dollar_config(config)
  if (is.null(config$keeper) || isFALSE(config$keeper)) {
    cli::cli_abort(
      c(
        "{.arg keepers} needs a {.arg config} with keeper settings.",
        "i" = "Use {.code league_config(keeper = TRUE)}."
      ),
      class = "rotostats_error_keeper_config_missing"
    )
  }
  methods <- .check_wide_dollars(dollars)
  salary_col <- config$keeper$salary_col
  row <- .match_keepers(keepers, dollars, salary_col)
  salary <- keepers[[salary_col]]

  kept <- !is.na(row)
  is_keeper <- seq_len(nrow(dollars)) %in% row
  keeper_salary <- rep(NA_real_, nrow(dollars))
  keeper_salary[row[kept]] <- salary[kept]
  dollars$is_keeper <- is_keeper
  dollars$keeper_salary <- keeper_salary
  if (config$keeper$method == "none") {
    return(dollars)
  }

  open <- dollars$rostered & !is_keeper
  total_budget <- attr(dollars, "total_budget")
  # money above the $1 minimum of every open player
  open_cap <- total_budget - sum(salary) - sum(open)
  if (open_cap <= 0) {
    cli::cli_abort(
      c(
        "Keeper salaries leave too little money for the open players.",
        "x" = "Budget: ${total_budget}; salaries: ${sum(salary)}; open players at $1 each: {sum(open)}."
      ),
      class = "rotostats_error_negative_allocatable_budget"
    )
  }

  prices <- lapply(stats::setNames(nm = methods), function(m) {
    dollars[[paste0("dollars_", m)]]
  })
  excess <- vapply(prices, function(d) sum(d[open] - 1), numeric(1L))
  # allow for rounding error in prices that are $1 in principle
  if (any(excess <= 1e-8)) {
    cli::cli_abort(
      c(
        "No open player is priced above $1, so the remaining money cannot be divided.",
        "x" = "Method{?s}: {.val {methods[excess <= 1e-8]}}."
      ),
      class = "rotostats_error_zero_pool"
    )
  }
  mult <- open_cap / excess
  # keepers paid exactly their price give 1 up to rounding error
  low <- mult < 1 - 1e-8
  if (any(low)) {
    cli::cli_warn(
      c(
        "Keepers cost more than they are worth, so open players' prices fall.",
        "i" = "Prices above $1 are multiplied by {paste0(round(mult[low], 3), ' (', methods[low], ')')}."
      ),
      class = "rotostats_warning_negative_inflation"
    )
  }

  for (m in methods) {
    adj <- prices[[m]]
    adj[open] <- 1 + (adj[open] - 1) * mult[[m]]
    dollars[[paste0("dollars_", m, "_adj")]] <- adj
  }
  for (m in methods) {
    dollars[[paste0("surplus_", m)]] <- prices[[m]] - keeper_salary
  }
  dollars
}

# Check that `dollars` is wide dollar_values() output; return its methods.
#' @noRd
.check_wide_dollars <- function(dollars, call = rlang::caller_env()) {
  methods <- attr(dollars, "methods")
  needed <- c("player_id", "player_type", "rostered", paste0("dollars_", methods))
  ok <- is.data.frame(dollars) &&
    length(methods) > 0L &&
    is.numeric(attr(dollars, "total_budget")) &&
    all(needed %in% names(dollars))
  if (!ok) {
    cli::cli_abort(
      c(
        "{.arg dollars} must be wide {.fn dollar_values} output.",
        "i" = "Make it without {.code pivot = TRUE}; to get a long table, pass {.arg keepers} to {.fn dollar_values}."
      ),
      class = "rotostats_error_invalid_valuation",
      call = call
    )
  }
  if (any(paste0(methods, "_adj") %in% methods)) {
    cli::cli_abort(
      c(
        "Two methods would share a column of adjusted prices.",
        "i" = "Rename the method that ends in {.val _adj}."
      ),
      class = "rotostats_error_invalid_parameter",
      call = call
    )
  }
  methods
}

# Check `keepers` and find the row of `dollars` each one keeps.
#
# Returns row numbers aligned with `keepers`; NA for players without a row.
#' @noRd
.match_keepers <- function(
  keepers,
  dollars,
  salary_col,
  call = rlang::caller_env()
) {
  missing <- setdiff(c("player_id", salary_col), names(keepers))
  if (!is.data.frame(keepers) || length(missing) > 0L) {
    cli::cli_abort(
      c(
        "{.arg keepers} must be a data frame with columns {.field player_id} and {.field {salary_col}}.",
        "x" = if (is.data.frame(keepers)) "Missing: {.field {missing}}."
      ),
      class = "rotostats_error_missing_keeper_columns",
      call = call
    )
  }

  invalid <- function(...) {
    cli::cli_abort(
      c(...),
      class = "rotostats_error_invalid_parameter",
      call = call,
      .envir = rlang::caller_env()
    )
  }
  # numeric IDs such as 600000 must not become "6e+05"
  id_text <- function(id) {
    if (is.numeric(id)) {
      id <- format(id, scientific = FALSE, trim = TRUE, digits = 15)
    }
    as.character(id)
  }
  id <- id_text(keepers$player_id)
  type <- if ("player_type" %in% names(keepers)) {
    as.character(keepers$player_type)
  } else {
    rep(NA_character_, nrow(keepers))
  }
  salary <- keepers[[salary_col]]
  bad_salary <- if (is.numeric(salary)) {
    !is.finite(salary) | salary < 0
  } else {
    rep(TRUE, nrow(keepers))
  }
  if (any(bad_salary)) {
    invalid(
      "Every keeper needs a salary of $0 or more.",
      "x" = "Missing, negative, or not a number for {.val {id[bad_salary]}}."
    )
  }
  if (!all(type %in% c("batter", "pitcher", NA))) {
    invalid(
      "{.field player_type} in {.arg keepers} must be {.val batter} or {.val pitcher}."
    )
  }

  ids <- id_text(dollars$player_id)
  unclear <- is.na(type) & id %in% ids[duplicated(ids)]
  if (any(unclear)) {
    who <- unique(id[unclear])
    if ("player_name" %in% names(dollars)) {
      who <- paste0(dollars$player_name[match(who, ids)], " (", who, ")")
    }
    cli::cli_abort(
      c(
        "{.arg keepers} must say which side of a two-way player is kept.",
        "x" = "No {.field player_type} for {.val {who}}.",
        "i" = "Use {.val batter} or {.val pitcher}; to keep both sides, give each its own row."
      ),
      class = "rotostats_error_missing_keeper_columns",
      call = call
    )
  }

  row <- ifelse(
    is.na(type),
    match(id, ids),
    match(paste(id, type), paste(ids, dollars$player_type))
  )
  label <- ifelse(is.na(type), id, paste0(id, " (", type, ")"))
  repeated <- duplicated(ifelse(is.na(row), label, row))
  if (any(repeated)) {
    invalid(
      "{.arg keepers} lists the same player and side twice.",
      "x" = "Repeated: {.val {unique(label[repeated])}}."
    )
  }
  if (anyNA(row)) {
    cli::cli_warn(
      c(
        "{sum(is.na(row))} keeper{?s} not found among the priced players: {.val {label[is.na(row)]}}.",
        "i" = "Their salaries still count against the budget."
      ),
      class = "rotostats_warning_keeper_player_not_found",
      call = call
    )
  }
  row
}
