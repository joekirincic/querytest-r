library(querytest)
library(tibble)
orders <- tibble(order_id = 1:3, amount = c(10, 20, 30))
print(analyze('SELECT SUM(amount) AS total FROM "Orders"', list(Orders = orders), "postgres"))
print(analyze('SELECT SUM(amount) AS total FROM "Orders"', list(`"Orders"` = orders), "postgres"))
r <- tryCatch(run_mocked('SELECT SUM(amount) AS total FROM "Orders"', list(`"Orders"` = orders), "postgres"), error = function(e) conditionMessage(e)); print(r)
print(analyze('SELECT SUM(amount) AS total FROM orders', list(Orders = orders), "postgres"))
# snowflake quoted lower
print(analyze('SELECT SUM(amount) AS total FROM "orders"', list(orders = orders), "snowflake"))
print(analyze('SELECT SUM(amount) AS total FROM orders', list(orders = orders), "snowflake"))
# multi statement
print(analyze("SELECT COUNT(*) AS n FROM orders; SELECT COUNT(*) AS n2 FROM refunds", list(orders = orders), "postgres"))
print(analyze("SELECT COUNT(*) AS n FROM orders;", list(orders = orders), "postgres"))
cat(render_mocked("SELECT COUNT(*) AS n FROM orders; SELECT 2 AS y", list(orders = orders), "postgres"), "\n")
