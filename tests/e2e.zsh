#!/bin/zsh -f
# End-to-end run with the real tools: WhisperX, ffmpeg and a Hugging Face token. Opt-in, and
# not part of run.zsh. It needs macOS (`say`), whisperx, ffmpeg and $HF_TOKEN, and takes a few
# minutes the first time, when the models download.
#
#   zsh -f tests/e2e.zsh
#
# It makes a 2-voice clip with `say` in a temporary directory (no audio is committed), then
# runs the script on it: 3 short runs with --model tiny and no clips (-s none on the default
# device, -s none --cpu, and --no-diarize with an explicit date), and 1 run with the default model, large-v3:
# --speakers extract (which must also write voiceprints.json), names typed in, then --speakers merge. It prints the device and the time
# of each run.
#
# Then a voice-library round trip on 2 more recordings, made with `say` as well, with the same 2
# voices in a different order and other sentences, and --model tiny. It uses the temporary
# XDG_CONFIG_HOME of lib.zsh, so the real library is never read or written: the test checks that
# its directory did not change. Recording 1 is extracted, named and merged (the library learns
# 2 people); recording 2 is extracted, and both names must be pre-filled on the right voices, with
# a guess score; merges of it as it is give each person 2 voiceprints, and merging again changes
# nothing; and --voices off gives blank names and no voiceprints. It prints the guess scores and
# the time of each run.
zmodload zsh/datetime
VTT_TEST_REAL=1   # keep the real PATH and HF_TOKEN
source ${0:A:h}/lib.zsh
integer npass=0 nfail=0
check() { if eval "$2"; then print -r -- "PASS $1"; npass+=1; else print -r -- "FAIL $1"; nfail+=1; fi; return 0; }

# The real library must stay as it is: only its size and time are looked at, before and after.
real_lib_state() { /usr/bin/stat -f '%N %z %m' ~/.config/vtt-transcribe ~/.config/vtt-transcribe/voices.json 2>&1; }
REAL_LIB_BEFORE=$(real_lib_state)

for tool in say ffmpeg whisperx; do
  command -v $tool >/dev/null || { print -u2 "e2e: $tool not found"; exit 1; }
done
[[ -n $HF_TOKEN ]] || { print -u2 "e2e: HF_TOKEN is not set"; exit 1; }

# `say` can hang for good, for example with 2 of them at once. In the background with a limit,
# a hang ends the run with a message: zsh runs no trap while a foreground `say` waits.
say_limited() {
  local pid i
  say "$@" & pid=$!
  for (( i = 0; i < 60; i++ )); do
    kill -0 $pid 2>/dev/null || { wait $pid; return; }
    sleep 1
  done
  kill $pid 2>/dev/null; sleep 1; kill -9 $pid 2>/dev/null
  print -u2 "e2e: say hung for 60 s: say $*"; exit 1
}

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
  say_limited -v $voices[$(( (i - 1) % 2 + 1 ))] -o part$i.aiff -- $lines[i]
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

run tiny --model tiny -s none -d relative
check "tiny, default device: a VTT with speaker labels (labels: $(labels))" \
  '(( rc == 0 )) && [[ $(head -1 meeting.mp3.vtt) == WEBVTT ]] && (( $(labels) >= 1 )) && [[ -n $DEVICE ]]'
check "tiny, default device: the transcript has words from the clip" 'grep -qi "budget\|schedule\|release" meeting.mp3.vtt'

run tiny-cpu --model tiny -s none --cpu -d relative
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

# ---- Voice library round trip, on generated speech only ----
# 2 recordings, the same 2 voices, other sentences, other order. Each voice speaks 4 sentences,
# about 25 s, per recording. The words of each voice's sentences tell which voice a label is.
A=Annika   # the voice Samantha
B=Bram     # the voice Daniel
a1=("The harbor was quiet this morning, and the fishing boats were still tied to the long wooden pier."
    "My grandmother always said that a good cup of tea can fix almost any problem in the world."
    "Next week we plan to repaint the old kitchen in a soft yellow color that feels warm and friendly."
    "I borrowed a heavy book about volcanoes from the library, and I am already halfway through it.")
b1=("The train to the mountains leaves at seven, so we should pack our bags tonight and sleep early."
    "Our neighbor bought a bicycle with a red frame, and he rides it to the market every Saturday."
    "I think the garden needs more water, because the tomatoes are small and the leaves look rather tired."
    "Yesterday the orchestra played a long symphony, and the audience stood up to clap for ten minutes.")
a2=("The old lighthouse keeper told us that the sea is calmest just before the sunrise in autumn."
    "Every morning the bakery on the corner sells warm bread, and the whole street smells wonderful."
    "We carved a big pumpkin for the party, and the children put a candle inside it."
    "She forgot her umbrella again, so she walked home in the rain and arrived completely wet.")
b2=("The museum opens a new exhibition about ancient ships, and I would like to see it soon."
    "Please remember to buy milk, eggs and cheese, because the refrigerator is nearly empty again."
    "My cousin plays the violin in a small band, and they perform in the park every summer."
    "The airplane landed late, so we missed the last bus and had to take a taxi home.")
words_a1='harbor|grandmother|tea|kitchen|yellow|volcanoes|library|borrowed'
words_b1='train|mountains|neighbor|bicycle|garden|tomatoes|orchestra|symphony'
words_a2='lighthouse|sunrise|bakery|bread|pumpkin|candle|umbrella'
words_b2='museum|exhibition|ships|milk|cheese|violin|band|airplane|taxi'

fresh rec
# mkrec OUT FIRST: 8 turns that alternate between the 2 voices, FIRST (A or B) speaking first;
# the sentences come from the arrays a$N and b$N, with N the 1st digit of OUT (rec1 or rec2).
# Sets SECS_A and SECS_B, the seconds each voice speaks.
mkrec() {
  local out=$1 first=$2 n=${1[4]} who v i=0 sec
  local -a sa sb
  sa=("${(@P)${:-a$n}}") sb=("${(@P)${:-b$n}}")
  integer ia=1 ib=1
  : > list-$out.txt
  SECS_A=0 SECS_B=0
  for (( i = 0; i < 8; i++ )); do
    if [[ $first == A ]]; then who=$(( i % 2 == 0 ? 1 : 2 )); else who=$(( i % 2 == 0 ? 2 : 1 )); fi
    if (( who == 1 )); then v=Samantha; text=$sa[ia]; ia+=1; else v=Daniel; text=$sb[ib]; ib+=1; fi
    say_limited -v $v -o $out-$i.aiff -- $text
    ffmpeg -v error -i $out-$i.aiff -ar 16000 -ac 1 -c:a pcm_s16le $out-$i.wav
    sec=$(ffprobe -v error -show_entries format=duration -of csv=p=0 $out-$i.wav)
    if (( who == 1 )); then SECS_A=$(( SECS_A + sec )); else SECS_B=$(( SECS_B + sec )); fi
    print "file '$out-$i.wav'\nfile 'gap.wav'" >> list-$out.txt
  done
  ffmpeg -v error -f concat -safe 0 -i list-$out.txt -c:a libmp3lame -q:a 4 $out.mp3
}
ffmpeg -v error -f lavfi -i anullsrc=r=16000:cl=mono -t 1 -c:a pcm_s16le gap.wav
mkrec rec1 A || { print -u2 "e2e: no recording 1"; exit 1; }
printf 'recording 1: %s voice, %.0f s, %s voice, %.0f s\n' $A $SECS_A $B $SECS_B
check "recording 1: each voice speaks at least 15 s" '(( SECS_A >= 15 && SECS_B >= 15 ))'
mkrec rec2 B || { print -u2 "e2e: no recording 2"; exit 1; }
printf 'recording 2: %s voice, %.0f s, %s voice, %.0f s, the other voice first\n' $A $SECS_A $B $SECS_B
check "recording 2: each voice speaks at least 15 s" '(( SECS_A >= 15 && SECS_B >= 15 ))'
REC=$PWD

# The work directory of the round trip: the .speakers directory and the VTTs stay between runs.
# The same synthetic voices were learned by the merge above, so this round trip has a library of its own.
mkdir $W/voices && cd $W/voices
export XDG_CONFIG_HOME=$W/config-voices
LIB=$XDG_CONFIG_HOME/vtt-transcribe/voices.json
# vrun NAME ARGS...: runs the script on the recording named by the 1st word of ARGS (rec1 or rec2)
# in the current directory; sets rc, OUT (stdout and stderr) and prints the time
vrun() {
  local name=$1 rec=$2; shift 2
  local t0=$EPOCHREALTIME
  $T -i $REC/$rec.mp3 "$@" </dev/null >out 2>err; rc=$?
  OUT=$(<out; <err)
  printf '  %s: rc=%d, %.1f s\n' "$name" $rc $(( EPOCHREALTIME - t0 ))
  (( rc == 0 )) || sed 's/^/    | /' err | tail -15
}
# label_voice REC N: A or B (or ? if unsure) for speaker N in original.vtt, by the words of each
# voice's sentences, from the cues that carry the label SPEAKER_(N-1)
label_voice() {
  local lab=$(printf 'SPEAKER_%02d' $(( $2 - 1 ))) wa=words_a${1[4]} wb=words_b${1[4]} na nb
  na=$(grep -F "[$lab]" $D/original.vtt | grep -ciwE "${(P)wa}")
  nb=$(grep -F "[$lab]" $D/original.vtt | grep -ciwE "${(P)wb}")
  if (( na > nb )); then print A; elif (( nb > na )); then print B; else print ?; fi
}
# nameof VOICE: the person's name for A or B
nameof() { [[ $1 == A ]] && print $A || print $B; }
# fill_names REC: writes each speaker's name, by the voice of its label, into speakers.txt
fill_names() {
  local l n
  while IFS= read -r l; do
    if [[ $l == speaker* ]]; then n=${${l#speaker }%%:*}; print -r -- "speaker $n: $(nameof $(label_voice $1 $n))"; else print -r -- "$l"; fi
  done < $D/speakers.txt > $W/names; mv $W/names $D/speakers.txt
}
voiceprints() { "$REAL_PY" -I -c "import json,sys; p=json.load(open(sys.argv[1]))['people']; print(len(next(x for x in p if x['name']==sys.argv[2])['voiceprints']))" $LIB $1 2>/dev/null; }
sha() { shasum -a 256 $LIB | cut -d' ' -f1; }

# Recording 1: extract, name by hand, merge.
D=rec1.mp3.vtt.speakers
vrun "rec1 extract" rec1 -s extract --model tiny -d relative
check "rec1 extract: 2 speakers, and no library yet, so no guesses" \
  '(( rc == 0 )) && [[ $(grep -c "^speaker" $D/speakers.txt) == 2 ]] && ! grep -q "(guess" $D/speakers.txt && [[ ! -e $LIB ]]'
V1=$(for n in 1 2; do label_voice rec1 $n; done | tr -d '\n')
check "rec1: the 2 labels are the 2 voices, by their words (voices of speakers 1 and 2: $V1)" '[[ $V1 == AB || $V1 == BA ]]'
fill_names rec1
vrun "rec1 merge" rec1 -s merge
check "rec1 merge: Learned: 2 voices" '(( rc == 0 )) && [[ $OUT == *"Learned: 2 voices ("* ]]'
LISTED=$($T --voices list 2>&1)
check "--voices list: both people, 1 voiceprint each" '[[ $LISTED == *"$A: 1 voiceprint, newest added "* && $LISTED == *"$B: 1 voiceprint, newest added "* ]]'
check "the library is in the temporary XDG_CONFIG_HOME, mode 600 in a directory of mode 700" \
  '[[ -f $LIB && $(stat -f %Lp $LIB) == 600 && $(stat -f %Lp ${LIB:h}) == 700 ]]'

# Recording 2: the same voices, in the other order, with other sentences.
D=rec2.mp3.vtt.speakers
vrun "rec2 extract" rec2 -s extract --model tiny -d relative
check "rec2 extract: 2 speakers" '(( rc == 0 )) && [[ $(grep -c "^speaker" $D/speakers.txt) == 2 ]]'
V2=$(for n in 1 2; do label_voice rec2 $n; done | tr -d '\n')
check "rec2: the 2 labels are the 2 voices, in the other order than in rec 1 (voices of speakers 1 and 2: $V2)" \
  '[[ $V2 == AB || $V2 == BA ]] && [[ $V2 != $V1 ]]'
GUESS=()
for n in 1 2; do
  name=$(nameof $(label_voice rec2 $n)); line=$(grep "^speaker $n:" $D/speakers.txt)
  check "rec2 extract: speaker $n has the voice of $name, and the name $name (guess 0.xx)" \
    '[[ $line =~ "^speaker $n: $name \\(guess (0\\.[0-9]+)\\)$" ]]'
  GUESS+=("$name ${match[1]:-?}")
done
print "  guess scores on recording 2: ${(j:, :)GUESS}"
check "rec2 extract: guesses.json has the 2 guesses" \
  '"$REAL_PY" -I -c "import json,sys; g=json.load(open(sys.argv[1])); sys.exit(len(g[\"guesses\"]) != 2)" $D/guesses.json'
check "rec2 extract: voiceprints.json and guesses.json have mode 600" \
  '[[ $(stat -f %Lp $D/voiceprints.json) == 600 && $(stat -f %Lp $D/guesses.json) == 600 ]]'
cp $LIB $W/lib.after-rec1
vrun "rec2 merge, as extracted" rec2 -s merge-keep-files
check "rec2 merge without edits: Learned: 2 voices, and each person has 2 voiceprints" \
  '(( rc == 0 )) && [[ $OUT == *"Learned: 2 voices ("* && $OUT != *Corrected* && $(voiceprints $A) == 2 && $(voiceprints $B) == 2 ]]'
check "rec2 merge: the names are in the VTT, with no guess marker" \
  'grep -q "^\[$A\]" rec2.mp3.vtt && grep -q "^\[$B\]" rec2.mp3.vtt && ! grep -q "(guess" rec2.mp3.vtt'
H1=$(sha)
vrun "rec2 merge again" rec2 -s merge-keep-files
check "a 2nd merge changes nothing: the library is byte-identical, and nothing is reported" \
  '(( rc == 0 )) && [[ $(sha) == $H1 ]] && [[ $OUT != *Learned* && $OUT != *Corrected* ]]'
vrun "rec2 merge, final" rec2 -s merge
check "the last merge deletes the .speakers directory and leaves the library as it was" \
  '(( rc == 0 )) && [[ ! -e $D && $(sha) == $H1 ]]'

# --voices off: the same recording again, no pre-filled names.
vrun "rec2 extract, --voices off" rec2 -s extract --model tiny -d relative --voices off --force
check "--voices off: blank names, no guesses.json, no voiceprints.json, and the library as it was" \
  '(( rc == 0 )) && [[ $(grep -c "^speaker [0-9]*: *$" $D/speakers.txt) == 2 ]] && ! grep -q "(guess" $D/speakers.txt && [[ ! -e $D/guesses.json && ! -e $D/voiceprints.json && $(sha) == $H1 ]]'

check "the real voice library did not change" '[[ $(real_lib_state) == $REAL_LIB_BEFORE ]]'

print
print "e2e: $npass PASS, $nfail FAIL"
(( nfail == 0 ))
