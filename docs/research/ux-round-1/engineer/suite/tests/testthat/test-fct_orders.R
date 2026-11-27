test_that("dedup keeps the latest version of each order", {
  skip_if_no_querytest()
  out <- mocked("fct_orders.sql", list(`raw.orders` = fx_orders(), `analytics.dim_customer` = fx_dim()), schemas = SCHEMAS)
  expect_equal(out$order_id, c(1001L, 1002L))
  expect_equal(out$amount, c(12.25, 99.99))
  expect_equal(out$signed_amount, c(12.25, -99.99))
})
test_that("latest CTE in isolation", {
  skip_if_no_querytest()
  out <- mocked("fct_orders.sql", list(`raw.orders` = fx_orders(), `analytics.dim_customer` = fx_dim()), schemas = SCHEMAS, select_cte = "latest")
  expect_setequal(out$order_id, c(1001L, 1002L))
})
test_that("unknown customers get 'unknown' segment", {
  skip_if_no_querytest()
  out <- mocked("fct_orders.sql", list(`raw.orders` = fx_orders(customer_id = c(1L, 1L, 99L)), `analytics.dim_customer` = fx_dim()), schemas = SCHEMAS)
  expect_equal(out$segment, c("smb", "unknown"))
})
test_that("rendered SQL snapshot", {
  testthat::local_edition(3)
  skip_if_no_querytest()
  expect_snapshot(cat(render_mocked(readLines(sql_path("fct_orders.sql")),
    list(`raw.orders` = fx_orders(), `analytics.dim_customer` = fx_dim()), "postgres", schemas = SCHEMAS)))
})
test_that("deliberately failing test: what does a failure look like?", {
  skip_if_no_querytest()
  out <- mocked("fct_orders.sql", list(`raw.orders` = fx_orders(), `analytics.dim_customer` = fx_dim()), schemas = SCHEMAS)
  expect_equal(out[, c("order_id", "signed_amount")], data.frame(order_id = c(1001L, 1002L), signed_amount = c(12.25, 99.99)))
})
test_that("deliberately broken SQL inside a CTE: what does the error look like?", {
  skip_if_no_querytest()
  mocked("fct_orders.sql", list(`raw.orders` = fx_orders()[, -4], `analytics.dim_customer` = fx_dim()), schemas = SCHEMAS)
})
