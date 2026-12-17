#!/bin/zsh -f
# -s extract asks WhisperX for the voiceprints and writes voiceprints.json next to the clips.
# The stub python writes a WhisperX JSON with fixed vectors; lib/voices.py runs for real.
source ${0:A:h}/lib.zsh
export FAKE_ARGV=$W/vp.argv
D=a.mp3.vtt.speakers
go() { rm -f $FAKE_ARGV; $T "$@" </dev/null >out 2>err; rc=$?; }
# json EXPR: evaluates a Python expression on the data of $D/voiceprints.json, prints it
json() { "${VTT_TEST_REAL_PY:-/usr/bin/python3}" -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' $D/voiceprints.json "$1"; }

fresh vp1; print -r -- "some audio, 2 voices" > a.mp3
go -s extract -i a.mp3 -d relative
check "extract asks WhisperX for the embeddings and for every format, VTT included" \
  '(( rc == 0 )) && grep -qx -- --speaker_embeddings $FAKE_ARGV && grep -qx -- all $FAKE_ARGV && ! grep -qx -- vtt $FAKE_ARGV'
check "extract: exactly 1 VTT, clips and speakers.txt as before" \
  '[[ -f a.mp3.vtt && -f $D/original.vtt && -f "$D/speaker 1, clip 1.mp3" ]] && speakers_file_ok $D/speakers.txt 2'
check "extract: no other WhisperX output (srt, txt, tsv, the JSON itself) leaks out of the work directory" \
  '[[ -z $(print -l *.json(N) *.srt(N) *.txt(N) *.tsv(N) $D/*.srt(N) $D/*.tsv(N)) && $(print -l $D/*.json) == $D/voiceprints.json ]]'
check "voiceprints.json is in the .speakers directory, mode 600" '[[ -f $D/voiceprints.json && $(/usr/bin/stat -f %Lp $D/voiceprints.json) == 600 ]]'
# The .speakers directory holds voiceprints and clips: mode 700 whatever the umask, also when
# --force makes it again.
fresh vp1m; print -r -- "some audio, 2 voices" > a.mp3
(umask 022; go -s extract -i a.mp3 -d relative; print $rc > rc)
check "extract with umask 022: the .speakers directory is mode 700" '(( $(<rc) == 0 )) && [[ $(/usr/bin/stat -f %Lp $D) == 700 ]]'
chmod 755 $D
(umask 022; go -s extract -i a.mp3 -d relative --force; print $rc > rc)
check "extract --force with umask 022: the new .speakers directory is mode 700" '(( $(<rc) == 0 )) && [[ $(/usr/bin/stat -f %Lp $D) == 700 ]]'
cd $W/vp1
check "voiceprints.json: version 1, labels, seconds" \
  '[[ $(json "d[\"version\"]") == 1 && $(json "\",\".join(sorted(d[\"speakers\"]))") == SPEAKER_00,SPEAKER_01 && $(json "d[\"speakers\"][\"SPEAKER_00\"][\"seconds\"]") == 5.75 && $(json "d[\"speakers\"][\"SPEAKER_01\"][\"seconds\"]") == 2.5 ]]'
check "voiceprints.json: 256 numbers per label, the fixed vectors" \
  '[[ $(json "[len(s[\"vector\"]) for s in d[\"speakers\"].values()]") == "[256, 256]" && $(json "d[\"speakers\"][\"SPEAKER_00\"][\"vector\"][:3]") == "[1.0, 1.00391, 1.00781]" && $(json "d[\"speakers\"][\"SPEAKER_01\"][\"vector\"][:3]") == "[1.0, -1.0, 1.0]" ]]'
check "voiceprints.json: the recording is sha256: and the SHA-256 of the audio file" \
  '[[ $(json "d[\"recording\"]") == "sha256:$(shasum -a 256 a.mp3 | cut -d" " -f1)" ]]'
check "voiceprints.json holds nothing else (no file name, no text)" '[[ $(json "\",\".join(sorted(d))") == recording,speakers,version ]] && ! grep -q "a.mp3\|hello" $D/voiceprints.json'
check "no warning on a good run" '! grep -qi "voiceprint" err'

# The same content under another name is the same recording.
cp a.mp3 b.mp3; go -s extract -i b.mp3 -d relative
D=b.mp3.vtt.speakers
check "a copy under another name has the same recording id" '(( rc == 0 )) && [[ $(json "d[\"recording\"]") == "sha256:$(shasum -a 256 a.mp3 | cut -d" " -f1)" ]]'
D=a.mp3.vtt.speakers

# Merge: a normal merge deletes the directory, voiceprints.json included; keep-files keeps it.
print -l 'speaker 1: Ann' 'speaker 2: Bob' > $D/speakers.txt
go -s merge-keep-files -i a.mp3
check "merge-keep-files keeps voiceprints.json" '(( rc == 0 )) && [[ -f $D/voiceprints.json ]]'
go -s merge -i a.mp3
check "a normal merge deletes the directory, voiceprints.json with it" '(( rc == 0 )) && [[ ! -e $D ]]'

# --speaker_embeddings in other modes stays a pass-through, once, and the JSON is not asked for.
fresh vp2; print -r -- x > a.mp3
go -s none -i a.mp3 --speaker_embeddings
check "plain run: --speaker_embeddings from the user is passed on, and the format stays vtt" \
  '(( rc == 0 )) && [[ $(grep -cx -- --speaker_embeddings $FAKE_ARGV) == 1 ]] && grep -qx -- vtt $FAKE_ARGV && ! grep -qx -- all $FAKE_ARGV && [[ ! -e a.mp3.vtt.speakers ]]'
fresh vp2x; print -r -- x > a.mp3
go -i a.mp3 -s extract --speaker_embeddings
check "extract with --speaker_embeddings given too: still 1 VTT and voiceprints" \
  '(( rc == 0 )) && [[ -f $D/voiceprints.json && -f a.mp3.vtt ]]'

# What goes wrong must not cost the transcript or the clips.
broken() {   # NAME FAKE_EMB WARNING: extract still works, the warnings are said, there is no voiceprints.json
  fresh $1; print -r -- x > a.mp3
  FAKE_EMB=$2 go -s extract -i a.mp3 -d relative
  check "$1: extract succeeds with the VTT, the clips and speakers.txt" \
    '(( rc == 0 )) && [[ -f a.mp3.vtt && -f $D/original.vtt && -f "$D/speaker 2, clip 1.mp3" ]] && speakers_file_ok $D/speakers.txt 2'
  check "$1: warns about $3" 'grep -q -- "$3" err && grep -q "no voiceprints for a.mp3" err'
}
broken vp-none none "no speaker_embeddings"
check "vp-none: no voiceprints.json" '[[ ! -e $D/voiceprints.json ]]'
broken vp-nojson nojson "WhisperX wrote no JSON"
check "vp-nojson: no voiceprints.json" '[[ ! -e $D/voiceprints.json ]]'
broken vp-allbad allbad "no usable vector"
check "vp-allbad: no voiceprints.json, and no leftover temporary file" '[[ ! -e $D/voiceprints.json && -z $(print -l $D/*.tmp(N)) ]]'
check "vp-allbad: the merge hint is printed as usual" 'grep -q -- "-s merge -i a.mp3" out'

fresh vp-bad; print -r -- x > a.mp3
FAKE_EMB=bad go -s extract -i a.mp3 -d relative
check "1 label without a usable vector: it is left out with a warning, the other stays" \
  '(( rc == 0 )) && [[ $(json "\",\".join(d[\"speakers\"])") == SPEAKER_00 ]] && grep -q "voiceprints: SPEAKER_01 has no usable 256-number vector" err && ! grep -q "no voiceprints for" err'

# A broken JSON file, and an audio file that cannot be read, in lib/voices.py itself.
PYX=${VTT_TEST_REAL_PY:-/usr/bin/python3}
fresh vp-lib; print -r -- x > a.mp3
vec() { "$PYX" -c 'import sys; print(", ".join(["1.0"] * int(sys.argv[1])))' $1; }
print -r -- "{\"segments\": [{\"speaker\": \"S\", \"start\": 0, \"end\": 1}], \"speaker_embeddings\": {\"S\": [$(vec 256)], \"Z\": [$(vec 255)]}}" > ok.json
print -r -- '{not json' > broken.json
print -r -- "{\"segments\": [{\"speaker\": \"S\", \"start\": 0, \"end\": 1}], \"speaker_embeddings\": {\"S\": [$(vec 255), 0.0, NaN]}}" > nan.json
print -r -- "{\"segments\": [{\"speaker\": \"S\", \"start\": 3, \"end\": 1}, {\"speaker\": \"S\", \"start\": 1, \"end\": 3}], \"speaker_embeddings\": {\"S\": [$(vec 256)]}}" > seg.json
print -r -- "{\"speaker_embeddings\": {\"S\": [$("$PYX" -c 'print(", ".join(["0"] * 256))')]}}" > zero.json
lib() { "$PYX" $ROOT/lib/voices.py "$@" >lout 2>lerr; rc=$?; }
lib voiceprints ok.json a.mp3 out.json
check "voices.py: 1 good label, 1 short vector left out" \
  '(( rc == 0 )) && [[ $("$PYX" -c "import json; print(list(json.load(open(\"out.json\"))[\"speakers\"])[0])") == S ]] && grep -q "Z has no usable 256-number vector" lerr'
lib voiceprints broken.json a.mp3 out2.json
check "voices.py: a JSON that does not parse: exit 1, nothing written" '(( rc == 1 )) && grep -q "cannot read WhisperX.s JSON broken.json" lerr && [[ ! -e out2.json ]]'
lib voiceprints nan.json a.mp3 out3.json
check "voices.py: a NaN in a vector: exit 1, nothing written" '(( rc == 1 )) && grep -q "S has no usable" lerr && [[ ! -e out3.json ]]'
lib voiceprints zero.json a.mp3 out4.json
check "voices.py: an all-zero vector (no norm): exit 1, nothing written" '(( rc == 1 )) && grep -q "S has no usable" lerr && [[ ! -e out4.json ]]'
lib voiceprints ok.json missing.mp3 out5.json
check "voices.py: an audio file that cannot be read: exit 1, nothing written" '(( rc == 1 )) && grep -q "cannot read missing.mp3" lerr && [[ ! -e out5.json ]]'
lib voiceprints seg.json a.mp3 out6.json
check "voices.py: a segment that ends before it starts is not counted, with a warning" \
  '(( rc == 0 )) && [[ $("$PYX" -c "import json; print(json.load(open(\"out6.json\"))[\"speakers\"][\"S\"][\"seconds\"])") == 2.0 ]] && grep -q "not counted" lerr'
lib voiceprints ok.json a.mp3
check "voices.py: wrong arguments: usage, exit 2" '(( rc == 2 )) && grep -q "^usage:" lerr'

# The script needs lib/voices.py for an extract, and says so before it does anything.
fresh vp-nolib; print -r -- x > a.mp3
mkdir fakeroot; cp $ROOT/vtt-transcribe.sh fakeroot/; mkdir fakeroot/lib; cp $ROOT/lib/whisperx_run.py fakeroot/lib/
fakeroot/vtt-transcribe.sh -s extract -i a.mp3 </dev/null >out 2>err; rc=$?
check "extract without lib/voices.py: exit 1 before transcribing, naming the file" \
  '(( rc == 1 )) && grep -q "lib/voices.py not found" err && [[ ! -e a.mp3.vtt ]]'
fakeroot/vtt-transcribe.sh -s none -i a.mp3 </dev/null >out 2>err; rc=$?
check "a plain run does not need lib/voices.py" '(( rc == 0 )) && [[ -f a.mp3.vtt ]]'

# The help and the README say what the file is, and that it is biometric data that stays local.
$T -h > help.txt
for doc in help.txt $ROOT/README.md; do
  check "${doc:t} mentions voiceprints.json and that it is biometric data" 'grep -q "voiceprints.json" $doc && grep -qi "biometric" $doc'
done

# A WhisperX without --speaker_embeddings (3.3.1 and older): an extract that wants voiceprints
# stops before WhisperX runs and says what works instead; the other modes go on.
fresh vpold; : > a.mp3; : > b.mp3
FAKE_NO_EMB=1 go -i a.mp3
check "old WhisperX: extract refused before WhisperX runs, naming its version and the ways out" \
  '(( rc == 1 )) && [[ ! -e $FAKE_ARGV && ! -e a.mp3.vtt ]] && grep -q "WhisperX 3.3.1 has no --speaker_embeddings" err && grep -q -- "--voices off" err && grep -q -- "-s none" err'
FAKE_NO_EMB=1 go -i a.mp3 b.mp3
check "old WhisperX: a batch is refused once, before any file runs" \
  '(( rc == 1 )) && [[ $(grep -c "has no --speaker_embeddings" err) == 1 && ! -e a.mp3.vtt && ! -e b.mp3.vtt ]]'
FAKE_NO_EMB=1 go -i a.mp3 --voices off
check "old WhisperX: extract --voices off runs, without --speaker_embeddings" \
  '(( rc == 0 )) && [[ -f a.mp3.vtt ]] && ! grep -qx -- --speaker_embeddings $FAKE_ARGV'
fresh vpold2; : > a.mp3
FAKE_NO_EMB=1 go -s none -i a.mp3
check "old WhisperX: -s none runs" '(( rc == 0 )) && [[ -f a.mp3.vtt ]]'
