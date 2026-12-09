#!/bin/zsh -f
# An existing ./X.vtt or ./X.vtt.speakers stops the run before the tool and token checks, and a batch checks every file up front.
source ${0:A:h}/lib.zsh
export FAKE_HFLOG=$W/f6.hf
run() { rm -f $FAKE_HFLOG; "$@" > out 2>&1; rc=$?; }
fresh f6a; : > a.mp3; : > a.mp3.vtt
run env PATH=/usr/bin:/bin $T -i a.mp3
check "single, VTT exists, no whisperx on PATH: the VTT is named" '(( rc == 1 )) && grep -q "a.mp3.vtt exists; use --force" out && ! grep -q "whisperx not found" out'
run $T -i a.mp3
check "single, VTT exists: no access check" '(( rc == 1 )) && [[ ! -e $FAKE_HFLOG ]]'
fresh f6b; : > a.mp3; mkdir a.mp3.vtt.speakers
run $T -i a.mp3 --speakers extract
check "single, .speakers exists: named, no access check" '(( rc == 1 )) && grep -q "a.mp3.vtt.speakers exists and may hold names you typed" out && [[ ! -e $FAKE_HFLOG ]]'
fresh f6c; : > a.mp3; : > b.mp3; : > c.mp3; mkdir b.mp3.vtt.speakers
run $T -i a.mp3 b.mp3 c.mp3
check "batch, 2nd file's .speakers exists: stops before any file, no access check" '(( rc == 1 )) && grep -q "b.mp3.vtt.speakers exists" out && ! grep -q "^\[1/3\]" out && [[ ! -e a.mp3.vtt && ! -e $FAKE_HFLOG ]]'
fresh f6d; : > a.mp3; : > b.mp3; : > b.mp3.vtt
run $T -i a.mp3 b.mp3 --force
check "batch with --force: both written" '(( rc == 0 )) && grep -q hello a.mp3.vtt && grep -q hello b.mp3.vtt'
# Names typed but not merged, then extract (or a plain run) again: the .speakers directory is
# named, not the VTT, and the merge it suggests puts the names in.
fresh f6e; : > a.mp3
$T -i a.mp3 -s extract >/dev/null 2>&1
print -l 'speaker 1: Ann' 'speaker 2: Bob' > a.mp3.vtt.speakers/speakers.txt
for x in "-s extract" ""; do
  run $T -i a.mp3 ${=x}
  check "names typed, ${x:-plain} again: says to merge first, names kept" '(( rc == 1 )) && grep -q "may hold names you typed; merge them first with: ${T:t} -s merge -i a.mp3, or use --force" out && ! grep -q "a.mp3.vtt exists" out && grep -qx "speaker 1: Ann" a.mp3.vtt.speakers/speakers.txt'
done
cmd=$(sed -n 's/.*merge them first with: [^ ]* \(-s merge -i [^,]*\),.*/\1/p' out)
run $T ${(z)cmd}
check "the suggested merge ($cmd) puts the typed names in the VTT" '(( rc == 0 )) && grep -q "^\[Ann\]" a.mp3.vtt && grep -q "^\[Bob\]" a.mp3.vtt'
