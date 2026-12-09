#!/bin/zsh -f
# --set-date WHEN: every cue of a written VTT moves by the same amount, so that the first cue is at WHEN.
source ${0:A:h}/lib.zsh
export FAKE_VTT=$TESTS/fixtures/late.vtt
go() { $T "$@" </dev/null >out 2>err; rc=$?; }
# extracted DIR: a.mp3.vtt and its .speakers directory from the fixture, first cue at 00:03.250
extracted() { fresh $1; : > a.mp3; $T -i a.mp3 -s extract -d relative </dev/null >/dev/null 2>&1; }
cue() { sed -n "$1p" ${2:-a.mp3.vtt}; }   # the nth line

extracted sd1
go --set-date '2026-01-02 10:00:00' -i a.mp3
check "a date: first cue at WHEN, ms kept, header has the date" '(( rc == 0 )) && [[ $(cue 1) == "WEBVTT - 2026-01-02" && $(cue 3) == "10:00:00.000 --> 10:00:02.750 align:start position:10%" ]]'
check "later cues move by the same amount, hours and milliseconds follow" '[[ $(cue 6) == "10:00:02.750 --> 11:59:55.250" && $(cue 9) == "11:59:55.250 --> 11:59:57.757" ]]'
check "text and blank lines are untouched" '[[ $(cue 4) == "[SPEAKER_00]: first speech --> not a time" && -z $(cue 2) && -z $(cue 5) ]]'
check "says what it wrote and where the first cue is" 'grep -qx "Wrote: ./a.mp3.vtt" out && grep -qx "Wrote: ./a.mp3.vtt.speakers/original.vtt" out && grep -qx "The first cue is now at 2026-01-02 10:00:00.000" out'
check "original.vtt moved the same" 'cmp -s a.mp3.vtt a.mp3.vtt.speakers/original.vtt'
print -l 'speaker 1: Ann' 'speaker 2: Bob' > a.mp3.vtt.speakers/speakers.txt
go -s merge -i a.mp3
check "a merge after it keeps the new times and puts the names on" '(( rc == 0 )) && [[ $(cue 3) == "10:00:00.000 --> 10:00:02.750 align:start position:10%" && $(cue 4) == "[Ann]: first speech --> not a time" ]]'

extracted sd2
go --set-date 09:30:15 -i a.mp3
check "no date: the header stays" '(( rc == 0 )) && [[ $(cue 1) == WEBVTT && $(cue 3) == "09:30:15.000 --> 09:30:17.750 align:start position:10%" ]] && grep -qx "The first cue is now at 09:30:15.000" out'
go --set-date '2026-03-04 00:00:01' -i a.mp3
check "a date over a header without one: the header gets it" '[[ $(cue 1) == "WEBVTT - 2026-03-04" ]]'
go --set-date relative -i a.mp3
check "relative: first cue at 00:00:00.000, header WEBVTT" '(( rc == 0 )) && [[ $(cue 1) == WEBVTT && $(cue 3) == "00:00:00.000 --> 00:00:02.750 align:start position:10%" ]] && grep -qx "The first cue is now at 00:00:00.000" out'
go --set-date '2026-01-02 10:00:00' -i a.mp3
go --set-date '23:59:59' -i a.mp3
check "a date-less WHEN keeps the header; hours go on past 24" '[[ $(cue 1) == "WEBVTT - 2026-01-02" && $(cue 3) == "23:59:59.000 --> 24:00:01.750 align:start position:10%" && $(cue 9) == "25:59:54.250 --> 25:59:56.757" ]]'
go --set-date '2026-01-02 10:00:00' -i a.mp3
check "going back and forth is stable" '[[ $(cue 3) == "10:00:00.000 --> 10:00:02.750 align:start position:10%" ]]'

# negative: the 3 second head start cannot go below 0, and a shift that would is refused
extracted sd3
cp a.mp3.vtt before.vtt; cp a.mp3.vtt.speakers/original.vtt before.orig
# first cue is 3.25 s in; a later shift of the first cue to 00:00:00 is fine, but a VTT whose
# second cue starts before its first cannot move earlier than its earliest cue
printf 'WEBVTT\n\n00:05.000 --> 00:06.000\nx\n\n00:01.000 --> 00:02.000\ny\n' > a.mp3.vtt
cp a.mp3.vtt before.vtt
go --set-date relative -i a.mp3
check "a cue that would start before 0: error, nothing written" '(( rc == 1 )) && grep -q "would start before 00:00:00.000; nothing was written" err && cmp -s a.mp3.vtt before.vtt && cmp -s a.mp3.vtt.speakers/original.vtt before.orig && [[ -z $(ls -A | grep "^\.a.mp3") ]]'
go --set-date relative -i a.mp3.vtt.speakers/original.vtt
check "the error leaves no temporary files" '[[ -z $(ls -A | grep "^\.a.mp3") && -z $(ls -A a.mp3.vtt.speakers | grep "^\.") ]]'

# the VTT gone: original.vtt has the first cue, and only it is moved
extracted sd4
rm a.mp3.vtt
go --set-date '2026-01-02 10:00:00' -i a.mp3
check "VTT gone: original.vtt is shifted, the VTT is not made" '(( rc == 0 )) && [[ ! -e a.mp3.vtt && $(cue 3 a.mp3.vtt.speakers/original.vtt) == "10:00:00.000 --> "* ]] && ! grep -q "Wrote: ./a.mp3.vtt$" out'
print -l 'speaker 1: Ann' 'speaker 2: Bob' > a.mp3.vtt.speakers/speakers.txt
go -s merge -i a.mp3
check "then a merge writes the VTT with the new times" '(( rc == 0 )) && [[ $(cue 3) == "10:00:00.000 --> "* && $(cue 4) == "[Ann]:"* ]]'

# names on the labels stay, and the mode is kept
extracted sd5
print -l 'speaker 1: Ann' 'speaker 2: Bob' > a.mp3.vtt.speakers/speakers.txt
$T -s merge-keep-files -i a.mp3 </dev/null >/dev/null 2>&1
chmod 640 a.mp3.vtt
go --set-date 08:00:00 -i a.mp3
check "names on the labels kept, file mode kept" '(( rc == 0 )) && grep -qx "\[Ann\]: first speech --> not a time" a.mp3.vtt && grep -qx "\[Bob\]: long one" a.mp3.vtt && [[ $(cue 3) == "08:00:00.000 --> "* && $(/usr/bin/stat -f %Lp a.mp3.vtt) == 640 ]]'
check "original.vtt still has the labels" 'grep -qx "\[SPEAKER_00\]: past two hours" a.mp3.vtt.speakers/original.vtt && [[ $(cue 3 a.mp3.vtt.speakers/original.vtt) == "08:00:00.000 --> "* ]]'

# FILE: the audio, the .vtt, the .speakers directory (also with a /)
for f in a.mp3 a.mp3.vtt a.mp3.vtt.speakers a.mp3.vtt.speakers/; do
  extracted sd6
  go --set-date 07:00:00 -i $f
  check "FILE $f" '(( rc == 0 )) && [[ $(cue 3) == "07:00:00.000 --> "* && $(cue 3 a.mp3.vtt.speakers/original.vtt) == "07:00:00.000 --> "* ]]'
done
extracted sd7; rm a.mp3
go --set-date 07:00:00 -i a.mp3
check "the audio file may be gone" '(( rc == 0 )) && [[ $(cue 3) == "07:00:00.000 --> "* ]]'
fresh sd8; : > a.mp3
go --set-date 07:00:00 -i a.mp3
check "no VTT and no .speakers: error" '(( rc == 1 )) && grep -q "no such file: ./a.mp3.vtt" err'
# a VTT without a .speakers directory: only the VTT
fresh sd9; cp $FAKE_VTT a.mp3.vtt
go --set-date 07:00:00 -i a.mp3
check "a VTT alone is shifted" '(( rc == 0 )) && [[ $(cue 3) == "07:00:00.000 --> "* ]] && ! grep -q original out'

# a batch: 1 bad file does not stop the rest
fresh sd10; cp $FAKE_VTT a.mp3.vtt; cp $FAKE_VTT c.mp3.vtt
go --set-date 07:00:00 -i a.mp3 b.mp3 c.mp3
check "batch: the failure is reported, the rest done" '(( rc == 1 )) && grep -q "1 of 3 files failed: b.mp3" err && grep -q "no such file: ./b.mp3.vtt" err && [[ $(cue 3) == "07:00:00.000 --> "* && $(cue 3 c.mp3.vtt) == "07:00:00.000 --> "* ]]'
check "batch: each file is announced" 'grep -q "^\[1/3\] a.mp3" out && grep -q "^\[3/3\] c.mp3" out'

# the options
fresh sd11; cp $FAKE_VTT a.mp3.vtt; cp a.mp3.vtt keep.vtt
PATH=/usr/bin:/bin HF_TOKEN= go --set-date 07:00:00 -i a.mp3
check "no whisperx, ffmpeg or token needed" '(( rc == 0 )) && ! grep -q "cannot start" err && [[ $(cue 3) == "07:00:00.000 --> "* ]]'
PATH=$STUBS/no-ffmpeg:/usr/bin:/bin go --set-date 07:00:00 -i a.mp3
check "the no-ffmpeg stub PATH works too" '(( rc == 0 )) && ! grep -q "cannot start" err'
cp keep.vtt a.mp3.vtt
refuse() {
  local name=$1 msg=$2; shift 2
  go "$@"
  check "$name: refused with \"$msg\"" '(( rc == 1 )) && grep -qF -- "${T:t}: $msg" err && cmp -s a.mp3.vtt keep.vtt'
}
refuse "auto" "--set-date: auto is the start of the recording" --set-date auto -i a.mp3
refuse "none" "--set-date wants \"[YYYY-MM-DD] HH:MM:SS\" or relative, not: none" --set-date none -i a.mp3
refuse "a bad time" "--set-date wants \"[YYYY-MM-DD] HH:MM:SS\" or relative, not: 25:00:00" --set-date 25:00:00 -i a.mp3
refuse "a day the calendar lacks" "--set-date: 2024-02-30 is not a day in the calendar" --set-date '2024-02-30 10:00:00' -i a.mp3
refuse "no value" "--set-date needs a value" -i a.mp3 --set-date
refuse "empty value" "--set-date needs a value" --set-date '' -i a.mp3
refuse "--set-date=" "--set-date=: write --set-date VALUE" --set-date= -i a.mp3
refuse "--set-date=relative" "--set-date=relative: write --set-date relative" --set-date=relative -i a.mp3
refuse "-s merge together" "--speakers and --set-date exclude each other" --set-date relative -s merge -i a.mp3
refuse "-s extract before it" "--speakers and --set-date exclude each other" -s extract --set-date relative -i a.mp3
refuse "-s merge-keep-files after it" "--speakers and --set-date exclude each other" -i a.mp3 --set-date relative -s merge-keep-files
refuse "twice" "--set-date is given twice" --set-date relative --set-date relative -i a.mp3
refuse "-d together" "a --set-date run does not transcribe, so it takes no: -d" --set-date relative -d relative -i a.mp3
refuse "--force together" "a --set-date run does not transcribe, so it takes no: --force" --set-date relative --force -i a.mp3
refuse "a WhisperX option together" "a --set-date run does not transcribe, so it takes no: --language" --set-date relative --language nl -i a.mp3
for p in --set --set- --set-d --set-da --set-dat; do
  refuse "$p (a prefix)" "$p: write --set-date" -i a.mp3 $p
done
# --se is not ours: it stays WhisperX's --segment_resolution
fresh sd12; : > a.mp3
export FAKE_ARGV=$W/sd.argv; rm -f $FAKE_ARGV
$T -i a.mp3 --no-diarize --se 5 </dev/null >out 2>err; rc=$?
check "--se still reaches WhisperX" '(( rc == 0 )) && grep -qx -- --se $FAKE_ARGV'
