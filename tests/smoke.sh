#!/usr/bin/env bash
# End-to-end smoke test for the local-ai-scribe skill.
#
# Verifies that on a clean machine the basic flow works:
#   1. bootstrap.sh builds the main venv
#   2. detect_language.sh produces valid JSON
#   3. transcribe.sh produces all five output formats with a built-in model
#
# Intentionally does NOT test the HF auto-conversion path — that requires
# ~2GB of extra deps and is platform-fragile. CI for that is a separate job.
#
# Usage:
#   bash local-ai-scribe/tests/smoke.sh
#
# Exit codes:
#   0  all checks passed
#   non-zero  first failing check (message printed to stderr)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TMPDIR="$(mktemp -d -t a2t-smoke-XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT

pass() { echo "✓ $*"; }
fail() { echo "✗ $*" >&2; exit 1; }

echo "─── local-ai-scribe smoke test ───────────────────────────"
echo "Skill dir: $SKILL_DIR"
echo "Tmp dir:   $TMPDIR"
echo ""

# ── 0. Prerequisites ──────────────────────────────────────────────
command -v bash    >/dev/null 2>&1 || fail "bash not on PATH"
command -v ffmpeg  >/dev/null 2>&1 || fail "ffmpeg not on PATH (brew install ffmpeg / apt install ffmpeg)"
command -v python3 >/dev/null 2>&1 || command -v /usr/bin/python3 >/dev/null 2>&1 || fail "python3 not found"
pass "prerequisites present (bash, ffmpeg, python3)"

# ── 1. Generate a 3-second test audio ─────────────────────────────
TEST_WAV="$TMPDIR/test.wav"
if command -v say >/dev/null 2>&1; then
  # macOS: real speech makes language detection meaningful
  say -o "$TMPDIR/test.aiff" "Hello world, this is an audio to text smoke test."
  ffmpeg -y -loglevel error -i "$TMPDIR/test.aiff" -ar 16000 -ac 1 "$TEST_WAV"
else
  # Linux/CI: 3-second 440Hz tone is enough to exercise the pipeline
  ffmpeg -y -loglevel error -f lavfi -i 'sine=frequency=440:duration=3' -ar 16000 -ac 1 "$TEST_WAV"
fi
[[ -f "$TEST_WAV" ]] || fail "failed to generate $TEST_WAV"
pass "test audio generated: $(du -h "$TEST_WAV" | cut -f1)"

# ── 2. Bootstrap ─────────────────────────────────────────────────
VENV_BIN="$(bash "$SKILL_DIR/scripts/bootstrap.sh")" || fail "bootstrap.sh exited non-zero"
[[ -n "$VENV_BIN" ]] || fail "bootstrap.sh produced empty venv path"
[[ -x "$VENV_BIN/python" || -x "$VENV_BIN/python.exe" ]] || fail "python not found in $VENV_BIN"
pass "bootstrap OK ($VENV_BIN)"

# ── 3. Language probe ────────────────────────────────────────────
PROBE_OUT="$TMPDIR/probe.json"
bash "$SKILL_DIR/scripts/detect_language.sh" "$TEST_WAV" > "$PROBE_OUT" || fail "detect_language.sh exited non-zero"
grep -q '"language"'    "$PROBE_OUT" || fail "probe output missing 'language' field: $(cat "$PROBE_OUT")"
grep -q '"probability"' "$PROBE_OUT" || fail "probe output missing 'probability' field"
pass "language probe OK: $(cat "$PROBE_OUT")"

# ── 4. Transcribe with built-in tiny model ───────────────────────
OUT_DIR="$TMPDIR/out"
mkdir -p "$OUT_DIR"
bash "$SKILL_DIR/scripts/transcribe.sh" \
  --input "$TEST_WAV" \
  --model tiny \
  --output-format all \
  --output-dir "$OUT_DIR" \
  >/dev/null 2>&1 || fail "transcribe.sh exited non-zero"

# All five output formats should exist
for ext in txt json srt vtt tsv; do
  [[ -f "$OUT_DIR/test.$ext" ]] || fail "expected $OUT_DIR/test.$ext but not found"
done
pass "transcribe OK — all 5 formats produced"

# JSON should be parseable and contain 'segments'
"$VENV_BIN/python" -c "
import json, sys
d = json.load(open('$OUT_DIR/test.json'))
assert isinstance(d.get('segments'), list), 'segments missing or not list'
print(f'  segments: {len(d[\"segments\"])}, language: {d.get(\"language\")!r}')
" || fail "JSON output failed schema check"
pass "JSON output well-formed"

# ── 5. Main venv stays lean (no torch contamination) ─────────────
if "$VENV_BIN/python" -m pip show torch >/dev/null 2>&1; then
  fail "MAIN venv has torch installed — isolation broken!"
fi
pass "main venv stays clean (no torch)"

echo ""
echo "─── All smoke checks passed ─────────────────────────"
