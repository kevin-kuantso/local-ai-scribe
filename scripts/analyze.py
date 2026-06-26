"""Deterministic analysis of a whisper transcript json: verdict + health score + low-confidence list."""
import re

DEFAULT_WEIGHTS = {"logprob": 0.25, "nospeech": 0.15, "comp": 0.15, "repeat": 0.20, "yield": 0.25}
COMP_THR = 2.4


def clamp(x, lo, hi):
    return max(lo, min(hi, x))


def seg_duration(seg):
    return max(0.0, seg["end"] - seg["start"])


def char_bigram_repeat_ratio(text):
    chars = [c for c in text if not c.isspace()]
    if len(chars) < 2:
        return 0.0
    bigrams = list(zip(chars, chars[1:]))
    return 1.0 - len(set(bigrams)) / len(bigrams)


def health_score(segments, audio_duration, weights=DEFAULT_WEIGHTS):
    if not segments or audio_duration <= 0:
        return 0.0
    total = sum(seg_duration(s) for s in segments)
    if total <= 0:
        return 0.0

    def wavg(fn):
        return sum(fn(s) * seg_duration(s) for s in segments) / total

    logprob_n = wavg(lambda s: clamp(s["avg_logprob"] + 1.0, 0, 1))
    nospeech_n = wavg(lambda s: 1.0 - s["no_speech_prob"])
    comp_n = wavg(lambda s: 1.0 if s["compression_ratio"] <= COMP_THR
                  else clamp((4.0 - s["compression_ratio"]) / 1.6, 0, 1))
    repeat_n = 1.0 - char_bigram_repeat_ratio(" ".join(s["text"] for s in segments))
    yield_n = clamp(total / audio_duration, 0, 1)
    return (weights["logprob"] * logprob_n + weights["nospeech"] * nospeech_n +
            weights["comp"] * comp_n + weights["repeat"] * repeat_n +
            weights["yield"] * yield_n)


LOGPROB_THR = -1.0
NOSPEECH_THR = 0.6
LOOP_DUP_LINE = 0.5
LOOP_COMP_FRAC = 0.3
LOW_CONF_FRACTION = 0.3
SILENT_NOSPEECH_FRAC = 0.6
SILENT_SNR_DB = 6.0

_VALUE_RE = re.compile(r"\d|mg|ml|cc|mmHg|顆|公斤|度|%")


def _frac(segments, pred):
    return sum(1 for s in segments if pred(s)) / len(segments) if segments else 0.0


def duplicate_line_ratio(segments):
    if not segments:
        return 0.0
    texts = [s["text"].strip() for s in segments]
    return 1.0 - len(set(texts)) / len(texts)


def _dur_weighted_frac(segments, pred):
    total = sum(seg_duration(s) for s in segments)
    if total <= 0:
        return 0.0
    return sum(seg_duration(s) for s in segments if pred(s)) / total


def _is_silent_audio(measure):
    snr = (measure or {}).get("snr_db")
    return snr is not None and snr < SILENT_SNR_DB


def classify_verdict(segments, measure=None):
    if not segments:
        return "silent" if _is_silent_audio(measure) else "silent_uncertain"
    if (duplicate_line_ratio(segments) >= LOOP_DUP_LINE
            or _frac(segments, lambda s: s["compression_ratio"] > COMP_THR) >= LOOP_COMP_FRAC):
        return "loop"
    if _frac(segments, lambda s: s["no_speech_prob"] > NOSPEECH_THR) >= SILENT_NOSPEECH_FRAC:
        if measure is None:
            return "silent_uncertain"
        return "silent" if _is_silent_audio(measure) else "low_conf"
    if _dur_weighted_frac(segments, lambda s: s["avg_logprob"] < LOGPROB_THR) >= LOW_CONF_FRACTION:
        return "low_conf"
    return "ok"


def contains_value(text):
    return bool(_VALUE_RE.search(text))


def extract_low_confidence(segments):
    out = []
    for s in segments:
        reasons = []
        if s["avg_logprob"] < LOGPROB_THR:
            reasons.append("low_logprob")
        if s["no_speech_prob"] > NOSPEECH_THR:
            reasons.append("no_speech")
        if s["compression_ratio"] > COMP_THR:
            reasons.append("high_compression")
        if contains_value(s["text"]):
            reasons.append("number_date_unit")
        if reasons:
            out.append({"start": s["start"], "end": s["end"],
                        "text": s["text"], "reasons": reasons})
    return out


def analyze(transcript, measure=None):
    segs = transcript.get("segments", [])
    audio_dur = (measure or {}).get("duration") or max((s["end"] for s in segs), default=0.0)
    return {
        "verdict": classify_verdict(segs, measure),
        "score": health_score(segs, audio_dur),
        "low_confidence": extract_low_confidence(segs),
    }


def main():
    import argparse
    import json
    ap = argparse.ArgumentParser(
        description="Score a transcript JSON and list segments worth verifying (low confidence).")
    ap.add_argument("transcript_json", help="a transcribe.sh JSON output file")
    a = ap.parse_args()
    with open(a.transcript_json, encoding="utf-8") as f:
        t = json.load(f)
    r = analyze(t, None)
    print(json.dumps({"verdict": r["verdict"], "score": round(r["score"], 3),
                      "low_confidence_count": len(r["low_confidence"])}, ensure_ascii=False))
    print(json.dumps(r["low_confidence"], ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
