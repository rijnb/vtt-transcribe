#!/bin/zsh -f
# No reserved option reaches WhisperX's real argparse, in any abbreviation or = form.
source ${0:A:h}/lib.zsh
real_py_or_skip "reserved options" || exit 0
export PATH=$STUBS/real-argparse:/usr/bin:/bin FAKE_VTT=$TESTS/fixtures/ext.vtt
fresh g5; : > a.mp3
integer bad=0
for a in '-o /tmp/x' -o/tmp/x -o=/tmp/x '--output_dir /tmp/x' --output_dir=/tmp/x '--output_d /tmp/x' --output_d=/tmp/x \
         '--o /tmp/x' '-f srt' -fsrt -f=srt --output_format=srt '--output_f srt' '--print_progress False' --print_p=False \
         '--hf_token abc' --hf_token=abc --hf=abc '--hf_t abc' --diarize --diar --di; do
  rm -f a.mp3.vtt; $T -s none -i a.mp3 --verbose ${=a} </dev/null >out 2>&1; rc=$?
  if (( rc )) && ! grep -q 'FAKE parsed\|whisperx failed' out; then
    print -r -- "  refused: ${(r:24:)a} $(grep -v '^usage\|^whisperx:' out | tail -1)"
  else
    bad+=1; print -r -- "  REACHED: ${(r:24:)a} rc=$rc $(grep -o 'FAKE parsed.*' out | cut -c1-110)"
  fi
done
check "every reserved option refused before WhisperX ($bad reached it)" '(( bad == 0 ))'
for a in '--language nl' '--model medium' '--min_speakers 2'; do
  rm -f a.mp3.vtt; $T -s none -i a.mp3 --verbose ${=a} </dev/null >out 2>&1; rc=$?
  check "allowed: $a" '(( rc == 0 )) && grep -q "output_dir=$TMPDIR/vtt-transcribe\..*output_format=vtt print_progress=True diarize=True hf_token=None" out'
done
