"""Kaya's Kokoro voice helper.

Loads the Kokoro model once, then answers one JSON request per stdin line:
  {"text": "...", "voice": "af_bella", "speed": 1.0, "pitch": 0, "fx": "", "out": "/path/to/file.wav"}
pitch is in semitones (keeps the speaking speed); fx "robot" adds a light robot effect (Bolt).
and replies with one JSON line on stdout: {"ok": true} or {"ok": false, "error": "..."}.
Prints {"ready": true} once the model is loaded.
"""
import json
import sys
import warnings

warnings.filterwarnings("ignore")


def shift_pitch(audio, semitones):
    """Raise or lower pitch by resampling. Synthesis already ran slower/faster by the same ratio,
    so the speaking speed comes out unchanged."""
    import numpy as np

    r = 2 ** (semitones / 12)
    n = max(1, int(len(audio) / r))
    return np.interp(np.arange(n) * r, np.arange(len(audio)), audio).astype(np.float32)


def robot(audio, rate):
    """Short metallic echoes, a slow flanger and a fast tremolo."""
    import numpy as np

    x = audio.astype(np.float32)
    out = 0.8 * x
    for ms, gain in ((8, 0.45), (14, 0.3)):
        d = int(rate * ms / 1000)
        out[d:] += 0.8 * gain * x[:-d]
    out *= 0.85
    t = np.arange(len(out)) / rate
    delay = (0.001 + 0.001 * (1 + np.sin(2 * np.pi * 0.6 * t))) * rate
    idx = np.clip(np.arange(len(out)) - delay, 0, len(out) - 1)
    out = 0.6 * out + 0.4 * np.interp(idx, np.arange(len(out)), out)
    out *= 1 - 0.125 + 0.125 * np.sin(2 * np.pi * 28 * t)
    peak_in, peak = float(np.max(np.abs(x), initial=0)), float(np.max(np.abs(out), initial=0))
    if peak > 0:
        out *= min(peak_in, 0.95) / peak     # same loudness as the plain voice
    return out.astype(np.float32)


def main() -> None:
    model, voices = sys.argv[1], sys.argv[2]
    import soundfile as sf
    from kokoro_onnx import Kokoro

    kokoro = Kokoro(model, voices)
    print(json.dumps({"ready": True}), flush=True)

    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
            voice = req.get("voice", "af_bella")
            lang = "en-gb" if voice.startswith("b") else "en-us"
            speed = float(req.get("speed", 1.0))
            pitch = float(req.get("pitch", 0) or 0)
            if pitch:
                speed /= 2 ** (pitch / 12)
            audio, rate = kokoro.create(req["text"], voice=voice, speed=max(0.5, min(2.0, speed)), lang=lang)
            if pitch:
                audio = shift_pitch(audio, pitch)
            if req.get("fx") == "robot":
                audio = robot(audio, rate)
            sf.write(req["out"], audio, rate)
            print(json.dumps({"ok": True}), flush=True)
        except Exception as e:  # keep serving after a bad request
            print(json.dumps({"ok": False, "error": str(e)}), flush=True)


if __name__ == "__main__":
    main()
