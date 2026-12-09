import os, sys
def cli():
    print("ARGV " + "\x1f".join(sys.argv))
    mode = os.environ.get("FAKE_DIARIZE")   # "default": call the pipeline as WhisperX does; "user": with its own callback
    if mode:
        from whisperx.diarize import DiarizationPipeline
        extra = {"progress_callback": lambda pct: print(f"USER callback {pct}")} if mode == "user" else {}
        DiarizationPipeline()("a.wav", **extra)
    if os.environ.get("FAKE_WAIT"):   # stay running, as a long transcription does
        import time
        time.sleep(float(os.environ["FAKE_WAIT"]))
