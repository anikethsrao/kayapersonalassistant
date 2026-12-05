"""Kaya's Kokoro voice helper.

Loads the Kokoro model once, then answers one JSON request per stdin line:
  {"text": "...", "voice": "af_bella", "speed": 1.0, "out": "/path/to/file.wav"}
and replies with one JSON line on stdout: {"ok": true} or {"ok": false, "error": "..."}.
Prints {"ready": true} once the model is loaded.
"""
import json
import sys
import warnings

warnings.filterwarnings("ignore")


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
            audio, rate = kokoro.create(req["text"], voice=voice, speed=float(req.get("speed", 1.0)), lang=lang)
            sf.write(req["out"], audio, rate)
            print(json.dumps({"ok": True}), flush=True)
        except Exception as e:  # keep serving after a bad request
            print(json.dumps({"ok": False, "error": str(e)}), flush=True)


if __name__ == "__main__":
    main()
