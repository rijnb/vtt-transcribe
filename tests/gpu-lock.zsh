#!/bin/zsh -f
# One transcription on the GPU at a time, across runs: a second run waits for the first.
# Two at once can hang the Apple GPU's driver, and macOS then kills WindowServer.
source ${0:A:h}/lib.zsh
zmodload zsh/datetime
export FAKE_DEVLOG=$W/gl.dev FAKE_SPANLOG=$W/gl.span
# The order in which the WhisperX of 2 runs started and ended. This tells whether one waited for
# the other, which the total time does not: the script itself adds up to a second to a run.
spans() { print -r -- ${(f)"$(<$FAKE_SPANLOG)"}; }
IN_TURN="start end start end" TOGETHER="start start end end"
# await CONDITION: until it holds, for at most 10 s. A fixed sleep is too short on a busy machine.
await() { repeat 200; do eval "$1" && return; sleep 0.05; done; print "  gave up waiting for: $1"; }
started() { [[ -f $FAKE_DEVLOG ]] && wc -l < $FAKE_DEVLOG | tr -d ' ' || print 0; }
# both NAME ARGS...: two runs of 2 s each in their own directories, the second once
# the WhisperX of the first has started; leaves the order in spans and their stderr in $W/NAME-{a,b}/err
both() {
  local name=$1; shift
  rm -f $FAKE_SPANLOG
  fresh $name-a; : > a.mp3; fresh $name-b; : > b.mp3
  (cd $W/$name-a && FAKE_MODE=slow FAKE_SLEEP=2 $T -i a.mp3 --no-diarize "$@" </dev/null >out 2>err) & local A=$!
  await '[[ -s $FAKE_SPANLOG ]]'
  (cd $W/$name-b && FAKE_MODE=slow FAKE_SLEEP=2 $T -i b.mp3 --no-diarize "$@" </dev/null >out 2>err) & local B=$!
  wait $A; rca=$?; wait $B; rcb=$?
  print "  $name: rc=$rca/$rcb, WhisperX: $(spans)"
}

both gla
check "GPU: the second run waits for the first" '(( rca == 0 && rcb == 0 )) && [[ $(spans) == $IN_TURN ]]'
check "GPU: the second run says it waits" 'grep -q "^${T:t}: waiting for another transcription to finish with the GPU" $W/gla-b/err'
check "GPU: the first run does not wait" '! grep -q waiting $W/gla-a/err'
check "GPU: both VTTs are written" '[[ -s $W/gla-a/a.mp3.vtt && -s $W/gla-b/b.mp3.vtt ]]'

both glg --gpu
check "--gpu: the second run waits, too" '(( rca == 0 && rcb == 0 )) && [[ $(spans) == $IN_TURN ]] && grep -q waiting $W/glg-b/err'

# The lock does not depend on $TMPDIR, which a run may have changed or not have at all.
rm -f $FAKE_SPANLOG
fresh glt-a; : > a.mp3; fresh glt-b; : > b.mp3; mkdir -p $W/tmp2
(cd $W/glt-a && FAKE_MODE=slow FAKE_SLEEP=2 $T -i a.mp3 --no-diarize </dev/null >out 2>err) & A=$!
await '[[ -s $FAKE_SPANLOG ]]'
(cd $W/glt-b && TMPDIR=$W/tmp2 FAKE_MODE=slow FAKE_SLEEP=2 $T -i b.mp3 --no-diarize </dev/null >out 2>err) & B=$!
wait $A; rca=$?; wait $B; rcb=$?
check "another TMPDIR: the second run still waits" '(( rca == 0 && rcb == 0 )) && [[ $(spans) == $IN_TURN ]] && grep -q waiting $W/glt-b/err'

both glc --cpu
check "--cpu: the runs do not wait for each other" '(( rca == 0 && rcb == 0 )) && [[ $(spans) == $TOGETHER ]] && ! grep -q waiting $W/glc-b/err'

# A TERM while waiting ends the run at once, and its WhisperX never starts.
rm -f $FAKE_DEVLOG $FAKE_SPANLOG
fresh gls-a; : > a.mp3; fresh gls-b; : > b.mp3
(cd $W/gls-a && FAKE_MODE=slow FAKE_SLEEP=4 $T -i a.mp3 --no-diarize </dev/null >out 2>err) & A=$!
await '[[ -s $FAKE_SPANLOG ]]'
(cd $W/gls-b && exec $T -i b.mp3 --no-diarize </dev/null >out 2>err) & B=$!
await 'grep -q waiting $W/gls-b/err 2>/dev/null'
t0=$EPOCHREALTIME; kill -TERM $B; wait $B; rcb=$?; took=$(( EPOCHREALTIME - t0 ))
printf '  waiting run: rc=%d after %.1fs, WhisperX runs started: %s\n' $rcb $took $(started)
check "TERM while waiting: rc=143 within 1.5s, its WhisperX never started" '(( rcb == 143 && took < 1.5 )) && [[ $(started) == 1 ]] && grep -q waiting $W/gls-b/err'
kill $A 2>/dev/null; wait $A; true
