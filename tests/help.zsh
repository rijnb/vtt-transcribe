#!/bin/zsh -f
# The help text.
source ${0:A:h}/lib.zsh
fresh help; : > a.mp3
$T -i a.mp3 --no-diarize -h >out 2>&1; rc=$?
check "-h after the options shows the help, rc=0" '(( rc == 0 )) && grep -q "^Usage:" out'
check "help says macOS only" '$T -h | grep -q "macOS only"'
check "help says the options and -i come in any order" '$T -h | grep -qi "any order"'
$T -h | awk '/^  -/ && NF > 1 { if (match($0, /^  [^ ].*[^ ]  +/)) print RLENGTH }' | sort -u > cols
check "option descriptions start in 1 column ($(tr '\n' ' ' < cols))" '(( $(wc -l < cols) == 1 ))'
$T -h | grep -q -- '-v, --verbose' && $T -h | grep -q -- '-d, --date' && $T -h | grep -q -- '-s, --speakers' && $T -h | grep -q -- '-i, --input'
check "help lists the short and long forms" '(( ! $? ))'
