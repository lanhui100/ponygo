# Agent Note: Wave B1 —— 落地活动文档断链门、技能元数据门与 G.3 规则伴生门禁原则

Status: implemented

## Problem

在 2026-11-28 的 SQC 全面审计中，`ponygo` 自身存在两处机械可查但尚未门禁化的质量盲区，以及一处上游新哲学的标准缺口：

1. **文档相对路径断链无 CI 门禁**：当前全仓活动 Markdown 文档 0 断链全靠人工维持，`governance` job 未运行任何断链检查。
2. **技能元数据与双向调用权限无机械门禁**：`.agents/skills/` 与 `.meta/skills-library/` 共 9 个 `SKILL.md` 缺乏统一 frontmatter 校验（缺少 `name` 与目录对齐检查、必填 `description` 检查以及 `user-invocable` / `disable-model-invocation` 布尔合法性与死锁组合拦截）。
3. **`docs/AGENTS.md` 尚未吸收 dsh `Core Guidelines G.3`**：缺少对「可脚本判定的新规则必须同提交附带门禁与基线/负样本 spec」的明文文档标准。

## Decision

在 `ponygo` 自身落地 **Wave B1**（零侵入 `ponygo` 骨架 heredoc，所有新增实例门登记在 `.meta/gates/INSTANCE-GATES.md`）：

- **新增活动文档断链门（`.meta/gates/md-links-verify.sh` + `.meta/gates/md-links-verify.spec.sh`）**：扫描全部活动 Markdown（排除 `.git/`、`.agents/notes/archived/`、`backlog/legacy/`、`revisions/`、`.scratch/`），剔除围栏与行内代码后校验所有相对路径存在性；未知参数与缺失 `python3` 一律 fail-closed。配套负样本 spec 覆盖 P1–P3 放行与 N1–N3 拒绝，输出 `##SPEC asserts=7 rejects=3`。
- **新增技能元数据与双向调用权限门（`.meta/gates/skill-meta-verify.sh` + `.meta/gates/skill-meta-verify.spec.sh`）**：校验全部 `.agents/skills/*/SKILL.md` 与 `.meta/skills-library/*/SKILL.md` 的 YAML frontmatter 闭合、`name` 与目录名一致、必填 `description`、`user-invocable` / `disable-model-invocation` 严格布尔值，并拒绝 `user-invocable: false` + `disable-model-invocation: true` 的人机死锁组合。配套负样本 spec 覆盖 P1 与 N1–N6，输出 `##SPEC asserts=7 rejects=6`。
- **接入 CI 与登记表**：在 `.meta/gates/INSTANCE-GATES.md` 登记两道新实例门，并在 `.github/workflows/ci.yml` 的 `governance` job 中作为 4 个独立 step 接入（门本体与负样本 spec 各自独立，不被 `&&` 短路），同时由 `ponygo audit --run-specs` 自动覆盖。
- **更新 `docs/AGENTS.md`**：Tier 分类表补充「编号化编码规则（Core Guidelines）」职责边界，并在「写作规则」新增 `G.3` 规则伴生门禁条款（凡脚本可判定的新规则须同提交配门禁、负样本 spec 与存量基线）。

## Alternatives considered

- **把两道新门塞进 `ci-verify.sh`（框架骨架 A4）**：否决——`ci-verify.sh` 属于跨项目通用的骨架资产（`UPGRADE_UNIVERSE` 逐字节锁定），且不同实例未必装有 `python3`；先作为本仓实例门在 `.meta/gates/INSTANCE-GATES.md` 实战打磨，符合本仓既有 `backlog-gate.sh` 先例。
- **在 Wave B1 里顺手加入 `pg-pr-description` 到 `.meta/skills-library/`**：否决——改动技能库会联动修改 `ponygo` 单文件内的 heredoc 播种模板与 `tests/run.sh` 的 `SKILL_LIB_NAMES` 断言，放到独立聚焦 PR（Wave B2）更利于控制变更面。

## Consequences

- `governance` job 新增 4 道独立机械检查（文档断链、断链自检、技能元数据、技能自检），任何后续 PR 引入相对断链或损坏技能 frontmatter 都会在 ~30 秒内被 CI 拦截。
- `docs/AGENTS.md` 与 `docs/methodology.md` v3.4 的 `Core Guidelines` / `G.3` 原则对齐。
- `shellcheck` 静态基线门禁与 `pg-pr-description` 可选库技能留待下一聚焦 PR（Wave B2）推进。
