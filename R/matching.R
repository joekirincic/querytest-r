# The pre-render analysis (querytest-r#31, #32, #35, #107). Before rendering,
# R asks the bridge how the query's tables match the mock keys, and which
# column of each mock its `types` names type, so it can check its inputs and
# explain mismatches. Python does the matching, so R never reimplements
# dialect-aware case folding. Everything below the bridge calls is pure R,
# and testable with a stand-in for their results.

# Names in the result are normalized, as in querytest's RewritePlan.
# `mock_keys` is named by the keys as the user wrote them.
match_tables <- function(sql, mocks, dialect, call = NULL) {
  v <- bridge_call(
    "match_tables", sql, as.list(names(mocks)), dialect,
    call = call
  )
  keys <- v$passthrough_keys
  list(
    mock_keys = stats::setNames(chr(v$mock_keys), names(mocks)),
    mocked = chr(v$mocked),
    passthrough = chr(v$passthrough),
    unused_mocks = chr(v$unused_mocks),
    passthrough_keys = if (length(keys)) unlist(keys) else character()
  )
}

# For each mock with `types` (split_mocks()'s `types`), which of its data
# frame's columns each `types` name types, by querytest's own rule (the
# source dialect's identifier folding; see ?mock_table): `applied`, a
# character vector of names keyed by column, in column order, and `ignored`,
# the names that type no column. Mocks with no types get NULL.
#
# The rows decide the columns, and a data frame with no rows still has its
# own. One with neither rows nor columns takes every name as a column, which
# querytest is asked for with NULL (None in Python) for the columns; one with
# rows but no columns takes none, which is an empty list.
match_mock_types <- function(split, dialect, call = NULL) {
  out <- lapply(names(split$types), function(table) {
    given <- split$types[[table]]
    if (is.null(given)) {
      return(NULL)
    }
    df <- split$rows[[table]]
    columns <- if (nrow(df) > 0L || ncol(df) > 0L) as.list(names(df))
    v <- bridge_call(
      "match_types", table, columns, as.list(names(given)), dialect,
      call = call
    )
    applied <- v$applied
    list(
      applied = if (length(applied)) {
        stats::setNames(chr(applied), names(applied))
      } else {
        character()
      },
      ignored = chr(v$ignored)
    )
  })
  names(out) <- names(split$types)
  out
}

# A mock with no rows reaches querytest-py as its column names alone (its
# columns' types, keyed by name), and querytest-py refuses two names that are
# the same column in the source dialect, since an empty mock's columns are
# made from them. For a data frame's own columns, such as `x` and `X` on
# DuckDB, its message would be about `types` names the user never wrote, so
# R says it about the columns. With rows, the row keys are the columns and
# querytest-py emits both, so only a zero-row mock is checked.
check_zero_row_columns <- function(rows, dialect, call = NULL) {
  for (table in names(rows)) {
    df <- rows[[table]]
    if (nrow(df) > 0L || ncol(df) < 2L) {
      next
    }
    folded <- chr(bridge_call("fold_columns", as.list(names(df)), dialect, call = call))
    dup <- folded[duplicated(folded)]
    if (length(dup) == 0L) {
      next
    }
    cols <- names(df)[folded == dup[[1L]]]
    qt_abort(
      "querytest_mock_shape_error",
      paste0(
        "Mock ", quoted(table), " has no rows, and its columns ", quoted(cols),
        " are the same column in ", dialect, ", `", dup[[1L]], "`. A mock ",
        "with no rows is made from its column names alone, so it cannot have ",
        "both: keep only one of them."
      ),
      call = call,
      table = table,
      columns = cols
    )
  }
  invisible(rows)
}

# The `types` names that typed no column, for analyze(): a named list keyed
# by each mock's normalized name, as in Python's RewritePlan.ignored_types.
# Mocks with none are left out.
ignored_types <- function(matched, m) {
  out <- lapply(matched, function(x) x$ignored)
  out <- out[lengths(out) > 0L]
  names(out) <- unname(m$mock_keys[names(out)])
  out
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
# that `types` does not type, from encode_inputs()), reported at once, but
# only for mocked tables: querytest-py never builds an unused mock's CTE, so
# its columns never need a type (querytest-r#31). `matched` is
# match_mock_types()'s: a `types` name that typed no column and is spelled
# nearly like a missing column is suggested here, where it explains an
# error, and nowhere else, since a table may have both `start_at` and
# `started_at` (querytest-r#107).
check_missing_schemas <- function(needs_schema, m, matched = list(), call = NULL) {
  mocked <- m$mock_keys[needs_schema$table] %in% m$mocked
  missing <- needs_schema[mocked, , drop = FALSE]
  rownames(missing) <- NULL
  if (nrow(missing) == 0L) {
    return(invisible(NULL))
  }
  n <- nrow(missing)
  hints <- vapply(seq_len(n), function(i) {
    near <- near_names(missing$column[[i]], matched[[missing$table[[i]]]]$ignored)
    if (length(near) == 0L) {
      return("")
    }
    paste0(
      " (`types` has ", paste0("`", near, "`", collapse = " and "),
      if (length(near) == 1L) {
        ", which matches no column of the data frame; is it this column, misspelled?)"
      } else {
        ", which match no column of the data frame; is one of them this column, misspelled?)"
      }
    )
  }, character(1))
  qt_abort(
    "querytest_missing_schema_error",
    paste0(
      n, if (n == 1L) " mock column is" else " mock columns are",
      " entirely NA, so ", if (n == 1L) "its type" else "their type",
      " cannot be inferred:\n",
      paste0("  * ", missing$table, ".", missing$column, hints, collapse = "\n"), "\n",
      "Either type the NA (for example `NA_character_`, `NA_integer_`, ",
      "`as.Date(NA)`),\nor give ", if (n == 1L) "it a type" else "them types",
      " with `mock_table()`, added to any the mock already has:\n",
      types_snippet(missing)
    ),
    call = call,
    missing = missing
  )
}

# A mock the query uses must have columns, and a `types` that types none of
# them is most likely another table's types. querytest-py says so too, with
# its own wording, once it builds the mock's CTE; R says it in R terms, with
# a suggestion for a misspelt column (querytest-r#49, #107). Mocks the query
# does not use are never built.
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
        "character())`, or give them with `mock_table()`: ",
        "`mock_table(data.frame(), types = list(id = \"INT\", status = \"TEXT\"))`."
      ),
      call = call,
      missing = data.frame(table = empty[[1L]], column = NA_character_)
    )
  }
  unmatched <- encoded$unmatched[used(encoded$unmatched$table), , drop = FALSE]
  if (nrow(unmatched) == 0L) {
    return(invisible(NULL))
  }
  table <- unmatched$table[[1L]]
  cols <- unmatched$column[unmatched$table == table]
  have <- names(mocks[[table]])
  if (length(have) == 0L) {
    n <- nrow(mocks[[table]])
    qt_abort(
      "querytest_mock_shape_error",
      paste0(
        "Mock ", quoted(table), " has ", n, " row", if (n != 1L) "s",
        " but no columns, so its `types` (", quoted(cols), ") type none: ",
        "a mock takes its columns from `types` only when it has no rows. ",
        "Give the data frame its columns, or, for a mock with no rows, use ",
        "`mock_table(data.frame(), types = ...)`."
      ),
      call = call,
      table = table,
      columns = cols
    )
  }
  near <- stats::setNames(lapply(cols, near_names, candidates = have), cols)
  qt_abort(
    "querytest_mock_shape_error",
    paste0(
      "`types` of mock ", quoted(table), " names none of its columns: ",
      paste(describe_suggestions(cols, near), collapse = ", "), ". ",
      "Its columns are ", quoted(have), ". Check that these are this ",
      "table's types, and that each name is one the source dialect resolves ",
      "to the column, case included."
    ),
    call = call,
    table = table,
    columns = cols
  )
}

# The `mocks = list(...)` entries that give the missing columns a type, one
# `mock_table()` per mock.
types_snippet <- function(missing) {
  entries <- vapply(unique(missing$table), function(table) {
    cols <- missing$column[missing$table == table]
    paste0(
      r_name(table), " = mock_table(df, types = list(",
      paste0(r_name(cols), " = \"<TYPE>\"", collapse = ", "), "))"
    )
  }, character(1), USE.NAMES = FALSE)
  if (length(entries) == 1L) {
    paste0("  mocks = list(", entries, ")")
  } else {
    paste0("  mocks = list(\n", paste0("    ", entries, collapse = ",\n"), "\n  )")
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
