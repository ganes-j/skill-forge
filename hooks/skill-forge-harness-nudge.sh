#!/usr/bin/env bash
# Advisory harness check at selected high-leverage Claude Code boundaries. It is deliberately
# narrow: the project CLAUDE.md is reviewed before planning/execution and after lifecycle
# boundaries, not on every prompt. This keeps the loop continuous without turning it into noise.
#
# Default mode: UserPromptSubmit; emit only for explicit forge/CE boundaries.
# --session: SessionStart; emit for startup, resume, clear, and compact (wire the matcher).
[ -f "$HOME/.claude/.forge-off" ] && exit 0

mode="prompt"
if [ "${1:-}" = "--session" ]; then
  mode="session"
  shift
fi

input="$(cat)"
if [ "$mode" = "prompt" ]; then
  prompt="$(printf '%s' "$input" | jq -r '.prompt // ""' 2>/dev/null)"
  # Match explicit lifecycle commands, not incidental prose mentioning planning or a skill.
  printf '%s\n' "$prompt" | grep -Eqi '(^|[[:space:]])/(ce-plan|ce-work|save-session|compact)([[:space:]]|$)' || exit 0
  boundary="before planning, execution, or wrap-up"
  event="UserPromptSubmit"
else
  boundary="at a session lifecycle boundary"
  event="SessionStart"
fi

msg="HARNESS CHECK ($boundary): locate the effective project CLAUDE.md (or the higher-priority .hermes.md/AGENTS.md that supersedes it) and briefly evaluate whether its setup still matches reality: required commands, test/eval harness, executor/approval boundaries, and durable instructions. Treat this as an evidence-driven maintenance pass: retain working rules, remove duplicates or stale setup, and propose a minimal change only when a real mismatch is observed. After a compact boundary, do not create a second handoff summary; Hermes already handles session compaction. Persistent memory is reviewed automatically every configured memory.nudge_interval turns; compact it only through the memory tool, consolidating entries atomically rather than silently dropping facts. If no drift is found, say so and continue."
jq -cn --arg m "$msg" --arg e "$event" '{hookSpecificOutput:{hookEventName:$e,additionalContext:$m}}'
