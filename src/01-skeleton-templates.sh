# ---------- 骨架铺设（init 复用） ----------
write_skeleton() {
  local lvl="${1:-0}"
  mkdir -p "$DECISIONS_DIR"/{proposed,implemented,rejected,archived}
  mkdir -p "$META_DIR"/{constitution,gates,docs-tier}
  mkdir -p "$SKILLS_DIR"
  mkdir -p .scratch

  # 临时工作区契约说明（已存在则不覆盖）
  if [ ! -f .scratch/README.md ]; then
    cat > .scratch/README.md <<'PONYGO_EOF'
# .scratch/ —— 临时与过程副产物工作区

这是本项目的**单一临时边界**。一切临时脚本、实验抓包、调试日志、验证截图等必须且只能写在此处，严禁散落至项目根目录或源代码旁。

## 规则契约

1. **强忽略**：本目录已在 `.gitignore` 显式声明，任何子文件与目录均不纳入版本控制。
2. **目录即标签（TTL 编码）**：子目录必须以日期为前缀：`.scratch/<yyyy-mm-dd>-<topic>/`。
3. **退场纪律**：任务交付后蒸馏有效证据至 `docs/dev-team/receipts/`，销毁对应目录；超 7 天由清理机制兜底。
PONYGO_EOF
  fi

  # 归档搜索隔离（DSH 实证：防陈旧事实按词法命中挤掉当前结果）；已有 .rgignore 则追加不覆盖
  if [ -f .rgignore ]; then
    grep -qF '/.agents/notes/archived/' .rgignore 2>/dev/null || printf '/.agents/notes/archived/\n' >> .rgignore
  else
    printf '/.agents/notes/archived/\n' > .rgignore
  fi

  # 最小 .gitignore（栈无关；构建产物按栈自行补充；已存在则不覆盖）
  if [ ! -f .gitignore ]; then
    printf '# ponygo 最小 .gitignore（栈无关）\n# OS/编辑器噪声：\n.DS_Store\nThumbs.db\n*~\n\n# 临时与过程副产物（工作区抗熵增）\n.scratch/\n.dev-team/\n\n# 构建产物/依赖目录按栈补充，例如：\n# target/         # Rust\n# node_modules/   # Node\n# __pycache__/    # Python\n' > .gitignore
  fi

  # notes/README.md：缺失时生成与模板仓库 eol 归一后逐字节一致的全量版（内容源收敛为本 heredoc 常量）
  if [ ! -f "$DECISIONS_DIR/README.md" ]; then
    cat > "$DECISIONS_DIR/README.md" <<'PONYGO_EOF'
# notes/ —— 决策记录（ADR / Agent Note）

这是治理根的**记忆**：任何"为什么这样 / 为什么不那样"的决定，都落到这里，
而不是散落在人脑、聊天记录或 PR（拉取请求）线程里。

## 路径规范

```
notes/{lifecycle}/{class}/yyyy-mm-dd-topic-title.md
```

两个轴都编码进**路径**（文件夹即标签，内容里不必重复声明，二者永不漂移）：

- **lifecycle（状态轴，顶层）** 随状态迁移：
  - `proposed/` —— 提案，未实现或部分实现
  - `implemented/` —— 已落地，记录当前态（事实随代码更新）
  - `rejected/` —— 已否决，判定保留在路径 + Status 行
  - `archived/` —— 冻结历史快照（只有 implemented 能进入；原理见 ponygo 框架仓库
    `docs/methodology.md` §2.3：<https://github.com/lanhui100/ponygo/blob/main/docs/methodology.md>）
- **class（类别轴，嵌套）** 来自封闭集合：
  - `feature`（新能力）/ `bug-fix`（修缺陷）/ `simplification`（减复杂度）/
    `architecture`（交付源码的结构）/ `process`（代码周围的工具与流程）/ `testing`（测试策略）
  - class 目录由**写入时创建**，不预建空目录——空目录既不承载事实、又制造"有决策"的假象。
  - **lifecycle 四态目录由 `ponygo init` 预建**（`proposed/ implemented/ rejected/ archived/`）：
    状态轴的空态是合法的——它代表治理根已播种；而 class 是类别轴，空目录不承载事实，故不预建。
  - **领域扩展（L5 开放口）**：六类不够用（领域定制的第一个诉求常是加一个 class）时，
    在本目录放 `classes.local`，每行一个额外 class 名（小写字母/数字/连字符；`#` 起注释）。
    封闭集本身不放开——扩展必须显式落盘成文件，留有可审计的载体，而非随手 mkdir。

## 文件格式契约

头部固定前两行：

```markdown
# Agent Note: <title>

Status: <status>
```

- `Status:` 词表，必须与所在文件夹一致：`proposed` / `implemented` / `rejected — <一行理由>` /
  `archived`。两条硬约束（判据 1.7 机械校验）：
  - `rejected` **必须**带一行理由——`rejected` 之后跟分隔符（`—` / `-` / `:` 任一），且**剥掉分隔符、
    空白、ASCII 标点与中文标点（，。、；：！？「」『』（）【】《》…～· 等）之后**剩余正文 ≥2 字节；
    理由是否决理由唯一不可再生的载体，没有理由的 rejected 只是"有人不同意"——`Status: rejected — 。`
    这类"标点充理由"同样 FAIL；`*.zh.md` 豁免（译文随母语版补齐）；
  - `archived/` 下 `Status:` 允许 `implemented`（**冻结保留原态**，归档不改一字）或 `archived`。
- 正文从 `## Problem` 开始（先写动机，脱离方案也成立）。
- **正文骨架按 lifecycle 分态**（时态与状态一致，判据 1.8 机械校验）：

  | lifecycle | 正文骨架 |
  |---|---|
  | `proposed/` | `## Proposal`（可将来时）→ `## Alternatives considered` → `## Acceptance criteria` → `## Risks`；禁止现在时 `## Decision` |
  | `implemented/` | `## Decision`（现在时，**必须在场**——缺即 FAIL）→ `## Alternatives considered` → `## Consequences`（可选）；禁止提案时代标题（`## Proposal` / `## Plan` / `## Migration plan` / `## Acceptance criteria`），中文等价同样禁入（`## 提案` / `## 计划` / `## 迁移计划` / `## 验收标准` / `## 验收` / `## 风险` / `## 待办`） |
  | `rejected/` | 提案原文冻结（保留 `## Proposal`），verdict 只在 `Status:` 行；禁止现在时 `## Decision` |
  | `archived/` | 冻结豁免（保持归档时原貌，不改一字） |

- 每条必含 `## Alternatives considered`（候选方案与落选原因）——记录无备选的决策是在邀请重开争执。
- **删除/收窄类决策（`implemented/simplification/`）必含 `## Reintroduction conditions`**（复活条件：
  什么条件下把这块能力接回来）；若同条含 `## Removed surface`，还须含**至少一行检索收据**
  （行内含 `rg` / `grep` / `git grep`）——"无生产消费者"这个声称必须锚到一条可复跑的命令。
  判据 1.11 机械校验（围栏感知）；**条件是否真成立靠 review**（见下「非机械项」表）。
- **围栏内的标题不算在场**（判据 1.8/1.10 机械校验的固有口径）：``` 围栏（含 ` ```text ` 等语言标记）
  里的 `## Decision` / `## Alternatives considered` 是**示例文本**，不能充当在场证据；围栏未闭合时
  其后所有标题都视为围栏内（fail-closed）。要证明"真有这个节"，把标题写在围栏外。
- **迁移即改写**：proposed → implemented 时，移动文件的那次变更必须把 `## Proposal`
  改写为现在时 `## Decision`（Acceptance criteria / Risks 折叠进 `## Consequences`）；
  提案用现在时等于"未批准的方案伪装成已落地的决定"，状态轴在正文层失真。

## 非机械项（机械影子管不到、必须靠 review 的四件事）

判据 1.7 / 1.8 / 1.10 / 1.11 只锁**影子**（行文形态），不锁**内容成立性**。下面四项永远靠人看：
`verify-note.sh` 通过 **不等于**这四项成立——**不要把"门绿了"当成"理由成立"的证据**。

| 非机械项 | 机械影子能判（1.7/1.8/1.10/1.11） | 影子判不到（靠 review） | 抽查动作 |
|---|---|---|---|
| 1.7 理由**是否成立** | 同一行有分隔符，且剥掉标点后正文 ≥2 字节 | 理由是"真理由"还是"为过门编的一句"（如"时间不够"不是否决理由） | `governance-review` 决策面抽查：抽 N 条 rejected 读理由，问"半年后能靠它避免重开争执吗" |
| 1.8 标题**是否真是决定** | `implemented/` 有 `## Decision`、无提案时代标题（含中文等价） | Decision 写的是"已落地的决定"还是"计划换个说法的复述" | `change-review`：对照代码现实读 Decision，问"这句话现在为真吗" |
| 1.10 备选**是否真权衡** | 有 `## Alternatives considered` 节（围栏外的标题才算） | 备选是真实候选（有落选理由）还是凑数的稻草人 | `governance-review`：抽条读备选，问"其中一条是否曾被真正认真考虑过" |
| 1.11 复活条件**是否真成立** | `implemented/simplification/` 含围栏外 `## Reintroduction conditions`（含 `## Removed surface` 时含一行 `rg`/`grep`/`git grep` 检索收据） | 条件是"真能判定该不该复活"还是"以后有需要再说"；检索收据是引用的真实输出还是手抄一句 | `governance-review` / `change-review`：抽条问"照这条条件，今天能不能判定该不该把它接回来" |

四者的共同结构：**机械影子只能证明"这一节在场"，不能证明"这一节有内容"**。影子存在的意义是把
"忘了写"降为零成本拦截，而不是替人做判断（P6 形意分离：形可机械、意靠 review）。

## 触发规则（谁在什么时候必须写）

非平凡变更 = 命中任一：行为变更 / 架构 / 跨文件或跨包契约 / 流程与工具链 /
测试策略 / 磁盘-线-配置格式 / 维护者可能再访的决定。
命中即同一次变更内新增或更新记录。纯机械或局部编辑豁免。

**时序**：先 ADR 后代码（先于或同一提交）；事后补记是债务，不是常态。

**多类拆条**：一次变更命中多个类别（如"采纳治理 + 架构设计"）→ **拆多条记录，
不合并**——混装会把未实施的方案伪装成已落地（状态轴失真），并污染 class 轴的检索面。

**计划文档的家**：实施计划 = `proposed/` note（`## Proposal` + `## Acceptance criteria`）。
禁止根目录游离 `*plan*.md` / `ROADMAP.md`——计划烂在根目录永远不会被迁移，
且是 spec-speak 的滋生地（status/audit 对游离计划文件输出 WARN）。

## 读触发规则（谁在什么时候必须读旧 ADR，与写触发对称）

只写不读，决策记录就是只写存档。以下时刻必须先读相关旧 ADR 再动手：

- **写新 ADR 前**：按主题词/模块路径/关键符号 `grep` 检索活动树（proposed/implemented/
  rejected；archived 只读史不判）——命中则读全文、链入、判 supersession（见 write-adr
  写前检索程序）；
- **评审变更时**：用 change-review 技能——先检索相关 ADR 再逐项对照（对应性/same-commit/
  Status 迁移），无对应 ADR 的非平凡变更先补 ADR 再评审；
- **找简化/归档时**：读 note 树理解架构意图，按"未来价值"分类（能指导未来工作的理由/
  备选/负面保证保留，其余归档）；
- **治理审查时**：governance-review 决策面抽查（implemented 是否真落地、proposed 是否
  已实施未迁移）；
- **接手陌生模块时**：先读相关 implemented 再读代码——决策史是比代码更便宜的地图。

读的结论只进两处：新 note 的链入/拆条，或评审报告的问题清单——不落盘等于没读。

## 归档（退场）：git mv + Status 保持 + seal 同提交

归档不是"挪个目录"，而是**一次带封印的状态迁移**——同一次变更内做完：

1. `git mv implemented/<class>/<file>.md archived/<class>/<file>.md`（用 `git mv` 保留血缘；
   移动即改写历史的入口，重命名信息必须是可追溯的提交事实）；
2. `Status:` **保持原态**（`implemented` 冻结保留原值即可；写 `archived` 也合规，两种都不改正文）；
3. 跑 `bash .meta/gates/archive-verify.sh seal` 追加封印——它只为**尚未登记**的归档件往
   `archived/manifest.sha256` 追加 `<sha256><空格><空格><仓库相对路径>` 行，既有行一个字节都不改
   （append-only；写入是「临时文件 + 同目录原子替换」）；
4. 三件事**同一提交**。漏 seal → 本地层 A1（暂存区）与远端层 A4（全树）都以「未封印」拒绝提交。

**封印意味着什么**：manifest 是归档件的唯一索引；`archive-verify.sh check` 逐条比对哈希，
归档件改一字节即拒。`seal` 是唯一写路径，`check` 只读——钩子不在提交窗口里偷偷改工作区。
`archived/` 另在 `.rgignore` 里隔离（`/.agents/notes/archived/`）：归档是冻结史，不该按词法
命中挤掉当前结论的检索结果。

## 与下一级的关系

有决策记录是 L1 的判据之一；是否"承诺可验"（L2）取决于 `.meta/gates/` 是否有非零退出门禁。
PONYGO_EOF
  fi

  # notes/AGENTS.md：进 notes 子树自动加载的工作指引（写前检索 + supersession 义务）。
  # 缺失时生成与模板仓库 eol 归一后逐字节一致版本。
  if [ ! -f "$DECISIONS_DIR/AGENTS.md" ]; then
    cat > "$DECISIONS_DIR/AGENTS.md" <<'PONYGO_EOF'
# AGENTS.md —— 决策记录区工作指引（自动加载）

> 进 `.agents/notes/` 子树即加载本文。规则正文在 `README.md`，这里只放每次必做的动作。

## 每次必做

1. **写新 ADR 前先检索**：按主题词/模块路径/关键符号 `grep -r` 扫活动树
   （proposed/implemented/rejected；archived 只读史不判）——命中则读全文、链入、
   判 supersession（程序见 write-adr 写前检索）。
2. **Supersession 不 deferred**：被取代的旧条同提交归档或链入；多阶段提案部分落地就拆条。
3. **读触发**：评审变更（change-review）、找简化/归档、治理审查、接手陌生模块时，
   先读相关 implemented 再动手（读触发规则见 README.md）。

## 禁区

- `archived/` 冻结：永不编辑、不作现行权威（细则见 `archived/AGENTS.md`）；
- 状态轴失真零容忍：未实施的不进 implemented，标题时态与目录一致（判据 1.8）。
PONYGO_EOF
  fi

  # notes/archived/AGENTS.md：归档冻结规则（自动加载）。缺失时生成与模板仓库一致版本。
  if [ ! -f "$DECISIONS_DIR/archived/AGENTS.md" ]; then
    cat > "$DECISIONS_DIR/archived/AGENTS.md" <<'PONYGO_EOF'
# AGENTS.md —— 归档区冻结规则（自动加载）

> 进 `.agents/notes/archived/` 子树即加载本文。

## 冻结即法律

1. **永不编辑**：归档文件保持归档时原貌，不改一字（ mechanical 豁免，判据 1.8 冻结豁免）。
2. **不作现行权威**：引用 archived 结论前，先确认没有更新的 implemented 取代它；
   拿归档条当"当前就该这么做"的依据是状态误读。
3. **引用方式**：链路径 + 注明"已归档（冻结快照）"，不复制正文。

## 归档动作（把一条决策移进来时，同一次变更内做完）

**归档 = `git mv` + `Status:` 保持 + `seal` 同提交**——三件事是一次变更，缺一件即欠账：

1. `git mv <lifecycle>/<class>/<file>.md archived/<class>/<file>.md`（保血缘，别用 cp/mv 抹掉重命名事实）；
2. `Status:` 保持原态（多为 `implemented`；写 `archived` 也合规）——正文一字不改；
3. `bash .meta/gates/archive-verify.sh seal` 追加封印（append-only，manifest 是归档件的唯一索引）；
4. 三件事同一提交。漏 seal 会被 A1（暂存区）与 A4（全树）以「未封印」拒绝，CI 不放行。

## 恢复流程

确需恢复某条归档决策 → 按 write-adr 新建一条 implemented（链入归档原文），
走正常评审；**禁止把文件移回 implemented/**（移动即改写历史）。
PONYGO_EOF
  fi

  # meta.yaml：仅 level / ai-surface / docs-tier 字段（其余由 git / 目录存在性派生，不冗余声明）
  if [ ! -f "$META_YAML" ]; then
    # P1-8（2026-11-11）：level 的语义统一为「**当前档位**」（与 maturity-ladder §6 停止线第 2 条
    # 同源）——它是"已经在跑的那一档"，不是未来目标；声明高于实际验到的档位时，status / audit
    # 结论行显式写「已声明 Lx，仅验证到 Ly」。
    printf '# ponygo 治理根状态文件（唯一真值源：level = 当前档位）\n# 版本由 git 派生；组件清单由 .meta/ + .agents/ 目录存在性充当；演进由 git + .agents/notes/ 的 ADR 充当。\n# 合法键：level / ai-surface / docs-tier（docs-tier: on|off 是文档分层的启用声明，目录存在不等于已激活，见 maturity-ladder §5 判据 2.5）。\n# level 的语义 = 当前档位（不是未来目标）：达到下一档前不新增超出该档位的机制。\n\nlevel: %s\n' "$lvl" > "$META_YAML"
  fi

  # 最小文档家播种（v2.0：文档治理前置到 L0/L1，判据 0.5/1.9）——家载体分工：
  #   AGENTS.md = agent 自动加载的治理规则（docs/AGENTS.md 是文档标准的家）
  #   README    = 人读契约（根 README + 各包 README），agent 不主动读不进上下文
  # 原则：不覆盖既有文件（init 常注入已有代码仓库），只在缺失时生成占位。
  mkdir -p docs
  if [ ! -f "docs/AGENTS.md" ]; then
    cat > "docs/AGENTS.md" <<'PONYGO_EOF'
# docs/AGENTS.md —— 文档标准（每个事实一个家）

> 本文是文档体系的**家索引**：tier 分类法、写作规则、slop checklist 的真相源。
> 文档治理规则的家载体是 **AGENTS.md**（agent 处理 docs/ 子树时自动并入上下文）；
> **README** 给人读（根 README + 各包 README 承载 config/semantics/limitations），
> agent 不主动读不进上下文——两者分工，不混用（原理：methodology §5.1，实证 dsh）。

## Tier 分类法（升 L2 时把"已激活"的家在此标出，并把下方「家」列填实）

| tier | Job（该承载） | 不承载 | 本项目家（待填 / 已激活标「✓」） |
|---|---|---|---|
| 根 AGENTS.md | 常载 standing orders（每次会话必载，1-3 行每条，链到 home） | 故事/示例/复述 | `AGENTS.md` ✓（sync 投影） |
| 文档标准 | tier 分类 / 写作规则 / slop checklist | 具体文档正文 | `docs/AGENTS.md` ✓（本文件） |
| 架构地图 | 有序地图：组合、核心模块、接缝、扩展点 | 类型细节/决策理由/状态标注 | 待填 |
| 决策记录 | 活动决策（当前态现在时） | 迁移计划/验收清单 | `.agents/notes/` ✓ |
| 包/模块契约 | 单模块配置/语义/限制/扩展点 | 逐行注释复述 | 各包 README（待补） |
| how-to | 带编号验证步的操作指引 | 设计理由（→ 决策记录） | 待填 |
| 事故复盘 | 事故年表、证据、因果链、预防 | 教学叙事 | 待填 |
| 用户文档 | 产品面向指南 | 贡献流程/决策史 | 待填 |

**放置速查**：bug→事故复盘；理由→决策记录；过程→how-to；契约→包 README；
standing orders→根 AGENTS.md + 理由链。

## 写作规则

- **当前状态，不写变更历史**：durable prose 禁 "previously/now/no longer"、禁 PR/提交/栈位；
  变更故事进 commit/PR/决策记录/postmortem；
- **规范编码前即读**：编码与文档规范在动手修改前即加载遵循（而非仅提交前自审）；
- **文档与代码同提交**：改行为/契约/配置的那次提交必须同步更新对应文档的家
  （dsh same-commit 规则）；纯机械/局部编辑豁免；
- 注释与 JSDoc 陈述**完整契约**（行为/失败/时序/归属/模态/例外/后果），删叙事/走查/复述。

## Slop checklist（审计清单）

- 同一条规则出现在多个家（grep 特色短语，留一个家链其余）；
- 叙述历史/战争故事（previously/now/no longer/renamed/PRs/commits）；
- 实现状态标注（"implemented!"/"future:"——状态会腐烂，布局与 manifest 携带它）；
- 手抄目录/JSDoc/测试包状态清单（源码或生成器是权威）；
- 段落墙、强调通胀（bold 到处都是 = 没有强调）。

## 词数预算（doc-sync 门，L2 选装）

超大文档（如 >1000 词）应拆到它的家或压缩；具体上限在 L2 doc-sync 门落地。
PONYGO_EOF
  fi

  # 根 README.md：人读层契约（不覆盖既有 README；缺失时生成占位 + 文档家索引链）
  if [ ! -f "README.md" ]; then
    cat > "README.md" <<'PONYGO_EOF'
# <项目名>

> 一句话定位（TODO：替换为项目的一句话描述）。

## 文档家（每个事实一个家）

- 文档标准 / tier 分类 / 写作规则：`docs/AGENTS.md`（agent 自动加载）
- 决策记录（ADR）：`.agents/notes/`
- 本 README：人读契约（config / semantics / limitations）

## 快速开始

（TODO：安装 / 用法 / 示例）
PONYGO_EOF
  fi

  # gates/README.md：缺失时生成与模板仓库 eol 归一后逐字节一致的全量版（内容源收敛为本 heredoc 常量）
  if [ ! -s "$META_DIR/gates/README.md" ] 2>/dev/null && [ -z "$(ls -A "$META_DIR/gates" 2>/dev/null)" ]; then
    cat > "$META_DIR/gates/README.md" <<'PONYGO_EOF'
# gates/ —— 门禁（把承诺转成非零退出命令）

**框架交付资产 A1/A2/A4/A6/A7/A8/A9 常驻；实例自有门禁从 L2 起按需添加。**
升到 L2 时放你的第一个实例门禁，并同步 meta.yaml 的 level 改为 2——框架资产不需要你手动放，
`ponygo init` 已经落盘（见下表）。

## 本仓已接线的门禁（ADR 门 + 归档封印门 + 零残留门，A1–A9）

「交付即接线」：`ponygo init` 幂等装配下列资产（`.meta` 已存在也装配，见 plan-freeze §6.2）；
repo 模板文件与 `ponygo` 内 heredoc 双写，EOL 归一后逐字节一致。

| 资产 | 路径 | 角色 | 退出语义 |
|---|---|---|---|
| A1 | `.meta/gates/adr-verify.sh` | 暂存区 ADR 格式门（无参=暂存 ADR；带参=指定路径）；A6 `check` 在**任何跳过分支之前**早期 probe（见下「A6 的时序」）；**A6 缺失 → fail-closed 拒绝**（A6 不可判定即不许提交，删一个文件不能把封印摘掉） | 0 放行 / 非零拒绝 |
| A2 | `.meta/gates/adr-verify.spec.sh` | A1 的负样本执行判据（非法→拒、合法→放行、TOCTOU→拒） | 0 = 自检通过 |
| A3 | `.githooks/pre-commit`（或既有钩子内追加块） | 本地层挂载点 | 转发 A1 的退出码 |
| A4 | `.meta/gates/ci-verify.sh` | forge 无关全树门（verify-note 整树 + A2 + A6/A7 + A8/A9，四段） | 0 放行 / 非零拒绝 |
| A5 | `.github/workflows/ponygo-governance.yml` | GitHub 薄适配器（checkout + A4 + 步骤 ②：`ponygo status`）；步骤 ② 覆盖 A4 看不见的判据面 2.1/2.4/2.5/2.6/1.2/1.9b/1.9c，实例无 CLI 时 `::warning::` + exit 0（如实声明未验证，**不是通过**）；等价形态是主 `ci.yml` 内 `governance` job 直接跑 A4——只有同 workflow 的 job 才能被聚合门 `needs` 消费 | 同 A4（步骤 ② 无 CLI 时不改退出码） |
| A6 | `.meta/gates/archive-verify.sh` | 归档 SHA-256 封印门：`check`（默认，只读）/ `seal`（追加封印，互斥 + 原子替换），零旗标 | 0 通过 / 1 拒绝 |
| A7 | `.meta/gates/archive-verify.spec.sh` | A6 的负样本执行判据（篡改/缺条目/孤儿/重复/非追加 → 必须拒；合法样本 → 放行） | 0 = 自检通过 |
| A8 | `.meta/gates/no-residue.sh` | 零残留门（删除/收窄后的符号检索验收）：读清单 `.meta/gates/no-residue.manifest`（每行 `<pattern><TAB><scope>`），`rg --no-ignore --fixed-strings --hidden` 按字面检索（无 `rg` 退化 `grep -rIlF`；两条路径**检索面同口径**：都不尊重 ignore 规则，含隐藏目录与被忽略文件）；**骨架不播种清单**——清单是**删除发生时**由人登记的判定项，**空清单不构成验证**（补一份空清单只是让门看起来在跑的仪式，判定不了任何东西）；缺清单/空清单 → 放行并打印跳过 | 0 放行（无命中 / 跳过）/ 1 命中、清单格式非法、未知参数 |
| A9 | `.meta/gates/no-residue.spec.sh` | A8 的负样本执行判据（命中→拒 / 无命中→放行 / 空清单→放行 / 未知参数→拒 / 特殊字符按字面） | 0 = 自检通过 |

**宇宙表只登记 A1/A2/A4/A6/A7/A8/A9**（不可变资产）：A3/A5 是实例可编辑文件（有人会追加自己的钩子逻辑、
改 CI 触发），塞进 `UPGRADE_UNIVERSE` 会让实例永久 drift 红。`scratch-hygiene.sh` 也不进宇宙表——它是
**本仓实例门**，不由 `init` 播种（见下节）。

### 实例卫生门 scratch-hygiene.sh（init 不播种，CI 单点接线见 `ci.yml` 的 governance 步）

常载命约 7「临时产物统一下沉」的机械看守，只拦三类可判违例（`.scratch/` 被 Git 跟踪 / 根 `.gitignore` 缺
`.scratch/` 声明 / 发布安装链引用 `.scratch`）；「平铺在源码旁」是 review 项，门不覆盖。接线 = **CI 单点**：
`ci.yml` 的 `governance` job 跑 `bash .meta/gates/scratch-hygiene.sh && bash .meta/gates/scratch-hygiene.spec.sh`；
本地 pre-commit 不跑它，秒级预算留给 A1。

### 承诺 → 非零退出命令

| 承诺（maturity-ladder §5） | 命令 | 命中判据 |
|---|---|---|
| 落了 ADR 就必须过机械格式门（暂存区） | `bash .meta/gates/adr-verify.sh` | 1.5–1.8 + 1.10（逐文件；1.9 只在整树模式判，带参模式不判） |
| 暂存字节 = 校验字节（不许"暂存后偷改"） | 同上（内建 R6 比对） | R6 TOCTOU |
| 重命名 ADR 不绕过门 | 同上（`--diff-filter=ACMR`） | R7 |
| 全树 ADR 格式常绿 | `bash .agents/skills/write-adr/verify-note.sh` | 1.1–1.9a + 1.10（1.9b/1.9c 不在本门面，见「1.9 的分工」） |
| 门自己会拒绝非法样本 | `bash .meta/gates/adr-verify.spec.sh` | A2 |
| 归档件冻结（改一字节即拒） | `bash .meta/gates/archive-verify.sh check`（无参等价） | A6（manifest ↔ `archived/**/*.md` 双向一致） |
| 归档必须显式封印 | `bash .meta/gates/archive-verify.sh seal` | A6（append-only 追加；新条目要求 `Status:` 首词 ∈ {`implemented`, `archived`}） |
| 封印门自己会拒绝非法样本 | `bash .meta/gates/archive-verify.spec.sh` | A7（篡改/缺条目/孤儿/重复/非追加） |
| 删除/收窄后无残留符号 | `bash .meta/gates/no-residue.sh` | A8（清单 pattern 零命中；缺/空清单放行） |
| 零残留门自己会拒绝非法样本 | `bash .meta/gates/no-residue.spec.sh` | A9（命中→拒 / 无命中→放行 / 空清单→放行 / 未知参数→拒） |
| 远端层全树兜底 | `bash .meta/gates/ci-verify.sh` | A4（= `verify-note.sh` 整树 + A2 + A6/A7 + A8/A9，四段） |
| 存量违例只豁免一次、不豁免增量 | `bash ponygo upgrade adopt`（写 `.meta/notes-baseline.json`，到期 ≤365 天） | 基线内违例被豁免；**基线外新增违例仍 exit 1**；过期后基线整体作废 |
| 植入版本可追溯（不判断、只分类） | `bash ponygo upgrade --check`（读 `.meta/.ponygo-seed`） | 漂移行尾标注 `[stale]`（实例仍是植入字节）/ `[modified]`（实例侧被改）；退出码语义不变 |

### 存量违例基线棘轮（U6）与植入版本基线（U8）

两条**实例侧**的机器态文件，均由命令独占写入、禁止手填：

- `.meta/notes-baseline.json`：`upgrade adopt` 写入的存量违例基线。fingerprint = `sha256(判据 \t 文件 \t
  规范化明细)`——同一文件同一判据**明细变了就是新违例**，冻结不等于给该判据开永久后门。基线到期日
  硬上限 365 天；过期后 `verify-note.sh` 把全部违例重新计入（`status`/`audit` 的摘要行会显示条数与到期日）。
  基线过滤长在判定真源 `verify-note.sh` 里，故 A1（暂存区门）与 A4（全树门）**字节零改动**即获得棘轮语义。
  **CLI 判据面也读它（B023）**：`ponygo status` / `audit` 的 `verify_ladder` 自己复刻了 1.1–1.9，
  早先不读基线 → ponylm 实机（48 条存量冻结、门禁面全绿）`status` 仍 `exit 1`，判据面与门禁面结论相反。
  现在 1.8 段按基线做**逐文件**豁免（条件：基线存在、`expires_at` 可解析且未过期；过期则按全量判定并打
  `ponygo: WARN 存量基线已过期（…）→ 判据 1.8 按全量判定；跑 'ponygo upgrade adopt' 重签`）。
  **粒度诚实条款**：CLI 面按 **(file, criterion)** 豁免，比真源的 **(criterion, file, 明细) 指纹**更粗——
  同一文件"换了一种 1.8 违例"在 CLI 摘要视图里会被一并豁免；真源（A1/A4 与 CI 全树门）仍按指纹拒绝，
  且 `status` 会打一行 `判据 1.8：N 条存量违例由存量基线覆盖（…）` 明示"这是被基线吃掉的，不是修好的"。
  CLI 面**不替代**真源：假绿的风险留给真源兜底，别把 `status` 的绿当作"存量债已清"。
- `.meta/.ponygo-seed`：`init`/`upgrade apply` 写入的「框架 commit + 十七骨架文件 sha256」。
  `upgrade --check` 用它把漂移分成 `stale`（实例仍是植入时字节）与 `modified`（实例侧被改）；
  缺失/损坏只降级为 `unknown` + WARN，**不改变退出码**（provenance 不是判定面，把它变成门会重演 upgrade cliff）。

### 归档时先 seal（A6 的写路径）

把一个决策移进 `.agents/notes/archived/` 之后、提交之前，跑一次
`bash .meta/gates/archive-verify.sh seal`：它只为**尚未登记**的归档件追加
`.agents/notes/archived/manifest.sha256` 行（`<64hex><空格><空格><仓库相对路径>`），
既有行一个字节都不改（内容层 append-only；写入是「临时文件 + 同目录原子替换」，中断也不会留半截行）。
忘了跑 → A1（暂存区，**在任何跳过分支之前**评估）与 A4（全树）都会以「未封印」拒绝，CI 不会放行。

**封印的边界（诚实条款）**：归档件改一个字节而 manifest 未同步 → `check` 报「哈希不符」；manifest 自身
的 append-only（既有行不被重写）由 `seal` 保证，`check` 另拒格式非法 / 重复 / 孤儿条目 / 归档区内任何
**符号链接**（含目录链接）与归档根自身是链接的情形。`git ls-tree` 显示 HEAD 里确有归档内容、而工作区
`.agents/notes/archived/` 整个消失 → 报「归档目录被删除」并拒绝（整块删归档必须显式裁决：确有裁决时用
`git commit --no-verify` 并同步删除 manifest；非 git 仓 / 新仓无此记录，仍按「无归档 → 放行」）。
但若有人**同时**改归档件与其 manifest 行，纯内容校验分辨不出来（没有 git 历史真值可对）——那道防线属
review 与 CI 的可追溯性，本门不冒充。
**seal 是唯一写路径**，pre-commit 只 `check`——钩子不在提交窗口里偷偷改工作区/暂存区。

### A6 的时序（为什么不是"末尾调 A6"）

A1 里 A6 是**早期 probe**，不是末尾收口：判定在任何 `skip` 分支之前完成（`archive_probe`），
输出与拒绝留在 ADR 段之后打印（`archive_finish`）。顺序语义没变（ADR 段在前、归档段在后），
变的是**判定时机**——把 A6 留到末尾会把"本次没有暂存 ADR"变成绕过封印的门（实测缺陷：
删除或移出归档件不产生暂存 ADR 变更，末尾调用的 A6 永远跑不到）。故：
`archive_probe` 先算出 A6 的 rc 与输出 → ADR 段照常判 → `archive_finish` 打印归档段并按 rc
fail-closed 收口。

**门缺失 → 拒绝（fail-closed）**：A6 不在场时 `archive_probe` 直接把 `ARCHIVE_RC=2` 并给出
点名 A6 的拒绝文案（补救：跑 `ponygo init` 补回）。理由：封印是"归档件字节未变"的证据，而
**删掉证据源本身**恰恰是最省力的绕过——旧实现"缺失则优雅回退"让 `rm .meta/gates/archive-verify.sh`
一句话就永久关掉了封印判定（实测：删 A6 后篡改归档件 A1 仍 exit 0）。

### 本地层与远端层：互补，**不等价**（B5 实测结论）

两层跑的不是同一套判据，**不得**用"本地绿"推断"CI 也绿"，反之亦然：

| | 本地层 `adr-verify.sh`（A3 → A1） | 远端层 `ci-verify.sh`（A4 → A5） |
|---|---|---|
| 输入面 | 暂存区**改动的 ADR 子集**（`--diff-filter=ACMR -- .agents/notes/*.md`） | `verify-note.sh` **整树**（`find .agents/notes -type f -name '*.md'`） |
| 判据范围 | 1.5–1.8 + 1.10（逐文件）+ R6 字节比对 + R7 覆盖面 | 1.1–1.9a + 1.10（整树；1.9a = 文档标准家 `docs/AGENTS.md` 存在）|
| 定位 | 提交**前**拦截"这次改动" | 全仓**兜底**，抓历史债与整树不变量 |
| 通过时能推什么 | 只说明"本次改动的 ADR 是合法的" | 只说明"整树此刻合法"，不校验暂存态 |

**具体例子（实测）**：仓库缺 `docs/AGENTS.md`（1.9a 违例），且这次提交没碰 `.agents/notes/`：
`bash .meta/gates/adr-verify.sh` → **exit 0**（无暂存 ADR 变更，直接跳过）；
`bash .meta/gates/ci-verify.sh` → **exit 1**（整树模式跑 1.9a 报缺文档家）。
所以两层是**互补**关系（本地=窄而快，CI=全而慢），不是同一结论的两份拷贝。

**判定真源唯一**：格式判据只存在于 `.agents/skills/write-adr/verify-note.sh`；
A1 只做它做不到的三件事——TOCTOU 字节比对、`ACMR` 覆盖面、非普通文件（symlink/gitlink）拒绝——
不在此目录复刻 1.1–1.10（复刻必然漂移，故 `ponygo gate adr` 子命令被否决）。
A4 不是"再实现一遍"，它只是**编排**：真源整树 + 本目录的负样本 spec。

### 1.9 的分工：A1/A4 绿 ≠ 1.9b PASS（诚实边界）

判据 1.9 在实现上分三段，看守面**不同**，不得混着推断：

| 子项 | 内容 | 谁判 |
|---|---|---|
| 1.9a | 文档标准家 `docs/AGENTS.md` 存在 | `verify-note.sh`（整树模式）→ 经 A1/A4；`ponygo status` 亦判 |
| 1.9b | 根 `AGENTS.md` 链到 `docs/AGENTS.md`（**仅当** `meta.yaml` 声明 `ai-surface: on`；否则 SKIPPED 不计入 PASS） | **由 CLI 的 `verify_ladder` 判**：`ponygo status` 与 `ponygo audit` 共用同一函数，**两者都会报 1.9 FAIL**（勿低估判定面） |
| 1.9c | 包/模块文档覆盖（`packages/` `crates/` `src/` 下每包有 `AGENTS.md`/`README.md`，或在 `.meta/docs-tier/exemptions` 豁免） | 同上（`verify_ladder`，status 与 audit 共用） |

原因：1.9b 要读 `meta.yaml` 开关、1.9c 要扫包目录，二者是**实例状态**而非单条 ADR 的格式。
所以：`bash .meta/gates/adr-verify.sh` 与 `bash .meta/gates/ci-verify.sh` 全绿，只证明
「ADR 格式与归档封印没问题」，**不证明 AI 常载入口完好**——要证 1.9b，跑 `ponygo status`
（或 `ponygo audit`，同一函数；两者的 fail 列表都会出现 1.9）。
机器面（`status --json` / `audit --json`）的 `coverage` 块**同源**且**默认保守**：只有
`verify_ladder` 真的判过 1.9b（`ai-surface: on`）才给 `verified:["1.1-1.9"]`；其余情形——
含 off/未声明/值非法，以及**骨架缺口等根本没跑 ladder 的提前退出分支**——一律给
`verified:["1.1-1.8"]` + `skipped:["1.9b"]`（未判定 = 未验证，不得宣称）。

### 挂载方式（非破坏性）

- `core.hooksPath` 未设 → 设为 `.githooks` 并**回读校验**；已设（含 husky 绝对路径）→ **一律不动**，
  直接对该目录下的 `pre-commit` 动手（改 hooksPath 会静默停用 husky v9 的 `.husky/_` 链）。
- `pre-commit` 不存在 → 新建 A3 并 `chmod +x`；
- 已接线（块逐字节合规）→ 什么都不做；存在但未接线**且可执行** → 把哨兵块**插在 shebang 首行之后**
  （无 shebang 时插在文件最前），既有字节的**顺序与内容零改动**、不动权限：

```bash
# >>> ponygo-gate: adr-verify v1 >>>
if [ -f "$(git rev-parse --show-toplevel)/.meta/gates/adr-verify.sh" ]; then
  bash "$(git rev-parse --show-toplevel)/.meta/gates/adr-verify.sh" || exit 1
fi
# <<< ponygo-gate: adr-verify v1 <<<
```

  为什么是"前置"而不是"末尾追加"：既有钩子常以 `exit 0` 结尾（或含 `exec 他脚本` / `trap 'exit 0' EXIT`），
  末尾追加的块**永不执行**，而 2.4 仍报"已接线" → 假绿。块位置在首个顶层 `exit`/`exec` 之后 = 视为未接线并迁移
  （删旧块 + 前置新块，一次原子替换）。写入一律「临时文件 + `chmod` + `mv -f` 原子替换」，禁止 `>>` 追加；
  发现 BEGIN 无对应 END 的半截块 → 整块重建（不得再 append）。
- 存在但**不可执行** → 不改权限（激活沉睡钩子属破坏性副作用），2.4 FAIL 并打印
  「`chmod +x <hook>`（init 不会替你激活沉睡钩子）或删除该文件后重跑 init」。
- 判据 2.4 的机器识别 = `hooksPath` 归一化目录内 `pre-commit`：①存在 ②可执行 ③哨兵块
  （BEGIN..END 区间）**逐字节等于**规范块（EOL 归一；含 marker 行
  `# ponygo-gate: adr-verify v1` 与非注释调用行） ④ `<root>/.meta/gates/adr-verify.sh` 存在。
  ①–④全真才 PASS——逐字节比较一举封死 `echo adr-verify.sh`、`|| true`、`if false; then … fi`、
  `: adr-verify.sh`、注释掉调用行等全部变体。
- 前置条件：git 会**静默忽略**不可执行的钩子——生成/前置后务必确认 `test -x`。

### A2 的负样本怎么读

`adr-verify.spec.sh` 在 `mktemp -d` 临时仓里造样本（`trap … EXIT` 清理，仓库只读）：
合法 ADR（带参/无参两路）→ 断言 A1 为 0；时态错位（`proposed` 带 `## Decision`）、
`implemented` 带提案时代标题、`implemented` 含中文提案时代标题（`## 验收`，以及**复合词**
`## 验收清单`——中文按前缀匹配，防"无空格复合标题"绕过）、`Status` 与目录不一致
→ 断言 A1 非零；`rejected` 缺一行理由（判据 1.7）→ 断言 A1 非零**且**文案含「缺一行理由」，
补上 `— <理由>` → 断言放行；`implemented` 缺 `## Decision`（判据 1.8）→ 断言 A1 非零**且**文案含
「缺 ## Decision」，补 `## Decision` → 断言放行；中文提案标题用例的拒绝文案须含「提案时代标题」；
符号链接 ADR（`ln -s`，index 模式 `120000`）→ 断言 A1 非零**且**文案指向"必须是普通文件"；
staged 后又在工作区改动（两个方向：暂存合法→工作区改、暂存非法→工作区改好但未 `git add`）
→ 断言 A1 非零**且**文案含「ADR 有未暂存改动，请先 git add」；
无暂存 ADR / 无 `.agents/notes` → 断言放行。
每个"必须被拒"的样本都配一个相邻的正向对照（补一行理由 / 补 `## Decision` → 放行），
证明判据不是"一律拒绝"——只有负样本的 spec 分不清"门会响"和"门坏了"。

**围栏感知（Wave-2 §D2）**：1.8/1.10 的标题判定只认**围栏外**的 `## 标题`——``` 围栏内的标题是示例文本，
不算在场；未闭合围栏 → 其后全部视为围栏内（fail-closed）。故"把 `## Decision` 塞进示例代码块"不再能骗过
A1/A2/A4，spec 用「围栏内 Decision / 围栏内 Alternatives / 未闭合围栏」三负样本 + 一条"围栏外真标题"正向对照看守。
**CJK 标点（Wave-2 §D1）**：1.7 的理由正文口径先剥分隔符、空白、ASCII 标点与中文标点（，。、；：！？「」
『』（）【】《》…～· 等），剩余 ≥2 字节才算理由——`Status: rejected — 。` 必拒。

`## Alternatives considered` 曾是 notes/README 的强制契约而判定真源 1.1–1.9 不判（覆盖缺口），
该 case 当时做成**探针**；**2026-10-29 起 1.10 落地为硬判据**，探针随之翻转为**硬断言**：
只有 `## Problem` + `## Decision` 的非法样本必须被拒，且文案须含判据号 `1.10`（补救可执行）。
本目录仍不私设第二真值（判据实现只在 verify-note.sh 一处）。执行判据只证明"门会响"，抽样无偏靠 review。

### A6/A7 的负样本怎么读

`archive-verify.spec.sh` 用 `mktemp -d` 造**独立**样本仓（只放被测门禁 + 归档目录，不需要 git；
`trap … EXIT` 清理，被检仓库只读），以自身所在目录寻址 A6（不看 `cwd`、不从 `PATH` 取同名脚本），
逐类断言 A6 会拒绝，并配一个合法样本断言"门不得一律拒绝"：

| 样本类 | 造法 | 期望 |
|---|---|---|
| 篡改 | 封印后改归档件一字节（长度不变） | `check` exit 1 |
| 缺条目 | 归档件存在但 manifest 无该条目 | `check` exit 1 |
| 孤儿 | manifest 条目指向已删除的归档件 | `check` exit 1 |
| 重复 | manifest 同一路径登记两行 | `check` exit 1 |
| 非追加 | 既有条目被改动后再 `seal` | `seal` exit 1 **且** manifest 零写入 |
| 合法样本 | 两件 `Status: implemented` 归档件 | `seal` 0 且 `check` 0 |

`PONYGO_IN_SPEC` 只是信息变量，**不是**本 spec 的跳过开关：被 `audit --run-specs` 或 CI 调用时
同样完整执行全套样本（跳过 = 未验证，不得计为通过）。

运行时机：`bash .meta/gates/ci-verify.sh`（CI/本地全树）、`ponygo audit --run-specs`（opt-in，
本 spec 会被**真跑**并断言 exit 0）、pre-commit 不跑它（秒级预算）。

若 `audit --run-specs` 存在**未被真正执行**的 spec（0 个 / 自报 SKIPPED（含部分）/ 递归护栏拦截），
`audit` 以 **exit 3（证据不足）** 结束，且结论行不得出现「机械判据全部 PASS」。
无有效内容（去掉空白行与 `#` 注释行后为空）的 spec 判 **FAIL**（exit 1，优先于 3）。

### A8/A9 的负样本怎么读

`no-residue.sh`（A8）是**零残留门**：读清单 `.meta/gates/no-residue.manifest`（每行 `<pattern><TAB><scope>`；
`#` 起注释、空行忽略；非空且无 TAB = 格式非法 → exit 1），用 `rg --fixed-strings --no-messages -l` 在 scope
内按**字面**（不解释正则）检索——任一 pattern 命中 → 列出命中并 exit 1。缺清单 / 清单为空（去掉空白与注释行
后为空）→ exit 0 并打印「跳过」：没有删除面就没有残留面，不制造一道永远空转的门。参数只认 `--help` 与一个
可选清单路径，其余（未知 / 多余参数）→ exit 1。**运行时不承诺 `rg` 存在**（本框架只承诺 bash）：无 `rg` 时
退化为 `grep -rIlF`（同样字面匹配）并在 stderr 声明退化，不假装有 `rg` 的精确度。它服务的承诺是常载命约 3
「删代码前先搜消费者」的**收尾验收**：删除那次提交把被删符号写进清单，门证明"同一组检索词在生产树里零残留"。

`no-residue.spec.sh`（A9）在 `mktemp -d` 临时目录造夹具仓，逐类断言：命中 → 拒（并列命中）；
无命中 → 放行；空清单 / 缺清单 → 放行；未知参数 → 拒；pattern 含 `.` / `*` 等特殊字符 → **按字面**匹配
（当正则解释就会误报或漏报）。与 A2/A7 同规格：**执行判据**，由 A4 第 4 段与 `ponygo audit --run-specs` 真跑。

**A4 的四段**：① `verify-note.sh` 整树（1.1–1.11）→ ② A2 负样本 → ③ A6 `check` + A7 负样本 →
④ A8 零残留 + A9 负样本。第 ④ 段在文件缺失时打印提示但不失败（尚未分发 A8/A9 的旧实例不因此恒红），
存在即执行并按退出码判；未知参数一律 exit 1（fail-closed，不猜意图）。

> 诚实标注（P6）：门只能证明"清单里登记的那些 pattern 不再命中"，证明不了"清单本身完整"——
> 该把哪些删除面写进清单是 review/评审时的判断，不是门能替的部分。

## 门禁分层的三个时间经济层（P7，dsh 实证）

| 层 | 触发时机 | 时间预算 | 该抓什么（示例） |
|---|---|---|---|
| 本地层 | pre-commit | 秒级 | 格式（fmt --check）、空白、快速 lint 子集、暂存内容检查 |
| 中继层 | pre-push | 10 秒级 | typecheck、全量 lint——推送前的次级过滤 |
| 远端层 | CI | 分钟级 | 全仓质量矩阵、构建、测试、聚合门（防 skipped 计为通过） |

**核心原则**：每层只抓该层性价比最高的缺陷；本地窄、CI 全，两层跑同样检查 = 白付延迟（P7）。
分层是「值不值」的价值判断（P6）——小项目只上 CI 也合法，别为分层而分层。

**中继层 pre-push 是可选动作，框架不生成该 hook、也不设开关**：想让推送前再挡一道，
可在自己的 `.githooks/pre-push` 里加一行（按需自加，不装配就没有）：

```bash
bash .meta/gates/ci-verify.sh
```

> 可靠性 review 程序（掩盖式修法：加超时/加重试/全串行/吞错/弱断言/加 sleep 均不算根因修复）见 methodology §4.7——**本行非门禁、无执行语义**，checklist 2.A–2.C 判据链到该节，不链本行。

## 每个门禁的落地形态

- 脚本放本目录（`<name>.sh` 或等价），必须**非零退出 = 拒绝**语义；
- 配一个负样本 spec（`*.spec.*`，构造非法样例证明门会拒绝）；
- 挂载：`git config core.hooksPath .githooks` + 在 .githooks/ 放 pre-commit / pre-push；
- 每门一条"承诺 → 命令"的对应（凡机械可查的承诺必配命令，P2）。

## 逃生口留痕（bypass ledger，**非门禁**）

门禁的逃生口（`env-skip` / 跳过开关 / `--no-verify` 之外的显式放行口）**放行前必须追加一行留痕**。
这一节只钉死**路径与格式**，不做成门：理由成不成立属语义判断（P6），门只能看到"有没有字"，
看不到"该不该放"——把留痕做成硬门只会逼人绕开留痕本身（删日志比讲道理省事）。

**路径**：`<git-common-dir>/ponygo-gate/bypass.log`

- 用 `git rev-parse --git-common-dir` 解析（worktree / submodule 下与仓库根不同）；
  返回相对路径时相对仓库根（`git rev-parse --show-toplevel`）拼接；
- 非 git 仓 = 不存在；目录需自行 `mkdir -p`（本框架不代建，也不播种空文件——
  空文件与"没有留痕"是同一件事，多一个空壳只会让人以为"机制在跑"）。

**格式**：JSONL，**一行一个 JSON 对象 = 一次放行事件**，追加-only（不得改写/删除既有行）：

```json
{"ts":"2026-11-17T21:05:00+0800","gate":"git-flow-gate","why":"热修复直推 master","commit":"abc1234","owner":"dm"}
```

| 键 | 必填 | 语义 |
|---|---|---|
| `ts` | ✅ | 事件时间（ISO8601 或 epoch 秒） |
| `gate` | ✅ | 逃生口所属门名（如 `git-flow-gate` / `drift-strict`） |
| `why` | ✅ | 非空理由（为什么这次值得绕过） |
| `commit` | — | 被放行的提交 sha |
| `owner` | — | 写者标识（人/会话） |

**多出的键不算错**（向前兼容）；缺任一必填键 = 该行格式不合法。

**可见性**：`ponygo audit` 的人读面在判据明细之后、结论行之前打印一行（`audit --json` / `status --json`
的字段词表**零改动**，JSON 消费者看不到该行）：

```
逃生口留痕：2 条（最近 2026-11-17T21:05:00+0800 git-flow-gate：热修复直推 master）
逃生口留痕：3 条，其中 1 条格式不合法（按 gates/README 的格式修复：ts/gate/why 三键必填）
```

行不改变任何退出码：留痕是**观察项**，不是判据。核对口径是**形状判据**（该行含非空 `ts`/`gate`/`why`），
不追求完整 JSON 解析——理由质量靠 review。

## 负样本 spec 的两种形态（判据 2.3）

| 形态 | 判据强度 | 写法 |
|---|---|---|
| `*.spec.sh` | **执行判据**——由 `ponygo audit --run-specs`（opt-in）执行，exit 0 = 自检通过 | 自造非法样本 → 断言门非零拒绝；自造合法样本 → 断言门放行；全过才 exit 0 |
| `*.spec.md` 等其它后缀 | 形状判据（存在性，靠 review） | 只作说明/占位；机器不执行，**不得冒充真判据** |

**为什么执行是 opt-in**：`status` / `audit` 的默认语义是"判定优先只读"——不执行仓库里的脚本
（对陌生遗留仓库执行脚本 = 任意代码执行）。执行判据由显式开关承担，或在 CI / pre-push 层直接跑
（那两层本来就允许执行代码）：

```bash
ponygo audit --run-specs          # 跑 gates/*.spec.sh，断言各自 exit 0
bash .meta/gates/<name>.spec.sh   # CI / pre-push 层的等价写法
```

### 2.3 门与负样本配对（实例门）

- 每个实例门（`*.sh` / `*.ps1`）必须有**同 Stem、同语言后缀**的负样本 spec：
  `foo.sh ↔ foo.spec.sh`、`foo.ps1 ↔ foo.spec.ps1`；空文件不算配对。
- `ci-verify.sh` 是唯一编排器豁免；框架内置 A1/A2/A6/A7 不冒充实例门计分。
- 默认只读 `audit` 即核对配对，缺口以 `gate_spec_missing` 非零；`--run-specs` 仍只执行
  `*.spec.sh`，`.ps1` 只作结构配对，其执行语义由对应平台 CI 或 review 承担。

`*.spec.sh` 契约（违反即执行判据失败）：

- **自报运行时计数 `##SPEC`**（U4/W3b，灰度）：成功路径的**最后一行**打印
  `##SPEC asserts=<PASS+FAIL> rejects=<期望被拒断言数>`。
  - `rejects` 必须**逐断言累加**（在每条"期望门拒绝/期望非零退出"的断言旁
    `REJECTS=$((REJECTS+1))`），**禁止手写常数**——常数迟早与真实断言数脱钩，那时"运行时契约"
    就退化成又一个静态扫描；
  - `rejects>=1` 是硬要求：`rejects=0` 等于 spec 自报"我没有拒绝断言" → `--run-specs` **立即判 FAIL**
    （`[bad] … 自报 rejects=0：没有拒绝断言`）；
  - **legacy 灰度**：不打印 `##SPEC` 的既有 spec 本轮只打 `[warn] … 未提供 ##SPEC 运行时计数
    （legacy；本轮 WARN，v3 起判 FAIL）`，**不改退出码**；v3 起 legacy 转 FAIL；
  - 为什么静态扫描不够：2.3 的形状判据只能看"文本里有没有 `exit 1` 字样"，
    `if false; then exit 1; fi`、注释掉调用行、把拒绝断言塞进不可达分支都能骗过它；而 spec 自己
    exit 0 又会把门洗成绿的。运行时自报的 `rejects` 是**执行中真的走到过**的拒绝断言条数。
- **自包含**：从自身路径解析仓库根（`ROOT=$(cd "$(dirname "$0")/../.." && pwd)`），不依赖调用者 cwd；
- **只读仓库**：样本一律建在 `mktemp -d` 临时目录、退出时清理；不得改动仓库文件；
- **秒级**：有 `timeout` 时施加**分档软超时 + KILL 兜底 5s**（KILL 窗口恒 5s，不随预算/平台变）：
  **平台真值只在 `ponygo` 一处**（`PONYGO_SPEC_TIMEOUT` 优先，未设时 Windows 180 / 其他 90；值域 1..86400），
  并在结论区打印 `spec 预算=<N>s（来源：…）`；同一派生值经 `PONYGO_GATE_SPEC_TIMEOUT` **下传**给
  spec 的自包裹上限（`GT=${PONYGO_GATE_SPEC_TIMEOUT:-90}`，**spec 内零平台判定**；非法/越界（1..86400）→ `exit 2`；
  默认 90s 的理由：Windows Git Bash 的进程启动开销使 A2 这类含数十条 git 断言的自检超过 30s——内建 spec
  在"未设 env"的直接调用（测试/人工）下不得被自身默认值误杀；决策见
  `.agents/notes/implemented/testing/2026-11-18-spec-default-timeout.md`）；
  调用侧判定护栏不可用时置 `PONYGO_SPEC_NO_GUARD=1`，spec 也不自包裹（端到端如实降级，不假红）；
  无视 TERM 的挂死 spec 会被强杀，不会拖死体检；
- **exit 0 = 自检通过**（"门确实会拒绝非法样本"）；非零 → 报 FAIL 并回显该 spec 输出尾部；
- **防递归**：嵌套由调起方判定——`ponygo audit` 在 `PONYGO_AUDIT_SPEC_DEPTH ≥ 1` 时拒绝再跑 spec
  （该层不执行任何 spec，按 `SKIPPED` 处理并 **exit 3**）；第一层 spec **必须真跑**。
  spec 内若仍见 `PONYGO_IN_SPEC=1`，那是旧版 `audit` 的遗留标记，**不再**表示"可跳过"；
  自检脚本保留该判断只作向后兼容，不得据此把"未验证"当"通过"。

> 诚实标注（P6）：执行判据只证明"脚本自检通过"，证明不了"脚本真的构造了非法样本"——后者靠 review；
> 非 `.sh` 后缀的 spec 连执行都没有，只是形状判据。"放个空 spec 文件"过得了存在性，证明不了任何拒绝语义。

## 提醒档（v2.1，非门禁）：doc-freshness WARN 片段

新鲜度/对应性是语义判断，做不成 FAIL 门禁（P6）——但可以进 pre-commit 做**启发式提醒**
（只 echo，不改退出码）。把下面这段追加到你的 pre-commit 末尾（栈无关示例，`.rs`
换成你栈的源码后缀；ponyllm 实例已验证）：

```bash
# [doc-freshness WARN] 暂存区改了源码却没带非-notes 文档更新时提醒。
# 计数排除 `.agents/notes/`——ADR 不算"文档更新"，否则"代码+ADR、无用户文档"永远静默
# （实证：ponyllm 8f37827 类提交）。纯重构/内部改动误报可忽略；噪声过大按 L2 退场 disable。
staged_src=$(git diff --cached --name-only --diff-filter=ACM 2>/dev/null | grep -E '\.(rs|ts|py|go)$' || true)
staged_doc=$(git diff --cached --name-only --diff-filter=ACM 2>/dev/null | grep -E '(\.md$|AGENTS\.md$)' | grep -v '^\.agents/notes/' || true)
if [ -n "$staged_src" ] && [ -z "$staged_doc" ]; then
  echo "=== [doc-freshness WARN] 暂存区有源码变更但无（非-notes）文档更新 ===" >&2
  echo "  改了用户可见行为/契约请同步对应文档的家（same-commit）；纯重构忽略。" >&2
fi
```
PONYGO_EOF
  fi

  # skills/README.md：缺失时生成与模板仓库 eol 归一后逐字节一致的全量版（内容源收敛为本 heredoc 常量）
  if [ ! -f "$SKILLS_DIR/README.md" ]; then
    cat > "$SKILLS_DIR/README.md" <<'PONYGO_EOF'
# skills/ —— 流程资产（高频 + 高判断力流程的可复用技能）

这是治理根的**重复程序库**：一个流程当第**三次**重复出现（Rule of three，三次法则），
就把它从"口传 / 现写"资产化为这里的一篇 `SKILL.md`；当技能失去真实消费者（对应流程
不再发生），删掉它——删除是一次决策，需录 `.agents/notes/`。

**为什么首版只有 write-adr、governance-review 与 change-review**：流程资产化是 L3 的产物，依赖
"已经有重复发生的流程"这一事实；首版不预置通用技能（空技能是被永久引用的死重）。
三个框架交付技能各有豁免理由：
- `write-adr/`：写决策记录是 L1 判据强制的高频流程，消费者由框架自身创造，
  自动路由成立（Rule of three 天然满足）；
- `governance-review/`：治理审查是重型 review 流程，**用户点名调用**而非自动路由
  （`disable-model-invocation: true`，dsh-translate-docs 范式）——不满足 Rule of three，
  但它是框架对"用户随时想做治理体检"这一刚需的入口封装。
- `change-review/`：评审变更是否符合已记录决策，是框架判据的执行时刻；读旧 ADR 是
  每次评审的固定动作，消费者由框架自身创造（Rule of three 豁免同 write-adr）。
三者都是**框架交付物，不计入** L3"实例已长出流程资产"的证据——L3 仍要求你的项目
按 Rule of three 自己长出第一个 skill。

---

## 三层归属：基线 / 模板库 / 实例自有

`.agents/skills/` 下只有一类技能会出现在"已安装"语义里，但技能资产的**来源**有三种，判定口径不同：

| 层 | 位置 | 所有者 | 计入 L3 证据 | 来源 |
|---|---|---|---|---|
| **基线** | `.agents/skills/{write-adr,change-review,governance-review}/` | 实例可改，模板逐字节锁 | 否 | `ponygo init` 必播 |
| **模板库** | `.meta/skills-library/pg-*/` | 仅模板 | 否 | `ponygo init` 播种，**不自动安装** |
| **实例自有** | 其余 `.agents/skills/*/` | 实例 | **是** | 项目按 Rule of three 自己长 |

库技能名统一带 `pg-` 前缀（本项目命名空间）；基线名不带前缀（既有契约引用遍布 gates/tests/docs，
改名是破坏性变更且无收益）。

### 安装与三态（库 → 项目）

```bash
bash .meta/skills-library/install.sh list                    # 每个技能一行：已装/未装 + 三态
bash .meta/skills-library/install.sh install pg-doc-hygiene  # 复制到 .agents/skills/，已存在则拒绝
bash .meta/skills-library/install.sh check                   # ok / stale / modified
```

- `install` 成功后写 `.agents/skills/<name>/.ponygo-installed`（`library_sha256` + `installed_at`），
  该标记同时是问③ 的**排除依据**——库安装的技能不计入"实例自有"；
- `stale` = 库已更新；`modified` = 本地改过（**永不覆盖**，本地校准样例是正当改造）；
- 只读 `check` 不写盘；无 `uninstall`：删除技能是一次决策，走 `.agents/notes/` 记录 + 手删。

### 何时装哪个

`ponygo audit` 在 `能力缺口建议（advisory）` 段按 `.meta/skills-library/catalog.tsv` 的证据规则
给出候选与安装命令——证据可机械求值（笔记类别计数、归档封印数、文档规模、Web/测试/发布面），
**是否真的到阈值、值不值得装，靠 review**；该段不计分、不改退出码，不装也不失败。

> **「原理」引用的出处**：本文及实例骨架中的 methodology 引用，均指向 ponygo 框架仓库的
> `docs/methodology.md`：<https://github.com/lanhui100/ponygo/blob/main/docs/methodology.md>。
> 原理层唯一真相源在框架仓库，实例不复制——复制即漂移。

---

## SKILL.md 五要素契约

每篇技能一个目录 `<skill-name>/SKILL.md`，由五要素构成（原理：methodology §3.1）：

| # | 要素 | 要求 |
|---|---|---|
| 1 | **触发式 description** | 写"**何时用**"（路由条件），必须内联在文件头部——技能路由发生在"只有摘要可见"的懒加载时刻，触发条件藏在正文等于没有 |
| 2 | **真相源清单** | 开工前先读什么（AGENTS.md 常载命约、相关契约文件），逐个列出路径 |
| 3 | **程序步骤** | 机械部分写成可复制命令，语义判断显式标注"靠 review"，不装假自动化 |
| 4 | **校准样例** | 正反例**成对**；样例间的差异维度 = 判断的真实依据，判定线用具体事实锚定、不用形容词（"533 词归档、248 词保留"式的样例，堵死按字数分类的捷径） |
| 5 | **验证 + 报告格式** | 完成后跑什么命令自证，输出什么格式给消费者 |

```markdown
---
name: my-skill
description: 何时用：<用变更本身的可见特征写触发条件，内联、自足>
disable-model-invocation: <可选。true = 只许用户点名，禁模型自主路由>
---

## 真相源
- <路径>…

## 步骤
1. <机械步骤写成命令>

## 校准样例
- 正例：<事实> → <判定>
- 反例：<事实> → <判定>

## 验证与报告
- 跑 `<命令>`；输出：<格式>
```

## 五条纪律（源自 dsh 实证，methodology §3.3）

**本节仅约束本提交之后新增/改写，既有三技能豁免；改写指工具定义/提示节/步骤/样例/验证语义任一变更，纯 typo/格式除外（typo 与语义微调的边界靠 review）；既有三技能未来语义改写亦触发。**

1. **调用权限分层**：重型 / 危险 / 高成本流程标 `disable-model-invocation: true`——
   只许用户点名，防模型误路由（范式：dsh-translate-docs）。
2. **输入契约**：缺 scope 就停下报告，不推断、不采访。
3. **证据面匹配**：技能里的验证步骤按改动表面选**最小充分证据**（行为→聚焦测试、
   文档→同步检查、真实依赖→端到端），不全量重跑。
4. **工具定义卫生**：模型可见的工具定义改动（名/描述/参数/系统提示节）遵循最小上下文优先；
   延迟加载资源全部可检索；关键约束（权限/破坏性/必备校验）前置到动作前；
   输出有界（给标识或路径而非全文倾倒）；每事实只说一次；
   有条件者记录（模型名 + 提示版本 + 输入 token 数），无条件者诚实标注未测。
5. **简化勘探证据链**：删除或收窄类提案给出证据链四件套（owner、producer/consumer 路径、
   消失/保留清单、最强反方）；符号零命中不等于可删；历史案例只作提问清单；计数不选优。

## 壳与逻辑体分离

技能逻辑体只写一份；为不同 AI 工具包不同的"壳"（见 `.meta/constitution/constitution.md`
AI 适配节），壳引用同一逻辑体，不复制逻辑——复制即漂移。
PONYGO_EOF
  fi

  # skills/write-adr/SKILL.md：框架交付的唯一预置技能（Rule of three 唯一例外——
  # 写决策记录是 L1 判据强制的高频流程，消费者由框架自身创造；见 revisions/accepted/
  # 2026-08-31-preset-write-adr-skill.md）。缺失时生成与模板仓库逐字节一致的全量版。
  if [ ! -f "$SKILLS_DIR/write-adr/SKILL.md" ]; then
    mkdir -p "$SKILLS_DIR/write-adr"
    cat > "$SKILLS_DIR/write-adr/SKILL.md" <<'PONYGO_EOF'
---
name: write-adr
description: 何时用：出现任何非平凡变更（行为变更 / 架构 / 跨文件或跨包契约 / 流程与工具链 / 测试策略 / 磁盘-线-配置格式 / 维护者可能再访的决定，命中任一）需要落决策记录时；或把记录迁移状态（proposed → implemented / rejected / archived）时。纯机械或局部编辑豁免。
---

# write-adr —— 把一次非平凡决策落成 .agents/notes/ 记录

## 真相源

- `.agents/notes/README.md` —— 路径规范、格式契约、触发规则（唯一真源，冲突时以它为准）
- `.meta/constitution/constitution.md` —— 常载命约第 1 条（决策必须入册且带 Alternatives）
- ponygo 框架仓库 `maturity-ladder.md` §5 —— L1 判据（status 机械校验的逐项定义）：<https://github.com/lanhui100/ponygo/blob/main/maturity-ladder.md>

## 非平凡判定边界（谁判、锁什么、不锁什么）

**判定权在模型，框架只锁"落了 ADR 之后的格式门"。** 框架不设行数/文件数/正则阈值来替你判
"这次改动重不重要"——阈值只会被绕过（拆小提交、改注释骗 grep），而误判成本不对称：多记一段
只是一段文字，漏记则是决策史永久缺口。所以：**判定是模型在动手前的一次判断，不是门禁的输入**。

| 判为**非平凡**（须写 ADR） | 为什么 |
|---|---|
| 破坏公共契约（改退出码语义、改 CLI 旗标、改函数/接口签名、改配置文件格式） | 下游全部消费者失配 |
| 换核心依赖 / 换运行时 / 换语言或引入新工具链 | 换的是长期维护面 |
| 改数据模型或协议（schema、序列化格式、线协议、迁移脚本） | 事后回滚成本高 |
| 改架构分层与并发模型（模块边界、单文件↔多文件、串行↔并行、锁策略） | 影响所有后续改动的地基 |
| 改门禁与发布语义（加/删门禁、改判据、改 release 与校验和链路） | 门禁是承诺的可验形态，改它即改契约 |

| 判为**平凡**（豁免，不写） | 为什么 |
|---|---|
| 纯格式（缩进、空行、排序、formatter 输出） | 无语义变更 |
| 纯文案（错别字、注释措辞、README 措辞不改规则） | 不改变承诺 |
| 纯重命名（局部符号/文件，无外部可见契约变化） | 等价变换 |
| 依赖 lock 更新（版本浮动的机械同步，不换核心依赖） | 噪声，重复记录会淹没真决策 |
| 生成物（构建产物、快照、自动生成的索引） | 可再生产 |

**灰区处理**：介于两者之间（"这算改契约吗？"）→ 写；写不出 `## Alternatives considered` 说明
根本没做决策，那才是唯一该重估的信号（缺备选 = 没权衡，见 `.agents/notes/README.md` 格式契约）。

**框架侧的锁在哪里**：只锁落盘之后——ADR 一旦进了暂存区，`.meta/gates/adr-verify.sh` 会先做
「暂存字节 = 工作区字节」比对（防"暂存后偷改"，R6），再交给 `.agents/skills/write-adr/verify-note.sh`
判 1.5–1.8 的机械影子；重命名（`git mv`）同样在覆盖面内（`--diff-filter=ACMR`）。
也就是说：**漏写 ADR 门禁抓不到（那是判断问题），写坏的 ADR 门禁一定抓得到（那是格式问题）**——
机制不做自己做不到的事，也不假装做了。

## 步骤

1. **判触发**：对照 description 的枚举，命中任一即写。拿不准 → 写（多记成本一段文字，漏记成本永久丢失）。
   **时序**：决策记录必须**先于对应代码变更、或与代码变更同一提交**——先 ADR 后代码；
   事后补记是债务，不是常态（时序本身是语义判断、靠 review，用 `git log` 对照 ADR 提交与代码提交校准）。
2. **写前检索**（必做，不是提示）：落笔前先查旧 ADR 是否覆盖同一决策——
   用主题词、模块路径、关键符号 `grep -r` 扫 `.agents/notes/` 活动树
   （proposed/implemented/rejected；archived 只读史不判），按下面判定表处理：

   | 检索结果 | 动作 |
   |---|---|
   | 无命中 | 直接写（本条即首案） |
   | 命中相关旧条 | 读全文；新 note 正文链入旧条路径；旧条若被部分取代，链回新条 |
   | 命中被取代的旧条 | 走 supersession：旧 implemented 条移入 archived/（冻结，原貌不动），或链入说明被哪条取代；**同一提交处理，不 deferred** |
   | 多阶段提案部分落地 | 落地部分拆条记 implemented，未落地部分留在 proposed（勿让 proposed 整条失准） |
3. **选 lifecycle**：`proposed/`（未实现）或 `implemented/`（随本次变更落地）。
4. **选 class**：`feature`（新能力）/ `bug-fix`（修缺陷）/ `simplification`（减复杂度）/ `architecture`（交付源码的结构）/ `process`（代码周围的工具与流程）/ `testing`（测试策略）。都不够 → 考虑在 `notes/classes.local` 登记领域扩展（扩展即一次治理决策，须评审）。
5. **建文件**：`.agents/notes/{lifecycle}/{class}/$(date +%F)-<topic-title>.md`，topic 用 kebab-case。
6. **头部**：第一行 `# Agent Note: <title>`，空行，`Status: <与所在目录一致>`。`rejected` 必须带一行理由：`Status: rejected — <为何否决>`（分隔符 `—` / `-` / `:` 任一，且**剥掉分隔符、空白、ASCII 与中文标点**后正文 ≥2 字节；判据 1.7 机械校验：`Status: rejected — 。` 这种「标点充理由」同样 FAIL；`*.zh.md` 豁免）。
7. **正文**：`## Problem` 开头（先写动机，脱离方案也成立），随后**按 lifecycle 选骨架**（判据 1.8 机械校验标题是否与 lifecycle 匹配，选错即 FAIL：`implemented/` 缺 `## Decision` 即 FAIL，含提案时代标题——英文 `## Proposal`/`## Plan`/`## Migration plan`/`## Acceptance criteria` 或中文 `## 提案`/`## 计划`/`## 迁移计划`/`## 验收标准`/`## 验收`/`## 风险`/`## 待办`——同样 FAIL；判据 1.10 机械校验 `## Alternatives considered` 必须在场；删除/收窄类决策另受判据 1.11 约束：`implemented/simplification/` 须含围栏外 `## Reintroduction conditions`，若含 `## Removed surface` 还须有一行检索收据（`rg` / `grep` / `git grep`））。**围栏感知**：``` 围栏内的 `## 标题` 是示例文本，不算在场（未闭合围栏 → 其后全部视为围栏内）；要证明「真有这一节」，标题写在围栏外：

   | lifecycle | 骨架 |
   |---|---|
   | `proposed/` | `## Proposal`（将来时）→ `## Alternatives considered` → `## Acceptance criteria` → `## Risks` |
   | `implemented/` | `## Decision`（现在时，必须在场）→ `## Alternatives considered`（必填）→ `## Consequences`（可选） |
   | `rejected/` | 提案原文冻结（保留 `## Proposal`），verdict 只写 `Status:` 行（含一行理由） |
   | `archived/` | 冻结豁免：保持归档时原貌，一字不改（走第 8 步的归档动作） |
8. **迁移/归档状态 = 四件事**，同一次变更内完成：
   ① 移动文件到目标 lifecycle（`git mv`；落 `archived/` 时同样用 `git mv` 保血缘）；
   ② 改 `Status:` 行（`archived/` 下保持原态 `implemented` 或写 `archived`，两种都合规）；
   ③ 把提案时代标题改写为现在时（proposed → implemented 时；`## Proposal` → `## Decision`，
   `## Acceptance criteria`/`## Risks` 折叠进 `## Consequences`）；
   ④ **归档时追加封印**：`bash .meta/gates/archive-verify.sh seal`（append-only，只为**尚未登记**
   的归档件追加 manifest 行；manifest 是归档件的唯一索引）。漏 ④ → 本地层 A1（暂存区）与远端层 A4（全树）
   都以「未封印」拒绝提交，CI 不放行。正文**一字不改**（冻结即法律）。

## 校准样例

- 正例（该写）：把某命令的退出码语义从 0 改为 1 → 行为变更，写 `implemented/feature/…`。
- 正例（该写）：评审后否决"用 yaml 多字段记版本" → 写 `rejected/process/…`，Status 行带一行理由。
- 正例（该写）：引入 lefthook 管理本地钩子 → 流程与工具链变更，写 `implemented/process/…`。
- 反例（豁免）：改 README 错别字、调整测试断言文案 → 纯机械/局部编辑，不写。
- 反例（豁免）：格式化重排、重命名局部变量 → 无行为/契约/结构/流程变化，不写。
- 边界（靠 review）：重构归哪个 class？判别器是"可观察行为是否改变"——改变 → feature/bug-fix；只为减复杂度 → simplification（`refactor` 刻意缺席，与之重叠）。
- 反例（时态错位，判据 1.8）：proposed/ 下用现在时 `## Decision` → 未批准的提案伪装成已落地的决定；proposed 必须用 `## Proposal`，迁移到 implemented 时再改写为现在时。
- 反例（标点充理由，判据 1.7）：`Status: rejected — 。`（理由只有一个中文句号）→ 剥掉标点后正文为 0 字节，FAIL（`1.7 <path>：rejected 缺一行理由`）；正确写法是写出**为什么**否决（如「与 X 冲突」「成本高于收益」）。
- 反例（围栏内标题，判据 1.8/1.10）：把 `## Decision` 放进 ```` ```text ```` 示例块 → 围栏内标题不算在场，仍报「缺 ## Decision」；示例代码块里的标题只是**样例**，不是本文档的节。
- 反例（围栏吞标题，判据 1.8/1.10）：prose 里想引用三反引号时，别让它出现在行首（含缩进行首）——会被当成围栏开启；改为行内引用或加前缀字符。
- 反例（删除无回程票，判据 1.11）：`implemented/simplification/…` 只写"删了什么、为什么删"、不给 `## Reintroduction conditions` → 被删能力永久失去复活支点；补法是把"什么条件下接回来"写成可判定的条件（"若出现外部消费者 X 或性能回归 Y"），而不是"以后有需要再说"。含 `## Removed surface` 时还要贴一行 `rg --fixed-strings '<符号>' <scope>` 的收据，"没人用"才有证据。
- 反例（缺备选节，判据 1.10，硬判据）：只写 `## Problem` + `## Decision` 就收尾、整条没有 `## Alternatives considered` → 决策史只剩结论没有权衡，读者无法判断"为什么不选另一条"，ADR 退化成事后记录；`verify-note.sh` 直接 FAIL（`1.10 <path>：缺 ## Alternatives considered`）。补法：把当时真正比较过的 2–3 个备选各写一行 + 各自落选理由（"没考虑过备选"本身不是备选——说明该决定还不该落条）。
- 反例（混合 ADR）：把"治理已采纳"（implemented/process）与"架构尚在设计中、零代码"（proposed/architecture）写进同一条 implemented note → 状态轴失真（未实施伪装成已落地）+ class 污染；**多类拆条**（notes/README 触发规则）：已落地的记 implemented，未实施的记 proposed。
- 反例（文不对题，判据管不到、靠 review）：TUI 定价表单功能（11 个 `.rs` 含大文件重写）携带一篇多协议声明 proposed note——标题与代码无关，ADR 成了"有记录无对应"的伪证据；正确做法是为 TUI 定价单独立条，把多协议提案放到它自己的分支/commit。
- 正例（对应性）：ADR 的 Problem/Decision 引用它治理的代码路径（`crates/…/src/….rs`）或提交 sha；多阶段提案部分落地时，落地部分拆条或在原文链入 implemented（勿让 proposed 整条失准，如 error-observability 四层中已落地的 `AttemptObserver` 构造器）。

## 验证与报告

- 跑 **`bash .agents/skills/write-adr/verify-note.sh`**（无参 = 整树；或跟单个相对路径）——机械影子 1.1–1.11（1.1–1.8：路径两轴/文件名/日期/Status（含 rejected 一行理由）/骨架标题（围栏感知）；1.9a：整树文档有家 docs/AGENTS.md 存在；1.10：必含 `## Alternatives considered`，围栏感知；1.11：`implemented/simplification/` 必含围栏外 `## Reintroduction conditions`，含 `## Removed surface` 时另需一行 `rg`/`grep`/`git grep` 检索收据）全部通过，exit 0 才算完成；FAIL 项逐条修复重跑。
- **门绿 ≠ 内容成立**：1.7 理由是否成立、1.8 标题是否真是决定、1.10 备选是否真权衡、1.11 复活条件是否真成立属**非机械项**（见 `.agents/notes/README.md` 同名小节），由 `governance-review` / `change-review` 抽查。
- 归档/迁移落 `archived/` 时，再跑 **`bash .meta/gates/archive-verify.sh seal`**（追加封印，append-only）与 **`bash .meta/gates/archive-verify.sh check`**（只读校验：逐条比对归档件哈希，应为 exit 0；报「未封印」/「哈希不符」即欠账）。
- 再跑 `ponygo status`：决策数 +1、L1 判据全绿、无卫生 WARN。
- 报告格式：新记录路径 + lifecycle/class + 一句话 Problem + verify-note.sh 的通过输出。
PONYGO_EOF
  fi

  # skills/write-adr/verify-note.sh：write-adr 的机械验证器（判据 1.1–1.10；影子来自 DSH
  # verify-agent-note-format/classification）。1.1–1.9 与 CLI 的 verify_ladder 逐项对齐；
  # 1.10（必含 ## Alternatives considered）只由本脚本判定，CLI 不重复实现（P9 一份判据一份实现）。
  # 缺失时生成与模板仓库逐字节一致版本。
  if [ ! -f "$SKILLS_DIR/write-adr/verify-note.sh" ]; then
    cat > "$SKILLS_DIR/write-adr/verify-note.sh" <<'PONYGO_EOF'
#!/usr/bin/env bash
# ============================================================
# verify-note.sh —— 决策记录机械校验器（write-adr 技能的验证脚本）
#
# 用法：bash .agents/skills/write-adr/verify-note.sh [--json] [<notes 相对路径>…]
#   无参     = 校验整个 .agents/notes/ 树（推荐；等价 ponygo status 的 L1 判据）
#   带路径   = 只校验给定文件（如 .agents/notes/proposed/architecture/xxx.md）
#   --json   = stdout 只留一行机读 JSON（schema=ponygo.verify-note/1；可带路径参数，
#              用 mode 字段区分 tree / files），人类 FAIL/WARN 行整体改道 stderr；
#              退出码与不带 --json 完全一致（契约 §1.3 / §4 E-07）。
#
# 退出码（契约 §4 冻结）：0 = 全部通过（含「违例全被存量基线豁免」）／
#   1 = 存在**未被基线覆盖**的违例（逐项打印 FAIL）／
#   2 = fail-closed：存量基线损坏或无法判定（不猜、不放行；契约 §3.2）。
#
# 存量违例基线（.meta/notes-baseline.json，棘轮，机器写入禁止手填）：
#   状态 ok 的基线条目按 fingerprint 命中 → 该违例标记 baselined:true 并**豁免**（不计 FAIL）；
#   状态 expired → 全部违例重回生效 + 一行 WARN（到期日按 .meta 文件里的 expires_at）；
#   状态 absent → 无豁免；状态 corrupt → exit 2（fail-closed，不判违例）。
#   fingerprint = sha256( criterion "\t" file "\t" detail_key )，detail_key 为违例明细的
#   规范化（CRLF→LF、首尾空白剥除、连续空白折叠为单空格；纯存在型判据取空串）。
#   为什么把「判据 + 位置 + 明细」三元组一起哈希：只有明细也参与，才能把「同一文件同一判据
#   但内容变了」判成**新违例**——否则冻结就变成给该判据开永久后门（契约 §1.1.4）。
#   指纹由**本脚本**单点计算（P9 一份判据一份实现）：`ponygo upgrade adopt` 只解析本脚本
#   的 --json 输出，不在 CLI 复刻任何 1.x 判据、也不自己算指纹。
#
# 退出码：全部通过 exit 0；任一违例 exit 1（逐项打印 FAIL）。
# 对应判据：maturity-ladder §5 的 L1 判据 1.1–1.10，外加 1.11（负空间形状，见下），
# 影子来自 DSH verify-agent-note-format / verify-agent-note-classification。
# 1.1–1.8 与 ponygo verify_ladder 逐项对齐；1.9 只对齐 1.9a（详见下文「对齐契约」）；
# 1.10（必含 ## Alternatives considered）于 2026-10-29 新增为硬判据，**只由本脚本判定**——
# CLI 不重复实现（P9：一份判据一份实现，两份必然漂移），故 `ponygo status` 的 L1 段仍报
# 「判据 1.1–1.9」（1.9b 条件未判定时收窄为 1.1–1.8）并明文声明该范围；
# 1.10 的看守面由 A1 暂存区门与 A4 全树门承担（两者都经本脚本）。
# 见 revisions/accepted/2026-10-29-alternatives-criterion-1-10.md。
# 1.11（负空间形状，2026-11-11 新增）同样只由本脚本判定：`implemented/simplification/` 的简化记录
# 必须写清「什么条件下把删掉的东西装回来」（围栏外 `## Reintroduction conditions`），
# 且一旦写了 `## Removed surface`，就必须给出一行**检索收据**（`rg` / `grep` / `git grep`）——
# 「删代码前先搜消费者」不能只在散文里宣称（常载命约 3）。看守面同样由 A1/A4 承担。
#
# 设计快照（为何是 bash、为何一个脚本）：
# - 语言：bash 与 ponygo CLI 同源（单文件、零依赖铁律，见 notes/
#   implemented/architecture/2026-08-30-single-file-zero-dependency-cli.md）。
#   ponygo 是栈无关元框架，实例可能是任意语言——只有 bash 是装了 ponygo 就
#   保证存在的运行时。DSH 用 TS 是因为其本身就是 Node monorepo，工具链现成；
#   两种定位的正确分岔，非能力差异。
# - 合并一脚本：DSH 拆 format/classification 两个 gate 是服务其门禁矩阵的粒度
#   （分开挂钩子/CI、独立 spec）；ponygo 的真源合一（maturity-ladder §5 一张表），
#   且本脚本的消费者是 write-adr 的"写一条验证一次"自证步——单出口优于双出口。
#   未来实例升 L2 建门禁矩阵时再拆分，YAGNI。
#
# 语义边界（P6 诚实条款）：本脚本只锁**机械可查的影子**——路径两轴、文件名、
# 日期合法性、Status 与目录一致、骨架标题与 lifecycle 匹配、必含备选节（1.10）。
# 不判"implemented 内容是否真的已落地"（真实性）与"多类是否该拆条"
# （分类）——这两者是语义判断，靠 review + write-adr 校准样例。
#
# 对齐契约（2026-11-09 改准，原文「1.1–1.9 逐项对齐」已不成立）：
#   1.1–1.8：与 CLI 的 verify_ladder 逐项对齐（两道面同判、同文案关键字）；
#   1.9：**只部分对齐**——本脚本只判 1.9a（`docs/AGENTS.md` 存在，且仅无参整树模式）。
#         1.9b（根 `AGENTS.md` 是否链到 `docs/AGENTS.md`，条件于 `ai-surface: on`）与
#         1.9c（包文档覆盖）**只由 CLI 的 verify_ladder 判定**（`ponygo status` 与 `ponygo audit`
#         共用同一函数、都报 1.9 FAIL——不是只有 status 才判，勿低估判定面）：
#         它们要读 meta.yaml 开关 + 扫描包目录，属实例状态而非单条 ADR 的格式。
#         故 `A1/A4 绿 ≠ 1.9b PASS`——本地/远端门只证明 ADR 格式与归档封印，不证明 AI 常载入口完好。
#   1.10：只在本脚本实现（CLI 不复刻，P9 一份判据一份实现）。
#   1.11：只在本脚本实现（同上；负空间形状是**单条记录的形状**判据，不是实例状态）。
# 若发现 1.1–1.8 行为不一致，以 maturity-ladder §5 判据真源为准并回改两者。
# ============================================================
set -u

# ---------- 参数解析：--json 是**载体开关**（不改判定、不改退出码） ----------
VN_JSON=0
VN_ARGS=()
for vn_a in "$@"; do
  case "$vn_a" in
    --json) VN_JSON=1 ;;
    *) VN_ARGS+=("$vn_a") ;;
  esac
done
set -- ${VN_ARGS[@]+"${VN_ARGS[@]}"}
VN_MODE="tree"
[ $# -gt 0 ] && VN_MODE="files"

NOTES_DIR=".agents/notes"
BASELINE_PATH=".meta/notes-baseline.json"
LIFECYCLES="proposed implemented rejected archived"
CLASSES="feature bug-fix simplification architecture process testing"

# ---------- 违例结构化收集（判据号 / 位置 / 明细 / 指纹 四件套） ----------
# 收集与渲染分离：基线豁免必须在**判定之后、渲染之前**生效（豁免项不打印 FAIL，
# 否则「exit 0 + 横幅全部通过」与「上方一行 FAIL」自相矛盾，看输出的人只会更迷惑）。
V_CRIT=(); V_FILE=(); V_DETAIL=(); V_BASE=(); V_FP=(); V_ORDER=()

# sha256 先探测 sha256sum，再探测 shasum -a 256（零依赖；两者皆无 → 需要指纹时 fail-closed）
VN_SHA=""
if command -v sha256sum >/dev/null 2>&1; then
  VN_SHA=sha256sum
elif command -v shasum >/dev/null 2>&1; then
  VN_SHA=shasum
fi
vn_sha() { # stdin → 64hex
  { if [ "$VN_SHA" = "shasum" ]; then shasum -a 256; else sha256sum; fi; } | awk '{print $1}'
}

# detail_key：契约 §1.1.4 的规范化（CRLF→LF、剥首尾空白、连续空白折叠为单个半角空格）
vn_detail_key() {
  printf '%s' "$1" | tr -d '\r' | tr '\n\t' '  ' \
    | sed -e 's/[[:space:]][[:space:]]*/ /g' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'
}

# 判据号排序键：点分字段按**数值**（1.3 < 1.10 < 1.11），每段零填充到 3 位后当字符串比
vn_crit_key() {
  local s="$1" out="" seg n=0
  local IFS='.'
  for seg in $s; do
    case "$seg" in
      ''|*[!0-9]*) out="${out}${out:+.}${seg}" ;;
      *) n=$((10#$seg)); out="${out}${out:+.}$(printf '%03d' "$n")" ;;
    esac
  done
  printf '%s' "$out"
}

vfail() { # <判据号> <文件（可空：目录级/实例级判据）> <明细>
  local i="${#V_CRIT[@]}" c="$1" f="$2" d="$3"
  V_CRIT[$i]="$c"; V_FILE[$i]="$f"; V_DETAIL[$i]="$d"; V_BASE[$i]=0
  V_FP[$i]=""
  if [ -n "$VN_SHA" ]; then
    V_FP[$i]=$(printf '%s\t%s\t%s' "$c" "$f" "$(vn_detail_key "$d")" | vn_sha)
  fi
  return 0
}

# JSON 字符串转义（零依赖；值经环境变量传入，避免 awk -v 的转义二次解释与 ARGV 当文件名）
vn_jesc() { # <任意字符串> → JSON 安全内容（不含外层引号）
  VN_JESC_IN="$1" awk 'BEGIN{
    s = ENVIRON["VN_JESC_IN"]
    gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s)
    gsub(/\t/, "\\t", s); gsub(/\r/, "\\r", s); gsub(/\n/, "\\n", s)
    printf "%s", s
  }'
}

# ---------- 存量基线读取（§2.1 格式 / §3.2 状态机；单点判定，供本脚本与 adopt 共用口径） ----------
# 解析纪律：
# - **容忍缩进/换行差异**（有人用 json 工具重排过文件不算损坏——契约只看 schema 语义），
# - **不容忍**：顶层键集/键序漂移、schema 漂移、version≠1、日期不可解析、entries 对象缺键/多键、
#   指纹非 64hex。任一命中 → corrupt → 上层 exit 2（fail-closed，绝不猜一份"大概能用"的基线）。
# 实现取巧：§2.1 的值域里没有空格（路径按 / 分隔且 1.6 限 yyyy-mm-dd-topic.md、判据号是数字、
# 指纹是 hex、时间戳无空格），故先整体去掉空白再单行严格匹配——零依赖且不会误吞多行对象。
B_STATE="absent"; B_EXPIRES=""; B_N=0; B_FPSET=" "; B_GEN=""
baseline_read() {
  B_STATE="absent"; B_EXPIRES=""; B_N=0; B_FPSET=" "; B_GEN=""
  [ -f "$BASELINE_PATH" ] || return 0
  local c="" objs="" obj f cc fp n_obj=0 n_all=0 today=""
  c=$(tr -d ' \t\r\n' < "$BASELINE_PATH" 2>/dev/null) || c=""
  [ -n "$c" ] || { B_STATE="corrupt"; return 0; }
  if ! printf '%s' "$c" | grep -Eq '^\{"schema":"ponygo\.notes-baseline/1","version":1,"generated_at":"[^"]+","expires_at":"[^"]+","framework_ref":"[^"]*","previous":\{"generated_at":(null|"[^"]*"),"entries":[0-9]+\},"delta":\{"added":[0-9]+,"dropped":[0-9]+\},"entries":\[(\]|\{[^{}]*\}(,\{[^{}]*\})*\])\}$'; then
    B_STATE="corrupt"; return 0
  fi
  B_GEN=$(printf '%s' "$c" | sed -e 's/^{"schema":"ponygo\.notes-baseline\/1","version":1,"generated_at":"//' -e 's/","expires_at".*//')
  B_EXPIRES=$(printf '%s' "$c" | sed -e 's/.*"expires_at":"//' -e 's/","framework_ref".*//')
  # 无 GNU date ⇒ 无法机械判定到期日 ⇒ 无法判定（fail-closed，不假设基线还有效）
  [ "$DATE_OK" = "1" ] || { B_STATE="corrupt"; return 0; }
  case "$B_EXPIRES" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
    *) B_STATE="corrupt"; return 0 ;;
  esac
  vn_date_ok "$B_EXPIRES" || { B_STATE="corrupt"; return 0; }
  vn_date_ok "$B_GEN" || { B_STATE="corrupt"; return 0; }
  # entries：每个对象必须恰为 file→criterion→fingerprint 三键（缺键/多键/坏指纹都算损坏）
  objs=$(printf '%s' "$c" | grep -oE '\{"file":"[^"]*","criterion":"[^"]*","fingerprint":"[0-9a-f]{64}"\}')
  n_all=$(printf '%s' "$c" | grep -oF '{"file":' | wc -l | tr -d ' \t')
  n_obj=$(printf '%s' "$objs" | grep -cE '^{"file":' 2>/dev/null || true)
  n_obj=${n_obj:-0}
  [ "$n_all" = "$n_obj" ] || { B_STATE="corrupt"; return 0; }
  while IFS= read -r obj; do
    [ -n "$obj" ] || continue
    f=$(printf '%s' "$obj" | sed -e 's/^{"file":"//' -e 's/","criterion":.*//')
    cc=$(printf '%s' "$obj" | sed -e 's/.*","criterion":"//' -e 's/","fingerprint":.*//')
    fp=$(printf '%s' "$obj" | sed -e 's/.*","fingerprint":"//' -e 's/"}$//')
    # 缺键/多键/坏指纹（含上面 sed 未命中导致空值）一律损坏：绝不让空指纹变成"匹配一切"的豁免。
    # 注意：`file` **允许为空串**——1.3/1.4/1.9 是目录级/实例级判据，没有文件位（契约 §1.3 的
    # file 字段同步为空串），这类存量违例必须能入册，否则整树类违例永远冻结不进基线。
    [ -n "$cc" ] || { B_STATE="corrupt"; return 0; }
    printf '%s' "$fp" | grep -Eq '^[0-9a-f]{64}$' || { B_STATE="corrupt"; return 0; }
    B_FPSET="$B_FPSET$fp "
    B_N=$((B_N+1))
  done <<< "$objs"
  [ "$B_N" = "$n_all" ] || { B_STATE="corrupt"; return 0; }
  [ -n "$B_GEN" ] && [ -n "$B_EXPIRES" ] || { B_STATE="corrupt"; return 0; }
  today=$(date '+%Y-%m-%d')
  if [ "$B_EXPIRES" \< "$today" ]; then B_STATE="expired"; else B_STATE="ok"; fi
  return 0
}

# ---------- 机读出口（§1.3）：单行 JSON；人类行一律已改道 stderr ----------
vn_json_line() { # <exit 码>
  local code="$1" i=0 n=${#V_CRIT[@]} nb=0 nn=0 sep="" viol="" bs=""
  for ((i=0; i<n; i++)); do [ "${V_BASE[$i]}" = "1" ] && nb=$((nb+1)); done
  nn=$((n - nb))
  V_ORDER=()
  if [ "$n" -gt 0 ]; then
    # 分隔符刻意用 **US（0x1F，非 IFS 空白）**而不是 TAB：TAB 属 bash 的 IFS-whitespace，
    # `IFS=$'\t' read` 会把**前导**分隔符折叠成空 → `file` 为空的违例（1.3/1.4/1.9 这类
    # 目录级/实例级判据）首列被吞、`$((10#))` 得空串直接打死管道 → 整条违例从 violations[]
    # 里消失，而 counts.total 仍按收集数报 → 恒等式破裂（对抗审核 BLOCKING#1）。
    while IFS= read -r i; do [ -n "$i" ] && V_ORDER+=("$i"); done < <(
      for ((i=0; i<n; i++)); do
        printf '%s\037%s\037%s\037%06d\n' "${V_FILE[$i]}" "$(vn_crit_key "${V_CRIT[$i]}")" "${V_FP[$i]}" "$i"
      done | LC_ALL=C sort | while IFS=$'\037' read -r _vf _vc _vp _vi; do printf '%s\n' "$((10#$_vi))"; done
    )
  fi
  for i in ${V_ORDER[@]+"${V_ORDER[@]}"}; do
    viol="$viol$sep{\"criterion\":\"$(vn_jesc "${V_CRIT[$i]}")\",\"file\":\"$(vn_jesc "${V_FILE[$i]}")\",\"detail\":\"$(vn_jesc "${V_DETAIL[$i]}")\",\"fingerprint\":\"${V_FP[$i]}\",\"baselined\":$( [ "${V_BASE[$i]}" = "1" ] && echo true || echo false )}"
    sep=","
  done
  case "$B_STATE" in
    absent) bs="\"expires_at\":null,\"entries\":0" ;;
    corrupt) bs="\"expires_at\":null,\"entries\":0" ;;
    *) bs="\"expires_at\":\"$(vn_jesc "$B_EXPIRES")\",\"entries\":$B_N" ;;
  esac
  printf '{"schema":"ponygo.verify-note/1","command":"verify-note","mode":"%s","criteria":"1.1-1.11","violations":[%s],"counts":{"total":%d,"baselined":%d,"new":%d},"baseline":{"path":"%s","state":"%s",%s},"exit":%d}\n' \
    "$VN_MODE" "$viol" "$n" "$nb" "$nn" "$BASELINE_PATH" "$B_STATE" "$bs" "$code"
}

vn_fail_closed() { # <因由> → 人读 stderr（--json 时改由 JSON 承载）+ exit 2
  if [ "$VN_JSON" = "1" ]; then
    vn_json_line 2
  else
    printf 'verify-note: %s（fail-closed：不猜、不放行）\n' "$1" >&2
  fi
  exit 2
}

# 渲染一条 FAIL（与历史输出逐字节同形：`FAIL  <判据号> <文件>：<明细>`；
# 目录级/实例级判据无文件位 → `FAIL  <判据号> <明细>`）
vn_render_fail() { # <下标>
  local i="$1"
  if [ -n "${V_FILE[$i]}" ]; then
    printf 'FAIL  %s %s：%s\n' "${V_CRIT[$i]}" "${V_FILE[$i]}" "${V_DETAIL[$i]}" >&2
  else
    printf 'FAIL  %s %s\n' "${V_CRIT[$i]}" "${V_DETAIL[$i]}" >&2
  fi
}

[ -d "$NOTES_DIR" ] || { echo "verify-note: 无 $NOTES_DIR（先 ponygo init）" >&2; exit 1; }

# 跨平台日期解析：GNU date -d（Linux/Git-Bash） / BSD date -j -f（macOS）。
# 基线到期判定与 1.6 文件名日期都需要它；任一实现可用即可机械判日期。
vn_date_ok() {
  date -d "$1" >/dev/null 2>&1 && return 0
  date -j -f "%Y-%m-%d" "$1" >/dev/null 2>&1 && return 0
  date -j -f "%Y-%m-%dT%H:%M:%S%z" "$1" >/dev/null 2>&1 && return 0
  return 1
}

# DATE_OK：有可用的日期解析实现才机械判日期，否则降级"靠 review"（与 CLI 同款诚实条款）
DATE_OK=0
vn_date_ok "1970-01-01" && DATE_OK=1

# 基线在判定之前读：损坏时**不判违例**（§3.2 fail-closed），避免给出任何"看起来通过"的输出
baseline_read
[ "$B_STATE" = "corrupt" ] && vn_fail_closed "存量基线 $BASELINE_PATH 损坏或无法判定（见契约 §2.1）→ 重跑 'ponygo upgrade adopt' 重建，或手工修正后重试"
# 需要指纹的两种情形（读基线做豁免 / --json 机读面）都必须有 sha256 工具，否则无法保证口径
if [ "$B_STATE" != "absent" ] || [ "$VN_JSON" = "1" ]; then
  [ -n "$VN_SHA" ] || vn_fail_closed "缺少 sha256 工具（需要 sha256sum 或 shasum -a 256）"
fi

# 实例扩展 class（classes.local，与 CLI extra_classes 同构）
extra_classes() {
  [ -f "$NOTES_DIR/classes.local" ] || return 0
  sed 's/\r$//' "$NOTES_DIR/classes.local" | grep -vE '^[[:space:]]*(#|$)' | grep -E '^[a-z0-9][a-z0-9-]*$'
}

# 1.3 顶层目录 ⊆ 四态封闭集
while IFS= read -r d; do
  [ -n "$d" ] || continue
  case " $LIFECYCLES " in *" $d "*) ;; *) vfail "1.3" "" "顶层目录越界：$d" ;; esac
done < <(find "$NOTES_DIR" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; 2>/dev/null)

# 1.4 二级目录 ⊆ 六类封闭集 ∪ classes.local
classes_all=" $CLASSES $(extra_classes | tr '\n' ' ') "
while IFS= read -r d; do
  [ -n "$d" ] || continue
  case "$classes_all" in *" $d "*) ;; *) vfail "1.4" "" "class 越界：$d" ;; esac
done < <(find "$NOTES_DIR" -mindepth 2 -maxdepth 2 -type d -exec basename {} \; 2>/dev/null)

# ---------- 判定辅助（CLI 侧有同名同语义实现，两面必须逐项一致） ----------
# 理由正文归一（判据 1.7）：剥掉 ASCII 空白/标点、em dash、全角空格与 CJK 标点闭集后，剩下的才是"正文"。
# 为什么每个字符用独立 -e 而不是 `[。，、]` 字符组：C locale 下字符组按**字节**匹配，会连带剥掉恰好
# 共享字节的正常汉字（`突` = E7 AA 81 含 0x81，而 `、` = E3 80 81 也含 0x81）——逐序列替换是精确的
# UTF-8 序列匹配，不误伤正文。闭集见契约 §D1；新增标点须两侧（本脚本 + CLI 影子）同时加。
reason_body_of() {
  printf '%s' "$1" | tr -d '[:space:][:punct:]' \
    | sed -e 's/—//g' -e 's/　//g' \
          -e 's/，//g' -e 's/。//g' -e 's/、//g' -e 's/；//g' -e 's/：//g' \
          -e 's/！//g' -e 's/？//g' -e 's/「//g' -e 's/」//g' -e 's/『//g' -e 's/』//g' \
          -e 's/（//g' -e 's/）//g' -e 's/【//g' -e 's/】//g' -e 's/《//g' -e 's/》//g' \
          -e 's/…//g' -e 's/～//g' -e 's/·//g' -e 's/﹁//g' -e 's/﹂//g' \
          -e 's/“//g' -e 's/”//g' -e 's/‘//g' -e 's/’//g'
}

# 围栏感知的标题探测（判据 1.8 / 1.10）：只在**围栏外**认 `## ` 标题。
# 围栏口径（契约 §D2）：以「可选缩进 + ```」开头的行**切换**围栏态（```text / ```bash 等语言标记同样
# 是围栏行）；未闭合的围栏 → 其后全部视为围栏内（fail-closed：不认里面的标题，宁可误拒不可假绿）。
# 用法：heading_outside_fence <文件> <ERE（不含 ^ 锚）>；返回 0 = 围栏外存在该标题。
# 实操陷阱（写 ADR 时最常见的一次踩坑）：正文里想**引用**三反引号时，不要让那三个字符出现在行首
#   （含缩进行首）——围栏态只看"行首可选缩进 + ```"，一行以它开头就会被当成围栏开启；若之后没有配对
#   的关闭行，其后**所有真标题**都落进围栏内 → 该条 ADR 会自判 1.8 缺 ## Decision + 1.10 缺
#   ## Alternatives considered（看起来像门禁误报，其实是文档里多了一行行首反引号）。安全写法：行内引用
#   （前后加文字）或加前缀字符（如 `> ` / `- ` 之外的文字前缀），别让三个反引号起行。
# 未识别的边界（诚实条款）：4 空格缩进式代码块、HTML 注释里的标题仍会被认（只认 ``` 围栏，见契约）；
# 需要更严时由 review 兜，本脚本不冒充全 Markdown 解析器。
heading_outside_fence() {
  awk -v pat="$2" '
    /^[[:space:]]*```/ { infence = !infence; next }
    infence { next }
    $0 ~ ("^" pat) { found = 1 }
    END { exit(found ? 0 : 1) }
  ' "$1" 2>/dev/null
}

check_one() { # $1 = 决策文件路径
  local f="$1" b rel lc slashes st stline rest sep reason_body d8
  b="${f##*/}"
  [ "$b" = "README.md" ] || [ "$b" = "AGENTS.md" ] && return 0
  rel="${f#"$NOTES_DIR"/}"
  [ "$rel" = "$f" ] && rel="$f"
  lc="${rel%%/*}"
  # 1.5 深度：恰好 {lifecycle}/{class}/ 两级
  slashes="${rel//[!\/]/}"
  [ "${#slashes}" -eq 2 ] || { vfail "1.5" "$f" "未恰好位于 {lifecycle}/{class}/ 两级"; return 0; }
  # 1.6 文件名 + 日期合法性
  if ! printf '%s\n' "$b" | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}-.+\.md$'; then
    vfail "1.6" "$f" "文件名不符 yyyy-mm-dd-topic.md"
    return 0
  fi
  if [ "$DATE_OK" = "1" ]; then
    d8="${b:0:10}"
    vn_date_ok "$d8" || vfail "1.6" "$f" "日期不合法（$d8）"
  fi
  # 1.7 Status 首词与所在 lifecycle 一致（archived 允许 implemented/archived）
  # stline = Status: 行剥标记后的原文（供下面的 rejected 理由判据复用，避免二次读文件）
  stline=$(sed -n 's/\r$//;s/^Status:[[:space:]]*//p' "$f" 2>/dev/null | head -n1)
  st=$(printf '%s\n' "$stline" | awk '{print $1}')
  # 容忍粘写冒号的理由分隔符：`Status: rejected: <理由>` 的首词是 `rejected:`——剥掉尾随冒号
  # 再与目录比，否则「冒号分隔」这种写法会被误判成 Status 漂移（`—` / `-` 两种分隔符要求留空格，
  # 无空格时仍按 Status 漂移拒绝——fail-closed，不会静默放行）。
  st="${st%:}"
  if [ -z "$st" ]; then
    vfail "1.7" "$f" "缺 Status: 行"
  elif [ "$lc" = "archived" ]; then
    [ "$st" = "implemented" ] || [ "$st" = "archived" ] || vfail "1.7" "$f" "archived 下 Status 应为 implemented/archived，实得 $st"
  elif [ "$st" != "$lc" ]; then
    vfail "1.7" "$f" "Status($st) 与目录($lc) 不一致"
  fi
  # 1.7（判据补强）rejected 必须带一行理由：`rejected` 之后须有分隔符（`—` / `-` / `:`）
  # 且剥掉分隔符与空白后**剩余正文**至少 2 个非空白字节。为什么是硬判据：否决理由是这条记录唯一不可再生的信息——
  # 没有理由的 rejected 只是"有人不同意"，重新面对同一岔路时既不能避免重开争执，
  # 也不能解释现状为何是现在这样（状态轴有位置、没有内容）。
  # 豁免：`archived/`（冻结，与 1.8/1.10 同口径）、README.md / AGENTS.md（函数入口早退）、
  # `*.zh.md`（双语配对，随母语版同批补齐，不独立判——与 1.10 同口径）。
  # 计数口径（Wave-2 §D1）：剥掉**分隔符本身**、空白、ASCII 标点、em dash 与 **CJK 标点**闭集后，
  # 剩余正文 ≥2 字节才算理由。`Status: rejected ——`（纯分隔符）与 `Status: rejected — 。`（纯中文标点）
  # 都必须拒——分隔符/标点不是理由。CJK 标点的剥离实现在 reason_body_of（逐 UTF-8 序列，不误伤汉字）。
  if [ "$st" = "rejected" ] && [ "$lc" != "archived" ]; then
    case "$b" in
      *.zh.md) ;;
      *)
        rest="${stline#"$st"}"
        rest="${rest#"${rest%%[![:space:]]*}"}"   # 剥前导空白（纯字节操作，不依赖 locale）
        sep=0
        case "$rest" in
          —*|--*|-*|:*) sep=1 ;;
        esac
        if [ "$sep" = "1" ]; then
          case "$rest" in
            —*) rest="${rest#—}" ;;
            -*) rest="${rest#-}"; rest="${rest#-}" ;;
            :*) rest="${rest#:}" ;;
          esac
        fi
        # 正文 = 剥掉 ASCII 空白/标点（含 - 与 :）与 em dash 之后的剩余字节。
        # `——` / `--` / `:` / `?!` 之类的"纯分隔符/纯标点"在这里归零 → 缺一行理由。
        reason_body=$(reason_body_of "$rest")
        if [ "$sep" != "1" ] || [ "$(printf '%s' "$reason_body" | wc -c | tr -d ' ')" -lt 2 ]; then
          vfail "1.7" "$f" "rejected 缺一行理由（Status: rejected — <为何否决>）"
        fi
        ;;
    esac
  fi
  # 1.8 骨架标题与 lifecycle 匹配
  # implemented/：现在时 `## Decision` 必须在场（迁移即改写——proposed→implemented 的
  # 那次变更必须把 `## Proposal` 改写为 `## Decision`，否则正文层状态轴失真）；
  # 并禁提案时代标题——英文等价与**中文等价**都算（中文标题同样是提案态残留：
  # 标题语言不该成为绕过判据的后门）。中文清单：提案/计划/迁移计划/验收标准/验收/风险/待办。
  # 匹配口径（2026-11-09 收口）：英文按**边界**匹配（标题词后有空白或行尾）；中文按**前缀**匹配
  # ——中文标题无词间空格，边界匹配会让 `## 验收清单` / `## 风险与缓解` / `## 待办事项` 等复合词
  # 全部放行（等于开个洞）。前缀匹配的代价：`## 计划性…` 这类以禁词开头的标题也一并拒（fail-closed，可接受）。
  # 豁免：archived/ 冻结（详见 `.agents/notes/README.md` 格式契约与 write-adr 技能）。
  # 围栏口径（Wave-2 §D2）：全部标题判定走 heading_outside_fence——**围栏内的标题不算在场**，
  # 否则把 `## Decision` 塞进示例代码块即可骗过 1.8/1.10（Wave-1 遗留的假绿面）。
  case "$lc" in
    implemented)
      heading_outside_fence "$f" '## Decision([[:space:]]|$)' \
        || vfail "1.8" "$f" "implemented 缺 ## Decision（迁移即改写：现在时 Decision 必须在场）"
      heading_outside_fence "$f" '## (Proposal|Plan|Migration plan|Acceptance criteria)([[:space:]]|$)' \
        && vfail "1.8" "$f" "implemented 含提案时代标题（## Proposal/## Plan/## Migration plan/## Acceptance criteria）"
      heading_outside_fence "$f" '## (提案|计划|迁移计划|验收标准|验收|风险|待办)' \
        && vfail "1.8" "$f" "implemented 含提案时代标题（中文提案时代标题：## 提案/## 计划/## 迁移计划/## 验收标准/## 验收/## 风险/## 待办，按前缀匹配含复合词）"
      ;;
    proposed|rejected)
      heading_outside_fence "$f" '## Proposal([[:space:]]|$)' || vfail "1.8" "$f" "$lc 缺 ## Proposal"
      heading_outside_fence "$f" '## Decision([[:space:]]|$)' && vfail "1.8" "$f" "$lc 含现在时 ## Decision（提案伪装成决定）" ;;
  esac
  # 1.10 必含 ## Alternatives considered（2026-10-29 起为硬判据，不是 WARN）
  # 为何是硬判据：备选与落选理由是"非平凡决策"的实质内容——只写 Decision 的 ADR 会退化为
  # 事后记录，重新面对同一岔路时答不出"为什么不选另一条"；契约本就在 .agents/notes/README.md
  # 里，只是此前没有机械看守（覆盖缺口见 implemented/process/2026-10-29-forced-adr-gate-wiring.md）。
  # 豁免口径：archived/ 冻结豁免（与 1.8 同口径，保持归档时原貌）；README.md / AGENTS.md 在
  # 函数入口早退；*.zh.md（双语配对）豁免——译文随母语版同批补齐，不独立判。
  case "$b" in
    *.zh.md) ;;
    *)
      if [ "$lc" != "archived" ]; then
        heading_outside_fence "$f" '## Alternatives considered([[:space:]]|$)' \
          || vfail "1.10" "$f" "缺 ## Alternatives considered（非平凡决策必须写明被否决的备选与理由）"
      fi
      ;;
  esac
  # 1.11 负空间形状（简化记录专用）：只锁 implemented/simplification/，不外溢到其它 class。
  # 为什么是硬判据：删除是**不可逆**的治理动作。只写「删了什么」而不写「什么条件下装回来」，
  # 下一个人面对同一需求时只能靠考古重建；只写「已全树清理」而不留检索收据，
  # 「零残留」就是一句无法复核的宣称（常载命约 3：搜索零残留才是验收）。
  # 豁免口径与 1.8/1.10 完全一致：archived/ 冻结豁免、README/AGENTS 入口早退、*.zh.md 双语配对不独立判。
  # 围栏口径：`## Reintroduction conditions` 与 1.8/1.10 同样**围栏内不算在场**（fail-closed）；
  #   检索收据行则**围栏内外都算**——命令本来就常写在代码块里，收据的载体是人写的命令行。
  # 判据号不出现在成功横幅里（见文件末尾注释），失败时以 `FAIL  1.11 …` 前缀出现。
  case "$b" in
    *.zh.md) ;;
    *)
      case "$rel" in
        implemented/simplification/*)
          heading_outside_fence "$f" '## Reintroduction conditions([[:space:]]|$)' \
            || vfail "1.11" "$f" "implemented/simplification 缺 ## Reintroduction conditions（写清什么条件下把删掉的东西装回来，别留「以后可能用得上」）"
          if heading_outside_fence "$f" '## Removed surface([[:space:]]|$)' \
             && ! grep -Eq '(^|[^[:alnum:]_])(rg|grep)([^[:alnum:]_]|$)' "$f" 2>/dev/null; then
            vfail "1.11" "$f" "含 ## Removed surface 但缺检索收据行（须有一行 rg / grep / git grep 检索命令，证明「搜索零残留」）"
          fi
          ;;
      esac
      ;;
  esac
  return 0
}

if [ $# -gt 0 ]; then
  for f in "$@"; do check_one "$f"; done
else
  while IFS= read -r -d '' f; do check_one "$f"; done \
    < <(find "$NOTES_DIR" -type f -name '*.md' -print0 2>/dev/null)
  # 1.9 文档有家（v2.0，整树模式才判）：docs/AGENTS.md 是文档标准的家（agent 自动加载）。
  # 与 1.1-1.8 同属 L1 判据；docs/AGENTS.md 由 ponygo init 骨架播种。
  [ -f "docs/AGENTS.md" ] || vfail "1.9" "" "缺文档标准家 docs/AGENTS.md（agent 自动加载）→ 补 docs/AGENTS.md（tier 分类 + 写作规则 + slop checklist）"
fi

# ---------- 基线豁免（§3.2）：状态 ok 时按 fingerprint 命中即豁免，不计 FAIL ----------
BASELINED_N=0; NEW_N=0; VN_CODE=0
if [ "$B_STATE" = "ok" ]; then
  for i in ${V_CRIT[@]+"${!V_CRIT[@]}"}; do
    # 空指纹绝不参与匹配（否则 `*"  "*` 会命中一切 = 假绿豁免）；fprint 缺失时已在读取期 fail-closed
    [ -n "${V_FP[$i]}" ] || continue
    case "$B_FPSET" in
      *" ${V_FP[$i]} "*) V_BASE[$i]=1; BASELINED_N=$((BASELINED_N+1)) ;;
    esac
  done
fi
NEW_N=$(( ${#V_CRIT[@]} - BASELINED_N ))

# 人类行只在**非 --json** 时输出：--json 的契约是「stdout 只有一行 JSON」，而冻结验收
# （T-U6-19b：整树违例 + --json → 直接 json.load 合并流）进一步要求 stderr 也不得掺人类行——
# 否则两种载体在同一进程里各说一遍，机读方必须先把 JSON 从散文里挖出来（正是 --json 要消灭的事）。
# 违例与基线状态在 JSON 里各自有字段（violations[] / baseline.state），不靠散文承载事实。
if [ "$VN_JSON" != "1" ]; then
  # 过期 WARN：即便零违例也要打印（E-05：exit 0 + WARN 照打），否则"基线悄悄失效"没人看得见
  if [ "$B_STATE" = "expired" ]; then
    printf 'verify-note: [WARN] 存量基线已过期（expires_at=%s）→ 全部违例重回生效；修法：重跑 ponygo upgrade adopt 重新冻结\n' "$B_EXPIRES" >&2
  fi
  # FAIL 行按**收集顺序**渲染（与历史输出逐字节同形，仅跳过被豁免项）
  for i in ${V_CRIT[@]+"${!V_CRIT[@]}"}; do
    [ "${V_BASE[$i]}" = "1" ] && continue
    vn_render_fail "$i"
  done
fi

if [ "$NEW_N" -eq 0 ]; then VN_CODE=0; else VN_CODE=1; fi

if [ "$VN_JSON" = "1" ]; then
  vn_json_line "$VN_CODE"
elif [ "$VN_CODE" -eq 0 ]; then
  # 成功横幅刻意**不写**「1.11」编号串：验收契约要求正例输出不得含该串（否则「本次没报 1.11 违例」
  # 与「横幅里出现 1.11」无法机械区分）。判据名写在括号里，失败时按 `FAIL  1.11 …` 前缀出现。
  if [ "$BASELINED_N" -gt 0 ]; then
    echo "verify-note: 全部通过（机械影子 1.1–1.10 + 负空间形状判据；真实性/分类/备选质量靠 review）（存量基线豁免 ${BASELINED_N} 条）"
  else
    echo "verify-note: 全部通过（机械影子 1.1–1.10 + 负空间形状判据；真实性/分类/备选质量靠 review）"
  fi
else
  echo "verify-note: 未通过（见上方 FAIL 项；逐项修复后重跑）" >&2
fi
exit "$VN_CODE"
PONYGO_EOF
  fi

  # skills/governance-review/SKILL.md：框架交付的第二类预置技能——用户点名调用（审查类重型流程，
  # disable-model-invocation 禁自主路由，dsh-translate-docs 范式）。缺失时生成与模板仓库逐字节一致版本。
  if [ ! -f "$SKILLS_DIR/governance-review/SKILL.md" ]; then
    mkdir -p "$SKILLS_DIR/governance-review"
    cat > "$SKILLS_DIR/governance-review/SKILL.md" <<'PONYGO_EOF'
---
name: governance-review
description: 何时用：用户明确要求审查本项目治理体系 / 治理体检 / 找治理问题点 / 判断是否升级治理级时。**只许用户点名调用**（disable-model-invocation: true）——重型审查流程防模型自主误路由；用户在一轮对话里提出即触发。
user-invocable: true
disable-model-invocation: true
---

# governance-review —— 全面治理审查

一次可复现、证据锚定的治理体系审查。只产出**问题清单 + 证据 + 最小改进动作**，
不代为决策（值不值归用户）。

## 真相源（冲突以它们为准）

- `.agents/notes/README.md` —— 决策契约：双轴路径 / 格式 / 时序 / 多类拆条 / 计划文档的家
- `.agents/skills/write-adr/SKILL.md` + `verify-note.sh` —— 写 ADR 的程序与机械校验
- `.meta/constitution/constitution.md` + 根 `AGENTS.md` 投影体 —— 命约 / 停止线
- `docs/AGENTS.md` —— 文档标准的家（tier 分类 / 写作规则 / slop checklist，agent 自动加载）
- `.meta/` 与 `.agents/` 各目录 README —— L1/L2/L3 升级契约

## 本审查不覆盖（显性边界，报告中必须复述）

以下维度本技能**不查**，报告末尾须原文复述本节，防止"治理体检"结论被高估：

- **文档分层漂移全量（L2 doc-sync 门）**：tier 放置语义 / slop 清单逐项 / 词数预算——本技能查"家是否存在且自动加载"（0.5/1.9/2.5），不查"内容是否放对家"（doc-sync 门，靠 review）；
- **methodology 界外项**：供应链安全（audit/SBOM/许可证）、可观测性（遥测/告警/oncall）、发布与版本治理、开发环境可复现、API 契约演进治理——这些不在 ponygo 门禁语料内，需另行专项；
- **语义真实性终审**：本技能对语义判断只列疑点 + 附原文，结论归用户（P6 形意分离）；
- **仓库卫生的完整面**：文档分层语义、构建产物一致性、依赖供应链、临时产物的语义分类与清理策略——
  见框架仓 `audit/hygiene-design.md` §4（本技能只跑三条粗筛与记录核对）。

## 步骤

1. **跑证据命令**（输出贴进报告，作为每一结论的锚）：

   ```bash
   ponygo status
   ponygo audit
   bash .agents/skills/write-adr/verify-note.sh
   git log --oneline
   # 项目自身的测试门禁（按项目实况替换；无则声明"无测试门禁"）：
   bash tests/run.sh 2>/dev/null || <项目等价命令> || echo "无测试门禁"
   ```

   命令不可解析的环境（如无 bash）降级为 review，并在报告中声明"未机械判过"——不得假装跑过。

2. **逐面审查**：
   - **结构面（机械）**：骨架完整？status/audit/verify-note 全绿？WARN 有哪些（尤其游离计划文档 / 非 git / 缺 .gitignore / 新鲜度启发式 / 未来日期）？
   - **决策面（语义 + 机械）**：每条 ADR 的 Status/class 与内容真实一致吗（implemented 是否真落地、proposed 是否未实施）？时序符合"先 ADR 后代码/同提交"吗（git log 对照）？有多类混装吗？Alternatives 是真实候选而非凑数吗？
     - **对应性抽查（v2.1）**：抽 N 条 implemented ADR，用 `grep`/`git log -S <关键符号>` 对照代码现实——Decision 声称的构造/行为在代码里存在吗？抽 proposed ADR，看是否有已部分落地未拆条？同提交携带的 ADR 是否文题相符（反例：功能提交携带无关提案 = 伪证据）？
   - **文档面（v2.0，机械 + 语义）**：文档体系是否真正生效——
     - 家载体对吗？`docs/AGENTS.md` 存在且是文档标准的家（agent 自动加载）？根 `AGENTS.md` 链到它了？（判据 0.5/1.9）
     - 包文档有家吗？每个包目录有 `AGENTS.md` 或 `README.md`，或入豁免清单？（判据 1.9c）
     - **文档与代码同提交吗？**（dsh same-commit 规则）`git log` 对照：改行为/契约的提交是否带了对应文档更新？文档家是不是空壳（有文件无内容/无索引）？
     - **新鲜度抽查（v2.1）**：取近 5 个功能提交，逐个对照有无对应文档更新（计数排除 `.agents/notes/`——ADR 不算用户文档更新）；用户可见行为（新命令/新端点/新配置项/新面板）必须在 README 或包 README 可寻，否则记"新鲜度欠账"。
     - 分层激活了吗？`.meta/docs-tier/README.md` 是模板态还是已激活清单？（判据 2.5）
   - **卫生面（三条粗筛 + 引用完整程序）**：先跑粗筛——游离过程文档？`.gitignore/.rgignore` 有效性？
     构建产物入版本库？完整程序（12 项体检面 + 设计菜单 + 门/spec 骨架 + 交付物骨架）在框架仓：
     <https://github.com/lanhui100/ponygo/blob/main/audit/hygiene-design.md>（`audit/` 不随 `init` 播种，
     **实例侧没有该文件，别写成相对路径**）。若该仓有 `hygiene-baseline` 决策记录（`.agents/notes/*/process/`），
     核对"四节齐 + ADR 骨架合规"；**这是 review 核对项，不产生退出码**（不接 `status`、不接 `upgrade adopt`）。
   - **负空间面（语义 + 初筛机械）**：语料是否开始腐烂——
     - 初筛：`find .agents/notes/implemented -name '*.md' -mtime +180`（半年未动的 implemented note 清单，仅作候选，不作结论）；
     - supersession 检查：近 90 天新增的决策是否覆盖了旧决策却未处理旧条（`git log --since='90 days ago' --name-only .agents/notes/` 对照）；
     - `.rgignore` 是否含 `/.agents/notes/archived/` 隔离（`grep -qF '/.agents/notes/archived/' .rgignore`）；
     - 哪些候选该归档/保留是语义判断（判据：理由与负面保证是否还指导未来工作），标"靠 review"。
   - **流程资产面（元审查）**：`.agents/skills/` 自身也要被审——每个技能的触发式 description 与实况一致吗？校准样例还锚得住当前判据吗？技能还有真实消费者吗（无消费者 + 无恢复计划 = 退场候选，按 L3 退场条件记录）？
   - **升级面**：按 maturity-ladder 判据，到 L2 差哪几条（gates / 负样本 spec / hooksPath / 文档分层激活 2.5）？哪些"承诺"至今没有非零退出命令看守、全凭自觉（这是 L2 的信号清单）？
   - **盲区声明**：明确列出"判据管不到、全靠自觉"的清单（至少包含文档分层语义部分与负空间面的语义部分）。

3. **输出报告**（表格）：

   | # | 问题 | 严重度(P0/P1/P2) | 磁盘证据(路径+命令) | 最小改进动作 |
   |---|---|---|---|---|

   末尾给：当前治理水位一句话 + 是否建议升 L2（附判据依据）+ 复述「本审查不覆盖」节。

## 校准样例

- 正例：报告每条问题都附 `git show --stat <sha>`、`ponygo status` 输出、`find` 结果等硬证据；"游离计划文档"类结论直接指向文件名与 WARN 输出；拿不准的标"靠 review 待人工定夺"。
- 正例（文档面）：`docs/` 目录存在但 `docs/AGENTS.md` 缺失（只有 README）→ 判"家载体选错/缺文档标准家——README 不进 agent 上下文，文档即使写了 agent 也不自动看"（实证：ponyllm 137 行 README 一个装五职责、0 个 docs 文件）。
- 正例（文档面同提交）：`git log` 显示"改协议转译"提交只动了源码没动文档 → 列出提交 sha 与对应契约文档，标"same-commit 违例"。
- 正例（负空间面）：`find` 初筛出 12 条半年未动的 implemented note，逐条列出路径 + 最后提交 sha，其中 3 条标"疑似被 <新 note 路径> 覆盖而未归档——靠 review"，不直接判"该归档"。
- 反例：凭空断言"ADR 时序有问题"却不给 `git log` 对照；把"值不值升 L2"当结论输出（该做的只是列出判据差几条）；把 review 层能判的（真实性）说成"机器已验证"；把 `-mtime +180` 初筛结果直接当"腐烂"结论。
- 反例（隐性盲区）：报告自称"全面治理审查通过"却未复述「本审查不覆盖」节——缺口不声明等于制造虚假安全感。
- 反例（文档面）：看到 `docs/` 有 README 就判"文档治理 OK"——README 不进 agent 上下文，必须查 `docs/AGENTS.md`（自动加载的家）是否存在。
- 边界（靠 review）：某条 ADR 的 Alternatives 是否"真实"——判据管不到，只列出疑点并附原文，让用户定夺。

## 验证与报告

- 本技能无退出码门禁（审查是 review 层；机械面已由 verify-note.sh / ponygo status 各自承担）。
- 交付物 = 审查报告（上述表格 + 水位 + 升 L2 建议 + 不覆盖声明）。
- 后续动作：把问题清单落一条 `.agents/notes/proposed/{class}/yyyy-mm-dd-governance-audit.md`（含本轮审查证据），修复按最小改进动作逐个执行并迁移 implemented——审查完不落 note 等于没审。
PONYGO_EOF
  fi

  # skills/change-review/SKILL.md：框架交付的第三类预置技能——轻量单变更评审（读侧入口，
  # 与 write-adr 配对；模型可自主路由，触发条件内联）。缺失时生成与模板仓库逐字节一致版本。
  if [ ! -f "$SKILLS_DIR/change-review/SKILL.md" ]; then
    mkdir -p "$SKILLS_DIR/change-review"
    cat > "$SKILLS_DIR/change-review/SKILL.md" <<'PONYGO_EOF'
---
name: change-review
description: 何时用：评审一处变更（工作区 diff / 单个提交 / 分支）是否符合已记录决策时——对照相关 ADR 查对应性、same-commit 文档、Status 迁移需求。多类大改先拆评审 scope，一次只审一个主题。
---

# change-review —— 变更评审（读旧 ADR 再动手）

一次轻量、可复现的单变更评审。只产出 **blocker / non-blocker + 证据**，
不代为决策（修不修、值不值归用户）。

## 真相源（冲突以它们为准）

- `.agents/notes/README.md` —— 决策契约 + 读触发规则
- `.agents/skills/write-adr/SKILL.md` —— 写前检索程序 + 对应性校准
- `.meta/constitution/constitution.md` —— 常载命约（先 ADR 后代码 / same-commit）
- `docs/AGENTS.md` —— 文档标准的家（用户文档落点）

## 步骤

1. **定范围**：评审对象是工作区 diff、单个提交还是分支？列出文件清单。
   多主题混装先要求拆 scope（一次评审只审一个主题；混装本身记一条 non-blocker）。
2. **检索相关 ADR**：按主题词、模块路径、关键符号 `grep -r` 扫 `.agents/notes/`
   活动树（archived 只读史不判）。无命中且变更非平凡 → 先按 write-adr 补 ADR 再评审
   （无对应 ADR 的评审是无米之炊）。
3. **逐项检查**（每项附磁盘证据）：
   - **对应性**：ADR 的 Problem/Decision 与代码现实一致吗？用 `grep`/`git log -S <关键符号>`
     验证声称的构造/行为存在；同提交携带的 ADR 是否文题相符（文不对题 = blocker）？
   - **same-commit 文档**：改用户可见行为/契约/配置了吗？对应文档的家（README/包 README/
     docs/）同步更新了吗？计数排除 `.agents/notes/`（ADR 不算用户文档更新）。
   - **Status 迁移**：PR 落 proposed note 是否同 diff 改写为 implemented？新废弃旧决策是否
     走 supersession（同一提交处理）？
   - **门禁与测试证据**：行为变更有聚焦测试吗？门禁全绿吗？（只认命令输出，不认口头声称）
4. **输出报告**：blocker（必须修：文不对题、无 ADR 的非平凡变更、Status 失真）/
   non-blocker（建议修：文档滞后、nit）各附证据；末尾一句话：合入条件。

### 删除/收窄类变更（负空间程序，附加在上面四步之上）

命中任一即走本程序：删符号 / 删文件或目录 / 删依赖 / 把公共面收窄（改私有、降导出、缩参数、下线功能）。
**"没人用"不是证据，"检索不到生产消费者"才是**（P9 负空间对称：删除不是添加的逆操作）。

1. **三行证据**（每行都要磁盘或检索输出；缺一行即 blocker）：
   - `owner`：这块东西声称服务谁？（模块 / 团队 / 外部消费者）
   - `producer`：谁写入或生成它？（构造函数、写入路径、生成脚本、迁移）
   - `consumer`：谁读取或调用它？（`grep -rn '<符号>'`、`git grep`、`rg --fixed-strings` + 读调用点）
   - **判别句**：唯一调用者是**自身测试**或**同级辅助包**时，它只是**删除候选**，不是既成事实——
     测试为自己的实现服务不算消费者；把候选当结论直接开删 = 拿"测试覆盖"当"生产使用"的证据。
2. **五件同提交清单**（连根拔，缺一件就是留壳）：
   - ① 源码（删定义，不留 `deprecated` 空壳 / `TODO` 墓碑 / 空 `mod` 残块）
   - ② 测试与快照（删对应用例，刷新 golden 快照；不留被 skip 的用例当"纪念"）
   - ③ 依赖声明（`Cargo.toml` / `package.json` / `requirements` / lock 中随之无用的依赖）
   - ④ 目录条目（导出清单、入口文件、`mod` / `index` / 注册表 / 构建清单里的逐一声明处）
   - ⑤ 文档索引链（README / AGENTS 索引 / 包文档里指向它的路径、链接与计数）
3. **验收 = 检索零残留 + 门禁绿**：同一组检索词在生产树里 0 命中（命令与输出贴进报告，不写"应该没问题"）；
   `bash .meta/gates/ci-verify.sh`（含 A8 `no-residue.sh` 清单门，见 `.meta/gates/README.md`）与项目自身测试全绿。
4. **留痕**：删除是一次决策——`implemented/simplification/` 落一条 note，含 `## Removed surface`
   与 `## Reintroduction conditions`（判据 1.11：复活条件写"什么条件下把它接回来"，不写"以后再说"）。

## 校准样例

- 正例：评审报告每条 blocker 都附 `git show --stat <sha>`、ADR 路径、`grep` 命中行；
  "一个可证实 blocker 的短评审 > 一串 nit"。
- 反例：无证据断言"这段代码与 ADR 不符"却不给符号对照；把 review 判断说成"机器已验证"；
  堆 20 个 nit 却漏掉文不对题的 ADR。
- 反例（文不对题）：TUI 功能提交携带多协议提案——标题与代码无关，记 blocker 并要求拆条。
- 正例（删除评审）：删一个导出函数 —— 报告贴 `consumer` 三行（`owner`/`producer`/`consumer`）、
  `rg --fixed-strings '<符号>'` 的 0 命中输出、五件同提交的 `git show --stat`、`ci-verify.sh` exit 0。
- 反例（删除评审）：只跑 `rg <符号>` 命中测试文件就宣布"有消费者"（把自身测试当生产调用），
  或删了源码却留 README 里的路径与旧依赖声明（五件只做了一件）。
- 边界（靠 review）：重构归类、改动是否用户可见——判据管不到，列疑点 + 证据让人定夺。

## 验证与报告

- 本技能无退出码门禁（审查是 review 层）。
- 交付物 = 评审报告（blocker/non-blocker + 证据 + 合入条件）。
- 删除/收窄类变更另需：五件同提交清单在现场点齐 + 检索零残留的输出留档；缺件即 blocker。
- 后续动作：blocker 修完重审；需补/迁移的 note 按 write-adr 落盘——审完不落盘等于没审。
PONYGO_EOF
  fi


  # ---- 技能模板库（OPTIONAL_UNIVERSE 九文件，init 播种但不自动安装）----
  mkdir -p "$META_DIR/skills-library"/{pg-delivery-checks,pg-find-simplifications,pg-doc-hygiene,pg-test-reliability,pg-upgrade-guide,pg-gc-agent-notes,pg-pr-description,pg-public-content-check}

  if [ ! -f "$META_DIR/skills-library/README.md" ]; then
    cat > "$META_DIR/skills-library/README.md" <<'PONYGO_EOF'
# skills-library/ —— 可选技能模板库（三层归属里的「模板库」）

本目录是 ponygo 的**可选技能模板库**：六个 `pg-` 前缀的通用流程技能以**模板**形态随
`init` 播种，但**不自动安装**——安装是用户显式执行的安装器动作，副本归实例所有、可自由改造。

> 本文件是这套契约（三层归属 / 三态 / marker / 不计 L3 / 安装用法）的**唯一家**：
> 安装器、CLI 与测试只引用本文，不复述规则。库技能正文的五要素契约在
> `.agents/skills/README.md`，此处不重复。

---

## 三层归属

| 层 | 位置 | 所有者 | 计入 L3 | `init` |
|---|---|---|---|---|
| 基线 | `.agents/skills/{write-adr,change-review,governance-review}/` | 实例可改，模板逐字节锁 | 否 | 必播 |
| 模板库 | `.meta/skills-library/pg-*/`（本目录） | 仅模板 | 否 | 必播、**不安装** |
| 实例自有 | 其余 `.agents/skills/*/` | 实例 | 是 | 不生成 |

- 库技能名一律带 `pg-` 前缀（本项目命名空间）；基线名不变。
- 库技能的**安装副本**（带 `.ponygo-installed`）是实例文件，但**不计入 L3**：
  `audit` 的「实例自有技能 ≥1」按归属判定，模板库副本与基线 3 技能同样被排除——
  否则一条安装命令就能买到 L3，等级失去含义。
- 一条技能落进哪一层只看**位置 + marker**，不看内容：带 marker 的副本永远是模板库副本，
  想让它成为实例自有资产，就按 Rule of three 自己改写/新写一篇（并删除 marker）。

## 文件清单

| 文件 | 职责 |
|---|---|
| `README.md` | 本文件：契约与用法（唯一家） |
| `install.sh` | 安装器：`list` / `install <name>` / `check`（位置子命令，零旗标） |
| `catalog.tsv` | 必要性元数据（`audit` B3 能力缺口建议的唯一数据源） |
| `pg-<name>/SKILL.md` | 六个库技能正文（模板） |

## 安装用法

```bash
bash .meta/skills-library/install.sh list                    # 每技能一行，查看可安装项与三态
bash .meta/skills-library/install.sh install pg-doc-hygiene   # 安装到 .agents/skills/pg-doc-hygiene/
bash .meta/skills-library/install.sh check                    # 只读：逐已安装项报三态
```

| 动词 | 行为 | 退出码 |
|---|---|---|
| `list` | 每技能一行：`<name>\t<installed\|absent>\t<ok\|stale\|modified\|->` | 0 |
| `install <name>` | 复制库技能文件到 `.agents/skills/<name>/`，成功后写 marker | 0 成功 / 1 目标已存在（零写入）/ 2 用法错、未知技能或无法写入 |
| `check` | 逐已安装项一行：`<name>\t<state>`（state = `ok` / `stale` / `modified`） | 0（只读、advisory，恒不改退出码） |

零旗标：`--list`、`-n` 一类旗标形态一律按未知输入拒绝（exit 2）。错误信息全部走 stderr；
`list` / `check` 的 stdout 只承载上表的制表符数据行（无副本时 `check` 的提示也只走 stderr）。
无参数调用同样是用法错（exit 2）——三个动词之外不设默认动作，也不替调用方猜意图。
写目标失败、取不到 sha256 工具或日期这几种**无法完成安装**的情形也归 exit 2，且回滚本次新建目录。

`list` 的技能集合 = `catalog.tsv` 登记的库技能 ∪ 库内 `pg-*/SKILL.md` ∪ 已装副本
（三者的并集、按名排序去重）：模板文件缺失时该技能仍列出（`absent` + `-`），缺口因此可见；
此时 `install` 会以 exit 2 指出库内缺 `SKILL.md`，修法见文末「获取与修复」。

安装语义：

- **永不覆盖**：目标 `.agents/skills/<name>` 已存在（普通文件、目录或符号链接）即拒绝，
  零写入。要换版本或放弃本地改造，由人 review 后手工移除副本再装——安装器不动实例文件。
- 复制只写新建的副本目录；**全部复制成功后才写 marker**，任何一步失败即回滚本次新建目录，
  不留"有副本无 marker"的半装状态。
- 复制源是库内该技能目录下的普通文件（当前为 `SKILL.md`）；库内技能目录不存在 →
  该名字是未知技能（exit 2），不会凭空创建。

## `.ponygo-installed` marker

安装成功后写在副本根，两行 `<key>=<value>`：

```
library_sha256=<安装时库内 SKILL.md 的 sha256>
installed_at=<yyyy-mm-dd>
```

- `library_sha256` 是**安装那一刻**模板的指纹，三态判定的基准，不是库的当前值。
- marker 存在 ⟺ 该目录是模板库安装副本（`audit` 归属判定与 `list` 的 `installed` 列都据此）。
- marker 损坏或缺 `library_sha256` 视为**不可校验**，判 `modified`（不是 `ok`）。

## 三态判定

按 `modified` > `stale` > `ok` 的顺序求值，先命中先返回：

| 态 | 判据 | 含义 |
|---|---|---|
| `modified` | 副本 `SKILL.md` 的 sha256 ≠ `marker.library_sha256`（含副本 `SKILL.md` 缺失、marker 无 `library_sha256`） | 实例改造过（或副本被删/被改），安装器不会碰它 |
| `stale` | 副本与 marker 一致，但**库内** `SKILL.md` 当前 sha256 ≠ `marker.library_sha256`（含库内文件已不存在） | 模板已更新，副本是旧版本 |
| `ok` | 副本、marker、库内当前值三者一致 | 副本与模板同步且未被改造 |

- 未安装的技能在 `list` 里输出 `-`（第四态，仅表示"无副本"，不是判定结果）。
- 三态都是**观测**，不是自动修复：`stale` 由人决定是否手工合并模板变更，`modified`
  由人决定是否放弃本地改造。`check` 决不写盘，也不改任何退出码。
- `audit` 对已装副本的三态只做 advisory：非 `ok` 报 `skill_library_stale` /
  `skill_library_modified` 提示，不计分、不影响退出码。

## catalog.tsv 与能力缺口建议

`catalog.tsv` 是制表符五列 `name / evidence_kind / evidence_arg / min / hint`，`#` 起注释。
`evidence_kind` 取封闭集合（`notes_class` / `archive_sealed` / `docs_scale` / `web_dirs` /
`test_dirs` / `release_surface` / `none`），求值口径见 `spec-ponygo-v2.6.md` §3.1。

`audit` 拿 `catalog.tsv × 证据` 求值，**未安装且证据达阈值**时打印"能力缺口建议"
（含证据摘要与安装命令）；已安装但证据不再成立时打印一行退场候选。建议是
**advisory，靠 review 判定，不计分、不影响退出码**——必要性是语义判断，不装假计数。

## 获取与修复

库文件属可选资产：`init` 必播、`upgrade` 不判 drift、缺失只提示。历史项目或删过库文件
的仓库用 `ponygo init --repair-skeleton` 补缺失库文件（只补不覆盖）。
PONYGO_EOF
  fi

  if [ ! -f "$META_DIR/skills-library/install.sh" ]; then
    cat > "$META_DIR/skills-library/install.sh" <<'PONYGO_EOF'
#!/usr/bin/env bash
# ============================================================
# install.sh —— 可选技能模板库安装器（位置子命令，零旗标）
#
# 用法：
#   bash .meta/skills-library/install.sh list
#   bash .meta/skills-library/install.sh install <name>
#   bash .meta/skills-library/install.sh check
#
# 动词契约与退出码：
#   list            每技能一行：`<name>\t<installed|absent>\t<ok|stale|modified|->`；exit 0
#                   （技能集合 = catalog.tsv 登记的库技能 ∪ 库内 `pg-*/SKILL.md` ∪
#                    `.agents/skills/*/.ponygo-installed`；模板缺失时仍列出，便于发现缺口）
#   install <name>  复制库技能文件到 `.agents/skills/<name>/`；全部复制成功后才写
#                   `.ponygo-installed`。0 成功 / 1 目标已存在（零写入）/ 2 用法错误、
#                   未知技能或无法写入（回滚本次新建目录，不留半装状态）
#   check           逐已安装项判 `ok`/`stale`/`modified`；exit 0（只读、advisory）
#
# 只读纪律：list / check 不写仓库任何文件；install 只写目标副本目录（含其 marker）。
# 永不覆盖：目标 `.agents/skills/<name>` 已存在（普通文件、目录或符号链接）即拒绝，
#   绝不改写实例文件——处理方式是 review 后手工移除副本，不由本脚本代劳。
# 三态判定顺序 modified > stale > ok；公式、marker 格式、三层归属与「不计 L3」的
#   唯一家是 `.meta/skills-library/README.md`，本脚本头注释不复述规则内容。
# 零依赖：bash 3.2+ 与 POSIX 工具（cp / mkdir / date / awk / sort）。sha256 先探测
#   `sha256sum`，再探测 `shasum -a 256`；两者皆无则拒绝运行（exit 2），不静默放行。
# ============================================================
set -u

PROG=skills-library/install
LIB=".meta/skills-library"
DEST=".agents/skills"
MARKER=".ponygo-installed"

ROOT=$(cd "$(dirname "$0")/../.." 2>/dev/null && pwd) || {
  printf '[%s] FAIL：无法解析仓库根（本脚本须位于 <repo>/.meta/skills-library/）\n' "$PROG" >&2
  exit 2
}
cd "$ROOT" || {
  printf '[%s] FAIL：无法进入仓库根 %s\n' "$PROG" "$ROOT" >&2
  exit 2
}

if command -v sha256sum >/dev/null 2>&1; then
  SHA_TOOL=sha256sum
elif command -v shasum >/dev/null 2>&1; then
  SHA_TOOL=shasum
else
  SHA_TOOL=""
  printf '[%s] FAIL：缺少 sha256 工具（需要 sha256sum 或 shasum -a 256）\n' "$PROG" >&2
  exit 2
fi

usage() {
  printf '[%s] 用法：bash .meta/skills-library/install.sh list\n' "$PROG" >&2
  printf '            bash .meta/skills-library/install.sh install <name>\n' >&2
  printf '            bash .meta/skills-library/install.sh check\n' >&2
  printf '  零旗标：不接受 --list / -l / -n 等旗标形态；三态与 marker 契约见 .meta/skills-library/README.md\n' >&2
}

die_usage() {
  printf '[%s] FAIL：%s\n' "$PROG" "$*" >&2
  usage
  exit 2
}

sha_of() {
  if [ "$SHA_TOOL" = shasum ]; then
    shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'
  else
    sha256sum "$1" 2>/dev/null | awk '{print $1}'
  fi
}

# marker 单行读取：`<key>=<value>`；找不到输出空串（调用方按"不可校验"处理）。
marker_field() {
  awk -v want="$2" '
    { sub(/\r$/, "") }
    index($0, want "=") == 1 { print substr($0, length(want) + 2); exit }
  ' "$1" 2>/dev/null
}

# 库内可安装技能（`pg-*/SKILL.md` 存在即视为可安装；名字集合以磁盘为准）。
library_names() {
  local d name
  [ -d "$LIB" ] || return 0
  for d in "$LIB"/pg-*/; do
    [ -d "$d" ] || continue
    name=${d%/}
    name=${name##*/}
    [ -f "$LIB/$name/SKILL.md" ] || continue
    printf '%s\n' "$name"
  done
}

# catalog.tsv 登记的库技能名（第一列；判据真值源是 catalog，缺模板时仍可被 list 看见）。
catalog_names() {
  local f
  f="$LIB/catalog.tsv"
  [ -f "$f" ] || return 0
  LC_ALL=C awk -F'\t' '
    { sub(/\r$/, "") }
    /^#/ || /^$/ { next }
    $1 != "" { print $1 }
  ' "$f" 2>/dev/null
}

# 已安装副本（以 marker 存在为准）。
installed_names() {
  local d name
  [ -d "$DEST" ] || return 0
  for d in "$DEST"/*/; do
    [ -d "$d" ] || continue
    name=${d%/}
    name=${name##*/}
    [ -f "$DEST/$name/$MARKER" ] || continue
    printf '%s\n' "$name"
  done
}

# 三态判定（顺序即优先级）：modified > stale > ok；未安装输出 `-`。
state_of() {
  local name marker msha isha lsha
  name=$1
  marker="$DEST/$name/$MARKER"
  [ -f "$marker" ] || {
    printf '%s\n' "-"
    return 0
  }
  msha=$(marker_field "$marker" library_sha256)
  isha=$(sha_of "$DEST/$name/SKILL.md")
  if [ -z "$msha" ] || [ "$isha" != "$msha" ]; then
    printf 'modified\n'
    return 0
  fi
  lsha=$(sha_of "$LIB/$name/SKILL.md")
  if [ -z "$lsha" ] || [ "$lsha" != "$msha" ]; then
    printf 'stale\n'
    return 0
  fi
  printf 'ok\n'
}

# 失败回滚：只删本次 install 新建的副本目录（名字已过形状校验，杜绝越界 rm）。
rollback_new() {
  local name dst
  name=$1
  case "$name" in
    '' | *[!a-z0-9-]*) return 0 ;;
  esac
  dst="$DEST/$name"
  if [ -d "$dst" ]; then
    rm -rf "$dst"
  fi
  return 0
}

cmd_list() {
  local name st
  {
    catalog_names
    library_names
    installed_names
  } | LC_ALL=C sort -u | while IFS= read -r name; do
    [ -n "$name" ] || continue
    if [ -f "$DEST/$name/$MARKER" ]; then
      st=$(state_of "$name")
      printf '%s\tinstalled\t%s\n' "$name" "$st"
    else
      printf '%s\tabsent\t-\n' "$name"
    fi
  done
}

cmd_check() {
  local name st found=0
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    st=$(state_of "$name")
    printf '%s\t%s\n' "$name" "$st"
    found=1
  done < <(installed_names | LC_ALL=C sort -u)
  if [ "$found" -eq 0 ]; then
    printf '[%s] 提示：无已安装副本（库技能尚未安装到 %s/）\n' "$PROG" "$DEST" >&2
  fi
}

cmd_install() {
  local name src dst f lib_sha today
  name=${1:-}
  case "$name" in
    '') die_usage "install 需要技能名（位置参数恰好 1 个）" ;;
    -*) die_usage "未知技能名：$name（零旗标；技能名形如 pg-doc-hygiene）" ;;
  esac
  case "$name" in
    *[!a-z0-9-]* | *- | *--*)
      die_usage "技能名形状非法：$name（只允许小写字母、数字、连字符，且不以连字符收尾）"
      ;;
  esac

  src="$LIB/$name/SKILL.md"
  [ -f "$src" ] || die_usage "未知技能：$name（库内无 $LIB/$name/SKILL.md；先跑 list 看可安装项；若模板缺失，用 ponygo init --repair-skeleton 补库文件）"

  dst="$DEST/$name"
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    printf '[%s] 拒绝：目标已存在，不覆盖实例文件：%s\n' "$PROG" "$dst" >&2
    printf '[%s] 处理：用 check 看三态；确认副本可弃后手工移除该目录再重装\n' "$PROG" >&2
    exit 1
  fi

  lib_sha=$(sha_of "$src")
  if [ -z "$lib_sha" ]; then
    printf '[%s] FAIL：无法计算 sha256：%s（零写入）\n' "$PROG" "$src" >&2
    exit 2
  fi

  if ! mkdir -p "$DEST" 2>/dev/null; then
    printf '[%s] FAIL：无法创建目录 %s\n' "$PROG" "$DEST" >&2
    exit 2
  fi
  if ! mkdir "$dst" 2>/dev/null; then
    printf '[%s] FAIL：无法创建目标目录 %s（零写入）\n' "$PROG" "$dst" >&2
    exit 2
  fi

  for f in "$LIB/$name"/*; do
    [ -f "$f" ] || continue
    case "${f##*/}" in
      "$MARKER") continue ;;
    esac
    if ! cp "$f" "$dst/${f##*/}" 2>/dev/null; then
      printf '[%s] FAIL：复制失败：%s → %s（已回滚本次新建目录）\n' "$PROG" "$f" "$dst" >&2
      rollback_new "$name"
      exit 2
    fi
  done

  today=$(date +%Y-%m-%d 2>/dev/null) || today=""
  if [ -z "$today" ]; then
    printf '[%s] FAIL：无法取日期（date +%%Y-%%m-%%d）（已回滚本次新建目录）\n' "$PROG" >&2
    rollback_new "$name"
    exit 2
  fi

  if ! {
    printf 'library_sha256=%s\n' "$lib_sha"
    printf 'installed_at=%s\n' "$today"
  } >"$dst/$MARKER" 2>/dev/null; then
    printf '[%s] FAIL：无法写 marker %s（已回滚本次新建目录）\n' "$PROG" "$dst/$MARKER" >&2
    rollback_new "$name"
    exit 2
  fi

  printf '%s：已安装 → %s/（library_sha256=%s，installed_at=%s）\n' "$PROG" "$dst" "$lib_sha" "$today"
  printf '  三态自检：bash .meta/skills-library/install.sh check\n'
}

[ "$#" -ge 1 ] || die_usage "缺少位置子命令（list | install <name> | check）"
MODE=$1
shift

case "$MODE" in
  list)
    [ "$#" -eq 0 ] || die_usage "list 不接受额外参数（零旗标）"
    cmd_list
    ;;
  install)
    [ "$#" -eq 1 ] || die_usage "install 需要且只接受一个技能名（位置参数）"
    cmd_install "$1"
    ;;
  check)
    [ "$#" -eq 0 ] || die_usage "check 不接受额外参数（零旗标）"
    cmd_check
    ;;
  *)
    die_usage "未知输入：$MODE"
    ;;
esac
exit 0
PONYGO_EOF
    chmod +x "$META_DIR/skills-library/install.sh"
  fi

  if [ ! -f "$META_DIR/skills-library/catalog.tsv" ]; then
    cat > "$META_DIR/skills-library/catalog.tsv" <<'PONYGO_EOF'
# catalog.tsv —— 库技能必要性元数据（audit B3 唯一数据源）
# 语法：制表符五列 name<TAB>evidence_kind<TAB>evidence_arg<TAB>min<TAB>hint
# evidence_kind 封闭集合（spec §3.1）：notes_class | archive_sealed | docs_scale |
#   web_dirs | test_dirs | release_surface | none；arg 缺省写 -；min 为正整数；
#   hint 是给人读的一句「何时需要」。证据求值口径与阈值语义见同目录 README.md。
#
# 列序：name / evidence_kind / evidence_arg / min / hint（制表符分隔，见 spec §3.1）
pg-delivery-checks	test_dirs	-	1	存在测试目录与 CI 配置时——推送前要按改动表面选最小充分证据，而不是全量重跑
pg-find-simplifications	notes_class	simplification	1	已有过简化决策（≥1 条）——删除或收窄变更需要证据链（owner/producer/consumer 三行 + 检索零残留），符号零命中不等于可删
pg-doc-hygiene	docs_scale	-	20	文档多到会出现同一条规则写在两处时——需要「事实一个家」的一次性清扫口径
pg-test-reliability	test_dirs	-	1	测试出现偶发失败或在修复后复发时——需要隔离、定位与防回归的固定程序
pg-upgrade-guide	release_surface	-	1	仓库有发布面（CHANGELOG / tag / bin）时——破版升级要迁移指引，不靠口头约定
pg-gc-agent-notes	archive_sealed	-	3	归档封印累积到一定量时——过期与重复语料要回收，否则检索面被稀释
pg-pr-description	test_dirs	-	1	多人或 AI 代理协作提 PR 时——统一 Motivation/Changes/Testing/AI Usage 四段结构与透明披露
pg-public-content-check	release_surface	-	1	仓库公开可见或对外发布时——提交前核查代码、注释、提交史、录屏与 PR 描述的准确性及防泄露边界
PONYGO_EOF
  fi

  if [ ! -f "$META_DIR/skills-library/pg-delivery-checks/SKILL.md" ]; then
    cat > "$META_DIR/skills-library/pg-delivery-checks/SKILL.md" <<'PONYGO_EOF'
---
name: pg-delivery-checks
description: 何时用：在推送、强推、标记可评审或声称「检查已通过」之前，选出最小但足以覆盖本次外发差异的检查集合；以及历史重写型批量重推（级联 rebase 后一次发布）刚完成、需要立刻补验证时。日常小改不要因此跑全量套件。
---

# pg-delivery-checks —— 外发前选证

**项目等价命令约定**：文中 `<项目测试命令>`、`<项目类型检查命令>`、`<项目文档门禁命令>`、
`<项目链路检查命令>`、`<项目 PR 状态命令>` 只是占位。
安装到某项目后，先读该项目的根常载文件、任务脚本/包清单/Makefile 与 CI 配置，把它们替换成真实入口；
替换后的真实命令必须原样进报告，不得只报占位名。

## 真相源

- 项目的根常载约定文件与贡献指引 —— 本地钩子的**真实边界**（哪些检查本地已有，哪些归 CI）。
- 项目的测试策略文档 —— 证据种类与分层（单元 / 集成 / 快照 / 端到端 / 真实外部依赖）。
- 项目的 CI 配置 —— 全量覆盖与平台矩阵的归属。**全量是 CI 的职责，不是本地的默认动作。**
- 活动决策记录 —— 哪些检查是某一决定刻意保留的（别把刻意义务当可跳过的开销）。

## 步骤

1. **确认检出与基线**：`git status --short --branch`、`git rev-parse --show-toplevel`。
   基线 ref **只能核实、不能猜**：从远端或栈状态读当前 PR 基线/父层，`git fetch` 后再
   `git diff --stat <已核实基线>...HEAD`。合并了变动的基线之后，重跑范围报告、重新评估受影响行为，
   只重跑被这次合并无效化的检查。
2. **按变更面选最小证据**（每条都给"会因该回归而失败"的最窄检查；更广的只补 diff 实际触达的面）：

   | 变更面 | 首选证据 |
   |---|---|
   | 包/脚本/模块行为 | `<项目测试命令> <所属测试文件>`，必要时加聚焦用例名过滤 |
   | 共享契约（类型/签名/导出） | 涉事包测试 + `<项目类型检查命令>` |
   | 生成物（清单、声明、快照） | 再生成 + 该生成物的新鲜度/一致性检查 |
   | 文档、决策记录、被文档引用的注释 | `<项目文档门禁命令>`（链接、格式、配对、预算） |
   | 面向用户或模型可见的输出（CLI 文本、UI 文案、诊断） | 拥有该输出的聚焦快照或可运行示例 |
   | 清单/构建配置/入口/构建产物路径 | 构建 + 卫生检查 + 该产物的冒烟 |
   | 真实外部服务行为 | 对应端到端目标（凭据可用时）；**永不打印密钥** |
3. **每个选中的检查都补齐证据链四件套**：① 受影响面的 owner（文件/模块/契约）；② 会失败的
   producer/consumer 路径（谁产出、谁消费、回归从哪条路可见）；③ 覆盖清单与不覆盖清单；
   ④ 最强反方——"为什么这次不需要更广的检查"。回答不了 ④，就说明该跑更广的范围。
4. **不重复已验证的检查**：检查已通过后，不因"紧接着要提交/推送"再跑一遍；尤其不要为了重复
   本地已有的推送前钩子而手动跑它。重复执行不是更强的证据，只是更贵的证据。
5. **覆盖率作用域与测试过滤是两件事**：测试文件过滤选"跑哪些测试"，覆盖率作用域另需点名
   受影响源文件/模块。不要为了让未覆盖面消失而放宽阈值、加"无测试即通过"开关或缩小源作用域。
   依赖图工具找不到只经配置、动态加载、子进程、worker、构建产物或外部服务触达的行为 → 显式点名。
6. **何时才跑全量**：用户明确要求、正在定位 CI 失败、或变更横跨仓库使任何窄集都不可信。
   现有任务脚本与 CI 配置就是清单，不要凭记忆重建一个聚合入口。
7. **历史重写型推送**：重写后旧提交哈希、行内评论锚点、评审结论都不是现行证据，必须重审。
   发布前记录远端分支**确切 OID**，用带租约的强推 `--force-with-lease=<branch>:<observed-oid>`；
   裸 `--force` 永不允许。若所用工具把"取回 + 级联重写 + 发布"合成一个不可插入验证的动作：
   运行前要求工作树干净、记录官方层序与远程头；返回后逐层重查远程头、逐层对比实际基线重选证据，
   全部通过前**保持未合并、验证状态报 pending**。工具返回 0 不等于栈就绪。
8. **失败处理**：相关检查在普通推送前失败 → 停下修复或说明阻塞，不要"先推再看 CI"。看起来是
   环境特异性失败也要证：记录确切命令、失败用例、平台差异，确认非平台证据，优先修不确定行为。
   绕过本地钩子只在用户明确同意时，并报清失败内容与 CI 为何被预期为不同。

## 校准样例

- 正例（窄证据足够）：给某导出函数加默认参数、只影响一处调用 → 所属测试文件 + 类型检查；不跑全量。
- 反例（重复劳动）：全量套件刚绿，只因为要执行提交就再跑一次；更强的证据并没有增加。
- 反例（全量凑齐）：改了三条注释就要求全量套件"稳妥"——用覆盖面换安心，换不来更强的证据。
- 正例（四件套齐全）：删掉一个配置路径 → owner=配置加载器；路径=加载器读键 → 运行期消费点；
  消失清单=该键的解析分支与其测试；保留清单=旧键的兼容转换；最强反方="外部用户可能仍写旧键"，
  故保留兼容层只删内部默认值。
- 正例（重写型推送）：重写分支后记录远端 OID 并用 `--force-with-lease=branch:<oid>`；并发更新时推送中止即为正确行为。
- 反例（裸强推）：`git push --force` 覆盖协作者的提交——不可恢复，且无租约可救。
- 正例（无检查上报的诊断顺序）：平台报"无检查"时先读可合并性状态；冲突状态下平台本就不产生这些运行，
  用 `git merge-tree --write-tree HEAD origin/<base>` 确认冲突路径。
- 反例（用空提交等信号）：连推空提交、草稿与就绪反复切换、revert 再恢复——历史变脏，信号依然为零。
- 边界（靠 review）：把"该不该跑全量"交给"变更是否真的横跨仓库"这一判断；判据是触达面，不是文件行数。

## 验证与报告

- 每条选中检查跑**一次**，报告里贴：占位替换后的真实命令 + 观察到的结果（含选中用例数，
  别把被过滤到 0 条的运行当聚焦证据）。
- 远端一致：`git rev-parse HEAD origin/$(git branch --show-current)` 两行相同；平台侧用 `<项目 PR 状态命令>` 读检查状态。
- 状态词只允许三档：通过 / 待定（pending）/ 失败。待定就报待定；不把重试、跳过、待定的 CI 说成通过。
- 环境特异性失败：报确切命令、失败用例、平台差异、以及"CI 为何被预期不同"。
- 重写型推送：附后置验证清单（逐层范围、逐层证据、合并状态），并显式说明"未合并直到全部通过"。
PONYGO_EOF
  fi

  if [ ! -f "$META_DIR/skills-library/pg-find-simplifications/SKILL.md" ]; then
    cat > "$META_DIR/skills-library/pg-find-simplifications/SKILL.md" <<'PONYGO_EOF'
---
name: pg-find-simplifications
description: 何时用：要求"找有证据支撑的简化"、删死代码/多余导出、合并重复实现、减掉被持续维护的冗余基础设施，或评估另一个分支上的简化方案时。它产出提案与证据，不授予实施许可——调查不等于动手。
---

# pg-find-simplifications —— 有证据的简化勘探

简化 = 去掉**被持续维护的义务**：API、表示、生命周期状态、配置路径、依赖、测试、文档。
宁可少数几条证据扎实的候选，不要一份"删了多少行"的清单。这是判断指引，不是勾选表。

**项目等价命令约定**：文中 `<项目检索命令>`（例 `rg -n`，无则用 `grep -rn`）、
`<项目测试命令>`、`<项目类型检查命令>`、`<项目文档门禁命令>` 按被安装项目的真实入口替换。

## 真相源

- 根常载约定 + 架构地图 + 防御模式/测试策略文档 —— 判断"这是义务还是意外"的底。
- **活动**决策记录（proposed/implemented/rejected）—— 刻意的设计不要当垃圾。
  冻结归档区只作历史示例：不据它判现行，也永不修它的出链。
- 既有依赖与语言标准库 —— 替换基础设施前先搜，不然是"换个地方写同样代码"。

## 步骤

1. **定范围与约束**：读上面四类真相源，写下本次范围（模块/包/文档面）与明确排除项。
   范围宽时按正交域分派：核心循环与持久化 / 装配与注册 / 对外接口与 SDK / 子进程与执行提供者 /
   组合与脚本与测试与文档。每个子域都要求"消费者证据 + 已否决的替代"。
   **受保护设计先划出来**：刻意的双实现、接缝抽象、树上提供者支持——除非用户显式推翻，不提案删除；
   但受保护设计内部的未用成员仍是候选（只要删除不损其目的）。
2. **六问发现**（逐候选问，答案决定是否继续）：
   - 声明的特性有**完整效果路径**吗？追生产者→转换→提供端支持→可观察结果。遍地复制的字段
     可能没有写入者、没有读者，或只有"拒绝它"的实现。别只搜调用点，也搜构造器与判别式发射点。
   - 哪些区分真的改变消费者的动作？控制授权/驻留/持久性/归属的内部区分要留；
     只制造"不可用的选择"的公开区分可以收。
   - 更小的显式行为能消灭整个子系统吗？固定间隔、调用方自报时区、显式失败上报，
     可以抵掉通用日历、持久化默认值、自动回滚。**点名放弃的能力**，别只说删了什么。
     已有生产调用方时这是行为决策，不是自动否决。
   - 消费者能否在需要时读到权威值？抄写的历史、晋升台账、"失效事件 + 再读"、并列于共享投影流的缓存
     ——先确定所需观测时点，再判能否用派生/复用一并删掉订阅、留存数据、陈旧响应处理与恢复路径。
   - 组合是否被误当策略？可选服务在场、提供者方法、兄弟工具都能表达"可用性"，却不必决定部署行为。
     显式配置或调用方意图操作可删注册表与依赖检查；归属或完成时序不同的操作要保留。
   - **谁承担完整维护成本**？透传配置、重复的应用树、产品在用的演示启动器、只做解析的工作区、
     自带升级生命周期的安装辅助——把被删系统与替代方案整体比较，含残余胶水。
     把复杂度搬家、或加一道门禁让两份定义保持相等，都不算简化。
3. **证明可达性与取舍**：先 `<项目检索命令>` 再读命中，搜确切符号、属性读写、判别值、事件与线协议
   字符串、配置键、模块名，以及 `.method(` 与 `method(` 两种形态。
   测试与声明只能证明契约，不能证明有已发布的生产者或消费者。
   按**实际入口**而不是目录名给样例/夹具分类；跟随生成清单到它的消费者：
   被模型或用户写的插件挂载所消费的清单是动态产品 API，只在文档里列一次的清单不是固定调用点。
   公开的第三方扩展路径可以是有意零调用点。
4. **逐个候选记录证据链四件套**（缺一件即降级为"证据不足"）：
   ① **owner**（当前谁拥有这段契约/状态）；② **producer/consumer 路径**（产出点 → 消费点）；
   ③ **消失清单 vs 保留清单**（一起消失的文件/测试/文档/注释；必须留下的残余行为）；
   ④ **最强反方**（保留它的最强理由）。据此归类：
   删除不可达或无人读取的行为 / 收窄公开或产品行为并**显式说明损失** / 保留为受保护义务或证据不足。
5. **归属与失败语义不许被顺手抹平**：对复制、冻结、校验、回调捕获，点名值的来源、下一归属者、信任边界。
   同进程的类型化调用通常借用只读值；解析器、配置加载、队列、模型/工具 JSON、持久文件、worker、
   进程、线协议解码器则拥有或校验其输入。"敌意 getter"或"回调替换"测试本身不构成需求；
   冻结根不证明后代不可变；id 相等不证明对象同一。异步机制里把每个 promise、标志、取消路径、
   disposer（清理函数）、预留映射到归属与状态迁移；只有在表达同一事实时才合并。同步发布与回滚、回调收敛、
   首个终态仲裁、worker/进程归属、dispose 到静默，都属必须保留的语义。
   能记录真实事实的持久起止标记，不因渲染器忽略就可删——丢掉被中断的工作是能力损失。
6. **替换基础设施只为净减**：先查既有依赖与标准库；列出被删除的确切实现与专属测试、维护与传递成本、
   胶水必须保留的每一处行为。演练最可能击败替换的不匹配：协议截断、取消与清理、配置上限、
   确定性测试时钟、平台打包、源码入口与构建入口的差异。
   "覆盖了帧格式但为了限长又要重写一遍帧格式"的库不是简化。被接受的边缘行为变更写进提案与对应测试；
   不要只证明依赖的通用规格，却漏掉本项目专属胶水的测试。
7. **落地记录**：实质提案用固定骨架 `Problem` / `Proposal` / `Alternatives considered` /
   `Acceptance criteria` / `Risks`，含消费者证据、被删的维护成本、放弃的能力、可观察的验收条件；
   已实施的决策换成已实施骨架。同一决策已有 owner → 更新而不新建重复记录（别为凑候选数造条）。
   新记录必须做一次**限定范围**的取代检查（同决策/同机制/同被否替代），别顺手全树审计。
   小而局部的改进写成就地 `TODO`/`FIXME`/`XXX` 并注明紧迫理由，不立设计记录。

## 校准样例

- 正例（不可达删除）：某配置项 `retryWindowMs` 只在类型声明与示例配置里出现，无解析分支无读取点
  → owner=配置 schema；消失清单=字段+示例+校验用例；保留清单=相邻重试次数键；反方"外部用户可能写过" →
  先查无兼容读路径，再删并记一条决策。
- 反例（伪简化）：把两份"看起来一样"的适配层合并成一个，代价是给剩余一个加两个布尔开关——
  复杂度搬家 + 新增分支，义务没减。
- 反例（拿测试当需求）：为一个函数写过的"敌意 getter"测试被当作"必须保留防御拷贝"的证据；
  真实调用方是同进程只读传参，测试造出的是不存在的场景。
- 正例（收窄公开面）：三个内部状态映射到一个对外状态，内部区分保留（它控制授权），
  公开枚举删掉两个永远不可选的值 → 显式写出"放弃的是调用方的可观测粒度"。
- 正例（能力换机制）：把通用日历与持久化默认时区换成"调用方必须传时区"，删掉整条回滚与迁移路径 →
  在提案里点名放弃"缺省时区"能力，并把拒绝路径写进验收条件。
- 反例（只搬复杂度）：引入依赖替换手写解析，但为了对齐边缘行为又在自己代码里重实现一整套边界处理，
  并新增一门禁"保证两份定义相等"。
- 反例（越权实施）：用户要"勘探报告"，却直接提交了删除补丁——调查不是许可；实施须在授权范围内。
- 边界（靠 review）：受保护的双实现内部的未用成员——留还是删，取决于删除是否损及其存在目的。

## 验证与报告

- 每个入选候选：四件套 + 归类（删除不可达 / 收窄并声明损失 / 保留义务或证据不足）+ 若实施则给验收条件。
- 报告要含**有意义的否决与延后**，以及拟新增/合并/保留/删除的决策记录条数——只报候选数是在报工作量，不是结论。
- 实施后跑：`<项目测试命令> <受影响测试>`、`<项目类型检查命令>`；若动了文档或注释，再跑
  `<项目文档门禁命令>` 与 `git diff --check`。删除前按"删代码前先搜消费者"确认零生产消费者，
  验收 = 搜索零残留 + 门禁照常绿。
- 不得把未验证的搜索称为"穷尽"；范围仍在扩张时用草稿态交付，并列出尚未勘探的域。
PONYGO_EOF
  fi

  if [ ! -f "$META_DIR/skills-library/pg-doc-hygiene/SKILL.md" ]; then
    cat > "$META_DIR/skills-library/pg-doc-hygiene/SKILL.md" <<'PONYGO_EOF'
---
name: pg-doc-hygiene
description: 何时用：新建/重构/评审/审计/迁移 Markdown 文档、包或模块 README、注释与 JSDoc 时；判断一段事实该住哪个家、是否漏了契约、以及散文读起来像泄漏的推理转录（"used to"/"本 PR"/"(decision 7)"/评审者辩解）时。合并了「文档放置 + 契约完整性 + CoT 泄漏类型学」三类判断。
---

# pg-doc-hygiene —— 文档家、契约与推理泄漏

文档卫生的三件事：**事实有唯一可寻址的家**、**契约不丢命题**、**读者视点在 HEAD 而不在作者会话里**。
本技能只给判断与流程，不替代项目的机械门禁。

**项目等价命令约定**：文中 `<项目文档门禁命令>`、`<项目检索命令>`（例 `rg -n`）、
`<项目配对重录命令>`、`<项目词数/规模门禁命令>` 按被安装项目真实入口替换；替换后写进报告。

## 真相源

- 项目的**文档标准**（tier 分类法、写作规则、slop 清单）——文档规则的家就是它，不在别处复制第二份。
- 决策记录规则（`notes/README.md` 之类）——理由与历史叙事的合法去处。
- 各载体的既有契约：根常载文件、模块/包 README、生成参考的再生成器、双语配对与词数预算的门禁脚本。

## 步骤

1. **定 scope 并定排除**：缺 scope 就报"需要 scope"并停下，不推断全仓。默认排除第三方目录（`vendor/` 等）
   与**冻结归档区**（只读史，不据此判现行，也永不修它的出链）。排除项写在包含项之**后**，
   否则后加的包含规则会把它们放回来。
2. **定位：一个事实一个家**。按 job 分家，而不是按"谁先写到"：

   | 事实的 job | 家 |
   |---|---|
   | 每次会话必载的常驻约定（短条文 + 链到理由层） | 根常载文件 |
   | tier 分类 / 写作规则 / slop 清单 | 文档标准 |
   | 组合、核心模块、接缝、扩展点（有序地图） | 架构地图 |
   | 为什么这样 / 为什么不那样 | 决策记录（含 Alternatives） |
   | 单模块的配置/语义/限制/扩展点 | 该模块或包的 README |
   | 带编号验证步的操作指引 | how-to |
   | bug 年表、证据、因果链、预防 | 事故复盘 |
   | 交付过程证据（已完成的 spec/task/review） | 过程记录区 |
   | 从源再生成 + 新鲜度门禁 | 生成参考 |

   速查：bug→复盘；理由→决策记录；过程→how-to；契约→模块 README；常驻→根文件；交付证据→过程记录。
   同一条规则出现两处 → 用特色短语 `<项目检索命令>` 找出来，留一家、其余链过去。
3. **事实核查（先跑再说）**：文档陈述的是"今天怎么行为"，操作类主张唯一的合法证据是**亲自跑过**。
   逐条执行文中将出现的命令/片段/示例，只写观察到的输出、告警与失败模式；
   依赖你没有的凭据或网络的，明说并指名验证 owner，而不是断言。
   改旧页先与最新主干对比：主干上的陈旧陈述照样是错的——按代码改，不按旧散文改。
   复现不了的命令、字段、默认值、行为：删掉，不要从记忆或邻模块 README 搬。
4. **契约完整性（这是"不许删"的清单）**：动笔前先把段落里的命题列出来，逐条判定是否前后都在场——
   **主体与动作、条件/时序/顺序、模态（必须/可以/永不）、负向保证与例外、归属、副作用、失败模式与后果**。
   删修饰、删重复、删叙事，只有当每个事实子句都活下来且更清楚时才算改进；**词数变少不是改进**。
   架构、理由、算法、历史、扩展例子 → 激进外链到它的家；调用方/维护者就地需要的契约（行为、失败、归属、后果）→ 留在使用点。
   生成物（清单、快照、夹具）是派生物：先改拥有它的源或场景，再重生成；不要手改派生物。
5. **按载体补必写、避必不写**：公共 API 文档写调用方可见的返回区分、抛错/拒绝、副作用、归属、时序、取消、持久性；
   内部注释写代码表达不出的不变量、竞态顺序、安全边界、反常失败，**不写控制流复述**；
   模块注释写角色、依赖、职责与非显然架构选择；测试注释只写非显然设计（为何这个夹具/断言/平台让步/真实入口是必要的）；
   模块 README 写配置、语义、失败、限制、扩展点与对外可见效果；决策记录留独有理由、机制、备选、后果与已交付证据；
   复盘留年表、证据、因果、影响与预防；技能与 agent 指引留行为护栏与显式范围限定（"指引，不是脚本"）；
   诊断消息点名失败主体、被违反的规则与修法。面向用户/模型的串按"措辞即行为"处理，须有拥有它的行为证据才改。
6. **CoT 泄漏（chain-of-thought，推理转录外泄到成品散文）：一个测试 + 八类类型学**。测试只有一句：**HEAD 上的读者，没有任何会话转录、PR 讨论或未提交
   草稿，能否解析每个引用并验证每个主张？** 不能 → 把幸存事实改写成仓库视点，删掉转录；能 → 它不是泄漏，
   但在 README/文档/JSDoc 这类"当前态"载体上，可解析的变更故事仍是变更叙事，应路由到决策记录。
   八类：① 已死的设计会话语引用——`(decision 7)`、`(audit C2)`、`plan §1.4`、阶段标签（`T4`/`W3`）、
   "设计台账"；有已提交的 owner 就按名与路径引用，否则删引用、把事实子句改成自足陈述。
   ② 栈与 PR 视点——"本栈后面的 PR"、"本 PR 新增"。改成机制陈述或扩展点；延后工作进 `TODO` 或 issue。
   ③ 变更叙事与版本戳——"原来是"、"不再"、"旧 X"、"这一稿"、"现在"。写当前行为；
   已修的回归写成现在时反事实（"没有 X 就会 Y"），不写成仓库史（"原来会 Y"）。
   ④ 评审编排——"评审中被否"、"评审者确认"、草稿序号。留下决定与理由，删掉谁在哪一轮说的。
   ⑤ 对评审者辩解——"这是安全的，因为它只是…"。写使代码安全的不变量，或直接删。
   ⑥ 复述与推导转录——控制流旁白（"先 X 再 Y"）、测试走查、显然分支的证明。删；只留非显然契约。
   ⑦ 对冲与计划残留——"目前大概够用"、无标记的延后。升级为 `TODO`/`FIXME` 或写出真实上界。
   ⑧ 作者语言滑落——正文语种里混入未翻译的工序词或私有分隔符。翻译或删。
7. **不是泄漏的保留清单**（删多和删少都错，按此执行）：issue 引用（`#1470`、`TODO(name):`）；
   决策记录与复盘里的已合并 PR/issue 引用（那是被许可的证据）；抑制/忽略理由注释（理由错就修，不删）；
   现在时反事实回归钉（"没有 X 就会 Y"）；实测边界（`measured:` 这类证据词是承重的）；运行时新旧态
   （"旧连接排空后新连接才接入"是生命周期，不是变更史）；按设计在仓外解析的外部引用（标准号、设计稿名）；
   项目口吻的"我们"与决策记录的"备选"节。

## 校准样例

- 正例（放置）：`setTimeout` 上限从 10s 调到 30s 的**理由** → 决策记录；30s 这个**当前值** → 模块 README。
  反例：把理由写进模块 README，把值抄进根常载文件——两处都会漂移。
- 正例（去叙事留事实）：`// 原来用 10s，现在 30s` → `// 上限 30s：更长的等待会被网关先断开`。
  反例：留下"原来/现在"对——读者在 HEAD 上无从验证过去。
- 反例（已死引用）：`// 见 design §4.7 与 decision 7`——两者都没提交，读者无法解析；改成自足陈述或链接到已提交的决策记录。
- 正例（保留引用）：`// 见 #1470` 与 `// oxlint-disable-next-line … -- 生成代码不满足该规则` 都必须在场。
  反例：为了"清理叙事"把 issue 引用和抑制理由一起删掉。
- 反例（对评审者辩解）：`// 这里不安全，但调用方总是传字符串` → 要么写进类型/守卫，要么写出不变量；辩解不是契约。
- 正例（运行时新旧态不是变更史）：`// 旧连接排空后，新监听才开始接受` 保留。
  反例（版本戳）：`// v2 新增的接受顺序` → 改成机制陈述。
- 正例（实测边界）：`// 嵌套上限 512：measured ≈0.15s` 保留证据词。
  反例：删掉 `measured` 只剩数字，读者无法判断这是规范还是观测。
- 反例（手改生成物）：直接编辑生成清单或配对 sidecar——下次重生成即回滚，且掩盖了真源未改。
- 边界（靠 review）：一句话既像克制又确实丢了"永不"模态——判据是命题是否完整，不是语感。

## 验证与报告

- 跑本项目机械门禁：`<项目文档门禁命令>`（链接、格式、配对、预算、技能元数据；名称按项目替换）、
  `<项目词数/规模门禁命令>`、`git diff --check`；改了双语或配对页则用 `<项目配对重录命令>` 重录，别手改 sidecar。
- 复扫：重跑泄漏探针（含隐藏目录），期望**只剩**许可保留类、本技能自身目录与被引用的原始证据；
  再逐条确认保留下来的每个引用在 HEAD 可解析。
- 报告：巡检范围（及排除项）、明确改动、**刻意保留**、延后项、实际跑过的命令与结果。
  不得把未执行的搜索称为穷尽；不得在没有拥有该行为的证据时改动面向用户/模型的措辞。
PONYGO_EOF
  fi

  if [ ! -f "$META_DIR/skills-library/pg-test-reliability/SKILL.md" ]; then
    cat > "$META_DIR/skills-library/pg-test-reliability/SKILL.md" <<'PONYGO_EOF'
---
name: pg-test-reliability
description: 何时用：编写或修改会碰共享主机资源、时钟、进程全局状态、子进程、网络监听、异步清理的测试与夹具时；排查"本地绿、CI 红"的不确定失败时；评审测试隔离性时。选推送前命令请用 pg-delivery-checks，本技能只管隔离与可靠性设计。
---

# pg-test-reliability —— 并发与清理下的可靠测试

测试要能在项目的**真实 CI 拓扑**下成立，而不只在安静的开发机上单跑成立。
本技能拥有隔离与可靠性判断；它不替代项目的测试分层策略，也不负责挑推送前的命令清单。

**项目等价命令约定**：文中 `<项目测试命令>`、`<测试运行器并发参数>`、`<项目类型检查命令>`
按被安装项目的真实入口替换（读任务脚本/包清单/CI 配置确定），替换后写进报告。

## 真相源

- 项目的测试策略文档 —— 单元 / 覆盖率 / 期望输出 / 快照 / 浏览器 / 真实外部依赖各层选谁。
- 项目的防御模式文档 —— 生命周期、子进程、取消、清理的既有约定。
- 测试运行器配置与 CI 工作流 —— worker 数、作业切分、共享主机事实（决定叠加层数）。
- 录制型场景的夹具说明 —— 若项目有"录制/回放"目录，它有自己的摆放与命名规则。

## 步骤

1. **建模执行拓扑**（除非现行配置证明不会，否则假定这些层会重叠）：
   ① 同一测试文件内的用例；② 不同文件或 worker 进程；③ 同一作业里的独立运行器/门禁进程；
   ④ 共享同一主机的不同 CI 作业。**进程隔离不隔离主机端口、可预测文件系统路径、外部服务、
   数据库、socket、被继承的子进程。** 对每个被占用的资源写清：owner、原子分配机制、可观测的就绪信号、
   已注册的清理、静默完成信号。
2. **不要用"整包串行"掩盖单个夹具的缺失隔离**：先缩小独占作用域或改资源分配方式。
   一个串行块保护不了被另一个文件、进程、作业或主机拿走的主机资源。
3. **原子分配**：用资源 owner 自己的分配器，而不是"先探测可用、稍后再占"。
   网络夹具绑回环的临时端口（`listen(0)`）并在服务报告"正在监听"后读实际地址——**永不先扫空闲端口再绑**；
   每用例私有临时根用 `mkdtemp`，不占可预测共享路径；数据库/socket/会话/输出位置给唯一命名空间；
   必须先不存在才能创建的场景用独占创建；把**稳定录制标识**与**临时传输地址**分开，在夹具内做翻译，
   而不是逼活资源去迁就录制值。仅作解析输入或期望值的字面路径/URL 不是被占用资源，不要因为"看起来是硬编码"就改。
4. **容纳进程全局状态**：`process.env`、`cwd`、假时钟、locale 与时区、模块 mock、注册表、console 钩子、
   `globalThis`、全局请求拦截，都当**独占可变资源**。优先依赖注入或实例级适配器；必须变更时：
   记录原值是"不存在"还是"存在"、精确还原该状态、立即注册还原、把变更包在最小 `try/finally` 作用域、
   在"局部 finally 之前也可能失败"时加 `afterEach` 兜底、只拦截夹具真正拥有的那一次调用。
5. **尊重平台语义**：同一套件常在两类操作系统上跑，平台拥有的值不一定原样回来。
   把值写回去只有在断言**容忍写回失败**时才安全——用还原证明"指纹会失效"到处成立，
   用还原证明"记录仍有效"就默认了无损往返（某些文件系统的时间戳精度并不给回原值）；
   断言依赖还原值时，从**重新读取**取值而不是取记忆值。
   环境变量名大小写不敏感的平台上，`http_proxy` 与 `HTTP_PROXY` 是两个键但只有一个条目；
   句柄异步释放的平台上，rename/删除需要按实际竞争程度给**有界重试**；没有 POSIX 权限/信号语义时，
   用**显式平台跳过并写明理由**，而不是把断言在全平台弱化。优先选"处处成立"的观测方式。
6. **超时预算对照车道**：用例级超时会**覆盖**运行器默认值而不是让位于它——低于车道预算的值等于
   擅自缩减 CI 已给的时间，而同一个字面值在默认更小的主机上又是放宽。受进程创建约束的套件取车道预算；
   更紧的值必须带"为什么更紧"。hook（setup/teardown）预算随用例预算一起抬：清理同样承担竞争压力，
   只抬用例预算只是把竞争失败挪进 teardown。当**超时本身是被测对象**时，外层等待要远大于被测超时，
   否则负载而非产品决定谁先触发。
7. **在状态上同步**：固定 sleep 不是"setup 完成"或"清理结束"的证据。
   等显式就绪事件、握手、状态迁移、拥有的 promise 或外部可观察条件；用 deferred/屏障把竞态放在确定点，
   以证明相关操作真的重叠；超时只用于给等待定上界，绝不用来让断言成立；
   除非调度顺序本身就是被测的产品行为，否则不要断言依赖调度器的顺序；时间是被测对象时注入或伪造时钟，
   并在结束时恢复真时钟。
8. **清理到静默**：acquire 之后**立刻**注册清理，使断言失败也释放资源。清理要：停止新的回调/请求、
   解绑监听、还原全局钩子、终止自己拥有的工作，并**等待**子进程退出、服务关闭、worker 终止等等价完成信号。
   只调 `abort()`/`close()`/`kill()` 而不等完成信号 = 不完整清理；迟到完成可能污染其他用例时，
   要证明清理确实阻止了它。
9. **证明预期回归**：能先看到普通回归在修复前失败；新静态/语料守卫先临时注入被拒样本、观察预期失败；
   竞态用屏障证明重叠（重复执行不等于竞态测试）；端口/socket/共享路径/子进程等主机资源，
   在"跨进程隔离正是修复内容"时**并发跑独立测试进程**；夹具自带 deadline 时，先断言没有信号或超时先结束了子进程，
   再断言退出码，否则被杀的子进程会伪装成"状态不匹配"；验证外部状态、事件、文件、日志、退出与清理，
   而不是相信组件的自我报告。压力跑是补充，不是替代。
10. **拒绝掩盖型修复**（不要把下列当根因修复交付）：没搞清在等什么就加超时；加重试；把全部文件串行；
    吞掉错误或未处理的拒绝；弱化断言；把不稳定行为归一化掉；在清理或断言前加 sleep。
    例外仅在"外部提供者瞬时失败且已有文档化策略"的边界上保留有界重试；**把预算恢复到车道原本给的值
    不算掩盖**——但它必须点名在等哪段工作。

## 校准样例

- 正例（原子分配）：`server.listen(0)` 后从 `server.address()` 读端口，并等 `'listening'` 再连。
  反例（TOCTOU）：先扫一个"好像空闲"的端口写进常量，再在用例里绑定——另一进程可能已占用。
- 正例（全局态）：保存"原值是否存在"的哨兵，`finally` 里用它决定 delete 还是还原。
  反例：把 `process.env.X = ''` 当作"未设置"，下游的空串分支因此进入不同逻辑。
- 正例（平台）：把 mtime 写回只为证明指纹会失效；断言"记录仍有效"时改用重新读取的值。
  反例：断言写回的 mtime 与记忆值相等——在时间戳精度受限的文件系统上偶发失败。
- 正例（超时）：用例证明 20ms 的上限会触发，外层等待取秒级车道预算。
  反例：外层等待 50ms —— 负载决定是"上限先到"还是"外层先超时"，失败信息会指向错误的地方。
- 正例（清理）：等待子进程 `'exit'` 事件后断言退出码，并先断言无信号/无超时先结束。
  反例：`kill()` 之后立刻断言退出码——被杀与业务失败无法区分。
- 反例（掩盖）：CI 偶发失败后把用例重试 3 次、超时从 5s 提到 60s——两个改动都没说出在等什么状态。
  正例（真正的修复）：发现夹具读的是"文件存在"而不是"内容写完后关闭"，改为等写入方的完成信号。
- 反例（整包串行）：把整个套件 `sequence` 化以避免端口冲突——另一个 CI 作业仍在同一主机上抢端口。
- 边界（靠 review）：真的只有外部提供者才会瞬断时，有界重试可否保留——判据是该失败是否属于本项目可控的确定性行为。

## 验证与报告

- 先跑受影响行为的**最窄聚焦回归**：`<项目测试命令> <目标文件或用例名>`，确认选中用例数不为 0。
- 只有变更确实拥有该风险时，才追加拓扑证据：全局变更→还原证据；生命周期/子进程→静默清理证据；
  端口/socket/共享路径→并发独立进程证据；新守卫→负样本对照（红相）。
- 报告里写**确切命令与观察到的结果**（含退出码与关键断言输出）。
- 术语只允许三档：通过 / 失败 / 待定。不得把重试后通过、被跳过的用例、仍 pending 的 CI 描述成通过。
- 若结论是"这是既有 flaky，不是本次引入"，必须给出证据链（失败点、竞争资源、复现条件），而不是概率陈述。
PONYGO_EOF
  fi

  if [ ! -f "$META_DIR/skills-library/pg-upgrade-guide/SKILL.md" ]; then
    cat > "$META_DIR/skills-library/pg-upgrade-guide/SKILL.md" <<'PONYGO_EOF'
---
name: pg-upgrade-guide
description: 何时用：某变更破坏了一个仓库外可感知的面（命令行与旗标、配置文件键或其可接受值、持久化的用户数据、SDK 或线协议接口、已发布包的名称与入口），或改动了尚未发布的迁移指引已覆盖的面时，写或更新该迁移指引。内部预稳定接口且同变更已更新所有调用方时不写。
---

# pg-upgrade-guide —— 破版迁移指引

迁移指引回答一个问题：**正在跑 vT 的人，要改什么才能跑下一个版本。** 它写在引入破坏的**那次变更里**，
一经识别就写，不延到发布准备阶段。

**项目等价命令与位置约定**：文中 `<项目迁移指引校验命令>`、`<项目配对重录命令>`、`<项目链接检查命令>`
是占位；推荐的家是 `docs/upgrade-guide/v<version>/<item>/guide.md`，若项目已有迁移/升级文档目录，
改用项目等价位置并在报告里写明实际路径。

## 真相源

- 项目的文档标准 —— 迁移指引的 kind／骨架／篇幅上限归它，本文不复制具体数值。
- 引入破坏的那次变更本身（diff、相关决策记录）—— 旧行为、新行为、受影响者只能从这里取。
- 项目既有的迁移指引与校验脚本 —— 格式门禁与最大篇幅的**唯一口径**。
- 发布版本的事实来源（根包清单的版本字段或等价物）—— 决定 `<version>` 目录归谁。

## 步骤

1. **判范围：只写仓库外可观察的破坏**。典型清单：命令行与旗标、配置键及其可接受值、
   持久化的用户数据（日志、数据库、用户目录）、SDK 导出与线协议消息、已发布包的名称与入口。
   **不写**：预稳定内部接口，且其消费者在同一次变更里全部更新完。持久格式的破坏另有类型确认流程时，
   指引只写读者要做的动作，并链到那份记录。
2. **定位置与命名**：`docs/upgrade-guide/v<version>/<item>/guide.md`。
   `<version>` 取**写指引时**的根版本字段（指引描述"从该发布到下一个发布"）；
   `<item>` 用被破坏面的 kebab-case 名（如 `profile-flag-rename`）。
   每个 item 目录只放：正文、对照语言版（若项目有双语）、配对记录；不放索引、不放附件。
3. **维护规则（不是一次性写作）**：根版本未变期间，当前版本目录描述"从 vT 到当前主干"的增量；
   后续变更触到某条已覆盖的面 → **同一次变更内更新那条指引**；破坏被回滚 → 删掉指引。
   版本提升后，旧版本目录冻结；新破坏进新版本目录。**一条指引永不跨两个发布。**
4. **写 `Change`**：旧行为、新行为、谁受影响（按角色或使用形态点明，不按文件点明）。
   读者要能一眼判断"这条命中我了吗"。
5. **写 `Migration`**：有编号的步骤，点名确切文件、键、命令或符号；结尾给出**如何确认迁移成功**
   （可执行的观测，不是"应该没问题"）。机械重复的步骤收敛成脚本或一条项目命令，由指引调用。
6. **压篇幅**：超限时的去处是——外链到源码/符号而不是复述代码；把理由移进决策记录；
   把重复步骤变成脚本。**不**靠删掉失败模式、限制或所有权来瘦身。
7. **双语与配对**（若项目有此约定）：同一次变更里写对照语言版，按项目配对规则重录，别手改配对记录文件。

## 校准样例

- 正例（该写）：配置键 `profile.default` 改名为 `profile.name`，且旧键不再被接受 →
  指引写明旧键/新键、逐条迁移步骤、确认命令（读一次解析后的生效配置）。
  反例（不写）：把某个内部预稳定模块的导出改名，且同一次变更内更新了全部调用方——仓库外无人可见。
- 正例（受影响的角色写清）：破坏命中自建插件作者而非普通用户 → `Change` 点名"自建插件作者"，
  并给出插件的等价改法。反例：只写"接口有变"，读者无法自查命中。
- 反例（把理由塞进 Migration）：在步骤里解释"为什么决定重命名"——理由归决策记录，步骤只留可执行动作。
- 反例（一条跨两版）：v0.3 目录里的指引同时描述 v0.2→v0.3 与 v0.3→v0.4 的改动——读者无法确定自己处在哪一段。
- 正例（回滚即删）：破坏在发布前被回滚 → 同一变更内删掉指引，而不是留着当"历史记录"。
- 正例（确认步骤可执行）：迁移后运行 `<项目配置校验命令>`，观察输出中新键有值、旧键不再出现。
  反例：只写"确认一切正常"——不可验证的确认等于没有确认。
- 边界（靠 review）：同一发布里两个相邻破坏是否该合成一条指引——判据是读者能否独立完成迁移；
  能独立完成就分条，耦合步骤才合一。

## 验证与报告

- 跑项目机械门禁并贴输出：`<项目迁移指引校验命令>`（骨架、字段、篇幅）、
  `<项目链接检查命令>`、`git diff --check`；有双语则跑 `<项目配对重录命令>` 后确认配对状态干净。
- 逐条走一遍指引记载的迁移步骤（至少在一个临时/沙箱环境中执行），确认"确认步骤"的观测真的会出现；
  跑不通的步骤必须修指引，而不是改期望。
- 报告：指引路径、被破坏的面、受影响角色、确认迁移成功的那条命令、实际跑过的校验命令与结果。
- 不得把"指引已写"等同于"迁移已验证"：未执行过的步骤要显式标注为未验证，并点名验证 owner。
PONYGO_EOF
  fi

  if [ ! -f "$META_DIR/skills-library/pg-gc-agent-notes/SKILL.md" ]; then
    cat > "$META_DIR/skills-library/pg-gc-agent-notes/SKILL.md" <<'PONYGO_EOF'
---
name: pg-gc-agent-notes
description: 何时用：新增、审计、精简、归档、恢复或评审决策记录（Agent Note / ADR）时；新写一条记录需要检查是否取代了活动旧记录时；需要对已实施记录按"未来决策价值"做汰换、对 rejected 记录判断是否还值得留作护栏时。
---

# pg-gc-agent-notes —— 决策记录语料回收

目标是**减少活动语料而不擦掉仍能指导工作的历史**。每条都按语义判：字数与年龄只是发现候选的
线索，永不作为判定标准。也不允许"为凑配额而归档"。

**项目等价命令约定**：文中 `<项目归档封印命令>`、`<项目归档校验命令>`、`<项目文档门禁命令>`、
`<项目配对重录命令>` 按被安装项目真实入口替换（本框架实例通常为 `.meta/gates/archive-verify.sh` 的
`seal` / `check` 位置子命令）；替换后写进报告。

## 真相源

- 决策记录规则（`notes/README.md` 之类或 `.agents/notes/AGENTS.md`）—— 路径两轴、骨架、触发规则、判据。
- 归档区规则（`archived/AGENTS.md` 之类）—— 冻结语义与 manifest/封印契约。
- 当前代码、配置、派生清单、更新的决策记录、入链 —— 判断某条理由是否仍在拥有或约束什么。
- 各 lifecycle 的现行骨架要求 —— 归档/migrate 时标题时态必须与目录一致。

## 步骤

1. **读契约再判断**：先读上面四类真相源，尤其"何时该写一条"的创建判据；不要在没读现行骨架时动手改标题。
2. **新增时必做取代检查**：起草一条新记录，就触发一次**限定范围**的活动语料审计（同决策 / 同机制 /
   同被否替代）。逐条分类：完全取代 → 同一变更内处理旧条；部分取代 → 两边交叉链接、都保留；
   独立有用的理由 → 保留；已过时的提案 → 否决；不再能拦住真实误判的 rejected → 删。
   新记录若吸收了旧条的全部独有命题 → 按合并规则并入，**不把已知命中推给以后的全语料审计**。
3. **按未来价值分类**（先判生命周期，再判价值）：

   | lifecycle | 处置 |
   |---|---|
   | implemented | 只描述小 UI 调整或纯机械改动的整条**删**（并修/删入链）；理由、备选、负向保证、持久/线协议语义、归属边界、安全规则、重新引入条件仍可能指导未来 → **留活动**；实质历史决策已完成且不再指导工作、但历史理由仍值得留存 → **归档** |
   | proposed | **永不归档**：还有价值就留活动；不再值得推进就以诚实理由改为 rejected 并满足 rejected 骨架 |
   | rejected | 只作为护栏保留：落选方案仍是**诱人的、有意义的错误**、且本条说清了为何落选 → 留；想法已过时/已被取代/不再可信/拦不住重新争论 → **整条删**（并修/删入链） |

   判**决定**本身而不是它的实现机制：一次机械改名或类型抽取，也可能记录下长期的命名、兼容或归属规则。
   长度不是判据；"实现完了"也不构成删除理由。小 UI 与纯机械的删除判据**先于**留/归档判断执行。
4. **归档一个已实施条目**（按项目实际形态；有双语与配对记录时是"正文 + 对照语言 + 配对记录"三件套）：
   ① 把整组文件从 `implemented/<kind>/` 移到 `archived/<kind>/`（路径里**故意不再有** `implemented`
   段，保血缘用移动而不是复制+删除）；
   ② **正文一字不改**，只在 `Status:` 行下方插一行 `Archived: YYYY-MM-DD`，两侧语言用同一个日期；
   ③ 只为这两处元数据改动机械重录配对哈希；不翻译、不重排、不更新事实、不修区内链接
   （既有标题标点、空行布局、语言切换文案都保持原样，它们是归档对象不是待改项）；
   ④ 搜活动散文中指向它的入链：改为指向现行权威，或仅在"刻意引用历史快照"时改指归档路径，否则删掉；
   **永不**从归档件向外修链；
   ⑤ 跑 `<项目归档封印命令>`（追加式：先证明既有每个封印仍匹配，再只为新条目追加哈希），
   随后跑 `<项目归档校验命令>`（只读比对，应 `exit 0`）。
   封印后：永不编辑、移动、翻译、重排或删除该条目；它仍是合法的入链目标，但只作历史快照，不作现行权威。
5. **状态轴不许失真**：未实施的记录不进 `implemented/`；标题时态必须与目录一致（提案用将来时标题，
   迁移到已实施时改成现在时并把验收/风险折进后果节）；多类混装的记录要拆条，别让一条记录同时宣称
   "已落地"和"仍在设计"。

## 校准样例

- 正例（删）：已实施的"折叠侧栏控件"——小 UI 行为、已关闭、无人会再引用；整条删并清掉入链。
  反例（当保留理由的是长度）：因为一条记录很长就保留，或因为另一条很短就删——长度不含决策价值。
- 正例（留）：单一主目录解析器——跨产品的归属规则，未来任何"再加一个家"的提案都要被它约束。
  正例（留到条件解除）：被丢弃的图像内容块——只有在多模态支持落地时才该重新引入，这个协同条件本身就是理由。
- 正例（留 rejected 作护栏）：合并某两个包的提案——"合并更省"的诱因仍在，落选理由仍然有效。
  反例（删 rejected）：某条 rejected 的前提（旧协议/旧 UI）已不存在，留着只是让读者以为问题还活着。
- 反例（proposed 归档）：把还有价值的活提案扫进归档区——归档区只读，提案就此失活，等于悄悄否决了它。
- 正例（部分取代）：新记录承接了旧条的核心决定但旧条另有"安全边界"命题 → 交叉链接、都留。
  反例（多余地重录）：为保留候选数而新建一条重复记录，而不更新既有的 owner。
- 反例（归档时改正文）：顺势把归档件里的过时事实"修好"——破坏冻结即法律，且封印会立刻报哈希不符。
- 边界（靠 review）：机械改名类记录——决定本身就是命名规则时留，纯重排无规则时删。

## 验证与报告

- 跑 `<项目归档封印命令>`（如本次有归档）与 `<项目归档校验命令>`，再跑 `<项目文档门禁命令>`、
  `git diff --check`；有双语配对时跑 `<项目配对重录命令>` 并确认配对状态干净。
- 报告逐项清点：活动已实施记录 保留 / 删除 / 归档 各几条，rejected 保留与删除各几条，
  proposed 是否改为 rejected，以及**每一个真实边界个案**的处置与理由。
- **不要声称归档件的出链有效**：归档校验器故意不检查从冻结区向外的链接；能报的只有"入链已重定向且校验通过"。
- 不得用"已归档 N 条"当成果指标；报告要给判定依据（哪条命题不再指导工作 / 哪条仍约束未来）。
PONYGO_EOF
  fi

  if [ ! -f "$META_DIR/skills-library/pg-pr-description/SKILL.md" ]; then
    cat > "$META_DIR/skills-library/pg-pr-description/SKILL.md" <<'PONYGO_EOF'
---
name: pg-pr-description
description: 创建 PR 或在后续变更与评审轮次后同步更新 PR 描述时自动使用；规定 Motivation / Changes（含 Public-facing impact 披露）/ Testing（可见结论 + 折叠明细）/ AI Usage 四段结构与证据收据规则。
user-invocable: false
---

# pg-pr-description —— 标准化 PR 描述与 AI 使用披露

> 归属：`.meta/skills-library/` 可选模板库；按需执行 `bash .meta/skills-library/install.sh install pg-pr-description` 安装至 `.agents/skills/`。
> 权限声明：`user-invocable: false`（仅由 AI 代理在创建/更新 PR 时自动加载，不占用用户斜杠命令菜单）。

## 何时使用

- 新建 Pull Request 时（包括使用 `gh pr create --body-file` 或 GitHub API 绕过仓库 PR 模板的场景）。
- PR 在评审迭代或 rebase 改动了行为、影响面或验证方式后，同步刷新受影响的段落。

## 固定四段结构（按顺序）

1. **`## Motivation`**：一句话讲清为什么要改、解决什么缺陷或债务（可链接关联 Issue / ADR），不写实现流水账。
2. **`## Changes`**：按文件或模块分组列出实际改动点、契约变化与受影响表面；只描述本 PR 相对 base 分支的净变化。若仓库公开可见或涉及对外可感知变更（配置、CLI、文案、用户数据流向、发布产物），须在折叠区外以粗体标签 **`Public-facing impact`** 写明对外影响与披露边界（可配合 `pg-public-content-check` 核查；无对外影响则显式写“无”）。
3. **`## Testing`**：首段用 1–2 句**直接可见**的结论说清“已验证什么 + 仍未验证什么（如未覆盖平台/场景）”；随后用默认折叠的 `<details><summary>Test design and entries</summary>` 块承载详细测试设计与命令/结果明细（`</summary>` 与 `</details>` 后各留空行，确保 Markdown 正常渲染）。严禁把跳过冒充通过。
4. **`## AI Usage`**：明确披露 AI 代理在本次 PR 中的参与范围（如需求调研、代码/门禁编写、测试生成、文档更新）以及人工复核/验收环节，便于评审者校准审查重点。

## 纪律

- **拒绝空话与占位符**：不得残留 `TODO`、`[填写原因]` 或无实跑证据的“已充分测试”。
- **与代码事实一致**：修改代码后若测试命令、对外影响或改动范围变化，必须在合入前同步更新 PR 描述。
PONYGO_EOF
  fi

  if [ ! -f "$META_DIR/skills-library/pg-public-content-check/SKILL.md" ]; then
    cat > "$META_DIR/skills-library/pg-public-content-check/SKILL.md" <<'PONYGO_EOF'
---
name: pg-public-content-check
description: 当公开仓库或对外发布项目的变更涉及用户数据采集/存储/传输、产品或模型名称、外部链接、测试数据/录屏/截图、对外可见文案与配置项名称，或描述第三方插件与依赖时使用——在提交前按“准确性 × 披露边界”双问核查，并产出 PR 的 Public-facing impact 声明。
---

# pg-public-content-check —— 公开内容准确性与防泄露审查

> 归属：`.meta/skills-library/` 可选模板库；按需执行 `bash .meta/skills-library/install.sh install pg-public-content-check` 安装至 `.agents/skills/`。
> 定位：面向开源仓库或对外发布产物的通用防泄露与准确表达检查；私有内部仓库按需留空不装。

## 真相源清单

开工审查前先核对：
1. 本仓常载命约（`AGENTS.md`）与文档标准（`docs/AGENTS.md`）。
2. 变更涉及的模块 README / 配置文档 / 发布说明。
3. 本次变更的完整公开面：跟踪文件、代码注释、提交信息、分支名、PR 标题与描述、测试 fixture 与截图/录屏。

## 核心双问

对变更中新增或修改的每一条对外陈述、名称、链接与样本数据，逐一过两问：

1. **准确性（Accuracy）**：脱离内部讨论上下文的外部读者会如何理解这句话？该推断是否与实际行为一致且有实测/源码证据支撑？若行为与预期不符，改行为而非用模糊措辞遮掩。
2. **披露边界（Disclosure）**：变更是否无意夹带内部代号、未公开产品/模型名、内部主机/路径、真实用户/客户/同事信息或私有环境变量？如有，替换为合成占位符；发布状态不明确时先向发起人确认。

## 核查清单（四类高频风险）

1. **用户数据与隐私**：变更若新增或扩大数据采集、本地落盘或网络上传，须在所属模块文档单一位置写清：发什么、发往哪、触发条件、默认开关（默认开启须首句点明）以及关闭方式。
2. **非公开信息与测试样本**：示例与测试中的域名/IP/账号/路径一律使用 RFC 2606/5737 与明显合成占位符（如 `example.com`、`.test`、`192.0.2.0/24`、`user@example.com`、`/home/user`、`mock-model`）；录屏与截图须在隔离干净环境生成并在提交前复查。
3. **对外承诺与第三方描述**：不为未验证的兼容性、性能或第三方工具背书；引用外部规范优先使用公开可访问链接。
4. **提交历史卫生**：若本地未推送提交已混入敏感内容，须在推送前重写历史彻底清除（仅在后续提交删除仍会留在 git 历史中）；若已推送或发布，立即通知维护者按私有通道处理。

## 校准样例

- **拦截（应修改）**：测试 fixture 使用真实内网域名 `api.corp.internal` 或真实同事邮箱；PR 新增默认开启的遥测上报但未在文档与 `Public-facing impact` 说明关闭方式。
- **放行（不必过度审查）**：内部纯重构且不改变对外行为/配置/文档/报错文案，在 PR `Public-facing impact` 显式标注“无”即可。

## 输出与验证

- 逐条列出发现项（文件路径/位置 + 命中维度 Accuracy 或 Disclosure + 修改建议）。
- 若配合 `pg-pr-description`，同步给出可直接填入 PR `Changes` 段的 **`Public-facing impact`** 简短声明。
PONYGO_EOF
  fi

    # docs-tier/README.md：缺失时生成与模板仓库 eol 归一后逐字节一致的全量版（内容源收敛为本 heredoc 常量）
  if [ ! -f "$META_DIR/docs-tier/README.md" ]; then
    cat > "$META_DIR/docs-tier/README.md" <<'PONYGO_EOF'
# docs-tier/ —— 文档分层契约（按 tier 分类法给每个事实安一个家）

**当前状态：模板态（L2 未激活）。** v2.0 起文档治理前置：`docs/AGENTS.md` 是文档标准的家
（agent 自动加载），已在 L0 播种；本文件是 **tier 分层的契约**——升到 L2 时把它推进为
「已激活文档家清单」（判据 2.5 机械检查），填写下方每个 tier 在本项目的家。

**如何激活（升 L2 时）**：把本文件顶部的『模板态』一词所在标题改为「已激活文档家清单」，
并把下方表格「本项目家」列的 `【TODO】` 填成真实路径（已由骨架生成的标 `✓`）。

> **「原理」引用的出处**：本文的 methodology 引用指向 ponygo 框架仓库的
> `docs/methodology.md`：<https://github.com/lanhui100/ponygo/blob/main/docs/methodology.md>。
> 原理层唯一真相源在框架仓库，实例不复制——复制即漂移。

## tier 分类法（激活时填写；原理：methodology §5.1）

每一 tier 的「该承载什么 / 不该承载什么」必须写死——只写"放什么文档"的 tier 表会漂移。
家载体分工：**AGENTS.md**（agent 自动加载的治理规则）与 **README**（人读契约）不混用。

| tier | Job（该承载） | 不承载 | 本项目家（待填 / 骨架已生成标 ✓） |
|---|---|---|---|
| 常载命约 | 每次会话必载的 standing orders，1-3 行每条，链到 home | 故事/示例/复述 | `AGENTS.md` ✓（sync 投影） |
| 文档标准 | tier 分类 / 写作规则 / slop checklist | 具体文档正文 | `docs/AGENTS.md` ✓（init 播种） |
| 架构地图 | 组合、核心模块、接缝、扩展点（有序地图） | 类型细节/决策理由/状态标注 | 【TODO】 |
| 决策记录 | 活动决策（当前态现在时） | 迁移计划/验收清单 | `.agents/notes/` ✓ |
| 事故复盘 | 事故年表、证据、因果链、预防 | 教学叙事 | 【TODO，如 docs/postmortem/】 |
| how-to | 带编号验证步的操作指引 | 设计理由（→ 决策记录） | 【TODO，如 docs/cookbook/】 |
| 用户文档 | 产品面向指南 | 贡献流程/决策史 | 【TODO】 |
| 包/模块契约 | 单模块配置/语义/限制/扩展点 | 逐行注释复述 | 各包 README（L1 判据 1.9 督促补齐） |
| 生成参考 | 从源码再生成的参考 + 新鲜度门禁 | 手编生成源 | 【TODO】 |

**放置速查**：bug→事故复盘；理由→决策记录；过程→how-to；契约→模块 README；
standing orders→常载命约 + 理由链。

## slop checklist（审计清单，原理：methodology §5.4）

- 同一条规则出现在多个家（留一个家，其余链过去）；
- 叙述历史/战争故事（previously/now/no longer——状态会腐烂）；
- 实现状态标注（"implemented!"/"future:"——布局与 manifest 携带状态，散文不携带）；
- 手抄目录/逐行注释复述（源码或生成器是权威）；
- 段落墙、强调通胀（到处都是 bold = 没有强调）。

## 词数预算（doc-sync 门，L2 选装）

standing-doc 设上限，超限按 **relocate → condense → raise** 顺序处理；
上限是护栏不是压减目标，目标线下保留至少 5% 余量。
PONYGO_EOF
  fi

  # 宪法模板（若模板仓库自带则跳过；此处生成最小可填模板）
  if [ ! -f "$CONSTITUTION" ]; then
    cat > "$CONSTITUTION" <<'EOF'
# 宪法（Constitution）—— 单一真相源

> 本文件是本项目工程化命约的单一真相源。根目录 AGENTS.md / CLAUDE.md 的常载命约由本文件投影派生（`ponygo sync`），标记区 `<!-- BEGIN constitution -->` … `<!-- END constitution -->`。禁止手编投影区。

## 槽位（实例化时填写）
| 槽位 | 应填内容 |
|---|---|
| 项目名 | 【TODO: 填项目名】 |
| 一句话定位 | 【TODO: 填一句话定位】 |
| 技术栈 | 【TODO: 填技术栈】 |
| 成熟度目标 | 【TODO: 填，如 L2】 |

<!-- sync-body --><!-- 投影体起点：ponygo sync 从此锚点之后抽取（语言无关；勿删，删了回退中文标题匹配） -->

## 常载命约（Standing Orders）
1. 任何非平凡变更都要落为 `.agents/notes/` 下一条带 `## Alternatives considered` 的决策记录（程序与校准样例见 `.agents/skills/write-adr/SKILL.md`）。
2. 凡机械可查的承诺，配一条非零退出的命令；机器到不了的，显式标注"靠 review"。
3. 删除代码前先搜消费者；恢复条件立法，拒绝"以后可能用得上"式怀旧。
4. 每个事实一个家：文档治理规则的家是 `docs/AGENTS.md`（agent 自动加载），人读契约是 README——写文档先找它的家，不另起炉灶；改行为/契约的那次提交同步更新对应文档（same-commit，dsh 实证）。
5. 编码前先读规范：动手修改代码前先加载并遵循本项目编码与文档规范（`docs/AGENTS.md` 及项目自建的 `docs/core-guidelines/`），而非留到提交前才自审；凡脚本可查的新规同提交配门禁（G.3）。

## 停止线
槽位未填时本文件为模板态：sync 投影的是**引导内容（bootstrap）**而非命约——指引 AI agent 完成填槽与首篇决策；槽位填妥重跑 sync 后引导自动被命约替换。成熟度目标（meta.yaml level）是硬上限，达到前不抢跑下一档。
EOF
  fi

  # 门禁资产 A1/A2/A4 随骨架落地（「交付即接线」；只写缺失项 + chmod +x）。
  # A3 的落点取决于 core.hooksPath（可能是 husky 目录），故不在此生成——见 ensure_gate_wiring。
  write_gate_assets
}

