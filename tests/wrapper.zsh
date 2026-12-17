#!/bin/zsh -f
# The device decision in the real wrapper, lib/whisperx_run.py, run by WhisperX's own Python with a fake torch and a fake whisperx (tests/fakes) that report what they were asked.
source ${0:A:h}/lib.zsh
zmodload zsh/datetime
real_py_or_skip "the device wrapper" || exit 0
PY=$REAL_PY
RUN=$ROOT/lib/whisperx_run.py
check "the wrapper is lib/whisperx_run.py" 'grep -q "whisperx.__main__ import cli" $RUN'
fresh n4
PYTHONPATH=$TESTS/fakes $PY -P -c 'import torch, whisperx.__main__' 2>/dev/null || print "FAIL setup: fakes do not import"
export PYTHONPATH=$TESTS/fakes
run() {
  local choice=$1 cuda=$2 mps=$3; shift 3
  FAKE_CUDA=$cuda FAKE_MPS=$mps $PY -P $RUN $choice $$ a.mp3 "$@" >out 2>err; rc=$?
  local line=$(grep '^ARGV ' out)
  av=(${(ps:\x1f:)${line#ARGV }})
}
want() { [[ $av[3] == --device && $av[4] == $1 && $av[5] == --compute_type && $av[6] == $2 ]]; }
run auto 0 0
check "auto, no GPU: cpu, int8" '(( rc == 0 )) && want cpu int8 && grep -qx "Device: CPU" out'
run auto 0 1
check "auto, Apple GPU: mps, float16" '(( rc == 0 )) && want mps float16 && grep -qx "Device: GPU: mps" out'
run auto 1 0
check "auto, CUDA: cuda, float16" '(( rc == 0 )) && want cuda float16 && grep -qx "Device: GPU: cuda" out'
run auto 1 1
check "auto, CUDA and MPS: cuda first" '(( rc == 0 )) && want cuda float16'
run cpu 1 1
check "cpu, with a GPU: cpu, int8" '(( rc == 0 )) && want cpu int8 && grep -qx "Device: CPU" out'
run gpu 0 1
check "gpu, Apple GPU: mps" '(( rc == 0 )) && want mps float16'
run gpu 1 0
check "gpu, CUDA: cuda" '(( rc == 0 )) && want cuda float16'
run gpu 0 0
check "gpu, no GPU: exit 43, cli never runs" '(( rc == 43 )) && ! grep -q ARGV out'
# a GPU that torch can use, but this build of CTranslate2, which transcribes, cannot
FAKE_CT2= run auto 0 1
check "auto, Apple GPU without CTranslate2 support: cpu, int8" '(( rc == 0 )) && want cpu int8 && grep -qx "Device: CPU" out'
FAKE_CT2= run auto 1 0
check "auto, CUDA without CTranslate2 support: cpu, int8" '(( rc == 0 )) && want cpu int8 && grep -qx "Device: CPU" out'
FAKE_CT2=mps run auto 1 1
check "auto, only the second GPU has CTranslate2 support: mps" '(( rc == 0 )) && want mps float16'
FAKE_CT2= run gpu 0 1
check "gpu, Apple GPU without CTranslate2 support: exit 43, cli never runs" '(( rc == 43 )) && ! grep -q ARGV out'
run cpu 0 0
check "cpu, no GPU: fine" '(( rc == 0 )) && want cpu int8'
run auto 0 1 --model large-v3 --compute_type float32 --language nl
check "the defaults come right after the file, before the other options (the user's win)" '(( rc == 0 )) && [[ $av[2] == a.mp3 && $av[7] == --model && $av[-4] == --compute_type && $av[-3] == float32 ]] && [[ ${av[(i)--device]} -lt ${av[(i)--compute_type]} ]]'
run auto 0 1
check "argv[0] is whisperx and the choice is gone" '[[ $av[1] == whisperx && $av[2] == a.mp3 ]]'
FAKE_DIARIZE=default run auto 0 0
check "speaker separation progress is reported as \"Diarize progress: N%\"" '(( rc == 0 )) && grep -qx "Diarize progress: 25%" out'
FAKE_DIARIZE=user run auto 0 0
check "a progress callback of WhisperX's own wins" '(( rc == 0 )) && grep -qx "USER callback 25.0" out && ! grep -q "Diarize progress" out'

# kill -9 of the script runs no cleanup, so the wrapper must end by itself within a second or
# so of the script going. The "script" here is a zsh that starts the wrapper and waits.
fresh n4k
FAKE_WAIT=20 FAKE_CUDA=0 FAKE_MPS=0 PY=$PY RUN=$RUN zsh -fc '$PY -P $RUN auto $$ a.mp3 >/dev/null 2>&1 & print $! > wx.pid; wait' &
P=$!
sleep 1.5; wx=$(<wx.pid)
check "the wrapper runs on while its parent lives" 'kill -0 $wx 2>/dev/null'
kill -KILL $P; wait $P 2>/dev/null; sleep 2.5
check "kill -9 of the parent: the wrapper has ended by itself" '! kill -0 $wx 2>/dev/null'
kill -KILL $wx 2>/dev/null

# The same during the imports of torch and whisperx, which take seconds: the wrapper watches
# the script from its first line on. The fake torch takes FAKE_IMPORT_SLEEP s to import.
fresh n4i
FAKE_IMPORT_SLEEP=6 FAKE_CUDA=0 FAKE_MPS=0 PY=$PY RUN=$RUN zsh -fc '$PY -P $RUN auto $$ a.mp3 >/dev/null 2>&1 & print $! > wx.pid; wait' &
P=$!
sleep 1.5; wx=$(<wx.pid)
check "the wrapper runs on while torch imports and the script lives" 'kill -0 $wx 2>/dev/null'
kill -KILL $P; wait $P 2>/dev/null; sleep 2.5
check "kill -9 of the script during the imports: the wrapper has ended by itself" '! kill -0 $wx 2>/dev/null'
kill -KILL $wx 2>/dev/null
# A script that is gone before the wrapper starts: it ends at once, before it imports anything.
fresh n4g
zsh -fc 'print $$' > gone.pid; gone=$(<gone.pid)
t0=$EPOCHREALTIME
FAKE_IMPORT_SLEEP=6 FAKE_CUDA=0 FAKE_MPS=0 $PY -P $RUN auto $gone a.mp3 >out 2>&1; rc=$?
took=$(( EPOCHREALTIME - t0 ))
check "the script is gone already: the wrapper ends at once without running WhisperX" '(( rc == 1 && took < 2 )) && ! grep -q ARGV out'
