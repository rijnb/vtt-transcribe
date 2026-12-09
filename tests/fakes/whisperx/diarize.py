class DiarizationPipeline:
    def __call__(self, *args, **kwargs):
        callback = kwargs.get("progress_callback")
        if callback:
            callback(25.0)
        return kwargs
