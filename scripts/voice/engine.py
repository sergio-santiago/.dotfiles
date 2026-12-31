#!/usr/bin/env python3
"""The part of `speak` that needs the speech library.

Runs with the Python that voice-setup builds in ~/.local/share/phonon/venv, so
`speak` itself needs nothing but the system's Python. Reads one JSON job on stdin:

    {"model": dir, "voice": name, "items": [{"path": wav, "parts": [[text, pause]]}]}

and writes each item as a WAV, printing one JSON line as soon as it is ready, so the
caller can play the first one while the rest are made. A part is a short text and
the seconds of silence after it.

Another voice than the installed one comes from the catalogue, pinned to one
revision, and is downloaded the first time it is asked for.
"""
import json
import os
import sys
import wave

import numpy as np
import ptts

CATALOG = "hf://gradium/phonon-voices@48cc4f312168a83651a71485b58640f09ad4bc36"


def main() -> int:
    job = json.load(sys.stdin)
    tts = ptts.TTS(job["model"], lang="es", voice_catalog=CATALOG)
    voice = job["voice"]
    installed = os.path.join(job["model"], "voices", voice.lower() + ".safetensors")
    if os.path.exists(installed):
        voice = voice.lower()
    rate = tts.sample_rate
    for item in job["items"]:
        sound = []
        for text, pause in item["parts"]:
            sound.append(tts.synth(text, voice=voice))
            sound.append(np.zeros(int(rate * pause), dtype=np.float32))
        samples = np.clip(np.concatenate(sound), -1.0, 1.0)
        with wave.open(item["path"], "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(rate)
            out.writeframes((samples * 32767).astype("<i2").tobytes())
        print(json.dumps({"path": item["path"], "seconds": len(samples) / rate}), flush=True)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as error:  # one readable line instead of a traceback
        sys.exit(f"{type(error).__name__}: {error}")
