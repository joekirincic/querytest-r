library(querytest)
q <- "SELECT EXTRACT(epoch FROM TIMESTAMPTZ '2024-01-01 00:00:00+00') AS e FROM t"
m <- list(t = data.frame(ts = as.POSIXct("2024-01-01", tz = "UTC")))
s <- list(t = c(ts = "TIMESTAMPTZ"))
cat("gaps:\n"); print(translation_gaps(analyze(q, m, "postgres", schemas = s), "duckdb"))
cat("withCallingHandlers capture:\n")
w <- NULL; msgs <- NULL
x <- withCallingHandlers(render_mocked(q, m, "postgres", target_dialect = "duckdb", schemas = s),
  warning = function(c) { w <<- c(w, conditionMessage(c)); invokeRestart("muffleWarning") },
  message = function(c) { msgs <<- c(msgs, conditionMessage(c)); invokeRestart("muffleMessage") })
cat("R warnings:", length(w), " R messages:", length(msgs), "\n")
cat("strict_translation:\n")
print(tryCatch(render_mocked(q, m, "postgres", target_dialect = "duckdb", schemas = s, strict_translation = TRUE), error = function(e) conditionMessage(e)))
cat("suppressWarnings/suppressMessages:\n")
invisible(suppressMessages(suppressWarnings(render_mocked(q, m, "postgres", target_dialect = "duckdb", schemas = s))))
cat("done\n")
