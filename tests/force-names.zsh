#!/bin/zsh -f
# --force keeps the names typed in .speakers until the new run has succeeded.
source ${0:A:h}/lib.zsh
D=a.mp3.vtt.speakers
setup() { fresh f2$1; : > a.mp3; $T -i a.mp3 -s extract >/dev/null 2>&1; print -r -- "speaker 1: Alice" > $D/speakers.txt; }
names() { [[ $(<$D/speakers.txt) == "speaker 1: Alice" && -f $D/original.vtt ]]; }
clean() { [[ -z $(print -l .a.mp3.vtt.*(N)) ]]; }   # no backup or temp file left
for x in "" "-s extract"; do
  setup fail$x; FAKE_MODE=fail $T -i a.mp3 --force ${=x} >/dev/null 2>&1; rc=$?
  check "fail ${x:-plain}: names survive, nothing left over" '(( rc == 1 )) && names && clean'
  setup term$x; FAKE_MODE=slow FAKE_SLEEP=3 $T -i a.mp3 --force ${=x} >/dev/null 2>&1 & p=$!; sleep 1
  check "term ${x:-plain}: the old names stay in place while the run is busy" 'names'
  kill -TERM $p; wait $p; rc=$?
  check "term ${x:-plain}: rc=143, names survive, nothing left over" '(( rc == 143 )) && names && clean'
  setup int$x; FAKE_MODE=slow FAKE_SLEEP=3 $T -i a.mp3 --force ${=x} >/dev/null 2>&1 & p=$!; sleep 1
  kill -INT $p; wait $p; rc=$?
  check "int ${x:-plain}: rc=130, names survive, nothing left over" '(( rc == 130 )) && names && clean'
  setup kill$x; FAKE_MODE=slow FAKE_SLEEP=3 $T -i a.mp3 --force ${=x} >/dev/null 2>&1 & p=$!; sleep 1
  kill -KILL $p; wait $p; sleep 3
  check "kill -9 ${x:-plain}: names survive in place, nothing hidden" 'names && clean'
done
fresh f2model; : > a.mp3
HF_TOKEN=x $T -i a.mp3 --diarize_model 2>err; rc=$?
check "trailing --diarize_model: clear message" '(( rc == 1 )) && grep -q "diarize_model needs a value" err'
setup ok; $T -s none -i a.mp3 --force >/dev/null 2>&1; rc=$?
check "success plain: VTT rewritten, old dir removed" '(( rc == 0 )) && [[ ! -e $D ]] && grep -q SPEAKER_ a.mp3.vtt && clean'
setup okx; $T -i a.mp3 --force -s extract >/dev/null 2>&1; rc=$?
check "success extract: new dir, no typed names, no backup" '(( rc == 0 )) && grep -qx "speaker 1: " $D/speakers.txt && ! grep -q Alice $D/speakers.txt && clean'
setup ffx; FAKE_FFMPEG=fail $T -i a.mp3 --force -s extract >/dev/null 2>&1; rc=$?
check "ffmpeg fails after the new VTT, extract: VTT kept, old names gone with the old VTT, nothing left over" '(( rc == 1 )) && [[ -f a.mp3.vtt && ! -e $D ]] && clean'
setup nolab; FAKE_VTT=$W/nolab.vtt; print -l WEBVTT '' '00:00.000 --> 00:01.000' 'no label' > $FAKE_VTT
FAKE_VTT=$FAKE_VTT $T -i a.mp3 --force -s extract >/dev/null 2>&1; rc=$?
check "no labels, extract: old dir gone, no backup" '(( rc == 0 )) && [[ ! -e $D ]] && clean'
setup batch; : > b.mp3; FAKE_MODE=slow FAKE_SLEEP=3 $T -i a.mp3 b.mp3 --force -s extract >/dev/null 2>&1 & p=$!; sleep 1.5
kill -TERM $p; wait $p; rc=$?
check "batch TERM, extract: rc=143, names survive, nothing left over" '(( rc == 143 )) && names && clean'
