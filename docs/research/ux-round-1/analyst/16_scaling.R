library(querytest); library(tibble)
set.seed(1)
for (n in c(100, 250, 500, 1000, 2000)) {
  big <- tibble(customer_id = sample(1:500, n, TRUE), amount = round(runif(n, 1, 500), 2), status = sample(c("paid","refunded"), n, TRUE))
  t0 <- Sys.time(); s <- render_mocked("SELECT status, COUNT(*) AS n FROM orders GROUP BY 1", list(orders = big), "postgres", target_dialect = "duckdb"); t1 <- Sys.time()
  r <- run_mocked("SELECT status, COUNT(*) AS n FROM orders GROUP BY 1", list(orders = big), "postgres"); t2 <- Sys.time()
  cat(sprintf("rows=%5d  render=%6.2fs  run_mocked=%6.2fs  sql_chars=%d\n", n, as.numeric(t1 - t0, units = "secs"), as.numeric(t2 - t1, units = "secs"), nchar(s)))
}
