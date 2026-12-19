---
name: ui-onboarding
description: Guide and verify PonyGo UI/UX governance (ui0–ui2 mechanical gates, reference_page showcase conventions, Design Tokens, and Brownfield ratchet migration) aligned with UI/UX first principles.
user-invocable: true
disable-model-invocation: false
---

# ui-onboarding —— PonyGo UI 治理维度外置技能

本技能承载 PonyGo `ui` 维度的声明契约、三层 Design Tokens 模板、示范页参考脚手架、`ui1` 静态检查器与 `ui2` Playwright 渲染态门禁。顶层设计哲学见 PonyGo 源码仓根目录下的 [docs/ui-ux-first-principles.md](../../docs/ui-ux-first-principles.md)。

## 1. AGENTS.md 受控投影块

`ponygo ui init` 与 `ponygo ui upgrade` 将以下定界区块注入目标仓库的 `AGENTS.md`（及受控投影副本），`ponygo ui retire --level off` 仅移除该区块而不触碰业务源码：

<!-- BEGIN ui-constitution -->
## UI/UX 质量宪法（PonyGo `ui` 维度）

1. **认知与格式塔**：用留白代替线条分组，用克制确立唯一焦点。
2. **排版与几何**：用标尺与几何建立精密秩序，再用视觉重心做最后校准。
3. **光学、色彩与材质**：用真实光学替代主观调色，用明度与折射交代空间层次。
4. **人机工学与交互**：让可点处有物理手感，让热区宽容、选项克制。
5. **物理动效与空间连续性**：用物理惯性代替固定时长，让每次运动交代空间因果。
6. **工程系统化**：把五层规律写进 Token，用工程约束守住审美下限。
7. **标杆页参照**：新增或重构页面前，先读取 `docs/ui-design.yaml` 中的 `reference_page.file`，对齐其留白密度、组件用法与视觉层级，避免跨页面风格漂移。
<!-- END ui-constitution -->

## 2. 成熟度阶梯与退出码契约

| 等级 | 执行载体 | 验证内容 | 机械门禁 |
| :--- | :--- | :--- | :--- |
| `ui0` | `ponygo` CLI | `AGENTS.md` 受控投影块、`docs/ui-design.yaml`（或 `.json`）、`tokens.css` 存在且无未替换占位符 | 是 |
| `ui1` | `scripts/check-declaration.mjs` | Schema v2、Token 漂移、暗色策略匹配、`reference_page` 校验、豁免防滥用与 ADR 核验、多样式栈静态扫描、`--base` 增量扫描 | 是 |
| `ui2` | `scripts/audit-ui.mjs` | `[desktop, mobile] × [light, dark]` 矩阵实测对比度、双轴热区、重排动效、豁免覆盖率（≤20%）、`data-ui-specimen` 可选探针、Brownfield 棘轮基线 | 是 |
| `ui3` | 人工 Review | 视觉节奏、信息密度、情感化动效与品牌气质 | 否（`--level ui3` 返回 `exit 2`） |

退出码严格优先级：`2 > 3 > 1 > 0`（`2` 工具/配置/防滥用错误；`3` 证据不足；`1` 规则违规；`0` 通过）。

## 3. Greenfield 接入流程（新项目）

1. 运行 `ponygo ui init --mode greenfield`，生成 `docs/ui-design.yaml`、`tokens.css` 并注入 `AGENTS.md` 受控投影块。
2. 参考 [references/showcase.example.html](references/showcase.example.html)，按当前项目技术栈（如 Vue / React / 原生 HTML）创建示范页文件，并在 `docs/ui-design.yaml` 中填妥 `reference_page.file`、`reference_page.route` 与 `targets`（确保 `reference_page.route` 按归一化 `URL.pathname` 去除尾部 `/` 或完整 URL 精确匹配纳入 `targets`）。
3. 可选在示范页的基础构件上标注轻量语义探针 `data-ui-specimen="typography|button|card|input"`（仅校验渲染存在性与对比度/热区，不限定任何配色或版式风格）。
4. 运行 `ponygo ui audit --level ui0` → `ui1` → `ui2`，确认全部返回 `exit 0`。

## 4. Brownfield 接入与棘轮演进流程（存量项目）

1. 运行 `ponygo ui init --mode brownfield`，填写 `stack.styling`、`dark_mode.strategy`、`tokens_file` 与 `targets`；初期可暂留空 `reference_page`，待确立标杆页后再填入。
2. 运行渲染审计并生成棘轮基线：
   `ponygo ui audit --level ui2 --update-baseline`
   固化 `.agents/ui-baseline.json`（历史存量违规不阻塞日常开发）。
3. 日常 PR 使用 `ponygo ui audit --level ui1 --base <base-rev>` 仅拦截增量静态违规，并用 `ponygo ui audit --level ui2` 强制 `count(HEAD) <= count(base)`。
4. 每清理一批历史违规后重跑 `--update-baseline`，使基线单调下降。
5. 如需降级或撤出治理，执行 `ponygo ui retire --level <ui0|ui1|ui2|off>`。

## 5. 参考资产索引

- 契约清单：[references/contract.json](references/contract.json)
- 三层 Token 基准模板：[references/tokens.css](references/tokens.css)
- Tailwind v4 语义主题映射模板（`@theme inline`）：[references/tailwind-theme.example.css](references/tailwind-theme.example.css)
- 声明契约参考样例：[references/ui-design.example.yaml](references/ui-design.example.yaml)
- 零依赖示范页参考脚手架：[references/showcase.example.html](references/showcase.example.html)
- 可复用 GitHub Actions 工作流模板：[references/ui-governance.reusable.yml](references/ui-governance.reusable.yml)
