#!/usr/bin/env bash
# Installer tests in a throwaway HOME. --skip-deps, so nothing is downloaded.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home"; mkdir -p "$HOME"
unset XDG_BIN_HOME GK_REPO GK_DIR
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "ok   $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; [ -z "${2:-}" ] || echo "     $2"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

# --- install from the checkout, all three agents
out="$(sh "$ROOT/install.sh" --skip-deps --agents claude,codex,gemini 2>&1)"; rc=$?
[ $rc -eq 0 ] && ok "install exits 0" || bad "install exit $rc" "$out"
check "gk linked into ~/.local/bin"        '[ -L "$HOME/.local/bin/gk" ]'
check "linked gk runs and finds the kit"   '"$HOME/.local/bin/gk" help | grep -q "kit: $ROOT"'
check "gpukit linked too and runs"         '[ -L "$HOME/.local/bin/gpukit" ] && "$HOME/.local/bin/gpukit" help | grep -q "kit: $ROOT"'
check "skill tells agents to use gpukit"   'grep -q "Run it as \`gpukit\`" "$HOME/.claude/skills/gpu-kit/SKILL.md"'
check "claude skill written"               'grep -q "name: gpu-kit" "$HOME/.claude/skills/gpu-kit/SKILL.md"'
check "skill has the kit path filled in"   'grep -q "$ROOT/AGENTS.md" "$HOME/.claude/skills/gpu-kit/SKILL.md" && ! grep -q "{{KIT}}" "$HOME/.claude/skills/gpu-kit/SKILL.md"'
check "codex skill written"                '[ -s "$HOME/.codex/skills/gpu-kit/SKILL.md" ]'
check "gemini extension manifest is JSON"  'python3 -I -c "import json,sys;d=json.load(open(sys.argv[1]));assert d[\"contextFileName\"]==\"GEMINI.md\"" "$HOME/.gemini/extensions/gpu-kit/gemini-extension.json"'
check "gemini context file written"        'grep -q "gpukit doctor" "$HOME/.gemini/extensions/gpu-kit/GEMINI.md"'
check "tells the user to run gpukit login" '[[ "$out" == *"gpukit login"* ]]'

# --- rerun is idempotent
sh "$ROOT/install.sh" --skip-deps --agents claude >/dev/null 2>&1 && ok "reinstall exits 0" || bad "reinstall failed"
check "one marker after reinstall"         '[ "$(grep -c "installed by gpu-kit" "$HOME/.claude/skills/gpu-kit/SKILL.md")" = 1 ]'

# --- auto detects only agents that exist
rm -rf "$HOME/.claude" "$HOME/.codex" "$HOME/.gemini"; mkdir -p "$HOME/.codex"
PATH="/usr/bin:/bin" sh "$ROOT/install.sh" --skip-deps >/dev/null 2>&1
check "auto: codex found and set up"        '[ -s "$HOME/.codex/skills/gpu-kit/SKILL.md" ]'
check "auto: no claude dir created"         '[ ! -e "$HOME/.claude" ]'

# --- uninstall removes only what gpu-kit wrote
mkdir -p "$HOME/.claude/skills/gpu-kit"; echo "my own skill" > "$HOME/.claude/skills/gpu-kit/SKILL.md"
sh "$ROOT/install.sh" --uninstall >/dev/null 2>&1
check "uninstall removes the gk link"       '[ ! -e "$HOME/.local/bin/gk" ]'
check "uninstall removes the gpukit link"   '[ ! -e "$HOME/.local/bin/gpukit" ]'
check "uninstall removes its codex skill"   '[ ! -e "$HOME/.codex/skills/gpu-kit" ]'
check "uninstall keeps a skill it did not write" 'grep -q "my own skill" "$HOME/.claude/skills/gpu-kit/SKILL.md"'

# --- uninstall leaves a gk link that belongs to something else
mkdir -p "$HOME/.local/bin"; ln -sfn /usr/bin/true "$HOME/.local/bin/gk"
sh "$ROOT/install.sh" --uninstall >/dev/null 2>&1
check "uninstall keeps a foreign gk link"   '[ "$(readlink "$HOME/.local/bin/gk")" = /usr/bin/true ]'
rm -f "$HOME/.local/bin/gk"

# --- an existing non-link gk is not overwritten
mkdir -p "$HOME/.local/bin"; echo "#!/bin/sh" > "$HOME/.local/bin/gk"
sh "$ROOT/install.sh" --skip-deps --agents none >/dev/null 2>&1
check "existing gk file left alone"         '[ ! -L "$HOME/.local/bin/gk" ]'
check "gpukit still linked when gk is taken" '[ -L "$HOME/.local/bin/gpukit" ]'
rm -f "$HOME/.local/bin/gk" "$HOME/.local/bin/gpukit"

# --- install by cloning a git URL (the committed HEAD of this repo)
if git -C "$ROOT" rev-parse HEAD >/dev/null 2>&1; then
  ( cd "$T" && sh "$ROOT/install.sh" --skip-deps --agents none --repo "file://$ROOT" --dir "$T/kit" ) >/dev/null 2>&1 \
    < /dev/null
  # run the copy of install.sh from outside any checkout, the way curl | sh would
  cp "$ROOT/install.sh" "$T/install.sh"; rm -rf "$T/kit"
  ( cd "$T" && sh "$T/install.sh" --skip-deps --agents none --repo "file://$ROOT" --dir "$T/kit" ) >/dev/null 2>&1
  check "clone: kit cloned to --dir"        '[ -x "$T/kit/bin/gk" ] && [ -f "$T/kit/AGENTS.md" ]'
  check "clone: gk links to the clone"      '[ "$(readlink "$HOME/.local/bin/gk")" = "$T/kit/bin/gk" ]'
  out="$( cd "$T" && sh "$T/install.sh" --skip-deps --agents none 2>&1 )"; rc=$?
  [ $rc -ne 0 ] && [[ "$out" == *"--repo"* ]] && ok "no checkout and no --repo: clear error" || bad "missing --repo not caught" "$out"
fi

echo; echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
