#!/bin/zsh -f
# Unknown speakers: a name like ? means "unknown for good". Merge keeps the label in the VTT
# and counts the line as done. An empty name is "not named yet".
source ${0:A:h}/lib.zsh

# A fresh recording with 3 speakers, as an extract leaves it: the VTT and a copy as original.vtt
# in the .speakers dir, built from a synthetic fixture (no WhisperX stub run). speakers.txt is
# written by each case.
setup() {
  fresh $1; : > a.mp3
  D=a.mp3.vtt.speakers; S=$D/speakers.txt
  mkdir $D
  cp $TESTS/fixtures/three.vtt $D/original.vtt
  cp $TESTS/fixtures/three.vtt a.mp3.vtt
}
# merge OPTION: run the merge and keep the status in rc and the output in out and err.
run() { $T -i a.mp3 -s ${1:-merge} >out 2>err; rc=$?; }
# merge_case NAME LINE...: a fresh recording whose speakers.txt is LINE..., merged
merge_case() { setup $1; shift; print -rl -- "$@" > $S; run; }

# Each unknown name, with case and space variants, finishes the merge with the label kept.
for u in '?' '??' unknown Unknown UNKNOWN '  unknown  ' 1 23 007 . .. ... .... - -- speaker Speaker person PERSON \
  guest 'Unknown 2' 'speaker 3' 'Person 4' 'GUEST 1' 'n/a' none nobody anonymous anon unk tbd someone \
  onbekend 'spreker 2' persoon niemand SPEAKER_01 speaker_17 'unknown?' 'Guest 2 ?'; do
  merge_case u 'speaker 1: Ann' "speaker 2:$u" 'speaker 3: Bob'
  check "unknown name '$u': rc 0, label kept, directory deleted, 2 of 3 named, 1 unknown" \
    '(( rc == 0 )) && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt && grep -q "^\[Ann\]: " a.mp3.vtt && grep -q "^\[Bob\]: " a.mp3.vtt && [[ ! -e $D ]] && grep -q "2 of 3 speakers named, 1 unknown" out && grep -q "^Read as unknown: speaker 2 (\"" out'
done

# A name that only contains a marker word, or a digit, is a real name. Na, Gast and X are names too.
for r in 'Unknown Soldier' 'Ann 2' 'Speaker One' 'Person X' '1st' '-x' '?!' 'Mr. Unknown' 'Guest Star' Xavier Nana 'X 2 Y' 'Ann=Bob' 'A=1' Na NA Gast 'Gast 2' X x; do
  merge_case r "speaker 1: $r" 'speaker 2: Ann' 'speaker 3: Bob'
  check "real name '$r': becomes the label, 3 of 3 named, no unknown" \
    '(( rc == 0 )) && grep -qF "[$r]: one" a.mp3.vtt && ! grep -q SPEAKER_ a.mp3.vtt && grep -q "3 of 3 speakers named$" out && ! grep -q "Read as unknown" out'
done

# Before the VTT is written, merge says which typed names it read as unknown, as typed.
merge_case ru 'speaker 1: Guest' 'speaker 2: Ann' 'speaker 3:   ?  '
check "read as unknown: 1 line on stdout, with the typed text, before the result" \
  '(( rc == 0 )) && (( $(grep -c "^Read as unknown" out) == 1 )) && [[ $(head -1 out) == "Read as unknown: speaker 1 (\"Guest\"), speaker 3 (\"?\")" && $(sed -n 2p out) == Wrote:* ]]'

# 1 unknown among named: the directory goes, rc 0.
merge_case f 'speaker 1: Ann' 'speaker 2: ?' 'speaker 3: Bob'
check "1 unknown, others named: rc 0 and the speakers directory is removed" '(( rc == 0 )) && [[ ! -e $D ]] && grep -q "^Removed: " out'

# A 2nd merge after that: nothing to merge, rc 0, with the count of labels left.
run
check "2nd merge after a full merge with 1 unknown: rc 0, nothing to merge, 1 speaker has no name" \
  '(( rc == 0 )) && grep -q "Nothing to merge: there is no .*; 1 speaker has no name" out && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt'
merge_case f2 'speaker 1: .' 'speaker 2: ?' 'speaker 3: Bob'; run
check "2nd merge with 2 unknown: nothing to merge, 2 speakers have no name" \
  '(( rc == 0 )) && grep -q "Nothing to merge: there is no .*; 2 speakers have no name" out'
merge_case f3 'speaker 1: Ann' 'speaker 2: Cy' 'speaker 3: Bob'; run
check "2nd merge with no unknown: plain already merged" '(( rc == 0 )) && grep -qx "Already merged: .*" out'
# A VTT that was never extracted has labels and no directory: not "already merged".
setup f4
rm -rf $D
run
check "never extracted: rc 0, nothing to merge, and it does not claim already merged" \
  '(( rc == 0 )) && grep -q "Nothing to merge: there is no .*; 3 speakers have no name" out && ! grep -q "already merged" out'

# An empty name next to an unknown one: not finished.
merge_case e 'speaker 1: Ann' 'speaker 2: ?' 'speaker 3:'
check "empty + unknown: rc 1, directory kept, only the empty speaker is reported" \
  '(( rc == 1 )) && [[ -d $D ]] && grep -q "speaker 3 has no name yet" err && ! grep -q "speaker 2" err && grep -q "1 of 3 speakers named, 1 unknown" out'
check "empty + unknown: the unknown label stays and the empty one too" \
  'grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt && grep -q "^\[SPEAKER_02\]: three" a.mp3.vtt'
print -rl -- 'speaker 1: Ann' 'speaker 2: ?' 'speaker 3: Bob' > $S
run
check "then naming the empty one finishes the merge" '(( rc == 0 )) && [[ ! -e $D ]]'

# Only unknown speakers: finished, 0 named.
merge_case o 'speaker 1: ?' 'speaker 2: unknown' 'speaker 3: 3'
check "all unknown: rc 0, 0 of 3 named, 3 unknown" '(( rc == 0 )) && grep -q "0 of 3 speakers named, 3 unknown" out && [[ ! -e $D ]]'

# A speaker in the VTT that speakers.txt does not list is not unknown.
merge_case m 'speaker 1: Ann' 'speaker 2: ?'
check "a label missing from speakers.txt still blocks the merge, and says to add its line" \
  '(( rc == 1 )) && grep -qF "speaker 3 has no line in ./a.mp3.vtt.speakers/speakers.txt; add \"speaker 3: \", type the name after the colon and merge again" err && ! grep -q "no name yet" err && [[ -d $D ]]'
check "  and counts it among the speakers: 1 of 3 named" 'grep -q "with 1 of 3 speakers named, 1 unknown$" out'

# merge-keep-files keeps the directory.
setup k; print -rl -- 'speaker 1: Ann' 'speaker 2: ?' 'speaker 3: Bob' > $S
run merge-keep-files
check "merge-keep-files with an unknown: rc 0, directory kept, label kept" \
  '(( rc == 0 )) && [[ -f $S ]] && ! grep -q "^Removed" out && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt'
run merge-keep-files
check "merge-keep-files again: same result, rc 0" '(( rc == 0 )) && grep -q "2 of 3 speakers named, 1 unknown" out'

# The header advises ?, Name? and =N. This is the one case that runs a real (stub) extract.
fresh h; : > a.mp3; $T -i a.mp3 -s extract </dev/null >/dev/null 2>&1
S=a.mp3.vtt.speakers/speakers.txt
check "extract header: advises ?, a name with ?, and =N, with no placeholder or blank advice" \
  'grep -q "^# .*type ? (the label stays in the VTT)" $S && grep -q "^# .*unknown, speaker, guest, a number" $S && grep -q "^# .*such as Ann?" $S && grep -q "^# .*type =N, or =N? if unsure" $S && ! grep -qi "placeholder\|blank" $S'
check "extract header: comment lines, then 1 line per speaker" \
  'speakers_file_ok $S 2 && grep -qx "speaker 1: " $S'

# An uncertain name, "Name?", is a name as typed: done, but counted as uncertain.
for q in 'Ann?' 'Ann ?' 'Ann??' 'Ann Lee?'; do
  merge_case q "speaker 1: $q" 'speaker 2: Cy' 'speaker 3: Bob'
  check "uncertain name '$q': rc 0, as typed in the VTT, 3 of 3 named, 1 uncertain" \
    '(( rc == 0 )) && grep -qF "[$q]: one" a.mp3.vtt && [[ ! -e $D ]] && grep -q "3 of 3 speakers named, 1 uncertain$" out'
done
merge_case q2 'speaker 1: Ann?' 'speaker 2: ?' 'speaker 3: Bob'
check "uncertain + unknown: both counts in the message" '(( rc == 0 )) && grep -q "2 of 3 speakers named, 1 uncertain, 1 unknown" out'

# =N: the same as another speaker.
for ref in '=1' '= 1' '=01' '  =  1  '; do
  merge_case r1 'speaker 1: Ann' "speaker 2:$ref" 'speaker 3: Bob'
  check "same as speaker 1 ('$ref'): speakers 1 and 2 both Ann, 3 of 3 named" \
    '(( rc == 0 )) && [[ $(grep -c "^\[Ann\]: " a.mp3.vtt) == 2 ]] && grep -q "3 of 3 speakers named$" out'
done
merge_case r2 'speaker 1: =3' 'speaker 2: =1' 'speaker 3: =2'
check "a circle of 3: rc 1, names speakers.txt and the speakers" \
  '(( rc == 1 )) && grep -q "speakers.txt: speakers refer to each other in a circle: speaker 1 = speaker 3 = speaker 2 = speaker 1" err && [[ -d $D ]]'
merge_case r3 'speaker 1: Ann' 'speaker 2: =3' 'speaker 3: =1'
check "chain: 2 -> 3 -> 1 is Ann for all 3" '(( rc == 0 )) && [[ $(grep -c "^\[Ann\]: " a.mp3.vtt) == 3 ]]'
merge_case r4 'speaker 1: =4' 'speaker 2: Bob' 'speaker 3: Cy'
check "a reference to a speaker not in the file: rc 1, says so, VTT untouched" \
  '(( rc == 1 )) && grep -q "speakers.txt: speaker 1 is the same as speaker 4, which is not in the file" err && cmp -s a.mp3.vtt $D/original.vtt'
merge_case r5 'speaker 1: =1' 'speaker 2: Bob' 'speaker 3: Cy'
check "a reference to itself: rc 1" '(( rc == 1 )) && grep -q "speakers.txt: speaker 1 is the same as itself" err'
merge_case r6 'speaker 1: =2' 'speaker 2: =3' 'speaker 3: =2'
check "a cycle that does not include the start: rc 1" '(( rc == 1 )) && grep -q "in a circle: speaker 1 = speaker 2 = speaker 3 = speaker 2" err'

# The target decides: unknown, uncertain, not named yet.
merge_case r7 'speaker 1: ?' 'speaker 2: =1' 'speaker 3: Bob'
check "same as an unknown: unknown too, labels kept, 1 of 3 named, 2 unknown, rc 0" \
  '(( rc == 0 )) && grep -q "^\[SPEAKER_00\]: one" a.mp3.vtt && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt && grep -q "1 of 3 speakers named, 2 unknown" out'
merge_case r8 'speaker 1: Ann?' 'speaker 2: =1' 'speaker 3: Bob'
check "same as an uncertain: uncertain too" '(( rc == 0 )) && [[ $(grep -c "^\[Ann?\]: " a.mp3.vtt) == 2 ]] && grep -q "3 of 3 speakers named, 2 uncertain" out'
merge_case r9 'speaker 1:' 'speaker 2: =1' 'speaker 3: Bob'
check "same as a speaker not named yet: not named yet either, rc 1, directory kept" \
  '(( rc == 1 )) && [[ -d $D ]] && grep -q "speaker 1, speaker 2 have no name yet" err && grep -q "1 of 3 speakers named$" out'
print -rl -- 'speaker 1: Ann' 'speaker 2: =1' 'speaker 3: Bob' > $S
run
check "then naming the target finishes the merge" '(( rc == 0 )) && [[ ! -e $D ]]'

# A name that is only ? and spaces has an empty base: unknown, not an uncertain name.
for u in '? ?' '?? ?' '? ? ?'; do
  merge_case u 'speaker 1: Ann' "speaker 2: $u" 'speaker 3: Bob'
  check "empty base '$u': unknown, label kept, 2 of 3 named, 1 unknown" \
    '(( rc == 0 )) && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt && grep -q "2 of 3 speakers named, 1 unknown$" out'
done

# A name that starts with = must be =N or =N?. A letter right after the = gets the hint to
# drop the =; a digit first reads as a mistyped =N.
for m in '=Ann' '= Ann' '=Ann?' '=Ann Lee'; do
  merge_case m "speaker 1: $m" 'speaker 2: Ann' 'speaker 3: Bob'
  check "'$m': rc 1, says it is not =N and to write a name without =, VTT untouched, directory kept" \
    '(( rc == 1 )) && grep -qF "speakers.txt: \"$m\" is not =N; for a name, write it without =, such as Ann" err && cmp -s a.mp3.vtt $D/original.vtt && [[ -d $D ]]'
done
for m in '=' '=+1' '=-1' '= ' '=3 4' '=?' '=3?4' '=3 ? ?' '=??' '=1st' '=3rd' '=1x'; do
  merge_case m "speaker 1: $m" 'speaker 2: Ann' 'speaker 3: Bob'
  check "malformed '$m': rc 1, says it is not =N or =N?, VTT untouched, directory kept" \
    '(( rc == 1 )) && grep -q "speakers.txt: \".*\" is not =N or =N?; for the same person as speaker [N0-9]*, type =[N0-9]*, or =[N0-9]*? if unsure" err && cmp -s a.mp3.vtt $D/original.vtt && [[ -d $D ]]'
done
merge_case m2 'speaker 1: =3 4' 'speaker 2: Ann' 'speaker 3: Bob'
check "=3 4 gives the exact message" \
  'grep -qF "speakers.txt: \"=3 4\" is not =N or =N?; for the same person as speaker 3, type =3, or =3? if unsure" err'
merge_case m4 'speaker 1: =1x' 'speaker 2: Ann' 'speaker 3: Bob'
check "=1x reads as a mistyped =1" \
  'grep -qF "speakers.txt: \"=1x\" is not =N or =N?; for the same person as speaker 1, type =1, or =1? if unsure" err'
merge_case m3 'speaker 1: Ann' 'speaker 2: =Bob' 'speaker 3: Bob'
check "a bad = on a later line stops the merge before any rewrite" '(( rc == 1 )) && cmp -s a.mp3.vtt $D/original.vtt'

# =N?: probably the same person as speaker N. A real name becomes uncertain.
for ref in '=1?' '= 1 ?' '=1 ?' '=1??' '=01?' '  =  1  ?  '; do
  merge_case u1 'speaker 1: Ann' "speaker 2:$ref" 'speaker 3: Bob'
  check "probably speaker 1 ('$ref'): speaker 2 is [Ann?], speaker 1 stays [Ann], 3 of 3 named, 1 uncertain" \
    '(( rc == 0 )) && grep -qF "[Ann]: one" a.mp3.vtt && grep -qF "[Ann?]: two" a.mp3.vtt && [[ ! -e $D ]] && grep -q "3 of 3 speakers named, 1 uncertain$" out'
done
merge_case u2 'speaker 1: Ann?' 'speaker 2: =1?' 'speaker 3: Bob'
check "=N? to an uncertain name: stays Ann?, no double ?" \
  '(( rc == 0 )) && [[ $(grep -cF "[Ann?]: " a.mp3.vtt) == 2 ]] && ! grep -qF "??" a.mp3.vtt && grep -q "3 of 3 speakers named, 2 uncertain$" out'
merge_case u3 'speaker 1: ?' 'speaker 2: =1?' 'speaker 3: Bob'
check "=N? to an unknown: unknown, labels kept" \
  '(( rc == 0 )) && grep -q "^\[SPEAKER_01\]: two" a.mp3.vtt && grep -q "1 of 3 speakers named, 2 unknown$" out'
merge_case u4 'speaker 1:' 'speaker 2: =1?' 'speaker 3: Bob'
check "=N? to a speaker not named yet: not named yet, rc 1, directory kept" \
  '(( rc == 1 )) && [[ -d $D ]] && grep -q "speaker 1, speaker 2 have no name yet" err'
print -rl -- 'speaker 1: Ann' 'speaker 2: =1?' 'speaker 3: Bob' > $S
run
check "then naming the target finishes the merge, speaker 2 as Ann?" \
  '(( rc == 0 )) && [[ ! -e $D ]] && grep -qF "[Ann?]: two" a.mp3.vtt'
merge_case u5 'speaker 1: Ann' 'speaker 2: =3?' 'speaker 3: =1'
check "=N? pointing to =M resolves through: speaker 2 is Ann?, speaker 3 is Ann" \
  '(( rc == 0 )) && grep -qF "[Ann?]: two" a.mp3.vtt && grep -qF "[Ann]: three" a.mp3.vtt'
merge_case u6 'speaker 1: Ann' 'speaker 2: =3' 'speaker 3: =1?'
check "=N pointing to =M? sticks the uncertainty: speakers 2 and 3 are Ann?" \
  '(( rc == 0 )) && grep -qF "[Ann]: one" a.mp3.vtt && grep -qF "[Ann?]: two" a.mp3.vtt && grep -qF "[Ann?]: three" a.mp3.vtt && grep -q "3 of 3 speakers named, 2 uncertain$" out'
merge_case u7 'speaker 1: =4?' 'speaker 2: Bob' 'speaker 3: Cy'
check "=N? to a speaker not in the file: rc 1, says so, VTT untouched" \
  '(( rc == 1 )) && grep -q "speakers.txt: speaker 1 is the same as speaker 4, which is not in the file" err && cmp -s a.mp3.vtt $D/original.vtt'
merge_case u8 'speaker 1: =1?' 'speaker 2: Bob' 'speaker 3: Cy'
check "=N? to itself: rc 1" '(( rc == 1 )) && grep -q "speakers.txt: speaker 1 is the same as itself" err'
merge_case u9 'speaker 1: =2?' 'speaker 2: =3' 'speaker 3: =1?'
check "a circle with =N?: rc 1" '(( rc == 1 )) && grep -q "in a circle: speaker 1 = speaker 2 = speaker 3 = speaker 1" err'
merge_case u10 'speaker 1: =9999999999?' 'speaker 2: Ann' 'speaker 3: Bob'
check "=N? with more than 9 digits: too large" '(( rc == 1 )) && grep -q "has a speaker number that is too large" err'
merge_case u11 'speaker 1: Ann' 'speaker 2: Guest 2' 'speaker 3: =2?'
check "=N? to an unknown word: unknown" '(( rc == 0 )) && grep -q "^\[SPEAKER_02\]: three" a.mp3.vtt && grep -q "1 of 3 speakers named, 2 unknown$" out'

# A huge number: a clear error, no zsh warning.
merge_case big 'speaker 1: =99999999999999999999' 'speaker 2: Ann' 'speaker 3: Bob'
check "huge =N: rc 1, names speakers.txt, no zsh warning, VTT untouched" \
  '(( rc == 1 )) && grep -q "speakers.txt: \"=99999999999999999999\" has a speaker number that is too large" err && ! grep -qi truncated err && cmp -s a.mp3.vtt $D/original.vtt'
merge_case big2 'speaker 99999999999999999999: Ann' 'speaker 2: Bob'
check "huge speaker N: rc 1, names speakers.txt, no zsh warning, VTT untouched" \
  '(( rc == 1 )) && grep -q "speakers.txt: speaker number too large (at most 9 digits): speaker 99999999999999999999: Ann" err && ! grep -qi truncated err && cmp -s a.mp3.vtt $D/original.vtt'
merge_case big3 'speaker 1: =000000000000001' 'speaker 2: Ann' 'speaker 3: Bob'
check "many leading zeros are fine: =000000000000001 is speaker 1 itself" \
  '(( rc == 1 )) && grep -q "speaker 1 is the same as itself" err'

# 2 speakers where the 2nd refers to itself, and the 1st points at it: "itself", not a circle.
merge_case self 'speaker 1: =2' 'speaker 2: =2' 'speaker 3: Bob'
check "1 -> 2 and 2 -> 2: rc 1, speaker 2 is the same as itself" \
  '(( rc == 1 )) && grep -q "speakers.txt: speaker 2 is the same as itself" err && ! grep -q circle err'
