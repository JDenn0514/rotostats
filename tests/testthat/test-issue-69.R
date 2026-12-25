# plans/error-messages.md lists every condition class the code raises, and only
# those. Both come from the source tree, so there is nothing to compare when the
# tests run on a built package.

registry_path <- test_path("..", "..", "plans", "error-messages.md")

# Classes in the tables of plans/error-messages.md, as a list by section.
registered_classes <- function() {
  lines <- readLines(registry_path, encoding = "UTF-8", warn = FALSE)
  section <- cumsum(startsWith(lines, "## "))
  sections <- split(lines, section)[-1L]
  names(sections) <- sub("^## ", "", vapply(sections, `[[`, character(1L), 1L))
  lapply(sections, function(x) {
    row <- "^\\| `(rotostats_[a-z0-9_]+)` \\|.*"
    unique(sub(row, "\\1", grep(row, x, value = TRUE)))
  })
}

# Classes raised in one expression: every string that is a class name, except in
# inherits(), which only looks at a condition. A helper that builds the name with
# paste0("rotostats_error_", class) is called abort() here, and takes the end of
# the name as its second argument.
raised_classes <- function(expr) {
  strings <- character(0L)
  endings <- character(0L)
  walk <- function(e) {
    if (is.character(e)) {
      strings <<- c(strings, e)
    } else if (is.call(e) && !identical(e[[1L]], quote(inherits))) {
      if (identical(e[[1L]], quote(abort)) && length(e) > 2L &&
            is.character(e[[3L]])) {
        endings <<- c(endings, e[[3L]])
      }
      for (part in as.list(e)) if (!missing(part)) walk(part)
    } else if (is.expression(e) || is.pairlist(e)) {
      for (part in as.list(e)) if (!missing(part)) walk(part)
    }
  }
  walk(expr)
  prefix <- grep("^rotostats_(error|warning)_$", strings, value = TRUE)
  c(
    grep("^rotostats_(error|warning|info)_[a-z0-9_]*[a-z0-9]$", strings, value = TRUE),
    if (length(prefix) > 0L) paste0(prefix, endings)
  )
}

test_that("plans/error-messages.md matches the classes raised in the code", {
  skip_if_not(file.exists(registry_path), "plans/ is not part of the package")

  files <- unlist(lapply(c("R", "data-raw"), function(dir) {
    list.files(test_path("..", "..", dir), "\\.R$", full.names = TRUE)
  }))
  exprs <- unlist(lapply(files, parse, keep.source = FALSE), recursive = FALSE)
  raised <- unique(unlist(lapply(exprs, raised_classes)))

  listed <- registered_classes()
  current <- unlist(listed[c("Errors", "Warnings", "Messages")], use.names = FALSE)

  expect_identical(setdiff(raised, current), character(0L))
  expect_identical(setdiff(current, raised), character(0L))
  # a planned class must move to one of the other tables once it is raised
  expect_identical(intersect(listed$Planned, raised), character(0L))

  # guards against a search that finds nothing, or misses the built names
  expect_gt(length(raised), 100L)
  expect_true("rotostats_error_valuation_mismatch" %in% raised)
})
