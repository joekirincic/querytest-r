library(querytest); library(tibble)
users  <- tibble(user_id = 1:2, signup_date = as.Date(c("2024-01-01", "2024-01-05")), last_login = Sys.time() - c(0, 3600))
orders <- tibble(order_id = 1:2, user_id = 1:2, order_date = as.Date(c("2024-01-02", "2024-01-09")))
sql <- "SELECT u.user_id, o.order_date - u.signup_date AS days_to_first FROM users u JOIN orders o USING (user_id) ORDER BY 1"
step <- function(schemas) tryCatch(run_mocked(sql, list(users = users, orders = orders), "postgres", schemas = schemas),
                                   error = function(e) conditionMessage(e))
step(NULL)
step(list(users = c(signup_date = "DATE")))
step(list(users = c(signup_date = "DATE", last_login = "TIMESTAMP")))
step(list(users = c(signup_date = "DATE", last_login = "TIMESTAMP"), orders = c(order_date = "DATE")))
