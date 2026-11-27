library(querytest)
show <- function(label, expr) { cat("\n####", label, "\n"); r <- tryCatch(expr, error = function(e) {cat("ERROR class:", paste(class(e), collapse=", "), "\n"); cat(conditionMessage(e), "\n"); NULL}); if (!is.null(r)) { print(r); str(r) }; invisible(r) }
sql <- readLines("sql/fct_orders_incremental.sql")
ts <- function(x) as.POSIXct(x, tz = "UTC")
orders <- data.frame(order_id = 1:3, customer_id = c(3000000001, 3000000001, 7),   # BIGINT ids written as doubles, as they'd come from a CSV
                     amount = c(10, 20.005, 30), updated_at = ts(c("2024-01-01", "2024-02-01", "2024-03-01")))
fct <- data.frame(updated_at = ts("2024-01-15"))
scd <- data.frame(customer_id = c(3000000001, 3000000001), segment = c("smb", "ent"),
                  valid_from = ts(c("2023-01-01", "2024-01-20")), valid_to = ts(c("2024-01-20", NA)))
sch <- list(`raw.orders` = c(updated_at = "TIMESTAMP"), `analytics.fct_orders` = c(updated_at = "TIMESTAMP"),
            `analytics.dim_customer_scd` = c(valid_from = "TIMESTAMP", valid_to = "TIMESTAMP"))
mocks <- list(`raw.orders` = orders, `analytics.fct_orders` = fct, `analytics.dim_customer_scd` = scd)
show("incremental run (ids as doubles, no id schema)", run_mocked(sql, mocks, "postgres", schemas = sch, strict = TRUE))
sch2 <- sch; sch2$`raw.orders` <- c(sch2$`raw.orders`, customer_id = "BIGINT", amount = "NUMERIC"); sch2$`analytics.dim_customer_scd` <- c(sch2$`analytics.dim_customer_scd`, customer_id = "BIGINT")
show("incremental run (ids pinned BIGINT, amount NUMERIC)", run_mocked(sql, mocks, "postgres", schemas = sch2, strict = TRUE))
show("first run: empty target table", run_mocked(sql, modifyList(mocks, list(`analytics.fct_orders` = fct[0, , drop = FALSE])), "postgres", schemas = sch, strict = TRUE))
show("Redshift dialect, same model", run_mocked(sql, mocks, "redshift", schemas = sch2, strict = TRUE))
show("BigQuery: CAST AS VARCHAR invalid in BQ -> does parse catch it?", analyze(sql, mocks, "bigquery", schemas = sch))
