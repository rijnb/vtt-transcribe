import os, sys
# The real one, imported before torch, makes the CPU transcribe to garbage on an Intel Mac.
assert "torch" in sys.modules, "ctranslate2 is imported before torch"
# FAKE_CT2: the devices this build of CTranslate2 supports, besides the CPU.
def get_supported_compute_types(device, device_index=0):
    if device != "cpu" and device not in os.environ.get("FAKE_CT2", "cuda mps").split():
        raise ValueError(f"This CTranslate2 package was not compiled with {device.upper()} support")
    return {"int8", "float32"} if device == "cpu" else {"int8", "float16", "float32"}
