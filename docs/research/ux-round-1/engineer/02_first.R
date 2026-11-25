library(querytest)
t0 <- Sys.time()
out <- run_mocked("SELECT status, SUM(amount) AS total FROM orders GROUP BY status ORDER BY status",
  mocks = list(orders = data.frame(status = c("paid","paid","refunded"), amount = c(10L,15L,7L))),
  source_dialect = "postgres")
print(out); str(out)
cat("first call secs:", format(Sys.time() - t0), "\n")
t0 <- Sys.time()
for (i in 1:20) run_mocked("SELECT 1 AS x FROM t", list(t = data.frame(a=1L)), "postgres")
cat("20 small calls secs:", format(Sys.time() - t0), "\n")
example(render_mocked)
example(analyze)
example(translation_gaps)
