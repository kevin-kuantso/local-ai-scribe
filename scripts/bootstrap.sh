#!/usr/bin/env bash
# Bootstrap the MAIN runtime venv for the local-ai-scribe skill.
#
# This venv contains ONLY what's needed for inference: whisper-ctranslate2
# (which brings in faster-whisper + ctranslate2). It is intentionally kept
# free of PyTorch and transformers — those heavyweight deps live in a
# separate venv (.venv-convert/) that is built lazily on demand by
# `bootstrap_convert.sh` whenever the user wants to convert a HF model.
#
# This separation is what keeps transcribe.sh stable: even if HF conversion
# fails or has ABI conflicts on a given platform, the main inference path
# stays clean.
#
# Idempotent: safe to call on every run. Exits fast if everything's set up.
# On stdout: prints the venv's bin/Scripts directory path. All logs go to stderr.
#
# Exit codes:
#   0 - ready, venv path printed to stdout
#   1 - python 3.9+ not installed (manual user action required)
#   3 - pip install of whisper-ctranslate2 failed

set -euo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENV_DIR="$SKILL_DIR/.venv"

log() { echo "[transcribe-bootstrap] $*" >&2; }

# --- 1. Prefer existing venv if it's already there --------------------------
# If a previous run created the venv, use it directly — no need to search the
# system for python again. This makes the script work even if the system
# python that originally built the venv is no longer on PATH.
VENV_EXISTS=""
if [[ -x "$VENV_DIR/bin/python" ]] || [[ -x "$VENV_DIR/Scripts/python.exe" ]]; then
  VENV_EXISTS=1
fi

# --- 2. Otherwise find a usable Python 3.9+ and create one ------------------
if [[ -z "$VENV_EXISTS" ]]; then
  PY=""
  # Try common command names AND well-known install paths (homebrew Intel/ARM,
  # macports, system Frameworks dir). Order: most specific version first.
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
    # Resolve names via command -v; absolute paths just need executable check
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
    log "ERROR: Python 3.9+ not found on PATH or in common install locations."
    log "Install it with:"
    log "  macOS:   brew install python@3.11"
    log "  Windows: winget install Python.Python.3.11   (or https://python.org/downloads)"
    exit 1
  fi

  log "Creating isolated venv at $VENV_DIR (using $PY)"
  "$PY" -m venv "$VENV_DIR"
fi

# --- 3. Resolve venv bin layout (UNIX vs Windows) ---------------------------
if [[ -x "$VENV_DIR/bin/python" ]]; then
  VENV_PY="$VENV_DIR/bin/python"
  VENV_BIN="$VENV_DIR/bin"
elif [[ -x "$VENV_DIR/Scripts/python.exe" ]]; then
  VENV_PY="$VENV_DIR/Scripts/python.exe"
  VENV_BIN="$VENV_DIR/Scripts"
else
  log "ERROR: venv created but python binary not found in $VENV_DIR"
  exit 1
fi

# --- 4. Install whisper-ctranslate2 if missing ------------------------------
# Pinned to a tested major.minor range. Patch updates get pulled, but
# breaking-major bumps need explicit testing before relaxing this constraint.
WCT_VERSION_SPEC='whisper-ctranslate2>=0.5,<0.6'

if ! "$VENV_PY" -m pip show whisper-ctranslate2 >/dev/null 2>&1; then
  log "Installing $WCT_VERSION_SPEC — this may take a few minutes the first time."
  "$VENV_PY" -m pip install --upgrade --quiet pip
  if ! "$VENV_PY" -m pip install --quiet "$WCT_VERSION_SPEC"; then
    log "ERROR: pip install of whisper-ctranslate2 failed."
    log "Try manually: $VENV_PY -m pip install '$WCT_VERSION_SPEC'"
    exit 3
  fi
  log "Install complete."

  # --- 4a. One-time platform status report (first venv build only) --------
  OS_NAME="$(uname -s 2>/dev/null || echo unknown)"
  ARCH="$(uname -m 2>/dev/null || echo unknown)"
  PY_VER="$("$VENV_PY" -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}.{sys.version_info.micro}")' 2>/dev/null || echo unknown)"

  case "$OS_NAME" in
    Darwin)
      if [[ "$ARCH" == "arm64" ]]; then PLATFORM="macOS Apple Silicon"; else PLATFORM="macOS Intel"; fi
      ;;
    Linux)         PLATFORM="Linux $ARCH" ;;
    MINGW*|MSYS*|CYGWIN*) PLATFORM="Windows (Git Bash)" ;;
    *)             PLATFORM="$OS_NAME $ARCH" ;;
  esac

  log "─── Platform status ─────────────────────────────────────────"
  log "Detected:      $PLATFORM + Python $PY_VER"
  log "Built-in models (tiny … large-v3-turbo):  ✓ supported"

  # Known fragile combos for HF model conversion
  if [[ "$OS_NAME" == "Darwin" && "$ARCH" == "x86_64" && "$PY_VER" == 3.9.* ]]; then
    log "HF model auto-conversion:                 ⚠ Intel macOS + Py 3.9"
    log "  ct2-transformers-converter segfaults on ≥1B-param models in this"
    log "  combo. Workaround: install Python 3.10+ (brew install python@3.11)"
    log "  and delete .venv / .venv-convert so they rebuild with the new"
    log "  interpreter. Default workflow (built-in models) is unaffected."
  elif [[ "$OS_NAME" == MINGW* || "$OS_NAME" == MSYS* || "$OS_NAME" == CYGWIN* ]]; then
    log "HF model auto-conversion:                 ⚠ untested on Windows"
    log "  Built-in models work via Git Bash. Auto-conversion path has not"
    log "  been validated on Windows in CI yet — report issues at:"
    log "    https://github.com/kevin-kuantso/local-ai-scribe/issues"
  else
    log "HF model auto-conversion:                 ✓ should work (~2GB lazy deps)"
  fi
  log "─────────────────────────────────────────────────────────────"
fi

# --- 5. Sanity: warn if the main venv has been polluted with torch ---------
# A previous (older) version of this skill installed PyTorch directly into
# the main venv for HF conversion. That causes OMP Error #15 conflicts with
# ctranslate2 at inference time. Detect and warn so the user can rebuild.
if "$VENV_PY" -m pip show torch >/dev/null 2>&1; then
  log "WARNING: PyTorch found in MAIN venv ($VENV_DIR)."
  log "  This skill version expects conversion deps to live in .venv-convert/"
  log "  instead — torch in the main venv can trigger OpenMP conflicts."
  log "  Recommended fix:"
  log "    $VENV_PY -m pip uninstall -y torch transformers accelerate"
  log "  Or rebuild cleanly:"
  log "    rm -rf '$VENV_DIR' && bash '$SKILL_DIR/scripts/bootstrap.sh'"
fi

# --- 6. ffmpeg check (warn but don't fail) ----------------------------------
if ! command -v ffmpeg >/dev/null 2>&1; then
  log "WARNING: ffmpeg not found on PATH."
  log "Required for most audio (.mp3/.m4a/.opus/.ogg) and all video inputs."
  log "Install:"
  log "  macOS:   brew install ffmpeg"
  log "  Windows: winget install Gyan.FFmpeg   (or: scoop install ffmpeg)"
  log "Continuing — bare 16kHz mono .wav inputs will still work."
fi

# Hand the venv bin dir back to the caller
echo "$VENV_BIN"
