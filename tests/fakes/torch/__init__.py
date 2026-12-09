import os, time
time.sleep(float(os.environ.get("FAKE_IMPORT_SLEEP", "0")))   # a slow import, as the real torch has
import types
cuda = types.SimpleNamespace(is_available=lambda: os.environ.get("FAKE_CUDA") == "1")
backends = types.SimpleNamespace(mps=types.SimpleNamespace(is_available=lambda: os.environ.get("FAKE_MPS") == "1"))
