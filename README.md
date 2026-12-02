# skill-forge

A self-refining loop for building agent skills — and, more importantly, for *not* building them.

Most "make the agent better" advice tells you to add capabilities. skill-forge is built on the
opposite instinct: the failure mode is sprawl, not scarcity. A pile of half-relevant skills makes
every future decision worse, because the agent has to wade through them to find the one that fits.
So skill-forge treats a new skill as a cost to be justified, not a win to be celebrated. Most
sessions should end with **zero** new skills, and that is the loop working correctly.

When a real gap does survive the filter, skill-forge builds one skill, then tracks whether it
actually earns its place — and refines it from real usage instead of guessing.

## The idea in four claims

1. **Capabilities are not lessons.** A lesson is "remember to do X next time" — it belongs in
   whatever notes/lessons doc you already keep. A capability is "I keep doing X by hand and want a
   reusable doer." Only the second is a forge candidate. Conflating them buries real tools under
   reminders.
2. **Propose, then dispose.** The scan *proposes* a gap. A human *disposes* — accepts or rejects the
   build. The loop never force-builds a skill to look productive.
3. **Zero-gap scans are the healthy outcome.** Sprawl is the failure mode. A scan that rejects three
   near-misses and forges nothing did its job.
4. **Track first, trust on evidence.** A new skill isn't assumed good. Every invocation is counted;
   after it's been used a few times, the loop nudges a refinement pass driven by how it was *actually*
   used — not by how you imagined it would be.

## The loop

```
        session wrap-up
              │
              ▼
        ┌──────────┐   gap survives      ┌──────────┐
        │   scan   │───the hard filter──▶│  propose │
        └──────────┘                     └────┬─────┘
              │ zero gaps                      │ human accepts
              ▼                                ▼
        report clean                     ┌──────────┐
        (the common case)               │  build   │──▶ ledger entry
                                         └────┬─────┘
                                              │
                       every Skill invocation │ (usage hook counts it)
                                              ▼
                                        ┌──────────┐  threshold hit
                                        │  track   │──────────────┐
                                        └──────────┘              ▼
                                                            ┌──────────┐
                                              near-zero use │  refine  │
                                              over time  ◀──┤  or      │
                                              → propose      │  retire  │
                                              retire         └──────────┘
```

- **scan** — at wrap-up, look for a genuine recurring capability gap. Filter hard; report clean if none.
- **build** — forge the accepted candidate (using the `writing-skills` discipline), register a ledger line, smoke-test it.
- **track** — a PostToolUse hook counts every invocation of a forged skill and nudges when it's due for refinement.
- **refine** — read the real usage log, make small evidence-driven edits (sharper trigger description, fix a misfiring step), then close the pass with `close-refine`, which resets the counter, stamps the ledger, and logs the event in one step.
- **retire** — a skill used near-zero over a long window gets proposed for retirement. Surfaced for sign-off, never silent.

## What's in the box

```
skills/skill-forge/SKILL.md        the skill itself (scan / build / refine / status modes)
skills/skill-forge/close-refine    closes a refine pass: counter reset + ledger stamp + usage event
hooks/skill-forge-status.sh        SessionStart — surfaces active forged skills; silent when empty
hooks/skill-forge-usage.sh         PostToolUse(Skill) — counts uses, nudges at threshold
hooks/skill-forge-scan-nudge.sh    UserPromptSubmit — nudges a scan at your wrap-up command
hooks/skill-forge-harness-nudge.sh UserPromptSubmit + SessionStart — checks CLAUDE.md/harness drift at selected boundaries
skill-forge/                       empty state scaffold (ledger.jsonl, usage.jsonl, counts/)
settings.snippet.json              the six hook wirings to merge into ~/.claude/settings.json
INSTALL.md                         install + the wrap-up wiring note
```

The hooks are stdlib bash + `jq`. The closer is one stdlib-only Python 3 script. No network, no
packages to install.

### Harness and memory checkpoints

The optional harness nudge keeps the *setup around* a skill honest, not just the skill itself. It
runs only at selected high-leverage points: session lifecycle boundaries and explicit `/ce-plan`,
`/ce-work`, `/save-session`, or `/compact` commands. It asks for a short evidence-based check of
the effective `CLAUDE.md` (or a higher-priority `.hermes.md`/`AGENTS.md`): runnable commands,
test/eval harness, executor/approval limits, and stale or duplicated instructions. A clean check is
the normal result; it never rewrites instructions merely because the checkpoint fired.

Session compaction belongs to the host, so the hook never creates a competing handoff summary.
Persistent Hermes memory is different: configure the built-in `memory.nudge_interval` for an
automatic periodic review and use the `memory` tool to atomically consolidate entries when needed.
That is intentional automation without silent deletion.

## Install

See [INSTALL.md](INSTALL.md). Short version: copy `skills/` and `hooks/` into `~/.claude/`, create
the empty `~/.claude/skill-forge/` state dir, and merge `settings.snippet.json` into your
`~/.claude/settings.json`.

## The wrap-up wiring note (read this — it's the one non-obvious part)

The loop only refines skills it can *see being used*, and it only sees usage through Claude Code's
`Skill` tool. The PostToolUse hook fires on the `Skill` tool — so a forged skill has to be invoked
**through the `Skill` tool** (`/skill-name` or the agent calling it), not merely read or run some
other way, or the usage counter never increments and the refine nudge never fires.

This bit us in practice: the scan step was originally wired as loose prose in a wrap-up command
("also do a capability scan"), and the agent would satisfy it by reasoning inline — never actually
invoking the skill, so nothing got counted. The fix was to make the wrap-up step *require* invoking
skill-forge through the `Skill` tool. If you wire the scan into your own session wrap-up ritual,
wire it the same way: "invoke the skill-forge skill (scan mode)", not "think about gaps."

## A wired hook can be silently dead

One lesson worth stating plainly, because it cost real refine cycles before it was caught: a hook
that's correctly registered and runs without error can still do *nothing useful*. The usage hook
matched ledger entries with a fixed-string `grep` for `"name":"x"` — but the ledger is written
pretty-printed (`"name": "x"`, space after the colon), so the match failed for every entry and the
hook exited cleanly, logging nothing. Counts never incremented; the refine nudge could never fire.
The only reason the ledger had *any* usage lines was that the skill itself wrote them — which masked
the gap. Both hooks now parse the ledger with `jq` instead.

Root rule: **don't fixed-string-grep JSON — parse it.** The writer's format (compact vs pretty) must
match the reader's parser, or a wired hook goes silently dead. `tests/smoke-hooks.sh` pins this by
running the hooks against a pretty-printed ledger with a simulated `Skill` payload; run it after any
hook change:

```bash
bash tests/smoke-hooks.sh
```

The same mismatch came back from the other side. Closing a refine pass is three writes (reset the
counter, stamp `last_refined`, append the event), and done by hand they drifted: the usage log ended
up in three incompatible shapes, one keyed on fields no reader filters on, and one spaced line that a
compact-format match could not see. `close-refine` now owns all three writes and the exact event
shape. `tests/smoke-close-refine.sh` pins it against a scratch state dir:

```bash
bash tests/smoke-close-refine.sh
```

Or verify a single hook by hand — pipe a payload through it and confirm it logs and counts:

```bash
printf '{"tool_input":{"skill":"<a-forged-skill>"},"session_id":"verify"}' \
  | bash hooks/skill-forge-usage.sh PostToolUse
# expect: a new usage.jsonl line and counts/<skill> incremented
```

## Maturity

Honest status, because the whole point of this thing is trusting on evidence rather than assertion.

**One full self-improvement cycle proven, as of 2026-07-23.** A forged skill was built, used across
three real sessions, hit its refine threshold, the usage hook nudged, and a refinement pass ran off
the real usage log. That's the complete build → track → nudge → refine arc closed once, on a real
skill, not a fixture.

What that means: the mechanism works end to end. What it doesn't yet mean: long-run evidence that
the *retire* path fires cleanly, or that the hard filter holds up over dozens of sessions without
drifting toward sprawl. Use it, watch your ledger, and if it starts accumulating skills you never
invoke, that's the signal the filter needs tightening — not that you need more skills.

## License

MIT. See [LICENSE](LICENSE).
