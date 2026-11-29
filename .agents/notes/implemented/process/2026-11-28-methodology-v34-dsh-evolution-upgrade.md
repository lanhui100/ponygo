# Agent Note: 方法论 v3.4 —— 对齐 dsh v0.2.3-alpha.3 的机制修正与新实践升级

Status: implemented

## Problem

`docs/methodology.md` v3.3（2026-11-11）的实证基线停留在 deepseek-harness `v0.2.1-rc.5`（`de5d733a18`，2026-10-31）。对照 2026-11-28 最新上游提交 `841f76d3c5`（`dsh-v0.2.3-alpha.3`）逐项复核后，存在三类缺口：

1. **机制性过时与错误（P0）**：
   - §4.5 仍把 `check-workspace-constraints.ts` 写成要求「实验包前缀/private」，但 dsh `2026-11-04-unprefixed-experimental-package-names` 已反转规则——新实验包禁止 `experimental` 前缀，旧前缀包收拢进只减不增的 `LEGACY_PREFIXED_EXPERIMENTAL_PACKAGE_DIRECTORIES`。
   - §4.4 仍把 Python 与 Windows job 写在 `ci.yml` 内，实际已拆出独立 `ci-windows.yml` / `ci-python.yml`，`ci.yml` 的 `all-checks-passed` 9 个 `needs` 组成已变更。
   - §3.2 技能名 `dsh-doc` 已更名为 `dsh-doc-writing`；§0 仍写「本文档未附通用 skill 门禁」，但上游已落地 `scripts/verify-skill-invocation-metadata.ts`（含同名 spec）。
   - §0 / §5.1 仍写 14-Tier，上游 `docs/AGENTS.md` 已新增 `core-guidelines/` 升至 15-Tier。
2. **新哲学与工程实践缺失**：上游在 11 月沉淀出 `docs/core-guidelines/`（含 `G.3` 规则伴生门禁）、通用单调收敛债务基线引擎 `scripts/baseline-inventory.ts`、技能双向调用控制（`disable-model-invocation` × `user-invocable`）、AI 协作治理（`dsh-pr-description` 的 AI Usage 披露、`weighted-approval-machine` 机器账号原生 Review、`prefer-rebase-with-rerere`）以及 `proposed/process/2026-11-05-stable-api-policy.md` 提案，均未进入方法论。
3. **实证快照数字漂移（P1）**：包数（366→451）、notes 四态（implemented 296→452、proposed 42→52、archived 924→930 / manifest 2772→2790）、技能数（19→22）、workflows（25→36）、`run-gates.ts` Mode（18→24）与 doc-sync 叶门（43→41）、`verify-*.ts` 覆盖（30/76→37/91、点名集 8/19→9/19）、`dsh-code-review` 检查项（17→19）、词数预算上限（`AGENTS.md` 2080→2120、`packages/README.md` 994→1100）及 snapshots（363→387）均已变化。

## Decision

将 `docs/methodology.md` 升级至 **v3.4**，同提交完成 P0 修正、新实践吸收、P1 实证刷新与版本记录追加（历史版本条目按文档规则保持原样不回改）：

- **P0 机制修正**：反转 §4.5 实验包命名约束描述；按 `ci.yml` / `ci-windows.yml` / `ci-python.yml` 实况重写 §4.4 拓扑；将 `dsh-doc` 更名为 `dsh-doc-writing` 并在 §0/§4.5 登记 `verify-skill-invocation-metadata.ts`；将 §0/§5.1 文档分层更新为 15-Tier 并加入 `core-guidelines/`。
- **新哲学与实践升级**：P2 补充 `Core Guidelines G.3` 规则伴生门禁原则；§3.2 补齐 `dsh-pr-description`、`dsh-session-projection`、`dsh-cua-macos-signing` 三个新技能，§3.3 将技能权限分层升级为双向正交控制（`disable-model-invocation` × `user-invocable`）；§4.4/§4.5 补充机器账号加权审批、`rebase + rerere` 与基线棘轮门禁家族；§6.1 新增「单调收敛基线（Ratchet）」工艺行，§6.2 补充 `verify-cordis-root`、`verify-plugin-entry-exports` 与 `G.3`；§0 界外维度标注 API 契约治理已进入提案态。
- **P1 实证对齐与跨文档止血（Wave A）**：全篇同步更新包数、notes 四态与分类表、技能数、workflow 数、`run-gates.ts` Mode 与 doc-sync 叶门数、负样本 spec 双口径、词数预算与 snapshots 规模；同时修正 `audit/scorecard.md` 4 处滞留在 v2.0 的过时标杆与 `maturity-ladder.md` 的旧 doc-sync 叶门数（43→41）及已退役的 L5 运行时 invariant 断言服务表述，并明确以 `docs/methodology.md` 为唯一实证真源。

收据（dsh `841f76d3c5` / `dsh-v0.2.3-alpha.3`，2026-11-28）：
- `pnpm-workspace.yaml` 展开包数：451（9 private / 442 public）。
- `.agents/notes/` 去重 EN 计数：implemented 452（arch 272 + feat 78 + proc 41 + bug-fix 25 + simp 18 + test 18）、proposed 52、rejected 8、archived 930（`archived/manifest.json` 2790 条）。
- `.agents/skills/` 22 目录；`.github/workflows/` 36 文件；`docs/AGENTS.md` Tier 表 15 行；`scripts/doc-budgets.manifest.json` 7 键全绿（2118/2120、1425/1430、2402/2410、600/600、1347/1350、786/810、1034/1100）。
- `scripts/run-gates.ts` 24 Mode、`docSyncLeafGates()` 41 叶（`quick: true` 21）；`scripts/verify-*.ts` 91 个（同名 spec 37，≈41%），点名 19 项中 9 个同名 spec；`snapshots/**/snapshot.yml` 378 + fixtures 9 = 387。

## Alternatives considered

- **只修 P0 机制错误，不吸收新哲学与实践**：否决——`Core Guidelines G.3` 与 `baseline-inventory.ts` 单调收敛基线是 P2 与 P8 的直接制度化演进，不写入会让读者错过大型仓库落地新不变量的最关键工程解法。
- **直接跳升 v4.0 并重构章节结构**：否决——本次升级未推翻 v3.0 的「通用原则 + dsh 实证」分层与十章骨架，沿用 v3.1–v3.3 的小版本递增序列（v3.4）最利于追踪与比对。
- **把 dsh 的 `Core Guidelines` 具体条目全文搬入本文档**：否决——遵循载体分工与通用化边界，方法论只沉淀其结构模式（编号规则 + `G.1`/`G.3` 机制 + 与 `defensive-patterns/` 的分工），不复制业务或 TypeScript 特异细则。

## Consequences

- `docs/methodology.md` v3.4 与上游 `dsh-v0.2.3-alpha.3`（`841f76d3c5`）对齐，消除了实验包命名、CI 拓扑、技能更名与文档层数 4 处误导。
- 方法论新增「编号化 Core Guidelines + G.3 伴生门禁」「单调收敛债务基线」「技能双向权限控制」等可复用于任意仓库的通用工艺。
- 持续复核义务延续：后续 dsh 升级后仍需按 §9 抽查法核对实证数字与门禁机制，并保留历史版本记录原值不回改。
