# The voice library's Python part, run by vtt-transcribe.sh with WhisperX's Python:
#
#   python -P lib/voices.py voiceprints WHISPERX.json AUDIO OUT.json
#
# voiceprints reads the JSON that WhisperX writes with --diarize --speaker_embeddings and writes
# the voiceprints of its speakers to OUT.json, in this format (version 1):
#
#   {"version": 1,
#    "recording": "sha256:<hex>",                  the SHA-256 of the audio file's contents
#    "speakers": {"SPEAKER_00": {"seconds": 184.5, "vector": [256 numbers]}, ...}}
#
# seconds is the sum of end - start over the speaker's segments. A speaker without a usable
# vector (not 256 finite numbers, or all zero) is left out, with a warning. It exits 1, and
# writes nothing, when no speaker has one or the file cannot be read. Warnings and errors go to
# stderr, 1 per line, for the script to pass on. The file is written with mode 600: it holds
# voiceprints, which are biometric data.
#
# The file imports only the standard library, so -P keeps this directory off sys.path.

import hashlib
import json
import math
import os
import sys

DIM = 256
VERSION = 1


def is_number(x):
    if not isinstance(x, (int, float)) or isinstance(x, bool):
        return False
    try:
        return math.isfinite(x)
    except OverflowError:   # an integer too big for a float
        return False


def usable_vector(vec):
    if not isinstance(vec, list) or len(vec) != DIM or not all(is_number(x) for x in vec):
        return False
    try:
        return math.hypot(*vec) > 0
    except OverflowError:
        return False


def speech_seconds(data, warn):
    """Seconds of speech per label: the sum of end - start over the segments."""
    seconds = {}
    segments = data.get("segments", [])
    bad = not isinstance(segments, list)
    for seg in [] if bad else segments:
        if not isinstance(seg, dict):
            bad = True
            continue
        label, start, end = seg.get("speaker"), seg.get("start"), seg.get("end")
        if label is None or start is None or end is None:
            continue   # speech WhisperX gave no speaker or no times: normal, not counted
        if not (isinstance(label, str) and is_number(start) and is_number(end) and end >= start):
            bad = True
            continue
        seconds[label] = seconds.get(label, 0.0) + end - start
    if bad:
        warn("some segments are not speaker/start/end entries, or end before start, and are not counted")
    return seconds


def sha256_of(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return "sha256:" + h.hexdigest()


def voiceprints(json_path, audio_path, out_path):
    """Write OUT from the JSON. Returns None, or the reason nothing was written."""
    notes = []
    try:
        with open(json_path) as f:
            data = json.load(f)
    except (OSError, ValueError) as e:
        return f"cannot read WhisperX's JSON {json_path}: {e}"
    if not isinstance(data, dict) or not isinstance(data.get("speaker_embeddings"), dict):
        return "WhisperX's JSON has no speaker_embeddings"
    seconds = speech_seconds(data, notes.append)
    speakers = {}
    for label, vec in data["speaker_embeddings"].items():
        if not usable_vector(vec):
            notes.append(f"{label} has no usable {DIM}-number vector, so it has no voiceprint")
            continue
        speakers[label] = {"seconds": round(seconds.get(label, 0.0), 3), "vector": [float(x) for x in vec]}
    for note in notes:
        print(note, file=sys.stderr)
    if not speakers:
        return "WhisperX's JSON has no usable voiceprint"
    try:
        recording = sha256_of(audio_path)
    except OSError as e:
        return f"cannot read {audio_path}: {e}"
    tmp = out_path + ".tmp"
    try:
        with os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
            json.dump({"version": VERSION, "recording": recording, "speakers": speakers}, f, allow_nan=False)
            f.write("\n")
        os.replace(tmp, out_path)
    except OSError as e:
        return f"cannot write {out_path}: {e}"
    finally:
        try:
            os.unlink(tmp)
        except OSError:
            pass
    return None


def main(argv):
    if len(argv) != 5 or argv[1] != "voiceprints":
        print("usage: voices.py voiceprints WHISPERX.json AUDIO OUT.json", file=sys.stderr)
        return 2
    reason = voiceprints(argv[2], argv[3], argv[4])
    if reason:
        print(reason, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
