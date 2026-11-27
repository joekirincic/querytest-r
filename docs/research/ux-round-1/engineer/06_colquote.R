library(querytest)
for (d in c("postgres","bigquery","snowflake","redshift")) {
  cat("==", d, "\n")
  cat(tryCatch(render_mocked('SELECT "OrderId" FROM t', list(t = data.frame(OrderId = 1L, `select` = 2L, `1abc` = 3L, check.names = FALSE)), "postgres", target_dialect = d), error=function(e) paste("ERROR", class(e)[1], conditionMessage(e))), "\n")
}
