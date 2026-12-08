#!/bin/zsh -f
# An existing ./X.vtt or ./X.vtt.speakers stops the run before the tool and token checks, and a batch checks every file up front.
source ${0:A:h}/lib.zsh
export FAKE_HFLOG=$W/f6.hf
run() { rm -f $FAKE_HFLOG; "$@" > out 2>&1; rc=$?; }
fresh f6a; : > a.mp3; : > a.mp3.vtt
run env PATH=/usr/bin:/bin $T -i a.mp3
check "single, VTT exists, no whisperx on PATH: the VTT is named" '(( rc == 1 )) && grep -q "a.mp3.vtt exists; use --force" out && ! grep -q "whisperx not found" out'
run $T -i a.mp3
check "single, VTT exists: no access check" '(( rc == 1 )) && [[ ! -e $FAKE_HFLOG ]]'
fresh f6b; : > a.mp3; mkdir a.mp3.vtt.speakers
run $T -i a.mp3 --speakers extract
check "single, .speakers exists: named, no access check" '(( rc == 1 )) && grep -q "a.mp3.vtt.speakers exists; run --speakers merge" out && [[ ! -e $FAKE_HFLOG ]]'
fresh f6c; : > a.mp3; : > b.mp3; : > c.mp3; mkdir b.mp3.vtt.speakers
run $T -i a.mp3 b.mp3 c.mp3
check "batch, 2nd file's .speakers exists: stops before any file, no access check" '(( rc == 1 )) && grep -q "b.mp3.vtt.speakers exists" out && ! grep -q "^\[1/3\]" out && [[ ! -e a.mp3.vtt && ! -e $FAKE_HFLOG ]]'
fresh f6d; : > a.mp3; : > b.mp3; : > b.mp3.vtt
run $T -i a.mp3 b.mp3 --force
check "batch with --force: both written" '(( rc == 0 )) && grep -q hello a.mp3.vtt && grep -q hello b.mp3.vtt'
