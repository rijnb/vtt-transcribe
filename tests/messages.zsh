#!/bin/zsh -f
# Messages print paths raw and as given, diagnostics go to stderr.
source ${0:A:h}/lib.zsh
fresh g11; mkdir sub; : > 'back\tslash.mp3'; : > sub/a.mp3
$T -i 'back\tslash.mp3' --no-diarize </dev/null >out 2>err
sed 's/^/  out| /' out
check "a backslash in a name is printed as is" 'grep -qF "Wrote: ./back\\tslash.mp3.vtt" out'
print 'WEBVTT\n\n00:00.000 --> 00:01.000\n[SPEAKER_00]: x' > sub/a.vtt; mkdir sub/a.vtt.speakers; print 'speaker 1:' > sub/a.vtt.speakers/speakers.txt
$T -i sub/a.vtt -s merge >out 2>err; sed 's/^/  out| /' out; sed 's/^/  err| /' err
check "a relative path stays relative in messages" '! grep -q "/private\|/Users" out err && grep -q "sub/a.vtt" out'
FAKE_VTT=$TESTS/fixtures/nolab.vtt $T -i sub/a.mp3 -s extract </dev/null >out 2>err; sed 's/^/  out| /' out; sed 's/^/  err| /' err | grep -v '(0:0'
check "the no-labels diagnostic goes to stderr with the script name" 'grep -q "^${T:t}: no speaker labels" err && ! grep -qi "no speaker labels" out'
# macOS ends $TMPDIR in a slash: the log path in the message must not have a double one.
fresh g11t; : > a.mp3; mkdir $W/tmpslash
TMPDIR=$W/tmpslash/ FAKE_MODE=fail $T -i a.mp3 --no-diarize </dev/null >out 2>err; rc=$?
sed 's/^/  err| /' err | tail -n 2
check "a TMPDIR that ends in a slash: the log path has no //" '(( rc == 1 )) && grep -q "full log: $W/tmpslash/vtt-transcribe\\." err && ! grep -q "full log: .*//" err'
