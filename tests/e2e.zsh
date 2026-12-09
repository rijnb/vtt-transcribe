#!/bin/zsh -f
# End-to-end run with the real tools: WhisperX, ffmpeg and a Hugging Face token. Opt-in, and
# not part of run.zsh. It needs macOS (`say`), whisperx, ffmpeg and $HF_TOKEN, and takes a few
# minutes the first time, when the models download.
#
#   zsh -f tests/e2e.zsh
#
# It makes a 2-voice clip with `say` in a temporary directory (no audio is committed), then
# runs the script on it: 3 short runs with --model tiny (the default device, --cpu, and
# --no-diarize with an explicit date), and 1 run with the default model, large-v3:
# --speakers extract (which must also write voiceprints.json), names typed in, then --speakers merge. It prints the device and the time
# of each run.
zmodload zsh/datetime
VTT_TEST_REAL=1   # keep the real PATH and HF_TOKEN
source ${0:A:h}/lib.zsh
integer npass=0 nfail=0
check() { if eval "$2"; then print -r -- "PASS $1"; npass+=1; else print -r -- "FAIL $1"; nfail+=1; fi; return 0; }

for tool in say ffmpeg whisperx; do
  command -v $tool >/dev/null || { print -u2 "e2e: $tool not found"; exit 1; }
done
[[ -n $HF_TOKEN ]] || { print -u2 "e2e: HF_TOKEN is not set"; exit 1; }

fresh clip
# 6 turns, 2 voices; each is converted to the same format so they can be joined.
lines=(
  "Good morning everyone. Shall we start with the budget for the new project?"
  "Yes please. I sent the numbers last night, and the total is a bit lower than planned."
  "That is good news. What about the schedule? Are we still on track for the first release?"
  "Mostly. The testing takes one more week, so we should plan the release for the end of the month."
  "Fine with me. Let us also book a review meeting with the whole team before that."
  "Agreed. I will send an invitation this afternoon, and then we are done."
)
voices=(Samantha Daniel)
ffmpeg -v error -f lavfi -i anullsrc=r=16000:cl=mono -t 1 -c:a pcm_s16le gap.wav
: > list.txt
for (( i = 1; i <= ${#lines}; i++ )); do
  say -v $voices[$(( (i - 1) % 2 + 1 ))] -o part$i.aiff -- $lines[i]
  ffmpeg -v error -i part$i.aiff -ar 16000 -ac 1 -c:a pcm_s16le part$i.wav
  print "file 'part$i.wav'\nfile 'gap.wav'" >> list.txt
done
ffmpeg -v error -f concat -safe 0 -i list.txt -c:a libmp3lame -q:a 4 meeting.mp3 || { print -u2 "e2e: no clip"; exit 1; }
CLIP=$PWD/meeting.mp3
print "clip: $(ffprobe -v error -show_entries format=duration -of csv=p=0 $CLIP | cut -c1-5) s, 2 voices"

# run NAME ARGS...: runs the script in its own directory; sets rc, SECS, DEVICE
run() {
  local name=$1; shift
  fresh $name
  local t0=$EPOCHREALTIME
  $T -i $CLIP "$@" </dev/null >out 2>err; rc=$?
  SECS=$(( EPOCHREALTIME - t0 ))
  DEVICE=$(sed -n 's/^device: //p' err | head -1)
  printf '  %s: rc=%d, device: %s, %.1f s\n' "$name" $rc "${DEVICE:-?}" $SECS
  (( rc == 0 )) || sed 's/^/    | /' err | tail -15
}
labels() { grep -o '^\[SPEAKER_[0-9]*\]' meeting.mp3.vtt | sort -u | wc -l | tr -d ' '; }

run tiny --model tiny -d relative
check "tiny, default device: a VTT with speaker labels (labels: $(labels))" \
  '(( rc == 0 )) && [[ $(head -1 meeting.mp3.vtt) == WEBVTT ]] && (( $(labels) >= 1 )) && [[ -n $DEVICE ]]'
check "tiny, default device: the transcript has words from the clip" 'grep -qi "budget\|schedule\|release" meeting.mp3.vtt'

run tiny-cpu --model tiny --cpu -d relative
check "tiny --cpu: ran on the CPU" '(( rc == 0 )) && [[ $DEVICE == CPU ]] && [[ -s meeting.mp3.vtt ]]'

run tiny-nodiarize --model tiny --no-diarize -d '2026-01-02 10:00:00'
check "tiny --no-diarize --date: no labels, clock times, the date in the header" \
  '(( rc == 0 )) && [[ $(head -1 meeting.mp3.vtt) == "WEBVTT - 2026-01-02" ]] && ! grep -q "^\[SPEAKER_" meeting.mp3.vtt && grep -q "^10:00:" meeting.mp3.vtt'

run large -s extract -d relative
D=meeting.mp3.vtt.speakers
check "default model, extract: clips, speakers.txt and original.vtt (speakers: $(grep -c '^speaker' $D/speakers.txt 2>/dev/null))" \
  '(( rc == 0 )) && [[ -f $D/original.vtt ]] && [[ -n $(print -l $D/speaker*clip*.mp3(N)) ]] && grep -q "^speaker 1:" $D/speakers.txt'
check "extract: voiceprints.json has 2 labels with 256 numbers each and the SHA-256 of the clip" \
  '"$REAL_PY" -c "import json,sys; d=json.load(open(sys.argv[1])); v=d[\"speakers\"]; sys.exit(not (d[\"version\"] == 1 and d[\"recording\"] == sys.argv[2] and len(v) == 2 and all(len(s[\"vector\"]) == 256 and s[\"seconds\"] > 0 for s in v.values())))" $D/voiceprints.json "sha256:$(shasum -a 256 $CLIP | cut -d" " -f1)"'
integer n=0; while IFS= read -r l; do [[ $l == speaker* ]] || { print -r -- "$l"; continue }; n+=1; print -r -- "${l% }" "Name$n"; done < $D/speakers.txt > $W/names; mv $W/names $D/speakers.txt
t0=$EPOCHREALTIME
$T -i $CLIP -s merge >out 2>err; rc=$?
printf '  merge: rc=%d, %.1f s\n' $rc $(( EPOCHREALTIME - t0 ))
check "merge: the names are in the VTT, the .speakers directory is gone" \
  '(( rc == 0 )) && grep -q "^\[Name1\]" meeting.mp3.vtt && ! grep -q "^\[SPEAKER_" meeting.mp3.vtt && [[ ! -e $D ]]'

print
print "e2e: $npass PASS, $nfail FAIL"
(( nfail == 0 ))
