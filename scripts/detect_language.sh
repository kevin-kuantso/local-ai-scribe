#!/usr/bin/env bash
# Probe the spoken language of an audio/video file (first ~30s).
# Uses the same venv as transcribe.sh; bootstraps it if needed.
#
# Output: one line of JSON to stdout, e.g.
#   {"language": "zh", "probability": 0.97, "duration_seconds": 1234.5}
#
# Use this BEFORE running transcribe.sh when the user's intended language
# is ambiguous — it's cheap (~3s on CPU) compared to running large-v3-turbo
# on the wrong language and losing all that work.

set -euo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ $# -lt 1 ]] || [[ "$1" == "-h" ]] || [[ "$1" == "--help" ]]; then
  cat >&2 <<'EOF'
Usage:
  detect_language.sh <audio_or_video_file>

Detects the spoken language of the first ~30s using the `tiny` Whisper model.
Prints JSON to stdout, e.g.:
  {"language": "zh", "probability": 0.97, "duration_seconds": 1234.5}
EOF
  exit 1
fi

INPUT="$1"
shift || true

# Bootstrap the venv (idempotent) and capture its bin dir
VENV_BIN="$("$SKILL_DIR/scripts/bootstrap.sh")"

# Pick the venv's python binary (UNIX vs Windows layout)
if [[ -x "$VENV_BIN/python" ]]; then
  PY="$VENV_BIN/python"
elif [[ -x "$VENV_BIN/python.exe" ]]; then
  PY="$VENV_BIN/python.exe"
else
  echo "Error: python not found in $VENV_BIN" >&2
  exit 1
fi

exec "$PY" "$SKILL_DIR/scripts/detect_language.py" "$INPUT" "$@"
