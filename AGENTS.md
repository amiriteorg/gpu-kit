# gpu-kit: rules for agents

This repository lets an agent rent cloud GPUs (RunPod, through [SkyPilot](https://github.com/skypilot-org/skypilot),
Apache-2.0) for short jobs such as fine-tuning, with guardrails so nothing bills by surprise.
Everything goes through `./bin/gk`. Read this file fully before running anything.

Works with any coding agent that can run shell commands: Codex and Cursor read this file directly,
Claude Code through `CLAUDE.md`, Gemini CLI through `GEMINI.md`. Only Claude Code also gets the hard
blocks in `.claude/settings.json`; every other agent must follow the rules below by itself.
`bin/gk` works from any directory; it finds the kit from its own path. After `./install.sh`, `gpukit` on PATH
is the same command; use it instead of bare `gk`, which Oh My Zsh aliases to gitk. Installing on a new machine: follow `INSTALL.md`.

## The one tool: `./bin/gk`

| Command | Effect | Needs the user's yes? |
|---|---|---|
| `gk doctor` | checks SkyPilot, the RunPod account, the Hugging Face token | no |
| `gk prices [GPU ...]` | hourly prices on RunPod | no |
| `gk plan TASK.yaml --hours H [--gpus G] [--env K=V]` | checks the task, prints MAX COST, dry run; exit 3 = launch would fail | no |
| `gk launch TASK.yaml --name N --hours H --approved ...` | **rents a GPU, costs money** | **yes, every time** |
| `gk status` / `gk logs NAME` / `gk cost` | what is running, output, spend | no |
| `gk pull NAME [REMOTE] [LOCAL]` | copies results back (default `outputs/` to `./outputs/NAME`) | no |
| `gk down NAME` / `gk reap` | deletes a gk machine / every overdue one | no (stopping saves money) |
| `gk login` | stores the RunPod key | **the user runs it in their own terminal** |

Run `gk` from the root of the repository that holds the task's files (`workdir: .` is that folder).

## Hard rules

1. **Money.** Never launch without an explicit yes from the user for that specific launch. Before asking,
   show them the `gk plan` output: the GPU options, their $/h, the `--hours` limit and the MAX COST line
   (priciest option x (hours + 45 min setup allowance + idle minutes)). Only then add `--approved`.
   A yes covers one launch, not the next one or a relaunch after a failure. To make the price exact
   rather than a range, pass one GPU with `--gpus H100:1`.
2. **Do not bypass gk.** Do not call `sky launch`, `sky exec`, `sky start`, `sky jobs launch`, `sky serve up`
   or `sky autostop` directly (Claude Code blocks them in `.claude/settings.json`). gk adds the time limit,
   autodown, the ledger and the checks. Read-only `sky status`, `sky logs`, `sky queue`, `sky gpus list` are fine.
3. **Limits.** `--hours` max 8, one GPU, unless the user asked for more; then use `--allow-long` /
   `--allow-multi-gpu` and say so. Never raise the defaults in `bin/gk` to get around them.
4. **Secrets.** Never ask the user to paste a key into the chat, never read `~/.runpod/`,
   `~/.cache/huggingface/token` or `.env` files, never print a key. Keys reach the machine only through a
   task's `secrets:` block (value `null`); gk passes them from the local environment. If `gk doctor` says
   an account is missing, tell the user the exact command to run in their own terminal (`gk login`,
   `hf auth login`) and wait.
5. **Results survive the machine.** Autodown deletes the machine and its disk. Before launching, make sure the
   results will be saved: set `HF_REPO` (pushed to a private Hugging Face repo as training saves), or plan
   to `gk pull` within the idle window (`--idle`, default 20 min) after the job ends.
6. **Clean up.** After a job: pull or confirm the Hub push, then `gk down NAME`. Before ending a session, run
   `gk status`; if anything of yours is still running, tell the user (name, how long, $/h) or delete it.
   If `gk status` shows OVERDUE, run `gk reap`.
7. **Never weaken a guard to get green.** Don't edit `bin/gk`'s limits, delete or loosen tests, or remove deny
   rules. If a guard is wrong, explain why to the user and change it only with their OK, with a test.

## Workflow for a fine-tune

1. `./bin/gk doctor`: fix anything missing (the user runs logins). Until RunPod is connected, `gk plan`
   still prints prices and MAX COST but exits 3; you may show that to the user, but you cannot launch.
2. Write or adapt a task in `tasks/` (see "Writing a task"). Smoke-test the training code on CPU first,
   like `tests/smoke_train.sh`, so the GPU hours are not spent on a typo.
3. `./bin/gk plan tasks/X.yaml --hours H`: show the user the price and the limits; get a yes.
   `--hours` is a kill limit, not a target: size the training itself with the dataset and EPOCHS or
   MAX_STEPS, and set `--hours` a bit above the expected time (download + setup + training).
   Ask where results should go: `--env HF_REPO=<their-hf-user>/<name>` (private) or `gk pull`.
4. `./bin/gk launch tasks/X.yaml --name short-name --hours H --approved`. It blocks through provisioning
   and setup (often 5 to 15 minutes), then returns while the job runs; follow with `./bin/gk logs short-name`.
5. When done: `./bin/gk pull gk-short-name` (or check the Hub repo), then `./bin/gk down gk-short-name`.
6. Report: what ran, how long, the cost (`gk cost`), where the results are.

## Writing a task

A task is a SkyPilot YAML file ([reference](https://docs.skypilot.co/en/latest/reference/yaml-spec.html)).
`tasks/finetune-lora.yaml` is the reference example (LLM LoRA). A task must:

- request GPUs in `resources.accelerators` (RunPod names: `H100`, `H100-SXM`, `H100-NVL`, `H200-SXM`, `B200`;
  a set like `{H100:1, H200-SXM:1}` lets SkyPilot pick the cheapest available);
- pin its dependencies, and install torch for a CUDA build the host driver supports (cu126 is safe);
- fail fast if no GPU is visible, before downloading models or data;
- save checkpoints during training and push them to `HF_REPO`, or write to `outputs/` for `gk pull`;
- declare secrets as `secrets: {HF_TOKEN: null}`, never inline (gk refuses literal keys).

gk wraps `run` in `timeout --hours`, adds `--down -i IDLE`, and names the machine `gk-NAME`
(every command accepts the name with or without `gk-`). Paths in a task (`workdir`, `file_mounts`) are
relative to the directory you run gk from.

## Checks

- `./tests/test_gk.sh`: guardrail tests, offline (a fake `sky`); run after any change to `bin/`.
- `./tests/test_install.sh`: installer tests in a throwaway HOME (no downloads).
- `./tests/smoke_train.sh`: CPU smoke test of `train/finetune_lora.py` with the pinned versions and a tiny
  model. First run downloads a few GB (torch and friends) into a temp venv and takes a few minutes.
- `data/train.jsonl` has 12 examples: it tests the pipeline end to end, it is not a real training set.

## Layout

```
install.sh          installer (deps, gk on PATH, agent skills)   INSTALL.md   install steps for agents
agents/SKILL.md.tmpl  the skill/context file the installer writes for each agent
bin/gk              the CLI (bash)            bin/gk_task.py   task checks + time-limit wrapper
tasks/*.yaml        SkyPilot tasks            train/           training scripts + pinned requirements
data/train.jsonl    tiny example dataset      tests/           test_gk.sh, smoke_train.sh
~/.gpu-kit/clusters.tsv   ledger of machines gk launched (name, start, hours, idle)
~/.gpu-kit/tasks/         guarded task copies gk generates (plan and launch write here, never in the repo)
```
