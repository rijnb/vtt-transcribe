#!/bin/zsh -f
# One transcription on the GPU at a time, across runs: a second run waits for the first.
# Two at once can hang the Apple GPU's driver, and macOS then kills WindowServer.
source ${0:A:h}/lib.zsh
zmodload zsh/datetime
export FAKE_DEVLOG=$W/gl.dev
started() { [[ -f $FAKE_DEVLOG ]] && wc -l < $FAKE_DEVLOG | tr -d ' ' || print 0; }
# both NAME ARGS...: two runs of 2 s each in their own directories, the second 0.5 s after the
# first; sets took (seconds for both) and leaves their stderr in $W/NAME-{a,b}/err
both() {
  local name=$1; shift
  rm -f $FAKE_DEVLOG
  fresh $name-a; : > a.mp3; fresh $name-b; : > b.mp3
  local t0=$EPOCHREALTIME
  (cd $W/$name-a && FAKE_MODE=slow FAKE_SLEEP=2 $T -i a.mp3 --no-diarize "$@" </dev/null >out 2>err) & local A=$!
  sleep 0.5
  (cd $W/$name-b && FAKE_MODE=slow FAKE_SLEEP=2 $T -i b.mp3 --no-diarize "$@" </dev/null >out 2>err) & local B=$!
  wait $A; rca=$?; wait $B; rcb=$?
  took=$(( EPOCHREALTIME - t0 ))
  printf '  %s: rc=%d/%d after %.1fs\n' $name $rca $rcb $took
}

both gla
check "GPU: the second run waits for the first" '(( rca == 0 && rcb == 0 && took >= 4 ))'
check "GPU: the second run says it waits" 'grep -q "^${T:t}: waiting for another transcription to finish with the GPU" $W/gla-b/err'
check "GPU: the first run does not wait" '! grep -q waiting $W/gla-a/err'
check "GPU: both VTTs are written" '[[ -s $W/gla-a/a.mp3.vtt && -s $W/gla-b/b.mp3.vtt ]]'

both glg --gpu
check "--gpu: the second run waits, too" '(( rca == 0 && rcb == 0 && took >= 4 )) && grep -q waiting $W/glg-b/err'

# The lock does not depend on $TMPDIR, which a run may have changed or not have at all.
rm -f $FAKE_DEVLOG
fresh glt-a; : > a.mp3; fresh glt-b; : > b.mp3; mkdir -p $W/tmp2
t0=$EPOCHREALTIME
(cd $W/glt-a && FAKE_MODE=slow FAKE_SLEEP=2 $T -i a.mp3 --no-diarize </dev/null >out 2>err) & A=$!
sleep 0.5
(cd $W/glt-b && TMPDIR=$W/tmp2 FAKE_MODE=slow FAKE_SLEEP=2 $T -i b.mp3 --no-diarize </dev/null >out 2>err) & B=$!
wait $A; rca=$?; wait $B; rcb=$?; took=$(( EPOCHREALTIME - t0 ))
check "another TMPDIR: the second run still waits" '(( rca == 0 && rcb == 0 && took >= 4 )) && grep -q waiting $W/glt-b/err'

both glc --cpu
check "--cpu: the runs do not wait for each other" '(( rca == 0 && rcb == 0 && took < 3.5 )) && ! grep -q waiting $W/glc-b/err'

# A TERM while waiting ends the run at once, and its WhisperX never starts.
rm -f $FAKE_DEVLOG
fresh gls-a; : > a.mp3; fresh gls-b; : > b.mp3
(cd $W/gls-a && FAKE_MODE=slow FAKE_SLEEP=4 $T -i a.mp3 --no-diarize </dev/null >out 2>err) & A=$!
sleep 0.5
(cd $W/gls-b && exec $T -i b.mp3 --no-diarize </dev/null >out 2>err) & B=$!
sleep 1.5
t0=$EPOCHREALTIME; kill -TERM $B; wait $B; rcb=$?; took=$(( EPOCHREALTIME - t0 ))
printf '  waiting run: rc=%d after %.1fs, WhisperX runs started: %s\n' $rcb $took $(started)
check "TERM while waiting: rc=143 within 1.5s, its WhisperX never started" '(( rcb == 143 && took < 1.5 )) && [[ $(started) == 1 ]] && grep -q waiting $W/gls-b/err'
kill $A 2>/dev/null; wait $A; true
