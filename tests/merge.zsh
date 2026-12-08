#!/bin/zsh -f
# Merging names.
source ${0:A:h}/lib.zsh
fresh g7; : > a.mp3; : > b.mp3
$T -i a.mp3 b.mp3 -s extract --date '2026-01-02 10:00:00' </dev/null >/dev/null 2>&1
S=a.mp3.vtt.speakers/speakers.txt
print -l 'speaker 1: Ann' 'speaker 2:' > $S
$T -i a.mp3 -s merge >o1 2>e1; rc=$?; sed 's/^/  1 out| /' o1; sed 's/^/  1 err| /' e1
check "(a) partial: rc=1, result printed on stdout, error says the VTT was rewritten" '(( rc == 1 )) && [[ -s o1 ]] && grep -q "^\[Ann\]" a.mp3.vtt'
check "(b) count says 1 of 2" 'grep -q "1 of 2" o1 e1'
print -l 'speaker 1: Anna' 'speaker 2: Bob' > $S
$T -i a.mp3 -s merge >o2 2>e2; rc=$?; sed 's/^/  2 out| /' o2; sed 's/^/  2 err| /' e2
check "(b) count says 2 of 2 after naming the rest" '(( rc == 0 )) && grep -q "2 of 2" o2'
check "(d) corrected name: Anna, not Ann; clock times kept" 'grep -q "^\[Anna\]" a.mp3.vtt && ! grep -q "^\[Ann\]" a.mp3.vtt && grep -q "^10:00:00.000 -->" a.mp3.vtt'
$T -i a.mp3 -s merge >o3 2>e3; rc=$?; sed 's/^/  3 out| /' o3; sed 's/^/  3 err| /' e3
check "(c) merging again after a full merge: rc=0, already merged" '(( rc == 0 )) && grep -q "already merged" o3'
print -l 'speaker 1: Cy' 'speaker 2: Di' > b.mp3.vtt.speakers/speakers.txt
rm b.mp3
$T -i a.mp3 b.mp3 -s merge >o4 2>e4; rc=$?; sed 's/^/  4 out| /' o4 e4
check "(e)+(c) folder rerun, a merged, b's audio gone: rc=0, b named" '(( rc == 0 )) && grep -q "^\[Cy\]" b.mp3.vtt'
$T -h | grep -qi 'by hand'; check "(d) help says to edit the VTT by hand only after naming" '(( ! $? ))'
