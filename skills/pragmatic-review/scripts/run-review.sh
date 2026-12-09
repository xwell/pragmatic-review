#!/usr/bin/env bash
# Unified read-only review dispatcher for the pragmatic-review skill.
# Supports headless `pi`, headless `codex`, and live sibling panes via `herdr:pi` / `herdr:codex`.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PROTOCOL_FILE="$SKILL_DIR/references/review-protocol.md"
BASELINE_FILE="$SKILL_DIR/references/pragmatic-baseline.md"

CWD="$PWD"
BRIEF_FILE=""
READ_STDIN=0
TIMEOUT_MS="${PRAGMATIC_REVIEW_TIMEOUT_MS:-300000}"
DRY_RUN=0
EXPLICIT_MODEL=""
POS_ARGS=()

usage() {
  cat <<'EOF'
Usage:
  run-review.sh [runner] [model[:effort]] [options] [--] [focus...]

Runners:
  pi             Headless read-only Pi invocation (default)
  codex          Headless read-only Codex exec invocation
  herdr:pi       Live sibling Herdr pane running interactive read-only Pi (requires HERDR_ENV=1)
  herdr:codex    Live sibling Herdr pane running interactive read-only Codex (requires HERDR_ENV=1)

Options:
  --cwd <dir>         Target repository / working directory (default: current directory)
  --brief-file <path> Path to markdown review brief file
  --model <spec>      Explicit model[:effort] override
  --stdin             Read additional review brief content from stdin
  --timeout <ms>      Wait timeout in milliseconds for Herdr mode (default: 300000)
  --dry-run           Print resolved execution plan as JSON without invoking the runner
  -h, --help          Show this help message
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --cwd)
      CWD="${2:?--cwd requires a directory path}"
      shift 2
      ;;
    --brief-file)
      BRIEF_FILE="${2:?--brief-file requires a file path}"
      shift 2
      ;;
    --model)
      EXPLICIT_MODEL="${2:?--model requires a model spec}"
      shift 2
      ;;
    --stdin)
      READ_STDIN=1
      shift
      ;;
    --timeout)
      TIMEOUT_MS="${2:?--timeout requires milliseconds}"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      while [ $# -gt 0 ]; do
        POS_ARGS+=("$1")
        shift
      done
      ;;
    -*)
      echo "Error: Unknown option '$1'." >&2
      usage >&2
      exit 1
      ;;
    *)
      POS_ARGS+=("$1")
      shift
      ;;
  esac
done

if [ ! -d "$CWD" ]; then
  echo "Error: Working directory does not exist: $CWD" >&2
  exit 1
fi
CWD="$(cd "$CWD" && pwd)"

PI_AGENT_DIR="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
PI_NODE_BIN="${XDG_DATA_HOME:-$HOME/.local/share}/pi-node/current/bin"
if [ -x "$PI_NODE_BIN/node" ]; then
  export PATH="$PI_NODE_BIN:$PATH"
fi
export PATH="$PI_AGENT_DIR/bin:$HOME/.local/bin:$PATH"

is_runner_token() {
  case "${1:-}" in
    pi|codex|herdr:pi|herdr:codex|herdr-pi|herdr-codex) return 0 ;;
    *) return 1 ;;
  esac
}

is_model_token() {
  local tok="${1:-}"
  [[ "$tok" =~ ^[A-Za-z0-9._:/-]+$ ]] || return 1
  if [[ "$tok" == */* ]] || \
     [[ "$tok" =~ ^:(off|none|minimal|low|medium|high|xhigh|max|ultra)$ ]] || \
     [[ "$tok" =~ :[A-Za-z]+$ ]] || \
     [[ "$tok" =~ ^(gpt-|o[134](-|$)|codex-|claude-|gemini-|deepseek-|grok-|qwen-) ]]; then
    return 0
  fi
  return 1
}

IDX=0
TOTAL_POS="${#POS_ARGS[@]}"

RUNNER_RAW=""
if [ "$IDX" -lt "$TOTAL_POS" ] && is_runner_token "${POS_ARGS[$IDX]}"; then
  RUNNER_RAW="${POS_ARGS[$IDX]}"
  IDX=$((IDX + 1))
else
  RUNNER_RAW="${PRAGMATIC_REVIEW_RUNNER:-pi}"
fi

case "$RUNNER_RAW" in
  pi)
    TRANSPORT="headless"
    KIND="pi"
    ;;
  codex)
    TRANSPORT="headless"
    KIND="codex"
    ;;
  herdr:pi|herdr-pi)
    TRANSPORT="herdr"
    KIND="pi"
    ;;
  herdr:codex|herdr-codex)
    TRANSPORT="herdr"
    KIND="codex"
    ;;
  *)
    echo "Error: Unsupported runner '$RUNNER_RAW'. Expected pi, codex, herdr:pi, or herdr:codex." >&2
    exit 1
    ;;
esac

MODEL_SPEC="$EXPLICIT_MODEL"
if [ -z "$MODEL_SPEC" ] && [ "$IDX" -lt "$TOTAL_POS" ] && is_model_token "${POS_ARGS[$IDX]}"; then
  MODEL_SPEC="${POS_ARGS[$IDX]}"
  IDX=$((IDX + 1))
fi

if [ -z "$MODEL_SPEC" ]; then
  if [ "$KIND" = "pi" ] && [ -n "${PRAGMATIC_REVIEW_PI_MODEL:-}" ]; then
    MODEL_SPEC="$PRAGMATIC_REVIEW_PI_MODEL"
  elif [ "$KIND" = "codex" ] && [ -n "${PRAGMATIC_REVIEW_CODEX_MODEL:-}" ]; then
    MODEL_SPEC="$PRAGMATIC_REVIEW_CODEX_MODEL"
  fi
fi

FOCUS_PARTS=()
while [ "$IDX" -lt "$TOTAL_POS" ]; do
  FOCUS_PARTS+=("${POS_ARGS[$IDX]}")
  IDX=$((IDX + 1))
done
FOCUS_TEXT="${FOCUS_PARTS[*]:-}"

BRIEF_CONTENT=""
if [ -n "$BRIEF_FILE" ]; then
  if [ ! -f "$BRIEF_FILE" ]; then
    echo "Error: Brief file does not exist: $BRIEF_FILE" >&2
    exit 1
  fi
  BRIEF_CONTENT="$(cat "$BRIEF_FILE")"
fi

STDIN_CONTENT=""
if [ "$READ_STDIN" -eq 1 ]; then
  STDIN_CONTENT="$(cat)"
fi

TASK_SECTIONS=()
if [ -n "$FOCUS_TEXT" ]; then
  TASK_SECTIONS+=("## Review Focus"$'\n'"$FOCUS_TEXT")
fi
if [ -n "$BRIEF_CONTENT" ]; then
  TASK_SECTIONS+=("$BRIEF_CONTENT")
fi
if [ -n "$STDIN_CONTENT" ]; then
  TASK_SECTIONS+=("$STDIN_CONTENT")
fi
if [ "${#TASK_SECTIONS[@]}" -eq 0 ]; then
  TASK_SECTIONS+=("Review the uncommitted working-tree changes in this repository against their intent, requirements, and architectural entropy.")
fi

TASK_TEXT=""
for sec in "${TASK_SECTIONS[@]}"; do
  if [ -z "$TASK_TEXT" ]; then
    TASK_TEXT="$sec"
  else
    TASK_TEXT="${TASK_TEXT}"$'\n\n'"${sec}"
  fi
done

# Detect whether Pi already loads pi-gpt-prompt-profiles to avoid duplicate baseline rules
HAS_PI_PROMPT_PROFILES=0
if [ "$KIND" = "pi" ]; then
  if [ -f "$PI_AGENT_DIR/npm/node_modules/pi-gpt-prompt-profiles/index.js" ] || \
     { [ -f "$PI_AGENT_DIR/settings.json" ] && grep -Fq "pi-gpt-prompt-profiles" "$PI_AGENT_DIR/settings.json"; } || \
     { [ -f "$CWD/.pi/settings.json" ] && grep -Fq "pi-gpt-prompt-profiles" "$CWD/.pi/settings.json"; }; then
    HAS_PI_PROMPT_PROFILES=1
  fi
fi

INCLUDE_BASELINE=1
if [ "$KIND" = "pi" ] && [ "$HAS_PI_PROMPT_PROFILES" -eq 1 ]; then
  INCLUDE_BASELINE=0
fi

# Parse model[:effort] for Pi and Codex
PI_MODEL_ARGS=()
CODEX_MODEL=""
CODEX_EFFORT=""
CODEX_MODEL_ARGS=()

if [ "$KIND" = "pi" ]; then
  if [[ "$MODEL_SPEC" =~ ^:(off|none|minimal|low|medium|high|xhigh|max|ultra)$ ]]; then
    EFFORT_VAL="${MODEL_SPEC#:}"
    [ "$EFFORT_VAL" = "none" ] && EFFORT_VAL="off"
    PI_MODEL_ARGS+=(--thinking "$EFFORT_VAL")
  elif [ -n "$MODEL_SPEC" ]; then
    PI_MODEL_ARGS+=(--model "$MODEL_SPEC")
  fi
else
  if [[ "$MODEL_SPEC" =~ ^(.*):(off|none|minimal|low|medium|high|xhigh|max|ultra)$ ]]; then
    CODEX_MODEL="${BASH_REMATCH[1]}"
    CODEX_EFFORT="${BASH_REMATCH[2]}"
    [ "$CODEX_EFFORT" = "off" ] && CODEX_EFFORT="none"
  else
    CODEX_MODEL="$MODEL_SPEC"
  fi
  if [ -n "$CODEX_MODEL" ]; then
    CODEX_MODEL_ARGS+=(-m "$CODEX_MODEL")
  fi
  if [ -n "$CODEX_EFFORT" ]; then
    CODEX_MODEL_ARGS+=(-c "model_reasoning_effort=\"${CODEX_EFFORT}\"")
  fi
fi

resolve_bin() {
  local explicit="$1"
  local fallback_name="$2"
  if [ -n "$explicit" ]; then
    printf '%s\n' "$explicit"
    return 0
  fi
  if command -v "$fallback_name" >/dev/null 2>&1; then
    command -v "$fallback_name"
    return 0
  fi
  return 1
}

if [ "$DRY_RUN" -eq 1 ]; then
  TRANSPORT="$TRANSPORT" \
  KIND="$KIND" \
  CWD="$CWD" \
  MODEL_SPEC="$MODEL_SPEC" \
  CODEX_MODEL="$CODEX_MODEL" \
  CODEX_EFFORT="$CODEX_EFFORT" \
  HAS_PI_PROMPT_PROFILES="$HAS_PI_PROMPT_PROFILES" \
  INCLUDE_BASELINE="$INCLUDE_BASELINE" \
  TASK_TEXT="$TASK_TEXT" \
  node --input-type=module - "${PI_MODEL_ARGS[@]}" -- "${CODEX_MODEL_ARGS[@]}" <<'JS'
const argv = process.argv.slice(2);
const sep = argv.indexOf("--");
const piModelArgs = sep === -1 ? argv : argv.slice(0, sep);
const codexModelArgs = sep === -1 ? [] : argv.slice(sep + 1);
console.log(JSON.stringify({
  transport: process.env.TRANSPORT,
  kind: process.env.KIND,
  cwd: process.env.CWD,
  modelSpec: process.env.MODEL_SPEC,
  codexModel: process.env.CODEX_MODEL,
  codexEffort: process.env.CODEX_EFFORT,
  hasPiPromptProfiles: process.env.HAS_PI_PROMPT_PROFILES === "1",
  includeBaseline: process.env.INCLUDE_BASELINE === "1",
  piModelArgs,
  codexModelArgs,
  taskText: process.env.TASK_TEXT,
}, null, 2));
JS
  exit 0
fi

TMP_FILES=()
cleanup() {
  for f in "${TMP_FILES[@]:-}"; do
    [ -n "$f" ] && rm -f "$f"
  done
}
trap cleanup EXIT

PROTOCOL_TMP="$(mktemp "${TMPDIR:-/tmp}/pragmatic-review-proto.XXXXXX.md")"
TMP_FILES+=("$PROTOCOL_TMP")

if [ "$INCLUDE_BASELINE" -eq 1 ]; then
  cat "$BASELINE_FILE" >"$PROTOCOL_TMP"
  printf '\n\n' >>"$PROTOCOL_TMP"
  cat "$PROTOCOL_FILE" >>"$PROTOCOL_TMP"
else
  cat "$PROTOCOL_FILE" >"$PROTOCOL_TMP"
fi

if [ "$TRANSPORT" = "headless" ]; then
  if [ "$KIND" = "pi" ]; then
    PI_CMD="$(resolve_bin "${PI_BIN:-}" pi)" || {
      echo "Error: 'pi' executable not found. Install Pi or set PI_BIN." >&2
      exit 1
    }
    cd "$CWD"
    exec "$PI_CMD" -p \
      --no-session \
      --tools read,grep,find,ls \
      --no-mcp \
      --no-skills \
      --append-system-prompt "$PROTOCOL_TMP" \
      "${PI_MODEL_ARGS[@]}" \
      -- "$TASK_TEXT"
  else
    CODEX_CMD="$(resolve_bin "${CODEX_BIN:-}" codex)" || {
      echo "Error: 'codex' executable not found. Install Codex CLI or set CODEX_BIN." >&2
      exit 1
    }
    STDIN_TMP="$(mktemp "${TMPDIR:-/tmp}/pragmatic-review-input.XXXXXX.md")"
    OUT_TMP="$(mktemp "${TMPDIR:-/tmp}/pragmatic-review-out.XXXXXX.md")"
    TMP_FILES+=("$STDIN_TMP" "$OUT_TMP")

    cat "$PROTOCOL_TMP" >"$STDIN_TMP"
    printf '\n\n---\n\n# Review Assignment\n\n%s\n' "$TASK_TEXT" >>"$STDIN_TMP"

    "$CODEX_CMD" exec \
      --ephemeral \
      -s read-only \
      -c 'approval_policy="never"' \
      -C "$CWD" \
      --color never \
      "${CODEX_MODEL_ARGS[@]}" \
      -o "$OUT_TMP" \
      - <"$STDIN_TMP" >/dev/null

    cat "$OUT_TMP"
    exit 0
  fi
fi

# Herdr sibling-pane interactive mode
if [ "${HERDR_ENV:-}" != "1" ]; then
  echo "Error: '$RUNNER_RAW' requires running inside a Herdr-managed pane (HERDR_ENV=1). Use '$KIND' for headless execution." >&2
  exit 1
fi

HERDR_CMD="$(resolve_bin "${HERDR_BIN:-}" herdr)" || {
  echo "Error: 'herdr' executable not found on PATH." >&2
  exit 1
}

HASH6="$(
  KIND="$KIND" MODEL_SPEC="$MODEL_SPEC" CWD="$CWD" node --input-type=module -e '
    import { createHash } from "node:crypto";
    const key = `${process.env.KIND}|${process.env.MODEL_SPEC}|${process.env.CWD}`;
    process.stdout.write(createHash("sha256").update(key).digest("hex").slice(0, 6));
  '
)"
AGENT_NAME="rev-${KIND}-${HASH6}"

AGENT_EXISTS=0
AGENT_STATE=""
if AGENT_GET_JSON="$("$HERDR_CMD" agent get "$AGENT_NAME" 2>/dev/null)"; then
  AGENT_EXISTS=1
  AGENT_STATE="$(
    AGENT_GET_JSON="$AGENT_GET_JSON" node --input-type=module -e '
      const data = JSON.parse(process.env.AGENT_GET_JSON);
      const state = data?.result?.agent?.state ?? data?.result?.state ?? data?.state ?? "";
      process.stdout.write(String(state));
    '
  )"
fi

if [ "$AGENT_EXISTS" -eq 1 ]; then
  if [ "$AGENT_STATE" = "blocked" ]; then
    echo "Error: Herdr reviewer agent '$AGENT_NAME' is currently blocked on a prompt/dialog. Inspect its pane before sending a new review." >&2
    exit 1
  elif [ "$AGENT_STATE" = "working" ]; then
    "$HERDR_CMD" agent wait "$AGENT_NAME" --timeout "$TIMEOUT_MS" >/dev/null
  fi
else
  SPLIT_DIR="right"
  if LAYOUT_JSON="$("$HERDR_CMD" pane layout --current 2>/dev/null)"; then
    SPLIT_DIR="$(
      LAYOUT_JSON="$LAYOUT_JSON" node --input-type=module -e '
        try {
          const d = JSON.parse(process.env.LAYOUT_JSON);
          const p = d?.result?.pane ?? d?.result ?? d;
          const cols = Number(p?.cols ?? p?.width ?? 0);
          const rows = Number(p?.rows ?? p?.height ?? 0);
          process.stdout.write(cols > 0 && rows > 0 && cols < rows * 2.2 ? "down" : "right");
        } catch {
          process.stdout.write("right");
        }
      '
    )"
  fi

  SPLIT_JSON="$("$HERDR_CMD" pane split --current --direction "$SPLIT_DIR" --cwd "$CWD" --no-focus)"
  PANE_ID="$(
    SPLIT_JSON="$SPLIT_JSON" node --input-type=module -e '
      const d = JSON.parse(process.env.SPLIT_JSON);
      const id = d?.result?.pane?.pane_id ?? d?.pane?.pane_id ?? "";
      if (!id) process.exit(1);
      process.stdout.write(String(id));
    '
  )"

  PERSIST_PROTO="${TMPDIR:-/tmp}/pragmatic-review-${AGENT_NAME}-protocol.md"
  cp -f "$PROTOCOL_TMP" "$PERSIST_PROTO"

  if [ "$KIND" = "pi" ]; then
    "$HERDR_CMD" agent start "$AGENT_NAME" --kind pi --pane "$PANE_ID" -- \
      --no-session \
      --tui-mode regular \
      --tools read,grep,find,ls \
      --no-mcp \
      --no-skills \
      --append-system-prompt "$PERSIST_PROTO" \
      "${PI_MODEL_ARGS[@]}" >/dev/null
  else
    "$HERDR_CMD" agent start "$AGENT_NAME" --kind codex --pane "$PANE_ID" -- \
      --no-alt-screen \
      -s read-only \
      -a never \
      -C "$CWD" \
      "${CODEX_MODEL_ARGS[@]}" >/dev/null
  fi
fi

if [ "$KIND" = "pi" ]; then
  HERDR_PROMPT="$TASK_TEXT"
else
  HERDR_PROMPT="$(cat "$PROTOCOL_TMP")"$'\n\n---\n\n# Review Assignment\n\n'"$TASK_TEXT"
fi

"$HERDR_CMD" agent prompt "$AGENT_NAME" "$HERDR_PROMPT" --wait --timeout "$TIMEOUT_MS" >/dev/null

FINAL_GET_JSON="$("$HERDR_CMD" agent get "$AGENT_NAME")"
FINAL_STATE="$(
  FINAL_GET_JSON="$FINAL_GET_JSON" node --input-type=module -e '
    const data = JSON.parse(process.env.FINAL_GET_JSON);
    const state = data?.result?.agent?.state ?? data?.result?.state ?? data?.state ?? "";
    process.stdout.write(String(state));
  '
)"

if [ "$FINAL_STATE" = "blocked" ]; then
  echo "Error: Herdr reviewer agent '$AGENT_NAME' stopped in 'blocked' state. Inspect the pane in Herdr." >&2
  exit 1
fi

"$HERDR_CMD" agent read "$AGENT_NAME" --source recent-unwrapped --lines 240
