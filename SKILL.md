---
name: local-ai-scribe
description: Convert local audio/video files to text (逐字稿 / subtitles) using open-source Whisper models that download automatically from Hugging Face. Use this skill whenever the user mentions an audio or video file path (.mp3, .wav, .m4a, .flac, .ogg, .opus, .mp4, .mov, .mkv, .webm, .aac) and asks for transcription, 逐字稿, captions, subtitles, speech-to-text, SRT/VTT/字幕 generation, or wants to extract spoken content for summarization or search — even if they don't explicitly mention "Whisper" or a specific tool. Auto-installs `whisper-ctranslate2` (faster-whisper) into an isolated venv if the environment isn't set up yet, so it works on a fresh machine. Supports Traditional Chinese, English, Japanese, and 90+ languages, with fine-tuned models for Chinese punctuation. Runs fully offline after first-time model download. Cross-platform: Windows with NVIDIA GPU (CUDA), macOS Intel, macOS Apple Silicon.
---

# Audio/Video Transcription

## What this skill does

Runs **faster-whisper** locally via `whisper-ctranslate2` to turn audio/video into text, JSON, SRT, or VTT. The first invocation bootstraps an isolated Python venv at `~/.claude/skills/local-ai-scribe/.venv` and installs the CLI — the user doesn't need to set up anything in advance. Models are pulled on-demand from Hugging Face and cached at `~/.cache/huggingface/` for offline reuse.

### Two-venv architecture (why)

The skill uses **two isolated venvs** so that an optional feature can't break the required path:

- **`.venv/`** (main, ~350MB) — only `whisper-ctranslate2` + `ctranslate2` + `faster-whisper`. Used by every `transcribe.sh` and `detect_language.sh` invocation. Stays lean and clean.
- **`.venv-convert/`** (lazy, ~2GB) — only created when the user passes a Hugging Face repo id (e.g. `BELLE-2/...`) as `--model`. Contains `transformers` + `torch` + `accelerate`. Used solely to run `convert_hf_model.py` once, then the converted CT2 model is cached at `.models/` and loaded by the main venv from then on.

Why split: PyTorch and ctranslate2 both link `libiomp5.dylib` on Intel macOS; loading both in one process aborts with OMP Error #15. The conversion also has its own ABI-sensitive deps (numpy<2, specific torch versions). Keeping them in a separate venv means the inference path is stable across platforms regardless of whether the user ever does a conversion.

## Prerequisites

The bootstrap script handles most of this automatically and prints install hints on stderr if anything is missing. Reference:

| Component | Required? | Auto-installed? | Manual install |
| --- | --- | --- | --- |
| **Python 3.9+** | yes | no — must exist on PATH | macOS: `brew install python@3.11` · Windows: `winget install Python.Python.3.11` |
| **`whisper-ctranslate2`** (and its deps: faster-whisper, CTranslate2, PyTorch wheels as needed) | yes | **yes** — first run creates `~/.claude/skills/local-ai-scribe/.venv` and pip-installs it | `~/.claude/skills/local-ai-scribe/.venv/bin/python -m pip install --upgrade whisper-ctranslate2` |
| **ffmpeg** | for any non-`.wav` input (.mp3/.m4a/.mp4/.mov/...) | no — warning printed but run continues | macOS: `brew install ffmpeg` · Windows: `winget install Gyan.FFmpeg` (or `scoop install ffmpeg`) |
| **NVIDIA CUDA** | only for GPU acceleration | no | Windows + RTX 40-series needs CUDA 12.4+ / cuDNN 9; RTX 50-series (Blackwell) needs 12.8+. CPU is the auto-fallback. |
| **Hugging Face network access** | first-time per model only | yes — `faster-whisper` downloads to `~/.cache/huggingface/` | Pre-warm offline by running the skill once on a sample file with the target `--model` |

If Python is missing, bootstrap exits non-zero with the install hint — the user must install Python and re-run. Everything else either auto-installs or degrades gracefully (CPU instead of GPU, `.wav` only without ffmpeg).

## When to invoke

- User references an audio or video file path and asks for any of: 「逐字稿」, "transcribe", "transcription", "speech to text", "subtitles", "captions", "字幕", SRT / VTT output.
- User wants to summarize, search, or analyze the spoken content of a media file.

**Skip** if: the user wants live mic capture, real-time streaming, cloud APIs (OpenAI/AssemblyAI), or a different model family (e.g., FunASR's SenseVoice — that needs a separate toolchain).

## Language handling

**Decide the `--language` flag before running.** Pass it explicitly whenever you can — auto-detect adds latency and is wrong often enough on short / silent / multi-speaker audio that the cost of being wrong (re-running a 30-min file) usually outweighs the cost of asking.

### Decision flow

1. **User explicitly named a language** in their message ("繁中", "in English", "日文", "粵語" …) → use that.
2. **Filename clearly signals one** (e.g. `meeting-zh.mp3`, `lecture_en.mp4`, `演講_繁中.m4a`) → use that.
3. **Otherwise probe first** — run the cheap detection script:

   ```bash
   bash ~/.claude/skills/local-ai-scribe/scripts/detect_language.sh <file>
   # → {"language": "zh", "probability": 0.97, "duration_seconds": 1234.5}
   ```

   Cost: ~3s on CPU + a one-time ~75MB `tiny` model download. Always cheaper than discovering the language is wrong 10 minutes into a `large-v3-turbo` run.

4. **Confirm before the expensive run** — show the probe result to the user and ask: *"Detected `zh` (97% confidence) — proceed, or specify another?"*. Only skip this prompt when steps 1 or 2 gave you a definitive answer.

5. **Chinese needs a second question**: if the language is `zh` (whether the user said so, or the probe detected it), **always ask 繁中 vs 簡中 before running**. Whisper's tokenizer biases toward 簡; users expecting 繁中 are routinely surprised. For 繁中:
   - Use `BELLE-2/Belle-whisper-large-v3-zh-punct` as the model.
   - Seed with `-- --initial_prompt "繁體中文逐字稿，主題：<domain>"`.

### Mid-run language mismatch — can it be aborted?

Yes, but probe-first is much cheaper. Honest options:

- **Best:** the probe + confirm flow above catches the problem before any expensive work starts. Always prefer this.
- **If a run is already going and you spot wrong-language output** (e.g. simplified Chinese appearing when the user wanted 繁中, or English text when the audio is Japanese): the transcribe subprocess responds to SIGINT / SIGTERM. If you launched it with `run_in_background: true`, call `kill_shell` on the shell id to stop it cleanly, then re-run with the correct `--language` (and `--model` for the Chinese case).
- **whisper-ctranslate2 doesn't support resume** — killed runs lose all progress. That's why the probe matters: a 3-second probe up front saves a 10-minute do-over.

## Domain priming — the highest-leverage accuracy knob

**This is the single most important step for transcription quality on real-world audio.** Whisper biases its vocabulary toward whatever appears in `--initial_prompt` and is actively pressured by `--hotwords`. Skipping this step is the #1 cause of avoidable mishears on proper nouns, technical jargon, and product names.

Empirically observed regressions on one ByteDance frontend interview, all caused by a too-generic prompt:

Empirically observed on one 58-minute Chinese interview, head-to-head test (same audio, same model, three different prompts):

| Audio said | Whisper heard (no priming) | Fixed by hotwords? |
| --- | --- | --- |
| Vite | Webpack | **✓ yes** — short distinct token |
| 決策樹 (decision tree) | 決策術 | **✓ yes** — 3 chars, semantically complete |
| 豆包 (Doubao) | 多包 / 都包 | **✓ yes** — 2 chars, distinct |
| Claude Code | Cloud Code | ✓ partial — got 1 right out of 3 occurrences |
| 結算核算 | 協算核算 | **✗ no** — 4+ char compound, hotword tokenisation fails |
| 仁寶電腦 (Compal) | 人保電腦 | **✗ no** — 4-char compound |
| AI 開發佔比 | AI 空間 | **✗ no** — multi-token phrase with common alternates |
| 前後端 | 前後短 | **✗ no** — phonetically too close to natural-language alternative |

**The fix is in the prompt — but with the right tool for each term type.** Switching `large-v3-turbo` ↔ BELLE-2 won't reliably catch these; priming will, but you need to put short and long terms in different places.

### Decide: do you already have enough context?

**Default behavior: build the prompt from what's already in the conversation. Only pause to ask the user if there's essentially zero signal.**

The user usually gives you more than you realize. Look at, in order:

1. **The filename** — `字節OD一面.m4a` already tells you: ByteDance, Open Day, round-1 interview. That's the domain. `meeting-2026-03-vue3-migration.m4a` tells you: Vue 3 migration meeting.
2. **The user's message** — "幫我把 ByteDance 前端面試這個轉繁中" gives topic + language.
3. **Earlier conversation context** — what work has the user been doing? What tech stack do their other files reference?
4. **Reasonable defaults for the inferred domain** — for a frontend interview, you can safely pre-seed: `Vite, Webpack, Vue, React, TypeScript, Claude Code, MCP, RAG, BFF, CWV, GraphQL, Next.js, Tailwind` etc. without asking.

**Only ask the user when**:
- The filename and message together give literally no topic signal (e.g., `recording.m4a` with "transcribe this please")
- The audio is in an unknown specialised domain you can't guess at (medical / legal / niche industry)
- You're uncertain between two very different domains (e.g., "discussion.m4a" + user mentioned both their finance work and ML side project — which one?)

When you do need to ask, keep it minimal — one or two questions, not a survey:

- "What's the recording about?" + "Any specific names / brands / technical terms likely to appear?"

If you have *some* signal, just build the prompt and proceed — it's fine to be slightly conservative on hotwords if you're not 100% sure a term will appear, since extra hotwords only mildly bias the decoder.

### Where to put each kind of term

This split came directly from the head-to-head test above — putting compound terms in hotwords doesn't work. Use:

| Term shape | Goes in | Why it works (or doesn't) |
| --- | --- | --- |
| Short distinct proper noun: 1-2 English words OR 1-3 Chinese chars (`Vite`, `豆包`, `決策樹`, `Claude Code`) | **`--hotwords`** | Decoder-level pressure on token boundaries. Whisper actively penalises alternatives during beam search — works when the token sequence is short and unambiguous. |
| Multi-character compound: 4+ Chinese chars or multi-token phrases (`結算核算`, `仁寶電腦`, `AI 開發佔比`, `前後端`) | **`--initial_prompt` keyword list** | Hotwords tokenise these poorly — Whisper splits them into sub-tokens and rarely matches the full sequence. Initial prompt biases context without requiring exact token match. |
| Domain / topic / register | **`--initial_prompt` opening line** | Sets the language register and primes vocabulary distribution. |

### Build the initial_prompt

Target 30–80 Chinese chars (Whisper's prompt window is 224 tokens but quality plateaus past ~80 Chinese chars). Template:

```
繁體中文逐字稿，主題：<domain>。關鍵詞：<5-15 comma-separated terms — INCLUDE compound terms here>。
```

Real example for a ByteDance interview, applying the split:

```bash
bash ~/.claude/skills/local-ai-scribe/scripts/transcribe.sh \
  --input talk.m4a \
  --model BELLE-2/Belle-whisper-large-v3-zh-punct \
  --language zh \
  --output-format all \
  -- --initial_prompt "繁體中文逐字稿，主題：字節跳動前端工程師面試。關鍵詞：Vite、Webpack、Vue、React、TypeScript、Claude Code、Cursor、豆包、Coze、決策樹、MCP、RAG、KK Day、趨勢科技、仁寶電腦、Selenium、JEST、Robot Framework、AI 開發佔比、前後端、BFF、CWV、結算核算。" \
     --hotwords "Vite,豆包,Coze,決策樹,Claude Code,Webpack"
```

Note that `仁寶電腦`, `AI 開發佔比`, `前後端`, `結算核算` only appear in the `--initial_prompt` list — putting them in `--hotwords` wastes hotword budget without improving recall. Hotwords are comma-separated, no spaces around commas, stay ≤ 10 terms (past ~10 the bias becomes noise).

### When prompting isn't enough — set the user's expectations and offer post-edit

For 4+ char compound terms that priming doesn't reliably fix, prompting alone won't save you. Be honest about this:

1. **Predict the likely mishears** based on the user's keyword list and Chinese homophones (e.g. `仁寶電腦` → `人保電腦`, `結算核算` → `協算核算`, `前後端` → `前後短`, `AI 開發佔比` → `AI 空間`).
2. **Tell the user up-front, before kicking off**: "Heads up — terms like `仁寶電腦` and `結算核算` may still appear as `人保電腦` and `協算核算`. These are known cases where Whisper's prompt-bias isn't strong enough on compound Chinese terms. They're easy find-replace fixes after the run."
3. **After the run, offer a correction pass**: read the output, run `sed`/Python find-replace for the predicted mishears, present the corrected version alongside the originals so the user can spot-check.

This is more honest and useful than promising prompting alone fixes everything. The skill's job is to maximise quality *and* be straightforward about what's still imperfect.

### Model selection after priming

Once the prompt is right, model choice is secondary. Pick based on language:

| Audio profile | Recommended model | Why |
| --- | --- | --- |
| Chinese with proper nouns / mixed CN-EN | **`BELLE-2/Belle-whisper-large-v3-zh-punct`** | Better punctuation pass, handles 繁中 properly when seeded. Auto-converts on first use (~5-10 min one-time, then cached). |
| Pure English | `medium.en` or `small.en` | `.en` variants beat multilingual at same size; medium is enough unless audio is bad |
| Other languages | `large-v3-turbo` | Default; community fine-tunes for specific languages exist on HF if needed (see `references/models.md`) |
| Quick preview / weak hardware | `small` | Sanity-check transcription quality before committing to a long run |

## How to use

### Step 1: Run the transcribe script

```bash
bash ~/.claude/skills/local-ai-scribe/scripts/transcribe.sh \
  --input "<audio_or_video_file>" \
  --language <zh|en|ja|...> \
  --output-format <txt|json|srt|vtt|all> \
  --model <model_name>
```

On first run, the script will:
1. Create an isolated venv at `~/.claude/skills/local-ai-scribe/.venv`.
2. `pip install` whisper-ctranslate2 (pulls in faster-whisper + CTranslate2).
3. Warn (but proceed) if `ffmpeg` is missing — needed for most non-`.wav` formats. Install via `brew install ffmpeg` (macOS) or `winget install Gyan.FFmpeg` / `scoop install ffmpeg` (Windows).

GPU is auto-detected: CUDA when `nvidia-smi` is available, otherwise CPU with int8 quantization (the script handles this for you — no flags needed).

### Step 2: Read the output and present it

Output files land in the same directory as the input (override with `--output-dir`), named `<basename>.<ext>`. After the script exits, read the file and present it to the user in the form they asked for. For `--output-format json`, the structure is faster-whisper's segment list — each segment has `start`, `end`, `text` (and `words` if `--word-timestamps` was used). Reformat or summarize as needed.

## Model selection

Default is `large-v3-turbo` — large-v3 quality at roughly 2× the speed. For Chinese (繁/簡) with proper punctuation, switch to `BELLE-2/Belle-whisper-large-v3-zh-punct`.

See `references/models.md` for the full guide (sizes, RAM, language-specific fine-tunes, picking heuristics). Read it when the user asks for non-default models or has specific constraints (file length, hardware, language).

Quick picks:
- **General**: `large-v3-turbo` (default)
- **Traditional/Simplified Chinese with punctuation**: `BELLE-2/Belle-whisper-large-v3-zh-punct`
- **Fast preview / weak hardware**: `small` or `base`
- **English-only fast**: `small.en` / `medium.en`

## Common flags

- `--language zh` — force Chinese (skipping auto-detect is faster and avoids 簡/繁 misclassification).
- `--word-timestamps` — word-level timing for karaoke or precise subtitle alignment.
- `--output-format all` — emit txt + json + srt + vtt + tsv in one pass.
- `--` — anything after `--` is passed straight to `whisper-ctranslate2`. Useful for `--initial_prompt`:

  ```bash
  bash ~/.claude/skills/local-ai-scribe/scripts/transcribe.sh --input talk.mp3 -- --initial_prompt "繁體中文，主題：前端工程面試"
  ```

  Initial prompts seed the model's vocabulary — very effective for domain-specific jargon or forcing 繁中 over 簡中.

## Examples

**Plain text transcript of a Chinese podcast:**
```bash
bash ~/.claude/skills/local-ai-scribe/scripts/transcribe.sh \
  --input ~/Downloads/meeting.mp3 \
  --language zh \
  --output-format txt
```

**SRT subtitles with word-level timestamps for an English video:**
```bash
bash ~/.claude/skills/local-ai-scribe/scripts/transcribe.sh \
  --input ~/Movies/lecture.mp4 \
  --language en \
  --output-format srt \
  --word-timestamps
```

**Best-quality Traditional Chinese with the BELLE fine-tune + domain priming** (recommended for 繁中):
```bash
bash ~/.claude/skills/local-ai-scribe/scripts/transcribe.sh \
  --input ~/Downloads/podcast.m4a \
  --model BELLE-2/Belle-whisper-large-v3-zh-punct \
  --language zh \
  --output-format all \
  -- --initial_prompt "繁體中文逐字稿，主題：前端工程訪談。關鍵詞：Vite、Webpack、Vue、React、Claude Code、豆包、Coze、決策樹、MCP、RAG、趨勢科技。" \
     --hotwords "Vite,豆包,Coze,決策樹,Claude Code"
```

The `--initial_prompt` seeds vocabulary; `--hotwords` applies stronger pressure for the must-not-miss terms. See the *Domain priming* section above for the full workflow.

> **First time a HF repo model is used**, `transcribe.sh` auto-runs `ct2-transformers-converter` to convert it to faster-whisper's native format. This is a one-time ~5-10 min step that also pip-installs `transformers` + `torch` (~2GB) into the venv. The converted CT2 model is cached at `~/.claude/skills/local-ai-scribe/.models/<sanitized_name>/` — subsequent runs reuse the cache directly. Built-in models (`tiny`, `large-v3-turbo`, …) skip this entirely and download in faster-whisper format from the start.

## Quality trade-offs vs alternative engines

The skill uses `faster-whisper` (via `whisper-ctranslate2`) for engineering ergonomics: fast install, cross-platform, CPU-friendly int8, multi-format output, built-in VAD. Empirically, this comes with a real quality cost vs the original `openai/whisper` Python implementation:

| Output dimension | `openai/whisper` (Python) | `faster-whisper` (this skill) |
|------------------|---------------------------|-------------------------------|
| Sentence-final punctuation (。) | Often emitted | Rarely emitted (mostly `,`) |
| Segmentation | Coarse (sentence-level) | Fine (VAD-driven, often shorter) |
| 繁中 word-choice nuance | Slightly better | Slightly worse on close calls |
| Timestamp precision | Whole seconds | Sub-second floats |
| Speed | 1× baseline | up to 4× faster (especially int8 / CUDA) |

**When the quality gap matters:** Chinese interviews, lectures, podcasts where sentence punctuation aids re-reading and downstream NLP. Mitigations in this skill:

1. **BELLE-2 fine-tune** (`BELLE-2/Belle-whisper-large-v3-zh-punct`) — recovers most of the punctuation gap for Chinese. The skill auto-converts and caches it on first use.
2. **Initial prompt seeding** (`-- --initial_prompt "繁體中文，主題：…"`) — biases vocabulary, helps a lot with proper nouns.
3. **`--word-timestamps`** + post-processing — if you need polished sentence boundaries, ask Claude to re-segment from the JSON output.

If the user explicitly wants `openai/whisper`-grade output and is OK with 2-4× longer runtime, they need a different skill or to run `openai-whisper` directly — this skill is intentionally optimised for the faster-whisper trade-off curve.

## Troubleshooting

- **`no kernel image is available for execution on the device`** — CUDA/CTranslate2 version mismatch. RTX 40-series and newer (sm_89+/sm_120) need CTranslate2 ≥ 4.5 with CUDA 12.4+; RTX 50-series Blackwell wants 12.8. Force reinstall:
  ```bash
  ~/.claude/skills/local-ai-scribe/.venv/bin/python -m pip install --force-reinstall ctranslate2
  ```
- **First run is slow** — first invocation downloads ~1.6GB for `large-v3-turbo`. One-time cost; subsequent runs are offline.
- **`ffmpeg: command not found`** — install via `brew install ffmpeg` / `winget install Gyan.FFmpeg`. Raw 16kHz mono `.wav` works without ffmpeg, everything else needs it.
- **Hallucinations on silent regions** — VAD filter is on by default (`--vad_filter True`). If output still shows phantom phrases, append `-- --vad_threshold 0.6` to be stricter.
- **Wrong language detected (簡 instead of 繁 or vice versa)** — always pass `--language zh` explicitly, and seed with `-- --initial_prompt "繁體中文"` (or 簡體) to bias output.
- **`OMP: Error #15: Initializing libiomp5.dylib, but found libiomp5.dylib already initialized.`** — Intel OpenMP conflict between ctranslate2 and PyTorch (both link the same lib). `transcribe.sh` sets `KMP_DUPLICATE_LIB_OK=TRUE` automatically; if it still happens, export it manually before invoking the script.
- **`Fatal Python error: Segmentation fault` during HF model conversion** — environmental ABI bug, reproducibly triggered by **Intel macOS + Python 3.9 (Apple CommandLineTools) + torch 2.2.x** when converting large (≥1B param) models. Even faulthandler can't dump a full stack. Workarounds:
  1. Install Python 3.10+ via `brew install python@3.11` and rebuild the venv (delete `~/.claude/skills/local-ai-scribe/.venv` and let `bootstrap.sh` recreate it with the new interpreter).
  2. Look for a pre-converted CT2 version of the model on Hugging Face (search for the original model name plus "ct2" or "faster-whisper") — those load directly via `--model_directory <local-snapshot>` without invoking the converter.
  3. Fall back to `large-v3-turbo` + a richer `--initial_prompt` and `--hotwords` — empirically this recovers most of the quality gap for proper-noun-heavy audio.

## Why faster-whisper over openai/whisper or whisper.cpp

faster-whisper is the right pick for *this skill* (the LLM-driven, cross-platform, zero-setup use case): HF Hub model auto-download, pip-installable on Win/macOS Intel/macOS ARM, native JSON/SRT/VTT output, built-in VAD. See the *Quality trade-offs* section above for what we give up — chiefly cleaner punctuation and slightly tighter word-choice on Chinese. Two other platform-level limitations to know:

- **No GPU on Apple Silicon** — CTranslate2 has no Metal backend, so M-series Macs run on CPU. `large-v3-turbo` int8 is still faster than realtime for typical audio. If you regularly transcribe long files on a Mac and Metal acceleration matters more than HF auto-download, switch to `whisper.cpp`.
- **`--model` only accepts a fixed shortcut list** — the skill papers over this by auto-converting any HF repo id (containing `/`) via `ct2-transformers-converter` on first use; see the BELLE-2 example.

## Confidence review + honesty (for sensitive recordings)

For sensitive recordings (medical visits, legal, family) the goal isn't just a transcript — it's being honest about what was misheard. The engine handles noisy audio better than you'd expect (its VAD filter is robust), so most recordings transcribe fine; what these need on top is a **review of what to double-check** and **discipline about uncertainty**. After a normal `transcribe.sh` run, use `scripts/analyze.py`, then apply the honesty rules below when turning the transcript into 逐字稿 / 重點 / 家人版.

### Flag what to verify
```bash
python3 scripts/analyze.py <out_dir>/<basename>.json
```
Reads the engine's own per-segment signals (`avg_logprob` / `no_speech_prob` / `compression_ratio`, all in the JSON) and prints a short verdict plus a list of segments worth verifying — low-confidence spots, plus anything containing **numbers, doses, dates, or units** (in a clinical context, the dangerous things to get wrong). Downloads nothing, needs no setup.

### Honesty rules for the human-facing output
- **Uncertainty must survive downstream.** Mark genuinely unclear spots `〔？〕`; never silently resolve them. Carry the analyze.py items — **especially numbers / doses / dates / names** — into *every* version, including a plain-language family summary, rendered as a hedge (`聽不清楚，需向醫師確認：可能是…`), not a stated fact.
- **Record, don't interpret.** Attribute statements to the speaker (`醫師表示…`); add no diagnosis or advice of your own.
- **Clinical content** → footer on any summary: *this is a transcription aid, not medical advice; verify any clinical detail with the physician.*

### If a run comes back looped or garbled
That usually means the audio is noisy — speech buried under low-frequency rumble (a phone in a pocket, a clinic across a desk). VAD handles silence but not buried speech. Options, cheapest first:
1. **Priming is the biggest lever**: re-run with `--language` pinned + `--model BELLE-2/Belle-whisper-large-v3-zh-punct` + a domain `--initial_prompt` (see *Domain priming* above).
2. **Last resort — pre-clean, then transcribe the cleaned file**:
   ```bash
   ffmpeg -i noisy.m4a -af "highpass=f=120,lowpass=f=7500,afftdn=nr=12:nf=-25,dynaudnorm=f=150:g=15:p=0.9" -ar 16000 -ac 1 clean.wav
   ```
   The high-pass strips the low-frequency rumble that masks speech; this can recover speech from recordings where low-frequency noise dominates. Then run `transcribe.sh --input clean.wav`.

### Privacy at rest
For sensitive audio, write outputs somewhere **not** cloud-synced (avoid iCloud-backed `~/Desktop` / `~/Documents` / `~/Downloads`), and delete any intermediate cleaned WAV afterward. Audio never leaves the machine — the only network access is the one-time model download.

## Summaries & notes (turn a transcript into something usable)

A raw transcript isn't the end goal for most recordings — a meeting, a clinic visit, or an interview is better served by structured notes the user can act on. When the user asks for 重點 / summary / notes / 會議記錄 / action items / 就診重點 / 摘要 — or anything that implies "I want to use this, not just read it" — follow this workflow instead of (or after) delivering the plain transcript:

### Workflow

1. **Transcribe** as normal (`transcribe.sh`). Use `--output-format json` to get the segment-level data.
2. **Run analyze.py** on the JSON output:
   ```bash
   python3 scripts/analyze.py <out_dir>/<basename>.json
   ```
   Collect the verdict and the low-confidence list (flagged segments + any segments containing numbers / doses / dates / units).
3. **Pick a template** from [`references/summary-templates.md`](references/summary-templates.md):
   - **Template A (General notes)** — for meetings, lectures, interviews, podcasts. Sections: TL;DR, Key points, Decisions, Action items, Open questions, ⚠ Verify.
   - **Template B (Sensitive / clinical)** — for medical, legal, or family recordings. Sections: What happened, What was said (attributed), Medications / numbers / dates, Follow-ups, ⚠ Verify with the source. Ends with the "not medical/legal advice" footer.

   **Default rule**: if the recording touches health, legal status, medication, or personal vulnerability → Template B. Everything else → Template A. When in doubt, ask.

4. **Write the summary**, applying the honesty rules from the "Confidence review + honesty" section above:
   - Every item in analyze.py's low-confidence list must appear in the `⚠ Verify` section — never silently dropped.
   - Numbers, doses, dates flagged by analyze.py carry the `〔？〕` marker into the summary — never stated as plain fact.
   - All statements attributed to their speaker; no diagnosis, advice, or editorial added.
   - Template B summaries always end with the "not medical/legal advice" footer, including simplified family-facing versions.
   - Write in the language of the transcript; preserve the honesty markers in every version.

The full template text and per-template notes live in [`references/summary-templates.md`](references/summary-templates.md). Load it when writing any summary.
