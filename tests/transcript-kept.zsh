#!/bin/zsh -f
# A finished transcript survives a later failure (ffmpeg fails, the directory is not writable).
source ${0:A:h}/lib.zsh
fresh g1a; : > a.mp3
FAKE_FFMPEG=fail $T -i a.mp3 -s extract </dev/null >out 2>&1; rc=$?
print -r -- "  ffmpeg fails: rc=$rc; files: $(ls -A | tr '\n' ' ')"; sed 's/^/  | /' out
check "ffmpeg failure keeps ./a.mp3.vtt" '(( rc )) && grep -q "hello from" a.mp3.vtt'
fresh g1b; : > a.mp3; chmod a-w .
$T -i a.mp3 </dev/null >$W/g1b.out 2>&1; rc=$?; chmod u+w .
print -r -- "  cwd not writable: rc=$rc"; sed 's/^/  | /' $W/g1b.out
named=$(grep -o 'transcript is in .*' $W/g1b.out | cut -c18-)
check "unwritable cwd: error names a VTT that still exists" '(( rc )) && [[ -n $named && -f $named ]] && grep -q "hello from" $named'
[[ $named == $SYSTMP/tmp.*/*.vtt ]] && rm -rf ${named:h}
