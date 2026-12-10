# Install gpu-kit (instructions for an agent)

You are a coding agent and the user asked you to install gpu-kit: guarded GPU rental on RunPod through
SkyPilot. Follow these steps in order, run the commands yourself, and tell the user briefly what each did.

## 1. Install

```sh
curl -fsSL https://raw.githubusercontent.com/amiriteorg/gpu-kit/main/install.sh | sh
```

This clones https://github.com/amiriteorg/gpu-kit into `~/.local/share/gpu-kit`. From an existing checkout, run `./install.sh`
instead. Read the script first if your rules require it; it is short and commented.

It installs uv if missing, SkyPilot 0.14.3 with RunPod support, links the command into `~/.local/bin` as `gpukit` (and `gk`), and
registers the kit with the agents it finds (Claude Code skill, Codex skill, Gemini CLI extension).
Use `--agents claude|codex|gemini|none` to choose. It never asks for or reads a key.

Check: `gpukit help` prints the commands (or `~/.local/bin/gpukit help` if `~/.local/bin` is not on PATH).
Use `gpukit`, not `gk`, in shell commands: Oh My Zsh aliases `gk` to gitk. In the kit's docs `gk ...`
means the same command.

## 2. Connect the RunPod account (the user does this)

Run `gpukit doctor`. If it says the RunPod account is missing, tell the user, in plain words:

> One step only you can do: in your own terminal (not this chat), run `gpukit login` and paste your RunPod
> API key (create one at runpod.io, Settings, API Keys). It's stored on your computer; I never see it.
> Also turn off auto top-up in RunPod billing, so your credit balance is a hard spending cap.

Never ask for the key in the conversation, and never read `~/.runpod/`. Wait until the user says it is
done, then run `gpukit doctor` again; it should end with `ready`. Optional, same rule: `hf auth login` for
gated models and saving results to Hugging Face.

## 3. Learn the rules

Read `AGENTS.md` in the kit folder (the installer printed its path) in full and follow it for the rest
of the session. Do not rent a GPU as part of installing.

## 4. Tell the user it is ready

In a few lines: what was installed, whether RunPod is connected (or what they still need to do), that
they should restart their agent so it picks up the skill, and an example request such as
"fine-tune Qwen 7B on my data, at most 2 hours". You will show the max cost and ask before renting.

Uninstall: `<kit>/install.sh --uninstall` (keeps SkyPilot and keys; prints how to remove those).
