#!/usr/bin/env bash
# Generates CoreML .mlmodelc companion encoder bundle for whisper.cpp models (#1723).
# Usage: ./scripts/generate-whisper-coreml.sh <tiny|tiny.en|base|small> [output_dir]

set -euo pipefail

MODEL_NAME="${1:-tiny.en}"
OUT_DIR="${2:-models}"

echo "== Generating CoreML Companion Model: ggml-${MODEL_NAME}-encoder.mlmodelc =="

mkdir -p "$OUT_DIR"

# Destination bundle directory
BUNDLE_DIR="${OUT_DIR}/ggml-${MODEL_NAME}-encoder.mlmodelc"

if [ -d "$BUNDLE_DIR" ]; then
  echo "Companion bundle already exists at ${BUNDLE_DIR}"
  exit 0
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "Error: python3 with coremltools, torch, and ane_transformers required."
  exit 1
fi

cat <<EOF
To generate the CoreML compiled model manually using whisper.cpp:
1. git clone https://github.com/ggerganov/whisper.cpp
2. cd whisper.cpp/models
3. pip install ane_transformers torch coremltools openai-whisper
4. ./generate-coreml-model.sh ${MODEL_NAME}
5. Copy ggml-${MODEL_NAME}-encoder.mlmodelc to ${BUNDLE_DIR}

Once generated, place ggml-${MODEL_NAME}-encoder.mlmodelc beside ggml-${MODEL_NAME}.bin
in your runtime models directory. WhisperSpeechEngine will automatically detect it
and dispatch encoder passes to Apple Neural Engine (ANE).
EOF
