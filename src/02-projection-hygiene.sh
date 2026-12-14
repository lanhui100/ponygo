# ---------- 投影同步（constitution → AGENTS.md / CLAUDE.md） ----------
# 初始引导（bootstrap）：宪法槽位未填（模板态）时投影的临时内容。
# 受众是进入仓库的 AI coding agent——进场即有治理指引，由 agent 自己完成填槽、
# 重投影、写第一篇 ADR；槽位填妥后重跑 sync，标记区整体替换为常载命约，引导自动消失。
bootstrap_body() {
cat <<'PONYGO_EOF'
> ⚠️ 本节是 **ponygo 初始引导（bootstrap）**：`.meta/constitution/constitution.md` 槽位未填期间的临时投影。槽位填妥并重跑 `ponygo sync` 后，本节自动被常载命约整体替换——无需手删，也不要手编本标记区。

你是进入本仓库的 AI coding agent。本项目采用 ponygo 工程化治理（治理根 `.meta/` + `.agents/`）。**在开始任何业务任务之前，先一次性完成治理引导**：

0. **建载体**：若不在 git 仓库（`git rev-parse --is-inside-work-tree` 失败），先 `git init` 并提交骨架——版本派生、提交边界、"同一次变更"的锚定、L2 钩子挂载，全部依赖 git；无 git 则治理时序在物理上不可判定。
1. **填宪法槽位**：读 `.meta/constitution/constitution.md`，替换全部 `【TODO: …】`——项目名（取仓库名）、一句话定位（读 README/源码推断，不确定就给草案并原地注明"草案，待人确认"）、技术栈（从 manifest 推断：package.json / go.mod / pyproject.toml / Cargo.toml 等）、成熟度目标（默认填 `2`）。Mission 节的 level TODO 填同一值。
2. **重投影**：运行 `ponygo sync`——本引导自动被常载命约替换。
3. **第一篇决策**：照 `.agents/skills/write-adr/SKILL.md` 落第一条 ADR（建议主题 `adopt-ponygo-governance`，class: `process`），并把 `.meta/meta.yaml` 的 `level` 改为 `1`。
4. **文档有家（v2.0 起）**：确认骨架已生成 `docs/AGENTS.md`（文档标准的家，agent 自动加载）与根 `README.md`（人读契约）；有包/模块目录（packages/crates/src）则给每个包补 `README.md`（config/semantics/limitations）或列入 `.meta/docs-tier/exemptions` 豁免——这是 L1 判据 1.9，init 只播种 AGENTS.md 自动加载层，包文档按实例语言自行补齐。
5. **自证**：运行 `ponygo status`——**无 FAIL 且无 WARN 才算引导完成**（WARN 指向治理卫生缺口：非 git 仓库 / 根目录游离计划文档 / 缺 .gitignore，逐项按提示修）。
6. **日常**：每次非平凡变更**先 ADR 后代码**（先于或同一提交，按 write-adr 技能判触发），改行为/契约的那次提交**同步更新对应文档**（same-commit，dsh 实证）；随时 `ponygo audit` 体检，或**用户要求治理审查**时用 `governance-review` 技能跑全面体检。升级路径见各目录 README（L1 文档有家 → `docs/AGENTS.md`，L2 门禁 → `.meta/gates/README.md`，L2 文档分层激活 → `.meta/docs-tier/README.md`，L3 技能 → `.agents/skills/README.md`）。建议节奏（非硬门禁）：每 N 个功能提交或用户点名时跑一次文档面复检（新鲜度/对应性抽查）。

若用户明确表示本项目不需要治理（一次性原型 / 纯实验），运行 `ponygo retire --level off` 并录一条 decision 说明。
PONYGO_EOF
}

# ---------- canonical 投影（单一实现：do_sync 写入 与 2.6 校验共用，F1） ----------
# 模板态判定（TODO 槽位未填）：投影体选择为 bootstrap，而不是常载命约。
projection_is_bootstrap() {
  [ -f "${CONSTITUTION:-.meta/constitution/constitution.md}" ] && grep -q 'TODO:' "${CONSTITUTION:-.meta/constitution/constitution.md}"
}

# projection_body：求 constitution 的 canonical 投影体并写到 stdout（**字节保真，不做转义**）。
#   全文件含 TODO:（模板态）→ bootstrap_body()——不能只判截断后的 body，槽位在「## 常载命约」之前
#     （模板态不再拒绝投影，而是投影初始引导，见 revisions/accepted/2026-08-31-bootstrap-projection.md）
#   否则 <!-- sync-body --> 锚点之后（语言无关，EXTERNAL-001 P1-3）；无锚点回退中文
#     「## 常载命约」标题（兼容旧模板）。槽位表与头部 H1 均被跳过。
#   空体（仅空白）→ source 错误。
# 返回 0 = 有投影体；非 0 = source 错误。**本函数不 die**：status/audit 的 --json 路径必须能闭合，
# 错误分类交调用方（sync → die 给修法；2.6 → vl_fail 进 FAIL 清单）。
projection_body() {
  local const="${CONSTITUTION:-.meta/constitution/constitution.md}"
  [ -f "$const" ] || return 1
  local body=""
  if grep -q 'TODO:' "$const"; then
    body=$(bootstrap_body)
  elif grep -q '<!-- sync-body -->' "$const"; then
    body=$(awk 'BEGIN{ok=0} /<!-- sync-body -->/{ok=1; next} ok' "$const")
  else
    body=$(awk 'BEGIN{ok=0} /^## 常载命约/{ok=1} ok' "$const")
  fi
  [ -n "${body//[[:space:]]/}" ] || return 1
  printf '%s\n' "$body"
}

# canonical 块序列化（唯一格式）：BEGIN / <body> / END。块内正文的末尾空行只由本函数
# （= 投影体本身）决定——checker 不得单侧 trim/补空行（EOL 归一仅限比较时的 \r）。
canonical_block() { # <body>
  printf '%s\n%s\n%s\n' "$SYNC_BEGIN" "$1" "$SYNC_END"
}

# 整行哨兵判定（写入与校验共用）：inline marker（行内出现）不算，独占整行才算；
# 行尾 \r 归一——CRLF 文件不得被当成「无哨兵」（P2-4 已知缺陷的另一半）。
projection_marker_count() { # <file> <sentinel> → 整行匹配计数
  awk -v s="$2" '{ l=$0; sub(/\r$/, "", l) } l==s { n++ } END { print n+0 }' "$1"
}
projection_marker_line() { # <file> <sentinel> → 首个整行匹配的行号（0 = 无）
  awk -v s="$2" '{ l=$0; sub(/\r$/, "", l) } l==s { print NR; found=1; exit } END { if (!found) print 0 }' "$1"
}
projection_block_body() { # <file> <begin_ln> <end_ln> → 块内正文（\r 归一；不裁剪任何行）
  awk -v a="$2" -v b="$3" 'NR>a && NR<b { sub(/\r$/, ""); print }' "$1"
}

# projection_resolve_target <path>：穿透符号链接，打印真实写入路径（不存在的路径原样打印）。
#
# 为什么必须穿透（2026-12-14）：`CLAUDE.md -> AGENTS.md` 是常见实例布局（同一份常载命约
# 两处可见，避免两份独立副本各自漂移）。projection_write 的 mv 原子替换会把**链接本身**
# 换成普通文件——一次 sync 之后链接静默消失，两个文件从此成为各自演化的副本。
# 解析规则：逐跳 readlink，相对目标按链接所在目录拼接；超过 40 跳视为链环拒绝
# （与 Linux 内核对 ELOOP 的上限同值，不是随手取的数）。
projection_resolve_target() { # <path> → 真实路径（非链接原样输出；链环/不可解析 → 非零）
  local p="$1" t="" n=0
  while [ -L "$p" ]; do
    t=$(readlink "$p" 2>/dev/null) || return 1
    [ -n "$t" ] || return 1
    case "$t" in
      /*) p="$t" ;;
      *)  p="$(dirname "$p")/$t" ;;
    esac
    n=$((n + 1))
    [ "$n" -le 40 ] || return 1
  done
  printf '%s\n' "$p"
}

# projection_write <target> <body>：把 canonical 块写进 target（写入路径的唯一实现）。
#   · 无标记区：整块追加（文件末行无换行时先补一个 \n，避免把用户末行粘进 BEGIN）
#   · 恰一对合法标记区：只替换块内正文，块外用户字节逐行原样保留（顺序不变）
#   · 标记区结构损坏（缺 END / 重复 / 倒序）：不猜、不写，返回非零交调用方报「手工清理」
#   · target 是符号链接：写到链接的真实目标，**保留链接本身**（见 projection_resolve_target）；
#     解析失败（链环）→ 不写、返回非零（不静默把链接换成普通文件）
# body 走 stdin（`-`）交给 awk，**禁用 `awk -v body=`**：-v 会解释反斜杠转义
# （\n、\t、\\ 等被吃掉，PF-18 字节不保真——spec-ponygo-v0-v1.1.md P2-4 已知缺陷）。
projection_write() {
  local name="$1" target="$1" body="$2"
  local begin="$SYNC_BEGIN" end="$SYNC_END"
  if [ -L "$name" ]; then
    target=$(projection_resolve_target "$name") || {
      printf 'ponygo: %s 是符号链接但无法解析（链环）——投影未写入；修好该链接（或改成普通文件）后重跑 sync\n' "$name" >&2
      return 1
    }
  fi
  if [ ! -f "$target" ]; then
    canonical_block "$body" > "$target"
    return $?
  fi
  local b_cnt e_cnt b_ln e_ln sync_tmp
  b_cnt=$(projection_marker_count "$target" "$begin")
  e_cnt=$(projection_marker_count "$target" "$end")
  if [ "$b_cnt" = "0" ] && [ "$e_cnt" = "0" ]; then
    [ -n "$(tail -c 1 "$target" 2>/dev/null)" ] && printf '\n' >> "$target"
    { canonical_block "$body"; printf '\n'; } >> "$target"
    return 0
  fi
  if [ "$b_cnt" != "1" ] || [ "$e_cnt" != "1" ]; then
    printf 'ponygo: %s 的标记区结构损坏（BEGIN %s 个 / END %s 个——须各恰 1 个）；投影不修结构，未写入 → 手工清理：只保留一对 BEGIN/END 后重跑 sync\n' \
      "$target" "$b_cnt" "$e_cnt" >&2
    return 1
  fi
  b_ln=$(projection_marker_line "$target" "$begin")
  e_ln=$(projection_marker_line "$target" "$end")
  if [ "$e_ln" -le "$b_ln" ]; then
    printf 'ponygo: %s 的标记区结构损坏（END 行 %s 在 BEGIN 行 %s 之前）；投影不修结构，未写入 → 手工清理：把 END 移到 BEGIN 之后后重跑 sync\n' \
      "$target" "$e_ln" "$b_ln" >&2
    return 1
  fi
  sync_tmp=$(mktemp "${target}.tmp.XXXXXX" 2>/dev/null || echo "${target}.tmp.$$")
  if printf '%s\n' "$body" | awk -v b="$begin" -v e="$end" '
    FILENAME == "-" { bodytext = bodytext $0 "\n"; next }
    {
      line = $0; cmp = line; sub(/\r$/, "", cmp)
      if (cmp == b) { print line; printf "%s", bodytext; inblk = 1; next }
      if (cmp == e) { print line; inblk = 0; next }
      if (inblk) next
      print
    }
  ' - "$target" > "$sync_tmp"; then
    mv -f "$sync_tmp" "$target" || { rm -f "$sync_tmp"; return 1; }
  else
    rm -f "$sync_tmp"
    return 1
  fi
  return 0
}

# ---------- 残留投影 WARN（sync 侧 P0-1 + status 侧 P1-7：同一实现、同一文案） ----------
# 命中条件三件同时成立：① 宪法已填槽（模板态不判定——模板态的 BEGIN 块本就是 bootstrap 应投影
# 的内容）② ai-surface 未开启（off / 值非法 / 未声明）③ 根 AGENTS.md / CLAUDE.md 仍含 BEGIN 哨兵块。
# 为什么必须喊：投影开关关了但旧哨兵块还在 = AI 工具仍载入陈旧常载命约，声明与事实双面。
# 为什么也挂在 status（P1-7，2026-11-11）：`retire --level off` 只改声明，若只有 sync 报警，
# 人得先想起来跑一次 sync 才见告警——等于把「发现残留」依赖在「记得跑 sync」上。
# 不自动删：静默改用户文件比留下显式指引更糟（清理是人的决定）。
# 机读面（P1-10）：命中的文件名进 RESID_PROJ_FILES（空格分隔），由 JSON 的 warnings 块消费。
RESID_PROJ_FILES=""
warn_residual_projection() {
  local res_f=""
  if [ -f "$CONSTITUTION" ] && projection_is_bootstrap; then return 0; fi
  case "$(ai_surface_state)" in on) return 0 ;; esac   # 声明 on = 投影是承诺，不属残留
  for res_f in AGENTS.md CLAUDE.md; do
    [ -f "$res_f" ] || continue
    grep -qF -- "$SYNC_BEGIN" "$res_f" 2>/dev/null || continue
    case " ${RESID_PROJ_FILES} " in
      *" $res_f "*) : ;;
      *) RESID_PROJ_FILES="${RESID_PROJ_FILES}${RESID_PROJ_FILES:+ }$res_f" ;;
    esac
    warn "WARN 残留投影：$res_f 仍含 '$SYNC_BEGIN' … '$SYNC_END' 哨兵块，但投影已关闭（ai-surface 未开启）→ 旧常载命约仍会被 AI 工具载入；请**手工删除**该文件里的这段标记区（或整文件），sync 不会替你删。"
  done
  return 0
}

do_sync() {
  # 投影体门控（P0-1，2026-11-11）：两种宪法形态两套语义——
  #   模板态（宪法含 `TODO:`）→ **永远**投影 bootstrap 引导：onboarding 是填槽的前置，与 AI 开关无关
  #     （否则新实例连「请先填槽」的指引都拿不到，引导链在第一跳就断）。
  #   填槽态 → 常载命约属 AI 适配载荷，**默认关**（命约 5）：仅显式 `ai-surface: on` 才投影；
  #     缺键 / off / 值非法 → 不投影 + 一行说明；若根文件仍留 BEGIN constitution 哨兵块 → WARN 残留
  #     （不自动删：静默改用户文件比留下显式指引更糟）。
  # 开关读取走 ai_surface_state（与 1.9b/2.6 同一真源），归一规则见其注释；不得出现
  # 「status 说 off、sync 照投影」的双面。
  local as_state=""
  as_state=$(ai_surface_state)
  if [ -f "$CONSTITUTION" ] && projection_is_bootstrap; then
    : # 模板态：bootstrap 引导照常投影（下方 info 会说明形态）
  elif [ "$as_state" != "on" ]; then
    case "$as_state" in
      off)     info "ai-surface: off（显式 opt-out）→ 跳过 AGENTS.md / CLAUDE.md 投影（未生成任何 AI 投影文件；要启用写 ai-surface: on）。" ;;
      invalid) info "ai-surface 值非法（仅 on|off，按未声明处理）→ 视为关闭，跳过投影（要启用写 ai-surface: on）。" ;;
      *)       info "ai-surface 未声明 → 视为关闭，跳过投影（要启用写 ai-surface: on）。" ;;
    esac
    # 残留投影 WARN：判定与文案全在 warn_residual_projection（status 侧 P1-7 复用同一份，
    # 禁第二处字面量——两处各写一份文案，迟早一处改了另一处没改）。
    warn_residual_projection
    return 0
  fi
  [ -f "$CONSTITUTION" ] || die "无 $CONSTITUTION，无法投影"
  local body=""
  body=$(projection_body) || die "constitution 缺投影体锚点（<!-- sync-body --> 或「## 常载命约」节）或投影体为空，无法投影"
  if projection_is_bootstrap; then
    info "宪法槽位未填（模板态）：投影初始引导（bootstrap）。槽位填妥后重跑 'ponygo sync' 自动替换为常载命约。"
  fi
  local target
  for target in AGENTS.md CLAUDE.md; do
    if ! projection_write "$target" "$body"; then
      return 1
    fi
    info "已投影 → $target"
  done
}

# ---------- 治理卫生 WARN（status 与 audit 双挂；形状可查、价值靠 review，不改退出码） ----------
# 五条机械 WARN：非 git 仓库 / 根目录游离计划文档 / git 仓库内无 .gitignore /
# 文档新鲜度启发式（v2.1）/ 未来日期决策文件（v2.1）。
# "先 ADR 后代码"的时序不可机械判（语义，靠 review 用 git log 校准）——机械锁的是时序的可判定性载体。
# ---------- 决策登记探测（docs-tier opt-out / 替代治理形态适配） ----------
# docs-tier decision：.agents/notes/** 下文件名含 docs-tier 的 decision（任何 lifecycle/class）
docs_tier_decision_exists() {
  [ -d "$DECISIONS_DIR" ] || return 1
  find "$DECISIONS_DIR" -type f -name '*docs-tier*.md' -print -quit 2>/dev/null | grep -q .
}

# 适配决策：.agents/notes/**/process/*alt-governance*.md（status/audit 的 WARN 完成判据）
alt_gov_decision_exists() {
  [ -d "$DECISIONS_DIR" ] || return 1
  find "$DECISIONS_DIR" -type f -path '*/process/*alt-governance*.md' -print -quit 2>/dev/null | grep -q .
}

# 已检出替代治理形态但未登记适配决策 → WARN（报告性，不改退出码）；登记后静默
warn_adaptation_pending() {
  if [ -z "$(detect_alt_gov_hits)" ]; then return 0; fi
  if alt_gov_decision_exists; then return 0; fi
  printf 'ponygo: WARN 适配决策未登记（完成判据：落一条 .agents/notes/**/process/*alt-governance*.md；任务书见 .meta/adaptation/alt-governance.md）\n' >&2
  return 0
}

# ---------- D5：revisions/ 轨道冻结守卫（只读报告；WARN-only，不改退出码/不进 hit） ----------
# 语义（Wave-2 契约 §D5）：框架轨道 `revisions/` 自冻结提交起不得再变——新决策一律落
# `.agents/notes/`。守卫只回答一个问题：冻结提交之后，`revisions/` 的**决策记录**有没有变。
# 判定对象 = `revisions/**/*.md`，但**排除 `revisions/README.md`**：README 是轨道契约载体
# （豁免口径/读法），补文档口径不属于"重开轨道"——与 A1 对 notes 的 README/AGENTS 豁免同源；
# 不排除的话，任何一次口径维护都会让守卫永久 WARN（假报警，噪音把真变更淹掉）。
# 判据：`git log <冻结提交>..HEAD --name-only -- 'revisions/**/*.md' ':(exclude)revisions/README.md'`
#   为空 → 冻结成立；非空 → WARN 并逐条列出（含「轨道已冻结，新决策请落 .agents/notes/」）。
# 环境不可判定（非 git 仓 / 冻结提交不在历史 / git 查询失败）→ SKIPPED：**不计入 PASS**，
#   不冒充 PASS、也不判 FAIL（退出码不受影响）。
# 只读纪律：只跑 git 只读查询（log/cat-file/rev-parse），不执行任何仓库脚本；零新旗标。
REVISIONS_FREEZE_COMMIT="cbc6f15"
REV_STATUS=""; REV_DETAIL=""
audit_revisions_frozen() { # 0=PASS 1=WARN 2=SKIPPED；结果写 REV_STATUS/REV_DETAIL
  REV_STATUS=""; REV_DETAIL=""
  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    REV_STATUS="skipped"; REV_DETAIL="非 git 仓库"; return 2
  fi
  if ! git cat-file -e "${REVISIONS_FREEZE_COMMIT}^{commit}" 2>/dev/null; then
    REV_STATUS="skipped"; REV_DETAIL="冻结提交 ${REVISIONS_FREEZE_COMMIT} 不在当前历史（浅克隆或历史被重写）"; return 2
  fi
  local out="" rc=0
  out=$(git log "${REVISIONS_FREEZE_COMMIT}..HEAD" --name-only --pretty=format: \
          -- 'revisions/**/*.md' ':(exclude)revisions/README.md' 2>/dev/null) || rc=$?
  if [ "${rc:-0}" -ne 0 ]; then
    REV_STATUS="skipped"; REV_DETAIL="git log 查询失败（rc=$rc）"; return 2
  fi
  out=$(printf '%s\n' "$out" | sed '/^[[:space:]]*$/d' | sort -u)
  if [ -z "$out" ]; then REV_STATUS="pass"; return 0; fi
  REV_STATUS="warn"; REV_DETAIL="$out"; return 1
}

# 打印 D5 守卫结果（audit 报告段调用；PASS 一行、WARN 逐条、SKIPPED 明说不计入 PASS）
audit_revisions_report() {
  # 框架专属轨道：普通实例无 revisions/ 时 not-applicable，静默退场且不查询父仓历史。
  [ -d revisions ] || return 0
  audit_revisions_frozen || true
  case "$REV_STATUS" in
    pass)
      echo "revisions/ 轨道冻结：自冻结提交 ${REVISIONS_FREEZE_COMMIT} 起无新增/改动"
      ;;
    warn)
      printf 'ponygo: WARN revisions/ 轨道已冻结，新决策请落 .agents/notes/ —— 自 %s 起仍有变更：\n' "$REVISIONS_FREEZE_COMMIT" >&2
      printf '%s\n' "$REV_DETAIL" | sed 's/^/ponygo: WARN   /' >&2
      ;;
    *)
      printf 'ponygo: WARN revisions/ 轨道冻结检查 SKIPPED（%s）——不计入 PASS\n' "${REV_DETAIL:-不可判定}" >&2
      ;;
  esac
  return 0
}

warn_governance_hygiene() {
  # 1. 治理根已建但不在 git 仓库内（版本派生/提交边界/钩子挂载全部悬空）
  if { [ -d "$META_DIR" ] || [ -d "$AGENTS_RUNTIME_DIR" ]; } && \
     ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    printf 'ponygo: WARN 治理根已建但不在 git 仓库内——版本派生/提交边界/钩子挂载全部悬空 → git init（bootstrap 第 0 步）\n' >&2
  fi
  # 2. 根目录游离计划文档（实施计划的家是 .agents/notes/proposed/）
  local p
  for p in *.md; do
    [ -e "$p" ] || continue
    case "$p" in
      plan.md|Plan.md|PLAN.md|plan-*.md|plan_*.md|*-plan.md|*_plan.md|PLAN*.md|Implementation*.md|IMPLEMENTATION*.md|ROADMAP*.md|Roadmap*.md|roadmap*.md)
        printf 'ponygo: WARN 根目录游离计划文档：%s → 实施计划的家是 .agents/notes/proposed/（## Proposal + ## Acceptance criteria），迁移后删除游离件\n' "$p" >&2 ;;
    esac
  done
  # 3. git 仓库内无 .gitignore
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1 && [ ! -f .gitignore ]; then
    printf 'ponygo: WARN git 仓库内无 .gitignore——构建产物/编辑器噪声将裸放进版本库 → 建 .gitignore\n' >&2
  fi
  # 4. 文档新鲜度启发式（v2.1）：近 5 提交大改代码而非-notes 文档零动 → 提示跑文档面复检。
  # 计数排除 `.agents/notes/`——ADR 不算"文档更新"，否则"代码+ADR、无用户文档"永远静默
  # （实证：ponyllm 8f37827 类提交）。纯重构/内部改动误报可忽略；只 WARN 不改退出码（P6）。
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1 && git rev-parse --verify HEAD >/dev/null 2>&1; then
    local recent_src="" recent_doc=""
    recent_src=$(git log --format= --name-only -5 HEAD 2>/dev/null | grep -E '\.(rs|ts|py|go|java|cs|rb|php)$' | head -1 || true)
    recent_doc=$(git log --format= --name-only -5 HEAD 2>/dev/null | grep -E '(\.md$|AGENTS\.md$)' | grep -v '^\.agents/notes/' | head -1 || true)
    if [ -n "$recent_src" ] && [ -z "$recent_doc" ]; then
      printf 'ponygo: WARN 近 5 提交有代码变更但无（非-notes）文档更新——改了用户可见行为/契约请同步对应文档的家（same-commit）；纯重构忽略（启发式，非门禁）\n' >&2
    fi
  fi
  # 5. 未来日期决策文件（v2.1）：文件名日期晚于今天 → 提示核对（笔误或计划前置）。
  # `date -d` 可用才判（与 1.6 同款诚实条款）；只 WARN 不 FAIL。
  if [ -d "$DECISIONS_DIR" ] && date -d @0 '+%Y' >/dev/null 2>&1; then
    local today f b d8 future_n=0 future_names=""
    today=$(date '+%F')
    while IFS= read -r -d '' f; do
      b="${f##*/}"
      [ "$b" = "README.md" ] || [ "$b" = "AGENTS.md" ] && continue
      d8="${b:0:10}"
      if printf '%s\n' "$d8" | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' && [[ "$d8" > "$today" ]]; then
        future_n=$((future_n+1)); [ "$future_n" -le 3 ] && future_names="${future_names}${b}；"
      fi
    done < <(find "$DECISIONS_DIR" -type f -name '*.md' -print0 2>/dev/null)
    if [ "$future_n" -gt 0 ]; then
      printf 'ponygo: WARN 有 %s 个决策文件日期晚于今天（如：%s）→ 核对是笔误还是计划前置；前者改名，后者无妨（启发式，非门禁）\n' "$future_n" "${future_names%;}" >&2
    fi
  fi
}

# ---------- 门禁分层报告（P7 分层强制原理操作化；audit 调用，报告性非硬判据） ----------
# dsh 实证：pre-commit（秒级）→ pre-push（10秒级）→ CI（分钟级）三层各抓各的；
# 本地窄、CI 全，两层跑同样检查 = 白付延迟。时间经济性是"值不值"（P6），只报告不 FAIL。
gate_layers_report() {
  local local_layer=0 med_layer=0 remote_layer=0
  local hp="" cf="" f
  # 远端层（分钟级 CI）：跨平台探测
  for cf in .github/workflows .gitlab-ci.yml bitbucket-pipelines.yml azure-pipelines.yml .drone.yml Jenkinsfile ci; do
    [ -e "$cf" ] && remote_layer=1 && break
  done
  # 本地层（秒级 pre-commit）：hooksPath 非空钩子 / lefthook / pre-commit / husky
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    hp=$(git config core.hooksPath 2>/dev/null)
  fi
  if { [ -n "$hp" ] && [ -d "$hp" ] && [ -n "$(ls -A "$hp" 2>/dev/null)" ]; } || \
     [ -e lefthook.yml ] || [ -e .pre-commit-config.yaml ] || [ -e .husky ]; then
    local_layer=1
  fi
  # 中继层（10秒级 pre-push）：hooksPath 下有 pre-push / lefthook 声明 pre-push
  if { [ -n "$hp" ] && [ -f "$hp/pre-push" ]; } || \
     { [ -e lefthook.yml ] && grep -q 'pre-push' lefthook.yml; }; then
    med_layer=1
  fi
  echo ""
  echo "===== 门禁分层参考（P7 时间经济性，dsh 实证） ====="
  printf '  本地层 pre-commit（秒级）：%s\n' "$([ "$local_layer" = "1" ] && echo 有 || echo 无)"
  printf '  中继层 pre-push（10秒级）：%s\n' "$([ "$med_layer" = "1" ] && echo 有 || echo 无)"
  printf '  远端层 CI（分钟级）：%s\n' "$([ "$remote_layer" = "1" ] && echo 有 || echo 无)"
  echo "  每层只抓该层性价比最高的缺陷：本地窄、CI 全，两层跑同样检查 = 白付延迟（P7）。"
  [ "$local_layer" = "0" ] && echo "  → 缺本地层：建议补秒级 pre-commit（格式/空白/快速 lint 子集），让高频问题提交时就拦住，而非等 CI 跑分钟级。"
  [ "$med_layer" = "0" ] && echo "  → 缺中继层：按需补 10 秒级 pre-push（如 typecheck/全量 lint），作为推送前的次级过滤。"
  [ "$remote_layer" = "0" ] && echo "  → 缺远端层：建议加最小 CI（聚合门），守住跨提交的全仓质量矩阵。"
  echo "  注：分层是「值不值」的价值判断（P6）——小项目只上 CI 也合法；本表仅机械探测形状、供 review 参考。"
}

# ---------- meta.yaml 违例键告警（合法键仅 level / ai-surface / docs-tier；status 与 audit 双挂同一函数） ----------
warn_meta_violations() {
  [ -f "$META_YAML" ] || return 0
  local bad
  # 判定前剥 \r：CRLF 环境下合法键不得被误报（V2 的 \r 防御）
  # docs-tier 只在值为小写 on/off 时合法（新键从严，不继承 ai-surface 的 Off 大小写先例；
  # 引号/非法值/空值 → 违例键 WARN，不新增解析分支）。
  bad=$(sed 's/\r$//' "$META_YAML" | grep -vE '^[[:space:]]*(#|$)' | grep -vE '^(level|ai-surface):|^docs-tier:[[:space:]]*(on|off)$')
  [ -n "$bad" ] || return 0
  printf 'ponygo: WARN meta.yaml 含非法键（合法键仅 level / ai-surface / docs-tier(值仅小写 on|off)，且须顶格无缩进）：\n' >&2
  printf '%s\n' "$bad" | sed 's/^/ponygo: WARN   /' >&2
}

# 投影哨兵（单一真值，F9）：do_sync 写入/替换标记区、verify_ladder 的 2.6 判据、observe 的替代形态
# 文案共用同一对常量——**禁止**在别处重抄字面量（第二真值 = 判据与实现漂移的源头）。
SYNC_BEGIN='<!-- BEGIN constitution -->'
SYNC_END='<!-- END constitution -->'

