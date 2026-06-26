# Model selection guide

`--model` accepts three forms:

1. **Built-in shortcuts** — `tiny`, `base`, `small`, `medium`, `large-v3`, `large-v3-turbo`
2. **English-only variants** — append `.en` to the small/base/medium/tiny shortcuts (e.g. `small.en`) — 5–10 % more accurate on pure-English audio, slightly faster
3. **Any Hugging Face repo id** — e.g. `BELLE-2/Belle-whisper-large-v3-zh-punct`. faster-whisper / CTranslate2 will pull from HF Hub directly when the repo has the CTranslate2 conversion; otherwise it falls back to converting on-the-fly via the `transformers` pipeline.

Cache lives at `~/.cache/huggingface/`. First download for a large model is ~1.5GB; afterwards it's offline.

## General-purpose (multilingual)

| Model | Params | Disk | Approx RAM (FP16 / INT8) | Pick when |
| --- | --- | --- | --- | --- |
| `tiny` | 39M | ~75MB | 1.0 / 0.5 GB | Sanity-check pipeline, very weak hardware |
| `base` | 74M | ~140MB | 1.2 / 0.6 GB | Quick preview of long files |
| `small` | 244M | ~470MB | 2.0 / 1.0 GB | Acceptable quality on CPU-only laptops |
| `medium` | 769M | ~1.5GB | 5.0 / 2.5 GB | Good balance on older GPUs (GTX 1080, M1 CPU) |
| `large-v3` | 1.5B | ~3.0GB | 10 / 5 GB | Maximum accuracy, slowest |
| `large-v3-turbo` | 809M | ~1.6GB | 6 / 3 GB | **Default.** ~v3 quality at ~2× speed |

## Chinese (繁中 + 簡中)

Stock Whisper handles Chinese tokens but tends to **drop punctuation** and confuse 簡/繁. The BELLE-2 fine-tunes are the consensus best open option:

| HF repo | Notes |
| --- | --- |
| `BELLE-2/Belle-whisper-large-v3-zh-punct` | **Recommended.** Adds full punctuation pass. ~3 GB. Apache 2.0. |
| `BELLE-2/Belle-whisper-large-v3-zh` | Same fine-tune without the punctuation post-process. Apache 2.0. |

Always pair Chinese models with:

```
--language zh -- --initial_prompt "繁體中文逐字稿，主題：<your domain>"
```

The initial prompt seeds the decoder's vocabulary and is the single most effective lever for biasing 繁中 over 簡中 and rescuing domain-specific terms (人名、產品名、技術詞).

## English-only fast variants

Use `.en` suffixes when the audio is definitely English — they're trained only on English data and beat the multilingual model at the same size:

| Model | Pick when |
| --- | --- |
| `tiny.en` / `base.en` | Voice memos, podcasts on phone hardware |
| `small.en` | Meeting recordings on a laptop |
| `medium.en` | Lectures, interviews; sweet spot before going large |

## Other languages

Stock `large-v3-turbo` + `--language <code>` already covers 90+ languages competently — **start there**. Only reach for a fine-tune if accuracy on your specific audio is insufficient.

**Finding a good fine-tune yourself:**

1. Search Hugging Face for `whisper <language>` (e.g. `whisper japanese`, `whisper korean`, `whisper cantonese`).
2. Filter to repos that are:
   - Recently updated (within ~12 months — community fine-tunes go stale fast)
   - Based on `large-v3` or `large-v3-turbo` (not v2 or older Whisper)
   - Have a model card describing training data + WER vs base Whisper on a known benchmark
   - Permissive license (Apache 2.0 / MIT / CC-BY) — avoid `cc-by-nc` if commercial use matters
3. Sanity-check on a sample of your real audio before committing to a model.

> **Why no hardcoded repo list here.** Community fine-tunes get renamed, abandoned, or superseded every few months. A specific repo id written into this doc rots silently and points users at dead links. The pick-it-yourself flow above stays valid as the ecosystem evolves.

## Heuristics for picking from the Claude side

Walk this in order:

1. **Chinese content (mentioned, or file name suggests it)** → `BELLE-2/Belle-whisper-large-v3-zh-punct` + `--language zh`.
2. **Pure English + file > 30 min** → `medium.en` (faster than large, accuracy gap is small for clean English).
3. **User says "fast" or "preview"** → `small` (or `small.en` if English).
4. **No GPU + multilingual** → `medium` (running `large` int8 on a Mac CPU is painful — > 1.5× realtime).
5. **Accuracy is paramount, time isn't, GPU available** → `large-v3` (the non-turbo).
6. **Default catch-all** → `large-v3-turbo`.

## What the script handles automatically

You don't need flags for these:

- Device selection (CUDA if `nvidia-smi` works, else CPU).
- Compute precision (`float16` on GPU, `int8` on CPU).
- VAD filtering (on by default, reduces Whisper hallucinations on silence — set `-- --vad_threshold 0.6` to be stricter).
- Output directory (defaults to the input file's folder).

## What you should pass through with `--`

Useful `whisper-ctranslate2` flags that aren't first-class on this wrapper but are valuable:

- `--initial_prompt "..."` — seed vocabulary (most useful flag).
- `--vad_threshold 0.5` — bump to 0.6+ if you see hallucinations on silence.
- `--temperature 0` — fully greedy decoding; deterministic but can get stuck on repeats.
- `--condition_on_previous_text False` — disable cross-segment conditioning; helps when bad early segments poison later ones.
- `--task translate` — translate to English instead of transcribing.

Example:
```bash
bash ~/.claude/skills/local-ai-scribe/scripts/transcribe.sh \
  --input talk.m4a --language zh \
  -- --initial_prompt "繁體中文，主題：React 前端工程" --vad_threshold 0.6
```
