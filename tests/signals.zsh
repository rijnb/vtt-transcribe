#!/bin/zsh -f
# Signals stop WhisperX at once, with 130 for INT and 143 for TERM, in single and batch runs.
source ${0:A:h}/lib.zsh
zmodload zsh/datetime
export FAKE_PIDFILE=$W/g3.pid
alive() { [[ -f $FAKE_PIDFILE ]] && kill -0 $(<$FAKE_PIDFILE) 2>/dev/null; }
# sig NAME SIGNAL TARGET ARGS...: TARGET pid (the script) or pgrp (Ctrl-C: the whole process group)
sig() {
  local name=$1 s=$2 target=$3; shift 3
  fresh g3$name; : > a.mp3; : > b.mp3; rm -f $FAKE_PIDFILE
  FAKE_MODE=slow FAKE_SLEEP=6 perl -e '$SIG{INT}="DEFAULT"; setpgrp(0,0); exec @ARGV' $T "$@" </dev/null >out 2>&1 & local P=$!
  sleep 1; local t0=$EPOCHREALTIME
  if [[ $target == pgrp ]]; then kill -$s -- -$P; else kill -$s $P; fi
  wait $P; local rc=$?
  local took=$(( EPOCHREALTIME - t0 )); sleep 0.3
  local want=143; [[ $s == INT ]] && want=130
  printf '  %s: rc=%d after %.1fs, whisperx alive: %s, file 2 started: %s\n' $name $rc $took "$(alive && echo yes || echo no)" "$(grep -q '2/2' out && echo yes || echo no)"
  check "$name: rc=$want within 1.5s, WhisperX gone, no file 2" "(( rc == $want && took < 1.5 )) && ! alive && ! grep -q 2/2 out"
  alive && kill $(<$FAKE_PIDFILE)
}
sig term TERM pid -i a.mp3
sig term-v TERM pid -i a.mp3 --verbose
sig ctrlc INT pgrp -i a.mp3
sig ctrlc-v INT pgrp -i a.mp3 --verbose
sig batch-term TERM pid -i a.mp3 b.mp3
sig batch-ctrlc INT pgrp -i a.mp3 b.mp3
# The monitor's interruptible sleep: how long a finished run waits for it (was up to 1 s).
fresh g3lat; : > m.mp3
integer slow=0
for i in {1..6}; do
  t0=$EPOCHREALTIME; $T -i m.mp3 --force --no-diarize </dev/null >/dev/null 2>&1; d=$(( EPOCHREALTIME - t0 ))
  printf -v ds '%.2f' $d; lat+=($ds); (( d > 0.6 )) && slow+=1
done
print "  run times: $lat"
check "a finished run does not wait out the monitor's sleep (slow runs: $slow of 6)" '(( slow == 0 ))'
