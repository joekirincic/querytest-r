setwd("tests")
testthat::test_file("test-monthly-revenue.R", reporter = "progress")
