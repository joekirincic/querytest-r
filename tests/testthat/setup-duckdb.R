# Several tests open their own DuckDB connection with `duckdb::duckdb()`.
# duckdb 1.5.5 and later print a storage notice for each one unless told where
# to keep extensions and secrets, so point them at a throwaway directory for
# the run, to keep the notice out of the test output (querytest-r#44). The
# default connection is quiet on its own; test-default-con.R checks that in
# fresh R processes, which this option does not reach.
withr::local_options(
  duckdb.home = withr::local_tempdir(.local_envir = testthat::teardown_env()),
  .local_envir = testthat::teardown_env()
)
