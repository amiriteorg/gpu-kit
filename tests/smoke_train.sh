#!/usr/bin/env bash
# CPU smoke test of train/finetune_lora.py with the pinned libraries and a tiny model.
# Proves the script and the pins work together; it does not prove anything about GPUs.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${SMOKE_DIR:-$(mktemp -d)}"
uv venv -q --python 3.12 "$WORK/venv"
uv pip install -q --python "$WORK/venv/bin/python" "torch==2.14.1" -r "$ROOT/train/requirements.txt"
cd "$WORK"
SMOKE=1 MAX_STEPS=3 BATCH=2 GRAD_ACCUM=1 MAX_LEN=128 SAVE_STEPS=2 \
  BASE_MODEL="${SMOKE_MODEL:-trl-internal-testing/tiny-Qwen2ForCausalLM-2.5}" \
  DATA_PATH="$ROOT/data/train.jsonl" OUTPUT_DIR="$WORK/outputs" HF_REPO="" \
  "$WORK/venv/bin/python" -I "$ROOT/train/finetune_lora.py"
test -s "$WORK/outputs/adapter_model.safetensors"
test -s "$WORK/outputs/gk_run.json"
echo "smoke_train: PASS ($WORK/outputs)"
