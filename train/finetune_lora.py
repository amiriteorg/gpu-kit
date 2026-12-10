"""LoRA fine-tune of a Hugging Face causal LM on a chat dataset (TRL SFT).

Every setting comes from an environment variable, so the SkyPilot task's
`envs:` (or `gk launch --env K=V`) controls the run:

  BASE_MODEL   model id on the Hub              (default Qwen/Qwen2.5-7B-Instruct)
  DATA_PATH    JSONL, one {"messages": [{"role", "content"}, ...]} per line
  OUTPUT_DIR   where adapters and checkpoints go (default outputs/)
  HF_REPO      if set, push checkpoints and the final adapter there (private)
  EPOCHS, LR, LORA_R, LORA_ALPHA, MAX_LEN, BATCH, GRAD_ACCUM, SAVE_STEPS, MAX_STEPS
  SMOKE=1      CPU smoke test: fp32, no GPU check, tiny run

Fails fast if there is no GPU, so a broken machine does not bill for hours.
"""

import json
import os
import sys

import torch
from datasets import load_dataset
from peft import LoraConfig
from trl import SFTConfig, SFTTrainer


def env(name, default, cast=str):
    v = os.environ.get(name, "")
    return cast(v) if v != "" else default


def main():
    smoke = env("SMOKE", 0, int) == 1
    base = env("BASE_MODEL", "Qwen/Qwen2.5-7B-Instruct")
    data_path = env("DATA_PATH", "data/train.jsonl")
    out = env("OUTPUT_DIR", "outputs")
    hf_repo = env("HF_REPO", "")

    if not smoke:
        if not torch.cuda.is_available():
            sys.exit("no CUDA GPU visible to torch (driver/CUDA mismatch?); stopping before spending more")
        print(f"gpu: {torch.cuda.get_device_name(0)}, torch {torch.__version__}, cuda {torch.version.cuda}", flush=True)
    if hf_repo and not os.environ.get("HF_TOKEN"):
        sys.exit("HF_REPO is set but HF_TOKEN is not; results could not be saved")

    ds = load_dataset("json", data_files=data_path, split="train")
    if "messages" not in ds.column_names:
        sys.exit(f"{data_path}: each line needs a 'messages' list; columns are {ds.column_names}")
    print(f"data: {len(ds)} examples from {data_path}", flush=True)

    bf16 = (not smoke) and torch.cuda.is_bf16_supported()
    cfg = SFTConfig(
        output_dir=out,
        num_train_epochs=env("EPOCHS", 1.0, float),
        max_steps=env("MAX_STEPS", -1, int),
        learning_rate=env("LR", 2e-4, float),
        per_device_train_batch_size=env("BATCH", 4, int),
        gradient_accumulation_steps=env("GRAD_ACCUM", 4, int),
        max_length=env("MAX_LEN", 2048, int),
        activation_checkpointing=not smoke,
        bf16=bf16,
        logging_steps=1 if smoke else 10,
        save_strategy="steps",
        save_steps=env("SAVE_STEPS", 200, int),
        save_total_limit=2,
        lr_scheduler_type="cosine",
        warmup_steps=0.03,  # a float below 1 is a ratio of total steps
        report_to="none",
        use_cpu=smoke,  # smoke test stays off CUDA/MPS so it behaves the same on any machine
        model_init_kwargs={"dtype": torch.bfloat16 if bf16 else torch.float32},
        push_to_hub=bool(hf_repo),
        hub_model_id=hf_repo or None,
        hub_private_repo=True,
        hub_strategy="every_save",
    )
    peft = LoraConfig(
        r=env("LORA_R", 16, int),
        lora_alpha=env("LORA_ALPHA", 32, int),
        lora_dropout=0.05,
        target_modules="all-linear",
        task_type="CAUSAL_LM",
    )
    trainer = SFTTrainer(model=base, args=cfg, train_dataset=ds, peft_config=peft)
    result = trainer.train()
    trainer.save_model(out)
    with open(os.path.join(out, "gk_run.json"), "w") as f:
        json.dump({"base_model": base, "data": data_path, "examples": len(ds),
                   "metrics": result.metrics, "hf_repo": hf_repo}, f, indent=2)
    if hf_repo:
        trainer.push_to_hub(commit_message="final LoRA adapter")
        print(f"saved: https://huggingface.co/{hf_repo}", flush=True)
    print(f"done: adapter in {out}/", flush=True)


if __name__ == "__main__":
    main()
