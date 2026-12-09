#!/bin/zsh -f
# The script finds lib/ (the Python files) next to its real path, so a link on PATH works, and a
# copy of the script alone reports the missing file with how to install it.
source ${0:A:h}/lib.zsh
fresh i1; : > a.mp3
mkdir linkbin; ln -s $T linkbin/vtt-link
PATH=$PWD/linkbin:$PATH vtt-link -i a.mp3 --no-diarize </dev/null >out 2>err; rc=$?
check "a symlink on PATH finds lib/ and transcribes (rc=$rc)" '(( rc == 0 )) && grep -q "hello from" a.mp3.vtt && ! grep -q "not found" err'
fresh i2; : > a.mp3
mkdir copy; cp $T copy/vtt-transcribe.sh
copy/vtt-transcribe.sh -i a.mp3 --no-diarize </dev/null >out 2>err; rc=$?
check "a copy without lib/: rc 1, names lib/whisperx_run.py, nothing ran" \
  '(( rc == 1 )) && grep -q "^  .*/copy/lib/whisperx_run.py not found" err && [[ ! -e a.mp3.vtt ]]'
check "  and says how to install: clone the repository, link the script" \
  'grep -q "^    git clone https://github.com/rijnb/vtt-transcribe.git" err && grep -q "^    ln -s " err && grep -q "not by copying it" err'
PATH=/usr/bin:/bin copy/vtt-transcribe.sh -i a.mp3 --no-diarize </dev/null >out 2>err; rc=$?
check "  reported together with the other missing tools, in 1 report" \
  '(( rc == 1 )) && (( $(grep -c "cannot start, missing" err) == 1 )) && grep -q "whisperx not found" err && grep -q "whisperx_run.py not found" err'
mkdir -p copy/lib; : > copy/lib/whisperx_run.py
copy/vtt-transcribe.sh -i a.mp3 --no-diarize </dev/null >out 2>err; rc=$?
check "  with lib/ next to the copy it runs" '(( rc == 0 )) && [[ -f a.mp3.vtt ]]'
fresh i3; : > a.mp3.vtt; mkdir a.mp3.vtt.speakers; print 'speaker 1: A' > a.mp3.vtt.speakers/speakers.txt
mkdir copy; cp $T copy/vtt-transcribe.sh
PATH=/usr/bin:/bin HF_TOKEN= copy/vtt-transcribe.sh -s merge -i a.mp3 </dev/null >out 2>err; rc=$?
check "a merge needs no lib/" '(( rc == 0 ))'
