#!/bin/bash
# Installs Kaya's on-device Kokoro voice into ~/Library/Application Support/Kaya/kokoro
# (a Python venv with kokoro-onnx, plus the ~350 MB model). Safe to re-run.
# Kaya.app carries a copy of this script and runs it when you click Download in her bubble or in Settings.
# If this Mac has no Python 3.11–3.13, it downloads a private copy of Python into that folder.
# Lines starting with "@" are progress for Kaya: "@step <text>" and "@file <bytes> <path>".
set -euo pipefail
DIR="${KAYA_KOKORO_DIR:-$HOME/Library/Application Support/Kaya/kokoro}"
mkdir -p "$DIR"
# Apps opened from Finder get a bare PATH, so add Homebrew's folders.
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

# Show curl's progress bar only when someone is watching in Terminal.
if [[ -t 1 ]]; then BAR=(--progress-bar); else BAR=(-s); fi
fetch() {   # fetch <url> <dest> <bytes>: downloads to .part first, so a stopped download is never mistaken for a finished one
  echo "@file $3 $2.part"
  curl -fL "${BAR[@]}" -o "$2.part" "$1"
  mv -f "$2.part" "$2"
}

# onnxruntime has no wheels for the newest Pythons yet: use one it supports (3.11–3.13).
okpy() { "$1" -c 'import sys; sys.exit(0 if (3, 11) <= sys.version_info[:2] <= (3, 13) else 1)' >/dev/null 2>&1; }

# A private Python for Macs that don't have a suitable one (python-build-standalone, Apple silicon).
PBS_URL="https://github.com/astral-sh/python-build-standalone/releases/download/20261215/cpython-3.12.16%2B20261215-aarch64-apple-darwin-install_only.tar.gz"
PBS_SHA256="8f49cf65aeaf5f9e412ba809c8fd298bdd062e51995dcbe68fc566d70495ead4"
PBS_BYTES=22885300

if [[ ! -x "$DIR/venv/bin/python" ]] || ! okpy "$DIR/venv/bin/python"; then
  rm -rf "$DIR/venv"
  PY=""
  # KAYA_KOKORO_PRIVATE_PYTHON=1 skips this Mac's own Python (to test the path a Mac without one takes).
  [[ -n "${KAYA_KOKORO_PRIVATE_PYTHON:-}" ]] ||
  for p in python3.13 python3.12 python3.11 /opt/homebrew/bin/python3.13 /opt/homebrew/bin/python3.12 \
           /usr/local/bin/python3.13 python3 "$DIR/python/bin/python3"; do
    if command -v "$p" >/dev/null 2>&1 && okpy "$(command -v "$p")"; then PY="$(command -v "$p")"; break; fi
  done
  if [[ -z "$PY" ]]; then
    [[ "$(uname -m)" == "arm64" ]] || { echo "Need Python 3.11–3.13 (e.g. brew install python@3.13)" >&2; exit 1; }
    echo "@step Getting Python (about 23 MB)…"
    fetch "$PBS_URL" "$DIR/python.tar.gz" "$PBS_BYTES"
    if ! echo "$PBS_SHA256  $DIR/python.tar.gz" | shasum -a 256 -c --status; then
      rm -f "$DIR/python.tar.gz"
      echo "The Python download was damaged. Please try again." >&2; exit 1
    fi
    rm -rf "$DIR/python"
    tar -xzf "$DIR/python.tar.gz" -C "$DIR"   # unpacks into $DIR/python
    rm -f "$DIR/python.tar.gz"
    PY="$DIR/python/bin/python3"
  fi
  echo "@step Setting up the voice engine…"
  "$PY" -m venv "$DIR/venv"
fi

echo "@step Installing the voice engine…"
"$DIR/venv/bin/python" -m pip install -q --disable-pip-version-check --upgrade kokoro-onnx soundfile

BASE=https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0
echo "@step Downloading my voice (about 350 MB)…"
[[ -s "$DIR/kokoro-v1.0.onnx" ]] || fetch "$BASE/kokoro-v1.0.onnx" "$DIR/kokoro-v1.0.onnx" 325532387
[[ -s "$DIR/voices-v1.0.bin" ]] || fetch "$BASE/voices-v1.0.bin" "$DIR/voices-v1.0.bin" 28214398
echo "Kokoro is ready in $DIR"
