db <- tools::Rd_db("querytest")
cat("TOPICS:", names(db), "\n\n")
for (n in names(db)) { cat("=====", n, "=====\n"); tools::Rd2txt(db[[n]], options = list(underline_titles = FALSE)); cat("\n") }
