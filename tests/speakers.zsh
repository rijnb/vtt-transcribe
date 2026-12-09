#!/bin/zsh -f
# --speakers MODE: extract, merge, merge-keep-files, their errors, and what a merge refuses.
source ${0:A:h}/lib.zsh
export FAKE_ARGV=$W/n2.argv
go() { rm -f $FAKE_ARGV; $T "$@" </dev/null >out 2>err; rc=$?; }

# -s / --speakers
fresh n2s; : > a.mp3
go -s extract -i a.mp3
check "-s extract: VTT, clips and speakers.txt" '(( rc == 0 )) && [[ -f "a.mp3.vtt.speakers/speaker 1, clip 1.mp3" && -f a.mp3.vtt.speakers/speakers.txt && -f a.mp3.vtt.speakers/original.vtt ]]'
check "-s extract: the next command is printed in the new form" 'grep -q "^  ${T:t} -s merge -i a.mp3" out'
check "-s extract: it says the merge deletes the directory, speakers.txt included, not just the clips" \
  'grep -q "deletes ./a.mp3.vtt.speakers/, speakers.txt included" out && grep -q "merge-keep-files" out && ! grep -qi "delete the clips" out'
print -l 'speaker 1: Ann' 'speaker 2: Bob' > a.mp3.vtt.speakers/speakers.txt
go -s merge -i a.mp3
check "-s merge: names merged, directory deleted" '(( rc == 0 )) && grep -q "^\[Ann\]" a.mp3.vtt && [[ ! -e a.mp3.vtt.speakers ]]'
rm -rf -- a.mp3.vtt*(N); go --speakers extract -i a.mp3
check "--speakers extract" '(( rc == 0 )) && [[ -d a.mp3.vtt.speakers ]]'
print -l 'speaker 1: Ann' 'speaker 2: Bob' > a.mp3.vtt.speakers/speakers.txt
go --speakers merge-keep-files -i a.mp3
check "--speakers merge-keep-files: names merged, directory kept" '(( rc == 0 )) && grep -q "^\[Bob\]" a.mp3.vtt && [[ -f a.mp3.vtt.speakers/speakers.txt && -f a.mp3.vtt.speakers/original.vtt ]]'
print -l 'speaker 1: Cy' 'speaker 2: Di' > a.mp3.vtt.speakers/speakers.txt
go -s merge-keep-files -i a.mp3
check "-s merge-keep-files again from original.vtt: renamed, directory kept" '(( rc == 0 )) && grep -q "^\[Cy\]" a.mp3.vtt && ! grep -q "^\[Ann\]" a.mp3.vtt && [[ -d a.mp3.vtt.speakers ]]'
go -s merge -i a.mp3
check "-s merge after keep: removes the directory" '(( rc == 0 )) && [[ ! -e a.mp3.vtt.speakers ]]'
go -s bogus -i a.mp3
check "-s with an unknown mode: error" '(( rc == 1 )) && grep -q "extract, merge or merge-keep-files, not: bogus" err'
go -s extract -s merge -i a.mp3
check "-s twice with different modes: error naming both" '(( rc == 1 )) && grep -q "1 mode, not both extract and merge" err'
go -s merge -s merge-keep-files -i a.mp3
check "-s merge then merge-keep-files: error names the value the user types" '(( rc == 1 )) && grep -q "not both merge and merge-keep-files" err'
go -s
check "-s without a value: error" '(( rc == 1 )) && grep -q "needs a value" err'
rm -rf -- a.mp3.vtt*(N); go -s extract -s extract -i a.mp3
check "-s twice with the same mode is fine" '(( rc == 0 )) && [[ -d a.mp3.vtt.speakers ]]'
rm -rf -- a.mp3.vtt*(N); go -s extract --no-diarize -i a.mp3
check "-s extract with --no-diarize: error" '(( rc == 1 )) && grep -q "extract needs speaker separation" err && [[ ! -e a.mp3.vtt ]]'
rm -rf -- a.mp3.vtt*(N); go -s extract -i a.mp3; print -l 'speaker 1: A' 'speaker 2: B' > a.mp3.vtt.speakers/speakers.txt
for opt in "-d relative" "--date none" "-d auto" "--force" "--verbose" "--no-diarize" "--language nl"; do
  go -s merge ${=opt} -i a.mp3
  check "merge refuses $opt" '(( rc == 1 )) && grep -q "a merge does not transcribe, so it takes no: ${opt%% *}" err && [[ -d a.mp3.vtt.speakers ]]'
done
go -s merge-keep-files -d relative -i a.mp3
check "merge-keep-files refuses -d, too" '(( rc == 1 )) && grep -q "takes no: -d" err'

# batch with modes: each file in its own run
fresh n2b; : > a.mp3; : > b.mp3
go -s extract -i a.mp3 b.mp3
check "batch -s extract: both directories" '(( rc == 0 )) && [[ -d a.mp3.vtt.speakers && -d b.mp3.vtt.speakers ]]'
print -l 'speaker 1: A' 'speaker 2: B' | tee a.mp3.vtt.speakers/speakers.txt > b.mp3.vtt.speakers/speakers.txt
go -s merge-keep-files -i a.mp3 b.mp3
check "batch -s merge-keep-files: both merged, both directories kept" '(( rc == 0 )) && grep -q "^\[A\]" a.mp3.vtt && grep -q "^\[A\]" b.mp3.vtt && [[ -d a.mp3.vtt.speakers && -d b.mp3.vtt.speakers ]]'
