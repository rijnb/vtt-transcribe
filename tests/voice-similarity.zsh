#!/bin/zsh -f
# tools/voice-similarity.py ranks the voiceprints of WhisperX JSON files by cosine similarity.
# The JSON is made up here: vectors in the first 2 of 256 dimensions, so every score is known.
source ${0:A:h}/lib.zsh
real_py_or_skip "voice-similarity.py" || exit 0
TOOL=$ROOT/tools/voice-similarity.py
fresh v1
"$REAL_PY" - <<'PY'
import json
def vec(x, y, n=256):
    return [x, y] + [0.0] * (n - 2)
def seg(label, start, end):
    return {"speaker": label, "start": start, "end": end, "text": "x"}
# r1: S00 = (1,0) for 30 s, S01 = (0,1) for 20 s: orthogonal, cosine 0. S02 has a vector of 3 numbers.
json.dump({"segments": [seg("SPEAKER_00", 0, 10), seg("SPEAKER_01", 10, 30), seg("SPEAKER_00", 30, 50),
                        seg("SPEAKER_02", 50, 52)],
           "speaker_embeddings": {"SPEAKER_00": vec(1, 0), "SPEAKER_01": vec(0, 1), "SPEAKER_02": [1, 2, 3]}},
          open("a.json", "w"))
# r2: S00 = (0.1,1) for 25 s, S01 = (1,0.3) for 5 s. S02 spoke but has no vector.
json.dump({"segments": [seg("SPEAKER_00", 0, 25), seg("SPEAKER_01", 25, 30), seg("SPEAKER_02", 30, 33)],
           "speaker_embeddings": {"SPEAKER_00": vec(0.1, 1), "SPEAKER_01": vec(1, 0.3)}},
          open("b.json", "w"))
json.dump({"segments": [], "language": "en"}, open("novec.json", "w"))
PY
run() { "$REAL_PY" $TOOL "$@" > out 2> err; rc=$?; }
# section N: the lines of 1 report section, 1 line per pair as "score first second"
section() { awk -v h="$1" '/^$/ {on=0} on {print $1, $2, $5} $0 ~ "^" h {on=1}' out | sed 's/ *$//'; }

run a.json b.json
check "exits 0" '(( rc == 0 ))'
check "speaker seconds are the sum of the segments" 'grep -q "^  r1:S00 *30.0 s" out && grep -q "^  r1:S01 *20.0 s" out && grep -q "^  r2:S01 *5.0 s" out'
check "recording legend" 'grep -q "^  r1  a.json" out && grep -q "^  r2  b.json" out'
check "cross pairs sorted high to low" '[[ $(section Cross) == "0.995 r1:S01 r2:S00
0.958 r1:S00 r2:S01
0.287 r1:S01 r2:S01
0.100 r1:S00 r2:S00" ]]'
check "same-recording pairs listed, highest first" '[[ $(section Same) == "0.381 r2:S00 r2:S01
0.000 r1:S00 r1:S01" ]]'
check "summary: highest same-recording score and the cross pairs above it" \
  'grep -q "^Summary: highest same-recording score 0.381; 2 of 4 cross-recording pairs score above it" out'
check "a vector of the wrong length and a missing vector are reported and skipped" \
  'grep -q "r1:S02 skipped" err && ! section Cross | grep -q S02 && ! section Same | grep -q S02'

run --min-seconds 10 a.json b.json
check "--min-seconds drops short speakers from the pairs" \
  '[[ $(section Cross) == "0.995 r1:S01 r2:S00
0.100 r1:S00 r2:S00" ]] && [[ $(section Same) == "0.000 r1:S00 r1:S01" ]]'
check "--min-seconds keeps them in the speaker list" 'grep -q "^  r2:S01 .*below --min-seconds" out'
check "--min-seconds summary" 'grep -q "^Summary: highest same-recording score 0.000; 2 of 2" out'

run --tsv a.json b.json
check "--tsv header and 1 row per pair" \
  '[[ $(head -1 out) == $'"'"'kind\tscore\tspeaker_a\tseconds_a\tspeaker_b\tseconds_b\trecording_a\trecording_b'"'"' ]] && (( $(wc -l < out) == 7 ))'
check "--tsv rows are sorted and tab-separated" \
  '[[ $(sed -n 2p out) == $'"'"'cross\t0.9950\tr1:S01\t20.0\tr2:S00\t25.0\ta.json\tb.json'"'"' ]] && [[ $(grep -c "^same" out) == 2 ]]'
check "--tsv with --min-seconds" '"$REAL_PY" $TOOL --tsv --min-seconds 10 a.json b.json 2>/dev/null | grep -vc "^kind" | grep -qx 3'

run a.json novec.json
check "a JSON without speaker_embeddings is an error naming the file" '(( rc != 0 )) && grep -q "novec.json: no speaker_embeddings" err && [[ ! -s out ]]'
run nothere.json
check "a missing file is an error naming the file" '(( rc != 0 )) && grep -q "nothere.json" err'
run
check "no file is a usage error" '(( rc == 2 )) && grep -q "usage:" err'
run a.json
check "1 recording: no cross pairs" 'section Cross | grep -qx none && grep -q "^Summary: highest same-recording score 0.000; 0 of 0" out'

# NaN and Infinity are not valid JSON but Python writes and reads them: they are not usable vectors.
fresh v2
"$REAL_PY" - <<'PY'
import json
def vec(x, y, n=256):
    return [x, y] + [0.0] * (n - 2)
json.dump({"segments": [], "speaker_embeddings": {"SPEAKER_00": vec(1, 0), "SPEAKER_01": vec(float("nan"), 0),
                                                  "SPEAKER_02": vec(float("inf"), 1), "SPEAKER_03": vec(0, 0)}},
          open("nan.json", "w"))
# Bad segments: a non-dict entry, text or an object as a time. 1 good segment of 4 s.
good = {"speaker": "SPEAKER_00", "start": 1, "end": 5}
json.dump({"segments": [good, 7, {"speaker": "SPEAKER_00", "start": "a", "end": 3}, None,
                        {"speaker": "SPEAKER_00", "start": 0, "end": {}}],
           "speaker_embeddings": {"SPEAKER_00": vec(1, 0)}}, open("badseg.json", "w"))
# A huge integer time (TypeError in numpy) and end before start (negative speech). Good segment: 4 s.
json.dump({"segments": [good, {"speaker": "SPEAKER_00", "start": 0, "end": 10**400}],
           "speaker_embeddings": {"SPEAKER_00": vec(1, 0)}}, open("bigint.json", "w"))
json.dump({"segments": [good, {"speaker": "SPEAKER_00", "start": 10, "end": 2}],
           "speaker_embeddings": {"SPEAKER_00": vec(1, 0)}}, open("backwards.json", "w"))
json.dump({"segments": None, "speaker_embeddings": {"SPEAKER_00": vec(0, 1)}}, open("nullseg.json", "w"))
# WhisperX leaves "speaker" out of a segment it could not assign: normal, no warning.
json.dump({"segments": [good, {"start": 5, "end": 9}], "speaker_embeddings": {"SPEAKER_00": vec(1, 1)}},
          open("nospk.json", "w"))
PY
run nan.json
check "NaN, Infinity and zero vectors are skipped like any unusable vector" \
  '(( rc == 0 )) && [[ $(grep -c "skipped, no usable 256-number vector" err) == 3 ]] && grep -q "r1:S01 skipped" err && grep -q "r1:S02 skipped" err && grep -q "r1:S03 skipped" err && ! grep -q "^  r1:S0[123]" out'
run badseg.json
check "bad segments: no traceback, 1 warning naming the file, the good segment counts" \
  '(( rc == 0 )) && [[ $(grep -c "badseg.json: some segments" err) == 1 ]] && ! grep -q Traceback err && grep -q "^  r1:S00 *4.0 s" out'
run bigint.json
check "a huge integer time: no traceback, 1 warning naming the file, the good segment counts" \
  '(( rc == 0 )) && [[ $(grep -c "bigint.json: some segments" err) == 1 ]] && ! grep -q Traceback err && grep -q "^  r1:S00 *4.0 s" out'
run backwards.json
check "end before start is a bad segment, not negative speech" \
  '(( rc == 0 )) && [[ $(grep -c "backwards.json: some segments" err) == 1 ]] && ! grep -q Traceback err && grep -q "^  r1:S00 *4.0 s" out'
run nullseg.json
check "\"segments\": null: no traceback, 1 warning naming the file, the speaker is listed with 0 s" \
  '(( rc == 0 )) && [[ $(grep -c "nullseg.json: some segments" err) == 1 ]] && ! grep -q Traceback err && grep -q "^  r1:S00 *0.0 s" out'
run nospk.json
check "a segment without a speaker is skipped without a warning" '(( rc == 0 )) && [[ ! -s err ]] && grep -q "^  r1:S00 *4.0 s" out'

# The recordings are named by the path as given, so 2 files with the same base name differ.
mkdir x y; cp nospk.json x/a.json; cp nospk.json y/a.json
run x/a.json y/a.json
check "legend shows the path as given" 'grep -q "^  r1  x/a.json" out && grep -q "^  r2  y/a.json" out'
run --tsv x/a.json y/a.json
check "--tsv recording columns show the path as given" '[[ $(sed -n 2p out | cut -f7,8) == $'"'"'x/a.json\ty/a.json'"'"' ]]'

# Without numpy: a 1-line hint with the command for WhisperX's Python, not a traceback. A fake numpy fails to import.
mkdir nonumpy; print 'raise ImportError("No module named numpy")' > nonumpy/numpy.py
PYTHONPATH=$PWD/nonumpy "$REAL_PY" $TOOL nospk.json > out 2> err; rc=$?
check "numpy missing: exit 1, 1 line, no traceback, names WhisperX's Python" \
  '(( rc == 1 )) && [[ $(grep -c "" err) == 1 && ! -s out ]] && ! grep -q Traceback err && grep -qF "head -n 1 \"\$(command -v whisperx)\"" err'
check "-h shows the same command in the epilog" '"$REAL_PY" $TOOL -h | grep -qF "head -n 1 \"\$(command -v whisperx)\" | sed"'
