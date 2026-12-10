# gpu-kit

Rent an H100-class GPU on RunPod for a few hours, run a fine-tune, get the results back, and make sure
the machine is deleted. Built on [SkyPilot](https://github.com/skypilot-org/skypilot) (Apache-2.0),
with guardrails so an AI agent can drive it safely. Agents: read [AGENTS.md](AGENTS.md).

## Install (any Mac or Linux machine, any agent)

```sh
curl -fsSL https://raw.githubusercontent.com/amiriteorg/gpu-kit/main/install.sh | sh
# or from a clone:
git clone https://github.com/amiriteorg/gpu-kit.git && cd gpu-kit && ./install.sh
```

This installs uv and SkyPilot (with RunPod support) if needed, links the command into `~/.local/bin` as
`gpukit` and `gk` (Oh My Zsh aliases `gk` to gitk, so type `gpukit` there), and
registers the kit with the agents on the machine: a Claude Code skill, a Codex skill and a Gemini CLI
extension (`--agents claude,codex,gemini|none` to choose). Any other agent: point it at `AGENTS.md`.
Or just tell your agent: "Fetch https://raw.githubusercontent.com/amiriteorg/gpu-kit/main/INSTALL.md and follow it."

Then, in your own terminal (keys never go through an agent):

```sh
gpukit login    # paste your RunPod API key; it stays in ~/.runpod
hf auth login   # optional: gated models + saving results to Hugging Face
gpukit doctor   # should end with "ready"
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

Uninstall: `./install.sh --uninstall` removes the `gk` link and agent files it wrote. To remove everything:
also `uv tool uninstall skypilot`, and delete this folder, `~/.gpu-kit`, `~/.sky` and `~/.runpod`.

## License

MIT, see [LICENSE](LICENSE). SkyPilot, which gpu-kit installs, is Apache-2.0.
