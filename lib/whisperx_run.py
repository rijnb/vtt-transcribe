# WhisperX's command line, run by its own Python with 3 changes: it picks the device and
# says which (a GPU is about 3 times faster for the transcription and about 30 times for
# speaker separation, with the same result), it reports progress of the speaker
# separation, which the command line does not ask for, and it ends when the script is gone
# (a kill -9 of the script runs no cleanup, so the script cannot stop it). The first 2
# arguments are the choice, auto, cpu or gpu, and the script's pid. WhisperX passes --device
# on to the transcription, the alignment and the speaker separation. The defaults go in front
# of the user's own options, which win. This exits 43 for --gpu without a GPU that WhisperX
# can use, and the script says so.
#
# vtt-transcribe.sh runs it as: python -P lib/whisperx_run.py CHOICE PID FILE [options...]
# -P keeps this file's own directory off sys.path, so the file stays self-contained: it
# imports only the standard library, torch, ctranslate2 and whisperx.

import os, sys, threading, time

choice = sys.argv.pop(1)
script = int(sys.argv.pop(1))

# kill -9 of the script runs no cleanup: end when the script is gone. This comes before the
# imports, which take seconds, in which a kill -9 would leave WhisperX running for good.
def script_gone():
    try:
        os.kill(script, 0)
    except ProcessLookupError:
        return True
    except PermissionError:
        pass
    return False

def exit_with_script():
    while not script_gone():
        time.sleep(1)
    os._exit(1)

if script_gone():
    os._exit(1)
threading.Thread(target=exit_with_script, daemon=True).start()

import torch
import ctranslate2   # after torch: the other way around, the CPU transcribes to garbage on an Intel Mac
from whisperx.diarize import DiarizationPipeline
from whisperx.__main__ import cli

# The transcription runs on CTranslate2, the rest on torch. A GPU must work with both: on an
# Intel Mac, torch finds the GPU but CTranslate2 is built without support for it.
def transcribes_on(device):
    try:
        return bool(ctranslate2.get_supported_compute_types(device))
    except (ValueError, RuntimeError):
        return False

found = {"cuda": torch.cuda.is_available(), "mps": torch.backends.mps.is_available()}
gpu = next((d for d in found if found[d] and transcribes_on(d)), None)
if choice == "gpu" and gpu is None:
    sys.exit(43)   # the script says why
device = gpu if choice != "cpu" and gpu else "cpu"
label = "CPU" if device == "cpu" else f"GPU: {device}"
print(f"Device: {label}", flush=True)
sys.argv[2:2] = ["--device", device, "--compute_type", "int8" if device == "cpu" else "float16"]

call = DiarizationPipeline.__call__

def call_with_progress(self, *args, **kwargs):
    kwargs.setdefault("progress_callback", lambda pct: print(f"Diarize progress: {pct:.0f}%", flush=True))
    return call(self, *args, **kwargs)

DiarizationPipeline.__call__ = call_with_progress
sys.argv[0] = "whisperx"
cli()
