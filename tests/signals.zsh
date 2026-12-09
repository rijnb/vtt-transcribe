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
# stdout to a reader that has gone (| head, quitting less): rc=141, and the cleanup runs as for
# TERM: no empty .speakers directory, no work directory left. The VTT is written by then.
fresh g3pipe; : > a.mp3
FAKE_ARGV=$W/g3pipe.argv $T -i a.mp3 -s extract -d relative </dev/null 2>err | true; rc=$pipestatus[1]
work=$(sed -n '/^--output_dir$/{n;p;}' $W/g3pipe.argv)
print "  pipe: rc=$rc, .speakers: $([[ -e a.mp3.vtt.speakers ]] && echo yes || echo no), work dir ${work:t} left: $([[ -e $work ]] && echo yes || echo no)"
check "stdout reader gone: rc=141, VTT written, no .speakers dir, work dir removed" '(( rc == 141 )) && [[ -f a.mp3.vtt && ! -e a.mp3.vtt.speakers && -n $work && ! -e $work ]]'
# A merge with stdout gone (the PIPE trap runs inside a function): rc=141 at once, not a loop;
# the VTT has the names, and the .speakers directory stays for the next merge.
fresh g3pipem; : > a.mp3; $T -i a.mp3 -s extract -d relative </dev/null >/dev/null 2>&1
print -l 'speaker 1: Ann' 'speaker 2: Bob' > a.mp3.vtt.speakers/speakers.txt
perl -e 'alarm 10; exec @ARGV' $T -i a.mp3 -s merge 2>err | true; rc=$pipestatus[1]
check "merge, stdout reader gone: rc=141, names in the VTT, .speakers kept" '(( rc == 141 )) && grep -q "^\[Ann\]" a.mp3.vtt && [[ -f a.mp3.vtt.speakers/speakers.txt ]]'
# kill -9 runs no trap: the progress monitor must notice that the script has gone and end.
fresh g3kill; f=kill$$.mp3; : > $f
FAKE_MODE=slow FAKE_SLEEP=4 $T -i $f </dev/null >/dev/null 2>&1 & P=$!
sleep 1; kill -KILL $P; wait $P 2>/dev/null; sleep 2
left=$(pgrep -f -- "zsh -f $T -i $f")
check "kill -9: no progress monitor left after 2 s (left: ${left//$'\n'/ })" '[[ -z $left ]]'
[[ -z $left ]] || kill ${(f)left}
# kill -9 of a batch driver: the run of the current file must end too, with its WhisperX, and
# the next file must not start. Not the pid of the driver's file, but the processes that are left.
fresh g3bk; : > a.mp3; : > b.mp3; rm -f $FAKE_PIDFILE
FAKE_MODE=slow FAKE_SLEEP=5 $T -i a.mp3 b.mp3 --no-diarize -d relative </dev/null >out 2>&1 & P=$!
sleep 1.5; wxpid=$(<$FAKE_PIDFILE); kill -KILL $P; wait $P 2>/dev/null
sleep 2.5
left=$(pgrep -f -- "zsh -f $T -i (a|b).mp3")
check "kill -9 of a batch driver: the file's run and WhisperX end, no VTT, no file 2 (left: ${left//$'\n'/ })" \
  '[[ -z $left ]] && ! kill -0 $wxpid 2>/dev/null && [[ ! -e a.mp3.vtt && ! -e b.mp3.vtt ]] && ! grep -q 2/2 out'
[[ -z $left ]] || kill ${(f)left}
kill $wxpid 2>/dev/null
