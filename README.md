# pragmatic-review

English | [简体中文](./README.zh-CN.md)

A cross-harness [Agent Skill](https://agentskills.io) that delegates **read-only** code, diff, plan, and requirement reviews to an external reasoning model (`pi`, `codex`, or a live `herdr` sibling pane) and filters every finding through an **Expected Loss vs. Architectural Entropy** gate before making edits.

Designed for multi-agent workflows where one primary agent (such as **Antigravity**, **Claude Code**, or **Pi**) owns planning and implementation while delegating independent review passes to high-reasoning GPT models without inheriting probability-blind nitpicking or over-defensive code bloat.

## Why Pragmatic Review?

Frontier reasoning models often behave like **probability-blind state-machine counterexample searchers**: given a diff, they construct valid five-condition cartesian edge cases with $10^{-6}$ real-world probability whose fixes introduce locks, state flags, silent fallbacks, or legacy shims that degrade maintainability far more than the original risk.

`pragmatic-review` places an **Expected Loss (`likelihood × impact`) vs. Architectural Entropy** gate on **both ends** of the review pipe:

1. **Outbound Reviewer Contract**: Forces strict read-only execution, supplies explicit change intent (preventing deleted legacy shims from being misreported as regressions), and filters candidate findings by evidence **and** net engineering value.
2. **Inbound Triage Table**: Requires the implementing agent to classify every returned item into **`FIX`**, **`ASSERT`** (1-line fail-fast check), or **`REJECT`** (with a 1-sentence reason) *before* touching code, stopping after a single pass.

## Installation

### Universal Agent Skills (`Antigravity`, `Pi`, `Codex`, `Claude Code`)

Clone and symlink into `~/.agents/skills/` (or install via the Skills CLI):

```sh
git clone https://github.com/xwell/pragmatic-review.git
mkdir -p ~/.agents/skills
ln -s "$PWD/pragmatic-review/skills/pragmatic-review" ~/.agents/skills/pragmatic-review
```

Or with `npx skills`:

```sh
npx skills add xwell/pragmatic-review -g
```

### Pi Package Manager (Optional)

If you only use Pi and want both `/skill:pragmatic-review` and the `/pragmatic-review` prompt shortcut managed by Pi:

```sh
pi install git:github.com/xwell/pragmatic-review
```

*(Keep one installation method per machine so Pi does not warn about duplicate skill discovery.)*

## Usage

Pass `[runner] [model[:effort]] <focus>` when invoking the skill:

```text
# Headless read-only Pi review
/pragmatic-review pi cpa/gpt-6.2-astra:high Review this new feature

# Headless read-only Codex review (:xhigh auto-maps to model_reasoning_effort="xhigh")
/pragmatic-review codex gpt-6.2-astra:xhigh Review this requirement and plan

# Live sibling pane inside Herdr (requires HERDR_ENV=1; keeps current focus)
/pragmatic-review herdr:pi cpa/gpt-6.2-astra:high Review the auth refactor
/pragmatic-review herdr:codex gpt-6.2-astra:xhigh Review concurrency safety
```

> **Note on `/` commands across harnesses:**
> - **Claude Code / Codex**: `/pragmatic-review ...` works directly.
> - **Pi**: `/skill:pragmatic-review ...` works everywhere (plus `/pragmatic-review ...` when installed as a Pi package).
> - **Antigravity**: `/` is reserved for built-in commands; write `pragmatic-review pi cpa/gpt-6.2-astra:high ...` directly in chat to activate the skill with the same arguments.

You can also paste external GPT review comments directly and ask the agent to apply `pragmatic-review`—it will skip external dispatch and jump straight to the **Inbound Entropy Gate** triage table.

## Coexistence with `pi-gpt-prompt-profiles`

`scripts/run-review.sh` splits its reviewer instructions into two orthogonal files:

- `references/review-protocol.md` — Read-only role boundaries, output format, and the `Expected Loss > Fix Entropy` review filter.
- `references/pragmatic-baseline.md` — General boundary-validation and fail-fast engineering defaults.

When running via `pi` (or `herdr:pi`), `run-review.sh` detects whether [`pi-gpt-prompt-profiles`](https://github.com/xwell/pi-gpt-prompt-profiles) is already installed in Pi. When present, it injects **only `review-protocol.md`** via `--append-system-prompt` (avoiding duplicate baseline instructions while preserving project `AGENTS.md` context) and locks tools to `--tools read,grep,find,ls --no-mcp --no-skills` so global parent-agent delegation rules cannot trigger recursive subagents or file edits. When running via `codex` (or a bare `pi` without the extension), both files are combined automatically.

## Testing

```sh
npm test
```

## License

MIT
