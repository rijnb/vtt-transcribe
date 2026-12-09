#!/bin/zsh -f
# Learning in merge: a merge teaches the voice library the speakers named in speakers.txt, keyed
# by recording and label, so a 2nd merge moves a voiceprint and the same merge twice changes
# nothing. Synthetic data only: the stub WhisperX writes fixed vectors, and the library lives
# in the test's own XDG_CONFIG_HOME.
source ${0:A:h}/lib.zsh
PYX=${VTT_TEST_REAL_PY:-/usr/bin/python3}
D=a.mp3.vtt.speakers
S=$D/speakers.txt
LIBF=$XDG_CONFIG_HOME/vtt-transcribe/voices.json
export FAKE_LONG=1   # both speakers have more than the 10 s of speech that learning needs

# mklib COS...: Ann, whose voiceprint has cosine COS with the stub's speaker 1, then Cy and Di for
# a 2nd and 3rd COS, and Bob, far from both stub speakers. Each has 1 voiceprint of another
# recording, added on 2026-12-01.
cat > $W/mklib.py <<'PY'
import json, math, sys
out, coss = sys.argv[1], [float(c) for c in sys.argv[2:]]
u = [float("%.6g" % (1 + i / 256)) for i in range(256)]     # the stub's SPEAKER_00
w = [1.0 if i % 2 == 0 else -1.0 for i in range(256)]       # the stub's SPEAKER_01
nu = math.hypot(*u); u = [x / nu for x in u]
nw = math.hypot(*w); w = [x / nw for x in w]
z = [0.0, 0.0, 1.0] + [0.0] * 253
for a in (u, w, u, w):
    d = sum(p * q for p, q in zip(z, a)); z = [q - d * p for p, q in zip(a, z)]
nz = math.hypot(*z); z = [x / nz for x in z]
def at(cos): return [cos * a + math.sqrt(1 - cos * cos) * b for a, b in zip(u, z)]
bob = [1.0] + [0.0] * 255
def person(name, vec):
    return {"name": name, "voiceprints": [{"source": {"recording": "sha256:other", "label": "SPEAKER_07"},
                                           "added": "2026-12-01", "seconds": 60.0, "vector": vec}]}
people = [person(n, at(c)) for n, c in zip(["Ann", "Cy", "Di"], coss)] + [person("Bob", bob)]
json.dump({"version": 1, "people": people}, open(out, "w"))
PY
mklib() { mkdir -p ${LIBF:h}; "$PYX" $W/mklib.py $LIBF "$@"; }

# q.py LIBRARY RECORDING who: each person as NAME:LABEL,..., with * for a voiceprint of another
# recording, in library order. q.py LIBRARY RECORDING EXPR: a Python expression on the data d.
cat > $W/q.py <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
if sys.argv[3] == "who":
    print(" ".join(p["name"] + ":" + ",".join(vp["source"]["label"] if vp["source"]["recording"] == sys.argv[2] else "*"
                                              for vp in p["voiceprints"]) for p in d["people"]))
else:
    print(eval(sys.argv[3]))
PY
rec() { print -r -- "sha256:$(shasum -a 256 ${1:-a.mp3} | cut -d' ' -f1)"; }
who() { if [[ -f $LIBF ]]; then "$PYX" $W/q.py $LIBF $(rec) who; else print -r -- "(no library)"; fi; }
q() { "$PYX" $W/q.py $LIBF $(rec) "$1"; }
go() { $T "$@" </dev/null >out 2>err; rc=$?; }
sum() { shasum -a 256 $LIBF 2>/dev/null; }
# start [COS...]: a new a.mp3, a library from mklib COS... (none without COS), and extract
start() {
  print -r -- x > a.mp3
  rm -rf $XDG_CONFIG_HOME
  (( $# )) && mklib "$@"
  go -s extract -i a.mp3 -d relative
}
# merge NAME1 NAME2: type the 2 names in speakers.txt and merge, keeping the directory
merge() { print -rl -- "speaker 1: $1" "speaker 2: $2" > $S; go -s merge-keep-files -i a.mp3; }

# A first merge with no library: new names are new people, and the library is made.
fresh l1; start
merge Ann Bob
print -r -- "  $(who)"; sed 's/^/  | /' out
check "new names: a new library with 1 person per name, with this recording's voiceprints" \
  '(( rc == 0 )) && [[ $(who) == "Ann:SPEAKER_00 Bob:SPEAKER_01" ]]'
check "the report says what was learned, and no correction" \
  'grep -qx "Learned: 2 voices (Ann, Bob)" out && ! grep -q Corrected out && ! grep -q voices: err'
check "a voiceprint records its source, today, the seconds and the 256 numbers of voiceprints.json" \
  '[[ $(q "d[\"people\"][0][\"voiceprints\"][0][\"source\"]") == "{'"'"'recording'"'"': '"'"'$(rec)'"'"', '"'"'label'"'"': '"'"'SPEAKER_00'"'"'}" ]] &&
   [[ $(q "d[\"people\"][0][\"voiceprints\"][0][\"added\"]") == $(date +%F) ]] &&
   [[ $(q "[vp[\"seconds\"] for p in d[\"people\"] for vp in p[\"voiceprints\"]]") == "[25.75, 22.5]" ]] &&
   [[ $(q "d[\"people\"][1][\"voiceprints\"][0][\"vector\"] == json.load(open(\"$D/voiceprints.json\"))[\"speakers\"][\"SPEAKER_01\"][\"vector\"]") == True ]]'
check "the library is mode 600 in a directory of mode 700, its lock file mode 600" \
  '[[ $(/usr/bin/stat -f %Lp $LIBF) == 600 && $(/usr/bin/stat -f %Lp ${LIBF:h}) == 700 && $(/usr/bin/stat -f %Lp $LIBF.lock) == 600 ]]'
check "no temporary file is left next to the library" '[[ $(ls -A ${LIBF:h}) == $(print -l voices.json voices.json.lock) ]]'
first=$(sum)
merge Ann Bob
check "the same merge twice: a byte-identical library, and no report, as nothing changed" \
  '(( rc == 0 )) && [[ $(sum) == $first ]] && ! grep -qE "^(Learned|Corrected|Removed from)" out'
merge '?' '?'
check "both changed to ?: the report is only the removals, joined with ; and the library has nobody left" \
  '(( rc == 0 )) && [[ $(who) == "" ]] && ! grep -qE "^(Learned|Corrected)" out && grep -qx "Removed from the library: speaker 1 (Ann); speaker 2 (Bob)" out'

# The rows of the merge table, with a library that knows Ann (guessed for speaker 1) and Bob.
fresh t1; start 0.84
check "setup: extract guessed Ann for speaker 1" 'grep -qxF "speaker 1: Ann (guess 0.84)" $S'
merge 'Ann (guess 0.84)' Bob
check "a guess left as it is: a confirmation, the voiceprint joins Ann; a blank filled with a known name joins Bob" \
  '(( rc == 0 )) && [[ $(who) == "Ann:*,SPEAKER_00 Bob:*,SPEAKER_01" ]] && grep -qx "Learned: 2 voices (Ann, Bob)" out && ! grep -q Corrected out'
confirmed=$(sum)
merge Cy Bob
print -r -- "  $(who)"; sed 's/^/  | /' out
check "a guess replaced with a new name: a new person gets the voiceprint, Ann loses it" \
  '(( rc == 0 )) && [[ $(who) == "Ann:* Bob:*,SPEAKER_01 Cy:SPEAKER_00" ]]'
check "a replaced guess is reported as a correction" \
  'grep -qx "Learned: 2 voices (Cy, Bob)" out && grep -qx "Corrected: speaker 1 was guessed Ann, named Cy" out && [[ $(wc -l < out) -eq 3 ]]'
merge 'Ann (guess 0.84)' Bob
check "corrected back: Cy, who only had this voiceprint, goes, and the library is the confirmed one again, byte for byte" \
  '(( rc == 0 )) && [[ $(who) == "Ann:*,SPEAKER_00 Bob:*,SPEAKER_01" && $(sum) == $confirmed ]]'
merge Bob Ann
check "names are swapped: each voiceprint moves, both are corrections only where a guess was" \
  '[[ $(who) == "Ann:*,SPEAKER_01 Bob:*,SPEAKER_00" ]] && grep -qx "Corrected: speaker 1 was guessed Ann, named Bob" out'
merge 'Ann (guess 0.84)' bob
check "names match exactly: bob is a new person, not Bob" '[[ $(who) == "Ann:*,SPEAKER_00 Bob:* bob:SPEAKER_01" ]]'
for typed in '?' unknown 'Bob?' 'guest 2'; do
  merge 'Ann (guess 0.84)' Bob
  merge 'Ann (guess 0.84)' "$typed"
  check "speaker 2 changed to \"$typed\" after a merge: nothing learned for it, its voiceprint leaves Bob, and the report says so" \
    '(( rc == 0 )) && [[ $(who) == "Ann:*,SPEAKER_00 Bob:*" ]] && grep -qx "Learned: 1 voice (Ann)" out &&
     grep -qx "Removed from the library: speaker 2 (Bob)" out'
done
merge 'Ann (guess 0.84)' Bob
merge 'Ann (guess 0.84)' ''
check "speaker 2 left blank after a merge: the partial merge exits 1, and still learns: Bob loses it, Ann keeps hers" \
  '(( rc == 1 )) && [[ $(who) == "Ann:*,SPEAKER_00 Bob:*" ]] && grep -qx "Learned: 1 voice (Ann)" out && grep -q "speaker 2 has no name yet" err'
merge 'Ann (guess 0.84)' 'Ann|Bob'
check "a choice Ann|Bob: not learned, exit 1" '(( rc == 1 )) && [[ $(who) == "Ann:*,SPEAKER_00 Bob:*" ]]'
merge 'Ann (guess 0.84)' '=1'
check "=1: both labels' voiceprints go to Ann, the person of speaker 1" \
  '(( rc == 0 )) && [[ $(who) == "Ann:*,SPEAKER_00,SPEAKER_01 Bob:*" ]] && grep -qx "Learned: 2 voices (Ann)" out'
merge 'Ann (guess 0.84)' '=1?'
check "=1?: probably the same person, so nothing is learned for speaker 2" \
  '(( rc == 0 )) && [[ $(who) == "Ann:*,SPEAKER_00 Bob:*" ]] && grep -qx "Learned: 1 voice (Ann)" out'
merge '?' '=1'
check "? and =1 to it: nothing learned, this recording's voiceprints are gone, which is the only line of the report" \
  '(( rc == 0 )) && [[ $(who) == "Ann:* Bob:*" ]] && ! grep -q "Learned" out && grep -qx "Removed from the library: speaker 1 (Ann)" out'
merge 'Ann?' '=1'
check "Ann? and =1 to it: uncertain, nothing learned, and as nothing changed no report" \
  '(( rc == 0 )) && [[ $(who) == "Ann:* Bob:*" ]] && ! grep -qE "^(Learned|Removed from)" out'
merge 'Ann (guess 0.84)' Bob
before=$(sum)
merge 'Ann (guess 0.84)' '=Ann'
check "=Ann is an error before anything is written: the library is unchanged" '(( rc == 1 )) && [[ $(sum) == $before ]] && ! grep -q Learned out'
merge 'Ann (guess 0.84)' Bob
check "an unchanged merge leaves the file alone and prints no learning line" '[[ $(sum) == $before ]] && ! grep -qE "^(Learned|Corrected|Removed from)" out'
rm $D/guesses.json
merge Cy Bob
check "no guesses.json, as from an extract without a library: learned, no correction reported" \
  '(( rc == 0 )) && [[ $(who) == "Ann:* Bob:*,SPEAKER_01 Cy:SPEAKER_00" ]] && ! grep -q Corrected out && ! grep -q voices: err'
print -rl -- 'speaker 1: Ann' 'speaker 2: Bob' > $S
go -s merge -i a.mp3
check "a full merge learns too, then removes the directory" '(( rc == 0 )) && [[ ! -e $D ]] && grep -qx "Learned: 2 voices (Ann, Bob)" out'

# A near tie: the user's pick is a plain naming, not a correction.
fresh tie; start 0.62 0.58
check "setup: a hint for speaker 1" 'grep -qxF "speaker 1: Ann|Cy (guess 0.62|0.58)" $S'
merge 'Cy (guess 0.62|0.58)' Bob
check "a tie resolved by the user: learned under the name kept, no correction" \
  '(( rc == 0 )) && [[ $(who) == "Ann:* Cy:*,SPEAKER_00 Bob:*,SPEAKER_01" ]] && grep -qx "Learned: 2 voices (Cy, Bob)" out && ! grep -q Corrected out'
merge Di Bob
check "a tie replaced with a 3rd name: a naming, no correction" '[[ $(who) == "Ann:* Cy:* Bob:*,SPEAKER_01 Di:SPEAKER_00" ]] && ! grep -q Corrected out'
merge 'Ann|Cy (guess 0.62|0.58)' Bob
check "a tie left untouched: nothing learned for it, exit 1, the other speaker still learned" \
  '(( rc == 1 )) && [[ $(who) == "Ann:* Cy:* Bob:*,SPEAKER_01" ]] && grep -qx "Learned: 1 voice (Bob)" out &&
   grep -qx "Removed from the library: speaker 1 (Di)" out'

# S: speakers with less than 10 s of speech teach nothing, and no library is made for them.
fresh s1; FAKE_LONG=0 start
merge Ann Bob
check "below S: nothing learned, no report, no library" '(( rc == 0 )) && [[ ! -e $XDG_CONFIG_HOME ]] && ! grep -q Learned out'
fresh s2; FAKE_LONG=0 start 0.84
before=$(sum)
merge Ann Bob
check "below S with a library: the library is unchanged" '(( rc == 0 )) && [[ $(sum) == $before ]] && ! grep -q Learned out'

# The cap: at most 10 voiceprints per person, the oldest dropped.
# mkcap RECORDING ADDED...: Ann with 1 voiceprint per ADDED, the 1st with label SPEAKER_00 of
# RECORDING when it is not "other", the rest of recordings other1, other2, ...
cat > $W/mkcap.py <<'PY'
import json, sys
out, rec, dates = sys.argv[1], sys.argv[2], sys.argv[3:]
far = [0.0, 1.0] + [0.0] * 254
prints = [{"source": {"recording": rec if i == 0 and rec != "other" else f"sha256:other{i}", "label": "SPEAKER_00" if i == 0 else "SPEAKER_09"},
           "added": a, "seconds": 30.0, "vector": far} for i, a in enumerate(dates)]
json.dump({"version": 1, "people": [{"name": "Ann", "voiceprints": prints}]}, open(out, "w"))
PY
# added PERSON: the "added" dates of a person's voiceprints, each with its recording as r (this one) or o
added() { q "' '.join(vp['added'] + ('r' if vp['source']['recording'] == '$(rec)' else 'o') for p in d['people'] if p['name'] == '$1' for vp in p['voiceprints'])"; }
fresh c1; start; mkdir -p ${LIBF:h}
"$PYX" $W/mkcap.py $LIBF other 2026-01-0{5,1,2,3,4,6,7,8,9} 2026-01-10
merge Ann Bob
check "an 11th voiceprint: the oldest by added goes, wherever it is in the list, and 10 remain" \
  '(( rc == 0 )) && [[ $(added Ann) == "2026-01-05o 2026-01-02o 2026-01-03o 2026-01-04o 2026-01-06o 2026-01-07o 2026-01-08o 2026-01-09o 2026-01-10o $(date +%F)r" ]]'
"$PYX" $W/mkcap.py $LIBF other 2026-01-01 2026-01-01 2026-01-0{2..9}
merge Ann Bob
check "2 oldest on the same day: the earlier in the list goes" \
  '[[ $(q "[vp[\"source\"][\"recording\"] for vp in d[\"people\"][0][\"voiceprints\"]][0]") == sha256:other1 && $(q "len(d[\"people\"][0][\"voiceprints\"])") == 10 ]]'
today=$(date +%F)
"$PYX" $W/mkcap.py $LIBF $(rec) $today $today $today $today $today $today $today $today $today $today
merge Ann "=1"
check "all of today: one of another recording goes before this recording's, even if that is earlier in the list" \
  '[[ $(added Ann) == "${today}r $today""o $today""o $today""o $today""o $today""o $today""o $today""o $today""o ${today}r" ]]'
check "and the voiceprint that stays with Ann kept its place" '[[ $(q "d[\"people\"][0][\"voiceprints\"][0][\"source\"][\"label\"]") == SPEAKER_00 ]]'

"$PYX" $W/mkcap.py $LIBF $(rec) 2020-01-01 2026-01-0{1..9}
merge Ann "=1"
first=$(sum)
check "this recording's voiceprint is older than all others: it stays, as the merge just named it, and the oldest other goes" \
  '[[ $(added Ann) == "2020-01-01r 2026-01-02o 2026-01-03o 2026-01-04o 2026-01-05o 2026-01-06o 2026-01-07o 2026-01-08o 2026-01-09o ${today}r" ]]'
merge Ann "=1"
check "and the same merge again: a byte-identical library" '[[ $(sum) == $first ]]'

# 12 labels of Ann in 1 recording: the 10 with the most seconds stay, on equal seconds the
# lowest labels, whatever the merge before kept. Called directly, as the stub has 2 speakers.
cat > $W/mk12.py <<'PY'
import json, random
random.seed(12)
sp = {f"SPEAKER_{i:02d}": {"seconds": 15.0 if i == 2 else 30.0, "vector": [random.uniform(-1, 1) for _ in range(256)]}
      for i in range(12)}
json.dump({"version": 1, "recording": "sha256:twelve", "speakers": sp}, open("vp.json", "w"))
open("st.tsv", "w").write("".join(f"{label}\tnamed\tAnn\n" for label in sp))
PY
learn12() { "$PYX" -P $ROOT/lib/voices.py learn vp.json none.json st.tsv lib.json >out 2>err; rc=$?; }
fresh c2; "$PYX" $W/mk12.py
learn12
check "12 labels of 1 person: 10 stay, the one with fewer seconds and the highest label go" \
  '(( rc == 0 )) && [[ $("$PYX" $W/q.py lib.json sha256:twelve who) == "Ann:SPEAKER_00,SPEAKER_01,SPEAKER_03,SPEAKER_04,SPEAKER_05,SPEAKER_06,SPEAKER_07,SPEAKER_08,SPEAKER_09,SPEAKER_10" ]]'
check "12 labels of 1 person: the report counts what the library holds, and says what it left out" \
  '[[ $(<out) == "Learned: 10 voices (Ann)"$'"'"'\n'"'"'"Not kept: 2 voices (Ann), as a person keeps at most 10" && ! -s err ]]'
first=$(shasum -a 256 lib.json)
learn12; r2=$rc; second=$(shasum -a 256 lib.json); o2=$(<out)
learn12
check "12 labels of 1 person, merged again twice: a byte-identical library and no report each time" \
  '(( r2 == 0 && rc == 0 )) && [[ $second == $first && $(shasum -a 256 lib.json) == $first && -z $o2 && ! -s out ]]'

# A library that cannot be used is never written: the merge goes on, with 1 warning.
fresh b1; start
mkdir -p ${LIBF:h}
for bad in '{not json' '{"version": 2, "people": []}' '{"version": 1}' '[]'; do
  print -r -- "$bad" > $LIBF
  merge Ann Bob
  check "a library $bad: left byte-identical, the merge succeeds, 1 warning that nothing was learned and why" \
    '(( rc == 0 )) && [[ $(<$LIBF) == "$bad" ]] && grep -q "^\[Ann\]: " a.mp3.vtt && [[ $(grep -c "voices:" err) == 1 ]] &&
     grep -q "voices: nothing learned: cannot use the voice library $LIBF: " err && ! grep -q Learned out'
done
print -r -- '{not json' > $LIBF
go -s merge -i a.mp3
check "a broken library: a full merge still removes the directory" '(( rc == 0 )) && [[ ! -e $D && $(<$LIBF) == "{not json" ]]'
fresh b2; start; rm -rf ${LIBF:h}; mkdir -p $LIBF
merge Ann Bob
check "a library that is a directory: the merge succeeds, 1 warning" '(( rc == 0 )) && grep -q "voices: nothing learned: cannot use the voice library" err'
fresh b3; start; rm -rf ${LIBF:h}; mkdir -p ${LIBF:h}
"$PYX" - $LIBF <<'PY'
import json, sys
vec = [0.0, 1.0] + [0.0] * 254
ok = {"source": {"recording": "sha256:other", "label": "SPEAKER_01"}, "added": "2026-12-01", "seconds": 20.0, "vector": vec}
json.dump({"version": 1, "people": [
    {"name": 5}, {"name": "Ann", "voiceprints": [{"source": {"recording": "sha256:x"}, "vector": [1, 2]}, ok, "junk"]},
    {"name": "Zed", "voiceprints": {}}]}, open(sys.argv[1], "w"))
PY
merge Ann Bob
check "entries the script cannot read are kept as they are, and the rest is learned" \
  '(( rc == 0 )) && [[ $(q "d[\"people\"][0]") == "{'"'"'name'"'"': 5}" && $(q "d[\"people\"][2]") == "{'"'"'name'"'"': '"'"'Zed'"'"', '"'"'voiceprints'"'"': {}}" ]] &&
   [[ $(q "[vp if isinstance(vp, str) else vp[\"source\"].get(\"label\") for vp in d[\"people\"][1][\"voiceprints\"]]") == "[None, '"'"'SPEAKER_01'"'"', '"'"'junk'"'"', '"'"'SPEAKER_00'"'"']" ]] &&
   [[ $(q "[p[\"name\"] for p in d[\"people\"]]") == "[5, '"'"'Ann'"'"', '"'"'Zed'"'"', '"'"'Bob'"'"']" ]]'
# A source label that is not a string, here of this very recording, is an entry learn cannot
# read: it is kept as it is, with no traceback.
fresh b3l; start; rm -rf ${LIBF:h}; mkdir -p ${LIBF:h}
"$PYX" - $LIBF $(rec) <<'PY'
import json, sys
vec = [0.0, 1.0] + [0.0] * 254
bad = [{"source": {"recording": sys.argv[2], "label": label}, "added": "2026-12-01", "seconds": 20.0, "vector": vec}
       for label in (["SPEAKER_00"], {"x": 1}, 7)]
json.dump({"version": 1, "people": [{"name": "Ann", "voiceprints": bad}]}, open(sys.argv[1], "w"))
PY
q 'd["people"][0]["voiceprints"]' > bad.before
merge Ann Bob
check "a source label that is a list, a dict or a number: no traceback, the entries kept as they are, the rest learned" \
  '(( rc == 0 )) && ! grep -q Traceback err && grep -qx "Learned: 2 voices (Ann, Bob)" out &&
   [[ $(q "d[\"people\"][0][\"voiceprints\"][:3]") == "$(<bad.before)" &&
      $(q "[(p[\"name\"], [vp[\"source\"][\"label\"] for vp in p[\"voiceprints\"][-1:]]) for p in d[\"people\"]]") == "[('"'"'Ann'"'"', ['"'"'SPEAKER_00'"'"']), ('"'"'Bob'"'"', ['"'"'SPEAKER_01'"'"'])]" ]]'
fresh b4; start; mkdir -p ${LIBF:h}
print -r -- '{"version": 1, "people": [{"name": 5, "x": NaN}]}' > $LIBF
merge Ann Bob
check "a NaN in an entry that is kept as it is: JSON cannot hold it, so 1 warning, the library byte-identical, no temporary file" \
  '(( rc == 0 )) && [[ $(<$LIBF) == "{\"version\": 1, \"people\": [{\"name\": 5, \"x\": NaN}]}" ]] && [[ $(grep -c . err) == 1 ]] &&
   grep -q "^vtt-transcribe.sh: voices: nothing learned: cannot write $LIBF: " err && [[ $(ls -A ${LIBF:h}) == $(print -l voices.json voices.json.lock) ]]'
fresh b5; start 0.84; before=$(sum)
rm -rf fakeroot; mkdir -p fakeroot/lib; cp $ROOT/vtt-transcribe.sh fakeroot/; cp $ROOT/lib/whisperx_run.py fakeroot/lib/
cat > fakeroot/lib/voices.py <<PY
import errno, fcntl, os, runpy
def nolock(fd, op): raise OSError(errno.ENOLCK, os.strerror(errno.ENOLCK))
fcntl.flock = nolock
runpy.run_path("$ROOT/lib/voices.py", run_name="__main__")
PY
print -rl -- 'speaker 1: Ann' 'speaker 2: Bob' > $S
fakeroot/vtt-transcribe.sh -s merge-keep-files -i a.mp3 </dev/null >out 2>err; rc=$?
check "a file system without locks: 1 warning that nothing was learned, the library unchanged" \
  '(( rc == 0 )) && [[ $(grep -c . err) == 1 && $(sum) == $before ]] && grep -q "^vtt-transcribe.sh: voices: nothing learned: cannot lock $LIBF.lock: " err'

# A library that is a symlink: read and written where it points, the link kept.
fresh y1; print -r -- x > a.mp3; rm -rf $XDG_CONFIG_HOME; mkdir -p ${LIBF:h} elsewhere
"$PYX" $W/mklib.py elsewhere/voices.json 0.84; ln -s $PWD/elsewhere/voices.json $LIBF
go -s extract -i a.mp3 -d relative
check "a symlinked library: extract reads it through the link" 'grep -qxF "speaker 1: Ann (guess 0.84)" $S'
merge 'Ann (guess 0.84)' Bob
check "a symlinked library: the file it points to learns, the link stays a link, the lock is next to that file" \
  '(( rc == 0 )) && [[ -L $LIBF && $("$PYX" $W/q.py elsewhere/voices.json $(rec) who) == "Ann:*,SPEAKER_00 Bob:*,SPEAKER_01" ]] &&
   [[ $(ls -A elsewhere) == $(print -l voices.json voices.json.lock) && $(ls -A ${LIBF:h}) == voices.json ]] &&
   [[ $(/usr/bin/stat -f %Lp elsewhere/voices.json) == 600 ]]'
fresh y2; print -r -- x > a.mp3; rm -rf $XDG_CONFIG_HOME; mkdir -p ${LIBF:h}; ln -s $PWD/gone/voices.json $LIBF
go -s extract -i a.mp3 -d relative
check "a broken symlink as the library: extract warns once and fills in no name" \
  '(( rc == 0 )) && [[ $(grep -c "voices:" err) == 1 ]] && grep -qE "^speaker 1: ?$" $S &&
   grep -qxF "vtt-transcribe.sh: voices: cannot use the voice library $LIBF, so there are no guesses: broken symlink" err'
merge Ann Bob
check "a broken symlink as the library: the merge succeeds, 1 warning, nothing written, the link left as it was" \
  '(( rc == 0 )) && [[ $(grep -c . err) == 1 ]] && grep -qxF "vtt-transcribe.sh: voices: nothing learned: cannot use the voice library $LIBF: broken symlink" err &&
   [[ -L $LIBF && ! -e $LIBF && ! -e gone && $(ls -A ${LIBF:h}) == voices.json ]] && ! grep -q Learned out'

# Learning needs WhisperX's Python; a merge does not.
fresh p1; start 0.84
before=$(sum)
print -rl -- 'speaker 1: Ann' 'speaker 2: Bob' > $S
PATH=/usr/bin:/bin $T -s merge -i a.mp3 </dev/null >out 2>err; rc=$?
sed 's/^/  | /' err
check "no whisperx: the merge works as before, with 1 warning that nothing was learned" \
  '(( rc == 0 )) && grep -q "^\[Ann\]: " a.mp3.vtt && [[ ! -e $D ]] && [[ $(grep -c . err) == 1 ]] &&
   grep -qx "vtt-transcribe.sh: voices: nothing learned, as learning needs WhisperX'"'"'s Python: whisperx not found" err && [[ $(sum) == $before ]]'
fresh p2; start
print -rl -- 'speaker 1: Ann' 'speaker 2: Bob' > $S
PATH=$STUBS/sh-trampoline:/usr/bin:/bin $T -s merge-keep-files -i a.mp3 </dev/null >out 2>err; rc=$?
check "a whisperx without a Python in its first line: the merge works, with the reason" \
  '(( rc == 0 )) && grep -q "voices: nothing learned, as learning needs WhisperX.s Python: cannot find WhisperX.s Python in the first line" err && [[ ! -e $LIBF ]]'
FAKE_PY_VERSION=3.10 go -s merge-keep-files -i a.mp3
check "a WhisperX on Python 3.10: the merge works, with the reason" '(( rc == 0 )) && grep -q "voices: nothing learned, as .*runs on Python 3.10" err && [[ ! -e $LIBF ]]'

# An extract without voiceprints, as from before they were written: nothing to learn, no word.
fresh v1; print -r -- x > a.mp3; rm -rf $XDG_CONFIG_HOME
FAKE_EMB=none go -s extract -i a.mp3 -d relative
merge Ann Bob
check "no voiceprints.json: no learning, no warning, no library" '(( rc == 0 )) && [[ ! -e $XDG_CONFIG_HOME ]] && [[ ! -s err ]] && ! grep -q Learned out'

# Without XDG_CONFIG_HOME the library is under $HOME/.config.
fresh h1; start
print -rl -- 'speaker 1: Ann' 'speaker 2: Bob' > $S
env -u XDG_CONFIG_HOME HOME=$PWD/home $T -s merge -i a.mp3 </dev/null >out 2>err; rc=$?
check "no XDG_CONFIG_HOME: learned into \$HOME/.config/vtt-transcribe/voices.json" \
  '(( rc == 0 )) && [[ $("$PYX" $W/q.py home/.config/vtt-transcribe/voices.json $(rec) who) == "Ann:SPEAKER_00 Bob:SPEAKER_01" ]]'
fresh h2; start
print -rl -- 'speaker 1: Ann' 'speaker 2: Bob' > $S
XDG_CONFIG_HOME=rel HOME=$PWD/home $T -s merge -i a.mp3 </dev/null >out 2>err; rc=$?
check "a relative XDG_CONFIG_HOME counts as unset: learned into \$HOME/.config, nothing in the current directory" \
  '(( rc == 0 )) && [[ ! -e rel && -f home/.config/vtt-transcribe/voices.json ]]'

# A batch merge learns each recording.
fresh m1; rm -rf $XDG_CONFIG_HOME; print -r -- a > a.mp3; print -r -- b > b.mp3
go -s extract -i a.mp3 b.mp3 -d relative
print -rl -- 'speaker 1: Ann' 'speaker 2: Bob' > a.mp3.vtt.speakers/speakers.txt
print -rl -- 'speaker 1: Cy' 'speaker 2: Di' > b.mp3.vtt.speakers/speakers.txt
go -s merge -i a.mp3 b.mp3
check "a batch merge learns both recordings" \
  '(( rc == 0 )) && [[ $(q "sorted((p[\"name\"], vp[\"source\"][\"recording\"] == \"$(rec b.mp3)\") for p in d[\"people\"] for vp in p[\"voiceprints\"])") == "[('"'"'Ann'"'"', False), ('"'"'Bob'"'"', False), ('"'"'Cy'"'"', True), ('"'"'Di'"'"', True)]" ]]'

# fakeroot DELAY: a copy of the script whose voices.py waits DELAY s before it renames a file
# into place, that is with the lock held and the new library written next to it. It touches
# $W/renaming first.
fakeroot() {
  rm -rf fakeroot; mkdir -p fakeroot/lib; cp $ROOT/vtt-transcribe.sh fakeroot/; cp $ROOT/lib/whisperx_run.py fakeroot/lib/
  cat > fakeroot/lib/voices.py <<PY
import os, runpy, time
rename = os.replace
def slow(a, b):
    open("$W/renaming", "w").close()
    time.sleep($1)
    rename(a, b)
os.replace = slow
runpy.run_path("$ROOT/lib/voices.py", run_name="__main__")
PY
}

# 2 merges of 2 recordings at once: the lock makes the 2nd wait, so neither loses the other's voices.
fresh k1; rm -rf $XDG_CONFIG_HOME; print -r -- a > a.mp3; print -r -- b > b.mp3
go -s extract -i a.mp3 b.mp3 -d relative
print -rl -- 'speaker 1: Ann' 'speaker 2: Bob' > a.mp3.vtt.speakers/speakers.txt
print -rl -- 'speaker 1: Cy' 'speaker 2: Di' > b.mp3.vtt.speakers/speakers.txt
mklib   # a library, so both runs take the lock without making the directory
fakeroot 1
zmodload zsh/datetime
t0=$EPOCHREALTIME
fakeroot/vtt-transcribe.sh -s merge -i a.mp3 </dev/null >out.a 2>err.a & pa=$!
fakeroot/vtt-transcribe.sh -s merge -i b.mp3 </dev/null >out.b 2>err.b & pb=$!
wait $pa; ra=$?; wait $pb; rb=$?
took=$(( EPOCHREALTIME - t0 ))
printf '  2 merges at once took %.1fs\n' $took
check "2 merges at once: both succeed, and the library has the voices of both" \
  '(( ra == 0 && rb == 0 )) && [[ $(q "[p[\"name\"] + str(len(p[\"voiceprints\"])) for p in d[\"people\"]]") == *Bob2* ]] &&
   [[ $(q "sorted(p[\"name\"] for p in d[\"people\"] if len(p[\"voiceprints\"]) > (p[\"name\"] == \"Bob\"))") == "['"'"'Ann'"'"', '"'"'Bob'"'"', '"'"'Cy'"'"', '"'"'Di'"'"']" ]]'
check "2 merges at once: the 2nd waited for the 1st (took at least 2 s)" '(( took >= 2 ))'

# A signal during learning leaves the old library or the new one, never a part of one.
# term NAME TARGET: a merge whose rename waits 3 s gets a TERM while it waits; TARGET is pid
# (the script only, which waits for voices.py to finish) or pgrp (the whole group, as Ctrl-C).
term() {
  fresh g$1; start 0.84
  print -rl -- 'speaker 1: Ann' 'speaker 2: Bob' > $S
  old=$(<$LIBF); rm -f $W/renaming
  fakeroot 3
  perl -e 'setpgrp(0,0); exec @ARGV' fakeroot/vtt-transcribe.sh -s merge -i a.mp3 </dev/null >out 2>err & local P=$!
  integer i=0
  while [[ ! -e $W/renaming ]] && (( i++ < 50 )); do sleep 0.1; done
  if [[ $2 == pgrp ]]; then kill -TERM -- -$P; else kill -TERM $P; fi
  wait $P; rc=$?
  valid=$("$PYX" -c 'import json, sys; d = json.load(open(sys.argv[1])); print(d["version"] == 1 and isinstance(d["people"], list))' $LIBF 2>&1)
  print -r -- "  $1: rc=$rc, library: $(who)"
}
term pgrp pgrp
check "TERM to the whole group during learning: rc 143, the old library as it was, no temporary file" \
  '(( rc == 143 )) && [[ $(<$LIBF) == $old && $valid == True ]] && [[ $(ls -A ${LIBF:h}) == $(print -l voices.json voices.json.lock) ]] && [[ -d $D ]]'
term pid pid
check "TERM to the script during learning: rc 143, the new library, complete, no temporary file" \
  '(( rc == 143 )) && [[ $valid == True && $(who) == "Ann:*,SPEAKER_00 Bob:*,SPEAKER_01" ]] && [[ $(ls -A ${LIBF:h}) == $(print -l voices.json voices.json.lock) ]]'

# The help and the README describe learning and how to undo it.
$T -h > $W/help.txt
for doc in $W/help.txt $ROOT/README.md; do
  check "${doc:t} describes learning in merge, the report and how to undo it" \
    'grep -q "Learned: 2 voices (" $doc && grep -q "was guessed [A-Za-z]*, named " $doc && grep -qi "delete" $doc && grep -q "voices.json" $doc'
done
