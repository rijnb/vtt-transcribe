#!/bin/zsh -f
# speakers.txt: the comment header that --speakers extract writes, and the comment lines
# that merge ignores.
source ${0:A:h}/lib.zsh
fresh cm; : > a.mp3; : > 'my talk.mp3'
S=a.mp3.vtt.speakers/speakers.txt

$T -i a.mp3 -s extract </dev/null >out 2>err; rc=$?
check "extract: speakers.txt starts with the header, then 1 line per speaker" \
  '(( rc == 0 )) && [[ $(head -n 7 $S | grep -c "^# ") == 7 && $(grep -vc "^#" $S) == 2 && $(sed -n 8p $S) == "speaker 1: " && $(sed -n 9p $S) == "speaker 2: " ]]'
check "extract: the header gives the merge command with the script's name and the input as given" \
  'grep -qxF "# Then run: ${T:t} -s merge -i a.mp3" $S'
check "extract: the header says what a comment is, and says nothing of guesses" \
  'grep -qF "Lines that start with # are comments" $S && ! grep -qi guess $S'
check "extract: the header advises ? for a speaker you can't name, not a placeholder or a blank line" \
  'grep -qF "type ? (the label stays in the VTT)" $S && ! grep -qi "blank\|placeholder" $S'
sed -n '1,7p' $S | sed 's/^/  | /'

$T -i 'my talk.mp3' -s extract </dev/null >/dev/null 2>&1
check "extract: a file name with a space is quoted so the command can be pasted" \
  'grep -qxF "# Then run: ${T:t} -s merge -i ${(q-)${:-my talk.mp3}}" "my talk.mp3.vtt.speakers/speakers.txt"'

# The header as written is merged as it is: no names, so exit 1 and "0 of 2".
$T -i a.mp3 -s merge >out 2>err; rc=$?
check "merge of the untouched file: comments ignored, 0 of 2 named" '(( rc == 1 )) && grep -q "0 of 2 speakers named" out'

# Names typed under the header, comments between the speaker lines and with leading spaces.
print -r -- '# a note of my own
speaker 1: Ann
   # indented comment
	# tab-indented comment
speaker 2: Team #2
#speaker 3: Nobody' > $S
$T -i a.mp3 -s merge-keep-files >out 2>err; rc=$?
check "comments anywhere are ignored: 2 of 2 named, rc 0" '(( rc == 0 )) && grep -q "2 of 2 speakers named" out'
check "a # inside a name stays in the name" 'grep -q "^\[Team #2\]: " a.mp3.vtt && grep -q "^\[Ann\]: " a.mp3.vtt'
check "a commented-out speaker line names no speaker" '! grep -q Nobody a.mp3.vtt'

# A file of comments only names no speakers: the count is of the labels in the VTT, not of the comments.
print -r -- '# only
# comments' > $S
$T -i a.mp3 -s merge-keep-files >out 2>err; rc=$?
check "a speakers.txt of comments only: 0 of the 2 speakers in the VTT named" 'grep -q "0 of 2 speakers named" out'

# A line that is not a comment is still checked.
print -r -- '# fine
speaker 1 Ann' > $S
$T -i a.mp3 -s merge-keep-files >out 2>err; rc=$?
check "a malformed line after a comment is still an error" '(( rc == 1 )) && grep -q "want \"speaker N: name\"" err'

# A file name with a newline stays on 1 header line, so the untouched header still merges.
fresh nl; NL=$'a\nb.mp3'; : > $NL
$T -i $NL -s extract </dev/null >out 2>err; rc=$?
D="$NL.vtt.speakers"
check "extract: a file name with a newline keeps every header line a comment" \
  '(( rc == 0 )) && [[ $(head -n 7 $D/speakers.txt | grep -c "^# ") == 7 && $(grep -vc "^#" $D/speakers.txt) == 2 ]]'
check "extract: the header command with a newline reads back as the same name in zsh" \
  'line=$(grep "^# Then run: " $D/speakers.txt); [[ $(zsh -fc "print -rn -- \${(Q)\${(z)1}[-1]}" _ "${line#\# Then run: }") == $NL ]]'
$T -i $NL -s merge >out 2>err; rc=$?
check "merge of the untouched header with a newline in the name: no parse error" \
  '(( rc == 1 )) && ! grep -q "want \"speaker N: name\"" err && grep -q "0 of 2 speakers named" out'
