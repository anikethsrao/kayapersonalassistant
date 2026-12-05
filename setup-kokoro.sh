#!/bin/bash
# Installs Kaya's on-device Kokoro voice into ~/Library/Application Support/Kaya/kokoro
# (a Python venv with kokoro-onnx, plus the ~350 MB model). Safe to re-run.
set -euo pipefail
DIR="$HOME/Library/Application Support/Kaya/kokoro"
mkdir -p "$DIR"

# onnxruntime has no wheels for the newest Pythons yet: use the newest one it supports.
PY=""
for p in python3.13 python3.12 python3.11 /opt/homebrew/bin/python3.13 /opt/homebrew/bin/python3.12 /usr/local/bin/python3.13; do
  if command -v "$p" >/dev/null 2>&1; then PY="$(command -v "$p")"; break; fi
done
[[ -n "$PY" ]] || { echo "Need Python 3.11–3.13 (e.g. brew install python@3.13)"; exit 1; }

[[ -x "$DIR/venv/bin/python" ]] || "$PY" -m venv "$DIR/venv"
"$DIR/venv/bin/pip" install -q --upgrade kokoro-onnx soundfile

BASE=https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0
[[ -s "$DIR/kokoro-v1.0.onnx" ]] || curl -fL --progress-bar -o "$DIR/kokoro-v1.0.onnx" "$BASE/kokoro-v1.0.onnx"
[[ -s "$DIR/voices-v1.0.bin" ]] || curl -fL --progress-bar -o "$DIR/voices-v1.0.bin" "$BASE/voices-v1.0.bin"
echo "Kokoro is ready in $DIR"
