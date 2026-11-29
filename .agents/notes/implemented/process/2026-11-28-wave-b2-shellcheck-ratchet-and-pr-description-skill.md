# Agent Note: Wave B2 —— 上架 pg-pr-description 可选库技能并落地 shellcheck 单调收敛基线门

Status: implemented

## Problem

Wave B1（PR #7）已补齐文档断链门与技能元数据门，但 SQC 审计清单中仍有两项关键质量左移能力尚未落地：

1. **核心 Shell 代码库缺少静态分析护栏**：`ponygo` 本体（11,654 行）、`.meta/gates/*.sh`、`verify-note.sh` 与 `install.sh` 合计超过 1.5 万行 Shell，尚无 `shellcheck` 静态检查；直接开启严格零告警会因 27 条历史存量告警阻塞现有开发，需要引入源自 dsh `scripts/baseline-inventory.ts` 的「单调收敛基线棘轮（Monotonic Baseline Ratchet）」机制。
2. **可选技能库缺少 AI 时代 PR 规范技能**：`.meta/skills-library/` 尚无对应 dsh `dsh-pr-description` 的标准化 PR 描述与 AI 使用披露技能，且需要验证 `user-invocable: false` 这一双向权限控制在库技能播种与 `skill-meta-verify.sh` 门禁下的端到端闭环。

## Decision

在 `ponygo` 落地 **Wave B2**：

1. **落地 `shellcheck` 单调收敛基线门（`.meta/gates/shellcheck-ratchet.sh` + `.meta/gates/shellcheck.baseline.tsv` + `.meta/gates/shellcheck-ratchet.spec.sh`）**：
   - 扫描 `ponygo`、`install.sh`、`.agents/skills/write-adr/verify-note.sh` 及 `.meta/gates/*.sh` 的 `shellcheck -S warning` 告警，与 `shellcheck.baseline.tsv`（当前冻结 27 条存量告警 / 8 组 `(file, SC)`）逐项比对。
   - **新告警或计数上升 → 立即拒绝（exit 1）**；**告警减少但未更新基线 → 拒绝并提示跑 `--prune`**；**`--prune` 仅删减基线，存在新告警时拒绝写入且不篡改文件**；未知参数或缺失 `shellcheck` 一律 fail-closed。
   - 配套负样本 spec 覆盖 P1–P2 与 N1–N4（`##SPEC asserts=7 rejects=5`），登记至 `.meta/gates/INSTANCE-GATES.md` 并以 2 个独立 step 接入 `.github/workflows/ci.yml` 的 `governance` job（Ubuntu 24.04 runner 预装 `shellcheck`）。
2. **在 `.meta/skills-library/` 上架 `pg-pr-description` 可选技能**：
   - 新增 `.meta/skills-library/pg-pr-description/SKILL.md`（显式声明 `user-invocable: false`，规范 `Motivation / Changes / Testing / AI Usage` 四段结构与透明披露）并登记至 `.meta/skills-library/catalog.tsv`。
   - 同步更新 `ponygo` 内的播种 `mkdir`、`catalog.tsv` heredoc、`pg-pr-description/SKILL.md` heredoc 与可选资产清单，以及 `tests/run.sh` 的 `SKILL_LIB_NAMES`，确保 `ponygo upgrade --check` 零漂移且 `skill-meta-verify.sh` 全绿。

## Alternatives considered

- **一次性修完 27 条历史 `shellcheck` 告警再开全量零容忍门禁**：否决——修改 `ponygo`（17 条）与既有 spec 的历史告警会混入行为改动，扩大本 PR 风险面；先用单调收敛基线立刻封死新增告警，再在后续独立 PR 或 Wave C 拆模块时逐步 `--prune` 归零更稳妥。
- **把 `pg-pr-description` 塞进 L0 预置技能 `.agents/skills/`**：否决——违背 P9 负空间克制与既有分层边界（基线只留 `write-adr`/`change-review`/`governance-review`，其余进 `.meta/skills-library/` 按需安装）。

## Consequences

- `ponygo` 首次在自身 CI 实战落地「单调收敛基线棘轮」，任何后续 Shell 修改引入新 `shellcheck` warning 都会在 ~30 秒内被 `governance` job 拦截，同时为 Wave C 拆解 11.6k 行单文件提供静态安全网。
- `.meta/skills-library/` 扩展为 7 个可选技能（10 个库文件），`pg-pr-description` 与 `skill-meta-verify.sh` 形成 `user-invocable: false` 双向权限闭环。
