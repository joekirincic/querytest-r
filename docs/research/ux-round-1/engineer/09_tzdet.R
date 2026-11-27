library(querytest)
x <- data.frame(id = 1L, ts = as.POSIXct("2024-03-10 06:00:00"))   # no tz=, as people write it
cat("TZ=", Sys.getenv("TZ"), "\n")
cat(render_mocked("SELECT * FROM t", list(t = x), "postgres", schemas = list(t = c(ts = "TIMESTAMP"))), "\n")
out <- run_mocked("SELECT ts, EXTRACT(hour FROM ts) AS h FROM t", list(t = x), "postgres", schemas = list(t = c(ts = "TIMESTAMP")))
print(out); print(attr(out$ts, "tzone"))
x2 <- data.frame(id = 1L, ts = as.POSIXct("2024-03-10 06:00:00", tz = "UTC"))
cat(render_mocked("SELECT * FROM t", list(t = x2), "postgres", schemas = list(t = c(ts = "TIMESTAMPTZ"))), "\n")
