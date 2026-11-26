# The pre-render analysis: schema keys matched to mocks after normalization
# (querytest-r#32) and suggestions for unused mocks (#35).

# A stand-in for match_tables()'s result, so the logic is testable without
# Python. Keys are already "normalized" (here: lowercased).
fake_match <- function(mock_keys = character(), schema_keys = character(),
                       mocked = character(), passthrough = character(),
                       unused_mocks = character(), passthrough_keys = NULL) {
  if (is.null(passthrough_keys)) {
    passthrough_keys <- stats::setNames(passthrough, passthrough)
  }
  list(
    mock_keys = stats::setNames(tolower(mock_keys), mock_keys),
    schema_keys = stats::setNames(tolower(schema_keys), schema_keys),
    mocked = mocked, passthrough = passthrough, unused_mocks = unused_mocks,
    passthrough_keys = passthrough_keys
  )
}

test_that("a schema key is unused when no mock key normalizes to it", {
  m <- fake_match(c("orders", "Customers"), c("ORDERS", "ordrs", "customers"))
  expect_equal(unused_schema_keys(m), "ordrs")
  expect_equal(unused_schema_keys(fake_match("a", character())), character())
})

test_that("an unused schema key suggests the nearest mock key", {
  m <- fake_match(c("orders", "customers"), "ordrs")
  expect_equal(schema_key_suggestions(m), list(ordrs = "orders"))
  m <- fake_match("orders", "zzz")
  expect_equal(schema_key_suggestions(m), list(zzz = character()))
})

test_that("strict turns an unused schema key into a classed error", {
  m <- fake_match("orders", c("orders", "ordrs"))
  err <- expect_error(check_unused_schemas(m), class = "querytest_unused_schema_error")
  expect_s3_class(err, "querytest_error")
  expect_equal(err$unused, "ordrs")
  expect_match(conditionMessage(err), "`ordrs` \\(did you mean `orders`\\?\\)")
  expect_match(conditionMessage(err), "strict = FALSE")
  expect_silent(check_unused_schemas(fake_match("orders", "orders")))
})

test_that("short names get no edit-distance suggestion", {
  expect_equal(near_names("abc", c("abd", "xyz")), character())
  expect_equal(near_names("ordr", c("order", "zzzzz")), "order")
  expect_equal(near_names("ordres", c("orders", "customers")), "orders")
  expect_equal(near_names("customers", c("orders")), character())
})

test_that("a schemas key typo is an error under strict, and allowed without", {
  skip_if_no_querytest()
  m <- list(orders = data.frame(id = 1L))
  sql <- "SELECT typeof(id) AS ty FROM orders"
  expect_error(
    run_mocked(sql, m, "postgres", schemas = list(ordrs = c(id = "BIGINT")), strict = TRUE),
    "did you mean `orders`",
    class = "querytest_unused_schema_error"
  )
  out <- run_mocked(sql, m, "postgres", schemas = list(ordrs = c(id = "BIGINT"), other = c(x = "INT")),
                    strict = FALSE)
  expect_equal(out$ty, "INTEGER")
})

test_that("schema keys match mocks after normalization", {
  skip_if_no_querytest()
  out <- run_mocked(
    "SELECT typeof(id) AS ty FROM orders",
    list(orders = data.frame(id = 1L)),
    "postgres",
    schemas = list(ORDERS = c(id = "BIGINT")),
    strict = TRUE
  )
  expect_equal(out$ty, "BIGINT")
})

test_that("the NaN guard sees a schema keyed by a differently-cased name", {
  skip_if_no_querytest()
  # With a schema the R guard stands aside, so the failure (if any) is
  # querytest-py's, not the R guard's ambiguous-type error.
  err <- tryCatch(
    render_mocked("SELECT * FROM orders", list(orders = data.frame(x = NaN)), "postgres",
                  schemas = list(Orders = c(x = "DOUBLE"))),
    error = identity
  )
  expect_false(inherits(err, "querytest_ambiguous_type_error"))
})

test_that("analyze() reports unused schemas and prints them", {
  skip_if_no_querytest()
  plan <- analyze(
    "SELECT * FROM orders",
    list(orders = data.frame(id = 1L)),
    "postgres",
    schemas = list(ordrs = c(id = "INT"), Orders = c(id = "INT"))
  )
  expect_equal(plan$unused_schemas, "ordrs")
  expect_output(print(plan), "! unused schemas: ordrs")
  expect_output(print(plan), "did you mean `orders`")
  clean <- analyze("SELECT * FROM orders", list(orders = data.frame(id = 1L)), "postgres")
  expect_equal(clean$unused_schemas, character())
})

test_that("every bare-NA column of a mocked table is reported in one error", {
  needs <- data.frame(table = c("users", "users", "spare"), column = c("last_seen", "referrer", "x"))
  m <- fake_match(c("users", "spare", "orders"), "orders", mocked = c("orders", "users"),
                  unused_mocks = "spare")
  schemas <- list(orders = c(id = "BIGINT"))
  err <- expect_error(check_missing_schemas(needs, m, schemas), class = "querytest_missing_schema_error")
  expect_s3_class(err, "querytest_error")
  expect_equal(err$missing, data.frame(table = "users", column = c("last_seen", "referrer")))
  msg <- conditionMessage(err)
  expect_match(msg, "2 mock columns are entirely NA", fixed = TRUE)
  expect_match(msg, "* users.last_seen\n  * users.referrer", fixed = TRUE)
  expect_match(msg, "NA_character_", fixed = TRUE)
  expect_match(
    msg,
    'orders = c(id = "BIGINT"),\n    users = c(last_seen = "<TYPE>", referrer = "<TYPE>")',
    fixed = TRUE
  )
})

test_that("missing entries merge into the user's matching schema key", {
  needs <- data.frame(table = "users", column = "x")
  m <- fake_match("users", "USERS", mocked = "users")
  msg <- conditionMessage(tryCatch(
    check_missing_schemas(needs, m, list(USERS = c(id = "INT"))),
    error = identity
  ))
  expect_match(msg, "1 mock column is entirely NA, so its type", fixed = TRUE)
  expect_match(msg, 'schemas = list(USERS = c(id = "INT", x = "<TYPE>"))', fixed = TRUE)
})

test_that("unused mocks and empty reports raise nothing", {
  m <- fake_match("spare", mocked = character(), unused_mocks = "spare")
  expect_silent(check_missing_schemas(data.frame(table = "spare", column = "x"), m, NULL))
  expect_silent(check_missing_schemas(data.frame(table = character(), column = character()), m, NULL))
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
  out <- run_mocked(sql, mocks, "duckdb", strict = FALSE, schemas = list(
    users = c(last_seen = "DATE", referrer = "TEXT"), orders = c(note = "TEXT")
  ))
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
