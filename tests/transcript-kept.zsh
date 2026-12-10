#!/bin/zsh -f
# A finished transcript survives a later failure (ffmpeg fails, the directory is not writable).
source ${0:A:h}/lib.zsh
fresh g1a; : > a.mp3
FAKE_FFMPEG=fail $T -i a.mp3 -s extract </dev/null >out 2>&1; rc=$?
print -r -- "  ffmpeg fails: rc=$rc; files: $(ls -A | tr '\n' ' ')"; sed 's/^/  | /' out
check "ffmpeg failure keeps ./a.mp3.vtt" '(( rc )) && grep -q "hello from" a.mp3.vtt'
fresh g1b; : > a.mp3; chmod a-w .
$T -s none -i a.mp3 </dev/null >$W/g1b.out 2>&1; rc=$?; chmod u+w .
print -r -- "  cwd not writable: rc=$rc"; sed 's/^/  | /' $W/g1b.out
named=$(grep -o 'transcript is in .*' $W/g1b.out | cut -c18-)
check "unwritable cwd: error names a VTT that still exists" '(( rc )) && [[ -n $named && -f $named ]] && grep -q "hello from" $named'
# An extract claims its .speakers directory before transcribing, so it stops there instead.
fresh g1c; : > a.mp3; chmod a-w .
FAKE_ARGV=$W/g1c.argv $T -i a.mp3 </dev/null >$W/g1c.out 2>&1; rc=$?; chmod u+w .
check "unwritable cwd, extract: says it cannot make the directory, not that it exists, and transcribes nothing" \
  '(( rc == 1 )) && grep -q "cannot make ./a.mp3.vtt.speakers" $W/g1c.out && ! grep -q "exists" $W/g1c.out && [[ ! -f $W/g1c.argv ]]'
