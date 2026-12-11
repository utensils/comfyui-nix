#!/usr/bin/env bash
# Download PuLID adapter and InsightFace AntelopeV2 models for ComfyUI.
# Usage: ./scripts/download-pulid-models.sh [data-directory]
set -euo pipefail

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  sed -n '2,3p' "$0"
  exit 0
fi

if [[ "$(uname)" == "Darwin" ]]; then
  DEFAULT_DIR="$HOME/Library/Application Support/comfy-ui"
else
  DEFAULT_DIR="$HOME/.config/comfy-ui"
fi

DATA_DIR="${1:-$DEFAULT_DIR}"
MODELS_DIR="$DATA_DIR/models"
for cmd in curl unzip; do
  command -v "$cmd" >/dev/null || { echo "Missing required command: $cmd" >&2; exit 1; }
done

mkdir -p "$MODELS_DIR/pulid" "$MODELS_DIR/insightface/models/antelopev2"

PULID_MODEL="$MODELS_DIR/pulid/ip-adapter_pulid_sdxl_fp16.safetensors"
if [[ ! -f "$PULID_MODEL" ]]; then
  echo "Downloading PuLID adapter (~791 MB)..."
  curl -fL "https://huggingface.co/huchenlei/ipadapter_pulid/resolve/main/ip-adapter_pulid_sdxl_fp16.safetensors" \
    -o "$PULID_MODEL" --progress-bar
fi

ANTELOPE_DIR="$MODELS_DIR/insightface/models/antelopev2"
if [[ ! -f "$ANTELOPE_DIR/glintr100.onnx" ]]; then
  echo "Downloading InsightFace AntelopeV2 (~428 MB)..."
  ANTELOPE_ZIP="$MODELS_DIR/insightface/models/antelopev2.zip"
  curl -fL "https://huggingface.co/MonsterMMORPG/tools/resolve/main/antelopev2.zip" \
    -o "$ANTELOPE_ZIP" --progress-bar
  unzip -o "$ANTELOPE_ZIP" -d "$MODELS_DIR/insightface/models/"
  rm -f "$ANTELOPE_ZIP"
fi

echo "PuLID models ready under $MODELS_DIR"
