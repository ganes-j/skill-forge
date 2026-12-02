#!/usr/bin/env bash
# Regression smoke for the skill-forge hooks. Runs each hook in an isolated scratch HOME
# against a PRETTY-PRINTED ledger — the exact format the writer emits and the format that a
# fixed-string grep silently fails to match. If the hooks ever regress to grep-ing JSON,
# TEST 2 (usage counter) and the threshold detection in TEST 3 go dead and this fails.
#
# Usage: bash tests/smoke-hooks.sh   (needs bash + jq)
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAKE="$TMP/home/.claude"
mkdir -p "$FAKE/hooks" "$FAKE/skill-forge/counts"
cp "$REPO"/hooks/skill-forge-*.sh "$FAKE/hooks/"
chmod +x "$FAKE/hooks/"*.sh
: > "$FAKE/skill-forge/ledger.jsonl"
: > "$FAKE/skill-forge/usage.jsonl"

fail=0
pass() { echo "  PASS: $1"; }
bad()  { echo "  FAIL: $1"; fail=1; }

# Sandbox TMPDIR too: the usage hook dedups its nudge with a marker in $TMPDIR, so a run must
# not inherit a marker left by an earlier run (fixed session ids would otherwise collide).
run() { local h="$1"; shift; HOME="$TMP/home" TMPDIR="$TMP" bash "$FAKE/hooks/$h" "$@"; }

echo "TEST 1: status hook is silent on an empty ledger"
out="$(run skill-forge-status.sh </dev/null)"
if [ -z "$out" ]; then pass "silent when nothing is forged"; else bad "produced output: $out"; fi

# Pretty-printed ledger entry (space after every colon) — the regression case.
cat > "$FAKE/skill-forge/ledger.jsonl" <<'EOF'
{
  "name": "demo-skill",
  "kind": "skill",
  "path": "~/.claude/skills/demo-skill/SKILL.md",
  "gap": "g",
  "created": "2026-01-01",
  "last_refined": "2026-01-01",
  "refine_threshold": 3,
  "status": "active"
}
EOF
PAYLOAD='{"tool_input":{"skill":"demo-skill"},"session_id":"verify"}'

echo "TEST 2: usage hook logs + increments against a pretty-printed ledger"
echo "$PAYLOAD" | run skill-forge-usage.sh PostToolUse >/dev/null
cnt="$(cat "$FAKE/skill-forge/counts/demo-skill" 2>/dev/null || echo MISSING)"
if [ "$cnt" = "1" ]; then pass "counts/demo-skill == 1"; else bad "counts/demo-skill == $cnt (grep-JSON regression?)"; fi
if grep -q '"name":"demo-skill"' "$FAKE/skill-forge/usage.jsonl"; then pass "usage.jsonl logged the invocation"; else bad "usage.jsonl not written"; fi

echo "TEST 3: status hook surfaces the active skill + honors its threshold"
out3="$(run skill-forge-status.sh </dev/null)"
if echo "$out3" | grep -q 'demo-skill'; then pass "surfaces active forged skill"; else bad "did not surface skill"; fi

echo "TEST 4: refine nudge fires once the threshold is reached"
echo "$PAYLOAD" | run skill-forge-usage.sh PostToolUse >/dev/null   # count -> 2
echo "$PAYLOAD" | run skill-forge-usage.sh PostToolUse >/dev/null   # count -> 3
nudge="$(echo '{"tool_input":{"skill":"demo-skill"},"session_id":"fresh"}' | run skill-forge-usage.sh PostToolUse)"
if echo "$nudge" | grep -q 'threshold 3'; then pass "nudge fired at threshold"; else bad "no nudge at threshold"; fi
# The refine DATE is the counter-evidence that stops a bare count being read as a verdict.
# Without it the nudge is just a number and gets relayed as a finding; pin it.
if echo "$nudge" | grep -q '2026-01-01'; then pass "nudge carries last_refined date"; else bad "nudge omitted last_refined date"; fi
# The nudge must send the reader to the closer. Describing the three hand writes here is how the
# usage log drifted into shapes its own readers could not match.
if echo "$nudge" | grep -q 'close-refine demo-skill --no-change'; then pass "nudge names the closer"; else bad "nudge does not name close-refine"; fi
if echo "$nudge" | grep -q 'by appending'; then bad "nudge still describes a hand-close"; else pass "nudge no longer describes a hand-close"; fi

echo "TEST 5: --detect-bash counts a skill driven straight from the shell"
BASHPAYLOAD='{"tool_input":{"command":"~/.claude/skills/demo-skill/run.sh --flag"},"session_id":"shell"}'
echo "$BASHPAYLOAD" | run skill-forge-usage.sh --detect-bash PostToolUse >/dev/null
cnt5="$(cat "$FAKE/skill-forge/counts/demo-skill" 2>/dev/null || echo MISSING)"
if [ "$cnt5" = "5" ]; then pass "shell run incremented the counter (5)"; else bad "counter == $cnt5, expected 5"; fi
if grep -q '"event":"ran"' "$FAKE/skill-forge/usage.jsonl"; then pass "logged as event=ran, distinct from invoked"; else bad "no ran event logged"; fi
# A Bash call unrelated to any forged skill must cost nothing and log nothing.
before="$(wc -l < "$FAKE/skill-forge/usage.jsonl")"
echo '{"tool_input":{"command":"ls -la /tmp"},"session_id":"shell"}' | run skill-forge-usage.sh --detect-bash PostToolUse >/dev/null
after="$(wc -l < "$FAKE/skill-forge/usage.jsonl")"
if [ "$before" = "$after" ]; then pass "unrelated Bash call ignored"; else bad "unrelated Bash call logged a use"; fi

echo "TEST 6: kill switch silences every hook"
touch "$TMP/home/.claude/.forge-off"
ks="$(echo "$PAYLOAD" | run skill-forge-usage.sh PostToolUse; run skill-forge-status.sh </dev/null)"
if [ -z "$ks" ]; then pass "silent when .forge-off exists"; else bad "not silenced"; fi

rm -f "$TMP/home/.claude/.forge-off"
echo "TEST 7: harness nudge fires only at selected explicit boundaries"
harness_yes="$(printf '{\"prompt\":\"/ce-plan improve the test harness\"}' | run skill-forge-harness-nudge.sh)"
if echo "$harness_yes" | grep -q 'HARNESS CHECK'; then pass "fires for /ce-plan"; else bad "missing /ce-plan harness nudge"; fi
if echo "$harness_yes" | grep -q 'memory.nudge_interval'; then pass "documents non-destructive memory review path"; else bad "memory policy absent from harness nudge"; fi
harness_no="$(printf '{\"prompt\":\"please explain the plan\"}' | run skill-forge-harness-nudge.sh)"
if [ -z "$harness_no" ]; then pass "ignores incidental planning prose"; else bad "fires on non-boundary prompt"; fi
harness_session="$(printf '{\"session_id\":\"verify\"}' | run skill-forge-harness-nudge.sh --session)"
if echo "$harness_session" | grep -q 'session lifecycle boundary'; then pass "fires at selected lifecycle boundary"; else bad "missing lifecycle harness nudge"; fi
if echo "$harness_session" | jq -e '.hookSpecificOutput.hookEventName == "SessionStart"' >/dev/null; then pass "returns the SessionStart hook event"; else bad "wrong lifecycle hook event"; fi

echo
if [ "$fail" = 0 ]; then echo "ALL SMOKE TESTS PASSED"; exit 0; else echo "SMOKE TESTS FAILED"; exit 1; fi
