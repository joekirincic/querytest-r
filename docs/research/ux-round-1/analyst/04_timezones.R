library(querytest)
library(tibble)
Sys.timezone()
sql <- "SELECT order_id, created_at, DATE_TRUNC('month', created_at)::date AS month, created_at::date AS d FROM orders ORDER BY 1"
orders <- tibble(
  order_id = 1:2,
  created_at = as.POSIXct(c("2024-01-31 23:30:00", "2024-02-01 00:30:00"), tz = "America/New_York")
)
orders
for (ty in c("TIMESTAMP", "TIMESTAMPTZ")) {
  cat("\n---- schema", ty, "----\n")
  cat(render_mocked(sql, list(orders = orders), "postgres", schemas = list(orders = c(created_at = ty))), "\n")
  print(run_mocked(sql, list(orders = orders), "postgres", schemas = list(orders = c(created_at = ty))))
}
# Sys.time() in local tz
ev <- tibble(id = 1L, ts = Sys.time())
cat(render_mocked("SELECT * FROM ev", list(ev = ev), "postgres", schemas = list(ev = c(ts = "TIMESTAMP"))), "\n")
print(run_mocked("SELECT * FROM ev", list(ev = ev), "postgres", schemas = list(ev = c(ts = "TIMESTAMP"))))
print(ev$ts)
