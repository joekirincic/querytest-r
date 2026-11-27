library(querytest)
invisible(render_mocked("SELECT a FROM t", list(t = data.frame(a = 1L)), "duckdb"))
mk <- function(n) data.frame(id = seq_len(n), amt = round(runif(n, 1, 500), 2), s = sample(c("a","b"), n, TRUE))
cat("simple query: SELECT COUNT(*) FROM t (3 cols)\n")
for (n in c(250, 500, 1000, 2000, 3000)) {
  d <- mk(n)
  ta <- system.time(analyze("SELECT COUNT(*) AS n FROM t", list(t = d), "duckdb"))[["elapsed"]]
  tr <- system.time(s <- render_mocked("SELECT COUNT(*) AS n FROM t", list(t = d), "duckdb"))[["elapsed"]]
  con <- DBI::dbConnect(duckdb::duckdb())
  te <- system.time(DBI::dbGetQuery(con, s))[["elapsed"]]
  DBI::dbDisconnect(con, shutdown = TRUE)
  cat(sprintf("n=%5d analyze=%.2fs render=%.2fs exec_rendered_in_duckdb=%.2fs chars=%d  (%.2f ms/row render)\n", n, ta, tr, te, nchar(s), 1000*tr/n))
}
cat("\nsame n=1000, source postgres -> target duckdb (translation path)\n")
d <- mk(1000); print(system.time(render_mocked("SELECT COUNT(*) AS n FROM t", list(t = d), "postgres", target_dialect = "duckdb")))
