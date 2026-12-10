#!/bin/sh
# gpu-kit installer: macOS or Linux (Windows: inside WSL).
#
#   ./install.sh                         from a checkout of the kit
#   curl -fsSL https://raw.githubusercontent.com/amiriteorg/gpu-kit/main/install.sh | sh
#
# What it does (nothing else):
#   1. installs uv if missing, then SkyPilot with RunPod support (pinned) as a uv tool
#   2. puts the kit at --dir (default ~/.local/share/gpu-kit) unless run from a checkout
#   3. links the command into ~/.local/bin as `gpukit` (always) and `gk` (short name; Oh My Zsh's
#      git plugin aliases gk to gitk, so instructions use gpukit)
#   4. tells each agent found (or named with --agents) that the kit exists:
#        claude  ~/.claude/skills/gpu-kit/SKILL.md
#        codex   ~/.codex/skills/gpu-kit/SKILL.md
#        gemini  ~/.gemini/extensions/gpu-kit/ (extension with the kit's rules as context)
#      Any other agent: point it at <kit>/AGENTS.md.
# It never asks for, reads or stores a key. Afterwards, in your own terminal: gk login
#
# Options:
#   --agents LIST   comma list of claude,codex,gemini; auto (default: those installed) or none
#   --repo URL      git URL to clone when not run from a checkout (default https://github.com/amiriteorg/gpu-kit, or GK_REPO)
#   --dir PATH      where to clone (default ~/.local/share/gpu-kit)
#   --skip-deps     do not install uv or SkyPilot
#   --uninstall     remove the gk link and the agent files (keeps SkyPilot and your keys)
set -eu

SKYPILOT_SPEC="skypilot[runpod]==0.14.3"
AGENTS="auto"; REPO="${GK_REPO:-https://github.com/amiriteorg/gpu-kit.git}"; DIR="${GK_DIR:-$HOME/.local/share/gpu-kit}"
SKIP_DEPS=0; UNINSTALL=0
BIN="${XDG_BIN_HOME:-$HOME/.local/bin}"

while [ $# -gt 0 ]; do
  case "$1" in
    --agents) AGENTS="${2:-}"; shift 2 ;;
    --agents=*) AGENTS="${1#*=}"; shift ;;
    --repo) REPO="${2:-}"; shift 2 ;;
    --dir) DIR="${2:-}"; shift 2 ;;
    --skip-deps) SKIP_DEPS=1; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    -h|--help) sed -n '2,27p' "$0" 2>/dev/null || true; exit 0 ;;
    *) echo "gpu-kit: unknown option $1" >&2; exit 2 ;;
  esac
done

say()  { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

case "$(uname -s)" in Linux|Darwin) ;; *) die "gpu-kit runs on macOS and Linux (on Windows, use WSL)" ;; esac

CLAUDE_SKILL="$HOME/.claude/skills/gpu-kit"
CODEX_SKILL="$HOME/.codex/skills/gpu-kit"
GEMINI_EXT="$HOME/.gemini/extensions/gpu-kit"
MARK="installed by gpu-kit"   # only files carrying this marker are ever removed

remove_if_ours() {  # remove_if_ours DIR: delete DIR only if gpu-kit wrote it
  [ -d "$1" ] || return 0
  if grep -rqs "$MARK" "$1"; then rm -rf "$1"; say "removed $1"; else warn "left $1 alone (not written by gpu-kit)"; fi
}

if [ "$UNINSTALL" = 1 ]; then
  for n in gpukit gk; do
    if [ -L "$BIN/$n" ] && case "$(readlink "$BIN/$n")" in */bin/gk) true ;; *) false ;; esac; then rm -f "$BIN/$n"; say "removed $BIN/$n"; fi
  done
  remove_if_ours "$CLAUDE_SKILL"; remove_if_ours "$CODEX_SKILL"; remove_if_ours "$GEMINI_EXT"
  say "done. SkyPilot, ~/.runpod, ~/.sky, ~/.gpu-kit and the kit folder were kept."
  echo "    To remove those too: uv tool uninstall skypilot; rm -rf ~/.sky ~/.gpu-kit; and delete the kit folder."
  exit 0
fi

# 1. dependencies
command -v git >/dev/null 2>&1 || die "git is required"
command -v rsync >/dev/null 2>&1 || warn "rsync is missing; gk pull needs it"
if [ "$SKIP_DEPS" = 0 ]; then
  export PATH="$BIN:$HOME/.cargo/bin:$PATH"
  if ! command -v uv >/dev/null 2>&1; then
    command -v curl >/dev/null 2>&1 || die "curl is required to install uv"
    say "installing uv (https://docs.astral.sh/uv/)"
    curl -LsSf https://astral.sh/uv/install.sh | sh
    command -v uv >/dev/null 2>&1 || die "uv installed but not on PATH; open a new shell and rerun"
  fi
  say "installing $SKYPILOT_SPEC"
  uv tool install --python 3.12 "$SKYPILOT_SPEC" >/dev/null 2>&1 \
    || uv tool install --python 3.12 --force "$SKYPILOT_SPEC"
  say "$("$BIN/sky" --version 2>/dev/null || sky --version)"
fi

# 2. the kit
SRC="$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)"
if [ -n "$SRC" ] && [ -x "$SRC/bin/gk" ] && [ -f "$SRC/AGENTS.md" ]; then
  KIT="$SRC"; say "using the kit at $KIT"
else
  [ -n "$REPO" ] || die "not run from a checkout: pass --repo <git-url> (or GK_REPO)"
  if [ -d "$DIR/.git" ]; then
    say "updating $DIR"; git -C "$DIR" pull --ff-only
  else
    [ ! -e "$DIR" ] || die "$DIR exists and is not a git checkout; choose another --dir"
    say "cloning $REPO into $DIR"; mkdir -p "$(dirname "$DIR")"; git clone --depth 1 "$REPO" "$DIR"
  fi
  KIT="$DIR"
fi
chmod +x "$KIT/bin/gk"

# 3. the command on PATH, as gpukit and gk
mkdir -p "$BIN"
for n in gpukit gk; do
  if [ -e "$BIN/$n" ] && [ ! -L "$BIN/$n" ]; then
    warn "$BIN/$n exists and is not a link; left alone"
  else
    ln -sfn "$KIT/bin/gk" "$BIN/$n"; say "linked $BIN/$n -> $KIT/bin/gk"
  fi
done
for sh_name in zsh bash; do
  command -v "$sh_name" >/dev/null 2>&1 || continue
  case "$sh_name" in
    zsh)  kind=$(zsh -ic 'whence -w gk' </dev/null 2>/dev/null | tail -n 1) ;;
    bash) kind=$(bash -ic 'type -t gk' </dev/null 2>/dev/null | tail -n 1) ;;
  esac
  case "$kind" in *alias*|*function*)
    warn "in $sh_name, gk is already a shell alias/function of yours (Oh My Zsh: gitk); use gpukit instead" ;;
  esac
done

# 4. agents
if [ "$AGENTS" = auto ]; then
  AGENTS=""
  { [ -d "$HOME/.claude" ] || command -v claude >/dev/null 2>&1; } && AGENTS="$AGENTS,claude"
  { [ -d "$HOME/.codex" ] || command -v codex >/dev/null 2>&1; } && AGENTS="$AGENTS,codex"
  { [ -d "$HOME/.gemini" ] || command -v gemini >/dev/null 2>&1; } && AGENTS="$AGENTS,gemini"
fi
[ "$AGENTS" != none ] || AGENTS=""

skill() {  # skill DEST_DIR
  mkdir -p "$1"
  sed "s#{{KIT}}#$KIT#g" "$KIT/agents/SKILL.md.tmpl" > "$1/SKILL.md"
  printf '\n<!-- %s; remove with: %s/install.sh --uninstall -->\n' "$MARK" "$KIT" >> "$1/SKILL.md"
}

for a in $(echo "$AGENTS" | tr ',' ' '); do
  case "$a" in
    claude) skill "$CLAUDE_SKILL"; say "Claude Code: skill at $CLAUDE_SKILL" ;;
    codex)  skill "$CODEX_SKILL";  say "Codex: skill at $CODEX_SKILL" ;;
    gemini)
      mkdir -p "$GEMINI_EXT"
      skill "$GEMINI_EXT"; mv "$GEMINI_EXT/SKILL.md" "$GEMINI_EXT/GEMINI.md"
      printf '{\n  "name": "gpu-kit",\n  "version": "1.0.0",\n  "description": "%s",\n  "contextFileName": "GEMINI.md"\n}\n' \
        "$MARK" > "$GEMINI_EXT/gemini-extension.json"
      say "Gemini CLI: extension at $GEMINI_EXT" ;;
    "") ;;
    *) warn "unknown agent '$a' (use claude, codex, gemini); point it at $KIT/AGENTS.md" ;;
  esac
done

# 5. what is left for the user
echo
case ":$PATH:" in *":$BIN:"*) ;; *) warn "$BIN is not on your PATH; add it, or call $BIN/gpukit" ;; esac
if "$KIT/bin/gk" doctor >/dev/null 2>&1; then
  say "ready. Restart your agent, then ask it for GPU work."
else
  say "installed. One step left, in your own terminal (not an agent chat):"
  echo "    gpukit login    # paste your RunPod API key; it stays in ~/.runpod"
  echo "    gpukit doctor   # should end with: ready"
  echo "    Tip: turn off auto top-up in RunPod billing so your credit balance caps spending."
fi
echo "    Other agents (Cursor, Aider, ...): tell them to read $KIT/AGENTS.md"
