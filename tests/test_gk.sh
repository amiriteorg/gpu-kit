#!/usr/bin/env bash
# Guardrail tests for bin/gk. Uses a fake `sky` that records its arguments,
# so nothing is rented and no account is needed.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
GK="$ROOT/bin/gk"

# Fake sky: log argv; `status` lists clusters from $T/live.
cat > "$T/sky" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$T/sky.log"
case "\$1" in
  status) echo "NAME LAUNCHED"; cat "$T/live" 2>/dev/null ;;
  --version) echo "skypilot, version 0.0-fake" ;;
  gpus)
    echo "GPU   QTY  CLOUD   INSTANCE_TYPE   DEVICE_MEM  vCPUs  HOST_MEM  HOURLY_PRICE  HOURLY_SPOT_PRICE  REGION"
    case "\$3" in
      H100) echo "H100  1.0  RunPod  1x_H100_SECURE  0GB  16  176GB  \$ 2.890  -  IN"
            echo "H100-NVL  1.0  RunPod  1x_H100-NVL_SECURE  0GB  16  94GB  \$ 3.190  -  IN" ;;
      H100-SXM) echo "H100-SXM  1.0  RunPod  1x_H100-SXM_SECURE  0GB  20  125GB  \$ 3.990  -  IN" ;;
      H200-SXM) echo "H200-SXM  1.0  RunPod  1x_H200-SXM_SECURE  0GB  24  250GB  \$ 5.290  -  IN" ;;
    esac
    exit 1 ;;  # the real sky can exit non-zero here (e.g. when the reader closes the pipe)
  launch) [[ "\$*" == *--dryrun* ]] && [ -f "$T/dryrun_fail" ] && { echo "NoCloudAccessError"; exit 1; } ;;
esac
exit 0
EOF
chmod +x "$T/sky"; : > "$T/live"

export GK_SKY="$T/sky" GK_STATE="$T/state" HF_TOKEN="hf_fake_for_tests"
export GK_PYTHON="${GK_PYTHON:-$HOME/.local/share/uv/tools/skypilot/bin/python}"
[ -x "$GK_PYTHON" ] || GK_PYTHON=python3
TASK="$ROOT/tasks/finetune-lora.yaml"

pass=0; fail=0
ok()  { pass=$((pass+1)); echo "ok   $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; [ -z "${2:-}" ] || echo "     $2"; }
expect_fail() { local name="$1" want="$2"; shift 2
  local out; out="$("$@" </dev/null 2>&1)" && { bad "$name" "exited 0"; return; }
  [[ "$out" == *"$want"* ]] && ok "$name" || bad "$name" "output: $out"; }
expect_ok() { local name="$1"; shift
  local out; out="$("$@" </dev/null 2>&1)" && ok "$name" || bad "$name" "output: $out"; }
last_sky() { tail -n 1 "$T/sky.log" 2>/dev/null; }

# --- launch is refused without the user's approval and limits
expect_fail "launch needs --approved"      "explicit yes"        "$GK" launch "$TASK" --name a --hours 2
expect_fail "launch needs --hours"         "--hours is required" "$GK" launch "$TASK" --name a --approved
expect_fail "launch needs --name"          "--name is required"  "$GK" launch "$TASK" --hours 2 --approved
expect_fail "hours over limit refused"     "above the 8 h limit" "$GK" launch "$TASK" --name a --hours 9 --approved
expect_fail "zero hours refused"           "above 0"             "$GK" launch "$TASK" --name a --hours 0 --approved
expect_fail "--yes refused"                "no --yes"            "$GK" launch "$TASK" --name a --hours 1 -y
expect_fail "multi-GPU refused"            "allow-multi-gpu"     "$GK" launch "$TASK" --name a --hours 1 --gpus H100:8 --approved
expect_fail "secret in --env refused"      "secrets never go"    "$GK" launch "$TASK" --name a --hours 1 --env HF_TOKEN=x --approved
expect_fail "bad name refused"             "lowercase"           "$GK" launch "$TASK" --name "Bad_Name" --hours 1 --approved
expect_fail "idle out of range refused"    "--idle must be"      "$GK" launch "$TASK" --name a --hours 1 --idle 0 --approved
[ ! -s "$T/sky.log" ] && ok "no sky call made by any refused launch" || bad "refused launches called sky" "$(cat "$T/sky.log")"

# --- task checks
printf 'resources:\n  accelerators: H100:1\nrun: echo hi\nenvs:\n  HF_TOKEN: hf_%s\n' "$(printf 'a%.0s' {1..34})" > "$T/leak.yaml"
expect_fail "literal token in task refused" "Hugging Face token" "$GK" launch "$T/leak.yaml" --name a --hours 1 --approved
printf 'resources:\n  accelerators: H100:1\nrun: echo hi\nsecrets:\n  HF_TOKEN: abc\n' > "$T/secretval.yaml"
expect_fail "secret value in task refused" "has a value"         "$GK" launch "$T/secretval.yaml" --name a --hours 1 --approved
printf 'run: echo hi\n' > "$T/nogpu.yaml"
expect_fail "task without GPU refused"     "no GPU requested"    "$GK" launch "$T/nogpu.yaml" --name a --hours 1 --approved
printf 'resources:\n  accelerators: {H100:2, H200-SXM:2}\nrun: echo hi\n' > "$T/multi.yaml"
expect_fail "multi-GPU set in task refused" "asks for 2 GPUs"    "$GK" launch "$T/multi.yaml" --name a --hours 1 --approved

# --- an approved launch passes every guard to sky
expect_ok "approved launch" "$GK" launch "$TASK" --name ft1 --hours 2.5 --approved --env BASE_MODEL=x/y
L="$(last_sky)"
for want in "launch -y -d -c gk-ft1" "-i 20" "--down" "--env GK_MAX_HOURS=2.5h" "--secret HF_TOKEN" "--env BASE_MODEL=x/y"; do
  [[ "$L" == *"$want"* ]] && ok "sky launch has: $want" || bad "sky launch missing: $want" "$L"
done
[[ "$L" != *hf_fake_for_tests* ]] && ok "token value not in sky argv" || bad "token value leaked into argv"
G="$T/state/tasks/gk-ft1-finetune-lora.yaml"
[ ! -e "$ROOT/tasks/.gk-finetune-lora.yaml" ] && ok "nothing written inside the repo" || bad "guarded copy written into repo"
grep -q "timeout --signal=INT --kill-after=10m 2.5h" "$G" && ok "guarded task has the time limit" || bad "guarded task lacks timeout"
"$GK_PYTHON" -I -c "import sky; sky.Task.from_yaml('$G')" 2>/dev/null && ok "guarded task parses as a SkyPilot task" \
  || { [ "$GK_PYTHON" = python3 ] && ok "guarded task parse skipped (no SkyPilot python)" || bad "guarded task does not parse"; }
grep -q "gk-ft1" "$T/state/clusters.tsv" && ok "launch recorded in ledger" || bad "ledger missing launch"

# --- plan: computes the max cost from the priciest option; exit 3 when the dry run fails
: > "$T/sky.log"
out="$("$GK" plan "$TASK" --hours 2 2>&1)"; rc=$?
[ $rc -eq 0 ] && ok "plan exits 0 when dry run works" || bad "plan exit $rc" "$out"
# H200-SXM $5.29 x (2 h + 65 min) = 16.3108
[[ "$out" == *'MAX COST: $16.31'* ]] && ok "plan max cost uses priciest option" || bad "plan max cost wrong" "$out"
[[ "$out" != *H100-NVL* ]] && ok "plan ignores GPUs outside the task (H100-NVL)" || bad "plan priced H100-NVL"
out="$("$GK" plan "$TASK" --hours 2 --gpus H100:1 2>&1)"
[[ "$out" == *'MAX COST: $8.91'* ]] && ok "plan with --gpus H100:1 prices only H100" || bad "plan --gpus price" "$out"
expect_fail "plan needs --hours" "--hours is required" "$GK" plan "$TASK"
touch "$T/dryrun_fail"
out="$("$GK" plan "$TASK" --hours 2 2>&1)"; rc=$?
[ $rc -eq 3 ] && [[ "$out" == *"dry run FAILED"* ]] && ok "plan exits 3 when dry run fails" || bad "plan dry-run failure rc=$rc" "$out"
rm -f "$T/dryrun_fail"
out="$("$GK" prices H100 2>&1)"
[[ "$out" != *H100-NVL* ]] && ok "prices shows the exact GPU name only" || bad "prices shows H100-NVL" "$out"

# --- logs adds the gk- prefix like the other commands
"$GK" logs ft1 --no-follow >/dev/null 2>&1
[[ "$(last_sky)" == "logs gk-ft1 --no-follow" ]] && ok "logs normalises the name" || bad "logs argv" "$(last_sky)"

# --- down only touches machines gk launched
expect_fail "down refuses non-gk cluster"  "not launched by gk"  "$GK" down someone-elses
expect_ok   "down own cluster"             "$GK" down ft1
[[ "$(last_sky)" == "down -y gk-ft1" ]] && ok "down called sky down -y gk-ft1" || bad "down argv" "$(last_sky)"
grep -q "gk-ft1" "$T/state/clusters.tsv" && bad "ledger still has gk-ft1" || ok "down removed ledger entry"

# --- reap deletes only overdue gk machines
printf 'gk-old\t1\t1\t20\tt\ngk-new\t%s\t2\t20\tt\n' "$(date +%s)" > "$T/state/clusters.tsv"
printf 'gk-old\ngk-new\nother-cluster\n' > "$T/live"
: > "$T/sky.log"
expect_ok "reap" "$GK" reap
grep -qx "down -y gk-old" "$T/sky.log" && ok "reap deleted overdue gk-old" || bad "reap did not delete gk-old" "$(cat "$T/sky.log")"
grep -q "gk-new\|other-cluster" <(grep '^down' "$T/sky.log") && bad "reap deleted a machine it should not" || ok "reap left gk-new and other-cluster alone"

# --- login is for humans only
expect_fail "login refuses non-interactive" "for the user" "$GK" login

echo; echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
