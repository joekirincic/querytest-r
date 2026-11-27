t0 <- Sys.time()
res <- testthat::test_dir("suite/tests/testthat", reporter = "progress", stop_on_failure = FALSE)
cat("\nwall:", format(Sys.time() - t0), "\n")
