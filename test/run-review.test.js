import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");
const scriptPath = path.join(repoRoot, "skills", "pragmatic-review", "scripts", "run-review.sh");

function makeTempDir(prefix) {
  return fs.mkdtempSync(path.join(os.tmpdir(), prefix));
}

test("pi mode deduplicates baseline when pi-gpt-prompt-profiles is installed (npm or local settings)", () => {
  const agentDir = makeTempDir("pragmatic-pi-ext-");
  const mockBinDir = makeTempDir("pragmatic-bin-");
  try {
    fs.writeFileSync(
      path.join(agentDir, "settings.json"),
      JSON.stringify({ packages: ["../../devs/pi-gpt-prompt-profiles"] }),
    );

    const dryOut = execFileSync(
      "bash",
      [scriptPath, "pi", "cpa/gpt-6.2-astra:high", "--dry-run", "审查这个新功能"],
      {
        env: { ...process.env, PI_CODING_AGENT_DIR: agentDir },
        encoding: "utf8",
      },
    );
    const plan = JSON.parse(dryOut);
    assert.equal(plan.transport, "headless");
    assert.equal(plan.kind, "pi");
    assert.equal(plan.hasPiPromptProfiles, true);
    assert.equal(plan.includeBaseline, false);
    assert.deepEqual(plan.piModelArgs, ["--model", "cpa/gpt-6.2-astra:high"]);
    assert.match(plan.taskText, /审查这个新功能/);

    // Verify actual headless pi execution receives only review-protocol.md (no baseline duplication)
    const mockPi = path.join(mockBinDir, "mock-pi.sh");
    fs.writeFileSync(
      mockPi,
      `#!/usr/bin/env bash
set -euo pipefail
PROTO=""
while [ $# -gt 0 ]; do
  if [ "$1" = "--append-system-prompt" ]; then
    PROTO="$2"
    shift 2
  else
    shift
  fi
done
cat "$PROTO"
`,
      { mode: 0o755 },
    );

    const execOut = execFileSync(
      "bash",
      [scriptPath, "pi", "cpa/gpt-6.2-astra:high", "审查这个新功能"],
      {
        env: { ...process.env, PI_CODING_AGENT_DIR: agentDir, PI_BIN: mockPi },
        encoding: "utf8",
      },
    );
    assert.match(execOut, /External Read-Only Pragmatic Review Protocol/);
    assert.ok(!execOut.includes("Pragmatic Engineering Baseline"));
  } finally {
    fs.rmSync(agentDir, { recursive: true, force: true });
    fs.rmSync(mockBinDir, { recursive: true, force: true });
  }
});

test("pi mode includes pragmatic-baseline when pi-gpt-prompt-profiles is absent", () => {
  const agentDir = makeTempDir("pragmatic-pi-bare-");
  try {
    const dryOut = execFileSync(
      "bash",
      [scriptPath, "pi", ":high", "--dry-run", "审查当前改动"],
      {
        env: { ...process.env, PI_CODING_AGENT_DIR: agentDir, cwd: agentDir },
        cwd: agentDir,
        encoding: "utf8",
      },
    );
    const plan = JSON.parse(dryOut);
    assert.equal(plan.hasPiPromptProfiles, false);
    assert.equal(plan.includeBaseline, true);
    assert.deepEqual(plan.piModelArgs, ["--thinking", "high"]);
    assert.match(plan.taskText, /审查当前改动/);
  } finally {
    fs.rmSync(agentDir, { recursive: true, force: true });
  }
});

test("codex mode splits model:effort and passes read-only ephemeral flags", () => {
  const mockBinDir = makeTempDir("pragmatic-codex-bin-");
  const repoDir = makeTempDir("pragmatic-repo-");
  try {
    const dryOut = execFileSync(
      "bash",
      [scriptPath, "codex", "gpt-6.2-astra:xhigh", "--cwd", repoDir, "--dry-run", "审查这个需求"],
      { encoding: "utf8" },
    );
    const plan = JSON.parse(dryOut);
    assert.equal(plan.transport, "headless");
    assert.equal(plan.kind, "codex");
    assert.equal(plan.codexModel, "gpt-6.2-astra");
    assert.equal(plan.codexEffort, "xhigh");
    assert.equal(plan.includeBaseline, true);
    assert.deepEqual(plan.codexModelArgs, [
      "-m",
      "gpt-6.2-astra",
      "-c",
      'model_reasoning_effort="xhigh"',
    ]);

    const argsCapture = path.join(mockBinDir, "codex-args.json");
    const stdinCapture = path.join(mockBinDir, "codex-stdin.md");
    const mockCodex = path.join(mockBinDir, "mock-codex.mjs");
    fs.writeFileSync(
      mockCodex,
      `#!/usr/bin/env node
import fs from "node:fs";
const args = process.argv.slice(2);
fs.writeFileSync(${JSON.stringify(argsCapture)}, JSON.stringify(args));
const stdin = fs.readFileSync(0, "utf8");
fs.writeFileSync(${JSON.stringify(stdinCapture)}, stdin);
const outIdx = args.indexOf("-o");
console.log("noisy progress log that should be suppressed");
fs.writeFileSync(args[outIdx + 1], "## Pragmatic Review\\n- **Verdict**: \`OK\`\\n");
`,
      { mode: 0o755 },
    );

    const out = execFileSync(
      "bash",
      [scriptPath, "codex", "gpt-6.2-astra:xhigh", "--cwd", repoDir, "审查这个需求"],
      {
        env: { ...process.env, CODEX_BIN: mockCodex },
        encoding: "utf8",
      },
    );
    assert.equal(out.trim(), "## Pragmatic Review\n- **Verdict**: `OK`");
    const capturedArgs = JSON.parse(fs.readFileSync(argsCapture, "utf8"));
    assert.ok(capturedArgs.includes("--ephemeral"));
    assert.ok(capturedArgs.includes("read-only"));
    assert.ok(capturedArgs.includes('model_reasoning_effort="xhigh"'));

    const capturedStdin = fs.readFileSync(stdinCapture, "utf8");
    assert.match(capturedStdin, /Pragmatic Engineering Baseline/);
    assert.match(capturedStdin, /External Read-Only Pragmatic Review Protocol/);
    assert.match(capturedStdin, /审查这个需求/);
  } finally {
    fs.rmSync(mockBinDir, { recursive: true, force: true });
    fs.rmSync(repoDir, { recursive: true, force: true });
  }
});

test("herdr mode enforces HERDR_ENV=1 and reuses live sibling reviewer pane across calls", () => {
  const stateDir = makeTempDir("pragmatic-herdr-state-");
  try {
    // 1. Fail fast outside Herdr
    const outside = spawnSync("bash", [scriptPath, "herdr:pi", "cpa/gpt-6.2-astra:high", "审查改动"], {
      env: { ...process.env, HERDR_ENV: "0" },
      encoding: "utf8",
    });
    assert.notEqual(outside.status, 0);
    assert.match(outside.stderr, /requires running inside a Herdr-managed pane/);

    // 2. Mock Herdr lifecycle: split + start on run 1, reuse without split on run 2
    const logFile = path.join(stateDir, "calls.jsonl");
    const agentStateFile = path.join(stateDir, "agent.json");
    const mockHerdr = path.join(stateDir, "mock-herdr.mjs");
    fs.writeFileSync(
      mockHerdr,
      `#!/usr/bin/env node
import fs from "node:fs";
const args = process.argv.slice(2);
fs.appendFileSync(${JSON.stringify(logFile)}, JSON.stringify(args) + "\\n");

if (args[0] === "agent" && args[1] === "get") {
  if (!fs.existsSync(${JSON.stringify(agentStateFile)})) process.exit(1);
  console.log(fs.readFileSync(${JSON.stringify(agentStateFile)}, "utf8"));
  process.exit(0);
}
if (args[0] === "pane" && args[1] === "layout") {
  console.log(JSON.stringify({ result: { pane: { cols: 180, rows: 48 } } }));
  process.exit(0);
}
if (args[0] === "pane" && args[1] === "split") {
  console.log(JSON.stringify({ result: { pane: { pane_id: "w1:p9" } } }));
  process.exit(0);
}
if (args[0] === "agent" && args[1] === "start") {
  fs.writeFileSync(${JSON.stringify(agentStateFile)}, JSON.stringify({ result: { agent: { name: args[2], state: "idle" } } }));
  console.log(JSON.stringify({ ok: true }));
  process.exit(0);
}
if (args[0] === "agent" && args[1] === "prompt") {
  console.log(JSON.stringify({ ok: true }));
  process.exit(0);
}
if (args[0] === "agent" && args[1] === "read") {
  console.log("## Pragmatic Review\\n- **Findings**: No actionable issues found.\\n- **Verdict**: \`OK\`");
  process.exit(0);
}
process.exit(2);
`,
      { mode: 0o755 },
    );

    const env = { ...process.env, HERDR_ENV: "1", HERDR_BIN: mockHerdr };
    const out1 = execFileSync(
      "bash",
      [scriptPath, "herdr:pi", "cpa/gpt-6.2-astra:high", "--cwd", stateDir, "第一轮审查"],
      { env, encoding: "utf8" },
    );
    assert.match(out1, /No actionable issues found/);

    const out2 = execFileSync(
      "bash",
      [scriptPath, "herdr:pi", "cpa/gpt-6.2-astra:high", "--cwd", stateDir, "第二轮同会话审查"],
      { env, encoding: "utf8" },
    );
    assert.match(out2, /No actionable issues found/);

    const calls = fs
      .readFileSync(logFile, "utf8")
      .trim()
      .split("\n")
      .map((line) => JSON.parse(line));
    const splits = calls.filter((c) => c[0] === "pane" && c[1] === "split");
    const starts = calls.filter((c) => c[0] === "agent" && c[1] === "start");
    const prompts = calls.filter((c) => c[0] === "agent" && c[1] === "prompt");
    assert.equal(splits.length, 1, "Should split pane only once and reuse on second call");
    assert.equal(starts.length, 1, "Should start Herdr agent only once");
    assert.equal(prompts.length, 2, "Should deliver both prompts to the live Herdr agent");
    assert.ok(splits[0].includes("--no-focus"));
  } finally {
    fs.rmSync(stateDir, { recursive: true, force: true });
  }
});
