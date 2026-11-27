#!/bin/sh
# usage: ./run.sh script.R  -> writes script.out
f="$1"; o="${f%.R}.out"
R_LIBS="/private/tmp/claude-501/-Users-joe-Desktop-projects-ds-projects-querytest-r/ade3a71a-5e26-5602-82ac-31413a75f485/scratchpad/ux/lib" Rscript -e "options(warn=1); source('$f', echo=TRUE, max.deparse.length=Inf, keep.source=TRUE)" > "$o" 2>&1
cat "$o"
