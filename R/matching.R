# The pre-render analysis (querytest-r#31, #32, #35). Before rendering, R asks
# the bridge how the query's tables match the mock keys and how the `schemas`
# keys normalize, so it can check its inputs and explain mismatches. Python
# does the matching, so R never reimplements dialect-aware case folding.
# Everything below the bridge call is pure R, and testable with a stand-in
# for its result.

# Names in the result are normalized, as in querytest's RewritePlan.
# `mock_keys` and `schema_keys` are named by the keys as the user wrote them.
match_tables <- function(sql, mocks, schemas, dialect, call = NULL) {
  v <- bridge_call(
    "match_tables", sql, as.list(names(mocks)), as.list(names(schemas)),
    dialect,
    call = call
  )
  keys <- v$passthrough_keys
  list(
    mock_keys = stats::setNames(chr(v$mock_keys), names(mocks)),
    schema_keys = stats::setNames(chr(v$schema_keys), names(schemas)),
    mocked = chr(v$mocked),
    passthrough = chr(v$passthrough),
    unused_mocks = chr(v$unused_mocks),
    passthrough_keys = if (length(keys)) unlist(keys) else character()
  )
}

# Normalized schema keys that no mock key normalizes to, sorted.
unused_schema_keys <- function(m) {
  keys <- unname(m$schema_keys)
  sort(unique(keys[!keys %in% m$mock_keys]))
}

# For each unused schema key, the nearest mock key as the user wrote it.
schema_key_suggestions <- function(m) {
  unused <- unused_schema_keys(m)
  out <- lapply(unused, function(u) {
    near <- near_names(u, unname(m$mock_keys))
    unique(names(m$mock_keys)[match(near, m$mock_keys)])
  })
  stats::setNames(out, unused)
}

# Under `strict`, "nothing you passed may go unused" covers schemas as well
# as mocks.
check_unused_schemas <- function(m, call = NULL) {
  unused <- unused_schema_keys(m)
  if (length(unused) == 0L) {
    return(invisible(m))
  }
  near <- schema_key_suggestions(m)
  qt_abort(
    "querytest_unused_schema_error",
    paste0(
      "strict mode: `schemas` keys that matched no mock: ",
      paste(describe_suggestions(unused, near), collapse = ", "), ". ",
      "With `strict = FALSE` (or `options(querytest.strict = FALSE)`), ",
      "schemas for tables you did not mock are allowed, so one shared ",
      "schema list can be passed whole."
    ),
    call = call,
    unused = unused
  )
}

describe_suggestions <- function(names, near) {
  vapply(names, function(n) {
    s <- near[[n]]
    paste0(
      "`", n, "`",
      if (length(s)) paste0(" (did you mean ", quoted_or(s), "?)")
    )
  }, character(1), USE.NAMES = FALSE)
}

quoted_or <- function(x) paste0("`", x, "`", collapse = " or ")

# Near misses by edit distance, with a threshold that shrinks for short
# names, so a three-letter key never "matches" an unrelated three-letter
# table: up to 3 characters, none; up to 5, one edit; longer, two.
near_names <- function(x, candidates) {
  n <- nchar(x)
  max_d <- if (n <= 3L) 0L else if (n <= 5L) 1L else 2L
  if (max_d == 0L || length(candidates) == 0L) {
    return(character())
  }
  d <- utils::adist(x, candidates, ignore.case = TRUE)[1L, ]
  keep <- d <= max_d
  unique(candidates[keep][order(d[keep])])
}
