---
name: pragmatic-review
description: >-
  Delegate read-only code, diff, plan, or requirement reviews to an external
  reasoning agent via Pi, Codex, or a live Herdr sibling pane, then filter and
  apply findings through an Expected Loss vs. Architectural Entropy gate. Use
  when the user invokes pragmatic-review (e.g. "/pragmatic-review pi
  cpa/gpt-6.2-astra:high ...", "pragmatic-review codex gpt-6.2-astra:xhigh
  ...", or "herdr:pi ..."), asks to delegate a review to Pi/Codex/GPT, or
  supplies external review feedback to triage and fix without over-defensive
  bloat.
---

# Pragmatic Review

Run a bounded external **read-only** review (`pi`, `codex`, `herdr:pi`, or `herdr:codex`), then apply an **Expected Loss vs. Architectural Entropy** gate before changing any code.

## Invocation Syntax

Arguments follow `[runner] [model[:effort]] <focus / instructions>`:

- `pi cpa/gpt-6.2-astra:high 审查这个新功能` — Headless read-only Pi run (`--tools read,grep,find,ls`)
- `codex gpt-6.2-astra:xhigh 审查这个需求` — Headless read-only Codex run (`codex exec -s read-only`; `:xhigh` auto-maps to `model_reasoning_effort="xhigh"`)
- `herdr:pi cpa/gpt-6.2-astra:high 审查鉴权改动` — Live sibling Herdr pane (`HERDR_ENV=1`, `--no-focus`, reuses matching reviewer pane)
- `herdr:codex gpt-6.2-astra:xhigh 审查架构方案` — Live sibling Herdr Codex pane
- `<pasted or existing external review output>` — Skip Step 1–2 and jump directly to **Step 3 (Inbound Entropy Gate)**

## Workflow

### Step 1: Assemble a High-Signal Review Brief

Never send a bare diff without intent; otherwise the reviewer may flag intentional simplifications or deleted legacy shims as regressions. Write a concise brief to a temporary file containing:

1. **Review target & scope**: exact changed files, uncommitted diff (`git status --short`, `git diff --stat`), commit range, or plan/spec document path.
2. **Intent & deliberate non-goals**: what problem the change solves, key invariants callers already guarantee, and any legacy shims/fallbacks intentionally removed.
3. **Verification status**: tests, typechecks, or manual checks already run.
4. **User focus**: the specific question or risk area the user asked to review.

### Step 2: Dispatch Read-Only External Review

Resolve `scripts/run-review.sh` relative to this `SKILL.md` file's directory and execute:

```bash
bash <skill-dir>/scripts/run-review.sh [runner] [model[:effort]] --cwd "<repo-root>" --brief-file "<brief-file>"
```

- `run-review.sh` automatically enforces read-only access, translates `model:effort` for Codex, avoids duplicating `pi-gpt-prompt-profiles` when Pi already has that extension installed, and manages sibling panes when `herdr:pi` or `herdr:codex` is selected inside Herdr (`HERDR_ENV=1`).
- Remove your temporary `<brief-file>` once the command returns.

### Step 3: Inbound Entropy Gate (Mandatory Triage Before Any Edit)

Do **not** blindly implement every reported item. Reasoning models frequently act as probability-blind state-machine counterexample searchers. Verify every finding against the actual source code and present a concise **Triage Table** to the user before editing files:

| Bucket | Criterion (`Expected Loss` vs. `Fix Entropy`) | Action |
| :--- | :--- | :--- |
| **`FIX`** | Concrete bug, broken requirement, regression on supported paths, **attacker-controlled / untrusted external input boundary** (adversary drives trigger probability toward 100%), silent irreversible data/state corruption, or newly added error-swallowing code. | Implement minimal fix. |
| **`ASSERT`** | Internal invariant worth pinning against future silent corruption where a **1-line fail-fast check / clear error** suffices with zero fallback branches or new state. | Add 1-line fail-fast guard. |
| **`REJECT`** | Speculative defensive paranoia (redundant null/type checks on trusted internal callers, broad `try/catch` fallbacks, unrequested compatibility shims) **or** technically constructible multi-condition corner cases whose failure is recoverable/self-limiting and whose fix adds disproportionate state, locking, branching, or coupling (`Expected Loss < Fix Entropy`). | Do **not** modify code; state a 1-sentence rejection reason. |

### Step 4: Single-Pass Fix & Verification

1. Apply only the approved `FIX` and `ASSERT` edits with minimal blast radius.
2. Run targeted tests/checks covering the modified behavior.
3. Summarize what was fixed, what was rejected (and why), and verification results.
4. **Single-pass circuit breaker**: stop after one review-and-fix cycle. Do not enter multi-round re-review loops unless a fix required an architectural redesign or the user explicitly asks for another pass.
