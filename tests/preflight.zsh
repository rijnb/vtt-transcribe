#!/bin/zsh -f
# The tools, the token and the token's access are checked once, before the batch loop; VTT_TRANSCRIBE_PY reaches only the per-file run.
source ${0:A:h}/lib.zsh
export FAKE_HFLOG=$W/g4.hf
pre() {   # pre NAME ASSERT-ON-OUTPUT ENV... -- ARGS...
  local name=$1 want=$2; shift 2
  local -a envs; while [[ $1 != -- ]]; do envs+=($1); shift; done; shift
  fresh g4$name; : > a.mp3; : > b.mp3; : > c.mp3; rm -f $FAKE_HFLOG
  env $envs $T "$@" </dev/null >out 2>&1; rc=$?
  sed 's/^/  | /' out | head -4
  check "$name: rc=1, before the loop, $want" "(( rc == 1 )) && ! grep -q '^\[1/3\]' out && grep -q '$want' out"
}
pre hf-access "no access to pyannote" FAKE_HF_RC=2 -- -i a.mp3 b.mp3 c.mp3
fresh g4unreach; : > a.mp3; : > b.mp3; rm -f $FAKE_HFLOG
FAKE_HF_RC=1 $T -i a.mp3 b.mp3 </dev/null >out 2>&1; rc=$?
check "hub out of reach: 1 warning, both files transcribed" '(( rc == 0 )) && (( $(grep -c "could not reach huggingface.co" out) == 1 )) && [[ -f a.mp3.vtt && -f b.mp3.vtt ]]'
pre no-whisperx "whisperx not found" PATH=/usr/bin:/bin -- -i a.mp3 b.mp3 c.mp3
pre trampoline "find WhisperX" PATH=$STUBS/sh-trampoline:/usr/bin:/bin -- -i a.mp3 b.mp3 c.mp3
pre no-ffmpeg "ffmpeg not found" PATH=$STUBS/no-ffmpeg:/usr/bin:/bin -- -i a.mp3 b.mp3 c.mp3 -s extract
pre no-token "HF_TOKEN is not set" HF_TOKEN= -- -i a.mp3 b.mp3 c.mp3
fresh g4once; : > a.mp3; : > b.mp3; : > c.mp3; rm -f $FAKE_HFLOG
$T -i a.mp3 b.mp3 c.mp3 </dev/null >out 2>&1; rc=$?
n=$( [[ -f $FAKE_HFLOG ]] && wc -l < $FAKE_HFLOG || echo 0 )
check "batch of 3: rc=0 and the access check ran once (ran: ${n// /})" '(( rc == 0 && n == 1 ))'
rm -f $FAKE_HFLOG; $T -i a.mp3 b.mp3 --no-diarize --force </dev/null >out 2>&1; rc=$?
check "--no-diarize: no access check" '(( rc == 0 )) && [[ ! -f $FAKE_HFLOG ]]'
fresh g4merge; print 'WEBVTT\n\n00:00.000 --> 00:01.000\n[SPEAKER_00]: x' > a.mp3.vtt; mkdir a.mp3.vtt.speakers; print 'speaker 1: Ann' > a.mp3.vtt.speakers/speakers.txt
PATH=/usr/bin:/bin HF_TOKEN= $T -i a.mp3.vtt -s merge </dev/null >out 2>&1; rc=$?
check "merge needs no WhisperX and no token" '(( rc == 0 ))'

# VTT_TRANSCRIBE_PY reaches only the per-file child; a batch parent ignores an inherited one.
export PATH=$STUBS/env-log:$STUBS/default:/usr/bin:/bin FAKE_ENVLOG=$W/env.log
run() { rm -f $FAKE_HFLOG $FAKE_ENVLOG; "$@" > out 2>&1; rc=$?; }
fresh f5a; : > a.mp3; : > b.mp3
run $T -i a.mp3 b.mp3
check "batch: WhisperX never sees the variable" '(( rc == 0 )) && [[ $(sort -u $FAKE_ENVLOG) == "whisperx env: unset" ]]'
check "batch: 1 access check" '[[ $(wc -l < $FAKE_HFLOG) -eq 1 ]]'
fresh f5b; : > a.mp3
run $T -i a.mp3
check "single: WhisperX never sees the variable" '(( rc == 0 )) && [[ $(<$FAKE_ENVLOG) == "whisperx env: unset" ]]'
fresh f5c; : > a.mp3; : > b.mp3
run env VTT_TRANSCRIBE_PY=/nonexistent/python $T -i a.mp3 b.mp3
check "batch parent ignores an inherited value: checks run, real Python used" '(( rc == 0 )) && [[ $(wc -l < $FAKE_HFLOG) -eq 1 ]] && grep -q hello b.mp3.vtt'
fresh f5d; : > a.mp3
run env -u HF_TOKEN VTT_TRANSCRIBE_PY=$STUBS/default/python $T -i a.mp3
check "single with a caller value: HF_TOKEN still required" '(( rc == 1 )) && grep -q "HF_TOKEN is not set" out'
run env PATH=$STUBS/no-ffmpeg:/usr/bin:/bin VTT_TRANSCRIBE_PY=$STUBS/default/python $T -i a.mp3 --speakers extract
check "single with a caller value: ffmpeg still required" '(( rc == 1 )) && grep -q "ffmpeg not found" out'
