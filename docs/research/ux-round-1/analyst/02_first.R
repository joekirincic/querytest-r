library(querytest)
library(tibble)
t0 <- Sys.time()
orders <- tribble(
  ~order_id, ~customer_id, ~amount, ~status,
  1, 10, 100, "paid",
  2, 10, 50,  "paid",
  3, 11, 75,  "refunded"
)
sql <- "SELECT status, SUM(amount) AS total FROM orders GROUP BY 1 ORDER BY 1"
res <- run_mocked(sql, list(orders = orders), "postgres")
res
class(res)
str(res)
print(Sys.time() - t0)
# second call timing
t1 <- Sys.time(); invisible(run_mocked(sql, list(orders = orders), "postgres")); print(Sys.time() - t1)
cat(render_mocked(sql, list(orders = orders), "postgres"))
