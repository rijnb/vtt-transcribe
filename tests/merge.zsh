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
check "(c) merging again after a full merge: rc=0, already merged" '(( rc == 0 )) && grep -q "^Already merged: " o3'
print -l 'speaker 1: Cy' 'speaker 2: Di' > b.mp3.vtt.speakers/speakers.txt
rm b.mp3
$T -i a.mp3 b.mp3 -s merge >o4 2>e4; rc=$?; sed 's/^/  4 out| /' o4 e4
check "(e)+(c) directory rerun, a merged, b's audio gone: rc=0, b named" '(( rc == 0 )) && grep -q "^\[Cy\]" b.mp3.vtt'
$T -h | grep -qi 'by hand'; check "(d) help says to edit the VTT by hand only after naming" '(( ! $? ))'
# The VTT deleted and the .speakers directory left: the hint to merge first works, as the merge
# writes the VTT again from original.vtt.
fresh g7gone; : > a.mp3; $T -i a.mp3 -s extract -d relative </dev/null >/dev/null 2>&1
print -l 'speaker 1: Ann' 'speaker 2: Bob' > $S
rm a.mp3.vtt; chmod 640 a.mp3.vtt.speakers/original.vtt
$T -i a.mp3 -s extract -d relative </dev/null >o5 2>e5
cmd=$(sed -n 's/.*merge them first with: [^ ]* \(-s merge -i [^,]*\),.*/\1/p' e5)
$T ${(z)cmd} >o6 2>e6; rc=$?; sed 's/^/  6 out| /' o6 e6
check "VTT gone, .speakers left: the hinted merge ($cmd) writes the VTT with the names" \
  '[[ -n $cmd ]] && (( rc == 0 )) && grep -q "^\[Ann\]" a.mp3.vtt && grep -q "^\[Bob\]" a.mp3.vtt && [[ ! -e a.mp3.vtt.speakers && $(/usr/bin/stat -f %Lp a.mp3.vtt) == 640 ]]'
fresh g7gone2; : > a.mp3; $T -i a.mp3 -s extract -d relative </dev/null >/dev/null 2>&1
print -l 'speaker 1: Ann' 'speaker 2: Bob' > $S; rm a.mp3.vtt
$T -s merge-keep-files -i a.mp3.vtt >o7 2>e7; rc=$?
check "VTT gone, merge -i the .vtt itself: written" '(( rc == 0 )) && grep -q "^\[Ann\]" a.mp3.vtt'
# Merge given the .speakers directory itself, as tab completion gives it.
fresh g7dir; : > a.mp3; $T -i a.mp3 -s extract -d relative </dev/null >/dev/null 2>&1
for d in a.mp3.vtt.speakers a.mp3.vtt.speakers/ ./a.mp3.vtt.speakers//; do
  print -l "speaker 1: Ann $d" 'speaker 2: Bob' > $S
  $T -s merge-keep-files -i $d >o8 2>e8; rc=$?; sed 's/^/  8 err| /' e8
  check "merge -i $d: merges into a.mp3.vtt" '(( rc == 0 )) && grep -qF "[Ann $d]" a.mp3.vtt && grep -q "Wrote: .*a.mp3.vtt with 2 of 2" o8'
done
# N of M counts the speakers in the VTT: a label without a line counts, a line without a label not.
fresh g7count; : > a.mp3; $T -i a.mp3 -s extract -d relative </dev/null >/dev/null 2>&1
print -l '# x' 'speaker 1: Ann' > $S
$T -s merge-keep-files -i a.mp3 >o9 2>e9; rc=$?; sed 's/^/  9 out| /' o9 e9
check "a label with no line: 1 of 2, and says to add the line" \
  '(( rc == 1 )) && grep -q "with 1 of 2 speakers named$" o9 && grep -qF "speaker 2 has no line in ./a.mp3.vtt.speakers/speakers.txt; add \"speaker 2: \"" e9 && ! grep -q "no name yet" e9'
print -l 'speaker 1: Ann' 'speaker 2: Bob' 'speaker 3: Cy' > $S
$T -s merge-keep-files -i a.mp3 >o9 2>e9; rc=$?
check "a line with no label in the VTT: 2 of 2" '(( rc == 0 )) && grep -q "with 2 of 2 speakers named$" o9'
print -l 'speaker 1:' > $S
$T -s merge-keep-files -i a.mp3 >o9 2>e9; rc=$?; sed 's/^/  9 err| /' e9
check "an empty name and a missing line: both said" \
  '(( rc == 1 )) && grep -q "speaker 1 has no name yet" e9 && grep -q "speaker 2 has no line" e9 && grep -q "with 0 of 2 speakers named$" o9'
# A VTT without labels and without a .speakers directory, such as one from --no-diarize, was
# never merged: there is nothing to merge. One with names in it is already merged (see (c)).
fresh g7nolab; : > a.mp3
FAKE_VTT=$TESTS/fixtures/nolab.vtt $T -i a.mp3 --no-diarize -d relative </dev/null >/dev/null 2>&1
$T -s merge -i a.mp3 >o10 2>e10; rc=$?; sed 's/^/  10 out| /' o10 e10
check "no labels, no .speakers: nothing to merge, not already merged" \
  '(( rc == 0 )) && grep -qx "Nothing to merge: no speaker labels in ./a.mp3.vtt" o10 && ! grep -q "already merged" o10'
# An editor that saves speakers.txt with a UTF-8 BOM puts it before the first line.
fresh g7bom; : > a.mp3; $T -i a.mp3 -s extract -d relative </dev/null >/dev/null 2>&1
for first in '# a comment' 'speaker 1: Ann'; do
  { printf '\xef\xbb\xbf'; print -l -- $first 'speaker 1: Ann' 'speaker 2: Bob' | awk '!seen[$0]++'; } > $S
  for loc in C en_US.UTF-8; do
    LC_ALL=$loc $T -s merge-keep-files -i a.mp3 >o11 2>e11; rc=$?; sed 's/^/  11 err| /' e11
    check "BOM before \"$first\", LC_ALL=$loc: merged" '(( rc == 0 )) && grep -q "^\[Ann\]" a.mp3.vtt && grep -q "^\[Bob\]" a.mp3.vtt'
  done
done
