#!/bin/zsh -f
# --force and overwrite safety: an existing VTT or .speakers is refused, 2 runs of 1 file do not both win.
source ${0:A:h}/lib.zsh
export FAKE_ARGV=$W/g2.argv
ran() { [[ -f $FAKE_ARGV ]]; }
fresh g2a; : > a.mp3; rm -f $FAKE_ARGV
print 'WEBVTT\n\n00:00.000 --> 00:01.000\n[Ann]: named by hand' > a.mp3.vtt
$T -i a.mp3 </dev/null >out 2>&1; rc=$?; sed 's/^/  | /' out
check "existing VTT refused without --force, kept, WhisperX not run" '(( rc )) && grep -q Ann a.mp3.vtt && ! ran'
fresh g2b; : > a.mp3; rm -f $FAKE_ARGV; mkdir a.mp3.vtt.speakers; print 'speaker 1: Old' > a.mp3.vtt.speakers/speakers.txt
$T -i a.mp3 </dev/null >out 2>&1; rc=$?; sed 's/^/  | /' out
check "existing .speakers refused in plain mode" '(( rc )) && [[ ! -e a.mp3.vtt ]] && ! ran'
print 'WEBVTT\n\n00:00.000 --> 00:01.000\n[Ann]: old' > a.mp3.vtt
$T -s none -i a.mp3 --force </dev/null >out 2>&1; rc=$?; sed 's/^/  | /' out
check "--force overwrites the VTT and removes .speakers" '(( ! rc )) && grep -q "hello from" a.mp3.vtt && [[ ! -e a.mp3.vtt.speakers ]]'
mkdir a.mp3.vtt.speakers; print 'speaker 1: Old' > a.mp3.vtt.speakers/speakers.txt
$T -i a.mp3 --force -s extract </dev/null >out 2>&1; rc=$?
check "--force --speakers extract replaces the old .speakers" '(( ! rc )) && ! grep -q Old a.mp3.vtt.speakers/speakers.txt && [[ -f "a.mp3.vtt.speakers/speaker 1, clip 1.mp3" ]]'
fresh g2c; : > a.mp3
FAKE_MODE=fail $T -i a.mp3 -s extract </dev/null >out 2>&1; rc=$?
log=$(grep -o 'full log: .*' out | cut -c11-)
check "a failed run keeps its log in \$TMPDIR/vtt-transcribe.*" '[[ $log == $TMPDIR/vtt-transcribe.*/whisperx.log && -f $log ]]'
check "failed extract run removes its .speakers claim" '(( rc )) && [[ ! -e a.mp3.vtt.speakers ]]'
integer nested=0 both=0
for i in 1 2 3 4 5; do
  fresh g2d$i; : > m.mp3
  FAKE_STEP=0.3 $T -i m.mp3 -s extract </dev/null >a.out 2>&1 & A=$!
  sleep 0.3
  FAKE_STEP=0.3 $T -i m.mp3 -s extract </dev/null >b.out 2>&1 & B=$!
  wait $A; ra=$?; wait $B; rb=$?
  (( ra == 0 && rb == 0 )) && both+=1
  [[ -d m.mp3.vtt.speakers/speakers ]] && nested+=1
done
sed 's/^/  | b: /' b.out
check "2 concurrent extract runs: never both succeed, never nested (both=$both nested=$nested)" '(( both == 0 && nested == 0 ))'
fresh g2e; mkdir a b; : > a/x.mp3; : > b/x.mp3; rm -f $FAKE_ARGV
$T -i a/x.mp3 b/x.mp3 </dev/null >out 2>&1; rc=$?; sed 's/^/  | /' out
check "batch with a shared basename dies before WhisperX" '(( rc )) && ! ran && [[ ! -e x.mp3.vtt ]]'
fresh g2f; : > a.mp3; print 'WEBVTT' > a.mp3.vtt; mkdir a.mp3.vtt.speakers; print 'speaker 1: A' > a.mp3.vtt.speakers/speakers.txt
$T -i a.mp3 -s merge --force </dev/null >out 2>&1; rc=$?; sed 's/^/  | /' out
check "merge rejects --force" '(( rc )) && grep -q -- --force out'
$T --help | grep -q -- --force; check "help lists --force" '(( ! $? ))'
# 2 extract runs of one file started at the same moment; only 1 may get the .speakers dir.
integer both=0 nested=0 mkdirlost=0
for i in {1..20}; do
  fresh g2r$i; : > m.mp3
  FAKE_STEP=0.1 $T -i m.mp3 -s extract </dev/null >a.out 2>&1 & A=$!
  FAKE_STEP=0.1 $T -i m.mp3 -s extract </dev/null >b.out 2>&1 & B=$!
  wait $A; ra=$?; wait $B; rb=$?
  (( ra == 0 && rb == 0 )) && both+=1
  [[ -d m.mp3.vtt.speakers/speakers ]] && nested+=1
  grep -q 'may be busy' a.out b.out && mkdirlost+=1
done
check "20 simultaneous pairs: both ok=$both nested=$nested (lost the mkdir race: $mkdirlost)" '(( both == 0 && nested == 0 ))'
