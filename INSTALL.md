# Installing skill-forge

Requirements: [Claude Code](https://claude.com/claude-code), `jq`, a POSIX shell, and Python 3 at
`/usr/bin/python3` for the `close-refine` script (stdlib only). No network access.

## 1. Copy the skill and hooks into `~/.claude/`

From a clone of this repo:

```bash
cp -R skills/skill-forge   ~/.claude/skills/
cp    hooks/skill-forge-*.sh ~/.claude/hooks/
chmod +x ~/.claude/hooks/skill-forge-*.sh ~/.claude/skills/skill-forge/close-refine
```

`close-refine` names `/usr/bin/python3` in its shebang on purpose, so an activated project
virtualenv cannot shadow it. If your Python 3 lives elsewhere, edit that one line.

## 2. Create the empty state dir

```bash
mkdir -p ~/.claude/skill-forge/counts
: > ~/.claude/skill-forge/ledger.jsonl
: > ~/.claude/skill-forge/usage.jsonl
```

Copy `skill-forge/README.md` from this repo into `~/.claude/skill-forge/` too if you want the
state-format reference on hand. The state files stay empty until you forge your first skill — every
hook is dormant on an empty ledger, so nothing fires until there's something to track.

## 3. Merge the hook wiring into `~/.claude/settings.json`

`settings.snippet.json` is a **fragment**, not a drop-in file. Merge its six entries into the
matching arrays of your existing `~/.claude/settings.json`:

- `SessionStart` → `skill-forge-status.sh` (surfaces your active forged skills each session) and `skill-forge-harness-nudge.sh --session` (a concise project-harness review at lifecycle boundaries)
- `PostToolUse` matcher `"Skill"` → `skill-forge-usage.sh PostToolUse` (counts usage, nudges refine)
- `UserPromptSubmit` → `skill-forge-scan-nudge.sh` (nudges a scan at your wrap-up command) and `skill-forge-harness-nudge.sh` (only for explicit `/ce-plan`, `/ce-work`, `/save-session`, or `/compact` boundaries)

If you already have blocks for these events, add the skill-forge command to the existing block's
`hooks` array rather than creating a duplicate event block. Claude Code runs each command through a
shell, so `$HOME` expands; absolute paths work too.

## 4. Wire the scan into your wrap-up ritual

Two parts, and the second is the one people miss:

**a. Point the nudge hook at your wrap-up command.** `skill-forge-scan-nudge.sh` fires when a
submitted prompt matches `WRAP_PATTERN` (default `save-session`). Edit that variable near the top of
the hook to match whatever your session-wrap-up command or phrase is.

**b. Make the scan step invoke the skill through the `Skill` tool.** The usage counter only
increments when a forged skill is called via Claude Code's `Skill` tool. If your wrap-up step is
loose prose ("also think about what would've helped"), the agent will satisfy it by reasoning inline
and nothing gets counted. Write the step as an explicit instruction to *invoke the skill-forge skill
in scan mode*. This is the single most common wiring mistake — see the README's wrap-up note.

## 5. Verify

Start a fresh Claude Code session. With an empty ledger, skill-forge is silent — that's correct.

- **Status hook is silent on empty state:** `bash ~/.claude/hooks/skill-forge-status.sh </dev/null; echo "exit=$?"` → no output, `exit=0`.
- **Usage hook increments a count:** invoke a skill named in your ledger through the `Skill` tool and check `cat ~/.claude/skill-forge/counts/<name>`.
- **Closer previews its three writes:** `~/.claude/skills/skill-forge/close-refine <name> --dry-run` → prints the counter reset, the ledger stamp, and the usage line, and writes nothing.

Then run your wrap-up command and confirm the scan nudge appears.

## Harness and memory maintenance

`skill-forge-harness-nudge.sh` deliberately evaluates the effective project harness at selected
boundaries rather than on every prompt: session lifecycle (`startup|resume|clear|compact`) and
explicit planning, execution, wrap-up, or compaction commands. The nudge asks the agent to check
the effective `CLAUDE.md` (or higher-priority `.hermes.md`/`AGENTS.md`) for stale commands, missing
test/eval steps, and drift in executor or approval boundaries. It is advisory: working instructions
stay untouched, and a change still requires evidence.

This loop does **not** hand-write another summary after a session compacts. Hermes owns session
compaction. For persistent Hermes memory, use its built-in turn-based review (`memory.nudge_interval`)
and the `memory` tool's atomic batch operations; it never silently discards an entry. A useful
starting cadence is five turns on an actively maintained harness, then relax it when memory remains
comfortably below its limit.

## Kill switch

`touch ~/.claude/.forge-off` disables everything — hooks exit silently and the skill declines. Remove
the file to re-enable.

## Uninstall

```bash
rm -rf ~/.claude/skills/skill-forge ~/.claude/hooks/skill-forge-*.sh ~/.claude/skill-forge
```

Then remove the four hook entries from `~/.claude/settings.json`.
