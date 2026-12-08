import os, types
cuda = types.SimpleNamespace(is_available=lambda: os.environ.get("FAKE_CUDA") == "1")
backends = types.SimpleNamespace(mps=types.SimpleNamespace(is_available=lambda: os.environ.get("FAKE_MPS") == "1"))
