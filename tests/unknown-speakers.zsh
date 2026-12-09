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
for u in '?' '??' unknown Unknown UNKNOWN '  unknown  ' 1 23 007 . .. ... .... - -- speaker Speaker person PERSON \
  guest 'Unknown 2' 'speaker 3' 'Person 4' 'GUEST 1' 'n/a' none nobody anonymous anon unk tbd someone \
  onbekend 'spreker 2' persoon niemand SPEAKER_01 speaker_17 'unknown?' 'Guest 2 ?'; do
  setup u
  print -rl -- 'speaker 1: Ann' "speaker 2:$u" 'speaker 3: Bob' > $S
  run
  check "unknown name '$u': rc 0, label kept, folder deleted, 2 of 3 named, 1 unknown" \
    '(( rc == 0 )) && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt && grep -q "^\[Ann\]: " a.mp3.vtt && grep -q "^\[Bob\]: " a.mp3.vtt && [[ ! -e $D ]] && grep -q "2 of 3 speakers named, 1 unknown" out && grep -q "^read as unknown: speaker 2 (\"" out'
done

# A name that only contains a marker word, or a digit, is a real name. Na, Gast and X are names too.
for r in 'Unknown Soldier' 'Ann 2' 'Speaker One' 'Person X' '1st' '-x' '?!' 'Mr. Unknown' 'Guest Star' Xavier Nana 'X 2 Y' 'Ann=Bob' 'A=1' Na NA Gast 'Gast 2' X x; do
  setup r
  print -rl -- "speaker 1: $r" 'speaker 2: Ann' 'speaker 3: Bob' > $S
  run
  check "real name '$r': becomes the label, 3 of 3 named, no unknown" \
    '(( rc == 0 )) && grep -qF "[$r]: one" a.mp3.vtt && ! grep -q SPEAKER_ a.mp3.vtt && grep -q "3 of 3 speakers named$" out && ! grep -q "read as unknown" out'
done

# Before the VTT is written, merge says which typed names it read as unknown, as typed.
setup ru
print -rl -- 'speaker 1: Guest' 'speaker 2: Ann' 'speaker 3:   ?  ' > $S
run
check "read as unknown: 1 line on stdout, with the typed text, before the result" \
  '(( rc == 0 )) && (( $(grep -c "^read as unknown" out) == 1 )) && [[ $(head -1 out) == "read as unknown: speaker 1 (\"Guest\"), speaker 3 (\"?\")" && $(sed -n 2p out) == Wrote:* ]]'

# 1 unknown among named: the folder goes, rc 0.
setup f
print -rl -- 'speaker 1: Ann' 'speaker 2: ?' 'speaker 3: Bob' > $S
run
check "1 unknown, others named: rc 0 and the speakers folder is removed" '(( rc == 0 )) && [[ ! -e $D ]] && grep -q "^Removed " out'

# A 2nd merge after that: nothing to merge, rc 0, with the count of labels left.
run
check "2nd merge after a full merge with 1 unknown: rc 0, nothing to merge, 1 speaker has no name" \
  '(( rc == 0 )) && grep -q "nothing to merge: there is no .*; 1 speaker has no name" out && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt'
setup f2
print -rl -- 'speaker 1: .' 'speaker 2: ?' 'speaker 3: Bob' > $S
run; run
check "2nd merge with 2 unknown: nothing to merge, 2 speakers have no name" \
  '(( rc == 0 )) && grep -q "nothing to merge: there is no .*; 2 speakers have no name" out'
setup f3
print -rl -- 'speaker 1: Ann' 'speaker 2: Cy' 'speaker 3: Bob' > $S
run; run
check "2nd merge with no unknown: plain already merged" '(( rc == 0 )) && grep -qx ".*already merged" out'
# A VTT that was never extracted has labels and no folder: not "already merged".
setup f4
rm -rf $D
run
check "never extracted: rc 0, nothing to merge, and it does not claim already merged" \
  '(( rc == 0 )) && grep -q "nothing to merge: there is no .*; 3 speakers have no name" out && ! grep -q "already merged" out'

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
check "a label missing from speakers.txt still blocks the merge, and says to add its line" \
  '(( rc == 1 )) && grep -qF "speaker 3 has no line in ./a.mp3.vtt.speakers/speakers.txt; add \"speaker 3: \", type the name after the colon and merge again" err && ! grep -q "no name yet" err && [[ -d $D ]]'
check "  and counts it among the speakers: 1 of 3 named" 'grep -q "with 1 of 3 speakers named, 1 unknown$" out'

# merge-keep-files keeps the folder.
setup k
print -rl -- 'speaker 1: Ann' 'speaker 2: ?' 'speaker 3: Bob' > $S
run merge-keep-files
check "merge-keep-files with an unknown: rc 0, folder kept, label kept" \
  '(( rc == 0 )) && [[ -f $S ]] && ! grep -q "^Removed" out && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt'
run merge-keep-files
check "merge-keep-files again: same result, rc 0" '(( rc == 0 )) && grep -q "2 of 3 speakers named, 1 unknown" out'

# The header advises ?, Name? and =N.
setup h
check "extract header: advises ?, a name with ?, and =N, with no placeholder or blank advice" \
  'grep -q "^# .*type ? (the label stays in the VTT)" $S && grep -q "^# .*unknown, speaker, guest, a number" $S && grep -q "^# .*such as Ann?" $S && grep -q "^# .*type =N, or =N? if unsure" $S && ! grep -qi "placeholder\|blank" $S'
check "extract header: 7 comment lines, then 1 line per speaker" \
  '[[ $(head -n 7 $S | grep -c "^# ") == 7 && $(sed -n 8p $S) == "speaker 1: " ]]'

# An uncertain name, "Name?", is a name as typed: done, but counted as uncertain.
for q in 'Ann?' 'Ann ?' 'Ann??' 'Ann Lee?'; do
  setup q
  print -rl -- "speaker 1: $q" 'speaker 2: Cy' 'speaker 3: Bob' > $S
  run
  check "uncertain name '$q': rc 0, as typed in the VTT, 3 of 3 named, 1 uncertain" \
    '(( rc == 0 )) && grep -qF "[$q]: one" a.mp3.vtt && [[ ! -e $D ]] && grep -q "3 of 3 speakers named, 1 uncertain$" out'
done
setup q2
print -rl -- 'speaker 1: Ann?' 'speaker 2: ?' 'speaker 3: Bob' > $S
run
check "uncertain + unknown: both counts in the message" '(( rc == 0 )) && grep -q "2 of 3 speakers named, 1 uncertain, 1 unknown" out'

# =N: the same as another speaker.
for ref in '=1' '= 1' '=01' '  =  1  '; do
  setup r1
  print -rl -- 'speaker 1: Ann' "speaker 2:$ref" 'speaker 3: Bob' > $S
  run
  check "same as speaker 1 ('$ref'): speakers 1 and 2 both Ann, 3 of 3 named" \
    '(( rc == 0 )) && [[ $(grep -c "^\[Ann\]: " a.mp3.vtt) == 2 ]] && grep -q "3 of 3 speakers named$" out'
done
setup r2
print -rl -- 'speaker 1: =3' 'speaker 2: =1' 'speaker 3: =2' > $S
run
check "a circle of 3: rc 1, names speakers.txt and the speakers" \
  '(( rc == 1 )) && grep -q "speakers.txt: speakers refer to each other in a circle: speaker 1 = speaker 3 = speaker 2 = speaker 1" err && [[ -d $D ]]'
setup r3
print -rl -- 'speaker 1: Ann' 'speaker 2: =3' 'speaker 3: =1' > $S
run
check "chain: 2 -> 3 -> 1 is Ann for all 3" '(( rc == 0 )) && [[ $(grep -c "^\[Ann\]: " a.mp3.vtt) == 3 ]]'
setup r4
print -rl -- 'speaker 1: =4' 'speaker 2: Bob' 'speaker 3: Cy' > $S
run
check "a reference to a speaker not in the file: rc 1, says so, VTT untouched" \
  '(( rc == 1 )) && grep -q "speakers.txt: speaker 1 is the same as speaker 4, which is not in the file" err && cmp -s a.mp3.vtt $D/original.vtt'
setup r5
print -rl -- 'speaker 1: =1' 'speaker 2: Bob' 'speaker 3: Cy' > $S
run
check "a reference to itself: rc 1" '(( rc == 1 )) && grep -q "speakers.txt: speaker 1 is the same as itself" err'
setup r6
print -rl -- 'speaker 1: =2' 'speaker 2: =3' 'speaker 3: =2' > $S
run
check "a cycle that does not include the start: rc 1" '(( rc == 1 )) && grep -q "in a circle: speaker 1 = speaker 2 = speaker 3 = speaker 2" err'

# The target decides: unknown, uncertain, not named yet.
setup r7
print -rl -- 'speaker 1: ?' 'speaker 2: =1' 'speaker 3: Bob' > $S
run
check "same as an unknown: unknown too, labels kept, 1 of 3 named, 2 unknown, rc 0" \
  '(( rc == 0 )) && grep -q "^\[SPEAKER_00\]: one" a.mp3.vtt && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt && grep -q "1 of 3 speakers named, 2 unknown" out'
setup r8
print -rl -- 'speaker 1: Ann?' 'speaker 2: =1' 'speaker 3: Bob' > $S
run
check "same as an uncertain: uncertain too" '(( rc == 0 )) && [[ $(grep -c "^\[Ann?\]: " a.mp3.vtt) == 2 ]] && grep -q "3 of 3 speakers named, 2 uncertain" out'
setup r9
print -rl -- 'speaker 1:' 'speaker 2: =1' 'speaker 3: Bob' > $S
run
check "same as a speaker not named yet: not named yet either, rc 1, folder kept" \
  '(( rc == 1 )) && [[ -d $D ]] && grep -q "speaker 1, speaker 2 have no name yet" err && grep -q "1 of 3 speakers named$" out'
print -rl -- 'speaker 1: Ann' 'speaker 2: =1' 'speaker 3: Bob' > $S
run
check "then naming the target finishes the merge" '(( rc == 0 )) && [[ ! -e $D ]]'

# A name that is only ? and spaces has an empty base: unknown, not an uncertain name.
for u in '? ?' '?? ?' '? ? ?'; do
  setup u
  print -rl -- 'speaker 1: Ann' "speaker 2: $u" 'speaker 3: Bob' > $S
  run
  check "empty base '$u': unknown, label kept, 2 of 3 named, 1 unknown" \
    '(( rc == 0 )) && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt && grep -q "2 of 3 speakers named, 1 unknown$" out'
done

# A name that starts with = must be =N or =N?. A letter right after the = gets the hint to
# drop the =; a digit first reads as a mistyped =N.
for m in '=Ann' '= Ann' '=Ann?' '=Ann Lee'; do
  setup m
  print -rl -- "speaker 1: $m" 'speaker 2: Ann' 'speaker 3: Bob' > $S
  run
  check "'$m': rc 1, says it is not =N and to write a name without =, VTT untouched, folder kept" \
    '(( rc == 1 )) && grep -qF "speakers.txt: \"$m\" is not =N; for a name, write it without =, such as Ann" err && cmp -s a.mp3.vtt $D/original.vtt && [[ -d $D ]]'
done
for m in '=' '=+1' '=-1' '= ' '=3 4' '=?' '=3?4' '=3 ? ?' '=??' '=1st' '=3rd' '=1x'; do
  setup m
  print -rl -- "speaker 1: $m" 'speaker 2: Ann' 'speaker 3: Bob' > $S
  run
  check "malformed '$m': rc 1, says it is not =N or =N?, VTT untouched, folder kept" \
    '(( rc == 1 )) && grep -q "speakers.txt: \".*\" is not =N or =N?; for the same person as speaker [N0-9]*, type =[N0-9]*, or =[N0-9]*? if unsure" err && cmp -s a.mp3.vtt $D/original.vtt && [[ -d $D ]]'
done
setup m2
print -rl -- 'speaker 1: =3 4' 'speaker 2: Ann' 'speaker 3: Bob' > $S
run
check "=3 4 gives the exact message" \
  'grep -qF "speakers.txt: \"=3 4\" is not =N or =N?; for the same person as speaker 3, type =3, or =3? if unsure" err'
setup m4
print -rl -- 'speaker 1: =1x' 'speaker 2: Ann' 'speaker 3: Bob' > $S
run
check "=1x reads as a mistyped =1" \
  'grep -qF "speakers.txt: \"=1x\" is not =N or =N?; for the same person as speaker 1, type =1, or =1? if unsure" err'
setup m3
print -rl -- 'speaker 1: Ann' 'speaker 2: =Bob' 'speaker 3: Bob' > $S
run
check "a bad = on a later line stops the merge before any rewrite" '(( rc == 1 )) && cmp -s a.mp3.vtt $D/original.vtt'

# =N?: probably the same person as speaker N. A real name becomes uncertain.
for ref in '=1?' '= 1 ?' '=1 ?' '=1??' '=01?' '  =  1  ?  '; do
  setup u1
  print -rl -- 'speaker 1: Ann' "speaker 2:$ref" 'speaker 3: Bob' > $S
  run
  check "probably speaker 1 ('$ref'): speaker 2 is [Ann?], speaker 1 stays [Ann], 3 of 3 named, 1 uncertain" \
    '(( rc == 0 )) && grep -qF "[Ann]: one" a.mp3.vtt && grep -qF "[Ann?]: two" a.mp3.vtt && [[ ! -e $D ]] && grep -q "3 of 3 speakers named, 1 uncertain$" out'
done
setup u2
print -rl -- 'speaker 1: Ann?' 'speaker 2: =1?' 'speaker 3: Bob' > $S
run
check "=N? to an uncertain name: stays Ann?, no double ?" \
  '(( rc == 0 )) && [[ $(grep -cF "[Ann?]: " a.mp3.vtt) == 2 ]] && ! grep -qF "??" a.mp3.vtt && grep -q "3 of 3 speakers named, 2 uncertain$" out'
setup u3
print -rl -- 'speaker 1: ?' 'speaker 2: =1?' 'speaker 3: Bob' > $S
run
check "=N? to an unknown: unknown, labels kept" \
  '(( rc == 0 )) && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt && grep -q "1 of 3 speakers named, 2 unknown$" out'
setup u4
print -rl -- 'speaker 1:' 'speaker 2: =1?' 'speaker 3: Bob' > $S
run
check "=N? to a speaker not named yet: not named yet, rc 1, folder kept" \
  '(( rc == 1 )) && [[ -d $D ]] && grep -q "speaker 1, speaker 2 have no name yet" err'
print -rl -- 'speaker 1: Ann' 'speaker 2: =1?' 'speaker 3: Bob' > $S
run
check "then naming the target finishes the merge, speaker 2 as Ann?" \
  '(( rc == 0 )) && [[ ! -e $D ]] && grep -qF "[Ann?]: two" a.mp3.vtt'
setup u5
print -rl -- 'speaker 1: Ann' 'speaker 2: =3?' 'speaker 3: =1' > $S
run
check "=N? pointing to =M resolves through: speaker 2 is Ann?, speaker 3 is Ann" \
  '(( rc == 0 )) && grep -qF "[Ann?]: two" a.mp3.vtt && grep -qF "[Ann]: three" a.mp3.vtt'
setup u6
print -rl -- 'speaker 1: Ann' 'speaker 2: =3' 'speaker 3: =1?' > $S
run
check "=N pointing to =M? sticks the uncertainty: speakers 2 and 3 are Ann?" \
  '(( rc == 0 )) && grep -qF "[Ann]: one" a.mp3.vtt && grep -qF "[Ann?]: two" a.mp3.vtt && grep -qF "[Ann?]: three" a.mp3.vtt && grep -q "3 of 3 speakers named, 2 uncertain$" out'
setup u7
print -rl -- 'speaker 1: =4?' 'speaker 2: Bob' 'speaker 3: Cy' > $S
run
check "=N? to a speaker not in the file: rc 1, says so, VTT untouched" \
  '(( rc == 1 )) && grep -q "speakers.txt: speaker 1 is the same as speaker 4, which is not in the file" err && cmp -s a.mp3.vtt $D/original.vtt'
setup u8
print -rl -- 'speaker 1: =1?' 'speaker 2: Bob' 'speaker 3: Cy' > $S
run
check "=N? to itself: rc 1" '(( rc == 1 )) && grep -q "speakers.txt: speaker 1 is the same as itself" err'
setup u9
print -rl -- 'speaker 1: =2?' 'speaker 2: =3' 'speaker 3: =1?' > $S
run
check "a circle with =N?: rc 1" '(( rc == 1 )) && grep -q "in a circle: speaker 1 = speaker 2 = speaker 3 = speaker 1" err'
setup u10
print -rl -- 'speaker 1: =9999999999?' 'speaker 2: Ann' 'speaker 3: Bob' > $S
run
check "=N? with more than 9 digits: too large" '(( rc == 1 )) && grep -q "has a speaker number that is too large" err'
setup u11
print -rl -- 'speaker 1: Ann' 'speaker 2: Guest 2' 'speaker 3: =2?' > $S
run
check "=N? to an unknown word: unknown" '(( rc == 0 )) && grep -q "^\[SPEAKER_02\]: three" a.mp3.vtt && grep -q "1 of 3 speakers named, 2 unknown$" out'

# A huge number: a clear error, no zsh warning.
setup big
print -rl -- 'speaker 1: =99999999999999999999' 'speaker 2: Ann' 'speaker 3: Bob' > $S
run
check "huge =N: rc 1, names speakers.txt, no zsh warning, VTT untouched" \
  '(( rc == 1 )) && grep -q "speakers.txt: \"=99999999999999999999\" has a speaker number that is too large" err && ! grep -qi truncated err && cmp -s a.mp3.vtt $D/original.vtt'
setup big2
print -rl -- 'speaker 99999999999999999999: Ann' 'speaker 2: Bob' > $S
run
check "huge speaker N: rc 1, names speakers.txt, no zsh warning, VTT untouched" \
  '(( rc == 1 )) && grep -q "speakers.txt: speaker number too large (at most 9 digits): speaker 99999999999999999999: Ann" err && ! grep -qi truncated err && cmp -s a.mp3.vtt $D/original.vtt'
setup big3
print -rl -- 'speaker 1: =000000000000001' 'speaker 2: Ann' 'speaker 3: Bob' > $S
run
check "many leading zeros are fine: =000000000000001 is speaker 1 itself" \
  '(( rc == 1 )) && grep -q "speaker 1 is the same as itself" err'

# 2 speakers where the 2nd refers to itself, and the 1st points at it: "itself", not a circle.
setup self
print -rl -- 'speaker 1: =2' 'speaker 2: =2' 'speaker 3: Bob' > $S
run
check "1 -> 2 and 2 -> 2: rc 1, speaker 2 is the same as itself" \
  '(( rc == 1 )) && grep -q "speakers.txt: speaker 2 is the same as itself" err && ! grep -q circle err'
