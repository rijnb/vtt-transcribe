# Voice library: pre-filled speaker names

Handover plan, written 2026-12-08 and updated 2026-12-09. All 8 build phases are done, and they are on `main`. What is left is the check on the local recordings, after build phase 7.

The goal, in the user's words: store the voiceprints of named speakers, so that for a new recording the known names are already filled in `speakers.txt`. When the user edits a name by hand, the script must notice. And 1 speaker may get 2 voiceprints, for example from an online meeting and from a live session where the microphone sounded different.

## Hard rules

- No real recording ever goes into the repo or to origin. That covers audio and video from TomTom, from the local test set and from any meeting. It also covers everything made from a recording: VTT and JSON output, clips, `speakers.txt` with names, voiceprints and similarity tables. `.gitignore` blocks these file types, but `git add -f` bypasses it, so check `git diff --cached --name-only` before every commit.
- Real recordings for testing stay in a local directory outside the repo. This plan calls that directory `$VTT_LOCAL_RECORDINGS`. Experiment output goes to a temporary directory outside the repo too.
- Repo tests use generated speech only, made with macOS `say` at run time, as `tests/e2e.zsh` does now.
- All work happens on a branch. Merge to `main` and push only when the user asks.
- Voiceprints are biometric data about colleagues. The library stays on the user's machine. Before the user runs it on other people's voices, a privacy check at TomTom may be needed.

## What exists today

The speaker flow has 2 steps. `-s extract` transcribes and writes `./X.vtt.speakers/` with clips, `speakers.txt` and `original.vtt`. `speakers.txt` starts with a header of `#` comment lines that say how to use it, followed by 1 empty `speaker N:` line per speaker. `-s merge` writes the typed names into the VTT, rebuilt from `original.vtt` each time, so a merge can be repeated and a name corrected.

`speakers.txt` follows these rules today:

- A comment is a line whose first character, after any spaces, is `#`. Merge ignores it, and a `#` inside a name is part of the name.
- A name that means "unknown for good" keeps the label in the VTT and counts as done. The words and patterns are listed under Decisions, and they live in 1 table in the script.
- A name that ends in `?`, such as `Ann?`, is uncertain. The VTT gets it as typed and the line counts as named.
- `=N` is the same person as speaker N, and `=N?` is probably the same person. Any other name that starts with `=` is an error.
- A blank name is not named yet: merge exits 1 and keeps the directory.

`-v` is short for `--voices`, and `--verbose` is the only way to ask for WhisperX's output.

The voice library works end to end, and generated speech proves it. Extract writes `voiceprints.json` and, with a library, pre-fills names as `Ann (guess 0.84)`, or `Ann|Bob (guess 0.62|0.58)` for a near tie, and writes `guesses.json`. Merge strips the marker, learns the names you kept or typed into `${XDG_CONFIG_HOME:-~/.config}/vtt-transcribe/voices.json`, and reports `Learned`, `Corrected`, `Removed from the library` and `Not kept` lines. `--voices learn|off|list|rename|forget|trim` manages it. The help and the README have a privacy section: voiceprints are biometric data, stay local, and `--voices forget` removes a person from the library only. What is not built or checked is the run on real recordings, which stays local.

`tools/voice-similarity.py` exists, with its own tests, see phase 0 below. A first phase-0 run on local recordings exists too. It stays local, and this file records nothing from it until the user's listening verdicts are in. `T` and `S` stay open until then.

WhisperX can give 1 voiceprint per speaker. This was measured on 2026-12-08 with the installed WhisperX, on a generated 2-voice clip. The flag is `--speaker_embeddings` and takes no value. With `--output_format json`, the JSON gets a top-level key `speaker_embeddings`, a map from label to a list of 256 numbers, for example `SPEAKER_00` and `SPEAKER_01`. The 2 synthetic voices had a cosine similarity of 0.246. Synthetic voices say nothing about real ones, so that number sets no threshold.

According to the pyannote code that WhisperX uses, which was read but not tested, each voiceprint is the average of the window vectors that pyannote grouped as that speaker within 1 recording. pyannote groups windows at a similarity threshold of 0.6.

## Design

### The library

The library is 1 file, `${XDG_CONFIG_HOME:-~/.config}/vtt-transcribe/voices.json`. An `XDG_CONFIG_HOME` that is not an absolute path counts as unset, as the XDG spec says. A person has a name and a list of voiceprints. Each voiceprint records its source, so that learning can be repeated without duplicates:

```json
{
  "version": 1,
  "people": [
    {
      "name": "Ann",
      "voiceprints": [
        {
          "source": {"recording": "sha256:4f1c...", "label": "SPEAKER_02"},
          "added": "2026-12-08",
          "seconds": 184.5,
          "vector": [0.047, 0.020, 0.432]
        }
      ]
    }
  ]
}
```

The `source` has no file name: the key is the recording and the label. The vector is 256 numbers, abbreviated here. The recording id is the SHA-256 of the audio file's contents. Together with the speaker label it is the source key of a voiceprint, and it does 3 jobs:

1. **A 2nd merge of 1 recording moves a voiceprint instead of adding one.** The user merges, finds that speaker 3 is Bob, not Ann, corrects the name and merges again. Merge finds the voiceprint with that source under Ann and moves it to Bob. Without the key Ann would keep a voiceprint of Bob's voice and attract wrong guesses.
2. **A renamed, moved or copied file is still the same recording.** A key based on the file path would give 1 voice 2 voiceprints after a rename.
3. **A recording is never matched against itself.** Extracted again with `--force` after it was learned, its speakers would match their own voiceprints at a score near 1.0: a confident guess that proves nothing. Matching skips every voiceprint whose source is the recording being matched.

The hash reveals nothing about the content. Its cost is 1 read of the whole file per extract: 0.1 s for 250 MB with the file in the cache (measured with hashlib in WhisperX's Python, which hashes at several GB/s on this machine). A cold read is limited by the disk, not by the hash. Cheaper keys fail: size plus modification time breaks on a copy or a re-save, and a hash of the transcript changes with every WhisperX or model change.

The key assumes that WhisperX gives a recording the same labels on every run. That is not tested. If phase 0 shows the labels can change between runs, job 1 also has to match the voiceprints themselves, not only the labels.

The script writes the library atomically: a temporary file in the same directory, then a rename. As built: `voices.json.tmp`, made new with `O_CREAT|O_EXCL|O_NOFOLLOW` after a stale one is removed, synced before the rename, mode 600, in a directory of mode 700, under an exclusive `flock` on `voices.json.lock` next to it, held from the read to the rename. The lock file stays.

### Matching

A speaker's score for a person is the highest cosine similarity between the speaker's voiceprint and any of that person's voiceprints. The highest counts, not an average. An average of a Teams voiceprint and a meeting-room voiceprint would lie between both and match neither well.

Voiceprints that come from the recording being matched don't count, see job 3 above. A speaker gets a name only when 3 conditions hold:

1. Its score is at least the threshold `T`. `T` is the lowest cosine similarity, between -1 and 1, that counts as "the same voice". A higher `T` gives fewer guesses and fewer wrong ones.
2. It spoke at least `S` seconds in this recording. `S` is the minimum amount of speech a voiceprint must rest on. A speaker with only a few seconds gets a voiceprint too noisy to match or to learn from, so below `S` it gets neither.
3. No other speaker in the same recording got that name. pyannote already decided that 2 speakers in 1 recording are different people, so names are assigned greedily from the highest score down, and each person is used at most once per recording.

If 2 people score within a small margin of each other for 1 speaker, the line stays blank. A blank line costs 1 name. A wrong guess costs a wrong transcript.

As built in `lib/voices.py` (`T`, `S` and `MARGIN` are constants at the top of the file, set by the phase 0 result): `T` = 0.6, `S` = 10 seconds, margin = 0.05. Scores are cosines rounded to 4 decimals, and a score of exactly `T` counts. The margin rule looks at the 2 best different people, also when the 2nd is below `T`, and a gap of 0.05 or less gives no guess for that speaker. So 0.62 next to 0.58 gets no name: a near tie is a coin toss, and a blank line costs less than a wrong name. Such a speaker is not just blank, see the near-tie hint below. The rule is judged for each speaker before names are given out, so a speaker that is blank by margin stays blank even when its first choice is taken by another speaker. A speaker's candidate is its best person, if that scores at least `T`. The names then go greedily from the highest score down, each person to 1 speaker. A speaker whose best person went to another speaker with a higher score gets no guess, not its 2nd best: 1 person split into 2 labels is common, and the 2nd best would name the wrong person, whom the merge would then learn. `decide()` is the pure function that holds these rules, and returns the guesses and the near ties, so build phases 4 and 5 reuse it.

**Near-tie hint.** When the margin rule blanks a speaker, its best score is at least `T` and no 3rd person is within the margin of the best, `decide()` also reports the 2 people as a tie, best first. Extract then writes both names as a hint instead of a blank line, such as `speaker 2: Ann|Bob (guess 0.62|0.58)`. The speaker takes no name in the greedy assignment, so a person in a hint stays free for another speaker. If the best is below `T`, or a 3rd person is also within the margin of the best, the line stays blank.

### Extract

`-s extract` asks WhisperX for the voiceprints too. It writes 2 extra files into `./X.vtt.speakers/`:

- `voiceprints.json`: per label, the vector and the seconds of speech. Built, see below.
- `guesses.json`: per label, the guessed name and its score. Built, see below.

`voiceprints.json` is written by `lib/voices.py` from the JSON that WhisperX writes next to the VTT (extract runs WhisperX with `--output_format all --speaker_embeddings`, and picks the 1 VTT). Format version 1, mode 600:

```json
{"version": 1,
 "recording": "sha256:4f1c...",
 "speakers": {"SPEAKER_00": {"seconds": 184.5, "vector": [0.047, 0.020, 0.432]}}}
```

`recording` is the SHA-256 of the audio file's contents, streamed. `seconds` is the sum of end minus start over the speaker's segments, and segments without a speaker or with bad times are not counted, as in `tools/voice-similarity.py`. A `vector` is 256 finite numbers with a norm above 0, as WhisperX gives them: a label without a usable vector is left out, with a warning. The file name of the audio is not stored: merge knows it from its own arguments. The file is moved into the `.speakers` directory with the clips, so a normal merge deletes it and `merge-keep-files` keeps it.

`guesses.json` is written by `lib/voices.py match VOICEPRINTS.json LIBRARY.json OUT_GUESSES.json`. The script computes the library path and passes it. Format version 1, mode 600, only labels with a guess:

```json
{"version": 1,
 "recording": "sha256:4f1c...",
 "guesses": {"SPEAKER_00": {"name": "Ann", "score": 0.84}}}
```

A speaker in a near tie has no guess but a hint, in an extra key `ties` that is only there when some speaker has one: `"ties": {"SPEAKER_01": [["Ann", 0.62], ["Bob", 0.58]]}`, the better one first. Extract removes `guesses.json` when it holds neither a guess nor a tie.

`match` reads the library and never writes to it. A missing library file is an empty library: no guesses, exit 0. A library that cannot be read, is not valid JSON, is not version 1 or has no `people` list gives 1 warning that names the file and no guesses, also with exit 0, and the file stays as it was. A voiceprint or person in an otherwise valid library that has no name, no `source.recording` or no usable 256-number vector is skipped, and 1 warning names the file and the count. `match` exits 1 and writes nothing only when its own `VOICEPRINTS` file cannot be used.

If the file cannot be written (no `speaker_embeddings` in the JSON, no usable vector, a recording that cannot be read), extract still succeeds with the VTT, the clips and `speakers.txt`, and warns that this recording has no voiceprints. Such a recording cannot be matched or learned from later.

`speakers.txt` starts with comment lines that explain how to use it, and shows each guess with a marker:

```
# Listen to the clips "speaker N, clip M.mp3" in this directory and type each
# speaker's name after the colon. Speaker N is the label SPEAKER_(N-1) in the VTT.
# A name with (guess 0.84) was filled in from earlier recordings, with its similarity score;
# listen to its clips and keep it, or type the right name over it.
# Ann|Bob (guess 0.62|0.58) means it is 1 of the 2: keep the right name, or type another.
# For a speaker you can never name, type ? (the label stays in the VTT). Words like
# unknown, speaker, guest, a number, . or - count the same. If you are unsure of a
# name, type it with a ?, such as Ann?. For the same person as speaker N, type =N, or =N? if unsure.
# Then run: vtt-transcribe.sh -s merge -i meeting.mp3
# Lines whose first character, after any spaces, is # are comments and are ignored.
speaker 1: Ann (guess 0.84)
speaker 2: Cy|Di (guess 0.62|0.58)
speaker 3: Bob (guess 0.79)
speaker 4:
```

The 2 explanation lines about `(guess ...)` are only there when the file has a guess, and the line about `Ann|Bob` only when it has a hint. Without a library the header is the plain one. A name with a `|` is a choice between candidates, not a name, so a real name must not contain `|`. Merge counts such a line as not named yet, also with a `?` after it, such as `Cy|Di?`: it says `speaker 2 has 2 candidates (Cy|Di); keep 1 name and merge again`, exits 1 and keeps the directory, like a blank line. It is never written into the VTT and never learned. A `=N` that points at such a line is a choice too. After the user types 1 name over it, the usual rules apply.

A comment is a whole line whose first character, after any spaces, is `#`. A `#` inside a name is part of the name, so `speaker 2: Team #2` keeps its name. The user may add comment lines anywhere, and merge ignores them. This works without the voice library too, so it can be built first.

Every speaker still gets its clips, guessed or not, so checking a guess means listening to a clip, not typing a name.

### Merge, and noticing edits

Merge reads `Ann (guess 0.84)` as the name "Ann". It compares the final names with `guesses.json` and updates the library:

| The user | Merge stores |
|---|---|
| Left a guess as it was | A confirmation. This voiceprint is added to that person. |
| Replaced a guess with another name | A correction. The voiceprint goes to the new name, and merge prints "speaker 3: guessed Ann, named Bob". |
| Filled a blank line with a known name | A new voiceprint for that person. This is how a person gets a 2nd voiceprint, for example online and live. |
| Filled a blank line with a new name | A new person. |
| Typed an unknown name, such as `?` | Nothing is learned. The label stays in the VTT and the line counts as done. |
| Typed an uncertain name, such as `Ann?` | Nothing is learned. The VTT gets `Ann?` and the line counts as named. |
| Typed `=3` | Speaker 3's outcome applies to this speaker too. When speaker 3 is learned as a person, both labels' voiceprints go to that person: this is how 1 person split into several labels is joined. |
| Typed `=3?` | Probably the same person as speaker 3. A real name there, such as `Ann`, becomes the uncertain name `Ann?` here. Unknown stays unknown, and not named yet stays not named yet. Nothing is learned for this speaker. |
| Typed `=Ann` or any other name that starts with `=` and is not `=N` or `=N?` | An error that names `speakers.txt`. Write a name without the `=`. |
| Left a line blank, or left a hint such as `Ann|Bob` | Nothing. Merge then exits 1 and keeps the directory, because the speaker is not named yet. |

The library keys each voiceprint by its source, the recording and the label. A later merge of the same recording therefore moves a voiceprint to its new owner instead of adding a 2nd one, and running merge twice leaves the same library as running it once. A merge learns only from speakers with at least `S` seconds of speech.

Hand edits to the VTT itself are not noticed. Only `speakers.txt` counts, which matches the existing rule to edit the VTT by hand only once naming is done.

As built in build phase 5. Merge writes 1 line per speaker that has a line and a label to a file in its work directory: the label, the state (`named`, `uncertain`, `unknown`, `blank` or `choice`) and the name as resolved, so `=N` already has its target's name and `=N?` is `uncertain`. It then runs `lib/voices.py learn VOICEPRINTS.json GUESSES.json STATES.tsv LIBRARY.json` with WhisperX's Python, right after it writes the VTT, so also before a merge that exits 1. `learn()` is the pure rule, from the library, the recording and the states to the new library:

- Every voiceprint whose `source.recording` is this recording leaves the library. Then each `named` speaker with at least `S` seconds gets 1 voiceprint under its name, matched exactly, case included. A new name is a new person at the end of the list.
- A voiceprint that stays with the same person, same recording and label, keeps its place and its `added` date, and only its seconds and vector are refreshed. So the same merge twice gives a byte-identical library, also on another day and after merges of other recordings.
- A person that lost its last voiceprint this way is removed. A person or voiceprint entry the script cannot read is kept as it is, and does not count toward the cap.
- The cap of 10 applies to each person that gained a voiceprint. The voiceprints of other recordings go first: the oldest by `added`, on the same date the earlier one in the list. The voiceprints of this recording, which the merge just named, go last: the fewest seconds first, then the highest label. Their `added` dates play no part, as they depend on earlier merges: a rule on dates kept other labels on each merge of a recording with more than 10 labels of 1 person, so the same merge twice changed the library.
- The file is written only when the library changes. With no library and nothing to learn, nothing is made, the directory neither.

The report on stdout is `Learned: 2 voices (Ann, Bob)`, with each name once and counting only the voiceprints the library holds, `Not kept: 2 voices (Ann), as a person keeps at most 10` for learned speakers that the cap left out, `Corrected: speaker 3 was guessed Ann, named Bob`, and `Removed from the library: speaker 2 (Bob)`, the last 2 joined with `; ` for more. A correction is a learned speaker whose name differs from its guess in `guesses.json`. A tie in `ties` is not a guess, so resolving it is not a correction. A removal is a voiceprint of this recording that the library had and that no name keeps now, under the person it had. The report is printed only when the library changed: the same merge twice prints no learning line the 2nd time.

A library that cannot be read or is not version 1, a library path that is a directory, and a broken symlink give the warning `voices: nothing learned: cannot use the voice library <path>: <why>`, and the file stays as it was. A library path that is a live symlink is resolved first, so the file it points to is written and locked, with `.tmp` and `.lock` next to it, and the link stays a link. The mode 700 goes to the directory that holds the link; the directory it points into is the user's choice and keeps its mode. At extract, a broken symlink is a warning and no guesses. Without WhisperX's Python (none, a launcher without a Python, or Python below 3.11), merge works as before and warns `voices: nothing learned, as learning needs WhisperX's Python: <why>`. The script's `find_py` finds that Python for both transcribing and learning. A `.speakers` directory without `voiceprints.json` learns nothing, without a warning. `voices.py` turns INT, TERM and HUP into an exit through its `finally` clauses, which remove the temporary file, so a signal leaves the old library or the new one.

### Managing the library

The option is `--voices MODE`, with `-v MODE` as its short form:

| Command | Effect |
|---|---|
| `--voices learn` | The default. Extract pre-fills names from the library, and merge learns from the result. |
| `--voices off` | Neither: extract writes blank names and no voiceprints, and merge leaves the library alone. |
| `--voices list` | Lists each person with the number of voiceprints and the date of the newest. |
| `--voices rename OLD NEW` | Renames a person. If NEW exists, OLD's voiceprints join NEW's. |
| `--voices forget REGEX` | Removes every person whose whole name matches the Python regular expression, case counting, and prints each removed name. The regex must match the whole name, so `Ann` removes Ann but not Joanne, and `'Ann.*'` removes both Ann and Anna. A regex that matches nobody is an error. |
| `--voices trim` | Keeps only the newest voiceprint of each person, by `added`, and of 2 on the same day the later in the list. |

`learn` and `off` go with `-s extract` and `-s merge`. `list`, `rename`, `forget` and `trim` are commands of their own, so they take no `-i` and no transcription options.

As built in build phase 6. `learn` and `off` are accepted in every mode and change nothing without `-s`; a batch passes them on to the run of each file. `off` in extract asks WhisperX for the VTT alone, without `--speaker_embeddings` and JSON, and writes neither `voiceprints.json` nor `guesses.json`, so a later merge, also one with `learn`, has nothing of that recording to learn. In merge it skips `learn` before it looks for WhisperX's Python, so such a merge needs no WhisperX. The 4 commands are dispatched right after the arguments are read, before any check of input files or tools. With `-i`, `-s`, `--set-date` or a transcription option they are an error that names what they do not take. They run `lib/voices.py list|rename|forget|trim ... LIBRARY` with WhisperX's Python, and without `whisperx` they print the missing-tools report. `--voices=MODE`, `-vMODE`, a 2nd `--voices` with another mode and an abbreviation such as `--voi` are refused like the other options of the script.

`rename`, `forget` and `trim` write through `update_library()`, the same helper that `learn` uses: the lock, the symlink rule, the atomic write and "write only when it changes". It runs a pure function from the library to the new library and the report, and a missing library is an empty one that is never made unless the change adds something. The script checks NEW against the name rules of `speakers.txt` before it starts Python: not empty, no spaces around it, no control character, no `=` at the start, no `|`, no `(guess N.NN)` marker, and not an unknown or uncertain name. A rename into an existing person puts NEW's voiceprints first, then OLD's, in NEW's place, and caps them with the rule for other recordings. `rename` of a name that is not there, a `forget` that matches nobody or is not a valid regex, and a library that cannot be used exit 1 with the reason and leave the file as it was. The report lines are `Ann: 2 voiceprints, newest added 2026-12-08`, `The voice library is empty: <path>`, `Renamed: Ann to Bob, who has 5 voiceprints now`, `Not kept: 2 voiceprints, the oldest, as a person keeps at most 10`, `Forgot: Ann (2 voiceprints)`, `Trimmed: 3 voiceprints removed; each person keeps only the newest` and `Nothing to trim: nobody has more than 1 voiceprint`.

A person keeps at most 10 voiceprints. When merge adds an 11th, it drops the oldest by `added` date of another recording, as "As built" under "Merge, and noticing edits" says. A voiceprint that merge moves to another person, as in job 1 above, counts toward its new owner.

## Decisions

Taken on 2026-12-09:

- `--voices` with short form `-v`, and the modes in the table above. Since build phase 6 `-v` is short for `--voices`. Only `--verbose` means verbose.
- Pre-filling and learning are on by default, as `--voices learn`. `--voices off` turns both off.
- `-s merge-keep-files` is `-s merge` and keeps the `.speakers` directory. It learns the same way.
- At most 10 voiceprints per person, the oldest dropped first. `--voices trim` keeps only the newest per person.
- `--voices forget` takes a regular expression that must match the whole name. Changed on 2026-12-09 from an extended regular expression to a Python one, as `re.fullmatch` in `lib/voices.py` runs it, with case counting as it does for names everywhere else.
- `speakers.txt` allows `#` comment lines, and extract writes an explanation at the top.
- A name that means "unknown for good" keeps the `[SPEAKER_NN]` label in the VTT, counts as done, and is never learned. A blank name means "not named yet": merge keeps the directory and exits 1. The unknown names are `?`, `unknown`, a name of only digits, `.`, `..`, `...`, `-`, `speaker` and `person`, matched in any case against the whole name after trimming spaces, so `Unknown Soldier` and `Ann 2` are real names. They live in 1 table in the script. Merge prints "2 of 3 speakers named, 1 unknown". A merge with no `.speakers` directory exits 0. It prints "Nothing to merge: there is no <dir>; N speakers have no name in <vtt>" when labels remain, and "Already merged: <vtt>" only when none remain.
- More unknown names, in the same table: each unknown word (`unknown`, `speaker`, `person`, `guest`, `n/a`, `none`, `nobody`, `anonymous`, `anon`, `unk`, `tbd`, `someone` and the Dutch `onbekend`, `spreker`, `persoon`, `niemand`; not `na`, `x` or `gast`, which are also real names), alone or followed by a number; a raw label such as `SPEAKER_01`; a run of only `?`, `.` or `-`; and digits only. They replace the shorter list in the previous decision.
- An uncertain name is a real name followed by `?`, such as `Ann?` or `Ann ?`. The VTT gets it as typed, the line counts as named and merge counts it as uncertain, and the library never learns it. A name that is only `?`s, or an unknown word followed by `?`, is unknown.
- `speaker 7: =3` (or `= 3`) means speaker 7 is the same as speaker 3. Chains resolve. A reference to a speaker not in the file, to itself, or in a circle is an error that names `speakers.txt`. A `=N` line counts like its target. In the library, both labels' voiceprints go to the same person.
- `speaker 7: =3?` means probably the same person as speaker 3 (`=3 ?` and `=3??` work too). Speaker 3 resolves as for `=3`, and then a real name `Ann` becomes the uncertain name `Ann?`, written to the VTT as `[Ann?]` and counted as named and uncertain. An uncertain `Ann?` stays `Ann?`, unknown stays unknown, and not named yet stays not named yet. In a chain, the uncertainty sticks once any link is `=N?`. A missing target, a reference to itself and a circle are errors, as for `=N`. The library never learns a line that is uncertain this way.
- Every name that starts with `=` must be `=N` or `=N?`, with N at most 9 digits. Anything else (`=Ann`, `= Ann`, `=1st`, `=`, `=1x`, `=+1`, `=-1`) is an error that names `speakers.txt`, before the VTT is rewritten. This replaces the earlier rule that `=Ann` is a real name and that `=3?` is an error.
- The Python code lives in `lib/`, next to the script, and installing means cloning the repository and linking `vtt-transcribe.sh` into a directory on `PATH`. The script is no longer a single file: it finds `lib/` through `${0:A}`, which resolves the link. The first file is `lib/whisperx_run.py`, the old embedded WhisperX wrapper. The library code goes into `lib/` as well, for example `lib/voices.py`, and runs with WhisperX's Python, as the wrapper does.

## Open decisions

- None. Phase 0 set `T` = 0.6 and `S` = 10 seconds on 2026-12-09, see its result below.

## Phase 0: test the idea on local recordings

Do this before writing any script code. If the numbers don't separate, the design changes, and the build is wasted.

1. The user picks 2 to 4 recordings in `$VTT_LOCAL_RECORDINGS` with partly the same people. Ideally 1 is an online meeting and 1 a live session.
2. Run WhisperX directly per recording into a temporary directory outside the repo, with `--diarize --speaker_embeddings --output_format json`. Also run `vtt-transcribe.sh -s extract`, from inside that temporary directory, for the clips. Run 1 recording twice and check that it gets the same labels and near-identical voiceprints both times, since the source key depends on that.
3. A small tool, `tools/voice-similarity.py`, reads the JSON files and prints a table of all cross-recording speaker pairs with their cosine similarity, plus the scores of all same-recording pairs. The tool may be committed. Its input and output stay local.
   Run it with WhisperX's Python, which has numpy: `"$(head -n 1 "$(command -v whisperx)" | sed 's/^#!//')" tools/voice-similarity.py a.json b.json ...`, 1 JSON per recording. The report has 5 parts. Recordings lists each input as `r1`, `r2` and so on with the file name as you gave it, so the report holds real file names and never goes into the repo. Speakers lists each speaker with its seconds of speech. Then come the cross-recording pairs from high to low, the same-recording pairs, and a 1-line summary. `--min-seconds S` leaves short speakers out of the pairs, and `--tsv` prints rows for later analysis. It reads only the files you give it and writes only to the terminal, so redirect the output to the temporary directory, never into the repo.
   Checked on generated speech only (2 `say` voices, 2 recordings of about 30 s): the same voice across recordings scored 0.96, different voices 0.16, and running 1 recording twice gave the same labels and identical voiceprints. That says the tool works, not what real voices do.
4. The user listens to clips and marks which cross-recording pairs are the same person.
5. Compare 3 groups of scores:
   - Same-recording pairs, which are different people by definition.
   - Cross-recording pairs that the user marked as the same person.
   - Same-person pairs across online and live, if the set has them.

Decision: if the lowest same-person score sits clearly above the highest different-person score, set `T` in that gap and build. If the ranges overlap, pre-filling would mostly guess wrong or stay blank. Then fall back to matching within 1 meeting only, or stop. That fallback compares the voiceprints of the recordings of 1 meeting with each other, without a library. The meeting gets 1 shared `speakers.txt` with every voice once, and nothing is remembered between meetings. A strict threshold matters less there, because a wrong grouping shows up when the 2 clips of 1 speaker come from different recordings.

Record the result in this file as numbers and counts only, without names or file names.

### Result, 2026-12-09

Go: the scores separate, and the build continues with `T` = 0.6 and `S` = 10 seconds.

The set was 3 local recordings, 2 of them from the same day, with partly the same people: 13 minutes, 59 minutes and 4 hours 18 minutes of audio. WhisperX ran with `--model tiny` on the Apple GPU. Speaker separation gave 7, 15 and 10 labels. With `--min-seconds 10`, 279 cross-recording pairs remained.

| Group of scores | Pairs | Scores |
|---|---|---|
| Cross-recording, same person by listening | 18 in 10 groups | 0.729 to 0.983 |
| Highest cross-recording pair below those | 1 | 0.492, "mixed" by listening |
| Cross-recording, different person by listening | 1 | 0.424 |
| Same-recording pairs | 156 | at most 0.442 |

- All 18 pairs above the gap were the same person, so there was no false merge. In groups of 3, the 3 pairwise scores agreed.
- The lowest same-person scores, 0.729 and 0.739, all involve the recording from the other day. A change of day or room lowers the score by about 0.2, so a person gets a 2nd voiceprint rather than a wrong name.
- `T` = 0.6 sits in the gap between 0.492 and 0.729, with a margin of more than 0.1 on both sides.
- The 2 speakers with less than 10 seconds of speech scored at most 0.368 against anyone, so below `S` they would get a blank line, not a wrong name. Whether short voiceprints can match at all is not shown by 2 speakers.
- Same-recording pairs are not always different people. The "mixed" pair suggests speaker separation split 1 person into 2 labels within 1 recording. That costs 1 extra name, as the plan expects.
- This is 1 small set: 3 recordings, 1 recorder, 18 confirmed pairs. Repeat the check when a new kind of recording comes in, such as an online meeting, and move `T` if the gap closes.

Found while listening: 1 clip of a confirmed speaker held several voices. Clips are cut from cue times, and speaker separation labels a cue by its main speaker, so a long cue can include other voices. This does not affect the voiceprints. It may be worth cutting clips from speaker-separation segments later.

## Build phases

Each phase ends with its tests green on the branch and a commit. The test suite is `zsh -f tests/run.zsh`.

1. **Done: comments in `speakers.txt`, and `-v` freed up.** This phase needed no voice library. Extract writes the comment header, and merge skips comment lines. `-v` is refused: `--verbose` stays. Tests: a header round trip, comments between speaker lines, a `#` inside a name, and `-v` no longer turning on verbose output.
2. **Done: voiceprints in extract.** In `-s extract`, ask WhisperX for `--speaker_embeddings` and JSON output next to the VTT. Write `voiceprints.json` into the `.speakers` directory. Tests: the stub `python` in `tests/bin/default/` writes a JSON with fixed synthetic vectors.
3. **Done: library and matching.** `lib/voices.py match`, tests in `tests/voices-match.zsh`. Planned as: a Python part in `lib/` (for example `lib/voices.py`), run by WhisperX's own Python as `lib/whisperx_run.py` is, with numpy, reads the library and the voiceprints and writes `guesses.json`. Tests: synthetic vectors for the same-recording rule, the margin rule, the `S` minimum, and the best-of-several-voiceprints rule.
4. **Done: pre-filled `speakers.txt`.** Extract runs `match` and writes the guesses with their marker, and the near-tie hint `Ann|Bob (guess 0.62|0.58)`. Merge strips the marker and counts a name with a `|` as not named yet. Tests in `tests/prefill.zsh` and `tests/voices-match.zsh`.
5. **Done: learning in merge.** Merge compares with `guesses.json` and updates the library atomically and idempotently, with the cap of 10. Tests in `tests/learn.zsh`: every row of the merge table above, a 2nd merge with a corrected name, the same merge twice, the cap, 2 merges at once, a merge interrupted by a signal, an unreadable library and no WhisperX.
6. **Done: library management.** `--voices learn`, `off`, `list`, `rename`, `forget` and `trim`, see "As built in build phase 6" above. `rename` into an existing person applies the cap of 10 too. Tests in `tests/manage.zsh`: each command and its errors, `off` in extract and merge, a `forget` regex that matches part of a name only and one that matches nobody, the name rules for NEW, 2 commands at once under the lock, and a symlinked library. The `-v` forms are in `tests/own-options.zsh`.
7. **Done: end to end with generated speech.** `tests/e2e.zsh` makes 2 recordings with `say`, the same 2 voices (Samantha and Daniel) in a different order and with other sentences, each voice speaking about 20 s. Extract, name and merge the 1st: `Learned: 2 voices`, and `--voices list` shows both with 1 voiceprint. Extract the 2nd: both names are pre-filled on the right voices, proved by the words of each voice's sentences in that speaker's cues. On 2026-12-09 the scores were 0.98 and 0.97. Merges as extracted give each person 2 voiceprints, a 2nd merge leaves the library byte-identical, and `--voices off` gives blank names, no `guesses.json` and no `voiceprints.json`. The round trip has its own `XDG_CONFIG_HOME`, and the test checks that `~/.config/vtt-transcribe` did not change. The whole e2e takes about 85 s with `--model tiny` for the round trip.
8. **Done: help and README.** The privacy note is in both: where voiceprints are, their modes, how to forget a person, and what still holds them after `--voices forget` (`.speakers` directories not merged or kept, the temporary directory of a failed run, VTTs and audio). The README has a section "Privacy of voiceprints", and the help has a paragraph with the same facts. `--voices off`, the guess marker, the tie hint, the learning report lines, the library location with `XDG_CONFIG_HOME` as an absolute path only, and deleting `voices.json` to start over were there from build phases 4 to 6 and were checked against the code.

After build phase 7, repeat phase 0 with the real flow on the local recordings: the user checks that the guesses on a recording not yet seen are right. That check stays local.

## Risks

- **An accepted wrong guess.** The user leaves a wrong pre-filled name, and merge learns it. Defenses: a strict `T`, the margin rule, clips for every speaker, and the visible `guess` marker. The correction row in the merge table repairs the library after the fact.
- **Short speakers.** A few seconds of speech gives a weak voiceprint. The `S` minimum keeps it out of matching and learning.
- **Voice changes.** A cold, another room or another microphone lowers the score. That gives a blank line, not a wrong name, and the next merge adds a new voiceprint.
- **WhisperX changes.** The JSON key and the vector size come from the current WhisperX. An upgrade can change them. Check the key and the vector length on read, and fail with a clear message.

## Picking this up

1. `git switch main` and read this file.
2. Check `zsh -f tests/run.zsh`. It must pass before any change.
3. Ask the user for `$VTT_LOCAL_RECORDINGS`, and start phase 0.
4. Before each commit, check that `git diff --cached --name-only` lists no recording or anything made from one.
