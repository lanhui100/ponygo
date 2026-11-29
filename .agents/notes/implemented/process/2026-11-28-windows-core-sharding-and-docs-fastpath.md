# Agent Note: windows-core 4 分片并行与纯文档 PR 快速放行

Status: implemented

## Problem

`.github/workflows/ci.yml` 中的 `windows-core` 承载 26 个 PR 级核心场景（`PONYGO_TEST_LAYER=core`），在单台 `windows-latest` runner 上纯串行执行，实测耗时约 35–40 分钟（预算 60 分钟）。存在两类不必要的等待税：

1. **纯文档 PR 也全量跑 Windows 核心集**：仅修改 `docs/**`、`audit/**`、`.agents/notes/**`、`README.md`、`maturity-ladder.md` 等 Markdown 文件的 PR 未触及任何可执行脚本或测试代码，却仍需等待近 40 分钟的 `windows-core`（而 `selftest-linux` 全量 94 场景与 `governance` 门禁已覆盖文档一致性和 ADR 格式校验）。
2. **26 个独立场景未并行分片**：`tests/run.sh` 每个场景在独立 `mktemp` 目录隔离执行，天然无状态共享，但在 Windows Git Bash 下高频 `fork/exec` 串行拉长了墙钟时间。

## Decision

在**保持五 job 拓扑与既有契约断言不变**（`selftest-linux` / `windows-core` / `windows-full` / `governance` / `all-checks-passed`，`timeout-minutes: 60`、`CORE-SET` 26 项均不动）的前提下，落地两项正交优化：

1. **`tests/run.sh` 新增可选环境变量 `PONYGO_TEST_SHARD`（格式 `K/N`，`1 <= K <= N`）**：
   - 未设或为空时完全禁用，保持既有行为逐字不变。
   - 非法值（非正整数、前导零、`K > N`、缺少 `/` 等）在配置前置校验阶段立即向 stderr 报错点名 `PONYGO_TEST_SHARD` 并 `exit 2`（fail-closed，零场景执行）。
   - 在 `scn_begin()` 通过 `PONYGO_TEST_LAYER` 过滤后，按确定性 1-based 计数器 `SCN_ELIGIBLE` 取模分片（`(( (SCN_ELIGIBLE - 1) % SHARD_TOTAL + 1 == SHARD_INDEX ))`）；非本分片场景打印 `SKIP ...（shard=K/N）` 并计入 `SKIPPED`。26 个 CORE 场景在 4 分片下精确划分为 7+7+6+6=26，零重叠、无遗漏。
2. **`.github/workflows/ci.yml` 的 `windows-core` 启用 4 分片并行 + 纯文档 PR 步级快路径**：
   - `windows-core` 增加 `strategy: { fail-fast: false, matrix: { shard: [1, 2, 3, 4] } }`，并在 `env` 中传入 `PONYGO_TEST_SHARD: ${{ matrix.shard }}/4`。GitHub Actions 聚合层 `needs.windows-core.result` 仅在 4 个分片全部 `success` 时才为 `success`，不削弱任何覆盖率。
   - `windows-core` 内新增 fail-closed 变更面探测步 `scope`：仅在 `github.event_name == 'pull_request'` 且 `git diff --name-only origin/${GITHUB_BASE_REF}...HEAD` 成功、非空、且全部变更路径均为不在 `tests/`、`.github/`、`.meta/gates/` 下的 `*.md` 文件时，输出 `run_tests=false` 并跳过 `PyYAML` 安装与 `bash tests/run.sh` 步；其他所有事件（`push`、`schedule`、`workflow_dispatch`）或 diff 探测异常一律 fail-closed 跑满测试。
   - `windows-core` job 本身永不配置 job 级 `if:` 跳过，因此 `all-checks-passed` 仍严格要求 `windows-core == success`（`gh2` 的「`windows-core=skipped` 必须失败」契约零弱化）。

## Alternatives considered

- **在 `ci.yml` 外层新增 `changes` job 并用 job 级 `if:` 跳过 `windows-core`**：否决——会打破 `f7_a4_sync.sh` 与 `gh6` 钉死的五 job 拓扑，并迫使 `gh2` 放宽「`windows-core=skipped` 必须失败」的聚合安全不变量。在 `windows-core` 内部做步级 fail-closed 快路径既保留 15 秒级纯文档放行，又不破坏聚合契约。
- **把 `CORE-SET` 从 26 个砍到 8–10 个**：否决——会直接减少 PR 级 Windows 覆盖面并触发 `gh6` 对权威 26 项 `CORE-SET` 的硬断言；4 分片并行在不损失任何覆盖率的前提下即可把墙钟时间压缩至约 1/4（~10 分钟）。
- **在单个 Windows runner 内用后台并发进程跑多场景**：否决——GitHub hosted Windows runner CPU 核数有限且 `tests/run.sh` 共享全局计数变量与 stdout 缓冲格式，改造并发输出汇总复杂度远高于无状态的 4 分片 matrix。

## Consequences

- 纯文档 PR 的 `windows-core` 耗时由 ~38 分钟降至 ~15 秒（同时 `selftest-linux` 全量 94 场景与 `governance` 门禁继续完整执行）。
- 涉及代码/脚本/测试/工作流的 PR 通过 4 分片并行执行全部 26 个 `CORE` 场景，预计墙钟时间由 ~38 分钟降至 ~10 分钟，覆盖率零下降。
- `f7_a4_sync.sh`、`gh2_ci_aggregate.py`、`gh6_test_tiering_contract.sh` 与 `ci-verify.sh` 全部继续通过。
