#!/bin/zsh -f
# The script does not read ~/.zshenv, and its messages use its real name.
source ${0:A:h}/lib.zsh
fresh g6; : > a.mp3
env -u ZDOTDIR HOME=$TESTS/fixtures/fakehome $T -i a.mp3 --no-diarize </dev/null >out 2>&1; rc=$?
sed 's/^/  | /' out
check "~/.zshenv not read, PATH kept (rc=$rc)" '(( rc == 0 )) && ! grep -q "ZSHENV RAN" out'
fresh g8; : > a.mp3; cp $T ./vtt; chmod +x ./vtt
check "help text in the file says vtt-transcribe.sh" 'grep -q "^# Usage: vtt-transcribe.sh" $T && ! grep -q "transcribe\.sh" <(grep -v vtt-transcribe.sh $T)'
./vtt -h | head -5 | sed 's/^/  | /'
check "help shows the real name" './vtt -h | grep -q "^Usage: vtt FILE" || ./vtt -h | grep -q "^Usage: vtt \["'
./vtt -i nosuch.mp3 2>&1 | sed 's/^/  | /'
check "die prefix is the real name" './vtt -i nosuch.mp3 2>&1 | grep -q "^vtt: "'
./vtt -i a.mp3 -s extract </dev/null 2>/dev/null | tail -1 | sed 's/^/  | /'
check "next command uses the real name" 'grep -q "^  vtt -s merge -i a.mp3" <(./vtt -i a.mp3 -s extract --force </dev/null 2>/dev/null; ./vtt -i a.mp3 -s extract --force </dev/null 2>/dev/null)'
