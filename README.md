# vtt-transcribe

`vtt-transcribe.sh` turns an audio or video recording into a WebVTT transcript with timestamps and speaker labels. It runs [WhisperX](https://github.com/m-bain/whisperX) on macOS and shows a progress line per step. A second pass replaces the speaker labels with real names.

For `meeting.mp3` it writes `./meeting.mp3.vtt` in the current directory:

```
WEBVTT

00:00.000 --> 00:04.120
[SPEAKER_00]: Good morning, shall we start with the budget?

00:04.480 --> 00:07.950
[SPEAKER_01]: Sure. I sent the numbers last night.
```

After you name the speakers, and with `--date "2026-12-08 14:30:00"`, the same file reads:

```
WEBVTT - 2026-12-08

14:30:00.000 --> 14:30:04.120
[Anna]: Good morning, shall we start with the budget?

14:30:04.480 --> 14:30:07.950
[Pieter]: Sure. I sent the numbers last night.
```

## Requirements

- macOS and zsh.
- WhisperX, installed with `uv tool install --python 3.12 whisperx`.
- `HF_TOKEN` in the environment for speaker separation. Use a read token of a Hugging Face account that accepted the conditions of [pyannote/speaker-diarization-community-1](https://huggingface.co/pyannote/speaker-diarization-community-1). With `--no-diarize` you need no token.
- `ffmpeg` on `PATH` for `--speakers-extract`.

## Install

Copy the script to a directory on your `PATH` and make it executable:

```sh
cp vtt-transcribe.sh ~/bin/
chmod +x ~/bin/vtt-transcribe.sh
```

## Usage

```
vtt-transcribe.sh [-h] FILE... [options] [whisperx options...]
vtt-transcribe.sh FILE... --speakers-merge [--speakers-keep]
```

Put the files first and the options after them. A FILE is any audio or video file that WhisperX reads, such as mp3, m4a, wav, or mp4.

| Option | Effect |
|---|---|
| `--no-diarize` | Skip speaker separation. No `HF_TOKEN` needed. |
| `--date WHEN` | Write cue times as clock times from `WHEN` instead of from 00:00. `WHEN` is `"[YYYY-MM-DD] HH:MM:SS"`, `auto` for the file's creation time, or `none` for relative times. `none` is the default. A date also goes into the header line as `WEBVTT - YYYY-MM-DD`. |
| `-v` | Show the WhisperX output instead of the progress lines. |
| `--speakers-extract` | Also write `./<FILE name>.vtt.speakers/` with clips of each speaker and a `speakers.txt` to fill in. Needs `ffmpeg` and speaker separation. Stops if that directory exists. |
| `--speakers-merge` | Don't transcribe. Replace the labels in the VTT with the names in `speakers.txt`. FILE is the audio file or the `.vtt` itself. |
| `--speakers-keep` | With `--speakers-merge`, keep the `.speakers` directory. |
| `-h`, `--help` | Show the help. Works only as the first argument. |

The defaults are model `large-v3`, CPU with `int8`, and automatic language detection. Speaker separation runs on the Mac GPU when there is one.

### Transcribe

One file:

```sh
vtt-transcribe.sh meeting.mp3
```

A folder of files, with clock times from each file's creation time:

```sh
vtt-transcribe.sh *.mp3 --date auto
```

With more than 1 file, the script does each file in turn and prints `[2/5] file.mp3` before each one. A failed file does not stop the rest. At the end the script lists the failed files and exits 1. Ctrl-C stops the whole run.

### Name the speakers

1. Transcribe with clips:

   ```sh
   vtt-transcribe.sh meeting.mp3 --speakers-extract --date auto
   ```

   The script writes `./meeting.mp3.vtt.speakers/` with up to 2 clips of each speaker, such as `speaker 1, clip 1.mp3`. Each clip is at most 10 seconds long. Speaker N is the label `SPEAKER_(N-1)` in the VTT.

2. Listen to the clips. Type each name after its colon in `speakers.txt`:

   ```
   speaker 1: Anna
   speaker 2: Pieter
   ```

3. Merge the names into the VTT:

   ```sh
   vtt-transcribe.sh meeting.mp3 --speakers-merge
   ```

The merge puts in every name it has. If a speaker still has no name, the merge exits 1 and keeps the `.speakers` directory. Fill in more names and run it again. When every speaker has a name, the merge deletes the `.speakers` directory, unless you give `--speakers-keep`.

The same steps work for a folder:

```sh
vtt-transcribe.sh *.mp3 --speakers-extract --date auto
vtt-transcribe.sh *.mp3 --speakers-merge
```

`--speakers-merge` takes no transcription options, so `--date`, `-v`, `--no-diarize`, and WhisperX options are errors there.

### Pass options to WhisperX

The script passes every other option to `whisperx`. These options win over the defaults:

```sh
vtt-transcribe.sh meeting.m4a --language nl
vtt-transcribe.sh call.mp3 --min_speakers 2 --max_speakers 2
vtt-transcribe.sh talk.wav --model medium
```

The script sets the output itself, so `-o`, `--output_dir`, `-f`, `--output_format`, and `--print_progress` are errors.

## Progress and failures

On a terminal, the script shows each step on its own line and redraws the lines every second. A done step shows its time. The current step shows its percentage, an estimate of the time left, and the time so far. The steps are loading models, transcribing, aligning words, and, with speaker separation, 2 steps that identify the speakers. When standard error is not a terminal, the script prints 1 line as each step starts.

If WhisperX fails, the script prints the last 30 lines of its log and keeps the full log in a temporary directory. The error message gives the path of that log. With `-v` the WhisperX output goes straight to the terminal and no log is kept.

## License

MIT. See [LICENSE](LICENSE).
