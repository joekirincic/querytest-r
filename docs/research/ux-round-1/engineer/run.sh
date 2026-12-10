#!/bin/sh
# usage: UX_LIB=<library with querytest in it> ./run.sh script.R  -> writes script.out
R_LIBS="${UX_LIB}" Rscript "$1" > "${1%.R}.out" 2>&1
cat "${1%.R}.out"
