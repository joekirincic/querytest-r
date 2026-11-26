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
  out <- run_mocked(sql, m, "postgres", schemas = list(ordrs = c(id = "BIGINT"), other = c(x = "INT")))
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
