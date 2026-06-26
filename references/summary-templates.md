# Summary Templates

Loaded on demand when writing a structured summary from a transcript. Pick the template that fits the recording context; apply the honesty rules from SKILL.md's "Confidence review + honesty" section throughout.

---

## Template A — General notes

Use for: meetings, lectures, interviews, podcasts, standups, design reviews.

```
## TL;DR
<2–3 sentence plain-language gist of what happened / what was decided.>

## Key points
- <one bullet per distinct idea or finding>
- ...

## Decisions
- <decision> — made by <person/group if stated>
- ...

## Action items
- <what> — <owner if stated> / due: <date or "not stated">
- ...

## Open questions
- <question left unresolved or deferred>
- ...

## ⚠ Verify (low-confidence)
Items flagged by analyze.py — numbers, names, dates, and low-probability segments.
Double-check these before acting on them.
- [<timestamp>] "<segment text>" — <reason: low logprob / no_speech / number/date>
- ...
```

### Notes on Template A

- **TL;DR** should cover the main outcome, not just the topic. If no outcome exists ("team discussed options, no decision"), say so.
- **Action items** use the `— owner / what / due` format so they can be pasted into a task tracker. If any field is unstated in the recording, write "not stated" rather than guessing.
- **⚠ Verify** is not optional — paste the raw analyze.py output here and trim only obvious noise. Never silently drop flagged items.
- Write in the language of the transcript. If the recording is mixed (e.g., Mandarin with English technical terms), match that register.

---

## Template B — Sensitive / clinical

Use for: medical visits, specialist consultations, legal meetings, family-care discussions, therapy sessions. Applies whenever the recording touches health, legal status, medication, or personal vulnerability.

```
## What happened
<Plain-language account of the visit or meeting — who was there, what the appointment was for, overall outcome.>

## What was said
Attribute every statement to its speaker. Do not interpret; record.
- 醫師表示：<verbatim or close paraphrase>
- 患者/家屬詢問：<verbatim or close paraphrase>
- [Speaker]：<...>

## Medications / numbers / dates
List EVERY number, dose, date, frequency, and unit mentioned.
If the segment was flagged by analyze.py OR the audio was unclear, render it with the uncertainty marker — never state it as a plain fact.
- <medication name>：<dose>〔？〕 — <frequency>〔？〕 — 來源：<speaker>，<timestamp>
- 回診日期：<date>〔？〕（若音訊不清請向醫師確認）
- <other number / unit>：<value>〔？〕

## Follow-ups / to-do
- <action> — 由 <person>，期限：<date if stated>
- ...

## ⚠ Verify with the source
Items from analyze.py that must be confirmed directly with the professional.
- [<timestamp>] "<segment text>" — <reason>
- ...

---
*This is a transcription aid, not medical or legal advice. Any clinical or legal detail — especially medications, doses, dates, and instructions — must be verified directly with the relevant professional before acting on it.*
```

### Notes on Template B

- **Bilingual-aware**: write the summary in the language spoken in the recording (e.g., 繁中 prose for a Mandarin consultation). Keep technical terms (drug names, procedure codes) in whatever language they appeared — do not translate them and introduce new errors.
- **〔？〕 is mandatory on every flagged item** — not a nice-to-have. The honesty rule in SKILL.md says uncertainty must survive into every downstream version, including a simplified family summary. Never remove the marker just to make the text read more smoothly.
- **Record, don't interpret**: "醫師表示需要追蹤" is fine. "醫師認為病情惡化" is not (it adds your inference). Stick to what was said.
- **The footer is non-negotiable** for any output that contains clinical or legal content. It must appear on every version, including simplified lay summaries written for family members.
- If the speaker attribution is genuinely unclear from the audio, write "（發言者不明）" rather than guessing.
