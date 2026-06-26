<!-- One focused change per PR. Describe the problem, not just the diff. -->

## What & why
<!-- What problem did you hit? What does this change do? -->

## Tested on
- Platform: <!-- OS + arch + Python version -->
- [ ] `python -m pytest tests/test_analyze_*.py` passes
- [ ] `bash tests/smoke.sh` passes (if you touched the engine path)
- [ ] `shellcheck --severity=error scripts/*.sh tests/*.sh` clean (if you touched shell)

## Checklist
- [ ] `SKILL.md` and `README.md` stay consistent (updated if behavior changed)
- [ ] No `.venv/`, `.venv-convert/`, `.models/`, or `__pycache__/` committed
- [ ] Trade-offs documented honestly (what it costs, not only what it adds)
