import sys, os, types
mod = types.ModuleType("whisperx.transcribe")
def transcribe_task(args, parser):
    print("Performing transcription", flush=True)
    src = open(os.environ["FAKE_VTT"]).read()
    fmt = args["output_format"]
    fmts = ["vtt", "srt", "txt"] if fmt == "all" else [fmt]
    os.makedirs(args["output_dir"], exist_ok=True)
    for a in args["audio"]:
        stem = os.path.splitext(os.path.basename(a))[0]
        for f in fmts:
            open(os.path.join(args["output_dir"], stem + "." + f), "w").write(src)
    print("FAKE parsed: output_dir=%s output_format=%s print_progress=%s diarize=%s hf_token=%s audio=%s" % (args["output_dir"], fmt, args["print_progress"], args["diarize"], args["hf_token"], args["audio"]), file=sys.stderr)
mod.transcribe_task = transcribe_task
sys.modules["whisperx.transcribe"] = mod
from whisperx.__main__ import cli
sys.argv[0] = "whisperx"
cli()
