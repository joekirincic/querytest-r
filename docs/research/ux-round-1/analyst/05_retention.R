library(querytest)
library(tibble)
# 7-day retention by weekly signup cohort, Postgres
sql_pg <- "
WITH firsts AS (
  SELECT user_id,
         MIN(event_ts) AS first_seen
  FROM events
  GROUP BY user_id
),
activity AS (
  SELECT e.user_id,
         f.first_seen,
         e.event_ts,
         ROW_NUMBER() OVER (PARTITION BY e.user_id ORDER BY e.event_ts) AS rn
  FROM events e
  JOIN firsts f USING (user_id)
)
SELECT DATE_TRUNC('week', first_seen)::date AS cohort_week,
       COUNT(DISTINCT user_id) AS cohort_size,
       COUNT(DISTINCT CASE WHEN event_ts >= first_seen + INTERVAL '1 day'
                            AND event_ts <  first_seen + INTERVAL '8 days'
                           THEN user_id END) AS retained_d7,
       ROUND(100.0 * COUNT(DISTINCT CASE WHEN event_ts >= first_seen + INTERVAL '1 day'
                            AND event_ts <  first_seen + INTERVAL '8 days'
                           THEN user_id END) / COUNT(DISTINCT user_id), 1) AS pct_retained
FROM activity
GROUP BY 1
ORDER BY 1
"
ts <- function(x) as.POSIXct(x, tz = "UTC")
events <- tribble(
  ~user_id, ~event_ts,
  1L, ts("2024-03-04 09:00:00"),   # mon signup
  1L, ts("2024-03-06 09:00:00"),   # retained
  2L, ts("2024-03-05 10:00:00"),   # signup
  2L, ts("2024-03-05 11:00:00"),   # same day, not retained
  3L, ts("2024-03-06 10:00:00"),   # signup
  3L, ts("2024-03-20 10:00:00"),   # too late
  4L, ts("2024-03-11 10:00:00")    # next week, alone
)
sch <- list(events = c(event_ts = "TIMESTAMP"))
print(run_mocked(sql_pg, list(events = events), "postgres", schemas = sch))
print(run_mocked(sql_pg, list(events = events), "postgres", schemas = sch, select_cte = "firsts"))
plan <- analyze(sql_pg, list(events = events), "postgres", schemas = sch)
print(plan)
print(translation_gaps(plan, "duckdb"))

# Snowflake version
sql_sf <- "
WITH firsts AS (
  SELECT user_id, MIN(event_ts) AS first_seen FROM events GROUP BY user_id
)
SELECT DATE_TRUNC('week', f.first_seen)::date AS cohort_week,
       COUNT(DISTINCT f.user_id) AS cohort_size,
       COUNT(DISTINCT IFF(DATEDIFF('day', f.first_seen, e.event_ts) BETWEEN 1 AND 7, e.user_id, NULL)) AS retained_d7,
       DIV0(retained_d7, cohort_size) AS rate
FROM firsts f
JOIN events e ON e.user_id = f.user_id
GROUP BY 1
ORDER BY 1
"
r <- tryCatch(run_mocked(sql_sf, list(events = events), "snowflake", schemas = sch), error = function(e) {print(class(e)); print(e)})
print(r)
cat(render_mocked(sql_sf, list(events = events), "snowflake", target_dialect = "duckdb", schemas = sch), "\n")

# QUALIFY in snowflake: latest event per user
sql_q <- "SELECT user_id, event_ts FROM events QUALIFY ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY event_ts DESC) = 1 ORDER BY user_id"
print(run_mocked(sql_q, list(events = events), "snowflake", schemas = sch))
