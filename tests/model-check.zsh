#!/bin/zsh -f
# The real model check, run by WhisperX's own Python: a model whose config names a pyannoteai
# pipeline would upload the audio to pyannoteAI, and is refused, local or from the hub cache.
# No test reaches the network: the hub is offline and the cache is built by hand.
source ${0:A:h}/lib.zsh
real_py_or_skip "model check" || exit 0
mkdir -p $W/real
print -r -- '#!/bin/zsh -f
if (( $# == 3 )) && [[ $1 == -P ]]; then exec $VTT_TEST_REAL_PY "$@"; fi
exec '$STUBS/default/python' "$@"' > $W/real/python
chmod +x $W/real/python
print -r -- "#!$W/real/python" > $W/real/whisperx; chmod +x $W/real/whisperx
export PATH=$W/real:$STUBS/default:/usr/bin:/bin HF_HUB_OFFLINE=1 HF_HOME=$W/hf FAKE_ARGV=$W/argv
SDK='pyannote.audio.pipelines.pyannoteai.sdk.SDK'
LOCAL='pyannote.audio.pipelines.SpeakerDiarization'
cfg() { print -- "pipeline:\n  name: $1\n  params: {}" > $2; }
# a hub cache with the model org/name, its config naming CLASS
hub() { local d=$W/hf/hub/models--org--name; rm -rf $W/hf; mkdir -p $d/refs $d/snapshots/abc123
  print -n abc123 > $d/refs/main; cfg $1 $d/snapshots/abc123/config.yaml; }
refused='(( rc == 1 )) && grep -q "runs on pyannoteAI.s servers, which would upload the audio" out && [[ ! -e $FAKE_ARGV ]]'
fine='(( rc == 0 )) && ! grep -q "runs on pyannoteAI" out && [[ -e $FAKE_ARGV ]]'
run() { rm -f $FAKE_ARGV a.mp3.vtt; $T -s none -i a.mp3 "$@" > out 2>&1; rc=$?; }

fresh m1; : > a.mp3; mkdir dir; cfg $SDK dir/config.yaml; cfg $SDK file.yaml
run --diarize_model dir
check "local dir naming the pyannoteAI SDK is refused, WhisperX never runs" "$refused"
run --diarize_model file.yaml
check "local config file naming the SDK is refused" "$refused"
run --diarize_model dir --no-diarize
check "--no-diarize: a hosted model is not checked" $fine
cfg $LOCAL dir/config.yaml
run --diarize_model dir
check "local dir naming SpeakerDiarization: no warning" "$fine && ! grep -q 'could not reach' out"
print -r -- 'pipeline: [not, a, map' > dir/config.yaml
run --diarize_model dir
check "local config that does not parse is left to WhisperX" "$fine"
rm dir/config.yaml
run --diarize_model dir
check "local dir without a config is left to WhisperX" "$fine"

hub $SDK
run --diarize_model org/name
check "hub model from the cache naming the SDK is refused, even offline" "$refused"
hub $LOCAL
run --diarize_model org/name
check "hub model naming SpeakerDiarization: rc 0 and the could-not-reach warning" "$fine && grep -q 'could not reach huggingface.co' out"
rm -rf $W/hf
run --diarize_model org/name
check "hub model with no config anywhere: warning, WhisperX goes on" "$fine && grep -q 'could not reach huggingface.co' out"
