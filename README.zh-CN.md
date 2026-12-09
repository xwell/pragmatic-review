# pragmatic-review

[English](./README.md) | 简体中文

跨 Harness 通用的 [Agent Skill](https://agentskills.io)：将代码、Diff、方案或需求的**只读审查**委托给外部高阶推理模型（支持 `pi`、`codex` 无头调用以及 `herdr` 分屏可视协作），并在主开发 Agent 修改代码前强制通过**「不修的期望损失（概率 × 影响）vs 修复引入的架构熵增」**裁决门过滤。

适用于 **反重力（Antigravity）**、**Claude Code**、**Pi** 等主开发 Agent 负责规划与编码，同时委托 `pi` 或 `codex` 中的 `gpt-astra` 等模型做独立审查的多 Agent 协作流，从源头与落盘两端阻断“无概率权重的状态机反例穷举”与过度防御代码膨胀。

## 为什么需要双端反熵增审查？

高阶推理模型在 Code Review 时往往表现为**没有概率权重的静态状态机反例搜索器**：只要给定代码，就能构造出多条件笛卡尔积交错下逻辑成立、但现实概率仅百万分之一的极端反例；若照单全收，引入的锁、状态标志、吞错 `try/catch` 或兼容垫片带来的架构熵增远高于原问题风险。

`pragmatic-review` 在委托链路的**发送端**和**接收端**同时设防：

1. **发送端（只读审查契约）**：物理锁死只读权限，强制附带**变更意图与有意简化的旧契约**（防止删掉死兼容代码被误判为回归），并要求审查模型只报告同时具备源码证据且 `期望损失 > 修复熵增` 的问题。
2. **接收端（动刀前强制裁决表）**：要求主开发 Agent 在改任何代码前，先逐条核对源码并归入 **`FIX`**（正收益修复）、**`ASSERT`**（仅加 1 行 Fail-Fast 断言）或 **`REJECT`**（负收益拒改并附 1 句理由），单轮修改验证后即收口，不陷入无限复审死循环。

## 安装

### 通用 Agent Skills 方式（同时支持反重力、Pi、Codex、Claude Code）

克隆仓库并软链到全局 `~/.agents/skills/`（或使用 `npx skills`）：

```sh
git clone https://github.com/xwell/pragmatic-review.git
mkdir -p ~/.agents/skills
ln -s "$PWD/pragmatic-review/skills/pragmatic-review" ~/.agents/skills/pragmatic-review
```

或使用 Skills CLI：

```sh
npx skills add xwell/pragmatic-review -g
```

### Pi 包管理器方式（可选）

如果仅在 Pi 中使用，也可直接作为 Pi 包安装（同时提供 `/skill:pragmatic-review` 与 `/pragmatic-review` 快捷指令）：

```sh
pi install git:github.com/xwell/pragmatic-review
```

*（同一台机器任选一种安装方式即可，避免 Pi 提示同名 Skill 重复发现。）*

## 使用方式

按 `[runner] [model[:effort]] <审查重点>` 传参触发：

```text
# 后台无头调用只读 Pi
/pragmatic-review pi cpa/gpt-6.2-astra:high 审查这个新功能

# 后台无头调用只读 Codex（脚本自动将 :xhigh 拆译为 -m gpt-6.2-astra -c model_reasoning_effort="xhigh"）
/pragmatic-review codex gpt-6.2-astra:xhigh 审查这个需求与实现方案

# 在 Herdr 中自动分屏拉起/复用可视审查面板（需 HERDR_ENV=1，不抢当前焦点）
/pragmatic-review herdr:pi cpa/gpt-6.2-astra:high 审查鉴权模块重构
/pragmatic-review herdr:codex gpt-6.2-astra:xhigh 审查并发状态安全性
```

> **不同 Harness 的触发说明：**
> - **Claude Code / Codex**：直接支持 `/pragmatic-review ...`。
> - **Pi**：通用支持 `/skill:pragmatic-review ...`（若通过 `pi install` 安装则也支持 `/pragmatic-review ...`）。
> - **反重力（Antigravity）**：`/` 仅用于内置系统命令；直接在对话中输入 `pragmatic-review pi cpa/gpt-6.2-astra:high 审查这个新功能` 即可自动激活本 Skill 并解析同一套参数。

如果你已经在其他窗口拿到了外部 GPT 的审查报告，也可以直接把报告贴给主开发 Agent 并点名按 `pragmatic-review` 处理——主 Agent 会自动跳过外部调用，直接执行 **Step 3 反熵增裁决门**。

## 与 `pi-gpt-prompt-profiles` 的无冲突协同

`scripts/run-review.sh` 将审查提示词拆为两份正交文件：

- `references/review-protocol.md`：只读审查边界、输出结构与 `Expected Loss > Fix Entropy` 审查过滤准则；
- `references/pragmatic-baseline.md`：通用边界校验、内部契约信任与 Fail-Fast 工程底色。

当走 `pi`（或 `herdr:pi`）且检测到目标 Pi 已安装 [`pi-gpt-prompt-profiles`](https://github.com/xwell/pi-gpt-prompt-profiles) 时，脚本**仅通过 `--append-system-prompt` 注入 `review-protocol.md`**，直接复用扩展提供的底色而不产生重复文本；同时通过 `--tools read,grep,find,ls --no-mcp --no-skills` 保留项目级 `AGENTS.md` 规范并物理剥离写文件与 `subagent` 工具，避免全局主代理编排规则串味。当走 `codex`（或未装该扩展的 `pi`）时，脚本会自动合并两份文件注入。

## 测试

```sh
npm test
```

## 许可证

MIT
