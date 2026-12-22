# mock_table(): column types attached to the mock they describe
# (querytest-r#107). Building one needs no Python.

test_that("mock_table() holds the data frame and its types", {
  df <- data.frame(id = 1:2, amount = c("10.50", "5"))
  m <- mock_table(df, types = list(amount = "DECIMAL(12, 2)", placed = querytest_type("DATE")))
  expect_s3_class(m, "querytest_mock_table")
  expect_identical(m$rows, df)
  expect_equal(names(m$types), c("amount", "placed"))
  expect_equal(mock_table(df)$types, list())
  expect_equal(mock_table(df, types = list())$types, list())
})

test_that("mock_table() prints its size and types", {
  m <- mock_table(data.frame(id = 1:2), types = list(id = "BIGINT", d = querytest_type("date")))
  expect_equal(
    format(m),
    c(
      "<querytest_mock_table> 2 rows, 1 column",
      "  types = list(id = \"BIGINT\", d = querytest_type(\"DATE\"))"
    )
  )
  expect_output(print(m), "  id\n1  1\n2  2", fixed = TRUE)
  expect_equal(format(mock_table(data.frame()))[[2]], "  no types")
})

test_that("`types` must be a list(), and a c() shows the list() to write", {
  df <- data.frame(id = 1L, placed = "2024-01-31")
  err <- expect_error(
    mock_table(df, types = c(id = "INT", placed = "TIMESTAMP")),
    class = "querytest_schema_type_error"
  )
  expect_s3_class(err, "querytest_invalid_schemas_error")
  expect_s3_class(err, "querytest_error")
  expect_match(
    conditionMessage(err),
    "Write `types = list(id = \"INT\", placed = \"TIMESTAMP\")`",
    fixed = TRUE
  )
  # Where c() has already turned a querytest_type() into a string, the
  # message says to wrap it again.
  msg <- conditionMessage(tryCatch(
    mock_table(df, types = c(id = "INT", placed = querytest_type("TIMESTAMP"))),
    error = identity
  ))
  expect_equal(
    msg,
    paste0(
      "`types` must be a named `list()` of column types, not an object of ",
      "class `character`. Write `types = list(id = \"INT\", placed = ",
      "\"TIMESTAMP\")`, and wrap again in `querytest_type()` any entry you ",
      "meant as one: `c()` has already turned each `querytest_type()` in it ",
      "into a plain type string, read in the dialect."
    )
  )
  # Where it starts with one, c() itself refuses.
  expect_error(
    mock_table(df, types = c(placed = querytest_type("TIMESTAMP"), id = "INT")),
    "Put it in a `list()`",
    fixed = TRUE,
    class = "querytest_invalid_schemas_error"
  )
  for (bad in list("INT", 1, data.frame(id = "INT"))) {
    expect_error(mock_table(df, types = bad), "must be a named `list()`", fixed = TRUE,
                 class = "querytest_schema_type_error")
  }
  # An unnamed entry has no list() to copy: the message shows the form, and
  # what it suggests is R code.
  for (bad in list(c(id = "INT", "TEXT"), c("INT", "TEXT"))) {
    msg <- conditionMessage(tryCatch(mock_table(df, types = bad), error = identity))
    suggested <- regmatches(msg, regexpr("list\\(id.*?\\)\\)", msg, perl = TRUE))
    expect_equal(suggested, "list(id = \"INT\", placed = querytest_type(\"DATE\"))")
    expect_equal(names(eval(parse(text = suggested))), c("id", "placed"))
    expect_match(msg, "each entry named with its column", fixed = TRUE)
  }
})

test_that("each `types` entry is named once and is one type", {
  df <- data.frame(id = 1L)
  expect_error(mock_table(df, types = list("INT")), class = "querytest_mock_shape_error")
  expect_error(mock_table(df, types = list(id = "INT", "TEXT")), class = "querytest_mock_shape_error")
  # jarl-ignore duplicated_arguments: the duplicate name is what is tested
  err <- expect_error(mock_table(df, types = list(id = "INT", id = "BIGINT")),
                      class = "querytest_invalid_schemas_error")
  expect_match(conditionMessage(err), "names column(s) more than once: `id`", fixed = TRUE)
  for (bad in list(c("INT", "TEXT"), NA_character_, "  ", 1L, list("INT"), NULL)) {
    err <- expect_error(mock_table(df, types = list(id = bad)), class = "querytest_schema_type_error")
    expect_s3_class(err, "querytest_invalid_schemas_error")
    expect_equal(err$column, "id")
  }
  expect_match(
    conditionMessage(tryCatch(mock_table(df, types = list(id = 1L)), error = identity)),
    "`types` column `id`: 1 is not a SQL type.",
    fixed = TRUE
  )
})

test_that("mock_table() takes a data frame, not a mock_table()", {
  expect_error(mock_table(list(id = 1L)), "must be a data frame", class = "querytest_invalid_mocks_error")
  m <- mock_table(data.frame(id = 1L), types = list(id = "INT"))
  expect_error(mock_table(m, types = list(x = "INT")), "types = c(table$types, list(...))",
               fixed = TRUE, class = "querytest_invalid_mocks_error")
})

test_that("a mock_table() is a value of `mocks`, not `mocks` itself", {
  m <- mock_table(data.frame(id = 1L))
  expect_silent(validate_mocks(list(t = m, u = data.frame(x = 1L))))
  expect_error(validate_mocks(m), "Wrap it: `list(<table name> = mock_table(...))`",
               fixed = TRUE, class = "querytest_invalid_mocks_error")
  # Its data frame's column names are checked like any mock's.
  # jarl-ignore duplicated_arguments: the duplicate name is what is tested
  dup <- data.frame(x = 1L, x = 2L, check.names = FALSE)
  expect_error(validate_mocks(list(a = mock_table(dup))), class = "querytest_mock_shape_error")
  expect_error(validate_mocks(list(a = list(x = 1))), "a data frame or a `mock_table()`",
               fixed = TRUE, class = "querytest_invalid_mocks_error")
})

test_that("a mock_table() runs beside plain data frames", {
  skip_if_no_querytest()
  customers <- data.frame(id = 1:2, name = c("a", "b"))
  orders <- data.frame(customer = c(1L, 1L, 2L), amount = c("10.50", "5", "1.25"))
  out <- run_mocked(
    "SELECT c.name, SUM(o.amount) AS total, typeof(SUM(o.amount)) AS ty
     FROM crm.customers c JOIN sales.orders o ON o.customer = c.id
     GROUP BY c.name ORDER BY c.name",
    mocks = list(
      "crm.customers" = customers,
      "sales.orders" = mock_table(orders, types = list(amount = "DECIMAL(12,2)"))
    ),
    source_dialect = "postgres"
  )
  expect_equal(out$name, c("a", "b"))
  expect_equal(as.numeric(out$total), c(15.5, 1.25))
  expect_equal(out$ty[[1]], "DECIMAL(38,2)")
})

test_that("a data frame with rows but no columns has no column for `types`", {
  zc <- data.frame(row.names = 1:3)
  # Pure R: every name is unmatched, as for rows of empty dicts in Python.
  split <- split_mocks(list(t = mock_table(zc, types = list(id = "INT"))))
  out <- encode_inputs(split$rows, split$types)
  expect_equal(out$unmatched, data.frame(table = "t", column = "id"))
  expect_equal(out$types, list())
  expect_equal(out$from_types, character())
  expect_equal(out$no_columns, character())
  skip_if_no_querytest()
  mocks <- list(t = mock_table(zc, types = list(id = "INT", n = "TEXT")))
  # It used to run on no rows at all.
  for (call in list(
    quote(run_mocked("SELECT count(*) AS n FROM t", mocks, "duckdb")),
    quote(render_mocked("SELECT * FROM t", mocks, "duckdb"))
  )) {
    err <- expect_error(eval(call), class = "querytest_mock_shape_error")
    expect_equal(err$table, "t")
    expect_equal(err$columns, c("id", "n"))
    expect_equal(
      conditionMessage(err),
      paste0(
        "Mock `t` has 3 rows but no columns, so its `types` (`id`, `n`) type ",
        "none: a mock takes its columns from `types` only when it has no ",
        "rows. Give the data frame its columns, or, for a mock with no rows, ",
        "use `mock_table(data.frame(), types = ...)`."
      )
    )
  }
  # analyze() reports the names instead, as querytest-py's plan does.
  plan <- analyze("SELECT * FROM t", mocks, "duckdb")
  expect_equal(plan$ignored_types, list(t = c("id", "n")))
  # No rows: the columns come from `types`.
  out <- run_mocked("SELECT * FROM t", list(t = mock_table(data.frame(), types = list(id = "INT"))), "duckdb")
  expect_equal(names(out), "id")
  expect_equal(nrow(out), 0L)
  # With no types it is a mock with no columns, as for a plain data frame.
  for (m in list(zc, mock_table(zc))) {
    expect_error(
      render_mocked("SELECT * FROM t", list(t = m), "duckdb"),
      "^Mock `t` has no columns",
      class = "querytest_missing_schema_error"
    )
  }
})
