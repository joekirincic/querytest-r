library(querytest); library(tibble)
inp <- tibble(name = c("back\\slash", "C:\\temp\\new"))
nchar(inp$name)
for (d in c("postgres", "snowflake", "duckdb")) {
  cat("--", d, "\n")
  cat(render_mocked("SELECT name FROM products", list(products = inp), d), "\n")
  o <- run_mocked("SELECT name, LENGTH(name) AS len FROM products", list(products = inp), d)
  print(o); print(nchar(o$name)); print(identical(o$name, inp$name))
}
