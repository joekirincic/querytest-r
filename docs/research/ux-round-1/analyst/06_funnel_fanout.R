library(querytest)
library(tibble)
library(dplyr)
sessions <- tribble(
  ~session_id, ~user_id, ~channel,
  "s1", 1L, "paid_search",
  "s2", 2L, "organic",
  "s3", 3L, "organic",
  "s4", NA, "organic"      # anonymous session
)
cart_adds <- tribble(
  ~session_id, ~sku,
  "s1", "A",
  "s1", "B",     # two adds in the same session
  "s2", "A"
)
purchases <- tribble(
  ~session_id, ~order_id, ~amount,
  "s1", 101L, 40,
  "s3", 102L, NA      # missing amount
)
funnel_sql <- "
SELECT s.channel,
       COUNT(DISTINCT s.session_id) AS sessions,
       COUNT(DISTINCT c.session_id) AS added_to_cart,
       COUNT(DISTINCT p.session_id) AS purchased,
       SUM(p.amount)                AS revenue
FROM sessions s
LEFT JOIN cart_adds c ON c.session_id = s.session_id
LEFT JOIN purchases p ON p.session_id = s.session_id
GROUP BY s.channel
ORDER BY s.channel
"
m <- list(sessions = sessions, cart_adds = cart_adds, purchases = purchases)
out <- run_mocked(funnel_sql, m, "postgres", strict = TRUE)
out
# Planted bug: SUM(p.amount) is fanned out by cart_adds join -> paid_search revenue should be 40, will be 80
expected <- tibble(channel = c("organic", "paid_search"), sessions = c(3, 1), added_to_cart = c(1, 1), purchased = c(1, 1), revenue = c(NA, 40))
all.equal(as_tibble(out), expected)
testthat::expect_equal(out$revenue, c(NA, 40))
