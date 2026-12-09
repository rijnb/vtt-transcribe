#!/bin/zsh -f
# Unknown speakers: a name like ? means "unknown for good". Merge keeps the label in the VTT
# and counts the line as done. An empty name is "not named yet".
source ${0:A:h}/lib.zsh

# A fresh recording with 3 speakers: a synthetic VTT in place of the stub's 2.
setup() {
  fresh $1; : > a.mp3
  $T -i a.mp3 -s extract </dev/null >/dev/null 2>&1
  D=a.mp3.vtt.speakers; S=$D/speakers.txt
  print -rl -- 'WEBVTT' '' \
    '10:00:00.000 --> 10:00:02.000' '[SPEAKER_00]: one' '' \
    '10:00:02.000 --> 10:00:04.000' '[SPEAKER_01]: two' '' \
    '10:00:04.000 --> 10:00:06.000' '[SPEAKER_02]: three' > $D/original.vtt
  cp $D/original.vtt a.mp3.vtt
}
# merge OPTION: run the merge and keep the status in rc and the output in out and err.
run() { $T -i a.mp3 -s ${1:-merge} >out 2>err; rc=$?; }

# Each unknown name, with case and space variants, finishes the merge with the label kept.
for u in '?' unknown Unknown UNKNOWN '  unknown  ' 1 23 007 . .. ... - speaker Speaker person PERSON; do
  setup u
  print -rl -- 'speaker 1: Ann' "speaker 2:$u" 'speaker 3: Bob' > $S
  run
  check "unknown name '$u': rc 0, label kept, folder deleted, 2 of 3 named, 1 unknown" \
    '(( rc == 0 )) && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt && grep -q "^\[Ann\]: " a.mp3.vtt && grep -q "^\[Bob\]: " a.mp3.vtt && [[ ! -e $D ]] && grep -q "2 of 3 speakers named, 1 unknown" out'
done

# A name that only contains a marker word, or a digit, is a real name.
for r in 'Unknown Soldier' 'Ann 2' 'Speaker One' 'Person X' '1st' '-x' '?!' 'Mr. Unknown'; do
  setup r
  print -rl -- "speaker 1: $r" 'speaker 2: Ann' 'speaker 3: Bob' > $S
  run
  check "real name '$r': becomes the label, 3 of 3 named, no unknown" \
    '(( rc == 0 )) && grep -qF "[$r]: one" a.mp3.vtt && ! grep -q SPEAKER_ a.mp3.vtt && grep -q "3 of 3 speakers named$" out'
done

# 1 unknown among named: the folder goes, rc 0.
setup f
print -rl -- 'speaker 1: Ann' 'speaker 2: ?' 'speaker 3: Bob' > $S
run
check "1 unknown, others named: rc 0 and the speakers folder is removed" '(( rc == 0 )) && [[ ! -e $D ]] && grep -q "^Removed " out'

# A 2nd merge after that: already merged, rc 0, with the count of labels left.
run
check "2nd merge after a full merge with 1 unknown: rc 0, already merged, 1 speaker has no name" \
  '(( rc == 0 )) && grep -q "already merged, 1 speaker has no name" out && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt'
setup f2
print -rl -- 'speaker 1: .' 'speaker 2: ?' 'speaker 3: Bob' > $S
run; run
check "2nd merge with 2 unknown: already merged, 2 speakers have no name" \
  '(( rc == 0 )) && grep -q "already merged, 2 speakers have no name" out'
setup f3
print -rl -- 'speaker 1: Ann' 'speaker 2: Cy' 'speaker 3: Bob' > $S
run; run
check "2nd merge with no unknown: plain already merged" '(( rc == 0 )) && grep -qx ".*already merged" out'

# An empty name next to an unknown one: not finished.
setup e
print -rl -- 'speaker 1: Ann' 'speaker 2: ?' 'speaker 3:' > $S
run
check "empty + unknown: rc 1, folder kept, only the empty speaker is reported" \
  '(( rc == 1 )) && [[ -d $D ]] && grep -q "speaker 3 has no name yet" err && ! grep -q "speaker 2" err && grep -q "1 of 3 speakers named, 1 unknown" out'
check "empty + unknown: the unknown label stays and the empty one too" \
  'grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt && grep -q "^\[SPEAKER_02\]: three" a.mp3.vtt'
print -rl -- 'speaker 1: Ann' 'speaker 2: ?' 'speaker 3: Bob' > $S
run
check "then naming the empty one finishes the merge" '(( rc == 0 )) && [[ ! -e $D ]]'

# Only unknown speakers: finished, 0 named.
setup o
print -rl -- 'speaker 1: ?' 'speaker 2: unknown' 'speaker 3: 3' > $S
run
check "all unknown: rc 0, 0 of 3 named, 3 unknown" '(( rc == 0 )) && grep -q "0 of 3 speakers named, 3 unknown" out && [[ ! -e $D ]]'

# A speaker in the VTT that speakers.txt does not list is not unknown.
setup m
print -rl -- 'speaker 1: Ann' 'speaker 2: ?' > $S
run
check "a label missing from speakers.txt still blocks the merge" '(( rc == 1 )) && grep -q "speaker 3 has no name yet" err && [[ -d $D ]]'

# merge-keep-files keeps the folder.
setup k
print -rl -- 'speaker 1: Ann' 'speaker 2: ?' 'speaker 3: Bob' > $S
run merge-keep-files
check "merge-keep-files with an unknown: rc 0, folder kept, label kept" \
  '(( rc == 0 )) && [[ -f $S ]] && ! grep -q "^Removed" out && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt'
run merge-keep-files
check "merge-keep-files again: same result, rc 0" '(( rc == 0 )) && grep -q "2 of 3 speakers named, 1 unknown" out'

# The header advises ?.
setup h
check "extract header: advises ? and lists the same words, with no placeholder or blank advice" \
  'grep -q "^# .*type ?" $S && grep -q "^# .*unknown, a number, ., .., ..., -, speaker and person" $S && ! grep -qi "placeholder\|blank" $S'
check "extract header: still 6 comment lines, then 1 line per speaker" \
  '[[ $(head -n 6 $S | grep -c "^# ") == 6 && $(sed -n 7p $S) == "speaker 1: " ]]'
