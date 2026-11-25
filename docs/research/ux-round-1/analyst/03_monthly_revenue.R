library(querytest)
library(tibble)
sql <- "
WITH order_refunds AS (
  SELECT order_id, SUM(refund_amount) AS refunded
  FROM refunds
  GROUP BY order_id
)
SELECT
  DATE_TRUNC('month', o.created_at)::date AS month,
  COUNT(DISTINCT o.order_id)              AS n_orders,
  SUM(o.amount)                           AS gross_revenue,
  SUM(o.amount) - COALESCE(SUM(r.refunded), 0) AS net_revenue
FROM orders o
LEFT JOIN order_refunds r ON r.order_id = o.order_id
WHERE o.status <> 'cancelled'
GROUP BY 1
ORDER BY 1
"
orders <- tribble(
  ~order_id, ~customer_id, ~amount, ~status,      ~created_at,
  1L,        10L,          100,     "paid",       as.POSIXct("2024-01-15 10:00:00", tz = "UTC"),
  2L,        11L,          50,      "paid",       as.POSIXct("2024-01-31 23:30:00", tz = "UTC"),
  3L,        10L,          80,      "paid",       as.POSIXct("2024-02-02 09:00:00", tz = "UTC"),
  4L,        12L,          20,      "cancelled",  as.POSIXct("2024-02-03 09:00:00", tz = "UTC")
)
refunds <- tribble(
  ~refund_id, ~order_id, ~refund_amount, ~refunded_at,
  1L,         1L,        30,             as.Date("2024-01-20")
)
# attempt 1: natural, no schemas
r1 <- tryCatch(run_mocked(sql, list(orders = orders, refunds = refunds), "postgres"),
               error = function(e) { print(class(e)); print(e); NULL })
# attempt 2: add schemas
r2 <- run_mocked(sql, list(orders = orders, refunds = refunds), "postgres",
  schemas = list(orders = c(created_at = "TIMESTAMP"), refunds = c(refunded_at = "DATE")))
r2
str(r2)
