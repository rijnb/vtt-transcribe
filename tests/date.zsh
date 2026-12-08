#!/bin/zsh -f
# --date WHEN: clock times from a date, from the creation time, or relative; only timing lines are rewritten.
source ${0:A:h}/lib.zsh
export FAKE_ARGV=$W/n2.argv
go() { rm -f $FAKE_ARGV; $T "$@" </dev/null >out 2>err; rc=$?; }
first_cue() { sed -n '3p' ${1:-a.mp3.vtt}; }

# -d / --date
fresh n2d; : > a.mp3
go --no-diarize -d '2026-01-02 10:00:00' -i a.mp3
check "-d WHEN with a date" '(( rc == 0 )) && [[ $(first_cue) == "10:00:00.000 --> 10:00:02.500" ]] && [[ $(head -1 a.mp3.vtt) == "WEBVTT - 2026-01-02" ]]'
rm -f a.mp3.vtt; go --no-diarize --date 09:30:00 -i a.mp3
check "--date HH:MM:SS: clock times, no date in the header" '(( rc == 0 )) && [[ $(first_cue) == "09:30:00.000 --> 09:30:02.500" && $(head -1 a.mp3.vtt) == WEBVTT ]]'
rm -f a.mp3.vtt; go --no-diarize -d relative -i a.mp3
check "-d relative: from 00:00" '(( rc == 0 )) && [[ $(first_cue) == "00:00.000 --> 00:02.500" && $(head -1 a.mp3.vtt) == WEBVTT ]]'
rm -f a.mp3.vtt; go --no-diarize --date none -i a.mp3
check "--date none is relative" '(( rc == 0 )) && [[ $(first_cue) == "00:00.000 --> 00:02.500" ]]'
born=$(/usr/bin/stat -f %SB -t '%T' a.mp3); bornd=$(/usr/bin/stat -f %SB -t '%F' a.mp3)
rm -f a.mp3.vtt; go --no-diarize -i a.mp3
check "no --date: auto, the file's creation time ($born)" '(( rc == 0 )) && [[ $(first_cue) == "$born.000 -->"* && $(head -1 a.mp3.vtt) == "WEBVTT - $bornd" ]] && ! grep -q cannot err'
rm -f a.mp3.vtt; go --no-diarize -d auto -i a.mp3
check "-d auto: the same" '(( rc == 0 )) && [[ $(first_cue) == "$born.000 -->"* ]]'
for bad in bogus 25:00:00 '2026-13-01' '10:61:00'; do
  go --no-diarize -d "$bad" -i a.mp3 --force
  check "-d '$bad': error" '(( rc == 1 )) && grep -q "wants \"\[YYYY-MM-DD\] HH:MM:SS\", auto, relative or none, not: $bad" err'
done
go --no-diarize -d '' -i a.mp3
check "-d with an empty value: error" '(( rc == 1 )) && grep -q "needs a value" err'
go --no-diarize -d
check "-d without a value: error" '(( rc == 1 )) && grep -q "needs a value" err'
# a file whose creation time cannot be read: the script with /usr/bin/stat swapped for one that reports 0
fresh n2n; : > a.mp3
mkdir sbin; print -r -- '#!/bin/zsh -f\nprint 0' > sbin/stat; chmod +x sbin/stat
sed "s#/usr/bin/stat -f %B#$PWD/sbin/stat -f %B#" $T > nostat.sh; chmod +x nostat.sh
grep -q "$PWD/sbin/stat" nostat.sh || print "FAIL setup: stat not swapped"
rm -f nostat.sh.vtt; T2=./nostat.sh
rm -f a.mp3.vtt; $T2 --no-diarize -i a.mp3 </dev/null >out 2>err; rc=$?
check "default auto, no creation time: warns and goes on with relative cue times" '(( rc == 0 )) && grep -q "cannot read the creation time of a.mp3; using relative" err && [[ $(first_cue) == "00:00.000 --> 00:02.500" ]]'
rm -f a.mp3.vtt; $T2 --no-diarize -d auto -i a.mp3 </dev/null >out 2>err; rc=$?
check "explicit -d auto, no creation time: error" '(( rc == 1 )) && grep -q "cannot read the creation time of a.mp3" err && [[ ! -e a.mp3.vtt ]]'
rm -f a.mp3.vtt; $T2 --no-diarize -d relative -i a.mp3 </dev/null >out 2>err; rc=$?
check "-d relative needs no creation time" '(( rc == 0 )) && ! grep -q cannot err'
: > b.mp3; rm -f a.mp3.vtt
$T2 --no-diarize -i a.mp3 b.mp3 </dev/null >out 2>err; rc=$?
check "batch, default auto: each file's run warns and goes on" '(( rc == 0 )) && (( $(grep -c "cannot read the creation time" err) == 2 )) && [[ -f a.mp3.vtt && -f b.mp3.vtt ]]'
fresh n2e; : > a.mp3; : > b.mp3
go --no-diarize -d '2026-01-02 10:00:00' -i a.mp3 b.mp3
check "batch: an explicit date reaches both files" '(( rc == 0 )) && [[ $(first_cue) == "10:00:00.000 --> 10:00:02.500" && $(first_cue b.mp3.vtt) == "10:00:00.000 --> 10:00:02.500" ]]'
rm -f -- *.vtt(N); go --no-diarize -d bogus -i a.mp3 b.mp3
check "batch: a bad date stops before the first file" '(( rc == 1 )) && ! grep -q "^\[1/2\]" out && grep -q "wants" err'


# --date rewrites only timing lines, and the clips see the same timing lines.
fresh g9; : > a.mp3
FAKE_VTT=$TESTS/fixtures/odd.vtt $T -i a.mp3 -s extract --date '2026-01-02 10:00:00' </dev/null >out 2>&1
sed 's/^/  | /' a.mp3.vtt | head -12
check "a text line with --> is left alone" 'grep -qx "\[SPEAKER_00\]: arrows --> are words" a.mp3.vtt'
check "a timing line with cue settings is rewritten" 'grep -qx "10:00:08.000 --> 10:00:12.000 align:start" a.mp3.vtt'
check "the cue with settings gets a clip (speaker 3)" '[[ -f "a.mp3.vtt.speakers/speaker 3, clip 1.mp3" ]]'
check "one shared regex in the script" '(( $(grep -c "\[0-9:.\]+ --> \[0-9:.\]+" $T) == 1 ))'
