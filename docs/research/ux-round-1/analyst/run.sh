#!/bin/sh
# usage: UX_LIB=<library with querytest in it> ./run.sh script.R  -> writes script.out
f="$1"; o="${f%.R}.out"
R_LIBS="${UX_LIB}" Rscript -e "options(warn=1); source('$f', echo=TRUE, max.deparse.length=Inf, keep.source=TRUE)" > "$o" 2>&1
cat "$o"
