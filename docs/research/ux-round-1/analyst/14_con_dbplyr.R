library(querytest); library(tibble); library(dplyr, warn.conflicts = FALSE)
try_it <- function(label, expr) {
  cat("\n#####", label, "\n")
  r <- tryCatch(expr, error = function(e) { cat("CLASS:", paste(class(e), collapse = ", "), "\n"); cat(conditionMessage(e), "\n"); invisible(NULL) })
  if (!is.null(r)) print(r)
}
con <- DBI::dbConnect(duckdb::duckdb())
DBI::dbWriteTable(con, "products", tibble(sku = c("A", "B"), category = c("mugs", "tvs")))
orders <- tibble(order_id = 1:3, sku = c("A", "A", "B"), amount = c(10, 12, 300))
pg_sql <- "SELECT p.category, SUM(o.amount)::numeric AS rev FROM orders o JOIN products p USING (sku) GROUP BY 1 ORDER BY 1"
try_it("postgres sql on duckdb con, no target", run_mocked(pg_sql, list(orders = orders), "postgres", con = con))
try_it("postgres sql on duckdb con, target duckdb", run_mocked(pg_sql, list(orders = orders), "postgres", target_dialect = "duckdb", con = con))
# Postgres connection object without server -> can't. Simulate: RPostgres conn not possible.
# dbplyr: build a query with dplyr, test it
lazy <- tbl(con, "orders_placeholder_does_not_exist") |> try(silent = TRUE)
# typical: I'd build against a simulated postgres connection
sim <- dbplyr::simulate_postgres()
lz <- dbplyr::lazy_frame(order_id = integer(), sku = character(), amount = double(), con = sim, .name = "orders")
q <- lz |> group_by(sku) |> summarise(rev = sum(amount, na.rm = TRUE), n = n()) |> arrange(sku) |> dbplyr::sql_render()
print(class(q)); cat(q, "\n")
try_it("dbplyr sql object", run_mocked(q, list(orders = orders), "postgres"))
try_it("dbplyr sql as.character", run_mocked(as.character(q), list(orders = orders), "postgres"))
# glue-templated SQL with params
start <- as.Date("2024-01-01")
tmpl <- "SELECT COUNT(*) AS n FROM events WHERE event_date >= {start}"
try_it("glue_sql with Date param", run_mocked(glue::glue_sql(tmpl, .con = con), list(events = tibble(event_date = as.Date(c("2023-12-31","2024-01-02")))), "postgres", schemas = list(events = c(event_date = "DATE"))))
try_it("raw template with placeholder", run_mocked(tmpl, list(events = tibble(x = 1L)), "postgres"))
try_it("$1 parameter", run_mocked("SELECT COUNT(*) AS n FROM events WHERE x > $1", list(events = tibble(x = 1:3)), "postgres"))
try_it("tibble out?", class(run_mocked("SELECT 1 AS x", list(), "postgres")))
try_it("explain: mock data.table", { if (requireNamespace("data.table", quietly=TRUE)) run_mocked("SELECT * FROM t", list(t = data.table::data.table(x=1:2)), "postgres") else "no data.table"})
DBI::dbDisconnect(con, shutdown = TRUE)
