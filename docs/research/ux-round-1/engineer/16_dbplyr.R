library(querytest)
suppressPackageStartupMessages({library(dplyr); library(dbplyr)})
show <- function(label, expr) { cat("\n####", label, "\n"); r <- tryCatch(expr, error = function(e) {cat("ERROR class:", paste(class(e), collapse=", "), "\n"); cat(conditionMessage(e), "\n"); NULL}); if (!is.null(r)) print(r); invisible(r) }
# simulated postgres backend
lf <- lazy_frame(order_id = 1L, customer_id = 1L, amount = 1, updated_at = Sys.time(), con = simulate_postgres(), .name = "orders")
q <- lf |> group_by(order_id) |> slice_max(updated_at, n = 1, with_ties = FALSE) |> ungroup() |>
  group_by(customer_id) |> summarise(revenue = sum(amount, na.rm = TRUE), n = n())
s <- sql_render(q); cat(class(s), "\n"); cat(s, "\n")
m <- list(orders = data.frame(order_id = c(1L,1L,2L), customer_id = c(7L,7L,8L), amount = c(10, 12, 5),
  updated_at = as.POSIXct(c("2024-01-01","2024-01-02","2024-01-01"), tz="UTC")))
show("sql_render output passed straight in", run_mocked(s, m, "postgres", schemas = list(orders = c(updated_at = "TIMESTAMP")), strict = TRUE))
# schema-qualified via in_schema on a real duckdb con
con <- DBI::dbConnect(duckdb::duckdb()); DBI::dbExecute(con, "CREATE SCHEMA raw")
DBI::dbWriteTable(con, DBI::Id(schema = "raw", table = "orders"), m$orders)
tq <- tbl(con, I("raw.orders")) |> filter(amount > 6) |> count(customer_id)
s2 <- sql_render(tq); cat("\n", s2, "\n")
show("dbplyr duckdb in_schema + mock", run_mocked(s2, list(`raw.orders` = m$orders[1,]), "duckdb", con = con, strict = TRUE, schemas = list(`raw.orders` = c(updated_at = "TIMESTAMP"))))
show("analyze on dbplyr sql (quoted idents)", analyze(s2, list(`raw.orders` = m$orders), "duckdb"))
tq2 <- tbl(con, in_schema("raw", "orders")) |> count(customer_id)
s3 <- sql_render(tq2); cat("\n", s3, "\n")
show("in_schema() quoting", analyze(s3, list(`raw.orders` = m$orders), "duckdb"))
DBI::dbDisconnect(con, shutdown = TRUE)
