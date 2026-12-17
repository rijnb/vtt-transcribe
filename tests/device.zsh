#!/bin/zsh -f
# --cpu / --gpu, and what the script hands to the wrapper (the stub Python records it).
source ${0:A:h}/lib.zsh
export FAKE_ARGV=$W/n3.argv FAKE_DEVLOG=$W/n3.dev
go() { rm -f $FAKE_ARGV $FAKE_DEVLOG; $T "$@" </dev/null >out 2>err; rc=$?; }
dev() { [[ -f $FAKE_DEVLOG ]] && cut -d' ' -f1 $FAKE_DEVLOG | tr '\n' ' '; }

fresh n3a; : > a.mp3; : > b.mp3
go -i a.mp3 --no-diarize
check "default: the wrapper gets auto" '(( rc == 0 )) && [[ $(dev) == "auto " ]]'
rm -f a.mp3.vtt; go --cpu -i a.mp3 --no-diarize
check "--cpu: the wrapper gets cpu" '(( rc == 0 )) && [[ $(dev) == "cpu " ]]'
rm -f a.mp3.vtt; go --no-diarize -i a.mp3 --gpu
check "--gpu: the wrapper gets gpu" '(( rc == 0 )) && [[ $(dev) == "gpu " ]]'
rm -f a.mp3.vtt; go --gpu --gpu --no-diarize -i a.mp3
check "--gpu twice is fine" '(( rc == 0 )) && [[ $(dev) == "gpu " ]]'
go --cpu --gpu -i a.mp3
check "--cpu --gpu: error, nothing runs" '(( rc == 1 )) && grep -q "^${T:t}: --cpu and --gpu exclude each other" err && [[ ! -f $FAKE_DEVLOG ]]'
go --gpu -i a.mp3 --cpu
check "--gpu then --cpu (after -i): error, too" '(( rc == 1 )) && grep -q "exclude each other" err'
rm -f -- *.vtt(N); go --cpu --no-diarize -i a.mp3 b.mp3
check "batch: every file's run gets --cpu" '(( rc == 0 )) && [[ $(dev) == "cpu cpu " ]]'
rm -f -- *.vtt(N); go --gpu --no-diarize -i a.mp3
check "the script leaves --device and --compute_type to the wrapper" '(( rc == 0 )) && ! grep -qx -- "--device" $FAKE_ARGV && ! grep -qx -- "--compute_type" $FAKE_ARGV'
rm -f -- *.vtt(N); go --no-diarize -i a.mp3 --compute_type float32
check "a --compute_type of the user is passed on, after the defaults" '(( rc == 0 )) && [[ $(grep -A1 -x -- "--compute_type" $FAKE_ARGV | tail -1) == float32 ]]'
check "PYTORCH_ENABLE_MPS_FALLBACK=1 is set for WhisperX" '[[ $(<$FAKE_DEVLOG) == "auto 1" ]]'
rm -f -- *.vtt(N); go --no-diarize -i a.mp3 --device_index 1
check "--device_index is not --device: it reaches WhisperX" '(( rc == 0 )) && grep -qx -- "--device_index" $FAKE_ARGV'
for r in '--device cpu' '--device=cuda' --dev --devi=mps '--device mps'; do
  go ${=r} -i a.mp3
  check "reserved: $r" '(( rc == 1 )) && grep -q "use --cpu or --gpu" err && [[ ! -f $FAKE_DEVLOG ]]'
done
go -s extract --cpu -i a.mp3
check "no merge with --cpu" '(( rc == 1 )) && [[ ! -f $FAKE_DEVLOG ]]'
fresh n3m; : > a.mp3; : > a.mp3.vtt; mkdir a.mp3.vtt.speakers; print 'speaker 1: A' > a.mp3.vtt.speakers/speakers.txt
for m in merge merge-keep-files; do
  go -s $m --gpu -i a.mp3
  check "merge ($m) refuses --gpu" '(( rc == 1 )) && grep -q "takes no: --gpu" err'
done

# no GPU on the machine (the stub says so, as the real wrapper does)
fresh n3n; : > a.mp3
export FAKE_NOGPU=1 FAKE_STEP=0.5
go --gpu --no-diarize -i a.mp3
check "--gpu without a GPU: fails before transcribing, no VTT" '(( rc == 1 )) && [[ ! -e a.mp3.vtt ]]'
check "--gpu without a GPU: a usage error with the script prefix, not a WhisperX failure" \
  '[[ $(grep -v "^loading models\|^device: " err) == "${T:t}: --gpu: no CUDA or Apple GPU (MPS) found that WhisperX supports" ]]'
check "--gpu without a GPU: no log is kept" '[[ -z $(print -l $TMPDIR/vtt-transcribe.*(N)) ]]'
go --verbose --gpu --no-diarize -i a.mp3
check "--gpu without a GPU, --verbose: the same message, no \"whisperx failed\"" \
  '(( rc == 1 )) && [[ $(<err) == "${T:t}: --gpu: no CUDA or Apple GPU (MPS) found that WhisperX supports" ]]'
go --no-diarize -i a.mp3
check "auto without a GPU: runs on the CPU" '(( rc == 0 )) && grep -q "^device: CPU" err'
rm -f a.mp3.vtt; go --cpu --no-diarize -i a.mp3
check "--cpu without a GPU: runs" '(( rc == 0 )) && grep -q "^device: CPU" err'
unset FAKE_NOGPU
export FAKE_STEP=0.5

# the device is named in the progress output
fresh n3p; : > a.mp3
go --no-diarize -i a.mp3
check "progress names the device, GPU: loading models, then 'device: GPU: mps'" '(( rc == 0 )) && grep -q "^loading models (0:00)" err && grep -q "^device: GPU: mps" err'
rm -f a.mp3.vtt; go --cpu --no-diarize -i a.mp3
check "progress names the CPU" '(( rc == 0 )) && grep -q "^device: CPU" err'
rm -f a.mp3.vtt; rm -f tty.txt
FAKE_STEP=1.2 script -q tty.txt $T --no-diarize -i a.mp3 </dev/null >/dev/null 2>&1
check "on a pty: the loading step shows (GPU: mps)" 'LC_ALL=C grep -aq "loading models (GPU: mps)" tty.txt'
rm -f a.mp3.vtt tty.txt; FAKE_STEP=1.2 script -q tty.txt $T --cpu --no-diarize -i a.mp3 </dev/null >/dev/null 2>&1
check "on a pty: the loading step shows (CPU)" 'LC_ALL=C grep -aq "loading models (CPU)" tty.txt'
rm -f a.mp3.vtt; go --verbose --no-diarize -i a.mp3
check "--verbose: WhisperX's output names the device" '(( rc == 0 )) && grep -q "^Device: GPU: mps" out'
