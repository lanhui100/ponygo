# Agent Note: 新增 ui 治理维度（ui0/ui1/ui2 机械门禁、reference_page 标杆页与 ui3 advisory）

Status: proposed

## Context

前端 UI/UX 质量长期依赖口头审美约定与人工目测，缺少与 `observe` 同等的可验证工程门禁：

- **Token 漂移与裸值蔓延**：源码中散落 `#hex`/`rgb()`/`hsl()` 硬编码、魔术圆角与 `transition: all`，暗色策略与 `tokens.css` 失步；
- **渲染态退化难发现**：真实对比度（含半透明/Shadow DOM 背景合成）、移动端 `44×44px` / 桌面端 `24×24px` 触控热区、以及 `@keyframes`/`transition` 中的重排属性（`width`/`height`/`top`/`left`/`margin`/`padding`）仅靠静态扫描无法准确判定；
- **跨页面风格漂移**：AI Coding 与多开发者协作时缺少可机器校验的示范页指针（`reference_page`），导致新页面与存量标杆页的留白密度、组件用法逐渐割裂；
- **伪审美门禁风险**：若强行把品牌气质、信息节奏等主观审美做成机械门禁，只会产生高误报与形式主义。

按 `revisions/README.md` 冻结边界，框架级新决策统一归口 `.agents/notes/`，并在 `.agents/notes/classes.local` 注册 `ui` 类别。顶层设计哲学载体为 [docs/ui-ux-first-principles.md](../../../../docs/ui-ux-first-principles.md)。

## Proposal

### 1. 外置维度分层（判定权不下沉）

复用 `observe` 的外置维度架构，遵循 P2（可验证性）、P3（载体分离）、P6（形意分离）与 P9（负空间与止损线）：

- **主 CLI（`ponygo`，纯 Bash、零外部依赖）**：仅承担 `ponygo ui status|init|audit|upgrade|retire` 路由、`ui0` 存在性与占位符校验、技能路径发现（`--skill-dir` > `$PONYGO_UI_SKILL_DIR` > `~/.agents/skills/ui-onboarding` > 脚本同级 `skills/ui-onboarding`）、`contract.json` 版本核验、受控投影块注入/移除，以及严格优先级退出码聚合（`2 > 3 > 1 > 0`）。默认绝不执行目标仓库自定义脚本；自测套件仅经 `--run-specs` 显式开启。
- **外置技能（`skills/ui-onboarding/`）**：承载 `SKILL.md`、`references/contract.json`、`references/tokens.css`、`references/ui-design.example.yaml`、`references/showcase.example.html`、`scripts/check-declaration.mjs`（`ui1`，零外部依赖 Node.js）、`scripts/audit-ui.mjs`（`ui2`，Playwright）与 `specs/run-specs.mjs`。

### 2. 成熟度阶梯与退出码契约

| 等级 | 执行载体 | 验证范围 | 机械门禁 |
| :--- | :--- | :--- | :--- |
| `ui0` | `ponygo` CLI | `AGENTS.md` 受控投影块、`docs/ui-design.yaml`（或 `.json`）、`tokens.css` 存在且无未替换占位符 | 是 |
| `ui1` | `scripts/check-declaration.mjs` | Schema v2、Token 漂移、暗色策略匹配、`reference_page` 存在性与路由一致性、豁免防滥用与 ADR 核验、多样式栈静态扫描、`--base` 增量扫描 | 是 |
| `ui2` | `scripts/audit-ui.mjs` | `[desktop, mobile] × [light, dark]` 矩阵下的 1×1 Canvas 2D + Shadow DOM 合成对比度、双轴裁剪合并热区、重排动效、豁免 DOM 覆盖率（≤20%）、`data-ui-specimen` 可选探针与 Brownfield 棘轮基线 | 是 |
| `ui3` | 人工 Review / Advisory | 视觉节奏、信息密度、情感化动效与品牌气质 | 否（`--level ui3` 必须 fail-closed 返回 `exit 2`） |

退出码优先级锁定为 **`2 > 3 > 1 > 0`**（严禁 `--warn-only`）：`2` 工具/配置/防滥用错误；`3` 证据不足；`1` 规则违规；`0` 通过。

### 3. `reference_page`（示范页 / 黄金标杆页）约束边界

仅约束“存在性与最小覆盖”，绝不限定项目配色、圆角数值、布局风格或技术栈路径：

- **契约槽位**：`docs/ui-design.yaml` 新增 `reference_page: { file, route }`；
- **宪法投影**：`<!-- BEGIN ui-constitution -->` 区块包含六大第一性原理准则及“新增或重构页面前先读取 `reference_page.file`”准则；
- **`ui1` 规则**：`greenfield` 下 `reference_page.file` 必填且必须真实存在无占位符（否则 `exit 1`）；`brownfield` 下允许留空，但填写后必须指向真实文件（否则 `exit 1`）；若声明 `reference_page.route`，必须匹配 `targets` 中的至少一项（匹配口径：将每个 `targets` 条目解析为 `URL.pathname` 并去除非根路径尾部 `/` 后与归一化后的 `reference_page.route` 比对，亦允许完整 URL 精确匹配；不匹配则返回配置错误 `exit 2`）；
- **`ui2` 规则**：对 `reference_page.route` 自动执行完整 `[desktop, mobile] × [light, dark]` 矩阵审计；若页面声明可选 `data-ui-specimen` 探针，校验其真实渲染并纳入对比度与热区检查。

### 4. 双向止损线（`retire`）

提供 `ponygo ui retire --level <ui0|ui1|ui2|off>`，支持按层级降级或完全撤出治理（仅清理受控投影块与治理状态，绝不触碰业务源码）。

## Alternatives considered

- **把 UI 检查做成 ESLint / Stylelint 插件**：否决。该方案强绑定特定前端工具链（ESLint/Stylelint 版本与配置生态），违背 PonyGo 80% 栈无关核心定位，且静态 AST 插件无法实测 `[desktop, mobile] × [light, dark]` 矩阵下的真实 Alpha 合成对比度、overflow 裁剪热区与渲染态布局重排。
- **把 `ui1`/`ui2` 逻辑直接写进 `ponygo` 主 Bash CLI**：否决。`ponygo` 须保持零外部依赖单文件 Bash 形态；将 Node.js 与 Playwright 逻辑下沉至外置技能 `skills/ui-onboarding/` 符合既有的 `observe` 外置维度范式与载体分离原则（P3）。
- **将 `ui3` 主观审美也做成机械门禁（如打分阈值或配色规则）**：否决。主观审美无法机械化而不产生大量误报，且会把项目框死在单一风格模板中；违背 P6 形式与语义分离，因此 `--level ui3` 必须 fail-closed 返回 `exit 2`。
- **在 `revisions/proposed/` 中新增提案文件**：否决。`revisions/` 轨道已于冻结提交后停止接收新条目（见 `revisions/README.md`），新框架级决策统一归口 `.agents/notes/` 以共用 `verify-note.sh` 与归档封印门。

## Consequences

- 待 Phase 1–4 全部落地并验收通过后，本提案将按规范迁移至 `.agents/notes/implemented/architecture/2026-12-18-ui-dimension.md`（并更新 `Status: implemented` 与 `## Decision`）；
- `ui2` 运行依赖目标环境具备 Node.js 与 Playwright；缺失时按 fail-closed 契约返回 `exit 2`，绝不静默跳过；
- Brownfield 存量项目通过 `--update-baseline` 固化 `.agents/ui-baseline.json` 棘轮基线与 `--base <rev>` 增量扫描实现首日零阻塞接入与单调收敛。
