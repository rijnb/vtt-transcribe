#!/usr/bin/env python3
"""Compare the speaker voiceprints in WhisperX JSON files (Phase 0 of docs/voice-library-plan.md).

    "$(head -n 1 "$(command -v whisperx)" | sed 's/^#!//')" tools/voice-similarity.py [--min-seconds S] [--tsv] FILE.json...

Each FILE is one recording, made with:
    whisperx AUDIO --diarize --speaker_embeddings --output_format json

Needs numpy, so run it with WhisperX's Python, as the command above does.
Reads only the given files and writes only to stdout. Problems go to stderr.
"""
import argparse
import json
import sys
from itertools import combinations

# The command that runs this tool with WhisperX's Python, which has numpy.
RUN = '''"$(head -n 1 "$(command -v whisperx)" | sed 's/^#!//')" tools/voice-similarity.py FILE.json...'''

try:
    import numpy as np
except ImportError:
    sys.exit("voice-similarity: numpy is missing. Run this with WhisperX's Python: " + RUN)

DIM = 256


def short_id(rec, label):
    return f"r{rec}:{label.replace('SPEAKER_', 'S')}"


def is_time(x):
    if not isinstance(x, (int, float)) or isinstance(x, bool):
        return False
    try:
        return bool(np.isfinite(x))
    except (TypeError, OverflowError):   # an integer too big for a float
        return False


def load(rec, path):
    """Return the speakers of one recording as dicts, skipping bad vectors with a note on stderr."""
    try:
        with open(path) as f:
            data = json.load(f)
    except (OSError, ValueError) as e:
        sys.exit(f"voice-similarity: {path}: {e}")
    if not isinstance(data, dict) or not isinstance(data.get("speaker_embeddings"), dict):
        sys.exit(f"voice-similarity: {path}: no speaker_embeddings "
                 "(run whisperx with --diarize --speaker_embeddings --output_format json)")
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
        if not (isinstance(label, str) and is_time(start) and is_time(end) and end >= start):
            bad = True
            continue
        seconds[label] = seconds.get(label, 0.0) + end - start
    if bad:
        print(f"voice-similarity: {path}: some segments are not speaker/start/end entries, or end before start, skipped", file=sys.stderr)
    speakers = []
    for label, vec in data["speaker_embeddings"].items():
        sid = short_id(rec, label)
        try:
            v = np.asarray(vec, dtype=float)
        except (TypeError, ValueError):
            v = None
        if v is None or v.shape != (DIM,) or not np.isfinite(v).all() or not np.linalg.norm(v):
            print(f"voice-similarity: {path}: {sid} skipped, no usable {DIM}-number vector", file=sys.stderr)
            continue
        speakers.append({"id": sid, "rec": rec, "seconds": seconds.get(label, 0.0), "vec": v / np.linalg.norm(v)})
    return speakers


def pairs(speakers):
    """All speaker pairs as (score, a, b, same_recording), highest score first."""
    out = [(float(a["vec"] @ b["vec"]), a, b, a["rec"] == b["rec"]) for a, b in combinations(speakers, 2)]
    return sorted(out, key=lambda p: -p[0])


def row(score, a, b):
    return f"  {score:6.3f}  {a['id']:<8}{a['seconds']:7.1f} s   {b['id']:<8}{b['seconds']:7.1f} s"


def main():
    ap = argparse.ArgumentParser(description="Cosine similarity of the speaker voiceprints in WhisperX JSON files.",
                                 epilog="Run it with WhisperX's Python, which has numpy:\n  " + RUN,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("files", nargs="+", metavar="FILE.json", help="one WhisperX JSON per recording")
    ap.add_argument("--min-seconds", type=float, default=0.0, metavar="S",
                    help="leave speakers with less than S seconds of speech out of the pairs and the summary")
    ap.add_argument("--tsv", action="store_true", help="print tab-separated rows instead of the report")
    args = ap.parse_args()

    names = args.files
    everyone = []
    for rec, path in enumerate(args.files, 1):
        everyone += load(rec, path)
    kept = [s for s in everyone if s["seconds"] >= args.min_seconds]
    ranked = pairs(kept)
    cross = [p for p in ranked if not p[3]]
    same = [p for p in ranked if p[3]]

    if args.tsv:
        print("kind\tscore\tspeaker_a\tseconds_a\tspeaker_b\tseconds_b\trecording_a\trecording_b")
        for score, a, b, is_same in ranked:
            print(f"{'same' if is_same else 'cross'}\t{score:.4f}\t{a['id']}\t{a['seconds']:.1f}\t"
                  f"{b['id']}\t{b['seconds']:.1f}\t{names[a['rec'] - 1]}\t{names[b['rec'] - 1]}")
        return

    print("Recordings")
    for rec, name in enumerate(names, 1):
        print(f"  r{rec}  {name}")
    print("\nSpeakers")
    for s in everyone:
        note = "   (below --min-seconds, left out of the pairs)" if s["seconds"] < args.min_seconds else ""
        print(f"  {s['id']:<8}{s['seconds']:7.1f} s{note}")
    print("\nCross-recording pairs, highest first")
    print("\n".join(row(*p[:3]) for p in cross) or "  none")
    print("\nSame-recording pairs (different people by definition)")
    print("\n".join(row(*p[:3]) for p in same) or "  none")
    top = same[0][0] if same else None
    if top is None:
        print("\nSummary: no same-recording pair, so there is no highest different-person score.")
    else:
        above = sum(1 for p in cross if p[0] > top)
        print(f"\nSummary: highest same-recording score {top:.3f}; {above} of {len(cross)} cross-recording pairs score above it.")


if __name__ == "__main__":
    main()
