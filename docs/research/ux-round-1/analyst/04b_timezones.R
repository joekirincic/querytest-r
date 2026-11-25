library(querytest)
library(tibble)
orders <- tibble(
  order_id = 1:2,
  created_at = as.POSIXct(c("2024-01-31 23:30:00", "2024-02-01 00:30:00"), tz = "America/New_York")
)
out <- run_mocked("SELECT * FROM orders", list(orders = orders), "postgres", schemas = list(orders = c(created_at = "TIMESTAMP")))
attr(out$created_at, "tzone")
format(out$created_at, tz = "UTC", usetz = TRUE)
format(orders$created_at, tz = "UTC", usetz = TRUE)
isTRUE(all.equal(out$created_at, orders$created_at))
all.equal(out$created_at, orders$created_at)
# Sys.time() in local tz
ev <- tibble(id = 1L, ts = Sys.time())
cat(render_mocked("SELECT * FROM ev", list(ev = ev), "postgres", schemas = list(ev = c(ts = "TIMESTAMP"))), "\n")
# lowercase / postgres-ish type names
r <- tryCatch(run_mocked("SELECT * FROM ev", list(ev = ev), "postgres", schemas = list(ev = c(ts = "timestamp without time zone"))), error = function(e) print(e))
r <- tryCatch(run_mocked("SELECT * FROM ev", list(ev = ev), "postgres", schemas = list(ev = c(ts = "timestamp_ntz"))), error = function(e) print(e))
r
r <- tryCatch(run_mocked("SELECT * FROM ev", list(ev = ev), "postgres", schemas = list(ev = c(ts = "datetime"))), error = function(e) print(e))
r
r <- tryCatch(run_mocked("SELECT * FROM ev", list(ev = ev), "postgres", schemas = list(ev = c(ts = "TIMESTMAP"))), error = function(e) print(e))
# schema as list instead of named char vector
r <- tryCatch(run_mocked("SELECT * FROM ev", list(ev = ev), "postgres", schemas = list(ev = list(ts = "TIMESTAMP"))), error = function(e) print(e))
r
# schema with wrong table key
r <- tryCatch(run_mocked("SELECT * FROM ev", list(ev = ev), "postgres", schemas = list(evv = c(ts = "TIMESTAMP"))), error = function(e) print(e))
# schema naming column that doesnt exist
r <- tryCatch(run_mocked("SELECT * FROM ev", list(ev = ev), "postgres", schemas = list(ev = c(ts = "TIMESTAMP", tss = "DATE"))), error = function(e) print(e))
# schema as unnamed c()
r <- tryCatch(run_mocked("SELECT * FROM ev", list(ev = ev), "postgres", schemas = c(ts = "TIMESTAMP")), error = function(e) print(e))
