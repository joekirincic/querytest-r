# Pure-R marshalling tests: no Python needed. Decisions from querytest-r#6.

test_that("NA of every type becomes NULL, and NaN stays a value", {
  expect_equal(enc(c(1L, NA))$values, list(1L, NULL))
  expect_equal(enc(c("a", NA))$values, list("a", NULL))
  expect_equal(enc(c(TRUE, NA))$values, list(TRUE, NULL))
  expect_equal(enc(c(1.5, NA))$values, list(1.5, NULL))
  expect_equal(enc(c(NaN, NA))$values, list(NaN, NULL))
})

test_that("integer and double are sent faithfully, never coerced", {
  expect_type(enc(c(1, 2))$values[[1]], "double")
  expect_type(enc(c(1L, 2L))$values[[1]], "integer")
})

test_that("NaN and Inf are sent as values in a DOUBLE column", {
  expect_equal(enc(c(1.5, NaN, Inf, -Inf))$values, list(1.5, NaN, Inf, -Inf))
  expect_equal(infer_type(c(1.5, NaN)), "DOUBLE")
  expect_equal(infer_type(c(-Inf, NA)), "DOUBLE")
  expect_equal(infer_type(NaN), "DOUBLE")
  expect_equal(infer_type(c(1.5, NA)), "DOUBLE")
})

test_that("factors are sent as their labels", {
  out <- enc(factor(c("b", "a"), levels = c("a", "b")))
  expect_equal(out$kind, "plain")
  expect_equal(out$values, list("b", "a"))
})

test_that("Dates are tagged and sent as ISO strings", {
  out <- enc(as.Date(c("2024-01-31", NA)))
  expect_equal(out$kind, "date")
  expect_equal(out$values, list("2024-01-31", NULL))
})

test_that("POSIXct is sent as an instant on the UTC clock", {
  x <- as.POSIXct("2024-01-01 12:00:00", tz = "America/New_York")
  out <- enc(x)
  expect_equal(out$kind, "datetime")
  expect_equal(out$values[[1]], "2024-01-01T17:00:00.000000+00:00")

  utc <- as.POSIXct("2024-07-01 08:30:00.25", tz = "UTC")
  expect_equal(enc(utc)$values[[1]], "2024-07-01T08:30:00.250000+00:00")
})

test_that("POSIXct microseconds are rounded, not truncated (#39)", {
  # The double nearest to .674775 lies just below it; truncating gave .674774.
  x <- as.POSIXct("2015-01-20 22:26:21.674775", tz = "UTC")
  expect_equal(enc(x)$values[[1]], "2015-01-20T22:26:21.674775+00:00")

  # Random six-digit fractions, on both sides of 1970, keep their digits.
  set.seed(39)
  n <- 2000
  stamp <- sprintf(
    "%04d-%02d-%02dT%02d:%02d:%02d.%06d",
    sample(1905:2090, n, TRUE), sample(1:12, n, TRUE), sample(1:28, n, TRUE),
    sample(0:23, n, TRUE), sample(0:59, n, TRUE), sample(0:59, n, TRUE),
    sample(0:999999, n, TRUE)
  )
  x <- as.POSIXct(stamp, tz = "UTC", format = "%Y-%m-%dT%H:%M:%OS")
  expect_equal(unlist(enc(x)$values), paste0(stamp, "+00:00"))
})

test_that("rounding a POSIXct carries into the next second, and NA stays NULL", {
  x <- as.POSIXct("2024-12-31 23:59:59", tz = "UTC") + c(0.9999996, 0.9999994, NA)
  expect_equal(
    enc(x)$values,
    list("2025-01-01T00:00:00.000000+00:00", "2024-12-31T23:59:59.999999+00:00", NULL)
  )
  expect_equal(enc(as.POSIXct(character(), tz = "UTC"))$values, list())
})

test_that("a tz-less POSIXct renders the same on every machine", {
  x <- withr::with_timezone("Asia/Tokyo", as.POSIXct("2024-03-05 09:15:00"))
  tokyo <- withr::with_timezone("Asia/Tokyo", enc(x)$values[[1]])
  la <- withr::with_timezone("America/Los_Angeles", enc(x)$values[[1]])
  expect_equal(tokyo, "2024-03-05T00:15:00.000000+00:00")
  expect_equal(la, tokyo)
})

test_that("POSIXlt is treated as POSIXct", {
  x <- as.POSIXlt("2024-01-01 12:00:00", tz = "UTC")
  expect_equal(enc(x)$kind, "datetime")
})

test_that("column classes outside the allowlist are rejected", {
  expect_error(enc(I(list(1, 2))), class = "querytest_unsupported_column_error")
  expect_error(enc(as.difftime(3, units = "mins")), class = "querytest_unsupported_column_error")
  expect_error(enc(complex(real = 1, imaginary = 1)), class = "querytest_unsupported_column_error")
  expect_error(enc(as.raw(1)), class = "querytest_unsupported_column_error")
})

test_that("mocks must be a uniquely named list of data frames", {
  df <- data.frame(x = 1L)
  expect_error(validate_mocks(df), class = "querytest_invalid_mocks_error")
  expect_error(validate_mocks(NULL), class = "querytest_invalid_mocks_error")
  expect_error(validate_mocks(list(df)), class = "querytest_invalid_mocks_error")
  expect_error(validate_mocks(list(a = df, df)), class = "querytest_invalid_mocks_error")
  # jarl-ignore duplicated_arguments: the duplicate name is what is tested
  expect_error(validate_mocks(list(a = df, a = df)), class = "querytest_invalid_mocks_error")
  expect_error(validate_mocks(list(a = list(x = 1))), class = "querytest_invalid_mocks_error")
  expect_silent(validate_mocks(list()))
  expect_silent(validate_mocks(list(a = df, b = df)))
})

test_that("mock column names must be non-empty and unique", {
  # jarl-ignore duplicated_arguments: the duplicate name is what is tested
  dup <- data.frame(x = 1L, x = 2L, check.names = FALSE)
  expect_error(validate_mocks(list(a = dup)), class = "querytest_mock_shape_error")
})

test_that("tibble-like data frames are accepted", {
  df <- structure(data.frame(x = 1L), class = c("tbl_df", "tbl", "data.frame"))
  expect_silent(validate_mocks(list(a = df)))
})

test_that("types come from the R class only where values cannot supply them", {
  # Classes whose values have no literal form, at any row count.
  expect_equal(infer_type(as.Date(c("2024-01-01", NA))), "DATE")
  expect_equal(infer_type(as.POSIXct("2024-01-01", tz = "UTC")), "TIMESTAMP")
  expect_equal(infer_type(as.POSIXlt("2024-01-01", tz = "UTC")), "TIMESTAMP")
  # Zero rows: every supported class.
  expect_equal(infer_type(integer()), "INT")
  expect_equal(infer_type(double()), "DOUBLE")
  expect_equal(infer_type(character()), "VARCHAR")
  expect_equal(infer_type(factor(character())), "VARCHAR")
  expect_equal(infer_type(logical()), "BOOLEAN")
  expect_equal(infer_type(as.Date(character())), "DATE")
  # Entirely NA, with a typed NA.
  expect_equal(infer_type(c(NA_integer_, NA)), "INT")
  expect_equal(infer_type(NA_real_), "DOUBLE")
  expect_equal(infer_type(NA_character_), "VARCHAR")
  expect_equal(infer_type(factor(NA)), "VARCHAR")
  # A double is a DOUBLE, with values or without (as a Python float is).
  expect_equal(infer_type(1.5), "DOUBLE")
  expect_equal(infer_type(c(1, 2)), "DOUBLE")
  # Values type the column: no inference.
  expect_equal(infer_type(c(1L, NA)), NA_character_)
  expect_equal(infer_type("a"), NA_character_)
  expect_equal(infer_type(TRUE), NA_character_)
  # A bare NA is the one case left to a type given with mock_table().
  expect_equal(infer_type(c(NA, NA)), NA_character_)
  expect_true(is_bare_na(c(NA, NA)))
  expect_false(is_bare_na(logical()))
  expect_false(is_bare_na(NA_integer_))
})

# encode_inputs() on `mocks` as the user writes them. With no `matched`,
# `types` names match columns as written.
encode <- function(mocks, matched = NULL) {
  split <- split_mocks(mocks)
  encode_inputs(split$rows, split$types, matched)
}

test_that("inferred types fill the types sent without overriding the user's", {
  df <- data.frame(d = as.Date("2024-01-01"), x = 1L, s = as.Date("2024-01-01"))
  out <- encode(list(e = df))
  expect_equal(out$types, list(e = c(d = "DATE", s = "DATE")))
  out <- encode(list(e = mock_table(df, types = list(s = "VARCHAR"))))
  expect_equal(out$types, list(e = c(d = "DATE", s = "VARCHAR")))
  expect_equal(encode(list(e = data.frame(x = 1L)))$types, list())
})

test_that("the user's types are sent keyed by the column they type", {
  # As match_mock_types() reports for Snowflake, where AMOUNT is amount.
  mocks <- list(orders = mock_table(
    data.frame(amount = "1.5", d = as.Date("2024-01-01")),
    types = list(AMOUNT = "DECIMAL(12, 2)", status = "TEXT")
  ))
  matched <- list(orders = list(applied = c(amount = "AMOUNT"), ignored = "status"))
  out <- encode(mocks, matched)
  expect_equal(out$types, list(orders = c(amount = "DECIMAL(12, 2)", d = "DATE")))
  expect_equal(nrow(out$unmatched), 0L)
})

test_that("types that type no column are reported, and the columns inferred", {
  mocks <- list(
    t = mock_table(data.frame(a = 1L, b = as.Date("2024-01-01")), types = list(x = "INT", y = "TEXT")),
    u = mock_table(data.frame(a = 1L), types = list(a = "BIGINT", z = "TEXT"))
  )
  out <- encode(mocks)
  expect_equal(out$unmatched, data.frame(table = "t", column = c("x", "y")))
  expect_equal(out$types, list(t = c(b = "DATE"), u = c(a = "BIGINT")))
})

test_that("a zero-row mock needs no types, and types for some columns are fine", {
  df <- data.frame(id = integer(), n = character(), d = as.Date(character()))
  expect_equal(
    encode(list(e = df))$types$e,
    c(id = "INT", n = "VARCHAR", d = "DATE")
  )
  out <- encode(list(e = mock_table(df, types = list(d = "timestamp", id = "bigint"))))
  expect_equal(out$types$e, c(id = "bigint", n = "VARCHAR", d = "timestamp"))
  expect_length(out$mocks$e[[1]]$values, 0)
})

test_that("a zero-row mock keeps its own columns, in its own order", {
  mocks <- list(
    e = mock_table(data.frame(id = integer(), n = character()), types = list(n = "text", x = "INT", id = "int")),
    f = data.frame(a = 1L)
  )
  out <- encode(mocks)
  # `x` is not a column of the data frame: it is ignored, not added.
  expect_equal(out$types$e, c(id = "int", n = "text"))
  expect_length(out$mocks$e[[1]]$values, 0)
  expect_equal(out$mocks$f[[1]]$values, list(1L))
  expect_equal(out$from_types, character())
})

test_that("a mock with no columns takes them all from its types, as written", {
  out <- encode(list(
    e = mock_table(data.frame(), types = list(id = "INT", Placed = querytest_type("DATE"))),
    f = data.frame()
  ))
  expect_equal(out$types$e, c(id = "INT", Placed = as_type_marker(querytest_type("DATE"))))
  expect_equal(out$mocks$e, list())
  expect_equal(out$from_types, "e")
  expect_equal(out$no_columns, "f")
  expect_equal(nrow(out$unmatched), 0L)
})

test_that("bare-NA columns that types do not type are reported, by table", {
  mocks <- list(
    u = mock_table(data.frame(a = NA, b = NA, c = NA_character_), types = list(b = "INT")),
    v = data.frame(x = NA)
  )
  out <- encode(mocks)
  expect_equal(out$needs_schema, data.frame(table = c("u", "v"), column = c("a", "x")))
  expect_equal(nrow(encode(list(t = data.frame(x = 1L)))$needs_schema), 0L)
})

test_that("types are checked by the parser and sent as written", {
  types <- list(t = c(a = "integer", b = "DECIMAL(18, 4)", c = "INT[]"))
  resolved <- c(integer = TRUE, "DECIMAL(18, 4)" = TRUE, "INT[]" = TRUE)
  expect_equal(resolve_mock_types(types, resolved, c("INT", "DECIMAL")), types)

  err <- expect_error(
    resolve_mock_types(list(t = c(a = "INTEGR")), c(INTEGR = FALSE), c("INT", "TEXT")),
    "Did you mean `INT`",
    class = "querytest_schema_type_error"
  )
  expect_s3_class(err, "querytest_invalid_schemas_error")
  expect_equal(err$table, "t")
  expect_equal(err$column, "a")
  expect_error(
    resolve_mock_types(list(t = c(a = "decimla(18,2)")), c("decimla(18,2)" = FALSE), "DECIMAL"),
    "Did you mean `DECIMAL`",
    class = "querytest_invalid_schemas_error"
  )
})

test_that("a type error names the types entry as the user wrote it", {
  err <- expect_error(
    resolve_mock_types(
      list(orders = c(amount = "NUMBR")), c(NUMBR = FALSE), "NUMERIC", "snowflake",
      links = list(orders = c(amount = "AMOUNT"))
    ),
    class = "querytest_schema_type_error"
  )
  expect_equal(err$column, "AMOUNT")
  expect_equal(
    conditionMessage(err),
    paste0(
      "Mock `orders`, `types` column `AMOUNT`: \"NUMBR\" is not a SQL type ",
      "querytest can read in the snowflake dialect. Give a `querytest_type()` ",
      "or a type string such as \"DECIMAL(18, 2)\", or leave `amount` out of ",
      "the data frame if the query does not read it. Did you mean `NUMERIC`?"
    )
  )
  # With no columns of its own, every entry is a column.
  err <- expect_error(
    resolve_mock_types(list(e = c(x = "NUMBR")), c(NUMBR = FALSE), "NUMERIC", "duckdb",
                       from_types = "e"),
    class = "querytest_schema_type_error"
  )
  expect_match(conditionMessage(err), "The mock has no columns of its own", fixed = TRUE)
})

test_that("integer64 is sent exactly, as decimal strings, and types as BIGINT", {
  skip_if_not_installed("bit64")
  x <- bit64::as.integer64(c("9007199254740993", NA, "-5"))
  out <- enc(x)
  expect_equal(out$kind, "int64")
  expect_equal(out$values, list("9007199254740993", NULL, "-5"))
  expect_equal(infer_type(x), "BIGINT")
  expect_equal(infer_type(bit64::as.integer64(1)), "BIGINT")
  expect_equal(infer_type(bit64::integer64()), "BIGINT")
})

test_that("integer64 without bit64 is a classed error", {
  local_mocked_bindings(has_bit64 = function() FALSE)
  expect_error(
    enc(structure(1, class = "integer64")),
    "bit64",
    class = "querytest_unsupported_column_error"
  )
})
