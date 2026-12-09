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
# Dates the calendar does not have.
for bad in '2024-02-30 10:00:00' '2023-02-29 10:00:00' '2026-04-31 10:00:00' '2026-13-01 10:00:00' '2026-00-10 10:00:00'; do
  go --no-diarize -d "$bad" -i a.mp3 --force
  check "-d '$bad': error, not a day in the calendar" '(( rc == 1 )) && grep -qF -- "--date: ${bad% *} is not a day in the calendar" err'
done
go --no-diarize -d '2024-02-29 10:00:00' -i a.mp3 --force
check "-d on a leap day: fine" '(( rc == 0 )) && [[ $(head -1 a.mp3.vtt) == "WEBVTT - 2024-02-29" ]]'
go --no-diarize -d '' -i a.mp3
check "-d with an empty value: error" '(( rc == 1 )) && grep -q "needs a value" err'
go --no-diarize -d
check "-d without a value: error" '(( rc == 1 )) && grep -q "needs a value" err'
# a file whose birth time cannot be read: the script with /usr/bin/stat swapped for one that reports 0
fresh n2n; : > a.mp3
mkdir sbin; print -r -- '#!/bin/zsh -f\nprint 0 0' > sbin/stat; chmod +x sbin/stat
sed "s#/usr/bin/stat -f '%B %m'#$PWD/sbin/stat -f '%B %m'#" $T > nostat.sh; chmod +x nostat.sh
grep -q "$PWD/sbin/stat" nostat.sh || print "FAIL setup: stat not swapped"
rm -f nostat.sh.vtt; T2=./nostat.sh
rm -f a.mp3.vtt; $T2 --no-diarize -i a.mp3 </dev/null >out 2>err; rc=$?
check "default auto, no birth time: warns and goes on with relative cue times" '(( rc == 0 )) && grep -q "cannot tell when a.mp3 was recorded; using relative" err && [[ $(first_cue) == "00:00.000 --> 00:02.500" ]]'
rm -f a.mp3.vtt; $T2 --no-diarize -d auto -i a.mp3 </dev/null >out 2>err; rc=$?
check "explicit -d auto, no birth time: error" '(( rc == 1 )) && grep -q "cannot tell when a.mp3 was recorded; give -d \"YYYY-MM-DD HH:MM:SS\" or -d relative" err && [[ ! -e a.mp3.vtt ]]'
rm -f a.mp3.vtt; $T2 --no-diarize -d relative -i a.mp3 </dev/null >out 2>err; rc=$?
check "-d relative needs no birth time" '(( rc == 0 )) && ! grep -q cannot err'
: > b.mp3; rm -f a.mp3.vtt
$T2 --no-diarize -i a.mp3 b.mp3 </dev/null >out 2>err; rc=$?
check "batch, default auto: each file's run warns and goes on" '(( rc == 0 )) && (( $(grep -c "cannot tell when" err) == 2 )) && [[ -f a.mp3.vtt && -f b.mp3.vtt ]]'
fresh n2e; : > a.mp3; : > b.mp3
go --no-diarize -d '2026-01-02 10:00:00' -i a.mp3 b.mp3
check "batch: an explicit date reaches both files" '(( rc == 0 )) && [[ $(first_cue) == "10:00:00.000 --> 10:00:02.500" && $(first_cue b.mp3.vtt) == "10:00:00.000 --> 10:00:02.500" ]]'
rm -f -- *.vtt(N); go --no-diarize -d bogus -i a.mp3 b.mp3
check "batch: a bad date stops before the first file" '(( rc == 1 )) && ! grep -q "^\[1/2\]" out && grep -q "wants" err'

# auto: the creation_time tag (UTC) of an m4a, mp4 or mov file first, in local time; then the
# birth time, unless it is later than the modification time; else none.
fresh n2t; : > a.m4a
FAKE_CREATION_TIME=2024-01-02T20:00:00.000000Z TZ=Asia/Tokyo go --no-diarize -i a.m4a
check "creation_time tag: its time in local time, not the copy's birth time" '(( rc == 0 )) && [[ $(first_cue a.m4a.vtt) == "05:00:00.000 --> 05:00:02.500" && $(head -1 a.m4a.vtt) == "WEBVTT - 2024-01-03" ]]'
rm -f a.m4a.vtt; FAKE_CREATION_TIME= go --no-diarize -i a.m4a
check "no creation_time tag: the birth time" '(( rc == 0 )) && [[ $(head -1 a.m4a.vtt) == "WEBVTT - $(/usr/bin/stat -f %SB -t %F a.m4a)" ]]'
fresh n2m; : > a.mp3; touch -t 202401020915 a.mp3
go --no-diarize -i a.mp3
check "birth time equal to the modification time: used" '(( rc == 0 )) && [[ $(first_cue) == "09:15:00.000 -->"* && $(head -1 a.mp3.vtt) == "WEBVTT - 2024-01-02" ]]'
if [[ -x /usr/bin/SetFile ]] && /usr/bin/SetFile -d '01/02/2025 09:15:00' a.mp3 2>/dev/null &&
   (( $(/usr/bin/stat -f %B a.mp3) > $(/usr/bin/stat -f %m a.mp3) )); then
  rm -f a.mp3.vtt; go --no-diarize -i a.mp3
  check "default auto, birth time after the modification time: warns, relative cue times" '(( rc == 0 )) && grep -q "cannot tell when a.mp3 was recorded; using relative" err && [[ $(first_cue) == "00:00.000 --> 00:02.500" && $(head -1 a.mp3.vtt) == WEBVTT ]]'
  rm -f a.mp3.vtt; go --no-diarize -d auto -i a.mp3
  check "explicit -d auto, birth time after the modification time: error" '(( rc == 1 )) && grep -q "give -d \"YYYY-MM-DD HH:MM:SS\" or -d relative" err && [[ ! -e a.mp3.vtt ]]'
else
  print "SKIP birth time after the modification time (needs /usr/bin/SetFile, from the Xcode command line tools)"
fi


# --date rewrites only timing lines, and the clips see the same timing lines.
fresh g9; : > a.mp3
FAKE_VTT=$TESTS/fixtures/odd.vtt $T -i a.mp3 -s extract --date '2026-01-02 10:00:00' </dev/null >out 2>&1
sed 's/^/  | /' a.mp3.vtt | head -12
check "a text line with --> is left alone" 'grep -qx "\[SPEAKER_00\]: arrows --> are words" a.mp3.vtt'
check "a timing line with cue settings is rewritten" 'grep -qx "10:00:08.000 --> 10:00:12.000 align:start" a.mp3.vtt'
check "the cue with settings gets a clip (speaker 3)" '[[ -f "a.mp3.vtt.speakers/speaker 3, clip 1.mp3" ]]'
check "one shared regex in the script" '(( $(grep -c "\[0-9:.\]+ --> \[0-9:.\]+" $T) == 1 ))'
