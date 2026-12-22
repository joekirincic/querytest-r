# Mock marshalling (decided in querytest-r#6) and column types
# (querytest-r#7, #107). Everything here is pure R: it turns the user's
# `mocks` and their `types` into plain lists that reticulate converts
# predictably, and raises classed conditions for anything that would
# otherwise collapse or mistype silently on the way across. No Python is
# touched, so all of it is testable without a Python environment.
#
# Payload shape, per mock:
#   list(list(name = "id", kind = "plain", values = list(1L, NULL, 3L)), ...)
# `kind` is "plain" (sent as-is), "date" or "datetime" (sent as ISO strings),
# or "int64" (sent as decimal strings); the non-plain kinds are decoded by
# inst/python/querytest_bridge.py. NA is sent as NULL -> None.

# `rows` and `types` are split_mocks()'s: each mock's data frame, and its
# `types` (NULL for none). `matched` is match_mock_types()'s: for each mock
# with types, which column each `types` name types (`applied`, column ->
# name) and the names that type none (`ignored`). Without it, names are
# matched to columns as written.
#
# Type inference (querytest-r#23): a column that `types` does not type gets
# a type from its R class when its values cannot type it (see infer_type()).
# The types sent for a mock are then keyed by its own column names: the
# user's, for the columns they type, and the inferred ones, so querytest-py
# sees one set of types per mock, and its own matching links each to the
# column of the same name. The user's types always win. A mock with no
# columns and no rows sends its `types` as written: they are its columns. A
# mock with rows and no columns has no column for `types` to type.
encode_inputs <- function(rows, types = list(), matched = NULL, call = NULL) {
  payload <- vector("list", length(rows))
  names(payload) <- names(rows)
  sent <- list()
  needs_schema <- list()
  unmatched <- list()
  no_columns <- character()
  from_types <- character()
  for (table in names(rows)) {
    df <- rows[[table]]
    given <- types[[table]]
    payload[[table]] <- encode_mock(df, table, call)
    if (ncol(df) == 0L) {
      if (length(given) && nrow(df) == 0L) {
        sent[[table]] <- given
        from_types <- c(from_types, table)
      } else if (length(given)) {
        # Rows but no columns: the rows decide the columns, and there are
        # none, so no `types` name types one, as in querytest-py.
        unmatched[[table]] <- data.frame(table = table, column = names(given))
      } else {
        no_columns <- c(no_columns, table)
      }
      next
    }

    applied <- applied_types(given, matched[[table]], names(df))
    if (length(given) && length(applied) == 0L) {
      unmatched[[table]] <- data.frame(table = table, column = names(given))
    }

    undeclared <- setdiff(names(df), names(applied))
    inferred <- vapply(df[undeclared], infer_type, character(1))
    inferred <- inferred[!is.na(inferred)]
    bare_na <- undeclared[vapply(df[undeclared], is_bare_na, logical(1))]
    if (length(bare_na)) {
      needs_schema[[table]] <- data.frame(table = table, column = bare_na)
    }

    t <- c(applied, inferred)
    # Python takes a zero-row mock's columns from its types, so they must
    # be the data frame's, in its order.
    t <- t[intersect(names(df), names(t))]
    if (length(t)) {
      sent[[table]] <- t
    }
  }

  # `types` holds what is sent for each mock that has any, keyed by its
  # column names, but not yet converted: type names are validated against
  # Python first. `needs_schema` lists the columns whose type nothing can
  # supply: entirely-NA logical columns that `types` does not type.
  # `unmatched` lists, as `table` and `column`, the `types` names of each
  # mock whose `types` typed none of its columns, and `no_columns` the mocks
  # with no columns and no `types`; both are errors for a mock the query uses
  # (check_mock_columns()). `from_types` names the mocks with no columns of
  # their own, which take them all from `types`.
  empty <- data.frame(table = character(), column = character())
  list(
    mocks = payload,
    types = sent,
    needs_schema = do.call(rbind, c(list(empty), unname(needs_schema))),
    unmatched = do.call(rbind, c(list(empty), unname(unmatched))),
    no_columns = no_columns,
    from_types = from_types
  )
}

# The user's types for the data frame's columns, keyed by column, from
# match_mock_types()'s `applied` (column -> `types` name).
applied_types <- function(given, matched, columns) {
  if (length(given) == 0L) {
    return(character())
  }
  links <- matched$applied
  if (is.null(links)) {
    common <- intersect(names(given), columns)
    links <- stats::setNames(common, common)
  }
  if (length(links) == 0L) {
    return(character())
  }
  stats::setNames(unname(given[unname(links)]), names(links))
}

# The SQL type R supplies for a column that `types` does not type, or NA when its
# values type it. One rule: a column's type comes from its values; where there
# are no values to read it from (zero rows, or entirely NA) or a value has
# no literal form (dates, date-times, integer64, NaN and +-Inf), it comes
# from the R class. A bare `NA`
# column is the exception: its class (logical) is usually not what was meant.
infer_type <- function(x) {
  if (inherits(x, "integer64")) {
    return("BIGINT")
  }
  if (inherits(x, "Date")) {
    return("DATE")
  }
  if (inherits(x, c("POSIXct", "POSIXlt"))) {
    return("TIMESTAMP")
  }
  # A double is a DOUBLE, as a Python float is in querytest-py: a bare
  # decimal literal such as 0.1 is a DECIMAL in DuckDB (and a NUMERIC in
  # Postgres), so arithmetic on it was decimal arithmetic. NaN and +-Inf have
  # no literal form at all (querytest-r#30).
  if (is.double(x) && !is.object(x) && is.null(dim(x))) {
    return("DOUBLE")
  }
  if (length(x) > 0L && (!all(value_missing(x)) || is_bare_na(x))) {
    return(NA_character_)
  }
  class_type(x)
}

class_type <- function(x) {
  if (is.factor(x)) {
    return("VARCHAR")
  }
  if (is.object(x) || !is.null(dim(x))) {
    return(NA_character_)
  }
  switch(
    typeof(x),
    logical = "BOOLEAN",
    integer = "INT",
    double = "DOUBLE",
    character = "VARCHAR",
    NA_character_
  )
}

# NA of every type, but not NaN: NaN is a value.
value_missing <- function(x) {
  if (is.double(x)) is.na(x) & !is.nan(x) else is.na(x)
}

is_bare_na <- function(x) {
  length(x) > 0L && is.logical(x) && !is.object(x) && all(is.na(x))
}

validate_mocks <- function(mocks, call = NULL) {
  if (!is.list(mocks) || is.data.frame(mocks) || is_mock_table(mocks)) {
    qt_abort(
      "querytest_invalid_mocks_error",
      paste0(
        "`mocks` must be a named list of data frames, not ",
        describe_obj(mocks), ".",
        if (is.data.frame(mocks) || is_mock_table(mocks)) {
          paste0(
            " Wrap it: `list(<table name> = ",
            if (is.data.frame(mocks)) "df" else "mock_table(...)", ")`."
          )
        }
      ),
      call = call
    )
  }
  keys <- names(mocks)
  if (length(mocks) > 0L && (is.null(keys) || anyNA(keys) || any(keys == ""))) {
    bad <- if (is.null(keys)) seq_along(mocks) else which(is.na(keys) | keys == "")
    qt_abort(
      "querytest_invalid_mocks_error",
      paste0(
        "Every element of `mocks` must be named with its table name; ",
        "unnamed element(s) at position ", paste(bad, collapse = ", "), "."
      ),
      call = call
    )
  }
  dups <- unique(keys[duplicated(keys)])
  if (length(dups) > 0L) {
    qt_abort(
      "querytest_invalid_mocks_error",
      paste0("`mocks` has duplicated table name(s): ", quoted(dups), "."),
      call = call
    )
  }
  for (table in keys) {
    df <- mocks[[table]]
    if (is_mock_table(df)) {
      df <- df$rows
    }
    if (!is.data.frame(df)) {
      qt_abort(
        "querytest_invalid_mocks_error",
        paste0(
          "Mock ", quoted(table), " must be a data frame or a ",
          "`mock_table()`, not ", describe_obj(df), "."
        ),
        call = call
      )
    }
    cols <- names(df)
    if (anyNA(cols) || any(cols == "") || anyDuplicated(cols)) {
      qt_abort(
        "querytest_mock_shape_error",
        paste0(
          "Mock ", quoted(table),
          " must have non-empty, unique column names; it has ",
          quoted(cols), "."
        ),
        call = call
      )
    }
  }
  invisible(mocks)
}

encode_mock <- function(df, table, call = NULL) {
  cols <- lapply(names(df), function(col) {
    encode_column(df[[col]], col, table, call)
  })
  unname(cols)
}

encode_column <- function(x, col, table, call = NULL) {
  if (inherits(x, "POSIXlt")) {
    x <- as.POSIXct(x)
  }

  if (inherits(x, "integer64") && is.null(dim(x))) {
    return(encode_integer64(x, col, table, call))
  }

  if (is.factor(x)) {
    kind <- "plain"
    values <- as.character(x)
  } else if (inherits(x, "Date") && is.null(dim(x))) {
    kind <- "date"
    values <- format(x, "%Y-%m-%d")
  } else if (inherits(x, "POSIXct") && is.null(dim(x))) {
    kind <- "datetime"
    values <- format_posixct(x)
  } else if (!is.object(x) && is.null(dim(x)) &&
             typeof(x) %in% c("logical", "integer", "double", "character")) {
    kind <- "plain"
    values <- x
  } else {
    qt_abort(
      "querytest_unsupported_column_error",
      paste0(
        "Mock ", quoted(table), " column ", quoted(col), " has class ",
        quoted(class(x)), ", which querytest cannot send to SQL. ",
        "Supported: logical, integer, double, character, factor, Date, ",
        "POSIXct and POSIXlt. Convert it first (e.g. `as.numeric()` or ",
        "`as.character()`) and give its type with `mock_table()` if the ",
        "type matters."
      ),
      call = call,
      column = col,
      column_class = class(x)
    )
  }

  # NA of every type becomes NULL -> None. NaN is not NA here: it is a value.
  missing <- value_missing(x)
  values <- as.list(unname(values))
  values[missing] <- list(NULL)

  list(name = col, kind = kind, values = values)
}

# integer64 (bit64) is sent as exact decimal strings, which the bridge turns
# into Python ints (querytest-r#26); its type is inferred as BIGINT. Its S3
# methods for as.character() and is.na() live in bit64, which must be
# installed for such a column to exist at all.
encode_integer64 <- function(x, col, table, call = NULL) {
  if (!has_bit64()) {
    qt_abort(
      "querytest_unsupported_column_error",
      paste0(
        "Mock ", quoted(table), " column ", quoted(col), " is an integer64 ",
        "column, which needs the bit64 package: `install.packages(\"bit64\")`."
      ),
      call = call,
      column = col,
      column_class = class(x)
    )
  }
  values <- as.list(unname(as.character(x)))
  values[is.na(x)] <- list(NULL)
  list(name = col, kind = "int64", values = values)
}

has_bit64 <- function() requireNamespace("bit64", quietly = TRUE)

# A POSIXct is an instant, and SQL sees it on the UTC clock (querytest-r#24):
# the same text on every machine, correct for TIMESTAMPTZ, and a TIMESTAMP
# mock holds the UTC wall clock, which DuckDB's R driver returns as the same
# instant. Microseconds is Python datetime's precision limit.
#
# The fraction is rounded to the nearest microsecond, where `%OS6` truncates
# (querytest-r#39): the double nearest to 21.674775 lies just below it, so
# truncation sent .674774 for about half of all values. Splitting off the
# whole seconds first keeps the subtraction exact; a fraction that rounds up
# to a full second carries.
format_posixct <- function(x) {
  if (length(x) == 0L) {
    return(character())
  }
  secs <- as.numeric(x)
  whole <- floor(secs)
  micros <- round((secs - whole) * 1e6)
  carry <- !is.na(micros) & micros >= 1e6
  whole[carry] <- whole[carry] + 1
  micros[carry] <- 0
  out <- paste0(
    format(.POSIXct(whole, tz = "UTC"), "%Y-%m-%dT%H:%M:%S"),
    sprintf(".%06.0f", micros),
    "+00:00"
  )
  out[!is.finite(secs)] <- NA_character_
  out
}

# Mock date-time columns with no time zone (querytest-r#45), as a data frame
# of `table` and `column`. A POSIXct with an empty or missing `tzone` was
# usually made from text in the machine's time zone
# (`as.POSIXct("2024-01-31 21:00:00")`), so the same fixture is a different
# instant on a machine in another zone. Only a column with a value counts: an
# empty or all-NA column is the same everywhere. A POSIXlt made without `tz`
# records the zone's name when the TZ environment variable is set, and then
# cannot be told apart from one given that zone.
tzless_datetime_columns <- function(mocks) {
  found <- lapply(names(mocks), function(table) {
    df <- mocks[[table]]
    cols <- names(df)[vapply(df, has_no_time_zone, logical(1))]
    data.frame(table = rep(table, length(cols)), column = cols)
  })
  do.call(
    rbind,
    c(list(data.frame(table = character(), column = character())), found)
  )
}

has_no_time_zone <- function(x) {
  if (!inherits(x, "POSIXt") || !is.null(dim(x)) || all(is.na(x))) {
    return(FALSE)
  }
  tz <- attr(x, "tzone")
  length(tz) == 0L || is.na(tz[[1L]]) || !nzchar(tz[[1L]])
}

# Check every type string that applies, as written, against sqlglot's type
# parser in the source dialect (querytest-r#27). `types` is encode_inputs()'s:
# for each mock, the types sent, keyed by column. `links` gives, for each
# mock, the `types` name as the user wrote it for each column it types
# (match_mock_types()'s `applied`), for messages; `from_types` names the
# mocks whose columns all come from `types`. `resolved` maps each string to TRUE when the
# parser accepts it, so parameterized and nested types (DECIMAL(18, 2),
# INT[], STRUCT<a INT>) pass and are sent unchanged, as are aliases such as
# INTEGER. An unknown name gets a near-miss suggestion from `valid` (sqlglot's
# type names), and the classes Python's SchemaTypeError maps to. Inferred
# types are always valid; a `types` entry that applies to no column is never
# sent, so never checked, as in querytest-py.
resolve_mock_types <- function(types, resolved, valid, dialect = "source",
                               links = list(), from_types = character(),
                               call = NULL) {
  for (table in names(types)) {
    t <- types[[table]]
    marker <- is_type_marker(t)
    ok <- ifelse(
      marker,
      type_marker_name(t) %in% valid,
      unname(resolved[t])
    )
    bad <- is.na(ok) | !ok
    if (any(bad)) {
      i <- which(bad)[[1L]]
      col <- names(t)[[i]]
      link <- links[[table]]
      name <- if (col %in% names(link)) link[[col]] else col
      type <- t[[i]]
      base <- if (marker[[i]]) {
        type_marker_name(type)
      } else {
        trimws(sub("[(<\\[].*$", "", type))
      }
      near <- if (nzchar(base)) suggest(toupper(base), valid) else character()
      qt_abort(
        c("querytest_schema_type_error", "querytest_invalid_schemas_error"),
        paste0(
          "Mock ", quoted(table), ", `types` column ", quoted(name), ": ",
          describe_type(type), " is not a SQL type",
          if (marker[[i]]) {
            ". Give `querytest_type()` the name of one."
          } else {
            paste0(
              " querytest can read in the ", dialect, " dialect. Give a ",
              "`querytest_type()` or a type string such as \"DECIMAL(18, 2)\"",
              if (table %in% from_types) {
                paste0(
                  ". The mock has no columns of its own, so every `types` ",
                  "entry is one of its columns."
                )
              } else {
                paste0(
                  ", or leave ", quoted(col), " out of the data frame if the ",
                  "query does not read it."
                )
              }
            )
          },
          if (length(near)) {
            paste0(" Did you mean ", quoted(near), "?")
          }
        ),
        call = call,
        table = table,
        column = name
      )
    }
  }
  types
}

suggest <- function(x, candidates, n = 3L, max_dist = 3L) {
  d <- utils::adist(x, candidates, ignore.case = TRUE)[1L, ]
  keep <- d <= max(max_dist, nchar(x) %/% 3L)
  utils::head(candidates[keep][order(d[keep])], n)
}

types_payload <- function(types) {
  if (length(types) == 0L) {
    return(NULL)
  }
  # A querytest_type() goes to the bridge as list(querytest_type = name),
  # which it turns into the enum member.
  lapply(types, function(t) {
    lapply(t, function(type) {
      if (is_type_marker(type)) list(querytest_type = type_marker_name(type)) else type
    })
  })
}

quoted <- function(x) paste0("`", x, "`", collapse = ", ")

describe_obj <- function(x) {
  if (is.null(x)) "NULL" else paste0("an object of class ", quoted(class(x)))
}
