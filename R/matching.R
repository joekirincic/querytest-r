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

# All the columns whose type nothing can supply (entirely-NA logical columns
# with no schema entry, from encode_inputs()), reported at once, but only for
# mocked tables: querytest-py never builds an unused mock's CTE, so its
# columns never need a type (querytest-r#31).
check_missing_schemas <- function(needs_schema, m, schemas, call = NULL) {
  mocked <- m$mock_keys[needs_schema$table] %in% m$mocked
  missing <- needs_schema[mocked, , drop = FALSE]
  rownames(missing) <- NULL
  if (nrow(missing) == 0L) {
    return(invisible(NULL))
  }
  n <- nrow(missing)
  qt_abort(
    "querytest_missing_schema_error",
    paste0(
      n, if (n == 1L) " mock column is" else " mock columns are",
      " entirely NA, so ", if (n == 1L) "its type" else "their type",
      " cannot be inferred:\n",
      paste0("  * ", missing$table, ".", missing$column, collapse = "\n"), "\n",
      "Either type the NA (for example `NA_character_`, `NA_integer_`, ",
      "`as.Date(NA)`),\nor add schema entries:\n",
      schemas_snippet(missing, m, schemas)
    ),
    call = call,
    missing = missing
  )
}

# A mock the query uses must have columns, and every column its schema
# names. querytest-py says so too, with its own wording, once it builds the
# mock's CTE; R says it in R terms, with a suggestion for a misspelt column
# (querytest-r#49). Mocks the query does not use are never built.
check_mock_columns <- function(encoded, mocks, m, call = NULL) {
  used <- function(tables) m$mock_keys[tables] %in% m$mocked
  empty <- encoded$no_columns[used(encoded$no_columns)]
  if (length(empty)) {
    qt_abort(
      "querytest_missing_schema_error",
      paste0(
        "Mock ", quoted(empty[[1L]]), " has no columns, so querytest cannot ",
        "tell what columns the table has. Give the data frame its columns, ",
        "even with no rows, e.g. `data.frame(id = integer(), status = ",
        "character())`."
      ),
      call = call,
      missing = data.frame(table = empty[[1L]], column = NA_character_)
    )
  }
  extra <- encoded$schema_extra[used(encoded$schema_extra$table), , drop = FALSE]
  if (nrow(extra) == 0L) {
    return(invisible(NULL))
  }
  table <- extra$table[[1L]]
  cols <- extra$column[extra$table == table]
  have <- names(mocks[[table]])
  near <- stats::setNames(lapply(cols, near_names, candidates = have), cols)
  qt_abort(
    "querytest_mock_shape_error",
    paste0(
      "`schemas` gives a type for ",
      if (length(cols) == 1L) "a column" else "columns",
      " that mock ", quoted(table), " does not have: ",
      paste(describe_suggestions(cols, near), collapse = ", "), ". ",
      "Its columns are ", quoted(have), "."
    ),
    call = call,
    table = table,
    columns = cols
  )
}

# A `schemas = list(...)` that replaces the whole argument: the user's
# entries, with the missing columns added under the key that already holds
# that table's schema, or under the mock key.
schemas_snippet <- function(missing, m, schemas) {
  if (is.null(schemas)) {
    schemas <- list()
  }
  schema_keys <- m$schema_keys
  for (table in unique(missing$table)) {
    cols <- missing$column[missing$table == table]
    keys <- names(schema_keys)[schema_keys == m$mock_keys[[table]]]
    key <- if (length(keys)) keys[[length(keys)]] else table
    schemas[[key]] <- c(schemas[[key]], stats::setNames(rep("<TYPE>", length(cols)), cols))
  }
  entries <- vapply(names(schemas), function(key) {
    s <- schemas[[key]]
    # A querytest_type() arrives as a marker (R/types.R): write it as the
    # call, in a list(), where c() would turn it into a string.
    values <- vapply(s, function(v) {
      if (inherits(v, "querytest_type")) format(v) else describe_type(v)
    }, character(1))
    listed <- is.list(s) || any(is_type_marker(as.character(unlist(s))))
    paste0(
      r_name(key), if (listed) " = list(" else " = c(",
      paste0(r_name(names(s)), " = ", values, collapse = ", "), ")"
    )
  }, character(1))
  if (length(entries) == 1L) {
    paste0("  schemas = list(", entries, ")")
  } else {
    paste0("  schemas = list(\n", paste0("    ", entries, collapse = ",\n"), "\n  )")
  }
}

r_name <- function(x) {
  ifelse(make.names(x) == x, x, paste0("`", x, "`"))
}

# For each unused mock, the passthrough tables it was probably meant for
# (querytest-r#35), as keys that would match them. Tried in order, and the
# first tier with a hit wins: (i) the same last name part (`orders` for
# `analytics.orders`); (ii) the same, ignoring case (`orders` for a quoted
# `"Orders"`); (iii) a near miss in the last name part, by edit distance
# (`ordres` for `orders`, or `ordrs` for `raw.orders`).
# Suggestions only: nothing is ever matched automatically. Unused mocks with
# no suggestion are left out.
mock_suggestions <- function(m) {
  last <- function(x) sub("^.*\\.", "", x)
  p <- m$passthrough
  out <- lapply(m$unused_mocks, function(u) {
    tiers <- list(
      p[last(p) == last(u)],
      p[tolower(last(p)) == tolower(last(u))],
      p[last(p) %in% near_names(last(u), unique(last(p)))]
    )
    hit <- Find(function(t) length(t) > 0L, tiers)
    if (is.null(hit)) {
      return(character())
    }
    keys <- m$passthrough_keys[hit]
    unname(ifelse(is.na(keys), hit, keys))
  })
  names(out) <- m$unused_mocks
  out[lengths(out) > 0L]
}

describe_mock_suggestions <- function(suggestions) {
  vapply(names(suggestions), function(u) {
    paste0(
      "mock `", u, "` matched no table; did you mean ",
      quoted_or(suggestions[[u]]), "?"
    )
  }, character(1), USE.NAMES = FALSE)
}

# R raises querytest-py's strict error itself, from the pre-render analysis,
# so it can carry the suggestions. Same class, same python_class, and the
# same first line as the Python message.
check_unused_mocks <- function(m, call = NULL) {
  unused <- m$unused_mocks
  if (length(unused) == 0L) {
    return(invisible(m))
  }
  hints <- describe_mock_suggestions(mock_suggestions(m))
  qt_abort(
    "querytest_unmocked_table_error",
    paste0(
      "strict mode: mock keys that matched no table: ",
      paste(sort(unused), collapse = ", "),
      if (length(hints)) paste0("\n", paste(hints, collapse = "\n")),
      "\nWith `strict = FALSE` (or `options(querytest.strict = FALSE)`), ",
      "unused mocks are allowed, so a shared fixture list can be passed whole."
    ),
    call = call,
    python_class = "UnmockedTableError",
    unused = unused
  )
}

# "" or each line prefixed with a newline, for appending to a message.
lines_after <- function(lines) {
  if (length(lines)) paste0("\n", lines, collapse = "") else ""
}
