db <- tools::Rd_db("querytest")
for (n in names(db)) { cat("\n\n=====", n, "=====\n"); tools::Rd2txt(db[[n]], options=list(underline_titles=FALSE)) }
