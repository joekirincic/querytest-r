# expect_query_result() (querytest-r#28).

orders <- data.frame(
  id = 1:3,
  status = c("paid", "paid", "refunded"),
  amount = c(10L, 15L, 7L)
)
# The failure an expectation signals, caught before testthat reports it.
failure_of <- function(expr) {
  f <- tryCatch({
    expr
    NULL
  }, expectation_failure = identity)
  expect_s3_class(f, "expectation_failure")
  f
}

by_status <- "SELECT status, SUM(amount) AS total, COUNT(*) AS n FROM orders GROUP BY status ORDER BY status"

test_that("matching rows pass, ignoring container, row names and int vs double", {
  skip_if_no_querytest()
  expected <- tibble::tibble(status = c("paid", "refunded"), total = c(25L, 7L), n = c(2L, 1L))
  expect_success(out <- expect_query_result(by_status, list(orders = orders), expected, "postgres"))
  expect_equal(nrow(out), 2)
  expect_success(expect_query_result(
    by_status, list(orders = orders),
    data.frame(status = c("paid", "refunded"), total = c(25, 7), n = c(2, 1), row.names = c("a", "b")),
    "postgres"
  ))
})

test_that("a wrong value fails with the diff and the SQL that ran", {
  skip_if_no_querytest()
  expected <- data.frame(status = c("paid", "refunded"), total = c(26, 7), n = c(2, 1))
  failure <- failure_of(
    expect_query_result(by_status, list(orders = orders), expected, "postgres")
  )
  msg <- conditionMessage(failure)
  expect_match(msg, "differ from `expected`")
  expect_match(msg, "actual$total", fixed = TRUE)
  expect_match(msg, "The rewritten SQL that ran")
  expect_match(msg, "__qt_mock__orders")
  expect_no_match(msg, "different order")
})

test_that("rows in the wrong order fail, and say so, unless order is ignored", {
  skip_if_no_querytest()
  expected <- data.frame(status = c("refunded", "paid"), total = c(7, 25), n = c(1, 2))
  failure <- failure_of(
    expect_query_result(by_status, list(orders = orders), expected, "postgres")
  )
  expect_match(conditionMessage(failure), "same rows in a different order")
  expect_match(conditionMessage(failure), "ORDER BY")
  expect_match(conditionMessage(failure), "ignore_row_order = TRUE", fixed = TRUE)
  expect_success(expect_query_result(
    by_status, list(orders = orders), expected, "postgres",
    ignore_row_order = TRUE
  ))
})

test_that("date-times compare as instants, whatever their time zone label", {
  skip_if_no_querytest()
  ev <- mock_table(
    data.frame(ts = as.POSIXct("2024-01-01 12:00:00", tz = "UTC")),
    types = list(ts = "TIMESTAMP")
  )
  expected <- data.frame(ts = as.POSIXct("2024-01-01 07:00:00", tz = "America/New_York"))
  expect_success(expect_query_result(
    "SELECT ts FROM ev", list(ev = ev), expected, "duckdb"
  ))
  # A different instant still fails.
  expect_failure(expect_query_result(
    "SELECT ts FROM ev", list(ev = ev),
    data.frame(ts = as.POSIXct("2024-01-01 12:00:00", tz = "America/New_York")),
    "duckdb"
  ))
})

test_that("column names and other types still count", {
  skip_if_no_querytest()
  expect_failure(expect_query_result(
    "SELECT 1 AS a, 2 AS b", list(), data.frame(b = 2L, a = 1L), "duckdb"
  ))
  expect_failure(expect_query_result(
    "SELECT '1' AS a", list(), data.frame(a = 1L), "duckdb"
  ))
})

test_that("strict is on by default, and ... reaches run_mocked()", {
  skip_if_no_querytest()
  expect_error(
    expect_query_result(by_status, list(orders = orders, ordres = orders),
                        data.frame(), "postgres"),
    class = "querytest_unmocked_table_error"
  )
  expect_success(expect_query_result(
    "WITH paid AS (SELECT * FROM orders WHERE status = 'paid') SELECT COUNT(*) AS n FROM paid",
    list(orders = orders, unused = orders),
    data.frame(id = 1:2, status = "paid", amount = c(10L, 15L)),
    "duckdb",
    select_cte = "paid",
    strict = FALSE
  ))
})

test_that("the source_dialect option makes the call three arguments", {
  skip_if_no_querytest()
  withr::local_options(querytest.source_dialect = "postgres")
  expect_success(expect_query_result(
    "SELECT COUNT(*) AS n FROM orders", list(orders = orders), data.frame(n = 3L)
  ))
})

test_that("a long rewritten query is cut in the failure message", {
  skip_if_no_querytest()
  # Long because of the query itself: mock rows take one line each at most.
  long_sql <- paste(
    "SELECT", paste0("x AS c", 1:40, collapse = ", "), "FROM t"
  )
  big <- data.frame(x = 1:40)
  failure <- failure_of(
    expect_query_result(long_sql, list(t = big), data.frame(n = 0L), "duckdb")
  )
  msg <- conditionMessage(failure)
  sql <- strsplit(sub(".*\n\nThe rewritten SQL that ran[^\n]*\n", "", msg), "\n")[[1L]]
  expect_length(sql, 31L)
  expect_match(sql[[31L]], "^\\.\\.\\. [0-9]+ more lines: see `render_mocked\\(\\.\\.\\., pretty = TRUE\\)`\\.$")
  # A translated query points to the SQL in the dialect that ran.
  failure <- failure_of(
    expect_query_result(long_sql, list(t = big), data.frame(n = 0L), "postgres")
  )
  expect_match(
    conditionMessage(failure),
    "more lines: see `to_sql(analyze(...), \"duckdb\", pretty = TRUE)`.",
    fixed = TRUE
  )
})

# querytest-r#79: the mock CTEs come first in the rewritten SQL, so written
# out in full their rows took the 30 lines and the query was cut off.
three_tables_sql <- "
SELECT c.region, SUM(o.amount - COALESCE(r.refunded, 0)) AS net
FROM shop.orders o
JOIN shop.customers c ON c.customer_id = o.customer_id
LEFT JOIN shop.refunds r ON r.order_id = o.order_id
WHERE o.status = 'paid'
GROUP BY c.region
ORDER BY c.region"
three_tables <- list(
  shop.orders = data.frame(
    order_id = 1:6, customer_id = c(1L, 1L, 2L, 3L, 4L, 5L),
    amount = c(10L, 20L, 5L, 7L, 3L, 9L),
    status = c("paid", "paid", "refunded", "paid", "paid", "paid")
  ),
  shop.customers = data.frame(
    customer_id = 1:5, region = c("north", "south", "north", "east", "west")
  ),
  shop.refunds = data.frame(order_id = 6L, refunded = 4L)
)
three_tables_wrong <- data.frame(region = c("east", "north", "west"), net = c(3, 37, 6))

# The SQL part of a failure message, as lines, heading first.
failure_sql_lines <- function(failure) {
  msg <- conditionMessage(failure)
  strsplit(sub(".*\n\n(The rewritten SQL that ran)", "\\1", msg), "\n")[[1L]]
}

test_that("a failure shows the query, with each mock CTE as one line", {
  skip_if_no_querytest()
  failure <- failure_of(
    expect_query_result(three_tables_sql, three_tables, three_tables_wrong, "postgres")
  )
  sql <- failure_sql_lines(failure)
  if (python_collapses_mocks()) {
    expect_identical(sql[1:4], c(
      "The rewritten SQL that ran, with the mock rows left out:",
      "WITH __qt_mock__shop__orders AS (<6 mock rows>),",
      "__qt_mock__shop__customers AS (<5 mock rows>),",
      "__qt_mock__shop__refunds AS (<1 mock row>)"
    ))
    # The whole query is there, and no mock value is.
    expect_true(all(c("WHERE", "GROUP BY", "ORDER BY", "  c.region") %in% sql))
    expect_false(any(grepl("'refunded'|UNION ALL", sql)))
    expect_identical(
      sql[[length(sql)]],
      "For the full SQL, see `to_sql(analyze(...), \"duckdb\", pretty = TRUE)`."
    )
  } else {
    # Python querytest before 0.4.0 can't collapse them: the full SQL, cut.
    expect_identical(sql[[1L]], "The rewritten SQL that ran:")
    expect_identical(sql[[2L]], "WITH __qt_mock__shop__orders AS (")
    expect_match(sql[[length(sql)]], "more lines: see `to_sql(analyze(...), \"duckdb\", pretty = TRUE)`.", fixed = TRUE)
  }
})

test_that("the failure's pointer to the full SQL names select_cte where it must", {
  skip_if_no_querytest()
  cte_sql <- "WITH paid AS (SELECT * FROM orders WHERE status = 'paid') SELECT COUNT(*) AS n FROM paid"
  expected <- data.frame(id = 1:2, status = "paid", amount = c(10L, 16L))
  # Translated: to_sql() renders it, and needs the CTE named.
  sql <- failure_sql_lines(failure_of(expect_query_result(
    cte_sql, list(orders = orders), expected, "postgres", select_cte = "paid"
  )))
  if (!python_collapses_mocks()) {
    # Python querytest before 0.4.0: the full SQL, short enough to need no
    # pointer.
    expect_identical(sql[1:2], c("The rewritten SQL that ran:", "WITH __qt_mock__orders AS ("))
    expect_match(sql[[length(sql)]], "FROM paid$")
    return()
  }
  expect_identical(sql[[2L]], "WITH __qt_mock__orders AS (<3 mock rows>),")
  expect_match(sql[[length(sql) - 1L]], "FROM paid$")
  expect_identical(
    sql[[length(sql)]],
    "For the full SQL, see `to_sql(analyze(...), \"duckdb\", select_cte = \"paid\", pretty = TRUE)`."
  )
  # Run as written: render_mocked(), whose `...` has select_cte.
  sql <- failure_sql_lines(failure_of(expect_query_result(
    cte_sql, list(orders = orders), expected, "duckdb", select_cte = "paid"
  )))
  expect_identical(
    sql[[length(sql)]],
    "For the full SQL, see `render_mocked(..., pretty = TRUE)`."
  )
})

test_that("if the mock CTEs can't be collapsed, the failure shows the full SQL", {
  skip_if_no_querytest()
  # A querytest whose private collapsing fails, as one without it would.
  reticulate::py_run_string(paste(
    "import querytest as _qt79",
    "_qt79_saved = _qt79.RewritePlan.__dict__.get('_render_collapsed')",
    "def _qt79_broken(self, *args, **kwargs):",
    "    raise RuntimeError('a mock CTE was not collapsed')",
    "_qt79.RewritePlan._render_collapsed = _qt79_broken",
    sep = "\n"
  ))
  withr::defer(reticulate::py_run_string(paste(
    "if _qt79_saved is None:",
    "    del _qt79.RewritePlan._render_collapsed",
    "else:",
    "    _qt79.RewritePlan._render_collapsed = _qt79_saved",
    sep = "\n"
  )))
  failure <- failure_of(
    expect_query_result(by_status, list(orders = orders), data.frame(), "postgres")
  )
  sql <- failure_sql_lines(failure)
  expect_identical(sql[1:2], c("The rewritten SQL that ran:", "WITH __qt_mock__orders AS ("))
  expect_true(all(c("    'refunded' AS status,", "  UNION ALL") %in% sql))
  expect_no_match(conditionMessage(failure), "mock rows left out|For the full SQL")
})

test_that("a query with no mocks has nothing left out", {
  skip_if_no_querytest()
  sql <- failure_sql_lines(failure_of(
    expect_query_result("SELECT 1 AS a", list(), data.frame(a = 2L), "duckdb")
  ))
  expect_identical(sql, c("The rewritten SQL that ran:", "SELECT", "  1 AS a"))
})

test_that("the failure SQL is laid out as querytest-py lays it out", {
  collapsed <- "WITH __qt_mock__t AS (<2 mock rows>)\nSELECT\n  x\nFROM __qt_mock__t AS t"
  expect_identical(
    failure_sql_text(collapsed, TRUE, "duckdb", NULL),
    paste(
      "The rewritten SQL that ran, with the mock rows left out:",
      collapsed,
      "For the full SQL, see `to_sql(analyze(...), \"duckdb\", pretty = TRUE)`.",
      sep = "\n"
    )
  )
  # select_cte is written as R would write the string.
  expect_match(
    failure_sql_text(collapsed, TRUE, "sqlite", "say \"hi\""),
    "see `to_sql(analyze(...), \"sqlite\", select_cte = \"say \\\"hi\\\"\", pretty = TRUE)`.",
    fixed = TRUE
  )
  expect_true(endsWith(
    failure_sql_text(collapsed, TRUE, NULL, "c"),
    "\nFor the full SQL, see `render_mocked(..., pretty = TRUE)`."
  ))
  # Not collapsed and not cut: the SQL is all there, and runs as shown.
  expect_identical(
    failure_sql_text("SELECT\n  1", FALSE, "duckdb", NULL),
    "The rewritten SQL that ran:\nSELECT\n  1"
  )
  # Cut, collapsed or not: the count of lines left out, and where they are.
  long <- paste(sprintf("line %d", 1:35), collapse = "\n")
  for (collapsed in c(TRUE, FALSE)) {
    lines <- strsplit(failure_sql_text(long, collapsed, "duckdb", NULL, max_lines = 30L), "\n")[[1L]]
    expect_length(lines, 32L)
    expect_identical(lines[[31L]], "line 30")
    expect_identical(
      lines[[32L]],
      "... 5 more lines: see `to_sql(analyze(...), \"duckdb\", pretty = TRUE)`."
    )
  }
})

test_that("the failure message shows the SQL in the dialect of `connection`", {
  skip_if_no_querytest()
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  failure <- failure_of(
    expect_query_result("SELECT 7 / 2 AS r", list(), data.frame(r = 0), "postgres", connection = con)
  )
  expect_match(conditionMessage(failure), "7 // 2", fixed = TRUE)
})

test_that("a string where `expected` goes is a classed error with a hint", {
  err <- expect_error(
    expect_query_result("SELECT 1", list(), "postgres"),
    class = "querytest_invalid_argument_error"
  )
  expect_match(conditionMessage(err), "source_dialect = \"postgres\"", fixed = TRUE)
  expect_error(
    expect_query_result("SELECT 1", list(), data.frame(), "duckdb", "oops"),
    "must be named",
    class = "querytest_invalid_argument_error"
  )
})

test_that("without testthat it is a classed error", {
  local_mocked_bindings(has_namespace = function(pkg) pkg != "testthat")
  expect_error(
    expect_query_result("SELECT 1", list(), data.frame(), "duckdb"),
    "needs the `testthat` package",
    class = "querytest_dependency_error"
  )
})

test_that("rows are compared without their container or time zone label", {
  x <- comparable_rows(tibble::tibble(
    a = 2:1,
    t = as.POSIXlt("2024-01-01 07:00:00", tz = "America/New_York")
  ))
  expect_identical(class(x), "data.frame")
  expect_identical(attr(x$t, "tzone"), "UTC")
  expect_equal(sort_rows(x)$a, 1:2)
  expect_length(compare_rows(data.frame(a = 1:2), data.frame(a = c(1, 2))), 0)
})

test_that("columns in another order fail, and say so, unless order is ignored", {
  skip_if_no_querytest()
  # As dplyr::summarise() might build it: the grouping column last.
  expected <- data.frame(total = c(25, 7), n = c(2, 1), status = c("paid", "refunded"))
  failure <- failure_of(
    expect_query_result(by_status, list(orders = orders), expected, "postgres")
  )
  msg <- conditionMessage(failure)
  expect_match(msg, "same columns in a different order")
  expect_match(msg, "ignore_col_order = TRUE", fixed = TRUE)
  expect_no_match(msg, "same rows in a different order")
  expect_success(out <- expect_query_result(
    by_status, list(orders = orders), expected, "postgres",
    ignore_col_order = TRUE
  ))
  # The query's own result comes back, in the query's order.
  expect_equal(names(out), c("status", "total", "n"))
})

test_that("ignore_col_order still needs the same column names and values", {
  skip_if_no_querytest()
  renamed <- data.frame(n = c(2, 1), status = c("paid", "refunded"), sum = c(25, 7))
  failure <- failure_of(expect_query_result(
    by_status, list(orders = orders), renamed, "postgres",
    ignore_col_order = TRUE
  ))
  expect_match(conditionMessage(failure), "names(actual)", fixed = TRUE)
  wrong <- data.frame(n = c(2, 1), status = c("paid", "refunded"), total = c(25, 8))
  failure <- failure_of(expect_query_result(
    by_status, list(orders = orders), wrong, "postgres",
    ignore_col_order = TRUE
  ))
  expect_match(conditionMessage(failure), "actual$total", fixed = TRUE)
  expect_no_match(conditionMessage(failure), "different order")
})

test_that("rows and columns can both be out of order", {
  skip_if_no_querytest()
  expected <- data.frame(n = c(1, 2), status = c("refunded", "paid"), total = c(7, 25))
  failure <- failure_of(
    expect_query_result(by_status, list(orders = orders), expected, "postgres")
  )
  expect_match(conditionMessage(failure), "same columns in a different order")
  expect_match(conditionMessage(failure), "same rows in a different order")
  failure <- failure_of(expect_query_result(
    by_status, list(orders = orders), expected, "postgres",
    ignore_row_order = TRUE
  ))
  expect_match(conditionMessage(failure), "same columns in a different order")
  expect_no_match(conditionMessage(failure), "same rows in a different order")
  expect_success(expect_query_result(
    by_status, list(orders = orders), expected, "postgres",
    ignore_row_order = TRUE, ignore_col_order = TRUE
  ))
})

test_that("duplicate column names are matched in turn", {
  # jarl-ignore duplicated_arguments: the duplicate names are what is tested
  x <- data.frame(a = 1, b = 2, a = 3, check.names = FALSE)
  # jarl-ignore duplicated_arguments: the duplicate names are what is tested
  like <- data.frame(b = 0, a = 0, a = 0, check.names = FALSE)
  out <- order_cols_like(x, like)
  expect_equal(names(out), c("b", "a", "a"))
  expect_equal(unname(unlist(out)), c(2, 1, 3))
  # Different names: left as they are, for the comparison to report.
  expect_identical(order_cols_like(x, data.frame(z = 1)), x)
})

test_that("ignore_col_order must be TRUE or FALSE", {
  skip_if_no_querytest()
  expect_error(
    expect_query_result(by_status, list(orders = orders), data.frame(), "postgres",
                        ignore_col_order = "yes"),
    class = "querytest_invalid_argument_error"
  )
})
