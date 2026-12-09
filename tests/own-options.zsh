#!/bin/zsh -f
# The script's own options in the forms it does not take (--date=..., a bare --), and the WhisperX
# options that would print something and exit (--version, --python-version): all refused while
# the arguments are read, before any tool or network check and before WhisperX runs.
source ${0:A:h}/lib.zsh
export FAKE_ARGV=$W/own.argv FAKE_HFLOG=$W/own.hf
fresh own; : > a.mp3
# The tools and the token are all missing here, so a check that ran first would say "cannot start".
go() { rm -f $FAKE_ARGV $FAKE_HFLOG; PATH=/usr/bin:/bin HF_TOKEN= $T "$@" </dev/null >out 2>err; rc=$?; }
untouched() { [[ ! -f $FAKE_ARGV && ! -f $FAKE_HFLOG && ! -e a.mp3.vtt ]] && ! grep -q "cannot start" err; }

# refuse NAME MESSAGE ARGS...: rc 1, MESSAGE on stderr, and nothing else happened
refuse() {
  local name=$1 msg=$2; shift 2
  go "$@"
  check "$name: refused with \"$msg\"" '(( rc == 1 )) && grep -qF -- "${T:t}: $msg" err && untouched'
}
refuse "--version first"     "--version: this script transcribes; run whisperx --version for WhisperX's version" --version -i a.mp3
refuse "--version last"      "--version: this script transcribes; run whisperx --version for WhisperX's version" -i a.mp3 --version
refuse "-V"                  "-V: this script transcribes; run whisperx -V for WhisperX's version" -i a.mp3 -V
refuse "--python-version"    "--python-version: this script transcribes; run whisperx --python-version for WhisperX's version" --python-version -i a.mp3
refuse "-P"                  "-P: this script transcribes; run whisperx -P for WhisperX's version" -P -i a.mp3
refuse "-v without a value"  "-v needs a value" -i a.mp3 -v
refuse "-v with a merge, no value" "-v needs a value" -s merge -i a.mp3 -v
refuse "--vers (a prefix)"   "--vers: this script transcribes" -i a.mp3 --vers
refuse "--py (a prefix)"     "--py: this script transcribes" -i a.mp3 --py

refuse "--date=relative"     "--date=relative: write --date relative" --date=relative -i a.mp3
refuse "--date=2026-01-02 10:00:00" "--date=2026-01-02 10:00:00: write --date 2026-01-02 10:00:00" -i a.mp3 '--date=2026-01-02 10:00:00'
refuse "--speakers=extract"  "--speakers=extract: write --speakers extract" --speakers=extract -i a.mp3
refuse "--input=a.mp3"       "--input=a.mp3: write --input a.mp3" --input=a.mp3
refuse "--date= (empty)"     "--date=: write --date VALUE" --date= -i a.mp3
refuse "-d=relative"         "-d=relative: write -d relative" -d=relative -i a.mp3
refuse "-drelative"          "-drelative: write -d relative" -drelative -i a.mp3
refuse "-d= (empty)"         "-d=: write -d VALUE" -d= -i a.mp3
refuse "-s=extract"          "-s=extract: write -s extract" -s=extract -i a.mp3
refuse "-sextract"           "-sextract: write -s extract" -sextract -i a.mp3
refuse "-i=a.mp3"            "-i=a.mp3: write -i a.mp3" -i=a.mp3
refuse "-ia.mp3"             "-ia.mp3: write -i a.mp3" -ia.mp3
refuse "--voices=off"        "--voices=off: write --voices off" -i a.mp3 --voices=off
refuse "--voices=list"       "--voices=list: write --voices list" --voices=list
refuse "-voff"               "-voff: write -v off" -i a.mp3 -voff
refuse "-vlist"              "-vlist: write -v list" -vlist
refuse "-v=list"             "-v=list: write -v list" -v=list
for p in verb verbo verbos; do
  refuse "--$p (a prefix of --verbose)" "--$p: write --verbose" --$p -i a.mp3
done
refuse "--verb=1"            "--verb: write --verbose" -i a.mp3 --verb=1
for flag in verbose cpu gpu force no-diarize; do
  refuse "--$flag=1"         "--$flag=1: --$flag takes no value" -i a.mp3 --$flag=1
done
refuse "a bare -- before -i" "--: put input files after -i; a name that starts with - is given as ./-name" -- -i a.mp3
refuse "a bare -- after a file" "--: put input files after -i" -i a.mp3 -- b.mp3

# what stays allowed
rm -f $FAKE_ARGV; $T -i a.mp3 --language=nl --no-diarize </dev/null >out 2>err; rc=$?
check "a WhisperX option in = form is still passed on" '(( rc == 0 )) && grep -qx -- "--language=nl" $FAKE_ARGV'

rm -f a.mp3.vtt
# An abbreviation of the script's own long options is refused, also where WhisperX would read it
# as an option of its own (--speak is its --speaker_embeddings, which takes no value).
for pair in --inp:--input --inpu:--input --sp:--speakers --spe:--speakers --speak:--speakers --speaker:--speakers \
            --da:--date --dat:--date --fo:--force --for:--force --forc:--force --no-:--no-diarize --no-d:--no-diarize \
            --no-diariz:--no-diarize --cp:--cpu --gp:--gpu --he:--help --hel:--help \
            --vo:--voices --voi:--voices --voic:--voices --voice:--voices; do
  refuse "${pair%:*} (an abbreviation of ${pair#*:})" "${pair%:*}: write ${pair#*:}" -i a.mp3 ${pair%:*}
done
refuse "--speak=extract"     "--speak: write --speakers" --speak=extract -i a.mp3
refuse "--speak extract"     "--speak: write --speakers" --speak extract -i a.mp3
refuse "--voi list"          "--voi: write --voices" --voi list

# what stays allowed: WhisperX's own options in full, also those that start like ours
rm -f a.mp3.vtt
rm -f $FAKE_ARGV; $T -i a.mp3 --no-diarize --speaker_embeddings --initial_prompt hello </dev/null >out 2>err; rc=$?
check "--speaker_embeddings and --initial_prompt in full are passed on" \
  '(( rc == 0 )) && grep -qx -- --speaker_embeddings $FAKE_ARGV && grep -qx -- --initial_prompt $FAKE_ARGV'
