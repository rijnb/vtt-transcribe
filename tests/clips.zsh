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
# A turn of 0 s (start == end) or less than 1 s still gets a short clip: ffmpeg reads -t 0 as
# no limit, which cut the clip to the end of the recording.
fresh clips0; : > a.mp3; rm -f $FAKE_FFLOG
print -l WEBVTT '' '00:00.000 --> 00:04.000' '[SPEAKER_00]: a' '' '00:05.000 --> 00:05.000' '[SPEAKER_01]: b' \
  '' '00:06.000 --> 00:06.200' '[SPEAKER_02]: c' > z.vtt
FAKE_VTT=$PWD/z.vtt $T -i a.mp3 -s extract -d relative </dev/null >out 2>&1; rc=$?
grep -o -- '-ss [0-9.]* -t [0-9.]*' $FAKE_FFLOG | sed 's/^/  | /'
check "a 0 s turn gets a clip of 1 s" '(( rc == 0 )) && grep -q -- "-ss 5.000 -t 1.000 " $FAKE_FFLOG'
check "a 0.2 s turn gets a clip of 1 s" 'grep -q -- "-ss 6.000 -t 1.000 " $FAKE_FFLOG'
check "no clip of 0 s" '! grep -q -- "-t 0.000 " $FAKE_FFLOG'
