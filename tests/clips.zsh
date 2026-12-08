#!/bin/zsh -f
# Clip times from the timing lines, and a label on a cue's second text line.
source ${0:A:h}/lib.zsh
fresh clips; : > a.mp3
export FAKE_FFLOG=$W/ff.log; rm -f $FAKE_FFLOG
FAKE_VTT=$TESTS/fixtures/odd.vtt $T -i a.mp3 -s extract --force </dev/null >out 2>&1; rc=$?
grep -o -- '-ss [0-9.]* -t [0-9.]*' $FAKE_FFLOG | sed 's/^/  | /'
check "secs: 00:05.5 --> 00:07.25 is a clip at 5.500 for 1.750 s" 'grep -q -- "-ss 5.500 -t 1.750" $FAKE_FFLOG'
check "a label on a cue's second text line gets a clip (speaker 4)" '[[ -f "a.mp3.vtt.speakers/speaker 4, clip 1.mp3" ]]'
print -l 'speaker 1: A' 'speaker 2: B' 'speaker 3: C' 'speaker 4: D' > a.mp3.vtt.speakers/speakers.txt
$T -i a.mp3 -s merge >out 2>&1; rc=$?; sed 's/^/  | /' out
check "merge with no other option" '(( rc == 0 ))'
