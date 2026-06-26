#!/usr/bin/env python3
"""
Detect the spoken language of an audio/video file using faster-whisper.

Loads the `tiny` model (~75MB, ~3s on CPU) and probes the first ~30 seconds
of audio. Cheap pre-flight check — run this before the expensive full
transcription whenever the user's intended language is ambiguous.

Output: one line of JSON to stdout, for example:
    {"language": "zh", "probability": 0.97, "duration_seconds": 1234.5}

Exit codes:
    0  success
    1  input file not found
    2  faster-whisper not installed (run bootstrap.sh first)
    3  detection failed (unreadable audio, codec issue, etc.)
"""
import argparse
import json
import sys
from pathlib import Path


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", help="Audio or video file to probe")
    parser.add_argument(
        "--model",
        default="tiny",
        help="Model size for detection (default: tiny — sufficient for language ID)",
    )
    args = parser.parse_args()

    if not Path(args.input).is_file():
        print(json.dumps({"error": f"file not found: {args.input}"}), file=sys.stderr)
        sys.exit(1)

    try:
        from faster_whisper import WhisperModel
    except ImportError:
        print(
            json.dumps({"error": "faster-whisper not installed; run bootstrap.sh first"}),
            file=sys.stderr,
        )
        sys.exit(2)

    try:
        # tiny on CPU int8 — language detection doesn't need a big model.
        model = WhisperModel(args.model, device="cpu", compute_type="int8")

        # transcribe() returns (segments_generator, info). `info` is populated
        # eagerly during the call, so we don't need to drain the generator —
        # bailing here means we only pay for the encoder pass on the first
        # ~30s, not full transcription.
        _segments, info = model.transcribe(
            args.input,
            beam_size=1,
            vad_filter=True,
            language=None,  # let Whisper detect
        )

        result = {
            "language": info.language,
            "probability": round(float(info.language_probability), 4),
            "duration_seconds": round(float(info.duration), 2),
        }
        print(json.dumps(result, ensure_ascii=False))
    except Exception as e:
        print(json.dumps({"error": f"detection failed: {e}"}), file=sys.stderr)
        sys.exit(3)


if __name__ == "__main__":
    main()
