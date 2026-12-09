#!/bin/zsh -f
# lib/voices.py match: the guesses for the speakers of a recording from the voice library.
# Synthetic vectors only: a speaker is a direction in 256 dimensions, a voiceprint is built to
# have an exact cosine with it.
source ${0:A:h}/lib.zsh
PYX=${VTT_TEST_REAL_PY:-/usr/bin/python3}
REC=sha256:aaaa   # the recording being matched
OTH=sha256:bbbb   # another recording

# mk.py makes the input files. A vector is a list of INDEX:VALUE parts, or COS@INDEX for a
# vector that has cosine COS with the unit vector of INDEX (the rest points to dimension 255).
cat > $W/mk.py <<'PY'
import json, math, sys

def vec(spec):
    v = [0.0] * 256
    for part in spec.split():
        if "@" in part:
            c, i = part.split("@")
            v[int(i)] += float(c)
            v[255] += math.sqrt(1 - float(c) ** 2)
        else:
            i, x = part.split(":")
            v[int(i)] += float(x)
    n = math.hypot(*v)
    return [x / n for x in v]

kind, out, rest = sys.argv[1], sys.argv[2], sys.argv[3:]
if kind == "speakers":     # speakers OUT RECORDING "LABEL SECONDS SPEC"...
    d = {"version": 1, "recording": rest[0], "speakers": {}}
    for line in rest[1:]:
        label, seconds, spec = line.split(" ", 2)
        d["speakers"][label] = {"seconds": float(seconds), "vector": vec(spec)}
else:                      # library OUT "NAME RECORDING LABEL SPEC"...
    d = {"version": 1, "people": []}
    people = {}
    for line in rest:
        name, rec, label, spec = line.split(" ", 3)
        if name not in people:
            people[name] = {"name": name, "voiceprints": []}
            d["people"].append(people[name])
        people[name]["voiceprints"].append({"source": {"recording": rec, "label": label}, "added": "2026-12-01", "seconds": 60.0, "vector": vec(spec)})
json.dump(d, open(out, "w"))
PY
mk() { "$PYX" $W/mk.py "$@"; }
# run: matches vp.json against lib.json
run() { rm -f g.json; "$PYX" $ROOT/lib/voices.py match vp.json lib.json g.json >lout 2>lerr; rc=$?; }
# g EXPR: a Python expression on the guesses file
g() { "$PYX" -c 'import json,sys; d=json.load(open("g.json")); print(eval(sys.argv[1]))' "$1"; }
# who: the guesses as "SPEAKER_00=Ann:0.8 ..." sorted by label, "-" for none
who() { g "' '.join(k + '=' + v['name'] + ':' + str(v['score']) for k, v in sorted(d['guesses'].items())) or '-'"; }

# T: the lowest score that counts is 0.6.
fresh t
mk speakers vp.json $REC "SPEAKER_00 30 0:1"
mk library lib.json "Ann $OTH SPEAKER_00 0.600@0"; run
check "T: a score of 0.600 gets the name" '(( rc == 0 )) && [[ $(who) == "SPEAKER_00=Ann:0.6" ]]'
check "guesses.json: version 1, the recording id, the score as a number" \
  '[[ $(g "d[\"version\"]") == 1 && $(g "d[\"recording\"]") == $REC && $(g "sorted(d) == [\"guesses\", \"recording\", \"version\"]") == True && $(g "isinstance(d[\"guesses\"][\"SPEAKER_00\"][\"score\"], float)") == True ]]'
mk library lib.json "Ann $OTH SPEAKER_00 0.599@0"; run
check "T: a score of 0.599 gets none" '(( rc == 0 )) && [[ $(who) == "-" ]] && [[ ! -s lerr ]]'

# S: the minimum speech is 10 seconds.
mk speakers vp.json $REC "SPEAKER_00 10 0:1" "SPEAKER_01 9.999 1:1"
mk library lib.json "Ann $OTH SPEAKER_00 0.9@0" "Bob $OTH SPEAKER_00 0.9@1"; run
check "S: 10 seconds is matched, 9.999 is not" '(( rc == 0 )) && [[ $(who) == "SPEAKER_00=Ann:0.9" ]]'

# The best voiceprint counts, not an average.
mk speakers vp.json $REC "SPEAKER_00 30 0:1"
mk library lib.json "Ann $OTH SPEAKER_00 0.5@0" "Ann $OTH SPEAKER_01 0.8@0"; run
check "best of several: an online voiceprint at 0.5 and a live one at 0.8 score 0.8" '[[ $(who) == "SPEAKER_00=Ann:0.8" ]]'
mk library lib.json "Ann $OTH SPEAKER_00 0.5@0" "Ann $OTH SPEAKER_01 0.4@0"; run
check "best of several: no average of 0.5 and 0.4 and no voiceprint above T: none" '[[ $(who) == "-" ]]'

# A voiceprint from the recording itself does not count.
mk library lib.json "Ann $REC SPEAKER_00 0.99@0" "Ann $OTH SPEAKER_03 0.7@0"; run
check "same recording: its own voiceprint at 0.99 is ignored, the other at 0.7 counts" '[[ $(who) == "SPEAKER_00=Ann:0.7" ]]'
mk library lib.json "Ann $REC SPEAKER_00 0.99@0"; run
check "same recording: a person with only its own voiceprints gets no guess" '(( rc == 0 )) && [[ $(who) == "-" ]]'

# The margin: 2 candidates within 0.05 of each other give no guess.
mk library lib.json "Ann $OTH SPEAKER_00 0.80@0" "Bob $OTH SPEAKER_00 0.76@0"; run
check "margin: 0.04 apart gives no guess" '(( rc == 0 )) && [[ $(who) == "-" ]]'
mk library lib.json "Ann $OTH SPEAKER_00 0.80@0" "Bob $OTH SPEAKER_00 0.74@0"; run
check "margin: 0.06 apart gives the higher one" '[[ $(who) == "SPEAKER_00=Ann:0.8" ]]'
mk library lib.json "Ann $OTH SPEAKER_00 0.62@0" "Bob $OTH SPEAKER_00 0.58@0"; run
check "margin: a 2nd person below T still counts, 0.62 next to 0.58 gives no guess" '(( rc == 0 )) && [[ $(who) == "-" ]]'
mk library lib.json "Ann $OTH SPEAKER_00 0.62@0" "Bob $OTH SPEAKER_00 0.56@0"; run
check "margin: 0.62 next to 0.56 below T gives Ann" '[[ $(who) == "SPEAKER_00=Ann:0.62" ]]'
mk library lib.json "Ann $OTH SPEAKER_00 0.80@0" "Ann $OTH SPEAKER_01 0.78@0"; run
check "margin: 2 voiceprints of the same person never compete with each other" '[[ $(who) == "SPEAKER_00=Ann:0.8" ]]'

# A near tie with the best at T or more is a hint: "ties" has both, the better one first, and there is no guess.
tie() { g "d.get('ties', '-')"; }
mk library lib.json "Ann $OTH SPEAKER_00 0.62@0" "Bob $OTH SPEAKER_00 0.58@0"; run
check "tie: 0.62 next to 0.58 is a hint of both, best first, and no guess" \
  '[[ $(who) == "-" && $(tie) == "{'"'"'SPEAKER_00'"'"': [['"'"'Ann'"'"', 0.62], ['"'"'Bob'"'"', 0.58]]}" ]]'
mk library lib.json "Ann $OTH SPEAKER_00 0.58@0" "Bob $OTH SPEAKER_00 0.56@0"; run
check "tie: the best below T is blank, with no ties key" '[[ $(who) == "-" && $(tie) == "-" ]]'
mk library lib.json "Ann $OTH SPEAKER_00 0.62@0" "Bob $OTH SPEAKER_00 0.60@0" "Cid $OTH SPEAKER_00 0.58@0"; run
check "tie: a 3rd person within the margin of the best makes it blank" '[[ $(who) == "-" && $(tie) == "-" ]]'
mk library lib.json "Ann $OTH SPEAKER_00 0.62@0" "Bob $OTH SPEAKER_00 0.58@0" "Cid $OTH SPEAKER_00 0.56@0"; run
check "tie: a 3rd person outside the margin of the best leaves the hint of 2" '[[ $(tie) == "{'"'"'SPEAKER_00'"'"': [['"'"'Ann'"'"', 0.62], ['"'"'Bob'"'"', 0.58]]}" ]]'
mk library lib.json "Ann $OTH SPEAKER_00 0.80@0" "Bob $OTH SPEAKER_00 0.74@0"; run
check "tie: 0.06 apart is a guess, with no ties key" '[[ $(who) == "SPEAKER_00=Ann:0.8" && $(tie) == "-" ]]'
mk speakers vp.json $REC "SPEAKER_00 30 0:1" "SPEAKER_01 30 1:1"
mk library lib.json "Ann $OTH SPEAKER_00 0.62@0" "Bob $OTH SPEAKER_00 0.58@0" "Cid $OTH SPEAKER_01 0.9@1"; run
check "tie: a hint is only about the speaker that is tied, the other still gets its guess" '[[ $(who) == "SPEAKER_01=Cid:0.9" && $(tie) == "{'"'"'SPEAKER_00'"'"': [['"'"'Ann'"'"', 0.62], ['"'"'Bob'"'"', 0.58]]}" ]]'
mk speakers vp.json $REC "SPEAKER_00 30 0:1" "SPEAKER_01 30 1:1"
mk library lib.json "Ann $OTH SPEAKER_00 0.62@0" "Ann $OTH SPEAKER_01 0.9@1" "Bob $OTH SPEAKER_00 0.58@0"; run
check "tie: a tied speaker takes no name, so Ann in its hint is free for the speaker that matches her" \
  '[[ $(who) == "SPEAKER_01=Ann:0.9" && $(tie) == "{'"'"'SPEAKER_00'"'"': [['"'"'Ann'"'"', 0.62], ['"'"'Bob'"'"', 0.58]]}" ]]'

# Each person at most once per recording, from the highest score down.
mk speakers vp.json $REC "SPEAKER_00 30 0:1" "SPEAKER_01 30 0:1 1:1"
mk library lib.json "Ann $OTH SPEAKER_00 0:1 1:0.3" "Bob $OTH SPEAKER_00 1:1"; run
check "greedy: 2 speakers closest to Ann, the higher gets Ann, the other its next person" '[[ $(who) == "SPEAKER_00=Ann:0.9578 SPEAKER_01=Bob:0.7071" ]]'
mk library lib.json "Ann $OTH SPEAKER_00 0:1 1:0.3"; run
check "greedy: with nobody else eligible the other speaker gets none" '[[ $(who) == "SPEAKER_00=Ann:0.9578" ]]'
mk library lib.json "Ann $OTH SPEAKER_00 0:1 1:0.3" "Bob $OTH SPEAKER_00 0:0.2153 1:1"; run
check "greedy: the margin is judged before names are given, so a speaker blank by margin stays blank when its first is taken" '[[ $(who) == "SPEAKER_00=Ann:0.9578" ]]'

# No library, and a library that cannot be used.
fresh nolib
mk speakers vp.json $REC "SPEAKER_00 30 0:1"
run
check "missing library: exit 0, no warning, the recording id and no guesses" \
  '(( rc == 0 )) && [[ ! -s lerr && $(who) == "-" && $(g "d[\"recording\"]") == $REC ]]'
check "guesses.json has mode 600 and no temporary file is left" '[[ $(/usr/bin/stat -f %Lp g.json) == 600 && -z $(print -l *.tmp(N)) ]]'
badlib() {   # NAME CONTENT: the library file is unusable and stays as it was
  print -rn -- "$2" > lib.json; chmod 644 lib.json; cp lib.json before.json; run
  check "$1: exit 0, 1 warning naming the library, no guesses" \
    '(( rc == 0 )) && [[ $(wc -l < lerr) -eq 1 ]] && grep -q "voice library lib.json" lerr && [[ $(who) == "-" ]]'
  check "$1: the library is unchanged byte for byte" 'cmp -s lib.json before.json && [[ $(/usr/bin/stat -f %Lp lib.json) == 644 ]]'
}
badlib "library with bad JSON" '{"version": 1, "people": [{'
badlib "library with version 2" '{"version": 2, "people": []}'
badlib "library without version" '{"people": []}'
badlib "library where people is not a list" '{"version": 1, "people": {"Ann": 1}}'
badlib "library that is not an object" '[1, 2]'
badlib "empty library file" ''
print -r -- '{"version": 1, "people": []}' > lib.json; chmod 000 lib.json; run; chmod 644 lib.json
check "unreadable library: exit 0, 1 warning naming it, no guesses" \
  '(( rc == 0 )) && [[ $(wc -l < lerr) -eq 1 ]] && grep -q "voice library lib.json" lerr && [[ $(who) == "-" ]]'
mk library lib.json "Ann $OTH SPEAKER_00 0.9@0"; run
check "an empty people list is an empty library" '(( rc == 0 )) && [[ $(who) == "SPEAKER_00=Ann:0.9" ]]'

# A bad voiceprint is skipped, the rest of the library still counts.
"$PYX" - <<'PY'
import json
d = json.load(open("lib.json"))
good = d["people"][0]["voiceprints"][0]
short = dict(good, vector=good["vector"][:255])
nosrc = {"vector": good["vector"], "source": "x"}
d["people"][0]["voiceprints"] += [short, nosrc, "junk"]
d["people"] += [{"name": "", "voiceprints": []}, "Bob", {"name": "Cid", "voiceprints": [dict(good, vector=[0.0] * 256)]}]
json.dump(d, open("lib.json", "w"))
PY
cp lib.json before.json; run
check "bad voiceprints: skipped with 1 warning naming the library and the count, the good one still matches" \
  '(( rc == 0 )) && [[ $(wc -l < lerr) -eq 1 ]] && grep -q "voice library lib.json has 6 invalid entries" lerr && [[ $(who) == "SPEAKER_00=Ann:0.9" ]]'
check "bad voiceprints: the library is unchanged" 'cmp -s lib.json before.json'

# The input and the arguments.
print -r -- '{not json' > vp.json; run
check "voiceprints.json that does not parse: exit 1, nothing written" '(( rc == 1 )) && grep -q "cannot read vp.json" lerr && [[ ! -e g.json ]]'
print -r -- '{"version": 1, "recording": "x", "speakers": 3}' > vp.json; run
check "voiceprints.json with the wrong shape: exit 1, nothing written" '(( rc == 1 )) && grep -q "vp.json is not a version 1" lerr && [[ ! -e g.json ]]'
mk speakers vp.json $REC "SPEAKER_00 30 0:1"
"$PYX" $ROOT/lib/voices.py match vp.json lib.json >lout 2>lerr; rc=$?
check "match with wrong arguments: usage, exit 2" '(( rc == 2 )) && grep -q "^usage:" lerr && grep -q "voices.py match" lerr'
