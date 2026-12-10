#!/bin/zsh -f
# The help text.
source ${0:A:h}/lib.zsh
fresh help; : > a.mp3
$T -i a.mp3 --no-diarize -h >out 2>&1; rc=$?
check "-h after the options shows the help, rc=0" '(( rc == 0 )) && grep -q "^Usage:" out'
check "help says macOS only" '$T -h | grep -q "macOS only"'
check "help says the options and -i come in any order" '$T -h | grep -qi "any order"'
$T -h | awk '/^  -/ && NF > 1 { if (match($0, /^  [^ ].*[^ ]  +/)) print RLENGTH }' | sort -u > cols
check "option descriptions start in 1 column ($(tr '\n' ' ' < cols))" '(( $(wc -l < cols) == 1 ))'
$T -h | grep -q -- '--verbose' && $T -h | grep -q -- '-d, --date' && $T -h | grep -q -- '-s, --speakers' && $T -h | grep -q -- '-i, --input'
check "help lists the short and long forms" '(( ! $? ))'
# The directory example of the help and of the README, run as written in zsh: the merge still works
# once the audio is gone, which the README allows.
for doc in help README; do
  fresh directory$doc; : > a.mp3; : > b.mp3
  if [[ $doc == help ]]; then $T -h > ../doc.$doc; else cp $ROOT/README.md ../doc.$doc; fi
  ex=$(grep -E -- 'vtt-transcribe.sh -i \*\.mp3$' ../doc.$doc); mg=$(grep -E -- '-s merge -i \*' ../doc.$doc)
  print -r -- "  $doc: ${ex## #} / ${mg## #}"
  zsh -fc "${ex/${T:t}/$T}" </dev/null >/dev/null 2>&1
  for f in a b; do print -l "speaker 1: Ann $f" 'speaker 2: Bob' > $f.mp3.vtt.speakers/speakers.txt; done
  rm a.mp3 b.mp3
  zsh -fc "${mg/${T:t}/$T}" >out 2>&1; rc=$?
  check "$doc directory example, audio deleted: both merged" \
    '[[ $(print -l $ex | wc -l) -eq 1 && $(print -l $mg | wc -l) -eq 1 ]] && (( rc == 0 )) && grep -q "^\[Ann a\]" a.mp3.vtt && grep -q "^\[Ann b\]" b.mp3.vtt'
done

# The unknown words are written 3 times: UNKNOWN_WORDS in the script, the help and the README.
# Each list must hold exactly the words of the code.
code=(${(o)=${${${(f)"$(awk '/^typeset -a UNKNOWN_WORDS=\(/ { f = 1 } f { print } f && /\)$/ { exit }' $T)"}#typeset -a UNKNOWN_WORDS=\(}%\)}})
listed() {   # the words after "any case: " up to ", each ", from the text on stdin
  local text="${(j: :)${(f)"$(cat)"}}"
  text=${text//[[:space:]]##/ }
  text=${${text#*any case: }%%, each *}
  text=${${${text//\`/}//the Dutch /}// and /,}
  print -rl -- ${(o)${(s:,:)text// /}}
}
check "the code lists 16 unknown words (found: ${#code})" '(( ${#code} == 16 ))'
check "the help lists exactly the unknown words of the code" '[[ "$(print -rl -- $code)" == "$($T -h | listed)" ]]'
check "the README lists exactly the unknown words of the code" '[[ "$(print -rl -- $code)" == "$(listed < $ROOT/README.md)" ]]'
