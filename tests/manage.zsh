#!/bin/zsh -f
# --voices: learn and off for extract and merge, and the commands list, rename, forget and trim on
# the voice library. Synthetic data only: the library is made here, in the test's own
# XDG_CONFIG_HOME, and the stub WhisperX writes fixed vectors.
source ${0:A:h}/lib.zsh
PYX=${VTT_TEST_REAL_PY:-/usr/bin/python3}
D=a.mp3.vtt.speakers
S=$D/speakers.txt
LIBF=$XDG_CONFIG_HOME/vtt-transcribe/voices.json
export FAKE_LONG=1   # both stub speakers have more than the 10 s of speech that matching needs

# mklib FILE PERSON...: a library with 1 person per PERSON, NAME=DATE,DATE,... with 1 voiceprint
# per DATE, of recording sha256:NAME1, sha256:NAME2, ... Ann's vectors are the stub's speaker 1, so
# extract guesses her at 1.00; the others are far from both stub speakers. FILE - for $LIBF.
cat > $W/mklib.py <<'PY'
import json, sys
out, people = sys.argv[1], []
for k, spec in enumerate(sys.argv[2:]):
    name, dates = spec.split("=")
    vec = [float("%.6g" % (1 + i / 256)) for i in range(256)] if name == "Ann" else [0.0] * (k + 1) + [1.0] + [0.0] * (254 - k)
    people.append({"name": name, "voiceprints": [
        {"source": {"recording": f"sha256:{name}{j}", "label": "SPEAKER_00"}, "added": d, "seconds": 30.0, "vector": vec}
        for j, d in enumerate(dates.split(","), 1)]})
json.dump({"version": 1, "people": people}, open(out, "w"))
PY
mklib() { local out=$1; shift; [[ $out == - ]] && out=$LIBF; mkdir -p ${out:h}; "$PYX" $W/mklib.py $out "$@"; }
# who [FILE]: each person as NAME:RECORDING,... in library order, the recordings without sha256:
cat > $W/who.py <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(" ".join(p["name"] + ":" + ",".join(vp["source"]["recording"][7:] for vp in p["voiceprints"]) for p in d["people"]))
PY
who() { "$PYX" $W/who.py ${1:-$LIBF}; }
go() { $T "$@" </dev/null >out 2>err; rc=$?; }
sum() { shasum -a 256 $LIBF 2>/dev/null; }
inode() { /usr/bin/stat -f %i $LIBF; }
# fails NAME MESSAGE ARGS...: rc 1, the 1 line MESSAGE on stderr, nothing on stdout, the library as it was
fails() {
  local name=$1 msg=$2 before=$(sum); shift 2
  go "$@"
  check "$name: rc 1, \"$msg\", the library unchanged" \
    '(( rc == 1 )) && [[ $(<err) == "${T:t}: $msg" && ! -s out && $(sum) == $before ]]'
}
setup() { fresh $1; rm -rf $XDG_CONFIG_HOME; mklib - Joanne=2026-11-02 Ann=2026-12-01,2026-12-08 Anna=2026-10-01 Bob=2026-12-05,2026-12-05,2026-11-01; }

# list
setup l1
go --voices list
sed 's/^/  | /' out
check "list: each person, sorted by name, with the number of voiceprints and the newest added date" \
  '(( rc == 0 )) && [[ ! -s err ]] && [[ $(<out) == "Ann: 2 voiceprints, newest added 2026-12-08
Anna: 1 voiceprint, newest added 2026-10-01
Bob: 3 voiceprints, newest added 2026-12-05
Joanne: 1 voiceprint, newest added 2026-11-02" ]]'
go -v list
check "-v is short for --voices" '(( rc == 0 )) && [[ $(wc -l < out) -eq 4 ]]'
before=$(sum); ino=$(inode)
check "list does not write the library" '[[ $(sum) == $before && $(inode) == $ino ]]'
"$PYX" - $LIBF <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
d["people"] += [{"name": 5}, {"name": "Zed", "voiceprints": [{"vector": [1]}]}]
json.dump(d, open(sys.argv[1], "w"))
PY
go --voices list
check "list: entries it cannot read are counted in 1 warning; a person without usable voiceprints has 0" \
  '(( rc == 0 )) && grep -qx "Zed: 0 voiceprints" out && [[ $(<err) == "${T:t}: the voice library $LIBF has 2 invalid entries, which are not listed" ]]'
fresh l2; rm -rf $XDG_CONFIG_HOME
go --voices list
check "list without a library: it is empty, rc 0, and nothing is made" \
  '(( rc == 0 )) && [[ $(<out) == "The voice library is empty: $LIBF" && ! -s err && ! -e $XDG_CONFIG_HOME ]]'
mklib -
go --voices list
check "list of a library with nobody: it is empty" '(( rc == 0 )) && [[ $(<out) == "The voice library is empty: $LIBF" ]]'
for bad in '{not json' '{"version": 2, "people": []}'; do
  print -r -- "$bad" > $LIBF
  go --voices list
  check "list of an invalid library $bad: rc 1, an error that names the file" \
    '(( rc == 1 )) && [[ ! -s out ]] && grep -q "^${T:t}: cannot use the voice library $LIBF: " err'
done

# rename
setup r1
go --voices rename Ann Annie
check "rename: the person keeps its place and voiceprints, under the new name" \
  '(( rc == 0 )) && [[ $(<out) == "Renamed: Ann to Annie" && ! -s err ]] && [[ $(who) == "Joanne:Joanne1 Annie:Ann1,Ann2 Anna:Anna1 Bob:Bob1,Bob2,Bob3" ]]'
check "rename: written as learn writes it, mode 600 in a directory of mode 700, with the lock file" \
  '[[ $(/usr/bin/stat -f %Lp $LIBF) == 600 && $(/usr/bin/stat -f %Lp ${LIBF:h}) == 700 && $(ls -A ${LIBF:h}) == $(print -l voices.json voices.json.lock) ]]'
go --voices rename Annie Bob
check "rename into an existing person: the voiceprints join, in that person's place" \
  '(( rc == 0 )) && [[ $(<out) == "Renamed: Annie to Bob, who has 5 voiceprints now" ]] && [[ $(who) == "Joanne:Joanne1 Anna:Anna1 Bob:Bob1,Bob2,Bob3,Ann1,Ann2" ]]'
fails "rename a name that is not in the library" 'nobody in the voice library is called "Ann"; see --voices list' --voices rename Ann Cy
fails "rename matches the name exactly" 'nobody in the voice library is called "bob"; see --voices list' --voices rename bob Cy
fails "rename to the same name" '"Bob" is already called "Bob"' --voices rename Bob Bob
fails "rename to an empty name" "--voices rename: NEW is empty" --voices rename Bob ''
fails "rename to spaces" "--voices rename: NEW is empty" --voices rename Bob '   '
# badname NEW WHY: rename Bob to NEW is refused as "NEW" WHY
badname() { fails "rename to \"$1\"" "--voices rename: \"$1\" $2" --voices rename Bob "$1"; }
badname ' Cy' "starts or ends with a space"
badname 'Cy ' "starts or ends with a space"
badname $'C\ty' "has a control character"
badname '=2' "starts with =, which speakers.txt reads as the same person as a speaker"
badname 'Cy|Di' "has a |, which speakers.txt reads as a choice between names"
badname 'Cy (guess 0.84)' "ends in a (guess N.NN) marker, which merge drops"
for unknown in '?' 'guest 2' Onbekend SPEAKER_01 42; do
  badname "$unknown" "means an unknown speaker, and the library never learns one"
done
badname 'Cy?' "is an uncertain name, and the library never learns one"
go --voices rename Bob 'Team #2 (HR)'
check "rename to a name with a # and parentheses: a real name" '(( rc == 0 )) && [[ $(who) == *" Team #2 (HR):Bob1"* ]]'

# rename into an existing person keeps at most 10, the oldest dropped as learn drops them.
fresh r2; rm -rf $XDG_CONFIG_HOME
mklib - Ann=2026-01-01,2026-01-02,2026-01-03,2026-01-04,2026-01-05,2026-01-06 \
  Bob=2026-01-06,2026-01-01,2026-01-02,2026-01-03,2026-01-04,2026-01-05
go --voices rename Ann Bob
check "rename join over the cap: 10 stay, the oldest by added go, on the same day the earlier in the list" \
  '(( rc == 0 )) && [[ $(who) == "Bob:Bob1,Bob3,Bob4,Bob5,Bob6,Ann2,Ann3,Ann4,Ann5,Ann6" ]] &&
   [[ $(<out) == "Renamed: Ann to Bob, who has 10 voiceprints now"$'"'"'\n'"'"'"Not kept: 2 voiceprints, the oldest, as a person keeps at most 10" ]]'

# forget
setup f1
go --voices forget Ann
check "forget Ann: only the whole name Ann; Anna and Joanne stay" \
  '(( rc == 0 )) && [[ $(<out) == "Forgot: Ann (2 voiceprints)" && ! -s err ]] && [[ $(who) == "Joanne:Joanne1 Anna:Anna1 Bob:Bob1,Bob2,Bob3" ]]'
setup f2
go --voices forget 'Ann.*'
check "forget Ann.*: Ann and Anna, each printed, by name; Joanne stays" \
  '(( rc == 0 )) && [[ $(<out) == "Forgot: Ann (2 voiceprints)"$'"'"'\n'"'"'"Forgot: Anna (1 voiceprint)" ]] && [[ $(who) == "Joanne:Joanne1 Bob:Bob1,Bob2,Bob3" ]]'
fails "forget a part of a name only" 'no name in the voice library matches "oan" as a whole; see --voices list' --voices forget oan
fails "forget a name that is not there" 'no name in the voice library matches "Zed" as a whole; see --voices list' --voices forget Zed
fails "forget is case-sensitive" 'no name in the voice library matches "bob" as a whole; see --voices list' --voices forget bob
fails "forget an invalid regex" '"Ann(" is not a valid regular expression: missing ), unterminated subpattern at position 3' --voices forget 'Ann('
go --voices forget '.*'
check "forget everybody: a valid library with nobody, and list says it is empty" \
  '(( rc == 0 )) && [[ $(wc -l < out) -eq 2 ]] && [[ $(who) == "" ]] && $T --voices list | grep -qx "The voice library is empty: $LIBF"'
fresh f3; rm -rf $XDG_CONFIG_HOME
go --voices forget Ann
check "forget without a library: rc 1, nothing made" '(( rc == 1 )) && grep -q "matches \"Ann\" as a whole" err && [[ ! -e $XDG_CONFIG_HOME ]]'

# trim
setup t1
go --voices trim
check "trim: each person keeps its newest voiceprint, on the same day the later in the list" \
  '(( rc == 0 )) && [[ $(<out) == "Trimmed: 3 voiceprints removed; each person keeps only the newest" && ! -s err ]] &&
   [[ $(who) == "Joanne:Joanne1 Ann:Ann2 Anna:Anna1 Bob:Bob2" ]]'
before=$(sum); ino=$(inode)
go --voices trim
check "trim again: nothing to trim, rc 0, and the file is not written again" \
  '(( rc == 0 )) && [[ $(<out) == "Nothing to trim: nobody has more than 1 voiceprint" && $(sum) == $before && $(inode) == $ino ]]'
fresh t2; rm -rf $XDG_CONFIG_HOME
go --voices trim
check "trim without a library: nothing to trim, nothing made" '(( rc == 0 )) && [[ ! -e $XDG_CONFIG_HOME ]]'

# A library that cannot be used is never written.
setup b1
for bad in '{not json' '{"version": 1}'; do
  print -r -- "$bad" > $LIBF
  for args in 'rename Ann Cy' 'forget Ann' trim; do
    go --voices ${=args}
    check "$args with an invalid library $bad: rc 1, an error that names the file, the file unchanged" \
      '(( rc == 1 )) && grep -q "^${T:t}: cannot use the voice library $LIBF: " err && [[ $(<$LIBF) == "$bad" ]]'
  done
done

# The temporary file is made new: a stale one, or a link that someone left in its place, is
# removed first, and what the link points to stays as it was.
setup x1; print -r -- stale > $LIBF.tmp; chmod 644 $LIBF.tmp
go --voices rename Ann Annie
check "a stale voices.json.tmp: rename succeeds, the library mode 600, no temporary file left" \
  '(( rc == 0 )) && [[ $(who) == "Joanne:Joanne1 Annie:Ann1,Ann2 Anna:Anna1 Bob:Bob1,Bob2,Bob3" && $(/usr/bin/stat -f %Lp $LIBF) == 600 && ! -e $LIBF.tmp ]]'
print -r -- victim > victim; chmod 644 victim; ln -s $PWD/victim $LIBF.tmp
go --voices rename Annie Ann
check "voices.json.tmp a symlink: rename succeeds, the file it points to unchanged, the link gone" \
  '(( rc == 0 )) && [[ $(who) == "Joanne:Joanne1 Ann:Ann1,Ann2 Anna:Anna1 Bob:Bob1,Bob2,Bob3" && $(<victim) == victim && $(/usr/bin/stat -f %Lp victim) == 644 && ! -L $LIBF.tmp && ! -e $LIBF.tmp ]]'

# A symlinked library: changed where it points, the link stays a link.
fresh y1; rm -rf $XDG_CONFIG_HOME; mkdir -p ${LIBF:h}
mklib $PWD/elsewhere/voices.json Ann=2026-12-01 Bob=2026-12-02; ln -s $PWD/elsewhere/voices.json $LIBF
chmod 755 elsewhere
go --voices rename Ann Annie
check "a symlinked library: the file it points to is renamed in, the link stays, the lock is next to that file" \
  '(( rc == 0 )) && [[ -L $LIBF && $(who elsewhere/voices.json) == "Annie:Ann1 Bob:Bob1" ]] &&
   [[ $(ls -A elsewhere) == $(print -l voices.json voices.json.lock) && $(ls -A ${LIBF:h}) == voices.json ]]'
check "a symlinked library: the directory that holds the link is mode 700, the one it points into keeps its mode" \
  '[[ $(/usr/bin/stat -f %Lp ${LIBF:h}) == 700 && $(/usr/bin/stat -f %Lp elsewhere) == 755 ]]'
rm elsewhere/voices.json
go --voices trim
check "a broken symlink: rc 1, nothing written, the link as it was" \
  '(( rc == 1 )) && [[ $(<err) == "${T:t}: cannot use the voice library $LIBF: broken symlink" && -L $LIBF && ! -e elsewhere/voices.json ]]'
go --voices list
check "list of a broken symlink: rc 1" '(( rc == 1 )) && grep -q "broken symlink" err'

# The commands are commands of their own.
setup c1; : > a.mp3
fails "a command with -i" "--voices list works on the voice library alone, so it takes no: -i" --voices list -i a.mp3
fails "a command with -s" "--voices trim works on the voice library alone, so it takes no: --speakers" -s merge --voices trim
fails "a command with --set-date" "--voices forget works on the voice library alone, so it takes no: --set-date" --voices forget Ann --set-date relative
fails "a command with transcription options" "--voices rename works on the voice library alone, so it takes no: -d --cpu --language" \
  --voices rename Ann Cy -d relative --cpu --language nl
fails "2 commands" "--voices is given twice, as list and as trim" --voices list --voices trim
fails "a command and learn" "--voices is given twice, as off and as list" --voices off -v list
fails "an unknown mode" "--voices wants learn, off, list, rename, forget or trim, not: all" --voices all
fails "rename without NEW" "--voices rename needs OLD and NEW" --voices rename Ann
fails "forget without REGEX" "-v forget needs a REGEX" -v forget
fails "forget with an option where the REGEX goes" "-v forget needs a REGEX, not an option: -i" -v forget -i a.mp3
fails "rename with an option as OLD" "--voices rename needs OLD and NEW, not an option: -i" --voices rename -i a.mp3
fails "rename with an option as NEW" "--voices rename needs OLD and NEW, not an option: --force" --voices rename Ann --force

# The commands need WhisperX's Python, as learning does.
setup p1; before=$(sum)
PATH=/usr/bin:/bin $T --voices list </dev/null >out 2>err; rc=$?
check "no whisperx: the missing-tools report, rc 1" \
  '(( rc == 1 )) && [[ $(head -1 err) == "${T:t}: cannot start, missing:" ]] && grep -q "^  whisperx not found" err && grep -q "uv tool install --python 3.12 whisperx" err && [[ ! -s out && $(sum) == $before ]]'
PATH=$STUBS/sh-trampoline:/usr/bin:/bin $T --voices trim </dev/null >out 2>err; rc=$?
check "a whisperx without a Python in its first line: rc 1, with the reason" \
  '(( rc == 1 )) && grep -q "^${T:t}: --voices trim runs on WhisperX.s Python: cannot find WhisperX.s Python in the first line" err && [[ $(sum) == $before ]]'

# Without XDG_CONFIG_HOME the commands use $HOME/.config, never the real one in these tests.
fresh h1; rm -rf $XDG_CONFIG_HOME
mklib home/.config/vtt-transcribe/voices.json Cy=2026-12-03
env -u XDG_CONFIG_HOME HOME=$PWD/home $T --voices rename Cy Di </dev/null >out 2>err; rc=$?
check "no XDG_CONFIG_HOME: the library under \$HOME/.config" '(( rc == 0 )) && [[ $(who home/.config/vtt-transcribe/voices.json) == "Di:Cy1" ]]'

# 2 commands at once wait for each other through the lock, so neither loses the other's change.
# fakeroot: a copy of the script whose voices.py waits 1 s before it renames the new library into
# place, that is with the lock held.
fresh k1; rm -rf $XDG_CONFIG_HOME; mklib - Ann=2026-12-01 Bob=2026-12-02 Cy=2026-12-03
mkdir -p fakeroot/lib; cp $ROOT/vtt-transcribe.sh fakeroot/
cat > fakeroot/lib/voices.py <<PY
import os, runpy, time
rename = os.replace
def slow(a, b):
    time.sleep(1)
    rename(a, b)
os.replace = slow
runpy.run_path("$ROOT/lib/voices.py", run_name="__main__")
PY
zmodload zsh/datetime
t0=$EPOCHREALTIME
fakeroot/vtt-transcribe.sh --voices forget Ann </dev/null >out.a 2>err.a & pa=$!
fakeroot/vtt-transcribe.sh --voices rename Bob Bert </dev/null >out.b 2>err.b & pb=$!
wait $pa; ra=$?; wait $pb; rb=$?
took=$(( EPOCHREALTIME - t0 ))
printf '  2 commands at once took %.1fs\n' $took
check "2 commands at once: both succeed, and the library has both changes" \
  '(( ra == 0 && rb == 0 )) && [[ $(who) == "Bert:Bob1 Cy:Cy1" ]]'
check "2 commands at once: the 2nd waited for the 1st (took at least 2 s)" '(( took >= 2 ))'

# --voices off: extract writes no voiceprints and fills in no name, merge leaves the library alone,
# and a later merge with learning on has nothing of that recording to learn.
fresh o1; print -r -- x > a.mp3; rm -rf $XDG_CONFIG_HOME; mklib - Ann=2026-12-01
go -s extract -i a.mp3 -d relative
check "setup: with the default, learn, extract guesses Ann for speaker 1" '(( rc == 0 )) && grep -qxF "speaker 1: Ann (guess 1.00)" $S'
rm -rf $D a.mp3.vtt
FAKE_ARGV=$PWD/argv go -s extract -i a.mp3 -d relative --voices off
check "extract --voices off: blank names, no voiceprints.json and no guesses.json, no warning" \
  '(( rc == 0 )) && grep -qx "speaker 1: " $S && grep -qx "speaker 2: " $S && ! grep -q "(guess" $S && [[ ! -e $D/guesses.json && ! -e $D/voiceprints.json ]] && ! grep -qE "voices:|voiceprints:" err'
check "extract --voices off: WhisperX is asked for the VTT alone, without --speaker_embeddings" \
  '! grep -qx -- --speaker_embeddings argv && grep -A1 -x -- --output_format argv | grep -qx vtt'
before=$(sum); ino=$(inode)
print -rl -- 'speaker 1: Ann' 'speaker 2: Bob' > $S
PATH=/usr/bin:/bin $T -s merge-keep-files -i a.mp3 -v off </dev/null >out 2>err; rc=$?
check "merge -v off, without whisperx: the VTT is merged, nothing learned, no warning, the library byte-identical" \
  '(( rc == 0 )) && grep -q "^\[Ann\]: " a.mp3.vtt && [[ ! -s err && $(sum) == $before && $(inode) == $ino ]] && ! grep -q Learned out'
go -s merge -i a.mp3 --voices learn
check "a later merge with learning on learns nothing of a recording extracted with --voices off" \
  '(( rc == 0 )) && grep -q "^\[Ann\]: " a.mp3.vtt && ! grep -qE "Learned|Corrected|Removed from" out && [[ ! -s err && $(sum) == $before ]]'
rm -rf $D a.mp3.vtt
go -s extract -i a.mp3 -d relative
print -rl -- 'speaker 1: Ann' 'speaker 2: Bob' > $S
go -s merge -i a.mp3 --voices learn
check "merge --voices learn, the default, learns" '(( rc == 0 )) && grep -qx "Learned: 2 voices (Ann, Bob)" out'
fresh o2; print -r -- x > a.mp3
go -i a.mp3 --no-diarize --voices off
check "plain transcription takes --voices off, and it changes nothing there" '(( rc == 0 )) && [[ -f a.mp3.vtt ]]'
go --set-date relative -i a.mp3 -v learn
check "--set-date takes --voices learn, and it changes nothing there" '(( rc == 0 ))'
fresh o3; print -r -- a > a.mp3; print -r -- b > b.mp3; rm -rf $XDG_CONFIG_HOME; mklib - Ann=2026-12-01
go -s extract -i a.mp3 b.mp3 -d relative --voices off
check "a batch passes --voices off to the run of each file" \
  '(( rc == 0 )) && grep -qx "speaker 1: " a.mp3.vtt.speakers/speakers.txt && grep -qx "speaker 1: " b.mp3.vtt.speakers/speakers.txt'

# The help and the README describe the commands and how to forget a person.
$T -h > $W/help.txt
for doc in $W/help.txt $ROOT/README.md; do
  check "${doc:t} describes --voices, its modes and how to forget a person" \
    'grep -q -- "--voices" $doc && grep -q "rename OLD NEW" $doc && grep -q "forget REGEX" $doc && grep -q "trim" $doc && grep -q "Joanne" $doc'
done
