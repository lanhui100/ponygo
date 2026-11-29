# Agent Note: selftest-linux 启用 4 分片并行提速

Status: implemented

## Problem

PR #4 将 `windows-core` 改为 4 分片并行后，`windows-core` 墙钟耗时已从 ~38 分钟降至 12–13 分钟；此时 PR CI 的最大瓶颈转移到了 `selftest-linux`（单台 `ubuntu-latest` 串行跑完全量 94 场景，实测 15–17.5 分钟）。`tests/run.sh` 已在 PR #4 合入确定性分片能力 `PONYGO_TEST_SHARD=K/N`，但 `selftest-linux` 尚未启用。

## Decision

在 `.github/workflows/ci.yml` 的 `selftest-linux` 中复用既有 `PONYGO_TEST_SHARD=K/N`，启用 4 分片并行矩阵：

- 增加 `strategy: { fail-fast: false, matrix: { shard: [1, 2, 3, 4] } }` 与 `env: { PONYGO_TEST_SHARD: ${{ matrix.shard }}/4 }`。
- 全量 94 个场景按 `SCN_ELIGIBLE` 确定性取模划分为 `24 + 24 + 23 + 23 = 94`，零重叠、无遗漏。
- `tests/run.sh` 读入 `PONYGO_TEST_SHARD` 后立即 `unset PONYGO_TEST_SHARD`，防止嵌套子套件（如 `s90`/`gh6` 派生探针 `run.sh`）继承外层分片导致探针计数失真。
- 保持五 job 拓扑、`timeout-minutes: 45`、`bash tests/run.sh` 步骤及 `all-checks-passed` 精确三元组聚合契约完全不变（仅当 4 个分片全部 `success` 时 `needs.selftest-linux.result` 才为 `success`）。

## Alternatives considered

- **保持 `selftest-linux` 单机串行**：否决——PR 每次仍需等 15–17.5 分钟，且在纯文档 PR 跳过 `windows-core` 后，`selftest-linux` 成为唯一的十余分钟长尾阻塞项。
- **使用 8 分片或更多**：否决——4 分片已可将墙钟耗时压至 ~4–5 分钟，继续增加分片带来的 runner 启动与 `pip install pyyaml` 固定开销占比升高，边际收益递减。

## Consequences

- `selftest-linux` 94 场景全量覆盖率零下降，预计墙钟耗时由 15–17.5 分钟降至 ~4–5 分钟；纯文档 PR 的端到端 CI 反馈时间将同步压缩至 ~5 分钟内。
- `gh2_ci_aggregate.py`、`f7_a4_sync.sh`、`gh6_test_tiering_contract.sh` 与 `ci-verify.sh` 全部继续通过。
