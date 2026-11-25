#!/bin/sh
# usage: ./run.sh script.R  -> writes script.out
R_LIBS="/private/tmp/claude-501/-Users-joe-Desktop-projects-ds-projects-querytest-r/ade3a71a-5e26-5602-82ac-31413a75f485/scratchpad/ux/lib" Rscript "$1" > "${1%.R}.out" 2>&1
cat "${1%.R}.out"
