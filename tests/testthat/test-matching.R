# The pre-render analysis: mock keys matched to tables (querytest-r#31, #32),
# suggestions for unused mocks (#35), and `types` names matched to columns
# (#107).

# A stand-in for match_tables()'s result, so the logic is testable without
# Python. Keys are already "normalized" (here: lowercased).
fake_match <- function(mock_keys = character(), mocked = character(),
                       passthrough = character(), unused_mocks = character(),
                       passthrough_keys = NULL) {
  if (is.null(passthrough_keys)) {
    passthrough_keys <- stats::setNames(passthrough, passthrough)
  }
  list(
    mock_keys = stats::setNames(tolower(mock_keys), mock_keys),
    mocked = mocked, passthrough = passthrough, unused_mocks = unused_mocks,
    passthrough_keys = passthrough_keys
  )
}

test_that("ignored types are keyed by the mock's normalized name", {
  m <- fake_match(c("Orders", "users", "spare"))
  matched <- list(
    Orders = list(applied = c(id = "id"), ignored = c("status", "placed")),
    users = list(applied = c(id = "id"), ignored = character()),
    spare = NULL
  )
  expect_equal(ignored_types(matched, m), list(orders = c("status", "placed")))
  expect_equal(ignored_types(list(), m), stats::setNames(list(), character()))
})

test_that("short names get no edit-distance suggestion", {
  expect_equal(near_names("abc", c("abd", "xyz")), character())
  expect_equal(near_names("ordr", c("order", "zzzzz")), "order")
  expect_equal(near_names("ordres", c("orders", "customers")), "orders")
  expect_equal(near_names("customers", c("orders")), character())
})

test_that("types names match columns as the source dialect folds them", {
  skip_if_no_querytest()
  sql <- "SELECT typeof(amount) AS ty FROM orders"
  orders <- data.frame(amount = 1L)
  # Snowflake folds a bare name to upper case, so AMOUNT is amount.
  out <- run_mocked(sql, list(orders = mock_table(orders, types = list(AMOUNT = "BIGINT"))), "snowflake")
  expect_equal(out$ty, "BIGINT")
  # On Postgres, a quoted "AMOUNT" keeps its case, so it is not amount.
  plan <- analyze(sql, list(orders = mock_table(orders, types = list(`"AMOUNT"` = "BIGINT", note = "TEXT"))),
                  "postgres")
  expect_equal(plan$ignored_types, list(orders = c('"AMOUNT"', "note")))
  # The exact name, as information_schema lists it, types a quoted column.
  quoted <- data.frame(`"createdAt"` = "2024-01-31", check.names = FALSE)
  sql <- 'SELECT typeof("createdAt") AS ty FROM t'
  expect_equal(
    run_mocked(sql, list(t = mock_table(quoted, types = list(createdAt = "DATE"))), "postgres")$ty,
    "DATE"
  )
})

test_that("a registry entry is passed whole, and what it does not type is inferred", {
  skip_if_no_querytest()
  warehouse <- list(
    "sales.orders" = list(id = "BIGINT", amount = "DECIMAL(12,2)", status = "TEXT", placed = "TIMESTAMPTZ")
  )
  orders <- data.frame(id = 1:2, amount = c("10.50", "5"), note = c("a", "b"))
  sql <- "SELECT typeof(id) AS ti, typeof(amount) AS ta, typeof(note) AS tn FROM sales.orders"
  mocks <- list("sales.orders" = mock_table(orders, types = warehouse[["sales.orders"]]))
  out <- run_mocked(sql, mocks, "postgres")
  expect_equal(unlist(out[1, ]), c(ti = "BIGINT", ta = "DECIMAL(12,2)", tn = "VARCHAR"))
  plan <- analyze(sql, mocks, "postgres")
  expect_equal(plan$ignored_types, list(sales.orders = c("status", "placed")))
  expect_output(print(plan), "  ignored types: `types` names that match no column of the mock's rows\n    sales.orders: status, placed")
  # A type querytest cannot read does no harm in an entry that is ignored.
  mocks <- list("sales.orders" = mock_table(orders, types = c(warehouse[["sales.orders"]], list(mood = "mood_enum"))))
  expect_type(render_mocked(sql, mocks, "postgres"), "character")
  # Nothing ignored, nothing printed.
  clean <- analyze("SELECT * FROM orders", list(orders = data.frame(id = 1L)), "postgres")
  expect_equal(clean$ignored_types, stats::setNames(list(), character()))
  expect_no_match(paste(format(clean), collapse = "\n"), "ignored types")
})

test_that("every bare-NA column of a mocked table is reported in one error", {
  needs <- data.frame(
    table = c("users", "users", "spare", "orders"),
    column = c("last_seen", "referrer", "x", "note")
  )
  m <- fake_match(c("users", "spare", "orders"), mocked = c("orders", "users"),
                  unused_mocks = "spare")
  err <- expect_error(check_missing_schemas(needs, m), class = "querytest_missing_schema_error")
  expect_s3_class(err, "querytest_error")
  expect_equal(
    err$missing,
    data.frame(table = c("users", "users", "orders"), column = c("last_seen", "referrer", "note"))
  )
  msg <- conditionMessage(err)
  expect_match(msg, "3 mock columns are entirely NA", fixed = TRUE)
  expect_match(msg, "* users.last_seen\n  * users.referrer\n  * orders.note", fixed = TRUE)
  expect_match(msg, "NA_character_", fixed = TRUE)
  expect_match(
    msg,
    paste0(
      "  mocks = list(\n",
      '    users = mock_table(df, types = list(last_seen = "<TYPE>", referrer = "<TYPE>")),\n',
      '    orders = mock_table(df, types = list(note = "<TYPE>"))\n',
      "  )"
    ),
    fixed = TRUE
  )
})

test_that("a missing column names an ignored types entry spelled like it", {
  needs <- data.frame(table = "Users", column = c("last_seen", "x"))
  m <- fake_match("Users", mocked = "users")
  matched <- list(Users = list(applied = character(), ignored = c("last_sen", "zzz")))
  msg <- conditionMessage(tryCatch(check_missing_schemas(needs, m, matched), error = identity))
  expect_match(msg, "2 mock columns are entirely NA, so their type", fixed = TRUE)
  expect_match(
    msg,
    paste0(
      "  * Users.last_seen (`types` has `last_sen`, which matches no column of ",
      "the data frame; is it this column, misspelled?)\n  * Users.x\n"
    ),
    fixed = TRUE
  )
  expect_match(msg, 'or give them types with `mock_table()`, added to any the mock already has:', fixed = TRUE)
  expect_match(msg, '  mocks = list(Users = mock_table(df, types = list(last_seen = "<TYPE>", x = "<TYPE>")))', fixed = TRUE)
})

test_that("unused mocks and empty reports raise nothing", {
  m <- fake_match("spare", mocked = character(), unused_mocks = "spare")
  expect_silent(check_missing_schemas(data.frame(table = "spare", column = "x"), m))
  expect_silent(check_missing_schemas(data.frame(table = character(), column = character()), m))
})

test_that("bare-NA columns are reported at once when rendering, never by analyze()", {
  skip_if_no_querytest()
  mocks <- list(
    users = data.frame(id = 1L, last_seen = NA, referrer = NA),
    orders = data.frame(id = 1L, note = NA),
    spare = data.frame(x = NA)
  )
  sql <- "SELECT * FROM users JOIN orders USING (id)"
  # `spare` is unused on purpose: strict = FALSE lets it through.
  err <- expect_error(run_mocked(sql, mocks, "duckdb", strict = FALSE),
                      class = "querytest_missing_schema_error")
  expect_equal(err$missing$column, c("last_seen", "referrer", "note"))
  expect_s3_class(analyze(sql, mocks, "duckdb"), "querytest_plan")
  mocks$users <- mock_table(mocks$users, types = list(last_seen = "DATE", referrer = "TEXT"))
  mocks$orders <- mock_table(mocks$orders, types = list(note = "TEXT"))
  out <- run_mocked(sql, mocks, "duckdb", strict = FALSE)
  expect_equal(nrow(out), 1)
})

test_that("an unused mock suggests the passthrough table it was probably meant for", {
  m <- fake_match(
    passthrough = c("Orders", "analytics.orders", "customers", "raw.events", "staging.events"),
    unused_mocks = c("orders", "custmers", "events", "abc", "zzz"),
    passthrough_keys = c(Orders = '"Orders"', analytics.orders = "analytics.orders",
                         customers = "customers", raw.events = "raw.events",
                         staging.events = "staging.events")
  )
  s <- mock_suggestions(m)
  # (i) same last name part wins over (ii) a case-only match.
  expect_equal(s$orders, "analytics.orders")
  # (iii) a typo.
  expect_equal(s$custmers, "customers")
  expect_equal(mock_suggestions(fake_match(passthrough = "raw.orders", unused_mocks = "ordrs")),
               list(ordrs = "raw.orders"))
  # Every candidate in the winning tier.
  expect_equal(s$events, c("raw.events", "staging.events"))
  expect_null(s$abc)
  expect_null(s$zzz)
})

test_that("a case-only match suggests the quoted key that matches it", {
  m <- fake_match(passthrough = "Orders", unused_mocks = "orders",
                  passthrough_keys = c(Orders = '"Orders"'))
  expect_equal(mock_suggestions(m), list(orders = '"Orders"'))
  expect_equal(
    describe_mock_suggestions(mock_suggestions(m)),
    'mock `orders` matched no table; did you mean `"Orders"`?'
  )
  expect_length(mock_suggestions(fake_match(passthrough = "x")), 0)
})

test_that("strict raises querytest_unmocked_table_error with the suggestion", {
  m <- fake_match(passthrough = "analytics.orders", unused_mocks = "orders")
  err <- expect_error(check_unused_mocks(m), class = "querytest_unmocked_table_error")
  expect_equal(err$python_class, "UnmockedTableError")
  expect_equal(err$unused, "orders")
  expect_match(conditionMessage(err), "strict mode: mock keys that matched no table: orders", fixed = TRUE)
  expect_match(conditionMessage(err), "did you mean `analytics.orders`?", fixed = TRUE)
  expect_match(conditionMessage(err), "strict = FALSE", fixed = TRUE)
  expect_silent(check_unused_mocks(fake_match(mocked = "a")))
})

test_that("suggestions appear in analyze(), strict and the passthrough error", {
  skip_if_no_querytest()
  orders <- data.frame(id = 1:2)
  q <- "SELECT COUNT(*) AS n FROM analytics.orders"
  plan <- analyze(q, list(orders = orders), "postgres")
  expect_equal(plan$suggestions, list(orders = "analytics.orders"))
  expect_output(print(plan), "mock `orders` matched no table; did you mean `analytics.orders`?", fixed = TRUE)
  expect_error(
    render_mocked(q, list(orders = orders), "postgres", strict = TRUE),
    "did you mean `analytics.orders`", class = "querytest_unmocked_table_error"
  )
  err <- expect_error(run_mocked(q, list(orders = orders), "postgres", strict = FALSE),
                      class = "querytest_passthrough_error")
  expect_match(conditionMessage(err), "did you mean `analytics.orders`?", fixed = TRUE)

  quoted <- analyze('SELECT * FROM "Orders"', list(orders = orders), "postgres")
  expect_equal(quoted$suggestions, list(orders = '"Orders"'))
  out <- run_mocked('SELECT COUNT(*) AS n FROM "Orders"', list(`"Orders"` = orders), "postgres")
  expect_equal(as.integer(out$n), 2L)
  expect_length(analyze(q, list(analytics.orders = orders), "postgres")$suggestions, 0)
})

test_that("the bridge reads which name typed which column from querytest itself", {
  skip_if_no_querytest()
  link <- function(columns, names, dialect) {
    split <- list(
      rows = list(t = as.data.frame(stats::setNames(as.list(rep(1L, length(columns))), columns),
                                    check.names = FALSE)),
      types = list(t = stats::setNames(rep("INT", length(names)), names))
    )
    match_mock_types(split, dialect)$t
  }
  # Snowflake folds a bare name to upper case; the exact name is a last resort.
  expect_equal(
    link(c("amount", "Note", "id"), c("ID", "AMOUNT", "status", "Note"), "snowflake"),
    list(applied = c(amount = "AMOUNT", Note = "Note", id = "ID"), ignored = "status")
  )
  # More names than querytest has types to stand in for them: a second run.
  names <- sprintf("c%03d", 1:300)
  expect_equal(
    link(c("C250", "c007", "x"), names, "duckdb"),
    list(applied = c(C250 = "c250", c007 = "c007"), ignored = setdiff(names, c("c250", "c007")))
  )
})
