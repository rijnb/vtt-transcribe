#!/bin/zsh -f
# Transcribe an audio file with WhisperX into a WebVTT file with speaker labels and timestamps.
# macOS only.
#
# Usage: vtt-transcribe.sh [-s extract|none] [options] -i FILE... [whisperx options...]
#        vtt-transcribe.sh -s merge|merge-keep-files -i FILE...
#        vtt-transcribe.sh --set-date WHEN -i FILE...
#        vtt-transcribe.sh --voices list|trim|rename OLD NEW|forget REGEX
#
# The options and -i FILE... can come in any order.
#
#   -i, --input FILE...
#                  one or more audio or video files (mp3, m4a, wav, mp4, ...), such as
#                  -i *.mp3: it takes every argument up to the next one that starts with
#                  '-', and can be given more than once. Each file is done in turn, and a
#                  failure does not stop the rest. A file name that starts with '-' is
#                  given as ./-name.
#   --no-diarize   skip speaker separation (no Hugging Face token needed)
#   -d, --date WHEN
#                  cue times are clock times from WHEN instead of from 00:00;
#                  WHEN is "[YYYY-MM-DD] HH:MM:SS", auto (when the recording started) or
#                  relative (times from 00:00; none is the same). The default is auto: the
#                  creation_time tag of an m4a, mp4 or mov file, read with ffprobe, in local
#                  time; else the file's birth time, if it is not later than its modification
#                  time. A copy or a download without the tag has the time it was copied, so
#                  give WHEN for one. When neither can be used, the default falls back to
#                  relative with a warning, and an explicit auto is an error.
#                  A date goes into the header line: "WEBVTT - YYYY-MM-DD"; a day the
#                  calendar does not have, such as 2024-02-30, is an error.
#   --set-date WHEN
#                  no transcription: move every cue of a VTT that is already written by the
#                  same amount, so that the first cue is at WHEN. It is for a VTT whose -d was
#                  wrong or left out. WHEN is "[YYYY-MM-DD] HH:MM:SS" or relative (the first cue
#                  at 00:00:00.000); auto is an error. WHEN is the time of the first cue, which
#                  is the first speech, and usually a few seconds after the recording starts,
#                  not the start of the recording. FILE is the audio file, which may be gone
#                  by now, the .vtt itself, or its .speakers directory. The VTT may be gone too.
#                  A date goes into the header line as "WEBVTT - YYYY-MM-DD", relative makes it
#                  "WEBVTT", and a WHEN without a date keeps it. original.vtt in the .speakers
#                  directory moves along, so a later merge keeps the new times. Hours go on past
#                  24. A cue that would start before 00:00:00.000 is an error, and nothing is
#                  written. It needs no whisperx, ffmpeg or HF_TOKEN and takes no transcription
#                  options, and it excludes -s and -d.
#   --verbose      show WhisperX's own output instead of the progress lines
#   --cpu, --gpu   force the CPU or the GPU, for everything WhisperX runs. By default the
#                  script uses the GPU when WhisperX supports it (NVIDIA CUDA, else the Apple GPU),
#                  otherwise the CPU; --gpu without such a GPU is an error. They exclude each other.
#                  Only one run at a time uses the GPU; another waits until it is done.
#   --force        overwrite ./<FILE name>.vtt and remove ./<FILE name>.vtt.speakers/,
#                  but only once the new VTT is written; without it the script stops
#                  before transcribing if either exists
#   -s, --speakers MODE
#                  put names on the speakers, in 2 steps:
#                  extract   the default when transcribing: also write
#                            ./<FILE name>.vtt.speakers/ with up to 2 clips of each
#                            speaker ("speaker 1, clip 1.mp3", ...), speakers.txt,
#                            original.vtt, a copy of the VTT, and, unless --voices off,
#                            voiceprints.json, each speaker's voiceprint and seconds of speech
#                            (biometric data: it stays on your machine); type each name
#                            after its colon in speakers.txt. Speaker N is the label
#                            SPEAKER_(N-1).
#                            speakers.txt starts with comment lines that say how to use
#                            it. A comment is a line whose first character, after any
#                            spaces, is #; merge ignores it, and you can add your own
#                            anywhere. A # inside a name is part of the name.
#                            If you have a voice library, ${XDG_CONFIG_HOME:-~/.config}/
#                            vtt-transcribe/voices.json, extract fills in the names it
#                            recognizes from earlier recordings: "speaker 1: Ann (guess
#                            0.84)", with the similarity score. Listen to its clips, then
#                            keep the name or type the right one over it. The merge reads
#                            only a trailing "(guess N.NN)" as that marker and drops it:
#                            Ann (guess 0.84) is the name Ann, while Ann (HR) stays as
#                            typed. When 2 people are about as likely (scores within
#                            0.05, the best at least 0.6), the line holds both: "speaker
#                            2: Ann|Bob (guess 0.62|0.58)". A name with a | is a choice,
#                            not a name: keep 1 name, or the merge exits 1 and keeps the
#                            directory, so a real name must not contain |. Guesses are
#                            also written to guesses.json in the directory. Extract only
#                            reads the library, and without one, or with --voices off,
#                            every name is blank. The library is filled by merge, see below.
#                            Special names:
#                              ?        a speaker you can't name: the label stays in the VTT
#                                       and the line counts as done. These count the same,
#                                       whole name, any case: unknown, speaker, person,
#                                       guest, n/a, none, nobody, anonymous, anon, unk,
#                                       tbd, someone, onbekend, spreker, persoon and
#                                       niemand, each with or without a number after it
#                                       ("guest 2"); a number alone; a run of only ?, . or -;
#                                       and a label such as SPEAKER_01
#                              Ann?     an uncertain name: the VTT gets "Ann?" as typed and the
#                                       line counts as named
#                              =3       the same person as speaker 3, so the same name,
#                                       unknown, uncertain or not-named-yet; "= 3" works too
#                              =3?      probably the same person as speaker 3: a real name
#                                       becomes uncertain ("Ann?"), the rest as for =3
#                                       A speaker not in the file, itself, a circle, or a
#                                       name that starts with = and is not =N or =N? (such
#                                       as =Ann or =1x) is an error
#                              (empty)  not named yet: merge exits 1 and keeps the directory
#                            Needs ffmpeg and speaker separation.
#                  none      transcribe only: write the VTT and no .speakers directory. Also
#                            the default with --no-diarize, as there are no speakers to name.
#                  merge     no transcription: write the VTT again from original.vtt, with
#                            the names in speakers.txt on the labels. FILE is the audio
#                            file, which may be gone by now, the .vtt itself, or its
#                            .speakers directory. The VTT may be gone too. It first
#                            prints the names it reads as unknown, if any. Run it
#                            again after naming more speakers or correcting a name; exits
#                            1 while a speaker has an empty name or has no line in
#                            speakers.txt. The speakers it counts are the labels in the
#                            VTT. A merge overwrites the VTT, so edit it by hand only once
#                            naming is done. Once every speaker has a name or an unknown
#                            name, the .speakers directory is deleted, speakers.txt
#                            included. A merge after that exits 0 and says there is nothing
#                            to merge, or that the VTT is already merged when no label is
#                            left and names are. A VTT with neither, as from --no-diarize,
#                            has nothing to merge.
#                            A merge also learns: each speaker with a real name and at least
#                            10 s of speech puts its voiceprint, from voiceprints.json, under
#                            that name in the voice library,
#                            ${XDG_CONFIG_HOME:-~/.config}/vtt-transcribe/voices.json, so a
#                            later extract can fill the name in. It prints
#                            "Learned: 2 voices (Ann, Bob)", for a guess you replaced
#                            "Corrected: speaker 3 was guessed Ann, named Bob", and for a
#                            voiceprint it took out again
#                            "Removed from the library: speaker 2 (Bob)". A merge that changes
#                            nothing in the library prints none of these. A name matches a
#                            person in the library exactly, case included; =N joins speaker
#                            N's person. Unknown, uncertain (also =N?), blank and Ann|Bob
#                            names teach nothing. A merge first removes this recording's
#                            voiceprints, so merging again after a correction moves a
#                            voiceprint, and the same merge twice changes nothing. A merge
#                            that exits 1 learns too. A person keeps at most 10 voiceprints:
#                            those of other recordings go first, the oldest first, and of this
#                            recording the ones with the least speech, which
#                            "Not kept: 2 voices (Ann)" reports. The library holds names and
#                            voiceprints, biometric data that stays on your machine, and the
#                            SHA-256 of each audio file, no file names. To forget 1 person, use
#                            --voices forget; to undo all learning, delete voices.json. With
#                            --voices off a merge learns nothing. Learning needs WhisperX:
#                            without it, or with a library it cannot read, the merge works and
#                            warns that nothing was learned. An XDG_CONFIG_HOME counts only as
#                            an absolute path.
#                            A symlinked voices.json is used where it points; a broken link is
#                            a library that cannot be used. The mode 700 is then that of the
#                            directory that holds the link, not of the one it points into.
#                  merge-keep-files
#                            as merge, but keep the .speakers directory
#                  A merge takes no transcription options: not -d, --verbose, --cpu, --gpu,
#                  --force, --no-diarize or a WhisperX option.
#   -v, --voices MODE
#                  the voice library, ${XDG_CONFIG_HOME:-~/.config}/vtt-transcribe/voices.json
#                  (an XDG_CONFIG_HOME counts only as an absolute path):
#                  learn     the default: an extract fills in the names it recognizes, and
#                            -s merge learns the names you typed
#                  off       neither: extract leaves every name blank and writes no
#                            voiceprints.json and no guesses.json, so no later merge can learn
#                            the recording, and merge leaves the library alone, so it needs no
#                            WhisperX
#                  Without an extract, learn and off change nothing. The other modes are
#                  commands of their own, which take no -i, -s, --set-date or transcription
#                  options and need WhisperX's Python, as learning does:
#                  list      each person, by name, with the number of voiceprints and the
#                            date the newest was added: "Ann: 2 voiceprints, newest added
#                            2026-12-08"
#                  rename OLD NEW
#                            give the person OLD, the name exactly as list shows it, the name
#                            NEW. If NEW is in the library already, OLD's voiceprints join
#                            NEW's, and of those at most 10 stay, the oldest dropped. NEW must
#                            be a name a merge learns: not empty, not an unknown or uncertain
#                            name, no | and no = at the start
#                  forget REGEX
#                            remove every person whose whole name matches REGEX, a Python
#                            regular expression in which case counts, and print each removed
#                            name: Ann removes Ann but not Joanne, and 'Ann.*' removes Ann and
#                            Anna. A REGEX that matches nobody is an error. Use it when someone
#                            asks you to delete their voice.
#                  trim      keep only the newest voiceprint of each person
#                  A command that fails leaves the library as it was.
#                  Privacy: a voiceprint identifies a person, so it is biometric data. It stays
#                  on your machine: in voices.json (mode 600, in a directory of mode 700) and
#                  in the voiceprints.json of each .speakers directory (mode 600, in a
#                  directory of mode 700). A merge deletes that directory, but -s
#                  merge-keep-files, and a merge that exits 1, keep it. An extract with
#                  --voices off writes no voiceprints.json, so that recording stays out of the
#                  library, also on a later merge. A run that fails after WhisperX wrote the
#                  transcript keeps its vtt-transcribe.XXXXXX directory in $TMPDIR, and
#                  WhisperX's JSON in it holds the voiceprints too.
#                  --voices forget removes a person from the library and nowhere else. To remove
#                  a person fully, also delete the .speakers directories you have not merged or
#                  kept, which hold clips and voiceprints, the temporary directories of failed
#                  runs, and the VTTs and audio files that have the name or the voice. To start
#                  over, delete voices.json: the next merge makes a new one.
#   -h, --help     show this help
#
# Writes ./<FILE name>.vtt, e.g. meeting.mp3 -> ./meeting.mp3.vtt, and the
# ./meeting.mp3.vtt.speakers/ directory of an extract; -s none writes only the VTT.
# When transcribing, 2 FILEs of the same name, case ignored, are an error, as they
# would write the same VTT.
#
# To put names on the speakers, transcribe, listen to the clips, fill in
# ./meeting.mp3.vtt.speakers/speakers.txt and merge:
#   vtt-transcribe.sh -i meeting.mp3
#   vtt-transcribe.sh -s merge -i meeting.mp3
#
# Or for a whole directory of recordings:
#   vtt-transcribe.sh -i *.mp3
#   vtt-transcribe.sh -s merge -i *.mp3.vtt
#
# Defaults: model large-v3, language auto-detected, compute type float16 on a GPU and
# int8 on the CPU.
#
# Other options go to `whisperx` and win over the defaults, e.g.
#   vtt-transcribe.sh -i meeting.m4a --language nl
#   vtt-transcribe.sh -i call.mp3 --min_speakers 2 --max_speakers 2
#   vtt-transcribe.sh --model medium -i talk.wav
#
# An argument that is neither an option nor a value of one is an error: input files
# follow -i. WhisperX options take the next argument as their value, except
# --no_align, --return_char_alignments, --speaker_embeddings and --suppress_numerals.
# The output options (-o, --output_dir, -f, --output_format, --print_progress) are reserved,
# and so are --device (use --cpu or --gpu), --hf_token (use $HF_TOKEN) and --diarize (on by
# default), also abbreviated, and so are --version and --python-version (-V, -P), which would
# print WhisperX's version and no transcript: run whisperx --version for that. The options of
# this script take their value as the next argument, so --date=WHEN, -d=WHEN and -dWHEN are
# errors (so are --set-date=WHEN and --voices=MODE), as is a bare --, and they are not abbreviated:
# --verb, --speak and --voi are errors, too.
# Transcribing needs whisperx on Python 3.11 or later (uv tool install --python 3.12
# whisperx), ffmpeg (brew install ffmpeg) and, with speaker separation, $HF_TOKEN. If any
# is missing, the script lists all that are, with how to install each, and exits 1 before
# it does anything. A merge or --set-date needs none of them. The script also needs the lib/ directory next
# to it, from the repository (clone it and link the script into a directory on your PATH).
#
# Speaker separation needs $HF_TOKEN (read token of an account that accepted the
# conditions of pyannote/speaker-diarization-community-1, or of the --diarize_model
# given, on huggingface.co). The script checks that access first; offline it warns and
# goes on with the models in the cache. A local path needs no access check. The script
# refuses a model that runs on pyannoteAI's servers, since that uploads the audio, and
# turns off pyannote's usage reports.
#
# If WhisperX fails, its full log is kept in a temporary directory (vtt-transcribe.XXXXXX in
# $TMPDIR, or /tmp) whose path is printed
# (not with --verbose, where WhisperX writes to the terminal).

setopt err_return pipe_fail

SCRIPT=${0:A}   # inside a function $0 is the function name
LIB=${SCRIPT:h}/lib   # the Python files; ${0:A} resolves a symlink, so a link on PATH finds them
# The voice library. An XDG_CONFIG_HOME that is not an absolute path counts as unset, as the XDG
# spec says, so a relative one cannot put the library in the directory the script runs in.
LIBRARY=${${(M)XDG_CONFIG_HOME:#/*}:-$HOME/.config}/vtt-transcribe/voices.json

# The help is the comment above, with the name the script has.
usage() {
  awk -v name="${SCRIPT:t}" '
    NR > 1 && !/^#/ { exit }
    NR > 1 { sub(/^# ?/, ""); gsub(/vtt-transcribe\.sh/, name); print }' "$SCRIPT"
}
warn() { print -ru2 -- "${SCRIPT:t}: $*"; }
die() { warn "$@"; exit 1; }

zmodload zsh/datetime   # strftime
zmodload zsh/system     # zsystem flock, for the GPU lock

# Sets PY to WhisperX's Python, which runs lib/, or returns 1 with the reason in REPLY.
find_py() {
  local wx pyver
  wx=$(command -v whisperx) || { REPLY="whisperx not found"; return 1; }
  # The launcher's first line names its Python; a /bin/sh trampoline does not.
  PY=$(head -n 1 "$wx")
  PY=${PY#\#!}
  [[ -x $PY && ${PY:t} == python* ]] || { REPLY="cannot find WhisperX's Python in the first line of $wx"; PY=""; return 1; }
  # WhisperX installs on Python 3.10, which lacks -P (see CMD below); -I works there.
  pyver=$("$PY" -I -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null) || pyver=""
  [[ $pyver =~ '^([0-9]+)\.([0-9]+)$' ]] || { REPLY="cannot run WhisperX's Python, $PY"; PY=""; return 1; }
  (( match[1] > 3 || match[1] == 3 && match[2] >= 11 )) || {
    REPLY="WhisperX runs on Python $pyver, and this script needs 3.11 or later; reinstall it with: uv tool install --python 3.12 whisperx"
    PY=""; return 1
  }
}
# Returns 1 with the reason in REPLY when WhisperX's command line lacks --speaker_embeddings,
# which the voiceprints of an extract need. It reads WhisperX's files instead of importing
# WhisperX, which takes seconds. Exit 45: not there; any other failure leaves it to WhisperX.
check_speaker_embeddings() {
  local ver
  ver=$("$PY" -I -c '
import importlib.metadata, importlib.util, pathlib, sys
spec = importlib.util.find_spec("whisperx")
dirs = list(spec.submodule_search_locations or [])
if any("--speaker_embeddings" in p.read_text(errors="ignore") for d in dirs for p in pathlib.Path(d).rglob("*.py")):
    sys.exit(0)
try: print(importlib.metadata.version("whisperx"))
except Exception: pass
sys.exit(45)' 2>/dev/null) && return 0
  (( $? == 45 )) || return 0
  REPLY="WhisperX${ver:+ $ver} has no --speaker_embeddings, which speaker extraction needs for the voiceprints."
  if [[ $OSTYPE == darwin* && $CPUTYPE == x86_64 ]]; then
    REPLY+=" Newer WhisperX needs a PyTorch that PyPI no longer builds for Intel Macs. "
  else
    REPLY+=" Upgrade it with:${NL}uv tool upgrade whisperx${NL}"
  fi
  REPLY+="Or use --voices off for speaker names without voiceprints, or -s none for a plain transcript."
  return 1
}
# What is missing, with how to install it: the lines of the report that missing_exit prints.
NL=$'\n    '
whisperx_missing() {
  if command -v uv >/dev/null; then
    print -r -- "whisperx not found. Install it with:${NL}uv tool install --python 3.12 whisperx"
  else
    print -r -- "whisperx not found, and uv, which installs it, is missing too. Install uv first with:${NL}brew install uv \
(or see https://docs.astral.sh/uv/getting-started/installation/), then install whisperx with:${NL}uv tool install --python 3.12 whisperx"
  fi
}
lib_missing() {
  print -r -- "$LIB/$1 not found. The script needs the lib/ directory of its repository next to it. \
Install it by cloning the repository and linking the script, not by copying it:${NL}git clone https://github.com/rijnb/vtt-transcribe.git\
${NL}ln -s \"\$PWD/vtt-transcribe/vtt-transcribe.sh\" ~/bin/vtt-transcribe.sh"
}
missing=()
# Everything in missing, at once, and exit 1; nothing when nothing is missing.
missing_exit() {
  (( ${#missing} )) || return 0
  warn "cannot start, missing:"
  print -ru2 -l -- "${(@)missing/#/  }"
  exit 1
}

# The name rules of speakers.txt, which merge reads and --voices rename checks a new name against.
# Words that mean "unknown for good", alone or followed by a number ("guest 2"), matched in
# lower case against the whole name. Add more here. Also unknown: a number, a run of only
# ?, . or -, and a raw label such as SPEAKER_01.
typeset -a UNKNOWN_WORDS=(unknown speaker person guest n/a none nobody anonymous anon unk tbd someone
  onbekend spreker persoon niemand)
UNKNOWN_RE='^(('${(j:|:)UNKNOWN_WORDS}')([[:space:]]+[0-9]+)?|[0-9]+|\?+|\.+|-+|speaker_[0-9]+)$'

# Sets REPLY to unknown, uncertain (a name that ends in ?, such as "Ann?") or named.
classify_name() {
  setopt local_options extended_glob
  local base
  if [[ ${1:l} =~ $UNKNOWN_RE ]]; then REPLY=unknown
  elif [[ $1 == *'?' ]]; then
    base=${1%%[[:space:]?]#}
    if [[ -z $base || ${base:l} =~ $UNKNOWN_RE ]]; then REPLY=unknown; else REPLY=uncertain; fi
  else REPLY=named
  fi
}

# A name that was filled in from the voice library is followed by this marker in speakers.txt:
# "Ann (guess 0.84)". When 2 people are about as likely, both are in it: "Ann|Bob (guess 0.62|0.58)".
# The merge reads the same forms, see GUESS_RE, and a name with a | is not a name but a choice.
GUESS_RE='[[:space:]]*\(guess [0-9]+\.[0-9]+(\|[0-9]+\.[0-9]+)?\)$'

# -h anywhere shows the help, even after an argument that would be an error.
if (( $# == 0 )) || (( ${argv[(I)(-h|--help)]} )); then
  usage
  exit 0
fi

# SPEAKERS is the --speakers value as given, empty without it. MODE is what the run does:
# transcribe, extract, merge, merge-keep or set-date; it follows from SPEAKERS and --set-date
# once all the options are read (see "The mode" below).
SPEAKERS=""
MODE=transcribe
transcribes() { [[ $MODE == (transcribe|extract) ]]; }
set_speakers() {
  [[ $MODE != set-date ]] || die "--speakers and --set-date exclude each other"
  [[ $1 == (extract|none|merge|merge-keep-files) ]] ||
    die "--speakers wants extract, none, merge or merge-keep-files, not: $1"
  [[ -z $SPEAKERS || $SPEAKERS == $1 ]] || die "--speakers wants 1 mode, not both $SPEAKERS and $1"
  SPEAKERS=$1
}

# WhisperX's argparse takes --name=value and any unique prefix of a name, and a short
# option with its value attached (-ofoo), so the reserved options are refused in every form.
check_reserved() {
  local stem=${1%%=*} name
  # This script's own options take their value as the next argument, or none.
  case $1 in
    --) die "--: put input files after -i; a name that starts with - is given as ./-name" ;;
    --date=*|--speakers=*|--input=*|--set-date=*|--voices=*) die "$1: write $stem ${${1#*=}:-VALUE}" ;;
    -[dsiv]?*) die "$1: write ${1[1,2]} ${${${1#-?}#=}:-VALUE}" ;;   # -d=relative, -drelative
    --verbose=*|--cpu=*|--gpu=*|--force=*|--no-diarize=*) die "$1: $stem takes no value" ;;
  esac
  [[ $stem != -[of]* ]] || die "$stem is set by this script"
  # WhisperX would print its version and exit, and no transcript would follow. A prefix counts
  # from --vers (--ver is ambiguous with --verbose) and from --py.
  if [[ $stem == (-V|-P) ]] ||
     { (( ${#stem} >= 6 )) && [[ --version == $stem* ]] } ||
     { (( ${#stem} >= 4 )) && [[ --python-version == $stem* ]] }; then
    die "$stem: this script transcribes; run whisperx $stem for WhisperX's version"
  fi
  # --verb would reach WhisperX's own --verbose, which takes the next argument as its value.
  if (( ${#stem} >= 6 )) && [[ $stem != --verbose && --verbose == $stem* ]]; then
    die "$stem: write --verbose"
  fi
  # Any other prefix of this script's own long options would reach WhisperX, which reads it as
  # one of its own: --speak is its --speaker_embeddings, and the others fail there. A prefix that
  # WhisperX finds ambiguous is also refused. No exact WhisperX option is a prefix of ours.
  # --se stays WhisperX's --segment_resolution; --set-date is refused from --set.
  if (( ${#stem} >= 4 )) && [[ $stem == --* ]]; then
    for name in --input --speakers --date --force --no-diarize --cpu --gpu --help --set-date --voices; do
      [[ $name == --set-date ]] && (( ${#stem} < 5 )) && continue
      [[ $stem == $name ]] || [[ $name != $stem* ]] || die "$stem: write $name"
    done
  fi
  [[ $stem == --?* ]] || return 0
  for name in --output_dir --output_format --print_progress; do
    [[ $name != $stem* ]] || die "$stem is set by this script"
  done
  [[ --hf_token != $stem* ]] || die "$stem: export HF_TOKEN instead, which keeps the token out of ps"
  [[ --diarize != $stem* ]] || die "$stem: speaker separation is on by default; use --no-diarize to skip it"
  [[ --device != $stem* ]] || die "$stem: use --cpu or --gpu"
}

# WhisperX's options that take no value. Any other WhisperX option takes the next argument
# as its value, which is how a stray argument is told from the value of an option.
WHISPERX_FLAGS=(--no_align --return_char_alignments --speaker_embeddings --suppress_numerals)
takes_value() {
  local flag
  [[ $1 != *=* ]] || return 1
  if [[ $1 == --?* ]]; then
    for flag in $WHISPERX_FLAGS; do [[ $flag != $1* ]] || return 1; done   # a prefix counts, too
  fi
  return 0
}

FILES=()
OPTS=()              # everything but the files: the run of each file of a batch gets these
EXTRA=()             # the options for WhisperX
TRANSCRIBE_OPTS=()   # what a merge must not get
DEVICE=auto         # auto | cpu | gpu: auto uses the GPU when WhisperX supports it
FORCE=0
DIARIZE=1
VERBOSE=0
WHEN=                # --date, empty if not given, which means auto
SET_WHEN=            # --set-date
VOICES=              # --voices: empty or learn, off, or a command of its own, see manage_voices
VOICE_ARGS=()        # the values of that command: OLD and NEW, or REGEX
while (( $# )); do
  case $1 in
    -i|--input)
      opt=$1
      shift
      (( $# )) && [[ $1 != -* ]] || die "$opt needs a FILE"
      while (( $# )) && [[ $1 != -* ]]; do FILES+=("$1"); shift; done
      continue ;;
  esac
  OPTS+=("$1")
  case $1 in
    -s|--speakers)
      (( $# > 1 )) || die "$1 needs a value"
      set_speakers "$2"
      OPTS+=("$2"); shift ;;
    -v|--voices)
      (( $# > 1 )) || die "$1 needs a value"
      [[ -z $VOICES || $VOICES == $2 && $2 == (learn|off) ]] || die "--voices is given twice, as $VOICES and as $2"
      VOICES=$2
      integer nvalues=1   # the mode and the values after it
      case $2 in
        learn|off|list|trim) ;;
        forget) nvalues=2; need="a REGEX" ;;
        rename) nvalues=3; need="OLD and NEW" ;;
        *) die "--voices wants learn, off, list, rename, forget or trim, not: $2" ;;
      esac
      (( $# > nvalues )) || die "$1 $2 needs $need"
      VOICE_ARGS=("${(@)argv[3,nvalues+1]}")
      # Else -v forget -i a.mp3 would take -i as the REGEX, and the error would be about a.mp3.
      for v in "${VOICE_ARGS[@]}"; do [[ $v != -* ]] || die "$1 $2 needs $need, not an option: $v"; done
      OPTS+=("${(@)argv[2,nvalues+1]}"); shift $nvalues ;;
    --set-date)
      (( $# > 1 )) && [[ -n $2 ]] || die "$1 needs a value"
      [[ $MODE != set-date ]] || die "--set-date is given twice"
      [[ -z $SPEAKERS ]] || die "--speakers and --set-date exclude each other"
      MODE=set-date
      SET_WHEN=$2
      OPTS+=("$2"); shift ;;
    -d|--date)
      (( $# > 1 )) && [[ -n $2 ]] || die "$1 needs a value"
      WHEN=$2
      TRANSCRIBE_OPTS+=($1)
      OPTS+=("$2"); shift ;;
    --verbose) VERBOSE=1; TRANSCRIBE_OPTS+=($1) ;;
    --no-diarize) DIARIZE=0; TRANSCRIBE_OPTS+=($1) ;;
    --force) FORCE=1; TRANSCRIBE_OPTS+=($1) ;;
    --cpu|--gpu)
      [[ $DEVICE == auto || $DEVICE == ${1#--} ]] || die "--cpu and --gpu exclude each other"
      DEVICE=${1#--}
      TRANSCRIBE_OPTS+=($1) ;;
    -*)
      check_reserved "$1"
      EXTRA+=("$1"); TRANSCRIBE_OPTS+=("$1")
      if takes_value "$1" && (( $# > 1 )); then EXTRA+=("$2"); OPTS+=("$2"); shift; fi ;;
    *) die "$1: put input files after -i" ;;
  esac
  shift
done

# Dies unless $1 is a name that merge reads as a real name in speakers.txt, so that the library
# learns it and extract can write it there again.
check_new_name() {
  local what="--voices rename: \"$1\""
  [[ -n ${1//[[:space:]]/} ]] || die "--voices rename: NEW is empty"
  [[ $1 != [[:space:]]* && $1 != *[[:space:]] ]] || die "$what starts or ends with a space"
  [[ $1 != *[[:cntrl:]]* ]] || die "$what has a control character"
  [[ $1 != '='* ]] || die "$what starts with =, which speakers.txt reads as the same person as a speaker"
  [[ $1 != *'|'* ]] || die "$what has a |, which speakers.txt reads as a choice between names"
  [[ ! $1 =~ $GUESS_RE ]] || die "$what ends in a (guess N.NN) marker, which merge drops"
  classify_name "$1"
  [[ $REPLY != unknown ]] || die "$what means an unknown speaker, and the library never learns one"
  [[ $REPLY != uncertain ]] || die "$what is an uncertain name, and the library never learns one"
}

# --voices list, rename, forget and trim work on the voice library alone (see lib/voices.py), so
# they take no input files and no other mode. They run with WhisperX's Python, as learning does.
manage_voices() {
  setopt local_options no_multios   # else stdout goes to the pipe below as well as to fd 3
  local line
  local -a extra=($TRANSCRIBE_OPTS)
  [[ $MODE != set-date ]] || extra=(--set-date $extra)
  [[ -z $SPEAKERS ]] || extra=(--speakers $extra)
  (( ! ${#FILES} )) || extra=(-i $extra)
  (( ! ${#extra} )) || die "--voices $VOICES works on the voice library alone, so it takes no: ${extra[*]}"
  [[ $VOICES != rename ]] || check_new_name "$VOICE_ARGS[2]"
  command -v whisperx >/dev/null || missing+=("$(whisperx_missing)")
  [[ -f $LIB/voices.py ]] || missing+=("$(lib_missing voices.py)")
  missing_exit
  find_py || die "--voices $VOICES runs on WhisperX's Python: $REPLY"
  # The report goes to stdout as it is; voices.py's warnings and errors, 1 per line, become ours.
  { "$PY" -P "$LIB/voices.py" $VOICES "${VOICE_ARGS[@]}" "$LIBRARY" 2>&1 >&3 3>&- |
      while IFS= read -r line; do warn "$line"; done } 3>&1
}
if [[ $VOICES == (list|rename|forget|trim) ]]; then
  manage_voices && exit 0 || exit 1
fi

(( ${#FILES} )) || die "no input files; give them with -i FILE... (try --help)"
# The mode. Without --speakers a transcription is an extract, unless --no-diarize leaves no
# speakers to name.
[[ $SPEAKERS != extract ]] || (( DIARIZE )) || die "--speakers extract needs speaker separation, not --no-diarize"
case $SPEAKERS in
  "") [[ $MODE == set-date ]] || (( ! DIARIZE )) || MODE=extract ;;
  none) ;;
  merge-keep-files) MODE=merge-keep ;;
  *) MODE=$SPEAKERS ;;
esac
FILE=$FILES[1]
RESULT="${FILE:t}.vtt"
if ! transcribes && (( ${#TRANSCRIBE_OPTS} )); then
  what=merge; [[ $MODE == set-date ]] && what="--set-date run"
  die "a $what does not transcribe, so it takes no: ${TRANSCRIBE_OPTS[*]}"
fi
# A merge or --set-date needs only the VTT, so its audio file may be gone.
if transcribes; then
  for f in "${FILES[@]}"; do
    [[ -f $f ]] || die "no such file: $f (try --help)"
    (( ! FORCE )) || continue
    # Here, before the tools and the token are checked, so this needs no network. The VTT may
    # hold names, and a .speakers directory may hold typed names that are not merged yet, so
    # it comes first: --force would remove them.
    [[ ! -e ./${f:t}.vtt.speakers ]] ||
      die "./${f:t}.vtt.speakers exists and may hold names you typed; merge them first with:" \
        "${SCRIPT:t} -s merge -i ${(q+)f}, or use --force to remove it and overwrite ./${f:t}.vtt"
    [[ ! -e ./${f:t}.vtt ]] || die "./${f:t}.vtt exists; use --force to overwrite it"
  done
fi

START_DATE=""
START_SECS=""
set_start() {   # from "[YYYY-MM-DD] HH:MM:SS"; $2 is the option it came from
  local opt=${2:---date} alts=", auto, relative or none"
  [[ $opt != --set-date ]] || alts=" or relative"
  [[ $1 =~ '^(([0-9]{4}-[0-9]{2}-[0-9]{2}) )?([0-9]{2}):([0-9]{2}):([0-9]{2})$' ]] &&
    (( match[3] < 24 && match[4] < 60 && match[5] < 60 )) ||
    die "$opt wants \"[YYYY-MM-DD] HH:MM:SS\"$alts, not: $1"
  START_DATE=$match[2]
  START_SECS=$(( match[3] * 3600 + match[4] * 60 + match[5] ))
  [[ -n $START_DATE ]] || return 0
  # mktime moves a day that does not exist, such as 2024-02-30, into the next month.
  local secs day
  TZ=UTC strftime -r -s secs '%Y-%m-%d' $START_DATE 2>/dev/null && TZ=UTC strftime -s day '%Y-%m-%d' $secs
  [[ $day == $START_DATE ]] || die "$opt: $START_DATE is not a day in the calendar"
}
# Sets REPLY to the local time FILE's recording started, "YYYY-MM-DD HH:MM:SS", or fails.
# First the creation_time tag (UTC) of an m4a, mp4 or mov file, which a copy keeps. Else the
# birth time, as recorders create the file when recording starts; a copy gets a new one, so
# a birth time later than the modification time is not the start.
recording_start() {
  local tag
  local -a times
  integer secs=0
  if command -v ffprobe >/dev/null; then
    tag=$(ffprobe -v error -show_entries format_tags=creation_time -of default=nw=1:nk=1 "$1" 2>/dev/null) || tag=""
    if [[ $tag =~ '^([0-9]{4}-[0-9]{2}-[0-9]{2})[T ]([0-9]{2}:[0-9]{2}:[0-9]{2})' ]]; then
      TZ=UTC strftime -r -s secs '%Y-%m-%d %H:%M:%S' "$match[1] $match[2]" 2>/dev/null || secs=0
    fi
  fi
  if (( secs <= 0 )); then
    times=($(/usr/bin/stat -f '%B %m' "$1" 2>/dev/null)) || return 1
    (( times[1] > 0 && times[1] <= times[2] )) || return 1
    secs=$times[1]
  fi
  strftime -s REPLY '%F %T' $secs
}
if [[ $MODE == set-date ]]; then
  case $SET_WHEN in
    relative) START_SECS=0 ;;
    auto) die "--set-date: auto is the start of the recording, and WHEN is the time of the first cue; give \"[YYYY-MM-DD] HH:MM:SS\" or relative" ;;
    *) set_start "$SET_WHEN" --set-date ;;
  esac
elif transcribes; then
  case ${WHEN:-auto} in
    relative|none) ;;
    # A batch has this done in the run of each file.
    auto)
      if (( ${#FILES} == 1 )); then
        if recording_start "$FILE"; then
          set_start "$REPLY"
        else
          [[ -z $WHEN ]] || die "cannot tell when $FILE was recorded;" \
            "give -d \"YYYY-MM-DD HH:MM:SS\" or -d relative"
          warn "cannot tell when $FILE was recorded; using relative cue times"
        fi
      fi ;;
    *) set_start "$WHEN" ;;
  esac
fi

# The tools and the token are checked once, also for a batch: the run of each file gets
# WhisperX's Python on its command line in VTT_TRANSCRIBE_PY, an internal variable that a
# batch ignores and WhisperX does not get.
PY=""
(( ${#FILES} > 1 )) || PY=${VTT_TRANSCRIBE_PY:-}
unset VTT_TRANSCRIBE_PY
if transcribes; then
  if (( DIARIZE )); then
    # The model WhisperX loads: its default, or the last --diarize_model in any form argparse takes.
    MODEL=pyannote/speaker-diarization-community-1
    for (( i = 1; i <= ${#EXTRA}; i++ )); do
      stem=${EXTRA[i]%%=*}
      [[ $stem == --diarize_* && --diarize_model == $stem* ]] || continue
      if [[ $EXTRA[i] == *=* ]]; then MODEL=${EXTRA[i]#*=}; else MODEL=$EXTRA[++i]; fi
    done
    [[ -n $MODEL ]] || die "--diarize_model needs a value"
  fi
  # Everything that is missing is reported at once, with how to install it. ffmpeg is always
  # needed: WhisperX decodes the audio with it.
  if [[ -z $PY ]] && ! command -v whisperx >/dev/null; then missing+=("$(whisperx_missing)"); fi
  command -v ffmpeg >/dev/null ||
    missing+=("ffmpeg not found (WhisperX decodes audio with it). Install it with:${NL}brew install ffmpeg")
  libfiles=(whisperx_run.py)
  [[ $MODE != extract ]] || libfiles+=(voices.py)
  for lf in $libfiles; do
    if [[ ! -f $LIB/$lf ]]; then missing+=("$(lib_missing $lf)"); break; fi
  done
  alt=--no-diarize   # the way out without a token, but -s extract refuses it
  [[ $SPEAKERS != extract ]] || alt=""
  # WhisperX reads the token from the environment; keeping it off argv hides it from `ps`.
  if (( DIARIZE )) && [[ -z ${HF_TOKEN:-} ]]; then
    accept=""
    [[ -e $MODEL ]] || accept=", accept the conditions at${NL}https://huggingface.co/$MODEL"
    missing+=("HF_TOKEN is not set (speaker separation needs it). Create a read token at${NL}https://huggingface.co/settings/tokens$accept, \
then run: export HF_TOKEN=<the token>${alt:+${NL}Or use $alt.}")
  fi
  missing_exit
  if [[ -z $PY ]]; then
    find_py || die "$REPLY"
    if [[ $MODE == extract && $VOICES != off ]]; then check_speaker_embeddings || die "$REPLY"; fi
    # One Python check of the diarization model: the hub's access, for a name, and where the
    # pipeline runs. A pipeline class in a pyannoteai module uploads the audio to pyannoteAI's
    # servers. The name goes into a Python string.
    if (( DIARIZE )); then
      lit=${${MODEL//\\/\\\\}//\'/\\\'}
      # Exit 42: the hub says no (a gated model is a RepositoryNotFoundError too). 44: the
      # config names a pyannoteai pipeline. Python itself never exits 42 or 44; it does exit
      # 2, on a bad option. Any other failure, such as no network or HF_HUB_OFFLINE, leaves
      # it to WhisperX and its cache. A config that is missing or unreadable is WhisperX's to
      # report, too.
      integer hf=0
      "$PY" -P -c "
import os, sys
import yaml
from huggingface_hub import auth_check, hf_hub_download
from huggingface_hub.errors import RepositoryNotFoundError
m = '$lit'
local = os.path.exists(m)
down = 0
if not local:
    try: auth_check(m)
    except RepositoryNotFoundError: sys.exit(42)
    except Exception: down = 1
try:
    p = (os.path.join(m, 'config.yaml') if os.path.isdir(m) else m) if local else hf_hub_download(m, 'config.yaml')
    with open(p) as f: name = yaml.safe_load(f)['pipeline']['name']
    hosted = 'pyannoteai' in str(name).split('.')
except Exception: sys.exit(down)
if hosted: sys.exit(44)
sys.exit(down)" >/dev/null 2>&1 || hf=$?
      (( hf != 42 )) || die "HF_TOKEN has no access to $MODEL;" \
        "accept the model's conditions on huggingface.co with the token's account${alt:+, or use $alt}"
      (( hf != 44 )) || die "$MODEL runs on pyannoteAI's servers, which would upload the audio;" \
        "use a model that runs locally, such as pyannote/speaker-diarization-community-1"
      (( hf == 0 )) || warn "could not reach huggingface.co to check HF_TOKEN's access to $MODEL;" \
        "going on with the models in the cache"
    fi
  fi
fi

JOB=""       # the background run the script waits for: WhisperX, or one file of a batch
MONITOR=""   # the progress lines
WATCHER=""   # ends this run when the batch run that started it has gone
WORK=""
KEEP_WORK=0
VTT=""       # WhisperX's transcript in $WORK
TMPFILES=()  # temporary files next to their targets, removed unless they were moved
DIR="./$RESULT.speakers"
CLAIMED=0    # 1 while this run owns $DIR and has not filled it yet
# Sets REPLY to a new temporary file in the directory of $1, so the final mv is a rename.
tmp_next_to() {
  REPLY=$(mktemp "${1:h}/.${1:t}.XXXXXX") || return 1
  TMPFILES+=("$REPLY")
}
cleanup() {
  setopt local_options no_err_return
  trap '' INT TERM PIPE   # a second Ctrl-C, or a reader that has gone, must not cut it short
  # Waiting makes sure neither writes anything after the script has exited.
  if [[ -n $JOB ]]; then kill $JOB 2>/dev/null; wait $JOB 2>/dev/null; fi
  if [[ -n $MONITOR ]]; then kill $MONITOR 2>/dev/null; wait $MONITOR 2>/dev/null; fi
  if [[ -n $WATCHER ]]; then kill $WATCHER 2>/dev/null; wait $WATCHER 2>/dev/null; fi
  if (( ${#TMPFILES} )); then rm -f "${TMPFILES[@]}"; fi
  if (( CLAIMED )); then rm -rf "$DIR"; fi
  if [[ -n $WORK ]]; then
    if (( ! KEEP_WORK )); then rm -rf "$WORK"
    elif [[ -n $VTT ]]; then warn "the transcript is in $VTT"
    fi
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
# stdout to a reader that has gone, such as | head. Ignored first: on exit zsh writes stdout
# again, and from a function another SIGPIPE would run this trap again, without end.
trap 'trap "" PIPE; exit 141' PIPE

# Prints what to do after an extract of the FILEs given: name the speakers, then merge.
next_steps() {
  local f
  if (( $# == 1 )); then
    print -r -- "Listen to the audio clips and enter the speaker's name in ./${1:t}.vtt.speakers/speakers.txt."
  else
    print -r -- "Listen to the audio clips and enter the speaker's name in each speakers.txt:"
    for f; do print -r -- "  ./${f:t}.vtt.speakers/speakers.txt"; done
  fi
  print -rl -- "Then put the names in the VTT with:" "  ${SCRIPT:t} -s merge -i ${(j: :)${(q+)@}}" \
    "Merge deletes the .speakers directory once all speakers are named. To keep it, use -s merge-keep-files."
  [[ -n $SPEAKERS ]] || print -r -- "(To transcribe without recognizing speakers, use -s none.)"
}

# Options are checked once above; then each file gets its own run, so one failure
# does not stop the rest.
if (( ${#FILES} > 1 )); then
  if transcribes; then
    typeset -A seen   # file name in lower case, as APFS ignores case -> the FILE with that name
    for f in "${FILES[@]}"; do
      [[ -z ${seen[${(L)f:t}]} ]] || die "${seen[${(L)f:t}]} and $f would both write ./${f:t}.vtt"
      seen[${(L)f:t}]=$f
    done
  fi
  integer i=0 rc
  FAILED=()
  EXTRACTED=()   # the files that have clips to listen to
  for f in "${FILES[@]}"; do
    print -r -- "[$(( ++i ))/${#FILES}] $f"
    # In the background, so a signal runs the trap at once (see WhisperX below).
    # VTT_DRIVER_PID: a kill -9 of this run runs no cleanup, so the file's run ends by itself.
    VTT_DRIVER_PID=$$ VTT_TRANSCRIBE_PY=$PY "$SCRIPT" -i "$f" "${OPTS[@]}" &
    JOB=$!
    rc=0
    wait $JOB || rc=$?
    JOB=""
    (( rc == 0 )) || FAILED+=("$f")
    if (( rc == 0 )) && [[ $MODE == extract && -f ./${f:t}.vtt.speakers/speakers.txt ]]; then EXTRACTED+=("$f"); fi
  done
  (( ! ${#EXTRACTED} )) || next_steps "${EXTRACTED[@]}"
  (( ! ${#FAILED} )) || die "${#FAILED} of ${#FILES} files failed: ${(j:, :)FAILED}"
  exit 0
fi

WORK=$(mktemp -d "${${TMPDIR:-/tmp}%/}/vtt-transcribe.XXXXXX") || die "cannot make a temporary directory in ${TMPDIR:-/tmp}"
LOG="$WORK/whisperx.log"

# A cue's timing line, "00:01.000 --> 00:04.500", maybe with cue settings after it.
TIMING='^[0-9:.]+ --> [0-9:.]+( |$)'

# One line per clip: speaker number, clip number, start seconds, duration seconds.
# A turn is a run of cues with the same label; a speaker gets the 2 longest turns
# (the earlier one on a tie; the second only if it lasts 1 s), numbered in time
# order, each lasting 1 s at least (ffmpeg reads -t 0 as no limit) and 10 s at most.
plan_clips() {
  # C locale: printf must write 0.291, not 0,291, which ffmpeg rejects.
  LC_ALL=C awk -v timing="$TIMING" '
    function secs(t,   n, p) {
      n = split(t, p, /[:.]/)
      return (n == 4 ? p[1] * 3600 : 0) + p[n-2] * 60 + p[n-1] + ("0." p[n])
    }
    function flush() {
      if (cur != "") { k++; sp[k] = cur; st[k] = ts; len[k] = te - ts }
      cur = ""
    }
    $0 ~ timing { s = secs($1); e = secs($3); want = 1; next }
    # Only the first label of a cue counts for the clips, and a cue without one ends the turn.
    # --speakers merge differs: it renames the label on every line and counts them all.
    want && match($0, /^\[SPEAKER_[0-9]+\]: /) {
      want = 0
      l = substr($0, 10, RLENGTH - 12) + 1
      if (l == cur) te = e
      else { flush(); cur = l; ts = s; te = e }
    }
    want && !NF { want = 0; flush() }
    END {
      flush()
      for (i = 1; i <= k; i++) if (sp[i] > max) max = sp[i]
      for (n = 1; n <= max; n++) {
        c = 0; split("", pick)
        for (r = 1; r <= 2; r++) {
          best = 0
          for (i = 1; i <= k; i++)
            if (sp[i] == n && !(i in pick) && (best == 0 || len[i] > len[best])) best = i
          if (best && (r == 1 || len[best] >= 1)) pick[best] = 1
        }
        for (i = 1; i <= k; i++)
          if (i in pick) printf "%d %d %.3f %.3f\n", n, ++c, st[i], (len[i] < 1 ? 1 : len[i] < 10 ? len[i] : 10)
      }
    }' "$1"
}

# Cuts the clips into $WORK/speakers and sets NSPEAKERS, NCLIPS and SPEAKER_NUMS, the speakers'
# numbers in order. write_speakers_txt writes the file that names them.
integer NSPEAKERS=0 NCLIPS=0
typeset -a SPEAKER_NUMS=()
cut_clips() {
  local plan stage="$WORK/speakers" spk k start dur last=""
  plan=$(plan_clips "$1")
  [[ -n $plan ]] || return 0
  mkdir -m 700 "$stage"
  while read -r spk k start dur; do
    # -ss before -i seeks in the input; -nostdin keeps ffmpeg off the loop's input.
    ffmpeg -nostdin -v error -ss $start -t $dur -i "$FILE" -vn -c:a libmp3lame -q:a 4 \
      "$stage/speaker $spk, clip $k.mp3" || die "ffmpeg failed on speaker $spk, clip $k"
    NCLIPS+=1
    if [[ $spk != $last ]]; then
      SPEAKER_NUMS+=($spk)
      NSPEAKERS+=1
      last=$spk
    fi
  done <<< $plan
}

# The names the voice library guesses, in GUESSED: speaker number -> "Ann (guess 0.84)". Matches the
# voiceprints of this recording (see write_voiceprints) with $LIBRARY, and writes guesses.json
# next to them. Nothing to match, no library or no guess leaves GUESSED empty without a word; a
# failure warns, and the names stay blank. It never writes the library.
typeset -A GUESSED
match_voices() {
  setopt local_options extended_glob
  local stage="$WORK/speakers" msgs line
  # -L too: a broken symlink is not a missing library but one that cannot be used, a warning.
  [[ -f $stage/voiceprints.json ]] && [[ -e $LIBRARY || -L $LIBRARY ]] || return 0
  # voices.py says 1 problem per line, which become warnings.
  if ! msgs=$("$PY" -P "$LIB/voices.py" match "$stage/voiceprints.json" "$LIBRARY" "$stage/guesses.json" 2>&1); then
    for line in ${(f)msgs}; do warn "voices: $line"; done
    rm -f "$stage/guesses.json"
    return 0
  fi
  for line in ${(f)msgs}; do warn "voices: $line"; done
  if ! msgs=$("$PY" -P "$LIB/voices.py" guess-lines "$stage/guesses.json" 2>&1); then
    for line in ${(f)msgs}; do warn "voices: $line"; done
    rm -f "$stage/guesses.json"
    return 0
  fi
  # Lines of N, name and score, split by tabs; a warning of guess-lines is the same stream.
  for line in ${(f)msgs}; do
    [[ $line == [0-9]##$'\t'*$'\t'[0-9.\|]## ]] || { warn "voices: $line"; continue; }
    GUESSED[${line%%$'\t'*}]="${${line#*$'\t'}%$'\t'*} (guess ${line##*$'\t'})"
  done
  # No guess: nothing changes, and no file about it.
  (( ${#GUESSED} )) || rm -f "$stage/guesses.json"
}

# Prints how many voices the extract found and how many of them the voice library recognized and
# filled in, from GUESSED: such as "Voices: 3 different, 2 recognized from the voice library and
# filled in (Ann, Bob), 1 to name." A near tie counts apart, as "1 of 2 people" (Cy|Di).
voice_summary() {
  local spk name sure=() tie=() parts=() why=""
  for spk in $SPEAKER_NUMS; do
    [[ -n ${GUESSED[$spk]} ]] || continue
    name=${GUESSED[$spk]% \(guess *}
    if [[ $name == *\|* ]]; then tie+=("$name"); else sure+=("$name"); fi
  done
  parts=("$NSPEAKERS different")
  if (( ${#sure} )); then
    parts+=("${#sure} recognized from the voice library and filled in (${(j:, :)sure})")
  elif (( ! ${#tie} )); then
    if [[ $VOICES == off ]]; then why=" (--voices off)"
    elif [[ ! -e $LIBRARY ]]; then why=" (no voice library yet)"
    fi
    parts+=("none recognized from the voice library$why")
  fi
  (( ! ${#tie} )) || parts+=("${#tie} filled in as 1 of 2 people (${(j:, :)tie})")
  (( NSPEAKERS - ${#sure} - ${#tie} == 0 )) || parts+=("$(( NSPEAKERS - ${#sure} - ${#tie} )) to name")
  print -r -- "Voices: ${(j:, :)parts}."
}

# Writes $WORK/speakers/speakers.txt: the header and 1 line per speaker, with the guessed name
# after the colon if there is one.
write_speakers_txt() {
  local spk
  {
    print -rl -- \
      '# Listen to the clips "speaker N, clip M.mp3" in this directory and type each' \
      "# speaker's name after the colon. Speaker N is the label SPEAKER_(N-1) in the VTT."
    (( ${#GUESSED} )) && print -rl -- \
      '# A name with (guess 0.84) was filled in from earlier recordings, with its similarity score;' \
      '# listen to its clips and keep it, or type the right name over it.'
    (( ${#${(M)GUESSED:#*\|*}} )) && print -r -- \
      '# Ann|Bob (guess 0.62|0.58) means it is 1 of the 2: keep the right name, or type another.'
    print -rl -- \
      '# For a speaker you can never name, type ? (the label stays in the VTT). Words like' \
      '# unknown, speaker, guest, a number, . or - count the same. If you are unsure of a' \
      '# name, type it with a ?, such as Ann?. For the same person as speaker N, type =N, or =N? if unsure.' \
      "# Then run: ${SCRIPT:t} -s merge -i ${(q+)FILE}" \
      '# Lines whose first character, after any spaces, is # are comments and are ignored.'
    for spk in $SPEAKER_NUMS; do print -r -- "speaker $spk: ${GUESSED[$spk]}"; done
  } > "$WORK/speakers/speakers.txt"
}

# Writes the speakers' voiceprints, from WhisperX's JSON in $WORK, to $WORK/speakers/voiceprints.json
# (see lib/voices.py). The transcript and the clips matter more than the voiceprints, so a failure
# here only warns.
write_voiceprints() {
  local -a jsons=("$WORK"/*.json(N))
  local msgs line
  integer rc=0
  if (( ${#jsons} == 1 )); then
    # voices.py says 1 problem per line, which become warnings. It exits 0 when it wrote the
    # file, also if it left a speaker out.
    msgs=$("$PY" -P "$LIB/voices.py" voiceprints "$jsons[1]" "$FILE" "$WORK/speakers/voiceprints.json" 2>&1) || rc=$?
  else
    msgs="WhisperX wrote no JSON"
    rc=1
  fi
  for line in ${(f)msgs}; do warn "voiceprints: $line"; done
  (( rc == 0 )) ||
    warn "no voiceprints for $FILE; the transcript and the clips are fine, but this recording cannot be matched or learned from"
}

# A reference to another speaker: =N, or =N? when uncertain. match[1] is N, match[2] the ?s.
REF_RE='^=[[:space:]]*([0-9]+)([[:space:]]*\?+)?$'

# Dies on a name that starts with = and is not =N or =N?, or whose N has more than 9 digits.
check_ref() {
  local digits=N
  [[ $1 == '='* ]] || return 0
  if [[ $1 =~ $REF_RE ]]; then
    (( ${#match[1]##0#} <= 9 )) || die "$dir/speakers.txt: \"$1\" has a speaker number that is too large (at most 9 digits)"
    return 0
  fi
  # A letter first reads as a name, such as =Ann; a digit first as a mistyped =N, such as =1x.
  [[ $1 =~ '^=[[:space:]]*[[:alpha:]]' ]] &&
    die "$dir/speakers.txt: \"$1\" is not =N; for a name, write it without =, such as Ann"
  [[ $1 =~ '([0-9]{1,9})' ]] && digits=${match[1]}
  die "$dir/speakers.txt: \"$1\" is not =N or =N?; for the same person as speaker $digits, type =$digits, or =$digits? if unsure"
}

# Sets REPLY to the VTT that FILE stands for: the VTT itself, its .speakers directory (with a /
# after it from tab completion), or the audio file, whose VTT is in the current directory. The
# files need not exist. The .speakers directory is then "$REPLY.speakers".
vtt_of_file() {
  setopt local_options extended_glob
  REPLY=${${FILE%%/##}%.speakers}
  if [[ $REPLY != *.vtt ]]; then REPLY=./${REPLY:t}.vtt; fi
}

# Teaches the voice library $LIBRARY the speakers of directory $1 as merge_speakers resolved them
# in $WORK/states, also on a merge that exits 1 (see lib/voices.py learn). It prints what was
# learned. Without voiceprints.json, as from an older extract, there is nothing to learn. It
# never fails the merge: a problem, such as no WhisperX to run it, is a warning.
learn_voices() {
  local line
  [[ $VOICES != off && -f $1/voiceprints.json ]] || return 0
  if [[ -z $PY ]] && ! find_py; then warn "voices: nothing learned, as learning needs WhisperX's Python: $REPLY"; return 0; fi
  [[ -f $LIB/voices.py ]] || { warn "voices: nothing learned: $LIB/voices.py not found"; return 0; }
  # The report goes to stdout as it is; voices.py's warnings, 1 per line, become ours.
  "$PY" -P "$LIB/voices.py" learn "$1/voiceprints.json" "$1/guesses.json" "$WORK/states" "$LIBRARY" \
    2> "$WORK/learn.err" || true
  for line in ${(f)"$(<$WORK/learn.err)"}; do warn "voices: $line"; done
}

# Writes the VTT again with the names in speakers.txt on the labels. It starts from the
# copy --speakers extract keeps, so a name can be corrected and merged again. An unknown
# name leaves its label in the VTT and counts as done. "=N" is the name of speaker N, and
# "=N?" is that name with a ? when it is a real one.
merge_speakers() {
  setopt local_options extended_glob
  local vtt dir src line name n verb t tmp state
  integer named=0 total=0 unknown=0 uncertain=0 nlabels ref_uncertain
  local -a chain counts read_unknown noname noline choice
  local -A names labeled
  vtt_of_file
  vtt=$REPLY
  dir="$vtt.speakers"
  # A full merge deletes the directory; labels of unknown speakers stay in the VTT. Labels
  # without a directory can also mean the VTT was never extracted, so say only what is known.
  if [[ ! -e $dir ]]; then
    [[ -f $vtt ]] || die "no such file: $vtt"
    nlabels=$(awk '/^\[SPEAKER_[0-9]+\]: / { if (!($1 in seen)) k++; seen[$1] } END { print k + 0 }' "$vtt")
    # No labels left: a name on a label, such as [Ann]: , shows a merge, as WhisperX writes none.
    if (( nlabels )); then
      (( nlabels == 1 )) && verb="speaker has" || verb="speakers have"
      print -r -- "Nothing to merge: there is no $dir; $nlabels $verb no name in $vtt"
    elif grep -q '^\[[^]]*\]: ' "$vtt"; then
      print -r -- "Already merged: $vtt"
    else
      print -r -- "Nothing to merge: no speaker labels in $vtt"
    fi
    return 0
  fi
  [[ -f $dir/speakers.txt ]] || die "no such file: $dir/speakers.txt"
  # original.vtt is enough: the VTT may be gone.
  src=$vtt
  if [[ -f $dir/original.vtt ]]; then src=$dir/original.vtt; fi
  [[ -f $src ]] || die "no such file: $vtt"

  : > "$WORK/names"
  : > "$WORK/states"
  integer lineno=0
  while IFS= read -r line || [[ -n $line ]]; do
    line=${line%$'\r'}
    (( lineno++ )) || line=${line#$'\xef\xbb\xbf'}   # a UTF-8 BOM, which some editors save
    [[ $line =~ '^[[:space:]]*($|#)' ]] && continue   # blank or comment; a # after the colon is part of a name
    [[ $line =~ '^[[:space:]]*speaker[[:space:]]+([0-9]+):[[:space:]]*(.*)$' ]] ||
      die "$dir/speakers.txt: want \"speaker N: name\", got: $line"
    (( ${#match[1]##0#} <= 9 )) || die "$dir/speakers.txt: speaker number too large (at most 9 digits): $line"
    n=$(( 10#$match[1] ))
    name=${match[2]%%[[:space:]]#}
    # "Ann (guess 0.84)" is the name Ann; "Ann (HR)" and "Ann (guess)" are names as typed.
    [[ $name =~ $GUESS_RE ]] && name=${name[1,MBEGIN-1]}
    check_ref "$name"
    (( n >= 1 )) || die "$dir/speakers.txt: speakers count from 1, got: $line"
    (( ! ${+names[$n]} )) || die "$dir/speakers.txt: speaker $n appears twice"
    names[$n]=$name
  done < "$dir/speakers.txt"

  # The speakers are the labels in the VTT, by number; a line without a label names nobody.
  for line in $(awk '/^\[SPEAKER_[0-9]+\]: / { l = substr($0, 2, index($0, "]") - 2); print substr(l, 9) + 1 ":" l }' "$src"); do
    labeled[${line%%:*}]=${line#*:}
  done
  total=${#labeled}
  for n in ${(kno)labeled}; do (( ${+names[$n]} )) || noline+=($n); done
  for n in ${(kno)names}; do
    name=$names[$n]
    chain=($n)
    ref_uncertain=0
    while [[ $name =~ $REF_RE ]]; do
      t=$(( 10#$match[1] ))
      [[ -n $match[2] ]] && ref_uncertain=1
      (( ${+names[$t]} )) || die "$dir/speakers.txt: speaker ${chain[-1]} is the same as speaker $t, which is not in the file"
      if (( ${chain[(Ie)$t]} )); then
        (( t == chain[-1] )) && die "$dir/speakers.txt: speaker $t is the same as itself"
        die "$dir/speakers.txt: speakers refer to each other in a circle: ${(j: = :)${(@)chain/#/speaker }} = speaker $t"
      fi
      chain+=($t)
      name=$names[$t]
    done
    (( ${+labeled[$n]} )) || continue
    if [[ -z $name ]]; then
      state=blank; noname+=($n)
    elif [[ $name == *'|'* ]]; then
      # "Ann|Bob" is a choice between 2 names, not a name: it is not named yet, whatever follows it.
      state=choice; choice+=("speaker $n has $(( ${#name//[^|]/} + 1 )) candidates ($name); keep 1 name")
    else
      classify_name $name
      state=$REPLY
      # A =N? makes a real name uncertain; an unknown name and an uncertain one stay as they are.
      if (( ref_uncertain )) && [[ $state == named ]]; then name+='?'; state=uncertain; fi
    fi
    # What the voice library learns from (see learn_voices): label, state and resolved name.
    print -r -- "$labeled[$n]"$'\t'"$state"$'\t'"$name" >> "$WORK/states"
    case $state in
      unknown) unknown+=1; read_unknown+=("speaker $n (\"$names[$n]\")") ;;
      uncertain|named)
        [[ $state == named ]] || uncertain+=1
        named+=1
        # The name travels in a file, not in awk -v or sub(): both would read & and \ as special.
        print -r -- "$n"$'\t'"$name" >> "$WORK/names" ;;
    esac
  done

  # Before the VTT is written: a real name read as unknown shows here.
  (( ${#read_unknown} )) && print -r -- "Read as unknown: ${(j:, :)read_unknown}"
  # Same directory as the VTT, so the final mv is a rename.
  tmp_next_to "$vtt" || die "cannot write next to $vtt"
  tmp=$REPLY
  chmod $(/usr/bin/stat -f %Lp "$vtt" 2>/dev/null || /usr/bin/stat -f %Lp "$src") "$tmp"
  awk -v map="$WORK/names" '
    BEGIN {
      while ((getline line < map) > 0) {
        t = index(line, "\t")
        name[substr(line, 1, t - 1) + 0] = substr(line, t + 1)
      }
    }
    match($0, /^\[SPEAKER_[0-9]+\]: /) {
      n = substr($0, 10, RLENGTH - 12) + 1
      if (n in name) $0 = "[" name[n] "]: " substr($0, RLENGTH + 1)
    }
    { print }' "$src" > "$tmp" || die "could not rewrite $vtt"
  mv -f "$tmp" "$vtt"
  TMPFILES=()
  (( uncertain )) && counts+=("$uncertain uncertain")
  (( unknown )) && counts+=("$unknown unknown")
  print -r -- "Wrote: $vtt with $named of $total speakers named${${(j:, :)counts}:+, ${(j:, :)counts}}"
  learn_voices "$dir"

  if (( ${#noname} )); then
    (( ${#noname} == 1 )) && verb=has || verb=have
    warn "${(j:, :)${(@)noname/#/speaker }} $verb no name yet; type it in $dir/speakers.txt and merge again"
  fi
  for line in $choice; do warn "$line and merge again"; done
  if (( ${#noline} == 1 )); then
    warn "speaker $noline has no line in $dir/speakers.txt; add \"speaker $noline: \", type the name after the colon and merge again"
  elif (( ${#noline} )); then
    warn "${(j:, :)${(@)noline/#/speaker }} have no line in $dir/speakers.txt;" \
      "add ${(j:, :)${(@)noline/(#m)*/\"speaker $MATCH: \"}}, type each name after its colon and merge again"
  fi
  (( ! ${#noname} && ! ${#noline} && ! ${#choice} )) || exit 1
  if [[ $MODE == merge ]]; then
    rm -rf "$dir"
    print -r -- "Removed: $dir"
  fi
}

# The time functions of awk: milliseconds of a [HH:]MM:SS.mmm time, and a time shifted by D ms.
# A shift to before 00:00:00.000 sets bad.
AWK_TIME='
  function ms(t,   n, p) {
    n = split(t, p, /[:.]/)
    return ((n == 4 ? p[1] * 60 : 0) + p[n-2]) * 60000 + p[n-1] * 1000 + p[n]
  }
  function clock(t, d,   v) {
    v = ms(t) + d
    if (v < 0) { bad = 1; return t }
    return sprintf("%02d:%02d:%02d.%03d", int(v / 3600000), int(v / 60000) % 60, int(v / 1000) % 60, v % 1000)
  }'

# Writes $1 with every timing line moved by $2 ms (none if empty) and the first line set to $3
# (kept if empty). WhisperX writes [HH:]MM:SS.mmm; past midnight the hours go on as 24, 25, ...
# The cue settings after the times stay as they are. Fails when a cue would start before 0.
shift_times() {
  awk -v delta="$2" -v header="$3" -v timing="$TIMING" "$AWK_TIME"'
    NR == 1 && header != "" { $0 = header }
    delta != "" && $0 ~ timing {
      rest = $0
      sub(/^[0-9:.]+ --> [0-9:.]+/, "", rest)
      $0 = clock($1, delta) " --> " clock($3, delta) rest
    }
    { print }
    END { exit bad }' "$1"
}

# Moves every cue of the VTT, and of original.vtt next to it, by the same amount, so that the
# first cue is at START_DATE START_SECS. Nothing is written unless every file can be.
set_date() {
  local vtt dir header="" first when t tmp
  integer i
  local -a targets tmps
  vtt_of_file
  vtt=$REPLY
  dir=$vtt.speakers
  # The VTT may be gone: original.vtt then has the first cue.
  [[ -f $vtt ]] && targets+=("$vtt")
  [[ -f $dir/original.vtt ]] && targets+=("$dir/original.vtt")
  (( ${#targets} )) || die "no such file: $vtt"
  first=$(awk -v timing="$TIMING" "$AWK_TIME"'$0 ~ timing { printf "%d", ms($1); exit }' "$targets[1]")
  [[ -n $first ]] || die "no cues in $targets[1]"
  if [[ $SET_WHEN == relative ]]; then header=WEBVTT
  elif [[ -n $START_DATE ]]; then header="WEBVTT - $START_DATE"
  fi
  for t in "${targets[@]}"; do
    tmp_next_to "$t" || die "cannot write next to $t"
    tmps+=("$REPLY")
    chmod $(/usr/bin/stat -f %Lp "$t") "$REPLY"
    shift_times "$t" $(( START_SECS * 1000 - first )) "$header" > "$REPLY" ||
      die "$t: the cues would start before 00:00:00.000; nothing was written"
  done
  for (( i = 1; i <= ${#targets}; i++ )); do
    mv -f "$tmps[i]" "$targets[i]" || die "could not write $targets[i]"
    print -r -- "Wrote: $targets[i]"
  done
  TMPFILES=()
  printf -v when '%02d:%02d:%02d.000' $(( START_SECS / 3600 )) $(( START_SECS / 60 % 60 )) $(( START_SECS % 60 ))
  print -r -- "The first cue is now at ${START_DATE:+$START_DATE }$when"
}

if [[ $MODE == merge* ]]; then
  merge_speakers
  exit 0
elif [[ $MODE == set-date ]]; then
  set_date
  exit 0
fi

# mkdir claims the directory: of 2 runs of the same file only 1 gets past here. With
# --force the earlier directory stays until the new VTT is written, and is claimed then. Mode
# 700, whatever the umask: it holds voiceprints and clips of people's voices.
if [[ $MODE == extract ]] && (( ! FORCE )); then
  if ! mkdir -m 700 "$DIR" 2>/dev/null; then
    [[ ! -e $DIR ]] || die "$DIR exists; another run of ${FILE} may be busy with it"
    die "cannot make $DIR"
  fi
  CLAIMED=1
fi

DIARIZE_ARGS=()
if (( DIARIZE )); then DIARIZE_ARGS=(--diarize); fi
# An extract also wants the speakers' voiceprints, which WhisperX writes into its JSON; "all" is
# the only way to get that and the VTT from 1 run. With --voices off it wants none, so that no
# voiceprint of the recording is written and a later merge cannot learn it.
FORMAT_ARGS=(--output_format vtt)
if [[ $MODE == extract && $VOICES != off ]]; then FORMAT_ARGS=(--output_format all --speaker_embeddings); fi

# lib/whisperx_run.py runs WhisperX's command line (see its header). Defaults come first: with
# repeated options argparse keeps the last one, so EXTRA wins. -P keeps the current directory off
# the module path.
CMD=("$PY" -P "$LIB/whisperx_run.py" $DEVICE $$ "$FILE"
  --model large-v3
  --output_dir "$WORK" "${FORMAT_ARGS[@]}" --print_progress True
  "${DIARIZE_ARGS[@]}" "${EXTRA[@]}")

# Python warnings (torchcodec/FFmpeg, std() degrees of freedom) are noise here; real errors still show.
# An operation the Apple GPU lacks then runs on the CPU, instead of failing.
export PYTHONWARNINGS=ignore PYTHONUNBUFFERED=1 PYTORCH_ENABLE_MPS_FALLBACK=1 PYANNOTE_METRICS_ENABLED=false

# The steps WhisperX goes through: the key log_state reports, and the name shown.
STEP_KEYS=(loading transcribing aligning)
STEP_NAMES=("loading models" "transcribing" "aligning words")
if (( DIARIZE )); then
  STEP_KEYS+=(turns voices)
  STEP_NAMES+=("identifying speakers: finding speech turns" "identifying speakers: comparing voices")
fi

# The current step in the log, its percentage if it reported one yet, and the device the
# wrapper chose, if it did yet: "transcribing|42.5|GPU: mps". Speaker separation has 2
# phases of 50% each.
log_state() {
  LC_ALL=C awk '
    /^Device: /                { v = substr($0, 9) }
    /Performing transcription/ { s = "transcribing"; p = "" }
    /Performing alignment/     { s = "aligning"; p = "" }
    /Performing diarization/   { s = "turns"; p = "" }
    /Progress: [0-9.]+%/       { p = substr($0, index($0, "Progress: ") + 10) + 0 }
    /^Diarize progress: /      {
      d = $3 + 0
      s = d < 50 ? "turns" : "voices"
      p = d < 50 ? d * 2 : (d - 50) * 2
    }
    END { print (s == "" ? "loading" : s) "|" p "|" v }' "$LOG"
}

mmss() { printf '%d:%02d' $(( $1 / 60 )) $(( $1 % 60 )); }

# Runs until signalled: USR1 when WhisperX succeeded, TERM otherwise, or until the script
# has gone. On a terminal it shows every step on its own line, done steps with their
# time, the current one with its percentage, time left and time so far, the rest dimmed.
# Elsewhere it prints one line per step as the step starts.
show_progress() {
  local key pct dev text stop=""
  local -a began=($SECONDS)   # began[i]: when step i started
  integer n=${#STEP_KEYS} cur=1 next i left drawn=0
  trap 'stop=done' USR1
  trap 'stop=failed' TERM
  [[ -t 2 ]] || print -ru2 -- "$STEP_NAMES[1] (0:00)"
  while [[ $stop != failed ]]; do
    if [[ $stop == done ]]; then
      began[n+1]=$SECONDS   # the last step ends now
      cur=n+1
    else
      IFS='|' read -r key pct dev <<< "$(log_state)"
      if [[ -n $dev && $STEP_NAMES[1] != *\(* ]]; then
        STEP_NAMES[1]+=" ($dev)"
        [[ -t 2 ]] || print -ru2 -- "device: $dev"
      fi
      next=${STEP_KEYS[(ie)$key]}   # n + 1 for an unknown or empty key: no change
      if (( next > cur && next <= n )); then
        # A step WhisperX skipped starts and ends now.
        while (( cur < next )); do began[++cur]=$SECONDS; done
        [[ -t 2 ]] || print -ru2 -- "$STEP_NAMES[cur] ($(mmss $(( SECONDS - began[1] ))))"
      fi
    fi
    if [[ -t 2 ]]; then
      (( drawn )) && print -nu2 $'\e['$n'A'
      drawn=1
      for (( i = 1; i <= n; i++ )); do
        if (( i < cur )); then
          text="✓ ${(r:44:)STEP_NAMES[i]} $(mmss $(( began[i+1] - began[i] )))"
        elif (( i == cur )); then
          text="▸ ${(r:44:)STEP_NAMES[i]}"
          if [[ -n $pct ]]; then
            text+=" ${pct%.*}%,"
            # Assumes the step keeps the pace it had so far.
            if (( pct >= 1 && pct < 100 )); then
              left=$(( (SECONDS - began[i]) * (100 - pct) / pct ))
              text+=" about $(mmss $left) left,"
            fi
          fi
          text+=" $(mmss $(( SECONDS - began[i] ))) so far"
        else
          text=$'  \e[2m'"$STEP_NAMES[i]"$'\e[0m'
        fi
        print -ru2 -- $'\r\e[K'"$text"
      done
    fi
    (( cur <= n )) || return 0   # all done, and drawn so
    # A kill -9 of the script sends no signal here; $$ is the script's pid in this subshell too.
    kill -0 $$ 2>/dev/null || return 0
    # wait, unlike sleep, returns as soon as a signal comes in.
    sleep 1 & wait $! || true
  done
}

# A batch run passes its pid. After a kill -9 of it, which runs no cleanup, this run ends as
# if it got a TERM: its cleanup stops WhisperX and no VTT is written.
if [[ -n $VTT_DRIVER_PID ]]; then
  (
    trap - EXIT
    trap 'exit 0' TERM
    while kill -0 $VTT_DRIVER_PID 2>/dev/null; do
      kill -0 $$ 2>/dev/null || exit 0   # $$ is this run's pid in the subshell too
      sleep 1 & wait $! || true
    done
    kill $$
  ) &
  WATCHER=$!
fi

# One WhisperX on the GPU at a time, across runs: two at once can hang the Apple GPU's driver,
# and macOS then kills WindowServer, which ends the login session. The lock belongs to this
# process, not to WhisperX, and goes when it unlocks or exits; WhisperX ends by itself within
# a second of a kill -9 of this run. The lock file is in the user's temporary directory as macOS
# assigns it, not in $TMPDIR, which a shell may have changed or not set; the tests give their
# own in VTT_GPU_LOCK, an internal variable. Without --cpu the device may still turn out to be
# the CPU, on a Mac without a GPU that WhisperX supports, and such runs wait for each other too.
GPU_FD=""
if [[ $DEVICE != cpu ]]; then
  GPU_LOCK=${VTT_GPU_LOCK:-$(getconf DARWIN_USER_TEMP_DIR)vtt-transcribe-gpu.lock}
  : >> "$GPU_LOCK" || die "cannot write the GPU lock $GPU_LOCK"
  if ! zsystem flock -t 0 -f GPU_FD "$GPU_LOCK" 2>/dev/null; then
    warn "waiting for another transcription to finish with the GPU"
    # Polled, not a blocking flock: the trap of a Ctrl-C or kill runs only between commands,
    # and wait, unlike sleep, returns as soon as a signal comes in.
    until zsystem flock -t 0 -f GPU_FD "$GPU_LOCK" 2>/dev/null; do sleep 1 & wait $! || true; done
  fi
fi

# WhisperX runs in the background and the script waits for it: zsh runs a trap only
# once the foreground command has ended, but at once during wait. On Ctrl-C or kill
# the cleanup then stops WhisperX.
if (( VERBOSE )); then
  "${CMD[@]}" &
else
  : > "$LOG"
  show_progress &
  MONITOR=$!
  "${CMD[@]}" > "$LOG" 2>&1 &
fi
JOB=$!
integer rc=0
wait $JOB || rc=$?
JOB=""
if [[ -n $GPU_FD ]]; then zsystem flock -u $GPU_FD; GPU_FD=""; fi
if (( rc )); then
  if [[ -n $MONITOR ]]; then kill $MONITOR 2>/dev/null || true; wait $MONITOR 2>/dev/null || true; MONITOR=""; fi
  # Exit 43 of the wrapper: --gpu without a GPU it can use. A usage error, so no log and no tail.
  if (( rc == 43 )); then die "--gpu: no CUDA or Apple GPU (MPS) found that WhisperX supports"; fi
  (( ! VERBOSE )) || die "whisperx failed"
  tail -n 30 "$LOG" >&2
  KEEP_WORK=1
  die "whisperx failed, full log: $LOG"
fi
# The transcript is done, so until ./$RESULT is written any failure keeps $WORK.
KEEP_WORK=1
if (( ! VERBOSE )); then
  kill -USR1 $MONITOR 2>/dev/null || true; wait $MONITOR 2>/dev/null || true; MONITOR=""
fi

VTTS=("$WORK"/*.vtt(N))
if (( ${#VTTS} != 1 )); then
  (( ! VERBOSE )) || { KEEP_WORK=0; die "no VTT written"; }   # --verbose writes no log to keep
  die "no VTT written, see $LOG"
fi
VTT=$VTTS[1]   # relative cue times, which the clips are cut at

# A temporary file in the current directory makes the final mv a rename.
tmp_next_to "./$RESULT" || die "cannot write in the current directory"
chmod $(/usr/bin/stat -f %Lp "$VTT") "$REPLY"
# Without --date this copies the VTT as it is.
shift_times "$VTT" "${START_SECS:+$(( START_SECS * 1000 ))}" "${START_DATE:+WEBVTT - $START_DATE}" > "$REPLY" ||
  die "could not write ./$RESULT"
mv -f "$REPLY" "./$RESULT" || die "could not write ./$RESULT"
TMPFILES=()
KEEP_WORK=0
# The earlier names were for the transcript just replaced, so they go now, even if cutting the clips fails.
if (( FORCE )); then
  rm -rf "$DIR" || warn "could not remove $DIR"
  if [[ $MODE == extract ]]; then mkdir -m 700 "$DIR" || die "could not make $DIR"; CLAIMED=1; fi
fi
print -r -- "Wrote: ./$RESULT"
if [[ $MODE == extract ]]; then
  cut_clips "$VTT"
  if (( NSPEAKERS )); then
    if [[ $VOICES != off ]]; then
      write_voiceprints
      match_voices
    fi
    write_speakers_txt
    # The VTT before any names, which --speakers merge starts from every time.
    cp "./$RESULT" "$WORK/speakers/original.vtt" && mv "$WORK/speakers/"* "$DIR/" ||
      die "could not move the clips into $DIR"
    CLAIMED=0
    print -r -- "Wrote: $NCLIPS clips of $NSPEAKERS speakers to $DIR/"
    voice_summary
    # A batch says what to do next once, for all its files, at the end; the run of 1 file of a
    # batch knows it is one by VTT_DRIVER_PID, which the batch gives it for the kill -9 watcher.
    [[ -n $VTT_DRIVER_PID ]] || next_steps "$FILE"
  else
    rmdir "$DIR"
    CLAIMED=0
    warn "no speaker labels in ./$RESULT, so no clips were cut"
  fi
fi
