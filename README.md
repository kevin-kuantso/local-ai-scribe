# local-ai-scribe

[![CI](https://github.com/kevin-kuantso/local-ai-scribe/actions/workflows/ci.yml/badge.svg)](https://github.com/kevin-kuantso/local-ai-scribe/actions/workflows/ci.yml) [![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

> **[繁體中文版](README.zh-TW.md)**

Local audio/video → text transcription powered by open-source Whisper models. Auto-installs everything it needs into an isolated venv on first run, then downloads models from Hugging Face on demand. No cloud APIs, no manual setup.

## Demo

![local-ai-scribe: recording -> transcript -> flagged values -> notes](docs/demo.gif)

*Fully on-device — open-source Whisper transcribes, `analyze.py` flags every number / date / name worth checking, and the agent writes notes that carry the uncertainty forward.*

---

## Tested platforms

| Platform | Built-in models (tiny … large-v3-turbo) | HF auto-conversion (BELLE-2 etc.) | Status |
|---|---|---|---|
| **macOS 14 (Apple Silicon)** | ✓ smoke-tested in CI | should work (ARM64 torch wheels available) | tested |
| **macOS 13 (Intel)** | ✓ smoke-tested in CI | ⚠ may segfault on Python 3.9 + large models — recommend Python 3.11 | tested |
| **Linux (Ubuntu)** | ✓ smoke-tested in CI | should work | tested |
| **Windows (Git Bash)** | scripts written for it, not yet CI-validated | untested | unconfirmed |

Run `bash tests/smoke.sh` from the repo root to verify your local setup. The smoke test exercises bootstrap → probe → transcribe with a 3-second test audio and the `tiny` model (~75MB one-time download). Takes about 30 seconds on a fast machine after the model is cached.

CI runs on every push.

---

## Getting Started

Clone this repo into your agent's skills directory, then describe the task naturally.

```bash
# Claude Code
git clone https://github.com/kevin-kuantso/local-ai-scribe ~/.claude/skills/local-ai-scribe
# or copy this repo's contents into ~/.claude/skills/local-ai-scribe/

# Cursor
git clone https://github.com/kevin-kuantso/local-ai-scribe /path/to/project/.cursor/rules/local-ai-scribe

# Other agents — load SKILL.md as system prompt
```

### Example prompts (Claude Code)

```
Transcribe ~/Downloads/meeting.mp3 into a Traditional Chinese transcript

Make SRT subtitles for ~/Movies/lecture.mp4 in English with word-level timestamps

Convert ~/Downloads/podcast.m4a to JSON with timestamps using the BELLE Chinese model
```

The skill auto-triggers when you mention an audio/video file path with words like "transcribe", "逐字稿", "字幕", "subtitles", "speech to text", or SRT/VTT.

---

## Example: recording → notes

A real run on a short standup clip with the fast `tiny` model — shown so you can see how the skill handles real mishears, not a cherry-picked best case:

**1. Transcribe**
```bash
bash scripts/transcribe.sh --input standup.wav --language en --output-format json
```
```text
Okay, for the two three launch, Maria owns the API stack to Friday the 14th. The budget is $25,000.
```
Note the slips — `Q3` → "two three", `spec` → "stack". `tiny` is the speed tier; the default `large-v3-turbo` (or the BELLE-2 Chinese model) does far better, and domain priming fixes most proper-noun mishears.

**2. Flag what to verify**
```bash
python3 scripts/analyze.py standup.json
```
```json
{"verdict": "ok", "score": 0.86, "low_confidence_count": 2}
# ...followed by the 2 flagged segments as a JSON array (the "Verify" items below)
```
Both lines are flagged `number_date_unit` — every number, date, and amount is surfaced for review, because those are the costly things to get wrong.

**3. The agent writes notes** (using a template from [`references/summary-templates.md`](references/summary-templates.md)):
```markdown
## TL;DR
Q3 launch planning — owner and budget assigned.

## Action items
— Maria / own the API spec / due Fri the 14th

## ⚠ Verify (low-confidence)
- "two three launch" → likely **Q3**
- "API stack" → likely **API spec**
- date "the 14th" and amount "$25,000" — confirm against the recording
```
The uncertain bits are carried *into* the notes instead of silently dropped — so you know exactly what to double-check.

---

## Usage

Designed around one principle: **the user shouldn't have to set anything up**. The first invocation:

1. Verifies Python 3.9+ is on PATH (errors with install hint if missing)
2. Creates an isolated venv at `~/.claude/skills/local-ai-scribe/.venv`
3. `pip install` whisper-ctranslate2 (pulls faster-whisper + CTranslate2)
4. Warns about missing ffmpeg but proceeds (raw `.wav` still works)
5. Detects GPU vs CPU automatically (CUDA float16 / CPU int8)
6. Downloads the requested model from Hugging Face (cached at `~/.cache/huggingface/`)

Subsequent runs skip steps 1–4 entirely; only new models trigger a download.

### Direct CLI usage

```bash
bash ~/.claude/skills/local-ai-scribe/scripts/transcribe.sh \
  --input <audio_or_video_file> \
  --language <zh|en|ja|...> \
  --output-format <txt|json|srt|vtt|all> \
  --model <model_name>
```

Run `transcribe.sh --help` for the full flag list.

---

## Prerequisites

| Component | Required? | Auto-installed? | Manual install |
|-----------|-----------|-----------------|----------------|
| **Python 3.9+** | yes | no — must exist on PATH | macOS: `brew install python@3.11` · Windows: `winget install Python.Python.3.11` |
| **whisper-ctranslate2** (+ faster-whisper, CTranslate2) | yes | **yes** | manual: `.venv/bin/python -m pip install -U whisper-ctranslate2` |
| **ffmpeg** | for `.mp3`/`.m4a`/`.mp4`/`.mov`/etc. | no — warns and continues | macOS: `brew install ffmpeg` · Windows: `winget install Gyan.FFmpeg` |
| **NVIDIA CUDA** | only for GPU acceleration | no | RTX 40-series: CUDA 12.4+ · RTX 50-series (Blackwell): CUDA 12.8+ — falls back to CPU |
| **HF network** | first model download only | yes | pre-warm by running once with each target `--model` |

If Python is missing, the bootstrap exits with the install command. Everything else degrades gracefully.

---

## Workflow

```
User mentions audio/video file → Skill triggers → Bootstrap (first run only)
→ Auto-detect GPU/CPU → Download model if missing → Run faster-whisper with VAD filter
→ Write output (txt/json/srt/vtt) to input directory → Agent reads & presents
```

---

## Key Features

| Feature | Description |
|---------|-------------|
| **Zero-setup bootstrap** | First run creates isolated venv and pip-installs everything. No global pollution. |
| **Two-venv isolation** | Inference (`.venv/`, ~350MB) and HF model conversion (`.venv-convert/`, ~2GB) live in separate venvs. The heavy conversion deps (PyTorch + transformers) never touch the lean inference path — so optional features can't break the required path. |
| **Auto model download** | Models pulled from Hugging Face Hub on demand, cached at `~/.cache/huggingface/`. |
| **GPU auto-detect** | CUDA float16 when `nvidia-smi` works, otherwise CPU int8 fallback. |
| **VAD pre-filter** | `--vad_filter True` by default — suppresses Whisper's silent-segment hallucinations. |
| **Language probe** | `detect_language.sh` runs a 3-second `tiny`-model pre-flight to confirm the spoken language. The agent asks before running the heavy `large-v3-turbo` model, preventing 10-minute wrong-language re-runs. |
| **繁中 / 簡中 prompt** | When Chinese is detected, the agent asks 繁中 vs 簡中 before running — Whisper's tokenizer biases toward 簡, so this avoids the most common surprise. |
| **HF repo auto-conversion** | Pass any Hugging Face repo id (e.g. `BELLE-2/Belle-whisper-large-v3-zh-punct`) as `--model` and the script auto-runs `ct2-transformers-converter` once, caches the result in `.models/`, and uses `--model_directory` thereafter. Built-in shortcuts skip this entirely. |
| **Domain priming workflow** | SKILL.md instructs the agent to gather **topic + proper nouns** from the user before running, then build a richer `--initial_prompt` and apply `--hotwords` for must-not-miss terms. Empirically rescues `Vite → Webpack`-class mishears that no model swap can fix. |
| **Multi-format output** | `txt`, `json`, `srt`, `vtt`, `tsv`, or `all` in one pass. |
| **Word-level timestamps** | Optional `--word-timestamps` for karaoke / precise subtitle alignment. |
| **Chinese fine-tunes** | First-class support for `BELLE-2/Belle-whisper-large-v3-zh-punct` (繁/簡 with punctuation). |
| **Cross-platform** | Windows (CUDA), macOS Intel (CPU), macOS Apple Silicon (CPU). |
| **Initial prompt passthrough** | Use `-- --initial_prompt "..."` to seed domain vocabulary (most effective accuracy lever). |
| **Confidence & honesty layer** | `scripts/analyze.py` reads a transcript JSON and flags segments with low confidence (low `avg_logprob`, high `no_speech_prob`, high `compression_ratio`) plus anything containing numbers, doses, dates, or units — the dangerous things to mishear in clinical or legal audio. SKILL.md adds honesty rules for sensitive recordings: uncertainty markers `〔？〕` must survive into every downstream summary, and clinical summaries carry a "not medical advice" footer. Most recordings are fine; this layer is about knowing what to double-check. Downloads nothing. |
| **Summaries & notes** | Not just transcripts: the agent can turn any transcript into structured notes — TL;DR / Key points / Action items for meetings and interviews (Template A), or What happened / What was said / Medications–numbers–dates for medical and legal recordings (Template B). Low-confidence items from analyze.py are carried into the summary's ⚠ Verify section so you always know what to double-check. See [`references/summary-templates.md`](references/summary-templates.md). |

---

## Confidence & Honesty Layer

Most recordings transcribe cleanly. The confidence/honesty layer is about being honest when they don't.

`scripts/analyze.py <transcript>.json` reads a faster-whisper JSON output and reports:

- A **verdict** (one of `ok` / `low_conf` / `loop` / `silent`) summarizing overall confidence
- A **low-confidence review list** — segments with low `avg_logprob`, high `no_speech_prob`, or high `compression_ratio`
- Any segment containing **numbers, doses, dates, or units** (e.g. "10mg", "2026-01-01", "3×/day") — values that are dangerous to mishear in clinical or legal recordings

SKILL.md also adds **honesty rules** for sensitive recordings (medical, legal, family):
- Uncertainty markers `〔？〕` must survive into every downstream summary — never silently dropped
- Record, don't interpret: attribute statements to the speaker; don't editorialize
- Clinical summaries carry a "not medical advice — verify with the physician" footer

The analyzer downloads nothing and requires no extra dependencies beyond the main `.venv`.

---

## Summaries & Notes

A raw transcript is often not the end goal. The agent can turn any transcript into structured, actionable notes — ask for 重點, summary, notes, 會議記錄, action items, or 就診重點 and the workflow runs automatically.

**Workflow**: transcribe → run `python3 scripts/analyze.py <json>` for the low-confidence list → write a structured summary from a template in [`references/summary-templates.md`](references/summary-templates.md).

Two templates:

| Template | When to use | Key sections |
|----------|-------------|--------------|
| **A — General notes** | Meetings, lectures, interviews, podcasts | TL;DR · Key points · Decisions · Action items · Open questions · ⚠ Verify |
| **B — Sensitive / clinical** | Medical, legal, family recordings | What happened · What was said (attributed) · Medications / numbers / dates · Follow-ups · ⚠ Verify with the source |

**Honesty rules apply throughout**: every item flagged by `analyze.py` appears in the ⚠ Verify section (never silently dropped); numbers and dates flagged as uncertain carry `〔？〕` in the summary — never stated as plain fact; Template B summaries always end with a "not medical/legal advice" footer, including simplified lay versions written for family members. Full template text and notes: [`references/summary-templates.md`](references/summary-templates.md).

---

## Model Selection (quick picks)

| Use case | Model |
|----------|-------|
| **Default — speed/quality balance** | `large-v3-turbo` |
| **Traditional/Simplified Chinese with punctuation** | `BELLE-2/Belle-whisper-large-v3-zh-punct` |
| **Pure English (fast)** | `small.en` / `medium.en` |
| **Weak hardware / quick preview** | `small` or `base` |
| **Maximum accuracy** | `large-v3` (slowest) |
| **Other languages** | Start with `large-v3-turbo` + `--language <code>` — see [`references/models.md`](references/models.md) for finding community fine-tunes |

See [`references/models.md`](references/models.md) for the full guide — sizes, RAM, fine-tunes for 10+ languages, and picking heuristics.

---

## Output Format

Files land in the same directory as the input (override with `--output-dir`):

```
meeting.mp3  →  meeting.json   (default)
                meeting.srt    (with --output-format srt)
                meeting.txt    (with --output-format txt)
```

JSON structure (faster-whisper segments):

```json
{
  "language": "zh",
  "segments": [
    {
      "start": 0.0,
      "end": 4.32,
      "text": "今天的會議重點是…",
      "words": [{ "start": 0.0, "end": 0.42, "word": "今天" }, ...]
    }
  ]
}
```

---

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| `no kernel image is available for execution on the device` | CTranslate2 / CUDA version mismatch. RTX 40-series needs CTranslate2 ≥ 4.5 + CUDA 12.4+; RTX 50-series needs CUDA 12.8+. Reinstall: `.venv/bin/python -m pip install --force-reinstall ctranslate2` |
| `ffmpeg: command not found` | `brew install ffmpeg` (macOS) or `winget install Gyan.FFmpeg` (Windows). Only raw `.wav` works without it. |
| First run takes minutes | One-time: ~1.6GB for `large-v3-turbo`. Cached at `~/.cache/huggingface/` forever after. |
| Phantom phrases in silence | Stricter VAD: append `-- --vad_threshold 0.6` |
| 簡中 instead of 繁中 (or vice versa) | Always pass `--language zh` + seed `-- --initial_prompt "繁體中文，主題：..."` |

---

## File Structure

```
(repo root)
├── SKILL.md                       # Core instructions (agent entry point)
├── LICENSE                        # MIT
├── README.md                      # This file
├── README.zh-TW.md                # Traditional Chinese mirror
├── conftest.py                    # pytest configuration
├── .github/
│   └── workflows/
│       └── ci.yml                 # CI — smoke + analyze tests on every push
├── scripts/
│   ├── bootstrap.sh               # Builds main .venv (whisper-ctranslate2 only, ~350MB)
│   ├── bootstrap_convert.sh       # Builds isolated .venv-convert (transformers+torch, ~2GB, lazy)
│   ├── detect_language.sh         # Pre-flight language probe (wrapper, uses main .venv)
│   ├── detect_language.py         # Pre-flight language probe (faster-whisper API)
│   ├── convert_hf_model.py        # HF → CTranslate2 converter (runs in .venv-convert)
│   ├── transcribe.sh              # Main entry — arg parse, GPU detect, run
│   └── analyze.py                 # Confidence verdict + low-confidence review list
├── references/
│   ├── models.md                  # Model selection guide (loaded on demand)
│   └── summary-templates.md       # Summary templates A (general) and B (clinical/sensitive)
└── tests/
    ├── smoke.sh                   # End-to-end smoke: bootstrap → probe → transcribe
    ├── test_analyze_score.py      # Unit tests for confidence scoring logic
    └── test_analyze_verdict.py    # Unit tests for verdict thresholds
```

After first use the skill will also create (all gitignored):
- `.venv/` — main runtime venv
- `.venv-convert/` — isolated HF conversion venv (only if you use a HF repo id as --model)
- `.models/<sanitized_repo_id>/` — cached CT2-converted models

`SKILL.md` is the main instruction file that any AI coding agent can load.

---

## Why faster-whisper (and where it loses)

faster-whisper is the right pick for *this skill* — but it isn't strictly the highest-quality option. Be honest about the trade-off:

| | faster-whisper (this skill) | openai/whisper (Python) | whisper.cpp |
|---|---|---|---|
| HF Hub auto-download | ✅ | ✅ | ❌ (manual GGML) |
| Cross-platform install | `pip install` | `pip install` | needs compile |
| Speed vs original | **up to 4× faster** | baseline | similar to faster |
| Mac Apple Silicon GPU | ❌ CPU only | ❌ (MPS broken) | ✅ Metal + CoreML |
| Windows CUDA | ✅ | ✅ | ✅ |
| JSON/SRT/VTT output | ✅ first-class | ⚠ basic | ⚠ self-parse |
| VAD built-in | ✅ | ❌ | ❌ |
| **Sentence-final 「。」 in Chinese** | rare (mostly only `,`) | ✅ frequent | varies |
| **Word-choice on close calls (繁中)** | sometimes worse | slightly better | similar to faster |

**The skill picks faster-whisper because** of zero-setup install, cross-platform CPU support, and native multi-format output. **It loses to `openai/whisper`** on sentence-final punctuation and a small fraction of word choices — most visible on Chinese audio. The skill mitigates this via:

1. **BELLE-2 fine-tune** (auto-converted on first use) — recovers most punctuation/句意 quality for Chinese.
2. **Initial prompt seeding** — biases vocabulary for proper nouns.
3. **VAD threshold tuning** — `-- --vad_threshold 0.6` for stricter cuts.

If you need pure `openai/whisper`-grade output for a Chinese transcript and don't mind 2-4× longer runtime, run `openai-whisper` directly — this skill is intentionally tuned for the faster-whisper ergonomics curve.

---

## License

MIT — see the [LICENSE](LICENSE) file.

---

**Maintainer:** [@kevin-kuantso](https://github.com/kevin-kuantso)
