#!/bin/zsh -f
# --verbose, and the progress output.
source ${0:A:h}/lib.zsh
export FAKE_ARGV=$W/n2.argv
go() { rm -f $FAKE_ARGV; $T "$@" </dev/null >out 2>err; rc=$?; }

# -v / --verbose
fresh n2v; : > a.mp3
go --no-diarize -i a.mp3
check "no -v: WhisperX output hidden" '(( rc == 0 )) && ! grep -q "Performing transcription" out err'
rm -f a.mp3.vtt; go --no-diarize -v -i a.mp3
check "-v: WhisperX output shown" '(( rc == 0 )) && grep -q "Performing transcription" out'
rm -f a.mp3.vtt; go --no-diarize --verbose -i a.mp3
check "--verbose: WhisperX output shown" '(( rc == 0 )) && grep -q "Performing transcription" out'
rm -f a.mp3.vtt; go --no-diarize --verbose -i a.mp3
check "--verbose is ours: WhisperX's own is not passed on" '! grep -qx -- --verbose $FAKE_ARGV'

fresh vp; : > a.mp3
tmps() { print -l $SYSTMP/tmp.*(N/) | wc -l; }
before=$(tmps)
FAKE_MODE=novtt $T -i a.mp3 -v </dev/null >out 2>&1; rc=$?; after=$(tmps)
grep 'no VTT' out | sed 's/^/  | /'
check "-v, no VTT: no log named, no temp dir kept" '(( rc == 1 )) && ! grep -q "see /" out && (( after == before ))'
FAKE_STEP=0.4 $T -i a.mp3 --no-diarize --force </dev/null >out 2>err; rc=$?
sed 's/^/  | /' err
check "progress: an unknown step key changes nothing (no nameless step line)" '(( rc == 0 )) && ! grep -q "^ (" err'
