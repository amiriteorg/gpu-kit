# gpu-kit

Rent an H100-class GPU on RunPod for a few hours, run a fine-tune, get the results back, and make sure
the machine is deleted. Built on [SkyPilot](https://github.com/skypilot-org/skypilot) (Apache-2.0),
with guardrails so an AI agent can drive it safely. Agents: read [AGENTS.md](AGENTS.md).

## One-time setup (you, in your terminal)

```sh
uv tool install --python 3.12 'skypilot[runpod]'   # already done on this Mac (0.14.3)
~/.t3/projects/gpu-kit/bin/gk login                # paste your RunPod API key; it stays in ~/.runpod
hf auth login                                      # optional: gated models + saving results to the Hub
~/.t3/projects/gpu-kit/bin/gk doctor               # should end with "ready"
```

In RunPod's billing settings, turn auto top-up off: your credit balance is then a hard spending cap,
whatever any tool does.

## Use

Point an agent at this folder and ask, e.g. "fine-tune Qwen 7B on my data in data/mine.jsonl, at most
2 hours". It shows you the max cost and the limits and waits for your yes. `--hours` is a hard cap, not
a target. The bundled `data/train.jsonl` (12 examples) only tests the pipeline. By hand:

```sh
bin/gk plan   tasks/finetune-lora.yaml --hours 2
bin/gk launch tasks/finetune-lora.yaml --name qwen-ft --hours 2 --approved --env HF_REPO=you/qwen-ft
bin/gk logs   qwen-ft
bin/gk pull   qwen-ft && bin/gk down qwen-ft
```

## Safety net

- Every job is killed after `--hours` (max 8 unless allowed), and the machine deletes itself after
  20 idle minutes (`--idle`).
- `gk status` shows time left and flags overdue machines; `gk reap` deletes them.
- gk only deletes machines it launched (named `gk-*`, listed in `~/.gpu-kit/clusters.tsv`).
- Task files can't contain keys; secrets come from your local logins.

Uninstall: `uv tool uninstall skypilot`, delete this folder and `~/.gpu-kit`, `~/.sky`, `~/.runpod`.
