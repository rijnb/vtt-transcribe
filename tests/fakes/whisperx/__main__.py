import os, sys
def cli():
    print("ARGV " + "\x1f".join(sys.argv))
    mode = os.environ.get("FAKE_DIARIZE")   # "default": call the pipeline as WhisperX does; "user": with its own callback
    if mode:
        from whisperx.diarize import DiarizationPipeline
        extra = {"progress_callback": lambda pct: print(f"USER callback {pct}")} if mode == "user" else {}
        DiarizationPipeline()("a.wav", **extra)
