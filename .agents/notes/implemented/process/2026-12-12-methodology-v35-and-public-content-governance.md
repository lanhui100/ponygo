# Agent Note: 升级方法论至 v3.5 并同步公开内容治理与 PR 描述规范

Status: implemented

## Problem

`docs/methodology.md` v3.4 锚定在 `deepseek-harness` `v0.2.3-alpha.3`（`841f76d3c5`，2026-11-28）。截至 `dsh-v0.3.0-rc.1`（`bb6cdc3826`，2026-12-12，累计 1,367 个提交），上游软件工程治理已发生实质演进：加权审批机器账号由试点转正并正式退役旧 commit status / check run 与独立 Reviewer Check，新增面向开源/公开仓库的 `dsh-public-content-check` 技能并与 `dsh-pr-description`（`Public-facing impact` 与 `<details>` 折叠测试明细）及 `dsh-code-review` 形成闭环，Core Guidelines 前移为编码前必读并扩展至 7 套单调收敛基线，同时新增编译器双轨对等门与非墙钟性能预算门。此外，v3.4 中 `verify-*.ts` 负样本覆盖率曾误将 `.spec.ts` 计入分母（写为 `37/91 ≈ 41%`，实为 `37/54 ≈ 68.5%`）。若不及时同步，方法论实证与 `ponygo` 可选技能库会与最新实践脱节。

## Decision

1. **方法论升级至 v3.5（`docs/methodology.md` + `audit/scorecard.md`）**：对照 `dsh-v0.3.0-rc.1`（`bb6cdc3826`）源码更新退役机制（加权审批旧 Check 退场与无写权限只读 `review_coverage` 隔离）、新增治理模式（公开内容准确性与防泄露闭环、7 套基线棘轮、编译器双轨对等门与非墙钟性能预算门、Core Guidelines 编码前必读），修正 `verify-*.ts` 负样本覆盖率口径（`43/60 ≈ 71.7%`）并同步全量实证规模数字与记分卡标杆。
2. **升级可选技能 `pg-pr-description`**：保留 `user-invocable: false`，在 `Changes` 段增补 `**Public-facing impact**` 披露要求，将 `Testing` 段改为“1–2 句可见结论（已验 + 未验）+ 默认折叠 `<details>` 明细”，并同步至 `src/01-skeleton-templates.sh`。
3. **上架可选技能 `pg-public-content-check`**：在 `.meta/skills-library/`、`catalog.tsv`（`evidence_kind=release_surface`）、`src/01-skeleton-templates.sh`、`src/08-status-upgrade-retire.sh`（`OPTIONAL_UNIVERSE`）与 `tests/run.sh`（`SKILL_LIB_NAMES`）同步登记通用版公开内容准确性与防泄露审查技能，按需安装、不增加私有仓库维护税。
4. **宪法与模板常载前移**：在 `.meta/constitution/constitution.md` 新增常载命约第 8 条“编码前先读规范”并通过 `ponygo sync` 投影至根 `AGENTS.md` / `CLAUDE.md`，同步更新 `src/01-skeleton-templates.sh` 宪法模板与 `docs/AGENTS.md`（只落 1–2 行常载指针，不将前端/语言专有细则抄入宪法）。
5. **保持克制（不进脚手架）**：编译器双轨对等门、非墙钟性能预算门与加权审批工作流强绑定特定技术栈或 GitHub 组织 Ruleset，只沉淀于 `docs/methodology.md` 作为高阶模式，不写入 `ponygo` CLI 骨架（遵循 P9 负空间原则）。

## Alternatives considered

- **仅更新 `docs/methodology.md`，不改动 `ponygo` 技能库**：放弃；`pg-pr-description` 的折叠测试明细与 `Public-facing impact` 披露及 `pg-public-content-check` 均技术栈无关、改动面小且直接提升开源/协作项目质量。
- **将编译器对等门、性能预算门或加权审批流一并内置进 `ponygo`**：放弃；高度耦合 TypeScript 生态或特定 GitHub Ruleset，会显著推高脚手架维护税并破坏技术栈无关定位。

## Consequences

- `docs/methodology.md` 与 `audit/scorecard.md` 对齐至 `dsh-v0.3.0-rc.1`（`bb6cdc3826`），修正了既有负样本覆盖率统计分母偏差。
- `ponygo` 可选技能库由 7 项扩至 8 项，已通过 `scripts/build-ponygo.sh` 重新组装产物并纳入 `OPTIONAL_UNIVERSE` 逐字节校验与 `tests/run.sh` 回归覆盖。
