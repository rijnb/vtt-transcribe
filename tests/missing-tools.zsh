#!/bin/zsh -f
# The missing-tools report: everything missing at once, with how to install it, exit 1.
source ${0:A:h}/lib.zsh
export FAKE_ARGV=$W/n5.argv FAKE_HFLOG=$W/n5.hf
go() { rm -f $FAKE_ARGV $FAKE_HFLOG; $T "$@" </dev/null >out 2>err; rc=$?; }
fresh n5; : > a.mp3; : > b.mp3

# no whisperx, no ffmpeg, no uv, no token: all reported once
PATH=/usr/bin:/bin HF_TOKEN= go -i a.mp3
check "everything missing: 1 report, rc 1" '(( rc == 1 )) && (( $(grep -c "cannot start, missing" err) == 1 ))'
check "  whisperx is named, with uv first" 'grep -q "^  whisperx not found, and uv" err && grep -q "brew install uv" err && grep -q "https://docs.astral.sh/uv/getting-started/installation/" err && grep -q "uv tool install --python 3.12 whisperx" err'
check "  ffmpeg is named, with brew" 'grep -q "^  ffmpeg not found" err && grep -q "brew install ffmpeg" err'
check "  HF_TOKEN is named, with the token page, the model page and export" 'grep -q "^  HF_TOKEN is not set" err && grep -q "https://huggingface.co/settings/tokens" err && grep -q "https://huggingface.co/pyannote/speaker-diarization-community-1" err && grep -q "export HF_TOKEN=" err'
check "  nothing ran: no access check, no VTT" '[[ ! -f $FAKE_HFLOG && ! -e a.mp3.vtt && ! -f $FAKE_ARGV ]]'

# uv present: just the whisperx line, without the uv advice
mkdir -p uvbin; print '#!/bin/sh' > uvbin/uv; chmod +x uvbin/uv
PATH=$PWD/uvbin:/usr/bin:/bin HF_TOKEN=x go -i a.mp3
check "uv found: whisperx not found with the install command only" '(( rc == 1 )) && grep -q "^  whisperx not found. Install it with:" err && ! grep -q "brew install uv" err && grep -q "^  ffmpeg not found" err && ! grep -q "HF_TOKEN" err'

# each one alone
PATH=$STUBS/no-ffmpeg:/usr/bin:/bin go -i a.mp3
check "only ffmpeg missing, plain transcription: reported (ffmpeg is always needed)" '(( rc == 1 )) && grep -q "^  ffmpeg not found" err && ! grep -q "whisperx not found\|HF_TOKEN" err'
PATH=$STUBS/no-ffmpeg:/usr/bin:/bin go -i a.mp3 --no-diarize
check "only ffmpeg missing, --no-diarize: reported all the same" '(( rc == 1 )) && grep -q "^  ffmpeg not found" err'
HF_TOKEN= go -i a.mp3
check "only the token missing" '(( rc == 1 )) && grep -q "^  HF_TOKEN is not set" err && ! grep -q "ffmpeg\|whisperx not" err && [[ ! -f $FAKE_HFLOG ]]'
check "  the token hint has a comma before \"then run:\" (default model)" 'grep -q "speaker-diarization-community-1, then run: export HF_TOKEN" err'
check "  and says --no-diarize is the way out" 'grep -q "^    Or use --no-diarize\.$" err'
# -s extract refuses --no-diarize, so its messages do not suggest it.
HF_TOKEN= go -i a.mp3 -s extract
check "extract, no token: no --no-diarize advice" '(( rc == 1 )) && grep -q "^  HF_TOKEN is not set" err && ! grep -q -- "--no-diarize" err'
FAKE_HF_RC=42 go -i a.mp3 -s extract
check "extract, no access: no --no-diarize advice" '(( rc == 1 )) && grep -q "no access to pyannote/speaker-diarization-community-1; accept .* account$" err && ! grep -q -- "--no-diarize" err'
FAKE_HF_RC=42 go -i a.mp3
check "plain, no access: the --no-diarize advice" '(( rc == 1 )) && grep -q "no access to .* account, or use --no-diarize$" err'
rm -rf -- a.mp3.vtt*(N)
HF_TOKEN= go -i a.mp3 --diarize_model pyannote/speaker-diarization-3.1
check "the token hint names the diarize model in use" '(( rc == 1 )) && grep -q "https://huggingface.co/pyannote/speaker-diarization-3.1" err'
mkdir -p localmodel
HF_TOKEN= go -i a.mp3 --diarize_model localmodel
check "a local model needs no conditions, only the token" '(( rc == 1 )) && grep -q "^  HF_TOKEN is not set" err && ! grep -q "accept the conditions" err'
check "  and a comma before \"then run:\" there, too" 'grep -q "huggingface.co/settings/tokens, then run: export HF_TOKEN" err'
HF_TOKEN= go -i a.mp3 --no-diarize
check "--no-diarize: no token needed" '(( rc == 0 )) && [[ -f a.mp3.vtt ]]'
rm -f a.mp3.vtt
# batch: reported once, before any file
PATH=/usr/bin:/bin HF_TOKEN= go -i a.mp3 b.mp3
check "batch: 1 report before the first file" '(( rc == 1 )) && (( $(grep -c "cannot start" err) == 1 )) && ! grep -q "^\[1/2\]" out'
# the network check comes only after the tools pass
FAKE_HF_RC=42 PATH=/usr/bin:/bin go -i a.mp3
check "the token access check runs only when everything is there" '(( rc == 1 )) && grep -q "cannot start, missing" err && ! grep -q "no access to" err && [[ ! -f $FAKE_HFLOG ]]'
FAKE_HF_RC=42 go -i a.mp3
check "  and when it is, a refused token is reported" '(( rc == 1 )) && grep -q "no access to pyannote" err && [[ -f $FAKE_HFLOG ]]'
# merge modes need none
fresh n5m; : > a.mp3.vtt; mkdir a.mp3.vtt.speakers; print 'speaker 1: A' > a.mp3.vtt.speakers/speakers.txt
for m in merge merge-keep-files; do
  PATH=/usr/bin:/bin HF_TOKEN= go -s $m -i a.mp3
  check "-s $m needs no tools, no token" '(( rc == 0 ))'
  mkdir -p a.mp3.vtt.speakers; print 'speaker 1: A' > a.mp3.vtt.speakers/speakers.txt
done
# the first line of the message names the script
fresh n5z; : > a.mp3
PATH=/usr/bin:/bin HF_TOKEN= go -i a.mp3 --no-diarize
check "the report starts with the script's name" 'grep -q "^${T:t}: cannot start, missing:" err'
