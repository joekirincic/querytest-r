library(querytest)
library(tibble)
try_it <- function(label, expr) {
  cat("\n#####", label, "\n")
  r <- tryCatch(expr, error = function(e) { cat("CLASS:", paste(class(e), collapse = ", "), "\n"); print(conditionMessage(e)); invisible(NULL) })
  if (!is.null(r)) print(r)
}
orders <- tibble(order_id = 1:3, amount = c(10, 20, 30))
q <- "SELECT SUM(amount) AS total FROM analytics.orders"
try_it("schema-qualified, mock key 'orders'", run_mocked(q, list(orders = orders), "postgres"))
try_it("schema-qualified, mock key 'analytics.orders'", run_mocked(q, list(analytics.orders = orders), "postgres"))
try_it("schema-qualified, backticked key", run_mocked(q, list(`analytics.orders` = orders), "postgres"))
print(analyze(q, list(orders = orders), "postgres"))
q3 <- "SELECT SUM(amount) AS total FROM PROD_DB.ANALYTICS.ORDERS"
try_it("3-part snowflake name, key 'orders'", run_mocked(q3, list(orders = orders), "snowflake"))
try_it("3-part snowflake name, full key lower", run_mocked(q3, list(prod_db.analytics.orders = orders), "snowflake"))
try_it("3-part snowflake name, full key upper", run_mocked(q3, list(PROD_DB.ANALYTICS.ORDERS = orders), "snowflake"))
print(analyze(q3, list(orders = orders), "snowflake"))
# same table name in two schemas
q2 <- "SELECT a.order_id FROM raw.orders a JOIN staging.orders b USING (order_id)"
print(analyze(q2, list(orders = orders), "postgres"))
try_it("two schemas, same table", run_mocked(q2, list(raw.orders = orders, staging.orders = orders[1,]), "postgres"))
# quoted identifier
try_it("quoted \"Orders\" in postgres w/ key orders", run_mocked('SELECT SUM(amount) AS total FROM "Orders"', list(orders = orders), "postgres"))
try_it("quoted \"Orders\" in postgres w/ key Orders", run_mocked('SELECT SUM(amount) AS total FROM "Orders"', list(Orders = orders), "postgres"))
# column names with caps in mock
try_it("Mock column CamelCase, query lower (postgres)", run_mocked("SELECT orderid FROM orders", list(orders = tibble(OrderId = 1L)), "postgres"))
try_it("Mock column lower, query upper (snowflake)", run_mocked("SELECT ORDER_ID, AMOUNT FROM ORDERS", list(orders = orders), "snowflake"))
# CTE named same as a real table
q4 <- "WITH orders AS (SELECT 1 AS order_id, 5 AS amount) SELECT * FROM orders"
try_it("CTE shadows mock name", run_mocked(q4, list(orders = orders), "postgres", strict = TRUE))
# multi statements with temp table
q5 <- "CREATE TEMP TABLE big AS SELECT * FROM orders WHERE amount > 15; SELECT COUNT(*) AS n FROM big"
try_it("temp table script", run_mocked(q5, list(orders = orders), "postgres"))
q6 <- "SELECT COUNT(*) AS n FROM orders; SELECT COUNT(*) AS n2 FROM refunds"
try_it("2 selects, 2nd table unmocked", run_mocked(q6, list(orders = orders), "postgres"))
print(analyze(q6, list(orders = orders), "postgres"))
# subquery and UNION
try_it("UNION ALL + subquery", run_mocked("SELECT * FROM (SELECT order_id FROM orders UNION ALL SELECT order_id FROM old_orders) x ORDER BY 1", list(orders = orders[1:2,], old_orders = orders[3,]), "postgres"))
