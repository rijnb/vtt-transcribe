#!/bin/zsh -f
# Runs the test files in this directory, prints PASS/FAIL per file and in total, and exits 1
# if any check failed (or a file ran no check at all).
#
#   zsh -f tests/run.zsh [--pty] [-v] [--script PATH] [TEST...]
#
#   TEST...        run only these files, by name: signals, signals.zsh or tests/signals.zsh
#   --pty          also run signals-pty.zsh, which is slow (a real Ctrl-C on a pseudo-terminal);
#                  the same as VTT_TEST_PTY=1
#   -v             show every check, not just the failures
#   --script PATH  test this script instead of ../vtt-transcribe.sh (VTT_TEST_SCRIPT)
#
# tests/e2e.zsh runs the real tools and is never part of this set: run it on its own.
zmodload zsh/datetime
HERE=${0:A:h}
pty=${VTT_TEST_PTY:-0}
verbose=0
names=()
while (( $# )); do
  case $1 in
    --pty) pty=1 ;;
    -v|--verbose) verbose=1 ;;
    --script) (( $# > 1 )) || { print -u2 "--script needs a PATH"; exit 2; }; export VTT_TEST_SCRIPT=${2:A}; shift ;;
    -h|--help) sed -n '2,/^# tests\/e2e/s/^# \{0,1\}//p' $0; exit 0 ;;
    *) names+=($1) ;;
  esac
  shift
done

SLOW=(signals-pty.zsh)   # only with --pty
files=()
if (( ${#names} )); then
  for n in $names; do
    f=$HERE/${${n:t}%.zsh}.zsh
    [[ -f $f && ${f:t} != (lib|run|e2e).zsh ]] || { print -u2 "no such test: $n"; exit 2; }
    files+=($f)
  done
else
  for f in $HERE/*.zsh(N); do
    [[ ${f:t} == (lib|run|e2e).zsh ]] && continue
    (( ! pty )) && [[ ${SLOW[(Ie)${f:t}]} -gt 0 ]] && continue
    files+=($f)
  done
fi

out=$(mktemp -d "${TMPDIR:-/tmp}/vtt-run.XXXXXX") || exit 2
trap 'rm -rf "$out"' EXIT
integer pass=0 fail=0 skip=0 p nf sk
for file in $files; do
  t0=$EPOCHREALTIME
  zsh -f $file > $out/log 2>&1
  p=$(grep -c '^PASS' $out/log); nf=$(grep -c '^FAIL' $out/log); sk=$(grep -c '^SKIP' $out/log)
  note=
  if (( p + nf + sk == 0 )); then nf=1; note="  (no check ran)"; fi
  pass+=p; fail+=nf; skip+=sk
  (( nf )) && state=FAIL || state=ok
  printf '%-4s %3d PASS %2d FAIL %2d SKIP %6.1fs  %s%s\n' $state $p $nf $sk $(( EPOCHREALTIME - t0 )) ${file:t} $note
  if (( verbose )); then grep -E '^(PASS|FAIL|SKIP)' $out/log | sed 's/^/       /'
  else
    grep -E '^(FAIL|SKIP)' $out/log | sed 's/^/       /'
    (( nf )) && { print "       --- output of ${file:t}:"; sed 's/^/       | /' $out/log; }
  fi
done
print
print "TOTAL: $pass PASS, $fail FAIL, $skip SKIP"
(( fail == 0 ))
