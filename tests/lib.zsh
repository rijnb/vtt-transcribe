# Sourced by every test file: an isolated environment and the check helpers.
#
# T      the script under test: $VTT_TEST_SCRIPT, default ../vtt-transcribe.sh
# TESTS  this directory
# W      a temporary work directory, removed when the test file exits
# STUBS  $W/bin: a copy of tests/bin with a whisperx launcher next to each stub python (a
#        shebang needs an absolute path, so the launchers cannot be committed)
#
# XDG_CONFIG_HOME is $W/config, where the script looks for the voice library (vtt-transcribe/voices.json).
#
# The environment is isolated: PATH is the default stubs and /usr/bin:/bin, HF_TOKEN is a
# fake, and no FAKE_* variable leaks in. The e2e test sets VTT_TEST_REAL=1
# before it sources this file to keep the real PATH and HF_TOKEN.

TESTS=${0:A:h}
ROOT=${TESTS:h}
T=${VTT_TEST_SCRIPT:-$ROOT/vtt-transcribe.sh}
T=${T:A}
[[ -x $T ]] || { print -u2 "FAIL setup: not an executable script: $T"; exit 1; }

# WhisperX's own Python, for the tests that run its real argparse and the real device
# wrapper. Found before PATH is replaced; empty if WhisperX is not installed.
REAL_PY=
() {
  local wx=$(command -v whisperx 2>/dev/null)
  [[ -n $wx ]] || return 0
  REAL_PY=$(head -n 1 "$wx")
  REAL_PY=${REAL_PY#\#!}
  [[ -x $REAL_PY && ${REAL_PY:t} == python* ]] || REAL_PY=
}
export VTT_TEST_REAL_PY=$REAL_PY PYTHONDONTWRITEBYTECODE=1   # no __pycache__ in tests/fakes

W=$(mktemp -d "${TMPDIR:-/tmp}/vtt-tests.XXXXXX") || exit 1
W=${W:A}
trap 'rm -rf "$W"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# The script makes its work directories in $TMPDIR: keep them inside this test's own directory.
mkdir $W/tmp
export TMPDIR=$W/tmp

STUBS=$W/bin
cp -RP $TESTS/bin $STUBS
for d in $STUBS/*(/); do
  [[ -e $d/python ]] || continue
  print -r -- "#!$d/python" > $d/whisperx
  chmod +x $d/whisperx
done

# The voice library is read from here, never from the real one under $HOME.
export XDG_CONFIG_HOME=$W/config

unset VTT_GPU_LOCK   # internal; e2e takes the real GPU lock, the stub tests a lock of their own
if [[ -z $VTT_TEST_REAL ]]; then
  mkdir $W/zdot   # an empty ZDOTDIR, so the user's zsh startup files stay out of it
  export ZDOTDIR=$W/zdot PATH=$STUBS/default:/usr/bin:/bin HF_TOKEN=x
  unset VTT_TRANSCRIBE_PY HF_HUB_OFFLINE PYTHONPATH
  export VTT_GPU_LOCK=$W/gpu.lock   # the stubs never touch the GPU: keep off the real lock
  unset ${(M)${(k)parameters}:#FAKE_*} 2>/dev/null
fi

# fresh NAME: an empty work directory $W/NAME, and cd into it
fresh() { rm -rf $W/$1; mkdir -p $W/$1; cd $W/$1; }
# check NAME CONDITION: prints PASS or FAIL; CONDITION is evaluated as shell code
check() { if eval "$2"; then print -r -- "PASS $1"; else print -r -- "FAIL $1"; fi; return 0; }
# real_py_or_skip WHAT: true when WhisperX's own Python is installed; else prints SKIP
real_py_or_skip() {
  [[ -n $REAL_PY ]] && return 0
  print -r -- "SKIP $1 (WhisperX is not installed: uv tool install --python 3.12 whisperx)"
  return 1
}
# speakers_file_ok FILE N: a header of # comment lines, then exactly N "speaker N:" lines and
# nothing else that is not a comment
speakers_file_ok() {
  awk -v n=$2 '
    /^speaker [0-9]+:/ { seen = 1; s++; next }
    /^#/               { if (!seen) h++; next }
                       { bad = 1 }
    END { exit !(h > 0 && s == n && !bad) }' $1
}
