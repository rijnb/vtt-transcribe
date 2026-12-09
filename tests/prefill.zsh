#!/bin/zsh -f
# Pre-filled speakers.txt: extract matches the voiceprints with the voice library and writes the
# guesses as "Ann (guess 0.84)"; merge reads the marker as the name. Synthetic data only: the
# stub WhisperX writes fixed vectors, and the library is built to have an exact cosine with them.
source ${0:A:h}/lib.zsh
PYX=${VTT_TEST_REAL_PY:-/usr/bin/python3}
D=a.mp3.vtt.speakers
S=$D/speakers.txt
export FAKE_LONG=1   # both speakers have more than the 10 s of speech that matching needs

# mklib FILE COS: a library with Ann, whose voiceprint has cosine COS with the stub's speaker 1
# (SPEAKER_00), and Bob, whose voiceprint is far from both stub speakers.
cat > $W/mklib.py <<'PY'
import json, math, sys
out, cos = sys.argv[1], float(sys.argv[2])
u = [float("%.6g" % (1 + i / 256)) for i in range(256)]     # the stub's SPEAKER_00
w = [1.0 if i % 2 == 0 else -1.0 for i in range(256)]       # the stub's SPEAKER_01
nu = math.hypot(*u); u = [x / nu for x in u]
nw = math.hypot(*w); w = [x / nw for x in w]
z = [0.0, 0.0, 1.0] + [0.0] * 253                            # made orthogonal to both stub speakers
for a in (u, w, u, w):
    d = sum(p * q for p, q in zip(z, a)); z = [q - d * p for p, q in zip(a, z)]
nz = math.hypot(*z); z = [x / nz for x in z]
ann = [cos * a + math.sqrt(1 - cos * cos) * b for a, b in zip(u, z)]
bob = [1.0] + [0.0] * 255
def person(name, vec):
    return {"name": name, "voiceprints": [{"source": {"recording": "sha256:other", "label": "SPEAKER_07"},
                                           "added": "2026-12-01", "seconds": 60.0, "vector": vec}]}
json.dump({"version": 1, "people": [person("Ann", ann), person("Bob", bob)]}, open(out, "w"))
PY
mklib() { mkdir -p $XDG_CONFIG_HOME/vtt-transcribe; "$PYX" $W/mklib.py $XDG_CONFIG_HOME/vtt-transcribe/voices.json $1; }
LIBF=$XDG_CONFIG_HOME/vtt-transcribe/voices.json
go() { $T "$@" </dev/null >out 2>err; rc=$?; }
# g EXPR: a Python expression on the data of $D/guesses.json
g() { "$PYX" -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' $D/guesses.json "$1"; }

# 1 library person matches speaker 1 above T, the other matches nobody.
fresh p1; print -r -- x > a.mp3; mklib 0.84
before=$(shasum -a 256 $LIBF)
go -s extract -i a.mp3 -d relative
grep '^#' $S | sed 's/^/  | /'; grep '^speaker' $S | sed 's/^/  | /'
check "a guessed speaker's line has the name and the marker with the score" '(( rc == 0 )) && grep -qxF "speaker 1: Ann (guess 0.84)" $S'
check "a speaker without a guess stays blank" 'grep -qx "speaker 2: " $S'
check "speakers.txt: a header of comments, then 1 line per speaker" 'speakers_file_ok $S 2'
check "every speaker has its clips, guessed or not" '[[ -f "$D/speaker 1, clip 1.mp3" && -f "$D/speaker 2, clip 1.mp3" ]]'
check "guesses.json is in the .speakers directory, mode 600, with the guess and nothing else" \
  '[[ $(/usr/bin/stat -f %Lp $D/guesses.json) == 600 && $(g "d[\"guesses\"]") == "{'"'"'SPEAKER_00'"'"': {'"'"'name'"'"': '"'"'Ann'"'"', '"'"'score'"'"': 0.84}}" && $(g "d[\"recording\"]") == "sha256:$(shasum -a 256 a.mp3 | cut -d" " -f1)" ]]'
check "the header explains the guess marker" \
  'grep -qF "# A name with (guess 0.84) was filled in from earlier recordings, with its similarity score;" $S && grep -qF "# listen to its clips and keep it, or type the right name over it." $S'
check "no warning" '! grep -q "voices:" err'
check "extract never writes the library" '[[ $(shasum -a 256 $LIBF) == $before ]]'

# The score is rounded to 2 decimals, not cut.
fresh p1r; print -r -- x > a.mp3; mklib 0.846
go -s extract -i a.mp3 -d relative
check "the score has 2 decimals, rounded: 0.846 is 0.85" 'grep -qxF "speaker 1: Ann (guess 0.85)" $S'

# Without XDG_CONFIG_HOME the library is ~/.config/vtt-transcribe/voices.json under $HOME.
fresh p1h; print -r -- x > a.mp3; mkdir -p home/.config/vtt-transcribe; "$PYX" $W/mklib.py home/.config/vtt-transcribe/voices.json 0.84
env -u XDG_CONFIG_HOME HOME=$PWD/home $T -s extract -i a.mp3 -d relative </dev/null >out 2>err; rc=$?
check "no XDG_CONFIG_HOME: the library is read from \$HOME/.config" '(( rc == 0 )) && grep -qxF "speaker 1: Ann (guess 0.84)" $S'

# Merge: the marker is not part of the name.
fresh m1; print -r -- x > a.mp3; mklib 0.84
go -s extract -i a.mp3 -d relative
print -l 'speaker 1: Ann (guess 0.84)' 'speaker 2: Bob' > $S   # as the user leaves it
go -s merge-keep-files -i a.mp3
check "merge: a guess left as it is gives the name Ann, 2 of 2 named" \
  '(( rc == 0 )) && grep -q "^\[Ann\]: " a.mp3.vtt && grep -q "2 of 2 speakers named" out && ! grep -q "guess" a.mp3.vtt'
check "merge-keep-files keeps guesses.json, voiceprints.json and the clips" \
  '[[ -f $D/guesses.json && -f $D/voiceprints.json && -f "$D/speaker 1, clip 1.mp3" ]]'
go -s merge -i a.mp3
check "a normal merge deletes the directory, guesses.json with it" '(( rc == 0 )) && [[ ! -e $D ]]'

# Only the exact trailing form is a marker.
merged() {   # TEXT [TEXT2]: extract, type TEXT for speaker 1 and TEXT2 (default Bob) for speaker 2, merge
  go -s extract -i a.mp3 -d relative --force
  print -rl -- "speaker 1: $1" "speaker 2: ${2:-Bob}" > $S
  go -s merge-keep-files -i a.mp3
}
fresh m2; print -r -- x > a.mp3
merged 'Ann   (guess 0.84)'
check "spaces before the marker are stripped too" '(( rc == 0 )) && grep -q "^\[Ann\]: " a.mp3.vtt'
merged 'Ann (HR)'
check "Ann (HR) stays a name" '(( rc == 0 )) && grep -q "^\[Ann (HR)\]: " a.mp3.vtt'
merged 'Ann (guess)'
check "Ann (guess) stays a name" '(( rc == 0 )) && grep -q "^\[Ann (guess)\]: " a.mp3.vtt'
merged 'Ann (guess 1)'
check "Ann (guess 1), without a decimal point, stays a name" '(( rc == 0 )) && grep -q "^\[Ann (guess 1)\]: " a.mp3.vtt'
merged 'Ann (guess 0.84) Jr'
check "a marker that is not at the end stays in the name" '(( rc == 0 )) && grep -q "^\[Ann (guess 0.84) Jr\]: " a.mp3.vtt'
merged 'Ann (HR) (guess 0.84)'
check "only the marker goes: Ann (HR) (guess 0.84) is Ann (HR)" '(( rc == 0 )) && grep -q "^\[Ann (HR)\]: " a.mp3.vtt'
merged 'Ann? (guess 0.84)'
check "Ann? (guess 0.84) is the uncertain name Ann?" '(( rc == 0 )) && grep -q "^\[Ann?\]: " a.mp3.vtt && grep -q "1 uncertain" out'
merged '? (guess 0.84)'
check "? (guess 0.84) is unknown" '(( rc == 0 )) && grep -q "^\[SPEAKER_00\]: " a.mp3.vtt && grep -q "1 unknown" out'
merged '(guess 0.84)'
check "a line that is only a marker is a blank name: not named yet, rc 1" '(( rc == 1 )) && grep -q "speaker 1 has no name yet" err'
merged 'Ann (guess 0.84)' '=1 (guess 0.7)'
check "=1 (guess 0.7) is still a reference" '(( rc == 0 )) && [[ $(grep -c "^\[Ann\]: " a.mp3.vtt) == 2 ]]'

# No library: nothing changes, and nothing is said.
fresh n1; print -r -- x > a.mp3; rm -rf $XDG_CONFIG_HOME
go -s extract -i a.mp3 -d relative
check "no library: blank names, no guesses.json, no warning" \
  '(( rc == 0 )) && grep -qx "speaker 1: " $S && grep -qx "speaker 2: " $S && [[ ! -e $D/guesses.json ]] && ! grep -qi "voice\|library\|guess" err'
check "no library: the header says nothing of guesses, the library is not made" \
  'speakers_file_ok $S 2 && ! grep -qi guess $S && [[ ! -e $XDG_CONFIG_HOME ]]'

# A library without a match gives no guesses.json either.
fresh n2; print -r -- x > a.mp3; mklib 0.3
go -s extract -i a.mp3 -d relative
check "a library with no match: blank names, no guesses.json, no guess in the header, no warning" \
  '(( rc == 0 )) && grep -qx "speaker 1: " $S && [[ ! -e $D/guesses.json ]] && ! grep -qi guess $S && ! grep -qi "voice" err'

# No voiceprints: nothing to match, and only the voiceprint warnings.
fresh n3; print -r -- x > a.mp3; mklib 0.84
FAKE_EMB=none go -s extract -i a.mp3 -d relative
check "no voiceprints: blank names, no guesses.json, only the voiceprint warnings" \
  '(( rc == 0 )) && grep -qx "speaker 1: " $S && [[ ! -e $D/guesses.json ]] && grep -q "no voiceprints for a.mp3" err && ! grep -q "voices:" err'

# A broken library: 1 warning, blank names, extract still succeeds, and the library stays as it was.
fresh b1; print -r -- x > a.mp3; mkdir -p $XDG_CONFIG_HOME/vtt-transcribe; print -r -- '{not json' > $LIBF
go -s extract -i a.mp3 -d relative
check "a broken library: extract succeeds, names are blank, no guesses.json" \
  '(( rc == 0 )) && [[ -f a.mp3.vtt && -f "$D/speaker 2, clip 1.mp3" ]] && speakers_file_ok $S 2 && grep -qx "speaker 1: " $S && [[ ! -e $D/guesses.json ]]'
check "a broken library: exactly 1 warning, naming the library" \
  '[[ $(grep -c "voices:" err) == 1 ]] && grep -q "voices: cannot use the voice library $LIBF" err'
check "a broken library stays as it was" '[[ $(<$LIBF) == "{not json" ]]'
rm -f $LIBF; mkdir $LIBF
go -s extract -i a.mp3 -d relative --force
check "a library that is a directory: 1 warning, blank names" \
  '(( rc == 0 )) && [[ $(grep -c "voices:" err) == 1 ]] && grep -qx "speaker 1: " $S'
rmdir $LIBF

# A match that fails: 1 warning, extract still succeeds. lib/voices.py is replaced by one whose
# match fails.
fresh f1; print -r -- x > a.mp3; mklib 0.84
mkdir fakeroot; cp $ROOT/vtt-transcribe.sh fakeroot/; mkdir fakeroot/lib; cp $ROOT/lib/whisperx_run.py fakeroot/lib/
cat > fakeroot/lib/voices.py <<PY
import runpy, sys
if sys.argv[1] == "match":
    print("boom", file=sys.stderr)
    sys.exit(1)
runpy.run_path("$ROOT/lib/voices.py", run_name="__main__")
PY
fakeroot/vtt-transcribe.sh -s extract -i a.mp3 -d relative </dev/null >out 2>err; rc=$?
check "a failing match: extract succeeds, names blank, no guesses.json, 1 warning" \
  '(( rc == 0 )) && [[ -f a.mp3.vtt && -f "$D/speaker 1, clip 1.mp3" ]] && speakers_file_ok $S 2 && grep -qx "speaker 1: " $S && [[ ! -e $D/guesses.json ]] && [[ $(grep -c "voices:" err) == 1 ]] && grep -q "voices: boom" err'

# A guess that speakers.txt cannot hold is left out, with a warning.
fresh g1; print -r -- x > a.mp3; mklib 0.84
"$PYX" - <<PY
import json
p = "$LIBF"; d = json.load(open(p)); d["people"][0]["name"] = "=Ann"; json.dump(d, open(p, "w"))
PY
go -s extract -i a.mp3 -d relative
check "a name that starts with = is not filled in: blank, 1 warning, merge is not broken" \
  '(( rc == 0 )) && grep -qx "speaker 1: " $S && [[ $(grep -c "voices:" err) == 1 ]] && grep -q "not a name that speakers.txt can hold" err'

# The help and the README describe the marker.
$T -h > help.txt
for doc in help.txt $ROOT/README.md; do
  check "${doc:t} describes the (guess 0.84) marker and the local library" \
    'grep -qF "(guess 0.84)" $doc && grep -q "voices.json" $doc'
done
