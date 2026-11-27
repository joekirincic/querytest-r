library(querytest); library(tibble)
avg_sql <- "SELECT SUM(amount) / COUNT(*) AS avg_amt FROM orders"
run_mocked(avg_sql, list(orders = tibble(amount = c(10L, 15L))), "postgres", schemas = list(orders = c(amount = "NUMERIC")))
cat(render_mocked(avg_sql, list(orders = tibble(amount = c(10L, 15L))), "postgres", schemas = list(orders = c(amount = "NUMERIC"))), "\n")
# money with cents
run_mocked("SELECT SUM(amount) AS total FROM orders", list(orders = tibble(amount = c(0.1, 0.2))), "postgres")
cat(render_mocked("SELECT SUM(amount) AS total FROM orders", list(orders = tibble(amount = c(0.1, 0.2, 19.99))), "postgres"), "\n")
x <- run_mocked("SELECT SUM(amount) AS total FROM orders", list(orders = tibble(amount = c(0.1, 0.2))), "postgres")
print(x$total == 0.3)
# very precise double
cat(render_mocked("SELECT * FROM t", list(t = tibble(x = 1/3)), "postgres"), "\n")
print(run_mocked("SELECT x * 3 AS y FROM t", list(t = tibble(x = 1/3)), "postgres"), digits = 17)
# big numbers
cat(render_mocked("SELECT * FROM t", list(t = tibble(x = 1e20, y = 123456789012)), "postgres"), "\n")
run_mocked("SELECT * FROM t", list(t = tibble(x = 1e20, y = 123456789012)), "postgres")
# boolean
run_mocked("SELECT COUNT(*) FILTER (WHERE is_test) AS n_test FROM users", list(users = tibble(is_test = c(TRUE, FALSE, NA))), "postgres")
# strings with quotes
run_mocked("SELECT name FROM products", list(products = tibble(name = c("Joe's mug", "50\" TV", "emoji 🎉", "back\\slash"))), "postgres")
