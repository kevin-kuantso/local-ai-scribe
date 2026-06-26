#!/usr/bin/env bash
# Transcribe an audio or video file to text using faster-whisper.
#
# On first run, bootstrap.sh sets up an isolated venv with whisper-ctranslate2.
# Subsequent runs are fast (no install). Models are auto-downloaded from
# Hugging Face on demand and cached at ~/.cache/huggingface/.

set -euo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# --- Defaults ---------------------------------------------------------------
INPUT=""
MODEL="large-v3-turbo"
LANGUAGE=""
FORMAT="json"
OUTPUT_DIR=""
EXTRA=()

usage() {
  cat >&2 <<'EOF'
Usage:
  transcribe.sh --input <file> [options]

Required:
  --input PATH            audio or video file

Options:
  --model NAME            tiny|base|small|medium|large-v3|large-v3-turbo
                          or any HF repo id (e.g. BELLE-2/Belle-whisper-large-v3-zh-punct)
                          default: large-v3-turbo
  --language CODE         zh|en|ja|...   (omit = auto-detect)
  --output-format FMT     txt|json|srt|vtt|tsv|all   (default: json)
  --output-dir DIR        default: same directory as the input file
  --word-timestamps       enable word-level timestamps in the output
  --                      passthrough: everything after -- goes to whisper-ctranslate2

Examples:
  transcribe.sh --input talk.mp3 --language zh --output-format txt
  transcribe.sh --input lec.mp4 --language en --output-format srt --word-timestamps
  transcribe.sh --input x.m4a --model BELLE-2/Belle-whisper-large-v3-zh-punct --language zh
EOF
}

# --- Parse args -------------------------------------------------------------
while [[ $# -gt 0 ]]; do
  case "$1" in
    --input)           INPUT="$2"; shift 2 ;;
    --model)           MODEL="$2"; shift 2 ;;
    --language)        LANGUAGE="$2"; shift 2 ;;
    --output-format)   FORMAT="$2"; shift 2 ;;
    --output-dir)      OUTPUT_DIR="$2"; shift 2 ;;
    --word-timestamps) EXTRA+=("--word_timestamps" "True"); shift ;;
    -h|--help)         usage; exit 0 ;;
    --) shift; while [[ $# -gt 0 ]]; do EXTRA+=("$1"); shift; done ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ -z "$INPUT" ]]; then
  echo "Error: --input is required" >&2
  usage; exit 1
fi
if [[ ! -f "$INPUT" ]]; then
  echo "Error: file not found: $INPUT" >&2
  exit 1
fi

# --- Bootstrap env (idempotent) — captures venv bin dir from stdout ---------
VENV_BIN="$("$SKILL_DIR/scripts/bootstrap.sh")"

# Resolve the CLI binary (UNIX vs Windows naming)
WCT=""
if [[ -x "$VENV_BIN/whisper-ctranslate2" ]]; then
  WCT="$VENV_BIN/whisper-ctranslate2"
elif [[ -x "$VENV_BIN/whisper-ctranslate2.exe" ]]; then
  WCT="$VENV_BIN/whisper-ctranslate2.exe"
else
  echo "Error: whisper-ctranslate2 not found in $VENV_BIN — rerun bootstrap or check pip install logs" >&2
  exit 1
fi

# --- Device auto-detect: NVIDIA GPU if usable, else CPU ---------------------
DEVICE="cpu"
COMPUTE_TYPE="int8"
if command -v nvidia-smi >/dev/null 2>&1; then
  if nvidia-smi >/dev/null 2>&1; then
    DEVICE="cuda"
    COMPUTE_TYPE="float16"
  fi
fi

# --- Output dir defaults to input's directory -------------------------------
if [[ -z "$OUTPUT_DIR" ]]; then
  OUTPUT_DIR="$(dirname "$INPUT")"
fi

# --- Optional language flag -------------------------------------------------
LANG_ARGS=()
if [[ -n "$LANGUAGE" ]]; then
  LANG_ARGS+=("--language" "$LANGUAGE")
fi

# --- Model resolution --------------------------------------------------------
# whisper-ctranslate2's --model only accepts a fixed list of built-in shortcuts
# (tiny, base, small, medium, large-v3, large-v3-turbo, distil-*). To support
# arbitrary HF repos (e.g. BELLE-2/Belle-whisper-large-v3-zh-punct), we
# auto-convert them once via ct2-transformers-converter and feed the result
# back through --model_directory.
MODEL_ARGS=()
if [[ "$MODEL" == */* ]]; then
  # Looks like a HF repo id (owner/repo). Convert to CTranslate2 once, cache
  # the result, and load it via --model_directory thereafter.
  SANITIZED="${MODEL//\//_}"
  CT2_CACHE_DIR="$SKILL_DIR/.models/$SANITIZED"

  if [[ ! -f "$CT2_CACHE_DIR/model.bin" ]]; then
    echo "[transcribe] HF repo detected: $MODEL — converting to CTranslate2 (one-time)" >&2

    # Spin up the ISOLATED conversion venv (.venv-convert/). This is on purpose:
    # PyTorch + ctranslate2 in the same process abort with OMP Error #15 on
    # Intel macOS, and torch's ~1.5GB wheel has no place in the main inference
    # venv. bootstrap_convert.sh creates/maintains a second venv just for this.
    CONVERT_BIN="$("$SKILL_DIR/scripts/bootstrap_convert.sh")"
    if [[ -x "$CONVERT_BIN/python" ]]; then
      CONVERT_PY="$CONVERT_BIN/python"
    elif [[ -x "$CONVERT_BIN/python.exe" ]]; then
      CONVERT_PY="$CONVERT_BIN/python.exe"
    else
      echo "[transcribe] ERROR: python not found in convert venv ($CONVERT_BIN)" >&2
      exit 4
    fi

    mkdir -p "$SKILL_DIR/.models"
    # NOTE: We invoke the Python helper instead of the `ct2-transformers-converter`
    # CLI because the CLI's argparse main() reproducibly segfaults on
    # Intel macOS + Python 3.9 + torch 2.2.x (even on `openai/whisper-tiny`).
    # The Python TransformersConverter class works fine on the same interpreter.
    if ! "$CONVERT_PY" "$SKILL_DIR/scripts/convert_hf_model.py" \
        "$MODEL" \
        "$CT2_CACHE_DIR" \
        --quantization int8 2>&1 | sed 's/^/[ct2-convert] /' >&2; then
      echo "[transcribe] ERROR: model conversion failed for $MODEL." >&2
      echo "[transcribe] See SKILL.md > Troubleshooting for known platform-specific issues." >&2
      rm -rf "$CT2_CACHE_DIR"
      exit 5
    fi
    echo "[transcribe] Conversion complete. Cached at $CT2_CACHE_DIR" >&2
  else
    echo "[transcribe] HF model already converted, using cache: $CT2_CACHE_DIR" >&2
  fi

  MODEL_ARGS=(--model_directory "$CT2_CACHE_DIR")
else
  MODEL_ARGS=(--model "$MODEL")
fi

echo "[transcribe] input=$INPUT" >&2
echo "[transcribe] model=$MODEL  device=$DEVICE  compute=$COMPUTE_TYPE  format=$FORMAT" >&2
echo "[transcribe] output-dir=$OUTPUT_DIR" >&2

# Defensive: this env var allows the process to run even if it ends up
# loading two copies of libiomp5.dylib. With the .venv / .venv-convert split
# this should NOT happen any more (main venv has no torch), but old/polluted
# venvs from previous skill versions may still trigger it. Belt + suspenders.
export KMP_DUPLICATE_LIB_OK=TRUE

# --- Run --------------------------------------------------------------------
# The `${arr[@]+"${arr[@]}"}` idiom is needed under `set -u`: a bare
# "${arr[@]}" expansion of an empty array is treated as referencing an
# unbound variable. With `+`, the expansion is only emitted if the array
# is set, otherwise it disappears entirely.
"$WCT" \
  "$INPUT" \
  "${MODEL_ARGS[@]+"${MODEL_ARGS[@]}"}" \
  --device "$DEVICE" \
  --compute_type "$COMPUTE_TYPE" \
  --output_format "$FORMAT" \
  --output_dir "$OUTPUT_DIR" \
  --vad_filter True \
  ${LANG_ARGS[@]+"${LANG_ARGS[@]}"} \
  ${EXTRA[@]+"${EXTRA[@]}"}

echo "[transcribe] done. Output written under: $OUTPUT_DIR" >&2
