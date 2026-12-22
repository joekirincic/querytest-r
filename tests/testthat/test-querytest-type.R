# querytest_type(): a SQL type named without a dialect or parameters, the R
# form of Python's QueryTestType members (querytest-r#57).

test_that("querytest_type() names one type, in any case", {
  x <- querytest_type("date")
  expect_s3_class(x, "querytest_type")
  expect_equal(unclass(x), "DATE")
  expect_equal(format(querytest_type(" TIMESTAMP_NS ")), "querytest_type(\"TIMESTAMP_NS\")")
  expect_output(print(x), "querytest_type(\"DATE\")", fixed = TRUE)
})

test_that("querytest_type() takes one bare type name", {
  for (bad in list(NA_character_, "", c("DATE", "INT"), 1, NULL)) {
    err <- expect_error(querytest_type(bad), class = "querytest_invalid_argument_error")
    expect_equal(err$argument, "name")
  }
  # Parameters belong in a type string.
  expect_error(
    querytest_type("DECIMAL(18, 2)"),
    "Write a type with parameters as a string in `types`, such as \"DECIMAL(18, 2)\"",
    fixed = TRUE,
    class = "querytest_invalid_argument_error"
  )
  expect_error(querytest_type("INT[]"), class = "querytest_invalid_argument_error")
})

test_that("c() refuses to turn a querytest_type() into a string", {
  expect_error(
    c(placed = querytest_type("DATE"), id = "INT"),
    "Put it in a `list()`",
    fixed = TRUE,
    class = "querytest_invalid_schemas_error"
  )
})

test_that("types may mix type strings and querytest_type()s", {
  split <- split_mocks(list(t = mock_table(data.frame(id = 1L), types = list(id = "INT", placed = querytest_type("DATE")))))
  s <- split$types
  expect_equal(names(s$t), c("id", "placed"))
  expect_equal(s$t[["id"]], "INT")
  expect_true(is_type_marker(s$t[["placed"]]))
  expect_equal(type_marker_name(s$t[["placed"]]), "DATE")
  expect_equal(
    types_payload(s),
    list(t = list(id = "INT", placed = list(querytest_type = "DATE")))
  )
  # A bare querytest_type() names no column.
  expect_error(
    mock_table(data.frame(id = 1L), types = querytest_type("DATE")),
    "must be a named `list()`",
    fixed = TRUE,
    class = "querytest_invalid_schemas_error"
  )
})

test_that("a querytest_type() name is checked against the type names", {
  s <- split_mocks(list(t = mock_table(data.frame(a = 1L, b = 1L), types = list(a = querytest_type("INT"), b = "integer"))))$types
  expect_equal(resolve_mock_types(s, c(integer = TRUE), c("INT", "TEXT")), s)
  err <- expect_error(
    resolve_mock_types(
      split_mocks(list(t = mock_table(data.frame(a = 1L), types = list(a = querytest_type("INTT")))))$types,
      logical(), c("INT", "TEXT"), "postgres"
    ),
    "Mock `t`, `types` column `a`: querytest_type(\"INTT\") is not a SQL type. Give `querytest_type()` the name of one. Did you mean `INT`",
    fixed = TRUE,
    class = "querytest_schema_type_error"
  )
  expect_s3_class(err, "querytest_invalid_schemas_error")
  # A type string's message names querytest_type() as the alternative, as
  # Python's names QueryTestType.
  expect_error(
    resolve_mock_types(list(t = c(a = "INTT")), c(INTT = FALSE), c("INT", "TEXT"), "postgres"),
    "\"INTT\" is not a SQL type querytest can read in the postgres dialect. Give a `querytest_type()` or a type string such as \"DECIMAL(18, 2)\"",
    fixed = TRUE
  )
})

test_that("a querytest_type() is the same type in every dialect; a string is not", {
  skip_if_no_querytest()
  mocks <- list(orders = data.frame(placed = "2024-01-31 10:00:00"))
  sql <- "SELECT placed FROM orders"
  duckdb_sql <- function(dialect, type) {
    typed <- list(orders = mock_table(mocks$orders, types = list(placed = type)))
    to_sql(analyze(sql, typed, dialect), "duckdb")
  }
  # BigQuery's TIMESTAMP is an instant: the string reads that way.
  expect_match(duckdb_sql("bigquery", "TIMESTAMP"), "AS TIMESTAMPTZ)", fixed = TRUE)
  expect_match(duckdb_sql("bigquery", querytest_type("TIMESTAMP")), "AS TIMESTAMP)", fixed = TRUE)
  # In Postgres the two agree.
  expect_equal(duckdb_sql("postgres", "TIMESTAMP"), duckdb_sql("postgres", querytest_type("TIMESTAMP")))
  out <- run_mocked(
    sql, list(orders = mock_table(mocks$orders, types = list(placed = querytest_type("TIMESTAMP")))), "bigquery"
  )
  expect_s3_class(out$placed, "POSIXct")
})

test_that("querytest_type() works where type strings do", {
  skip_if_no_querytest()
  # A zero-row mock, and one whose columns come from its types.
  for (df in list(data.frame(d = character()), data.frame())) {
    out <- run_mocked(
      "SELECT COUNT(*) AS n, typeof(ANY_VALUE(d)) AS ty FROM t",
      list(t = mock_table(df, types = list(d = querytest_type("DATE")))),
      "duckdb"
    )
    expect_equal(out$n, 0)
    expect_equal(out$ty, "DATE")
  }
  # Beside an inferred column, and through analyze() and expect_query_result().
  df <- data.frame(id = 1:2, d = c("2024-01-01", "2024-02-01"))
  mocks <- list(t = mock_table(df, types = list(d = querytest_type("DATE"))))
  expect_query_result(
    "SELECT id, EXTRACT(MONTH FROM d) AS m FROM t ORDER BY id", mocks,
    data.frame(id = 1:2, m = c(1, 2)), "duckdb"
  )
  expect_match(to_sql(analyze("SELECT d FROM t", mocks, "duckdb")), "AS DATE)", fixed = TRUE)
  # An unknown name, found when the mock is used.
  expect_error(
    render_mocked("SELECT d FROM t", list(t = mock_table(df, types = list(d = querytest_type("DAET")))), "duckdb"),
    "Did you mean `DATE`",
    class = "querytest_schema_type_error"
  )
})

test_that("the missing-type snippet gives the column to add, in a list()", {
  skip_if_no_querytest()
  err <- expect_error(
    render_mocked(
      "SELECT * FROM t",
      list(t = mock_table(data.frame(a = NA, d = "2024-01-01"), types = list(d = querytest_type("DATE")))),
      "duckdb"
    ),
    class = "querytest_missing_schema_error"
  )
  expect_match(
    conditionMessage(err),
    "mocks = list(t = mock_table(df, types = list(a = \"<TYPE>\")))",
    fixed = TRUE
  )
})
