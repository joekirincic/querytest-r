library(querytest)
for (k in c("raw orders", "raw.", "a;b", "raw.orders.extra.x")) {
  cat("\n## key:", k, "\n")
  r <- tryCatch(analyze("SELECT * FROM raw.orders", setNames(list(data.frame(a=1L)), k), "postgres"), error = function(e) { cat(class(e)[1], ":", conditionMessage(e), "\n"); NULL })
  if (!is.null(r)) print(r)
}
