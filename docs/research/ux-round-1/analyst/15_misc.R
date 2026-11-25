library(querytest); library(tibble)
try_it <- function(label, expr) {
  cat("\n#####", label, "\n")
  r <- tryCatch(expr, error = function(e) { cat("CLASS:", paste(class(e), collapse = ", "), "\n"); cat(conditionMessage(e), "\n"); invisible(NULL) })
  if (!is.null(r)) print(r)
}
orders <- tibble(customer_id = c(1L, 1L, 2L), amount = c(10L, 20L, 5L))
sql <- "WITH per_cust AS (SELECT customer_id, SUM(amount) AS rev FROM orders GROUP BY 1),
ranked AS (SELECT *, RANK() OVER (ORDER BY rev DESC) AS rk FROM per_cust)
SELECT * FROM ranked WHERE rk = 1"
try_it("select_cte typo", run_mocked(sql, list(orders = orders), "postgres", select_cte = "per_customer"))
try_it("select_cte uppercase", run_mocked(sql, list(orders = orders), "postgres", select_cte = "PER_CUST"))
try_it("select_cte vector", run_mocked(sql, list(orders = orders), "postgres", select_cte = c("per_cust", "ranked")))
try_it("nested CTE in subquery", run_mocked("SELECT * FROM (WITH x AS (SELECT * FROM orders) SELECT * FROM x) s", list(orders = orders), "postgres", select_cte = "x"))
try_it("strict_translation on passthrough division", {
  con <- DBI::dbConnect(duckdb::duckdb()); DBI::dbWriteTable(con, "targets", tibble(customer_id = 1:2, goal = c(7L, 2L)))
  run_mocked("SELECT o.customer_id, SUM(o.amount) / MAX(t.goal) AS pct FROM orders o JOIN targets t USING (customer_id) GROUP BY 1 ORDER BY 1",
             list(orders = orders), "postgres", target_dialect = "duckdb", con = con, strict_translation = TRUE)
})
try_it("non-strict, same query (silent?)", {
  con <- DBI::dbConnect(duckdb::duckdb()); DBI::dbWriteTable(con, "targets", tibble(customer_id = 1:2, goal = c(7L, 2L)))
  withCallingHandlers(
  run_mocked("SELECT o.customer_id, SUM(o.amount) / MAX(t.goal) AS pct FROM orders o JOIN targets t USING (customer_id) GROUP BY 1 ORDER BY 1",
             list(orders = orders), "postgres", target_dialect = "duckdb", con = con), warning = function(w) cat("WARNING:", conditionMessage(w), "\n"))
})
# Integer division where both sides are mock integer but after SUM? (Postgres SUM(int) -> bigint; bigint/bigint is integer div)
try_it("SUM(int)/COUNT(*) in postgres", run_mocked("SELECT SUM(amount) / COUNT(*) AS avg FROM orders", list(orders = orders), "postgres"))
try_it("plain 7/2 literal", run_mocked("SELECT 7 / 2 AS x", list(), "postgres"))
try_it("AVG on ints", run_mocked("SELECT AVG(amount) AS x FROM orders", list(orders = orders), "postgres"))
# performance
big <- tibble(customer_id = sample(1:500, 5000, TRUE), amount = round(runif(5000, 1, 500), 2), status = sample(c("paid","refunded"), 5000, TRUE))
t0 <- Sys.time(); r <- run_mocked("SELECT status, COUNT(*) AS n FROM orders GROUP BY 1 ORDER BY 1", list(orders = big), "postgres"); print(Sys.time() - t0); print(r)
big2 <- big[rep(1:5000, 10), ]
t0 <- Sys.time(); r <- try_it("50k rows", run_mocked("SELECT status, COUNT(*) AS n FROM orders GROUP BY 1 ORDER BY 1", list(orders = big2), "postgres")); print(Sys.time() - t0)
