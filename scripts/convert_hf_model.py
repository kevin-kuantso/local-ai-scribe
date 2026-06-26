#!/usr/bin/env python3
"""
Convert a Hugging Face Whisper model (PyTorch format) to faster-whisper's
CTranslate2 format, in-process via the converter's Python API.

We deliberately bypass the `ct2-transformers-converter` CLI entrypoint
because its argparse main() segfaults on Intel macOS + Python 3.9 + torch 2.2.x
(observed reproducibly: even `openai/whisper-tiny` crashes via the CLI but
succeeds via the Python class API on the same interpreter).

Usage:
    convert_hf_model.py <hf_repo_id_or_local_path> <output_dir> [--quantization int8]

Exit codes:
    0 success
    1 input model not loadable
    2 dependencies missing (run bootstrap.sh)
    3 conversion failed
"""
import argparse
import faulthandler
import sys
import traceback
from pathlib import Path


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("model", help="HF repo id (owner/name) or local model directory")
    p.add_argument("output_dir", help="Where to write the CTranslate2 model")
    p.add_argument(
        "--quantization",
        default="int8",
        choices=["int8", "int8_float16", "int8_bfloat16", "int16", "float16", "bfloat16", "float32"],
        help="Quantization for the CT2 model (default: int8)",
    )
    p.add_argument(
        "--copy-file",
        action="append",
        default=[
            "tokenizer.json",
            "preprocessor_config.json",
            "generation_config.json",
            "special_tokens_map.json",
        ],
        help="Files to copy from the HF repo alongside the converted weights (can repeat)",
    )
    args = p.parse_args()

    # Enable C-level traceback if we still hit a fault
    faulthandler.enable()

    try:
        from ctranslate2.converters.transformers import TransformersConverter
    except ImportError as e:
        print(
            f"[convert] Missing deps ({e}). Run bootstrap.sh and ensure transformers/torch installed.",
            file=sys.stderr,
        )
        sys.exit(2)

    print(f"[convert] HF model: {args.model}", file=sys.stderr)
    print(f"[convert] Output:    {args.output_dir}", file=sys.stderr)
    print(f"[convert] Quantize:  {args.quantization}", file=sys.stderr)

    try:
        converter = TransformersConverter(args.model, copy_files=args.copy_file)
        converter.convert(args.output_dir, quantization=args.quantization, force=True)
    except Exception:
        print("[convert] FAILED:", file=sys.stderr)
        traceback.print_exc(file=sys.stderr)
        sys.exit(3)

    # Sanity check: did we actually write the model file?
    if not Path(args.output_dir, "model.bin").is_file():
        print(f"[convert] FAILED: model.bin not found in {args.output_dir}", file=sys.stderr)
        sys.exit(3)

    print("[convert] OK", file=sys.stderr)


if __name__ == "__main__":
    main()
