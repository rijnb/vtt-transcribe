# vtt-transcribe

`vtt-transcribe.sh` turns an audio or video recording into a WebVTT transcript with timestamps and speaker labels. It runs [WhisperX](https://github.com/m-bain/whisperX) on macOS and shows progress lines, 1 per step. A second pass replaces the speaker labels with real names.

For `meeting.mp3` it writes `./meeting.mp3.vtt` in the current directory, and `./meeting.mp3.vtt.speakers/` with clips of each speaker for [naming the speakers](#name-the-speakers). With `-d relative` the cue times count from 00:00:

```
WEBVTT

00:00.000 --> 00:04.120
[SPEAKER_00]: Good morning, shall we start with the budget?

00:04.480 --> 00:07.950
[SPEAKER_01]: Sure. I sent the numbers last night.
```

By default the cue times are clock times from when the recording started. For a recording that started at 14:30 on 2026-12-08, and after you name the speakers, the same file reads:

```
WEBVTT - 2026-12-08

14:30:00.000 --> 14:30:04.120
[Anna]: Good morning, shall we start with the budget?

14:30:04.480 --> 14:30:07.950
[Pieter]: Sure. I sent the numbers last night.
```

## Requirements

- macOS and zsh.
- WhisperX on Python 3.11 or later, installed with `uv tool install --python 3.12 whisperx`. WhisperX itself installs on Python 3.10, which the script refuses: it says so and how to reinstall.
- `HF_TOKEN` in the environment for speaker separation. Use a read token of a Hugging Face account that accepted the conditions of [pyannote/speaker-diarization-community-1](https://huggingface.co/pyannote/speaker-diarization-community-1), or of the model you give with `--diarize_model`. The script checks on huggingface.co that the token has access to that model before it transcribes anything, and stops if it has none. Without a connection, or with `HF_HUB_OFFLINE=1`, it warns and goes on with the models in the cache. A `--diarize_model` that is a local path needs no access check. The script refuses a model that runs on pyannoteAI's servers, because that uploads the audio, and it turns off pyannote's usage reports. With `--no-diarize` you need no token.
- `ffmpeg` on `PATH`, installed with `brew install ffmpeg`. WhisperX decodes audio with it, an extract cuts the clips with it, and `-d auto` reads the recording time with its `ffprobe`.

If something is missing, the script prints everything that is missing, each with how to install it, and exits 1 before it transcribes. Without `uv` it tells you to install `uv` first (`brew install uv`, or see its [installation guide](https://docs.astral.sh/uv/getting-started/installation/)). A merge (`-s merge`, `-s merge-keep-files`) and `--set-date` need none of these. A merge learns voices with WhisperX's Python, and warns when it cannot, and the `--voices` commands need that Python.

## Install

Clone the repository and link `vtt-transcribe.sh` into a directory on your `PATH`:

```sh
git clone https://github.com/rijnb/vtt-transcribe.git
ln -s "$PWD/vtt-transcribe/vtt-transcribe.sh" ~/bin/vtt-transcribe.sh
```

Link the script, do not copy it. The script finds the `lib/` directory next to its real file, through the link, and `lib/` holds its Python code. A copy of the script alone stops with a message that says so. The `tests/` directory is for developing the script and is not needed to run it.

## Usage

```
vtt-transcribe.sh [-s extract|none] [options] -i FILE... [whisperx options...]
vtt-transcribe.sh -s merge|merge-keep-files -i FILE...
vtt-transcribe.sh --set-date WHEN -i FILE...
vtt-transcribe.sh --voices list|trim|rename OLD NEW|forget REGEX
```

The options and `-i FILE...` can come in any order. A FILE is any audio or video file that WhisperX reads, such as mp3, m4a, wav, or mp4. Every argument that is not an option or the value of one is an error: input files always follow `-i`.

| Option | Effect |
|---|---|
| `-i FILE...`, `--input FILE...` | The files to transcribe. It takes every argument up to the next one that starts with `-`, so `-i *.mp3` works, and you can give it more than once. A file name that starts with `-` is given as `./-name`. |
| `--no-diarize` | Skip speaker separation. No `HF_TOKEN` needed. |
| `-d WHEN`, `--date WHEN` | Write cue times as clock times from `WHEN` instead of from 00:00. `WHEN` is `"[YYYY-MM-DD] HH:MM:SS"`, `auto` for when the recording started, or `relative` (or `none`) for times from 00:00. `auto` is the default. It takes the `creation_time` tag of an m4a, mp4 or mov file, read with `ffprobe`, in local time. Without the tag it takes the file's birth time, but only if that is not later than its modification time. A copy or a download without the tag has the time it was copied as its birth time, so give `-d` for one. If neither can be used, the default `auto` warns and uses `relative`, and an explicit `-d auto` is an error. A date also goes into the header line as `WEBVTT - YYYY-MM-DD`. A day the calendar does not have, such as `2024-02-30`, is an error. |
| `--set-date WHEN` | Doesn't transcribe: moves every cue of a VTT that is already written by the same amount, so that the first cue is at `WHEN`. Use it when `-d auto` picked the wrong start, or when you forgot `-d`. `WHEN` is `"[YYYY-MM-DD] HH:MM:SS"` or `relative`, which puts the first cue at 00:00:00.000. `auto` is an error. `WHEN` is the time of the first cue, which is the first speech and usually a few seconds after the recording starts, not the start of the recording. A date goes into the header line as `WEBVTT - YYYY-MM-DD`, `relative` makes it `WEBVTT`, and a `WHEN` without a date keeps it. The script moves `original.vtt` in the `.speakers` directory too, so a later merge keeps the new times. Hours go on past 24. A cue that would start before 00:00:00.000 is an error, and nothing is written. The FILE is the audio file, which may be gone by now, the `.vtt`, or the `.speakers` directory. It needs no `whisperx`, `ffmpeg` or `HF_TOKEN`, takes no transcription options, and excludes `-s` and `-d`. |
| `--verbose` | Show the WhisperX output instead of the progress lines. This replaces WhisperX's own `--verbose`. `-v` is short for `--voices`, not for `--verbose`. |
| `--cpu`, `--gpu` | Force the CPU or the GPU for everything WhisperX runs: the transcription, the alignment, and the speaker separation. They exclude each other. Without either, the script uses the GPU when WhisperX supports it (NVIDIA CUDA, or the Apple GPU), and the CPU otherwise. `--gpu` on a machine without a supported GPU is an error. Only one run at a time uses the GPU: a second run says it is waiting and starts when the first is done, as two at once can hang the Apple GPU and log you out. With `--cpu`, runs don't wait. |
| `--force` | Overwrite `./<FILE name>.vtt` and remove `./<FILE name>.vtt.speakers/`, but only once the new VTT is written. Without it the script stops before it transcribes if either exists. |
| `-s MODE`, `--speakers MODE` | Put names on the speakers, in 2 steps. `extract`, the default when transcribing, also writes `./<FILE name>.vtt.speakers/` with clips of each speaker, a `speakers.txt` to fill in, `original.vtt`, a copy of the VTT, and, unless `--voices off`, `voiceprints.json`, the speakers' voiceprints (biometric data, which stay local). It needs `ffmpeg` and speaker separation, so without `-s`, `--no-diarize` transcribes as `none` does. `none` only transcribes: it writes the VTT and no `.speakers` directory. `merge` doesn't transcribe: it writes the VTT again from `original.vtt`, with the names in `speakers.txt` on the labels, teaches the [voice library](#the-voice-library) the named voices, and then deletes the `.speakers` directory. `merge-keep-files` does the same but keeps the directory. For a merge, the FILE is the audio file, which may be gone by now, the `.vtt`, or the `.speakers` directory. |
| `-v MODE`, `--voices MODE` | What to do with the [voice library](#the-voice-library). `learn`, the default, lets extract fill in the names it recognizes and lets merge learn the names you typed. `off` does neither: extract leaves every name blank and writes no `voiceprints.json` and no `guesses.json`, so no later merge can learn that recording, and merge leaves the library alone. Without an extract, `learn` and `off` change nothing. `list`, `rename OLD NEW`, `forget REGEX` and `trim` are commands of their own, see [Managing the voice library](#managing-the-voice-library). |
| `-h`, `--help` | Show the help. |

Everything else goes to WhisperX. An option you give to WhisperX takes the next argument as its value, except `--no_align`, `--return_char_alignments`, `--speaker_embeddings`, and `--suppress_numerals`, which take none. That is how the script tells a value from a stray file name.

The defaults are model `large-v3`, automatic language detection, and the GPU with `float16` when WhisperX supports it, otherwise the CPU with `int8`. The progress output names the device it chose. On an Intel Mac that is the CPU, even if the Mac has a GPU: CTranslate2, which does the transcription, is built without support for it there. On the Apple GPU, an operation that it lacks falls back to the CPU instead of failing. On one Apple Silicon Mac, `large-v3` took 22 seconds on the GPU and 72 seconds on the CPU for 30 seconds of speech.

### Transcribe

One file:

```sh
vtt-transcribe.sh -i meeting.mp3
```

That also writes the `.speakers` directory for [naming the speakers](#name-the-speakers), and says what to do next. For the VTT alone:

```sh
vtt-transcribe.sh -s none -i meeting.mp3
```

A directory of files, with relative cue times instead of clock times:

```sh
vtt-transcribe.sh -i *.mp3 -d relative
```

With more than 1 file, the script does each file in turn and prints `[2/5] file.mp3` before each one. A failed file does not stop the rest. At the end the script lists the failed files and exits 1. 2 files of the same name, such as `a/x.mp3` and `b/x.mp3`, are an error, as both would write `./x.mp3.vtt`. Names that differ only in case, such as `x.mp3` and `X.mp3`, count as the same, as the Mac file system ignores case.

The script does not overwrite earlier results. If `./meeting.mp3.vtt` or `./meeting.mp3.vtt.speakers/` exists, it stops at once, before it checks the tools and the token. With more than 1 file, it checks every file first and transcribes none if 1 of them has an earlier result. The VTT may hold names, and an old `.speakers` directory would put its names on the new labels. A `.speakers` directory may also hold names you typed and did not merge yet, so for one the script says to merge it first with `-s merge -i FILE`. Give `--force` to overwrite the VTT and remove the directory. The directory stays as long as the old VTT does: the script removes it once it wrote the new VTT. If the run fails or is stopped before that, both are left as they were.

Ctrl-C stops WhisperX and the whole run at once and exits 130. A `kill` does the same and exits 143. A run that is waiting for the GPU stops the same way, and its WhisperX never starts. After a `kill -9`, which no script can catch, WhisperX notices within a second that the script has gone and ends too, even while it still loads its models. With more than 1 file, a `kill -9` of the script that started the batch also ends the run of the current file within a second, and the next files do not start.

### Name the speakers

1. Transcribe, which also cuts the clips:

   ```sh
   vtt-transcribe.sh -i meeting.mp3
   ```

   The script writes `./meeting.mp3.vtt.speakers/` with up to 2 clips of each speaker, such as `speaker 1, clip 1.mp3`. Each clip lasts 1 to 10 seconds. Speaker N is the label `SPEAKER_(N-1)` in the VTT. The directory also holds `original.vtt`, the VTT before any names, and `voiceprints.json`, 1 voiceprint (256 numbers) and the seconds of speech of each speaker, with the SHA-256 of the audio file. The voiceprints are biometric data about the people in the recording. They stay on your machine, in this directory, and a merge deletes them with it, unless you use `-s merge-keep-files`. Do not share or commit the file. If WhisperX gives no usable voiceprint, the script warns and the VTT, the clips and `speakers.txt` are there anyway. With `--voices off`, extract does not ask WhisperX for voiceprints and writes no `voiceprints.json`. It then prints how many different voices it found and how many of them the [voice library](#the-voice-library) recognized and filled in, such as `Voices: 3 different, 2 recognized from the voice library and filled in (Ann, Bob), 1 to name.`

2. Listen to the clips. Type each name after its colon in `speakers.txt`:

   ```
   # Listen to the clips "speaker N, clip M.mp3" in this directory and type each
   # speaker's name after the colon. Speaker N is the label SPEAKER_(N-1) in the VTT.
   # For a speaker you can never name, type ? (the label stays in the VTT). Words like
   # unknown, speaker, guest, a number, . or - count the same. If you are unsure of a
   # name, type it with a ?, such as Ann?. For the same person as speaker N, type =N, or =N? if unsure.
   # Then run: vtt-transcribe.sh -s merge -i meeting.mp3
   # Lines whose first character, after any spaces, is # are comments and are ignored.
   speaker 1: Anna
   speaker 2: Pieter
   ```

   The lines at the top are comments that extract writes. A comment is a line whose first character, after any spaces, is `#`. The merge ignores comments, and you can add your own anywhere. A `#` inside a name is part of the name, so `speaker 2: Team #2` keeps its name. The merge reads the file with Windows line ends or with a UTF-8 byte order mark, as some editors save it, too.

   If you have a voice library, `${XDG_CONFIG_HOME:-~/.config}/vtt-transcribe/voices.json`, extract fills in the names it recognizes from earlier recordings, and shows the similarity score as a marker:

   ```
   speaker 1: Anna (guess 0.84)
   speaker 2:
   ```

   A guessed name is a suggestion. Listen to its clips, then keep it or type the right name over it. A header line explains the marker. Every speaker still gets its clips. The names come from the library on your machine, which extract only reads, and `guesses.json` in the directory records them. A name goes to at most 1 speaker: when 2 speakers sound most like Anna, the closer one gets her name and the other stays blank. The merge reads a trailing `(guess N.NN)`, with any spaces before it, as the marker and leaves it out of the name: `Anna (guess 0.84)` is the name `Anna`, and `Anna? (guess 0.84)` is the uncertain name `Anna?`. Anything else in parentheses stays in the name, such as `Anna (HR)` or `Anna (guess)`. When 2 people are about as likely, with scores within 0.05 and the best at least 0.6, the line holds both names and both scores, the better one first:

   ```
   speaker 2: Anna|Pieter (guess 0.62|0.58)
   ```

   A name with a `|` is a choice, not a name. Keep 1 name and type it over the line. The merge treats a line that still has a `|`, even `Anna|Pieter?`, as not named yet: it says `speaker 2 has 2 candidates (Anna|Pieter); keep 1 name and merge again`, exits 1 and keeps the directory. It never writes such a line into the VTT. So a real name must not contain `|`. If a third person is also within 0.05 of the best, or the best is below 0.6, the line stays blank. Without a library, or without a speaker the library knows, every name is blank. If the library cannot be read, extract warns once and leaves the names blank. The merge fills the library, see [The voice library](#the-voice-library).

   Some names mean something special:

   - `?` is a speaker you can't name. The `[SPEAKER_01]` label stays in the VTT, and the line counts as done. These count the same, in any case: `unknown`, `speaker`, `person`, `guest`, `n/a`, `none`, `nobody`, `anonymous`, `anon`, `unk`, `tbd`, `someone` and the Dutch `onbekend`, `spreker`, `persoon` and `niemand`, each alone or followed by a number (`guest 2`); a number alone; a run of only `?`, `.` or `-`; and a label such as `SPEAKER_01`. The whole name must match, so `Unknown Soldier`, `Guest Star` and `Ann 2` are real names, and so are `Na`, `Gast` and `X`.
   - `Ann?` is an uncertain name. The VTT gets `[Ann?]` as typed, and the line counts as named. A word from the list above with a `?` after it, such as `unknown?`, is unknown.
   - `=3` is the same person as speaker 3, such as when 1 person was split into 2 speakers. `= 3` works too. Speaker 3 may itself be `=5`. The speaker gets what speaker 3 gets: a name, an uncertain name, unknown, or not named yet. A reference to a speaker that is not in the file, to the speaker itself, or in a circle is an error.
   - `=3?` is probably the same person as speaker 3. `=3 ?` works too. A name there becomes an uncertain name: if speaker 3 is `Ann`, this speaker gets `[Ann?]`. If speaker 3 is already `Ann?`, it stays `Ann?`, and unknown or not named yet stay as they are.
   - A name that starts with `=` must be `=N` or `=N?`. `=Ann`, `=1st`, `=` and `=1x` are errors. To use a name, write it without the `=`.
   - An empty name means the speaker is not named yet.

3. Merge the names into the VTT:

   ```sh
   vtt-transcribe.sh -s merge -i meeting.mp3
   ```

Before it writes the VTT, the merge prints the names it reads as unknown, if there are any, such as `Read as unknown: speaker 2 ("Guest"), speaker 4 ("?")`. The merge writes the VTT again from `original.vtt` with every name it has, and prints how many speakers have a name, and how many are unknown, such as `Wrote: ./meeting.mp3.vtt with 2 of 4 speakers named, 1 uncertain, 1 unknown`. An uncertain name counts as named. The speakers it counts are the labels in the VTT, so a line for a speaker the VTT does not have counts for nothing. If a speaker still has an empty name, or a label in the VTT has no line in `speakers.txt`, the merge then exits 1 and keeps the `.speakers` directory. For a missing line it says which line to add, such as `speaker 3: `. Fill in more names, or correct one, and run it again. When every speaker has a name or an unknown name, the merge deletes the `.speakers` directory, unless you use `-s merge-keep-files`. The labels of unknown speakers stay in the VTT. A merge after that exits 0. It says the VTT is already merged, or, when unknown speakers left their labels, that there is nothing to merge and how many speakers have no name. A VTT with neither labels nor names, such as one written with `--no-diarize`, has nothing to merge either: the merge says it has no speaker labels.

Each merge overwrites the VTT, so edit it by hand only once naming is done. The merge needs only the `.speakers` directory, as it writes the VTT from `original.vtt` in it, so you can move or delete the audio file before it, and a deleted VTT comes back. Give the merge the audio file, the VTT or the `.speakers` directory, such as `-i meeting.mp3.vtt.speakers/` from tab completion.

The same steps work for a directory:

```sh
vtt-transcribe.sh -i *.mp3
vtt-transcribe.sh -s merge -i *.mp3.vtt
```

After the last file, the transcription lists every `speakers.txt` to fill in and gives 1 merge command for all the files. The merge takes the VTTs, as the audio files may be gone by then.

A merge takes no transcription options, so `-d`, `--verbose`, `--cpu`, `--gpu`, `--no-diarize`, `--force`, and WhisperX options are errors there.

### The voice library

Each merge learns the voices it names, so that a later extract can fill in the names. The voice library is 1 file, `${XDG_CONFIG_HOME:-~/.config}/vtt-transcribe/voices.json`. An `XDG_CONFIG_HOME` that is not an absolute path counts as unset. If `voices.json` is a symlink, the library is the file it points to, and a link to a file that does not exist is a library that cannot be used. The mode 700 is then that of the directory that holds the link: the directory it points into is yours to protect. After it writes the VTT, the merge prints what it learned:

```
Learned: 2 voices (Anna, Pieter)
Corrected: speaker 1 was guessed Pieter, named Anna
Removed from the library: speaker 3 (Kees)
```

A speaker is learned when its name is a real name and it has at least 10 seconds of speech. Its voiceprint from `voiceprints.json` goes to the person of that name in the library, or to a new person if the library has no one of that name. Names match exactly, so `anna` is not `Anna`. A speaker with `=3` goes to speaker 3's person, which is how 2 labels of 1 person end up together. Unknown and uncertain names, `=3?`, empty names and choices such as `Anna|Pieter` teach nothing. The `Corrected` line lists each guess you typed another name over. A guess you kept, or a near tie you resolved, is not a correction. The `Removed from the library` line lists each speaker of this recording whose voiceprint the library had and lost, because you changed its name to one that teaches nothing, such as `?`. A merge that changes nothing in the library, such as the same merge twice, prints none of these lines.

The library knows each voiceprint by its recording and label. So every merge first removes the voiceprints of this recording, then adds the ones it learns. Merging again after you correct a name moves the voiceprint to the right person, a name you change to `?`, `Anna?` or empty loses its voiceprint again, and the same merge twice leaves the same library. A merge that exits 1 because some speaker has no name yet still learns from the others. A person keeps at most 10 voiceprints. When a merge adds an 11th, the oldest of another recording goes, so the voices you just named stay. Only when 1 recording has more than 10 labels of 1 person do some of its own go: the ones with the least speech, then the highest speaker numbers. The merge then prints a line such as `Not kept: 2 voices (Anna), as a person keeps at most 10`, and the `Learned` line counts only the voiceprints the library holds.

The library holds, for each person, the name and the voiceprints. A voiceprint is 256 numbers, the seconds of speech, the date it was added, the speaker label, and the SHA-256 of the audio file's contents. It holds no file names and no audio. Voiceprints are biometric data: the library stays on your machine, with mode 600 in a directory of mode 700. Do not share or commit it. Before you use it on other people's voices, check what your employer's privacy rules say. To remove 1 person, use `--voices forget`, see below. To undo all learning, delete `voices.json`. The next merge starts a new one. With `--voices off`, a merge learns nothing, and an extract fills in no names and writes no voiceprints, so a later merge cannot learn that recording either. [Privacy of voiceprints](#privacy-of-voiceprints) says what else holds a voice.

Learning runs with WhisperX's Python. Without WhisperX, or when the library cannot be read, the merge still writes the VTT, warns that nothing was learned and why, and leaves the library as it was. A recording extracted before `voiceprints.json` existed teaches nothing, without a warning. 2 merges at the same time wait for each other, and a merge that is stopped leaves the old library or the new one, never a part of one.

### Managing the voice library

4 commands show and change the library. They work on the library alone, so they take no `-i`, no `-s`, no `--set-date` and no transcription options. Like learning, they run with WhisperX's Python.

```sh
vtt-transcribe.sh --voices list
vtt-transcribe.sh --voices rename OLD NEW
vtt-transcribe.sh --voices forget REGEX
vtt-transcribe.sh --voices trim
```

`list` shows each person, sorted by name, with the number of voiceprints and the date the newest was added. An empty or missing library gives `The voice library is empty: <path>`.

```
$ vtt-transcribe.sh --voices list
Anna: 2 voiceprints, newest added 2026-12-08
Joanne: 1 voiceprint, newest added 2026-11-02
Pieter: 3 voiceprints, newest added 2026-12-05
```

`rename OLD NEW` gives a person another name. OLD must be the name exactly as `list` shows it. If NEW is in the library already, OLD's voiceprints join NEW's, which is how you put together 1 person that the library knows under 2 names. A person keeps at most 10 voiceprints, so a join over 10 drops the oldest and says how many. NEW must be a name that a merge learns: not empty, not an unknown name such as `?` or `guest 2`, not uncertain such as `Anna?`, without a `|`, without spaces around it and not starting with `=`.

```
$ vtt-transcribe.sh --voices rename "Anna B" Anna
Renamed: Anna B to Anna, who has 3 voiceprints now
```

`forget REGEX` removes every person whose whole name matches REGEX, and prints each name it removed. REGEX is a Python regular expression, and case counts. As it must match the whole name, `Ann` removes Ann but not Joanne or Anna, and `'Ann.*'` removes Ann and Anna. Quote a REGEX with special characters, so that the shell leaves it alone. A REGEX that matches nobody, or that is not valid, is an error and changes nothing.

```
$ vtt-transcribe.sh --voices forget 'Ann.*'
Forgot: Ann (1 voiceprint)
Forgot: Anna (3 voiceprints)
```

This is how to honor a request to delete someone's voice: `--voices forget` with their name removes every voiceprint of that person from the library. Other places still hold the name or the voice, so delete those too if the request covers them. [Privacy of voiceprints](#privacy-of-voiceprints) lists them.

`trim` keeps only the newest voiceprint of each person, by the date it was added, and of 2 on the same day the one added last. It says how many it removed.

```
$ vtt-transcribe.sh --voices trim
Trimmed: 3 voiceprints removed; each person keeps only the newest
```

A command that fails, such as a `rename` of a name that is not in the library or a library that cannot be read, exits 1 and leaves the library as it was. The commands write the library as a merge does, so a command and a merge at the same time wait for each other.

### Privacy of voiceprints

A voiceprint identifies a person, so it is biometric data about the people in your recordings. The script keeps it on your machine and sends it nowhere. It is in these places:

- `${XDG_CONFIG_HOME:-~/.config}/vtt-transcribe/voices.json`, the voice library, with mode 600 in a directory of mode 700. An `XDG_CONFIG_HOME` that is not an absolute path counts as unset.
- `voiceprints.json` in each `.speakers` directory, with mode 600, and `guesses.json` next to it, which holds names and scores. A merge deletes the directory. `-s merge-keep-files` and a merge that exits 1 keep it. The directory itself has mode 700, whatever your `umask` is.
- WhisperX's JSON, which holds the voiceprints too, in the `vtt-transcribe.XXXXXX` directory in `$TMPDIR` that a run keeps when it fails after WhisperX wrote the transcript.

An extract with `--voices off` writes no `voiceprints.json`, so that recording stays out of the library, also when you merge it later without `--voices off`.

To remove 1 person, run `--voices forget` with their name. That removes the person from the library and nowhere else. A complete removal also deletes the `.speakers` directories that you have not merged or have kept, which hold clips and `voiceprints.json`. It deletes the temporary directories of failed runs too, and the VTT and audio files that have the name or the voice.

To start over, delete `voices.json`. The next merge makes a new library, and extract fills in no names until then. Do not share or commit the library, a `.speakers` directory or a VTT of a real recording. Before you use the library on other people's voices, check what your employer's privacy rules say.

### Pass options to WhisperX

The script passes every other option to `whisperx`. These options win over the defaults:

```sh
vtt-transcribe.sh -i meeting.m4a --language nl
vtt-transcribe.sh -i call.mp3 --min_speakers 2 --max_speakers 2
vtt-transcribe.sh --model medium -i talk.wav
```

The script sets the output itself, so `-o`, `--output_dir`, `-f`, `--output_format`, and `--print_progress` are errors. So are `--device`, as `--cpu` and `--gpu` choose the device, `--hf_token`, as the token comes from `HF_TOKEN`, which keeps it out of `ps`, and `--diarize`, as speaker separation is on by default. `--version` and `--python-version` (and `-V` and `-P`) are errors too: WhisperX would print its version and write no transcript, so run `whisperx --version` for that. The options of this script take their value as the next argument, so `--date=relative`, `--set-date=relative`, `-d=relative` and `-drelative` are errors (write `-d relative`), and so is a bare `--`. They are not abbreviated either, so `--verb` is an error (write `--verbose`), and so is `--speak` (write `--speakers`): WhisperX would read it as its own `--speaker_embeddings`. The same goes for `--voices=list` and `-vlist`, and for any abbreviation, from 2 letters after the `--`, of `--input`, `--speakers`, `--date`, `--force`, `--no-diarize`, `--cpu`, `--gpu`, `--voices` and `--help`, and from 3 letters after the `--` of `--set-date`, so that `--se` still reaches WhisperX's `--segment_resolution`. WhisperX accepts any unique abbreviation of an option and the `--option=value` form, so the script refuses those too, such as `--output_d` or `-fsrt`.

## Progress and failures

On a terminal, the script shows each step on its own line and redraws the lines every second. A done step shows its time. The current step shows its percentage, an estimate of the time left, and the time so far. The steps are loading models, transcribing, aligning words, and, with speaker separation, 2 steps that identify the speakers. When standard error is not a terminal, the script prints 1 line as each step starts.

If WhisperX fails, the script prints the last 30 lines of its log and keeps the full log in a temporary directory, named `vtt-transcribe.XXXXXX`, in `$TMPDIR` (`/tmp` if that is not set). The error message gives the path of that log. With `--verbose` the WhisperX output goes straight to the terminal and no log is kept. The GPU lock, `vtt-transcribe-gpu.lock` in your temporary directory (`getconf DARWIN_USER_TEMP_DIR`, normally the same as `$TMPDIR`), stays there after a run. It is empty, and you can delete it when no run is going.

Once WhisperX has written the transcript, a later failure does not lose it. The script writes `./<FILE name>.vtt` first and cuts the clips after that. An extract stops before it transcribes if it cannot make the `.speakers` directory, for example because the current directory is read-only. If it cannot write the VTT, or Ctrl-C or a `kill` stops it first, it keeps the temporary directory and prints the path of the transcript in it.

## Tests

The tests in `tests/` are for developing the script: you do not need them to use it. They run the script against stub `whisperx` and `ffmpeg` programs in an isolated temporary directory, so they need no models, no token and no network:

```sh
zsh -f tests/run.zsh
```

It prints PASS and FAIL per test file and in total, and exits 1 if a check failed. Name test files to run only those, such as `zsh -f tests/run.zsh signals merge`, and use `-v` to see every check. Run it from any directory.

Two runs are opt-in:

- `zsh -f tests/run.zsh --pty` adds `signals-pty.zsh`, a real Ctrl-C on a pseudo-terminal. It takes about 40 seconds.
- `zsh -f tests/e2e.zsh` runs the real WhisperX and ffmpeg on clips that it makes with `say`. It also runs the voice library on 2 recordings of the same 2 voices: it learns them from the first, checks that extract fills in the right name on each voice of the second, and checks that the real library under `~/.config` did not change. It needs `HF_TOKEN`, downloads models the first time, takes about 1.5 minutes afterwards, and prints the device, the guess scores and the time of each run.

A few tests run WhisperX's own argparse and need it installed; without it they report SKIP.

## License

MIT. See [LICENSE](LICENSE).
