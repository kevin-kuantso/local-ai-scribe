#!/usr/bin/env bash
# Bootstrap the ISOLATED conversion venv (~2GB).
#
# This venv is intentionally separate from the main .venv/ used by
# transcribe.sh and detect_language.sh. It exists solely so we can install
# PyTorch + transformers (needed for ct2-transformers-converter) without
# contaminating the inference path.
#
# Why isolation matters:
#   - On Intel macOS, PyTorch and ctranslate2 both link libiomp5.dylib.
#     Loading both in one process aborts with OMP Error #15.
#   - PyTorch wheel size (~1.5GB) bloats the venv users will pay for even
#     if they only ever use built-in shortcuts.
#   - Conversion-only deps (transformers, torch, accelerate, numpy<2) have
#     different version pinning needs than inference.
#
# Idempotent. Prints the venv's bin/Scripts directory to stdout. Logs to stderr.
#
# Exit codes:
#   0  ready
#   1  Python 3.9+ not available
#   3  pip install of conversion deps failed

set -euo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENV_DIR="$SKILL_DIR/.venv-convert"

log() { echo "[bootstrap-convert] $*" >&2; }

# --- 1. Prefer existing venv if present ------------------------------------
VENV_EXISTS=""
if [[ -x "$VENV_DIR/bin/python" ]] || [[ -x "$VENV_DIR/Scripts/python.exe" ]]; then
  VENV_EXISTS=1
fi

# --- 2. Find a Python 3.9+ to build the venv -------------------------------
if [[ -z "$VENV_EXISTS" ]]; then
  PY=""
  CANDIDATES=(
    python3.13 python3.12 python3.11 python3.10 python3.9
    /opt/homebrew/bin/python3.13 /opt/homebrew/bin/python3.12 /opt/homebrew/bin/python3.11 /opt/homebrew/bin/python3.10 /opt/homebrew/bin/python3.9
    /usr/local/bin/python3.13 /usr/local/bin/python3.12 /usr/local/bin/python3.11 /usr/local/bin/python3.10 /usr/local/bin/python3.9
    /usr/bin/python3.13 /usr/bin/python3.12 /usr/bin/python3.11 /usr/bin/python3.10 /usr/bin/python3.9 /usr/bin/python3
    /Library/Frameworks/Python.framework/Versions/3.13/bin/python3
    /Library/Frameworks/Python.framework/Versions/3.12/bin/python3
    /Library/Frameworks/Python.framework/Versions/3.11/bin/python3
    /Library/Frameworks/Python.framework/Versions/3.10/bin/python3
    /Library/Frameworks/Python.framework/Versions/3.9/bin/python3
    python3 python
  )
  for cmd in "${CANDIDATES[@]}"; do
    if [[ "$cmd" == /* ]]; then
      [[ -x "$cmd" ]] || continue
      PY_PATH="$cmd"
    else
      PY_PATH="$(command -v "$cmd" 2>/dev/null || true)"
      [[ -n "$PY_PATH" ]] || continue
    fi
    if "$PY_PATH" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)' 2>/dev/null; then
      PY="$PY_PATH"
      break
    fi
  done

  if [[ -z "$PY" ]]; then
    log "ERROR: Python 3.9+ not found."
    log "Install: brew install python@3.11 (macOS) / winget install Python.Python.3.11 (Windows)"
    exit 1
  fi

  log "Creating isolated conversion venv at $VENV_DIR (using $PY)"
  "$PY" -m venv "$VENV_DIR"
fi

# --- 3. Resolve venv bin layout --------------------------------------------
if [[ -x "$VENV_DIR/bin/python" ]]; then
  VENV_PY="$VENV_DIR/bin/python"
  VENV_BIN="$VENV_DIR/bin"
else
  VENV_PY="$VENV_DIR/Scripts/python.exe"
  VENV_BIN="$VENV_DIR/Scripts"
fi

# --- 4. Install conversion deps if missing ---------------------------------
# Version pins (known-good combos tested 2026-05):
#   ctranslate2 >=4.5,<5    — matches the inference-side venv runtime
#   torch       >=2.2,<2.5  — newer torch wheels often unavailable for Py 3.9
#   transformers>=4.40,<5   — tracks current Whisper config schema
#   numpy<2                 — pytorch's compiled ABI breaks under numpy 2.x
#                             (without this, `import torch` segfaults the converter)
if ! "$VENV_PY" -m pip show transformers >/dev/null 2>&1; then
  log "Installing conversion deps (ctranslate2 + transformers + torch + accelerate, ~2GB)…"
  "$VENV_PY" -m pip install --quiet --upgrade pip
  if ! "$VENV_PY" -m pip install --quiet \
       "ctranslate2>=4.5,<5" \
       "transformers>=4.40,<5" \
       "torch>=2.2,<2.5" \
       "accelerate" \
       "numpy<2"; then
    log "ERROR: pip install of conversion deps failed."
    log "On Intel macOS + Python 3.9 you may need a newer Python. Try:"
    log "  brew install python@3.11"
    log "  rm -rf '$VENV_DIR'"
    log "  $(dirname "$BASH_SOURCE")/bootstrap_convert.sh"
    exit 3
  fi
fi

# --- 5. Safety net: re-pin numpy<2 if drift happened -----------------------
if ! "$VENV_PY" -c 'import numpy, sys; sys.exit(0 if numpy.__version__.startswith("1.") else 1)' 2>/dev/null; then
  log "Pinning numpy<2 to avoid pytorch ABI break…"
  "$VENV_PY" -m pip install --quiet "numpy<2" || true
fi

# Hand the venv bin dir back to the caller
echo "$VENV_BIN"
