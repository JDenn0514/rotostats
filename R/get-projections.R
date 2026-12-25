# get-projections.R — fetch projections from FanGraphs (or accept custom data)

#' Fetch projections for a rotisserie auction league
#'
#' @description
#' Retrieves projections for the current MLB season from one of six FanGraphs
#' projection systems (Steamer, ZiPS, ATC, FanGraphs Depth Charts, THE BAT,
#' THE BAT X) or accepts a user-supplied data frame of custom projections.
#' The returned tibble is in long format: one row per player, with a
#' `player_type` column (`"batter"` / `"pitcher"`) distinguishing the two
#' groups. `svhd` is derived as `sv + hld`. Pitcher rows include an `so`
#' column: projected strikeouts (`SO` or `K`) are used when supplied;
#' otherwise it is derived as `` `k/9` * ip / 9 ``.
#'
#' @param source One of `"steamer"` (default), `"zips"`, `"atc"`,
#'   `"fangraphsdc"`, `"thebat"`, `"thebatx"`, or `"custom"`.
#' @param year Projection year. Only the current MLB season is supported.
#'   `NULL` (default) resolves to the current calendar year; passing any
#'   other value aborts.
#' @param player_type One of `"batters"`, `"pitchers"`, or `"both"` (default).
#'   Custom rows labelled `"two_way"` are kept in every case.
#' @param data Required when `source = "custom"`; a data.frame containing at
#'   minimum one of `player_name` (or `name`) or `player_id` (or `playerid`),
#'   plus one column per scored category. [`replacement_level()`] needs both,
#'   along with `pos_eligibility`. Column names are matched without regard to
#'   case and returned under the names described in Value; `pos` or `minpos`
#'   becomes `pos_eligibility`, with `/` separators changed to `|`. An
#'   optional `player_type` column must hold `"batter"`, `"pitcher"`, or
#'   `"two_way"`; without it, the type is inferred from `pos_eligibility`,
#'   then `IP`.
#' @param mlb_only Logical, default `TRUE`. When `TRUE`, rows whose `league`
#'   value is not `"AL"` or `"NL"` (including `NA`) are dropped after fetch.
#'   Ignored on the `source = "custom"` path. Set to `FALSE` to retain minor
#'   league and free-agent rows.
#'
#' @return A tibble with one row per player. For non-custom sources, the
#'   always-present columns are `player_id`, `player_name`, `team`, `league`,
#'   `pos_eligibility`, and `player_type`. Position strings use `|` as the
#'   multi-position separator (e.g. `"SS|OF"`). Pitcher rows additionally
#'   include derived `svhd` and `so`. Other stat columns are passed through
#'   from FanGraphs with column names lowercased, so each scored category is
#'   found under its own name: `` `k/9` `` for `K/9`, `` `k%` `` for
#'   `K%_BATTER` and `K%_PITCHER`. Strikeout stats are supplied under both
#'   spellings (`k` and `so` for pitchers, `` `k/9` `` and `` `so/9` ``,
#'   `` `k%` `` and `` `so%` ``), and `K/BB` is named `` `so/bb` ``. The output
#'   plugs into [`replacement_level()`] and [`sgp()`] without further
#'   reshaping. Some categories are missing from some systems (e.g. `QS` from
#'   ZiPS).
#'
#'   Custom data comes back under the same names, lowercased, with missing
#'   `svhd`, `so`, and strikeout spellings derived the same way. Pitchers
#'   supplied without a position column get `"P"`, unless batters are returned
#'   with them. Columns that are neither supplied nor derivable are not added.
#'
#' @seealso [`sgp()`], [`replacement_level()`]
#'
#' @examples
#' \dontrun{
#' # Full current-season projections, AL/NL only
#' proj <- get_projections(source = "steamer")
#'
#' # Keep minor-league rows too
#' proj_all <- get_projections(source = "steamer", mlb_only = FALSE)
#'
#' # Pitchers only
#' pit <- get_projections(source = "thebat", player_type = "pitchers")
#' }
#'
#' # Your own projections
#' get_projections(
#'   source = "custom",
#'   data = data.frame(
#'     name = c("Batter A", "Pitcher B"),
#'     playerid = c("1", "2"),
#'     pos = c("SS/OF", "SP"),
#'     HR = c(25, NA),
#'     K = c(NA, 200)
#'   )
#' )
#'
#' @export
get_projections <- function(source      = "steamer",
                            year        = NULL,
                            player_type = "both",
                            data        = NULL,
                            mlb_only    = TRUE) {
  source      <- .validate_source(source)
  player_type <- .validate_player_type(player_type)
  year        <- .validate_year(year)
  data        <- .validate_custom_data(source, data)
  mlb_only    <- .validate_mlb_only(mlb_only)

  if (source == "custom") {
    return(tibble::as_tibble(.prepare_custom_projections(data, player_type)))
  }

  tibble::as_tibble(
    .fetch_and_assemble_projections(source, player_type, mlb_only)
  )
}
