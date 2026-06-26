# Contributing

Thanks for helping improve **local-ai-scribe**! This is a single, self-contained Claude Code / AI-agent skill: the repo root *is* the skill (`SKILL.md` + `scripts/` + `references/`).

## Local setup

```bash
git clone https://github.com/kevin-kuantso/local-ai-scribe
cd local-ai-scribe
```

There's nothing to install up front — `scripts/transcribe.sh` bootstraps its own isolated venv on first run. You only need **Python 3.9+** on PATH, and **ffmpeg** for non-`.wav` inputs.

## Tests

Two layers, both run in CI:

```bash
# 1. Pure-Python unit tests for the confidence layer — fast, no model/ffmpeg needed
uv run --with pytest python -m pytest tests/test_analyze_score.py tests/test_analyze_verdict.py -v
#    (or: pip install pytest && python -m pytest tests/test_analyze_*.py -v)

# 2. End-to-end engine smoke test — bootstrap → probe → transcribe a 3s clip with `tiny`
bash tests/smoke.sh
```

Run both before opening a PR. Shell scripts are linted with `shellcheck --severity=error` in CI.

## Conventions

- **Keep the main venv lean.** `.venv/` holds inference only (`whisper-ctranslate2`). Heavy conversion deps (PyTorch, transformers) live in `.venv-convert/`, built lazily — never add them to the main path. This split is what keeps inference stable across platforms (see `SKILL.md` → *Two-venv architecture*).
- **`SKILL.md` is the agent's brain.** Behavior/triggering changes go there; `README.md` is for humans. Keep them consistent.
- **Be honest about trade-offs.** The "Why faster-whisper (and where it loses)" section sets the tone — document what a change costs, not just what it adds.
- Don't commit `.venv/`, `.venv-convert/`, `.models/`, or `__pycache__/` (already gitignored).
- Adding a model recommendation? Put the rationale in `references/models.md`.

## Pull requests

Open against `main`. Describe the problem you hit (not just the change), the platform you tested on, and paste the relevant test output. One focused change per PR.
