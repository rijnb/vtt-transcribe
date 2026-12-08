#!/bin/zsh -f
# Real Ctrl-C on a pseudo-terminal (script(1) passes ^C to the line discipline): nothing is drawn after the exit, and a finished run draws every step done. Slow, so run.zsh runs it only with --pty.
source ${0:A:h}/lib.zsh
integer N=${VTT_TEST_PTY_RUNS:-10} late=0 notdone=0
for (( i = 1; i <= N; i++ )); do
  fresh g3pty$i; : > m.mp3
  delay=$(( 1.0 + (RANDOM % 1000) / 1000.0 ))
  { sleep $delay; printf '\003'; sleep 2.5; } | FAKE_STEP=1 script -q tty.txt zsh -fc "
      trap ':' INT
      $T -i m.mp3
      print '<<EXITED rc='\$?'>>'
      sleep 1.5" > /dev/null 2>&1
  after=$(LC_ALL=C awk '/<<EXITED/ { f = 1; next } f' tty.txt | LC_ALL=C tr -d '\r\n ')
  [[ -n $after ]] && late+=1
done
LC_ALL=C grep -ao 'EXITED rc=[0-9]*' $W/g3pty$N/tty.txt
check "$N Ctrl-C runs on a pty: drawn after exit: $late" '(( late == 0 ))'
fresh g3done; : > m.mp3
FAKE_STEP=0.13 script -q tty.txt $T -i m.mp3 --no-diarize </dev/null >/dev/null 2>&1
LC_ALL=C cat -v tty.txt | LC_ALL=C grep -c 'M-\^\\M-^S' | read ticks
LC_ALL=C cat -v tty.txt | tail -4
check "a finished run draws every step done on a pty (✓ lines: $ticks)" '(( ticks >= 3 ))'
