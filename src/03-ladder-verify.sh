# ---------- 级自洽验证（status 调用；判据唯一真源：maturity-ladder.md §5） ----------
# 验级基准：无条件验 min(声明级,2) 及以下全部判据；声明 L3+ 的自证提示由 cmd_status 保留输出。
VL_FAILS=""
# F8：JSON 只收**稳定 id**（判据号，如 2.4 / 1.10），不收自由文本；无编号的老文案归 "other"。
VL_FAIL_IDS=""
vl_fail() { # <文案>
  VL_FAILS="${VL_FAILS}  - $1"$'\n'
  local _id=""
  _id=$(printf '%s' "$1" | sed -n 's/^\([0-9][0-9]*\.[0-9][0-9]*\).*/\1/p' | head -n1)
  [ -n "$_id" ] || _id="other"
  case " ${VL_FAIL_IDS} " in
    *" $_id "*) : ;;                        # 去重：同一判据号只出现一次
    *) VL_FAIL_IDS="${VL_FAIL_IDS}${VL_FAIL_IDS:+ }$_id" ;;
  esac
}

# ---------- 2.6 canonical 投影新鲜度（判据唯一实现；verify_ladder 的 ai-surface: on 分支调用） ----------
# 顺序（契约 F1）：先判结构，结构合法才比正文；AGENTS.md 与 CLAUDE.md 各自判，任一失败即 FAIL。
# 文案纪律：缺失/无块/空块可建议 `bash ponygo sync`；重复/倒序只建议手工清理（投影不修结构）；
# source 错误（constitution 无可抽取投影体）只给 source 修法，不承诺 `ponygo sync` 可修。
# 只读：不写任何文件；CLAUDE.md 为 symlink 时按读取内容判。失败一律走 vl_fail（id 恒为 2.6，
# 不新增 2.6b），**不 die**——status/audit --json 的单行 JSON 与 exit 字段必须照常收口。
verify_26_projection() {
  local body="" body_ok=1 want="" got="" f=""
  local b_cnt="" e_cnt="" b_ln="" e_ln=""
  body=$(projection_body) || body_ok=0
  if [ "$body_ok" != "1" ]; then
    vl_fail "2.6 已声明 ai-surface: on 但 constitution 无可抽取的投影体（<!-- sync-body --> 锚点后为空，且无「## 常载命约」节）→ 修 source：补投影体后再判"
    return 0
  fi
  want=$(printf '%s' "$body" | tr -d '\r')
  for f in AGENTS.md CLAUDE.md; do
    if [ ! -f "$f" ]; then
      vl_fail "2.6 已声明 ai-surface: on 但根 $f 不存在（无 AI 常载命约投影）→ 补救：bash ponygo sync"
      continue
    fi
    b_cnt=$(projection_marker_count "$f" "$SYNC_BEGIN")
    e_cnt=$(projection_marker_count "$f" "$SYNC_END")
    if [ "$b_cnt" = "0" ] || [ "$e_cnt" = "0" ]; then
      vl_fail "2.6 已声明 ai-surface: on 但根 $f 缺投影哨兵块（BEGIN $b_cnt 个 / END $e_cnt 个——未投影或哨兵被删）→ 补救：bash ponygo sync"
      continue
    fi
    if [ "$b_cnt" != "1" ] || [ "$e_cnt" != "1" ]; then
      vl_fail "2.6 已声明 ai-surface: on 但根 $f 哨兵块不成对（BEGIN $b_cnt 个 / END $e_cnt 个——须各恰 1 个；重复哨兵不由投影修复）→ 手工清理：只保留一对 BEGIN/END"
      continue
    fi
    b_ln=$(projection_marker_line "$f" "$SYNC_BEGIN")
    e_ln=$(projection_marker_line "$f" "$SYNC_END")
    if [ "$e_ln" -le "$b_ln" ]; then
      vl_fail "2.6 已声明 ai-surface: on 但根 $f 哨兵块顺序颠倒（BEGIN 行 $b_ln / END 行 $e_ln；倒序不由投影修复）→ 手工清理：把 END 移到 BEGIN 之后"
      continue
    fi
    got=$(projection_block_body "$f" "$b_ln" "$e_ln")
    if [ -z "$(printf '%s' "$got" | tr -d '[:space:]')" ]; then
      vl_fail "2.6 已声明 ai-surface: on 但根 $f 投影区为空（BEGIN…END 之间无内容）→ 补救：bash ponygo sync"
      continue
    fi
    if [ "$(printf '%s' "$got" | tr -d '\r')" != "$want" ]; then
      vl_fail "2.6 已声明 ai-surface: on 但根 $f 的投影块正文与 constitution canonical 投影不一致（正文漂移）→ 补救：bash ponygo sync"
    fi
  done
  return 0
}

verify_ladder() {
  local lv="$1"
  VL_FAILS=""
  VL_FAIL_IDS=""
  # L1_JUDGED=1 仅表示本次真的进入 L1 判据；L0 / 未跑 ladder 均不得宣称 L1 已验证。
  L1_JUDGED=0
  # 2.5 条件判据状态（Q1=A）：DT_OFF=1 → 结论行改写为"2.1–2.4 PASS；2.5 未启用"；
  # DT_SKIP=1 → 未声明 docs-tier（2.5 不计入 PASS，WARN 催声明）。
  DT_OFF=0; DT_SKIP=0
  # 2.6 条件判据状态（F9，完全仿 2.5）：AS_OFF=1 → 显式 opt-out（结论禁写「全部 PASS」）；
  # AS_SKIP=1 → 未声明 ai-surface（2.6 不计入 PASS，WARN 催声明）。
  AS_OFF=0; AS_SKIP=0; AS_WHY=""
  # 1.9b 条件子项状态（C3，与 2.6 同一开关 ai-surface）：AS19_SKIP=1 → off 或未声明 →
  # 根 AGENTS.md 索引链不计入 PASS，结论行把 "1.1–1.9 PASS" 改写为 "1.1–1.8 PASS；1.9b SKIPPED…"。
  AS19_SKIP=0; AS19_WHY=""; AS19_JUDGED=0
  # 归一后不匹配 ^[0-5]$ → 只验 L0、报 0.4 FAIL、跳过 L1/L2（不对未验证值做算术比较）
  local validated=0
  case "$lv" in
    0|1|2|3|4|5) validated=1 ;;
  esac
  # P1-1（2026-11-11）：level_verified = 本次真的判过的最高档位（0 = 只判了 L0）。
  # 与 level_declared 严格分离：声明 L5 也只验到 min(声明,2)，**未验证 ≠ 通过**——
  # 绝不因声明高而抬高本值（诚实条款；JSON 与人类结论行「已声明 Lx，仅验证到 Ly」同源）。
  VL_VERIFIED_LEVEL=0
  # 日期合法性探测：GNU date 可用才机械判 1.6 日期，否则降级"靠 review"（P6 诚实条款）
  local DATE_OK=0
  date -d @0 '+%Y' >/dev/null 2>&1 && DATE_OK=1
  local verified_range="L0"
  local f rel slashes b d8 st stline rest sep reason_body lc d

  # ---- L0（0.1-0.5）----
  [ -d "$META_DIR" ] || vl_fail "0.1 .meta/ 缺失 → 跑 'ponygo init'"
  [ -f "$META_YAML" ] || vl_fail "0.2 .meta/meta.yaml 缺失 → 跑 'ponygo init' 或手工建"
  grep -q '^level:' "$META_YAML" 2>/dev/null || vl_fail "0.3 meta.yaml 缺 level 字段 → 补一行 'level: 0'"
  [ "$validated" = "1" ] || vl_fail "0.4 level 取值非法（归一后：${lv:-空}）→ meta.yaml 的 level 改为 0-5 单个整数（不支持行内注释/缩进/其它形态）"
  # 0.5 最小文档家播种（v2.0）：docs/AGENTS.md 是文档标准的家（agent 自动加载）
  [ -f "docs/AGENTS.md" ] || vl_fail "0.5 缺最小文档家 docs/AGENTS.md（文档标准的家，agent 自动加载）→ 跑 'ponygo init' 生成，或手工建（tier 分类 + 写作规则 + slop checklist）"

  if [ "$validated" = "1" ]; then
    # ---- 框架门资产漂移（P0-4，2026-11-11）：不随声明级开关，门资产被改写即判 ----
    # 判据编号沿用既有门禁段（2.1）：门资产漂移 = 「有实质门禁」的**字节前提**被破坏——
    # 一个被改写的 adr-verify.sh 仍然「有实质内容」，形状判据照样绿，故必须按字节判。
    # 语义边界（契约冻结）：**只**对框架不可变门资产（A1/A2/A4/A6/A7）判 FAIL；其余 universe 文件
    # （README / AGENTS / SKILL）漂移仍是 status/audit 的 WARN 观察项，不改退出码。
    # 数据来源 = skeleton_drift 的分类结果（唯一漂移口径，禁第二份比对实现）；未判定时
    # （SKEL_CMP_OK≠1）不判——「没判过」≠「零漂移」（P6 诚实条款）。
    if [ "${SKEL_CMP_OK:-0}" = "1" ] && [ -n "${SKEL_GATE_DRIFT_LIST:-}" ]; then
      vl_fail "2.1 框架门资产漂移（可能被替换）：${SKEL_GATE_DRIFT_LIST} → 恢复原字节（git restore <该文件>）或跑 'ponygo upgrade apply' 刷新为内嵌模板副本；门资产是框架不可变资产，实例侧不编辑"
    fi

    # ---- L1（1.1-1.9，声明级 ≥1 时验；决策计数排除集 {README.md, AGENTS.md, *.zh.md}）----
    # 判据范围诚实条款：本命令的机械影子覆盖 1.1–1.9；1.10（必含 ## Alternatives considered）
    # 由判定真源 .agents/skills/write-adr/verify-note.sh 判定，本命令不重复实现（P9）。
    if [ "$lv" -ge 1 ]; then
      L1_JUDGED=1
      verified_range="L0-L1"
      VL_VERIFIED_LEVEL=1   # P1-1：L1 判据本次真的跑过（判成 FAIL 也算判过；「判过」≠「通过」）
      [ -d "$DECISIONS_DIR" ] || vl_fail "1.1 .agents/notes/ 缺失 → 建 notes/ 与四态子目录"
      local n_dec=0
      n_dec=$(count_decisions)
      [ "${n_dec:-0}" -gt 0 ] || vl_fail "1.2 无决策记录（排除 README.md / AGENTS.md / *.zh.md）→ 写第一篇 ADR 落 proposed/ 或 implemented/"
      # 1.3 顶层目录 ⊆ 四态封闭集（路径即标签，杂项目录即违例）
      while IFS= read -r d; do
        case " $LIFECYCLES " in *" $d "*) ;; *)
          vl_fail "1.3 notes/ 顶层目录越界：$d → 只允许 proposed/implemented/rejected/archived（移走或改名）"
        ;; esac
      done < <(find "$DECISIONS_DIR" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null)
      # 1.4 二级目录 ⊆ 六类封闭集 ∪ classes.local 实例扩展
      local classes_all="$CLASSES $(extra_classes | tr '\n' ' ')"
      while IFS= read -r d; do
        case " $classes_all " in *" $d "*) ;; *)
          vl_fail "1.4 二级目录越界：$d → 只允许 feature/bug-fix/simplification/architecture/process/testing（领域扩展请写入 notes/classes.local）"
        ;; esac
      done < <(find "$DECISIONS_DIR" -mindepth 2 -maxdepth 2 -type d -printf '%f\n' 2>/dev/null)
      # 1.5 每个决策 .md 恰好位于 {lifecycle}/{class}/ 两级（深度 1-2 与 ≥4 均违例；README 豁免）
      local n15=0 names15=""
      while IFS= read -r -d '' f; do
        rel="${f#"$DECISIONS_DIR"/}"
        slashes="${rel//[!\/]/}"
        if [ "${#slashes}" -ne 2 ]; then
          n15=$((n15+1)); [ "$n15" -le 3 ] && names15="${names15}${rel}；"
        fi
      done < <(find "$DECISIONS_DIR" -type f -name '*.md' ! -name 'README.md' ! -name 'AGENTS.md' -print0 2>/dev/null)
      [ "$n15" -eq 0 ] || vl_fail "1.5 有决策文件未恰好位于 {lifecycle}/{class}/ 两级（如：${names15%;}）→ 移到 {lifecycle}/{class}/ 下"
      # 1.6 文件名格式 + 日期合法性（README 豁免；date 不可用时在结论行降级标注）
      local n16=0 names16="" n16d=0 names16d=""
      while IFS= read -r -d '' f; do
        b="${f##*/}"
        [ "$b" = "README.md" ] || [ "$b" = "AGENTS.md" ] && continue
        if ! printf '%s\n' "$b" | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}-.+\.md$'; then
          n16=$((n16+1)); [ "$n16" -le 3 ] && names16="${names16}${b}；"
        elif [ "$DATE_OK" = "1" ]; then
          d8="${b:0:10}"
          date -d "$d8" >/dev/null 2>&1 || { n16d=$((n16d+1)); [ "$n16d" -le 3 ] && names16d="${names16d}${b}；"; }
        fi
      done < <(find "$DECISIONS_DIR" -type f -name '*.md' -print0 2>/dev/null)
      [ "$n16" -eq 0 ] || vl_fail "1.6 文件名不符合 yyyy-mm-dd-topic.md（如：${names16%;}）→ 按日期前缀规范改名"
      [ "$n16d" -eq 0 ] || vl_fail "1.6 日期不合法（如：${names16d%;}）→ 改为真实存在的 yyyy-mm-dd"
      # 1.7 Status 首词（trim、剥 \r、区分大小写）与所在 lifecycle 一致；archived/ 下 implemented/archived 均判过；README 豁免
      # 1.7b（与判定真源 verify-note.sh 同步，2026-11-09）：rejected 必须带一行理由——
      #   `rejected` 之后跟分隔符（— / - / : 任一），且**剥掉分隔符与空白后**剩余正文 ≥2 字节
      #   （纯分隔符 / 纯 ASCII 标点 = 没有理由，如 `Status: rejected ——`）。豁免口径同真源：
      #   archived/（冻结）、README.md/AGENTS.md（循环内已跳过）、*.zh.md（双语配对，不独立判）。
      # 为什么影子必须跟：1.10 当年的事故形态就是「真源判、CLI 不判」→ status 打全绿而 A1/A4 红，
      #   报告面与判据面错位（同一仓两个结论）。故两道面共用同一批关键字（缺一行理由 / 缺 ## Decision）。
      local n17=0 n17r=0 names17="" names17r=""
      while IFS= read -r -d '' f; do
        b="${f##*/}"
        [ "$b" = "README.md" ] || [ "$b" = "AGENTS.md" ] && continue
        rel="${f#"$DECISIONS_DIR"/}"
        lc="${rel%%/*}"
        stline=$(sed -n 's/\r$//;s/^Status:[[:space:]]*//p' "$f" 2>/dev/null | head -n1)
        st=$(printf '%s\n' "$stline" | awk '{print $1}')
        st="${st%:}"   # 粘写冒号分隔符（Status: rejected: 理由）剥尾随冒号再比目录，与真源同口径
        if [ -z "$st" ]; then
          n17=$((n17+1)); [ "$n17" -le 3 ] && names17="${names17}${b}(缺 Status:行)；"
        elif [ "$lc" = "archived" ]; then
          if [ "$st" != "implemented" ] && [ "$st" != "archived" ]; then
            n17=$((n17+1)); [ "$n17" -le 3 ] && names17="${names17}${b}(Status: $st)；"
          fi
        elif [ "$st" != "$lc" ]; then
          n17=$((n17+1)); [ "$n17" -le 3 ] && names17="${names17}${b}(Status: $st)；"
        fi
        # 1.7b rejected 理由（计数独立：与 1.7 的 Status 漂移是不同成因，合并会丢掉补救动作）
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
              # 正文 = 剥掉 ASCII 空白/标点（含 - 与 :）与 em dash 后的剩余字节（与真源同一口径）：
              # `Status: rejected ——` / `--` / `:` 这类纯分隔符必须归零，分隔符本身不是理由。
              reason_body=$(reason_body_of "$rest")
              if [ "$sep" != "1" ] || [ "$(printf '%s' "$reason_body" | wc -c | tr -d ' ')" -lt 2 ]; then
                n17r=$((n17r+1)); [ "$n17r" -le 3 ] && names17r="${names17r}${b}；"
              fi
              ;;
          esac
        fi
      done < <(find "$DECISIONS_DIR" -type f -name '*.md' -print0 2>/dev/null)
      [ "$n17" -eq 0 ] || vl_fail "1.7 Status 首词与所在目录不符（如：${names17%;}）→ 改 Status 首词与所在 lifecycle 一致（archived/ 允许 implemented 或 archived）"
      [ "$n17r" -eq 0 ] || vl_fail "1.7 rejected 缺一行理由（如：${names17r%;}）→ Status 行补「rejected — <为何否决>」（剥掉分隔符 —/-/: 与空白后剩余正文 ≥2 字节；纯分隔符/纯标点不算理由；判据与 verify-note.sh 同源）"
      # 1.8 正文骨架与 lifecycle 匹配（README 豁免；archived 冻结豁免）：
      # proposed/rejected 必须含 ## Proposal 且无现在时 ## Decision；
      # implemented 必须含现在时 ## Decision（迁移即改写），且禁止提案时代标题
      #   （英文 ## Proposal/## Plan/## Migration plan/## Acceptance criteria 按边界匹配；
      #    中文 提案/计划/迁移计划/验收标准/验收/风险/待办 按**前缀**匹配——中文标题无词间空格，
      #    边界匹配会让 `## 验收清单`/`## 风险与缓解`/`## 待办事项` 等复合词全部放行，等于开个洞）。
      # 围栏口径（Wave-2 §D2）：全部标题判定走 heading_outside_fence——**围栏内的标题不算在场**，
      # 否则把 `## Decision` 塞进示例代码块即可骗过影子（与真源同一实现口径）。
      # 与真源 verify-note.sh 同文案关键字：「缺 ## Decision」「提案时代标题」。
      local n18=0 n18d=0 names18="" names18d=
      # B023：存量基线进入判据面（**逐文件**豁免 criterion=1.8 的存量条目）。
      # 只在基线可用（存在、未过期、expires_at 可解析）时生效；否则按全量判定并打一行 WARN。
      # 粒度诚实：本命令按 (file, criterion) 豁免，比真源 verify-note.sh 的 (criterion,file,明细)
      # 指纹更粗——同一文件换一种 1.8 违例在这里会被一并豁免，但 A1/A4 仍按指纹拒绝。
      local bl_ok=0 bl_skip=0 bl_set=" " bl_rel18=""
      if baseline_18_files; then bl_ok=1; bl_set="$BASELINE_18_SET"; fi
      while IFS= read -r -d '' f; do
        b="${f##*/}"
        [ "$b" = "README.md" ] || [ "$b" = "AGENTS.md" ] && continue
        rel="${f#"$DECISIONS_DIR"/}"
        lc="${rel%%/*}"
        if [ "$bl_ok" = "1" ]; then
          bl_rel18="$DECISIONS_DIR/$rel"
          case "$bl_set" in
            *" $bl_rel18 "*) bl_skip=$((bl_skip+1)); continue ;;
          esac
        fi
        case "$lc" in
          implemented)
            if ! heading_outside_fence "$f" '## Decision([[:space:]]|$)'; then
              n18d=$((n18d+1)); [ "$n18d" -le 3 ] && names18d="${names18d}${b}；"
            fi
            if heading_outside_fence "$f" '## (Proposal|Plan|Migration plan|Acceptance criteria)([[:space:]]|$)' \
               || heading_outside_fence "$f" '## (提案|计划|迁移计划|验收标准|验收|风险|待办)'; then
              n18=$((n18+1)); [ "$n18" -le 3 ] && names18="${names18}${b}(implemented 含提案时代标题)；"
            fi ;;
          proposed|rejected)
            if ! heading_outside_fence "$f" '## Proposal([[:space:]]|$)'; then
              n18=$((n18+1)); [ "$n18" -le 3 ] && names18="${names18}${b}($lc 缺 ## Proposal)；"
            elif heading_outside_fence "$f" '## Decision([[:space:]]|$)'; then
              n18=$((n18+1)); [ "$n18" -le 3 ] && names18="${names18}${b}($lc 含现在时 ## Decision)；"
            fi ;;
        esac
      done < <(find "$DECISIONS_DIR" -type f -name '*.md' ! -name 'README.md' -print0 2>/dev/null)
      [ "$n18d" -eq 0 ] || vl_fail "1.8 implemented 缺 ## Decision（迁移即改写：现在时 Decision 必须在场，如：${names18d%;}）→ proposed→implemented 迁移时把 ## Proposal 改写为 ## Decision"
      if [ "$bl_skip" -gt 0 ]; then
        printf 'ponygo: WARN 判据 1.8：%s 条存量违例由存量基线覆盖（.meta/notes-baseline.json，到期 %s）——本命令按文件豁免，真源 verify-note.sh 仍按指纹校验（A1/A4）\n' \
          "$bl_skip" "$BASELINE_18_EXPIRES" >&2
      fi
      [ "$n18" -eq 0 ] || vl_fail "1.8 正文骨架与 lifecycle 不匹配（如：${names18%;}）→ proposed/rejected 用 ## Proposal（将来时），implemented 用现在时 ## Decision；implemented 含提案时代标题（英文或中文等价）即 FAIL"
      # 1.9 文档有家（v2.0）：docs/AGENTS.md 存在（文档标准的家）+ 根 AGENTS.md 含 docs/AGENTS.md 索引链
      # + 包/模块文档覆盖（每个包目录有 AGENTS.md 或 README.md，或列入 .meta/docs-tier/exemptions 豁免）
      [ -f "docs/AGENTS.md" ] || vl_fail "1.9 缺文档标准家 docs/AGENTS.md（agent 自动加载）→ 补 docs/AGENTS.md（tier 分类 + 写作规则 + slop checklist）"
      # 1.9b 根 AGENTS.md 索引链 = **条件子项**（C3：fail-closed 仅当声明 ai-surface，与 2.6 同一开关）：
      #   ai-surface: on          → 声明即承诺：根 AGENTS.md 缺失或无 docs/AGENTS.md 字面链 = 1.9 FAIL；
      #   ai-surface: off / 未声明 → 1.9b SKIPPED（不计入 PASS；WARN 催声明，结论行由 AS19_SKIP 改写）。
      # 为什么挂开关而不是无条件判：不生成 AI 投影的实例（off/未声明）没有「常载入口」这个对象，
      # 无条件判等于要求一个不存在的载体；但一旦声明 on（承诺有 AI 常载面），缺文件静默 PASS 就是假绿
      # ——旧实现 `[ -f ] && ! grep -q` 恰是这个漏洞（缺文件 → 条件为假 → 不报错 → 静默通过）。
      # 判定面（勿低估）：1.9b 由**本函数**判——`ponygo status` 与 `ponygo audit` 共用 verify_ladder，
      # 两者都会报 1.9 FAIL；不是"只有 status 才判"。
      local ai19_state=""
      ai19_state=$(ai_surface_state)
      case "$ai19_state" in
        on)
          AS19_JUDGED=1   # 1.9b 真被判过（判成 FAIL 也算判过）→ JSON coverage 才可写 verified 1.1-1.9
          if [ ! -f "AGENTS.md" ]; then
            vl_fail "1.9 已声明 ai-surface: on 但根 AGENTS.md 不存在（声明即承诺：AI 常载入口缺位，docs/AGENTS.md 索引链无处安放）→ 补救：跑 'ponygo sync' 生成根 AGENTS.md 与 CLAUDE.md"
          elif ! grep -q 'docs/AGENTS.md' "AGENTS.md"; then
            vl_fail "1.9 根 AGENTS.md 未链到文档标准家 docs/AGENTS.md → 加一行索引（'文档标准 → docs/AGENTS.md'，重跑 'ponygo sync' 自动带）"
          fi
          ;;
        off)
          AS19_SKIP=1; AS19_WHY="ai-surface: off（显式 opt-out）"
          printf 'ponygo: WARN ai-surface: off（显式 opt-out）→ 1.9b SKIPPED——根 AGENTS.md 索引链不计入 PASS；想启用 AI 常载面请把 meta.yaml 改为 ai-surface: on\n' >&2
          ;;
        invalid)
          # 有值但归一后不是 on|off（如 `ai-surface: yes`）：不得静默当"没写"——旧文案说"缺 ai-surface"
          # 而文件里明明有值，属误导（且静默失去 fail-closed）。按未声明处理 + 明说值非法。
          AS19_SKIP=1; AS19_WHY="ai-surface 值非法（仅 on|off）"
          printf 'ponygo: WARN ai-surface 值非法（仅 on|off，收到：%s）→ 按未声明处理，1.9b SKIPPED——根 AGENTS.md 索引链不计入 PASS；改为 ai-surface: on|off\n' \
            "$(sed -n 's/^ai-surface:[[:space:]]*//p' "$META_YAML" 2>/dev/null | head -n1 | tr -d '\r' | tr -d '[:space:]')" >&2
          ;;
        *)
          AS19_SKIP=1; AS19_WHY="未声明 ai-surface"
          printf 'ponygo: WARN 未声明 ai-surface（meta.yaml 缺 ai-surface: on|off）→ 1.9b SKIPPED——根 AGENTS.md 索引链不计入 PASS；想启用 AI 常载面请加 ai-surface: on\n' >&2
          ;;
      esac
      # 1.9c 包文档覆盖：探测常见包根（packages/crates/src 的直接子目录），每个须有 AGENTS.md 或 README.md 或入豁免清单
      local pkg_root="" pkg_d="" pkg_missing=0 pkg_names="" exempt_file=".meta/docs-tier/exemptions"
      for pkg_root in packages crates src; do
        [ -d "$pkg_root" ] || continue
        while IFS= read -r pkg_d; do
          b="${pkg_d##*/}"
          # 豁免清单：每行一个包名，# 起注释
          if [ -f "$exempt_file" ] && grep -qx "$b" <(sed 's/\r$//' "$exempt_file" | grep -vE '^[[:space:]]*(#|$)'); then
            continue
          fi
          if [ ! -f "$pkg_d/AGENTS.md" ] && [ ! -f "$pkg_d/README.md" ]; then
            pkg_missing=$((pkg_missing+1))
            [ "$pkg_missing" -le 3 ] && pkg_names="${pkg_names}${pkg_d}；"
          fi
        done < <(find "$pkg_root" -mindepth 1 -maxdepth 1 -type d 2>/dev/null)
      done
      [ "$pkg_missing" -eq 0 ] || vl_fail "1.9 包文档缺失（如：${pkg_names%;}）→ 每包补 AGENTS.md 或 README.md（config/semantics/limitations），或列入 .meta/docs-tier/exemptions 豁免"
    fi

    # ---- L2（2.1-2.4，声明级 ≥2 时验；声明 L2 即视为已承诺钩子）----
    if [ "$lv" -ge 2 ]; then
      verified_range="L0-L2"
      VL_VERIFIED_LEVEL=2   # P1-1：L2 判据本次真的跑过（同上：判过 ≠ 通过）
      # 2.1 gates/ 有实质文件（README/.gitkeep 占位不计分）
      # W3-B/W6：无有效内容（空白行/# 注释行之外无内容）的文件不算实质门禁
      local g21=0 g21f=""
      while IFS= read -r -d '' g21f; do
        if file_has_content "$g21f"; then g21=1; break; fi
      done < <(find "$META_DIR/gates" -type f ! -name 'README.md' ! -name '.gitkeep' -print0 2>/dev/null)
      [ "$g21" = "1" ] || vl_fail "2.1 gates/ 无实质门禁文件（README/.gitkeep 与空文件不计）→ 放第一个非零退出的门禁脚本"
      # 2.2 代理判据：*.sh 过 bash -n；真判据（--help / 空样本非零拒绝）靠人工补验
      local sh_bad=0 shf=""
      while IFS= read -r -d '' f; do
        bash -n "$f" 2>/dev/null || { sh_bad=1; [ -z "$shf" ] && shf="$f"; }
      done < <(find "$META_DIR/gates" -type f -name '*.sh' -print0 2>/dev/null)
      [ "$sh_bad" = "0" ] || vl_fail "2.2 门禁脚本语法错误：$shf → 修语法；并人工补真判据（'<gate> --help' / 空样本须非零拒绝）"
      # 2.3 负样本 spec（*.spec.*）：先查存在性，再逐门查同 Stem/同语言配对。
      # 执行判据是 opt-in 的 `ponygo audit --run-specs`——只读命令不执行仓库脚本
      # （设计约束"判定优先只读"，见文件头）。
      # W2/W6：无有效内容的 `*.spec.*` 不计入（README/.gitkeep 的既有排除口径扩到「空文件」，
      # 且「空」按**有效行**判定：空白行与 # 注释行不算内容——空 spec 证明不了任何拒绝语义）。
      local sp23=0 sp23f=""
      while IFS= read -r -d '' sp23f; do
        if file_has_content "$sp23f"; then sp23=1; break; fi
      done < <(find "$META_DIR/gates" -type f -name '*.spec.*' -print0 2>/dev/null)
      [ "$sp23" = "1" ] || vl_fail "2.3 gates/ 无负样本 spec（*.spec.*）→ 配一个证明门会拒绝非法样本的 spec（推荐 *.spec.sh 自检脚本，用 'ponygo audit --run-specs' 验证）"
      local pair23_txt="" pair23_igf="" pair23_instance=0
      while IFS= read -r -d '' pair23_igf; do
        is_framework_gate "${pair23_igf##*/}" && continue   # 框架门资产不算实例门（名单派生自 UPGRADE_UNIVERSE）
        file_has_content "$pair23_igf" && pair23_instance=$((pair23_instance+1))
      done < <(find "$META_DIR/gates" -maxdepth 1 -type f \
          \( -name '*.sh' -o -name '*.ps1' \) ! -name '*.spec.*' -print0 2>/dev/null)
      # 2.3 形状 + 静态配对（P0-2/P0-3，2026-11-11）：三条 AND，缺任一条即 FAIL——
      #   ① 仓内有 ≥1 个非空 *.spec.*；
      #   ② L2 至少要有 1 个**实例门**（框架随 init 交付的 A1/A4/A6/A8 不算：那是框架侧证据，每个实例
      #      都有，计进来 2.3 就永远免判——旧实现 `pair23_instance > 0 &&` 正是这个短路）；
      #   ③ 每个实例门的同名 spec 含**拒绝断言**（至少一处 `exit [1-9]` / `return [1-9]`）：
      #      只 `exit 0` 的 spec 跑起来恒绿，证明不了门会拒绝非法样本（零断言 = 零证据）。
      if [ "$pair23_instance" -eq 0 ]; then
        vl_fail "2.3 L2 需至少 1 个实例门（当前实例门数 0；框架门 A1/A4/A6/A8 不计实例门）→ 放你的第一个实例门：.meta/gates/<name>.sh（违规输入须非零退出，依据 .meta/gates/README.md）+ 同名负样本 spec <name>.spec.sh（含至少一条 exit 1 拒绝断言）"
      else
        if ! pair23_txt=$(check_gate_spec_pairing); then vl_fail "2.3 gate_spec_missing 实例门缺同名负样本 spec：${pair23_txt}"; fi
        local sp23_rf="" sp23_rbad=0 sp23_rfirst=""
        # P1-9（2026-11-11）：① 证据判定走 spec_reject_assertion（剔除注释与字符串——`# 违规必须
        # exit 1`、`echo "… exit 1"` 一律不算证据）；② 扫描面收窄为 paired_spec_files（只查与门配对的
        # spec，含框架门自带 spec）——纯正向 smoke spec 不导致 2.3 误 FAIL。
        while IFS= read -r sp23_rf; do
          [ -n "$sp23_rf" ] || continue
          spec_reject_assertion "$sp23_rf" && continue
          sp23_rbad=$((sp23_rbad+1)); [ -z "$sp23_rfirst" ] && sp23_rfirst="$sp23_rf"
        done < <(paired_spec_files)
        [ "$sp23_rbad" -eq 0 ] || vl_fail "2.3 spec 无拒绝断言（至少一条违规→非零，且证据须是代码，注释/echo 字符串不算）：${sp23_rbad} 个配对 spec 缺 exit/return [1-9]（如 ${sp23_rfirst}）→ 在 spec 里补一条「违规输入必须被门拒绝」的断言，例：if bash <gate> --bad; then echo 门未拒绝; exit 1; fi"
      fi
      # 2.4 「本地层已接 ADR 门」六条 AND（§6.6 / §7 F1+F3+F5 / maturity-ladder.md §2.4）：
      #   ① hooksPath 已设 ② 归一化目录可达（F6：~ 展开）③ 该目录内 pre-commit 存在且可执行
      #   ④ 哨兵区间逐字节等于规范块（EOL 归一，F3）⑤ 块起始行 < 首个顶层 exit/exec 行
      #   （位置判据：块在 exit/exec 之后 = 永不执行 = 假绿）⑥ <root>/.meta/gates/adr-verify.sh 存在
      # 实现只在 gate_24_probe 一处（status 的接线报告复用同一口径）；失败文案按因分支（F5）。
      # 仅在 git 仓库内判定——非 git 目录读到的全局配置与本项目无关，视为未设（防假 PASS）。
      # 判据加强的缘由（R3/R5/F3）：非可执行钩子被 git 静默忽略；一行注释/`echo`/`|| true`/
      # `if false; then … fi`/注释掉调用行都能骗过「有调用行即可」的旧判据——故改为逐字节比对规范块。
      if ! gate_24_probe; then
        vl_fail "2.4 本地层未接 ADR 门：${G24_CAUSE} → 补救：${G24_FIX}"
      fi
      # 2.5 文档分层激活（v2.4 起为条件判据，Q1=A）：docs-tier: on|off 显式声明；未声明=SKIP+WARN 催声明。
      # 状态机：undeclared=SKIP+WARN；off=显式 opt-out（结论禁写"全部 PASS"）；on+TODO 残留=FAIL；
      #        off+已激活=矛盾 WARN；undeclared+已激活=PASS（实际做到优先于声明）。
      # 声明载体：meta.yaml 的 docs-tier: 键（顶格，值仅小写 on/off；引号/非法值走 warn_meta_violations
      #       白名单告警，且**不得激活状态机**——值读取只剥 \r，不剥引号/空白，严格匹配 on|off）。
      local docs_tier="" dt_state="undeclared" dt_active=0 dt_todo=0
      # 只剥 \r（CRLF 防御，与 warn_meta_violations 同）；值前空白已由 sed 的 [[:space:]]* 吃掉，
      # 值内/尾部空白、引号**全部保留** → case 严格 on|off，任何变体落默认支走未声明，
      # 与白名单"引号/非法值=非法键 WARN"一致（P1-1：引号/空白变体不得兑现 on/off 语义）。
      docs_tier=$(sed -n 's/^docs-tier:[[:space:]]*//p' "$META_YAML" 2>/dev/null | head -n1 | tr -d '\r')
      case "$docs_tier" in
        on)  dt_state="on" ;;
        off) dt_state="off" ;;
        *)   dt_state="undeclared" ;;  # 缺键/空/畸形值（含引号/空白变体）——已由 warn_meta_violations 白名单 WARN，这里按未声明处理
      esac
      if [ -f "$META_DIR/docs-tier/README.md" ] && grep -q '## 已激活文档家清单' "$META_DIR/docs-tier/README.md"; then
        dt_active=1
      fi
      if [ -f "$META_DIR/docs-tier/README.md" ] && grep -q '【TODO】' "$META_DIR/docs-tier/README.md"; then
        dt_todo=1
      fi
      case "$dt_state" in
        on)
          # 已声明 on：文档分层必须已激活且无 TODO 残留，否则 FAIL（声明即承诺，不得空心）
          if [ "$dt_active" = "0" ]; then
            vl_fail "2.5 已声明 docs-tier: on 但文档分层未激活：.meta/docs-tier/README.md 仍是模板态 → 把标题改为 '## 已激活文档家清单' 并填写本项目的 tier 家清单"
          elif [ "$dt_todo" = "1" ]; then
            vl_fail "2.5 已声明 docs-tier: on 但家清单仍含 【TODO】 残留 → 填完各 tier 的家再判定已激活（TODO 残留=声明空心）"
          fi
          ;;
        off)
          # 显式 opt-out：2.5 不判 FAIL；结论行由 DT_OFF 改写为"2.1–2.4 PASS；2.5 未启用"。
          # 与事实矛盾（实际已激活）时 WARN 催对齐，不判 FAIL。
          # spec §3.3：off 是显式 opt-out，须录一条 decision（对齐 retire 的"退级须录 decision"指引式，非硬校验）
          DT_OFF=1
          # wave-5：假提示修复——已登记 `*docs-tier*` decision 时静默（提示的目的已达成）
          if ! docs_tier_decision_exists; then
            printf 'ponygo: 提示 docs-tier: off 是显式 opt-out——建议录一条 decision（.agents/notes/implemented/process/）说明为何不上文档分层（对齐 retire 的退级须录 decision 纪律）\n' >&2
          fi
          if [ "$dt_active" = "1" ]; then
            printf 'ponygo: WARN docs-tier: off 但 .meta/docs-tier/README.md 已含「已激活文档家清单」——声明与事实矛盾，请对齐（去掉 off 或退回模板态）\n' >&2
          fi
          ;;
        *)
          # 未声明：SKIP + WARN 催声明；实际已激活则 PASS（做到优先于声明），不 WARN。
          if [ "$dt_active" = "1" ]; then
            : # 实际做到优先于声明 → PASS，且不 WARN
          else
            printf 'ponygo: WARN 未声明 docs-tier（meta.yaml 缺 docs-tier: on|off）→ 2.5 SKIPPED 不计入 PASS；想启用文档分层请加 docs-tier: on\n' >&2
            DT_SKIP=1
          fi
          ;;
      esac

      # 2.6 AI 常载命约已投影且新鲜（F9 结构 + F1 新鲜度；完全仿 2.5 的三态条件判据）：
      #   undeclared → SKIP + WARN（不计入 PASS，退出码不变——既有实例不得转红）
      #   off        → 显式 opt-out（结论行禁写「全部 PASS」）
      #   on         → 根 AGENTS.md **与** CLAUDE.md 的哨兵块须结构合法，且块正文等于
      #                constitution 的 canonical 投影（projection_body/canonical_block 单一真源，
      #                = do_sync 写标记区用的同一实现，禁第二副本）。本判据只读、不投影。
      local ai_state=""
      # 开关值读取收敛到 ai_surface_state（与 1.9b 同一读取真源，禁第二副本）
      ai_state=$(ai_surface_state)
      case "$ai_state" in
        on)
          verify_26_projection
          ;;
        off)
          # 显式 opt-out：不判 FAIL；结论行由 AS_OFF 改写（不得出现「全部 PASS」）
          AS_OFF=1
          ;;
        invalid)
          # 值非法已在 L1 段（1.9b）打过「值非法」WARN——这里只记 SKIP，不重复误导文案
          AS_SKIP=1; AS_WHY="ai-surface 值非法（仅 on|off）"
          ;;
        *)
          printf 'ponygo: WARN 未声明 ai-surface（meta.yaml 缺 ai-surface: on|off）→ 2.6 SKIPPED 不计入 PASS；想启用 AI 常载命约请加 ai-surface: on\n' >&2
          AS_SKIP=1; AS_WHY="未声明 ai-surface"
          ;;
      esac
    fi

  fi

  if [ -n "$VL_FAILS" ]; then
    VL_VERDICT="fail"
    echo ""
    echo "级自洽验证：未通过（声明 $(fmt_level "$lv")）——以下判据 FAIL："
    printf '%s' "$VL_FAILS"
    return 1
  fi

  # F2 fail-closed：--run-specs 的两态必须体现在结论行上——「真跑通过」与「证据不足」不得同文案。
  # 证据不足（0 spec / 全部自报 SKIPPED / 递归护栏拦截）时，结论行**不得**出现「机械判据全部 PASS」
  # （SKIPPED 不计入 PASS 是硬契约），故整行改为「未判定」并显式标注未验证（调用方据此 exit 3）。
  if [ "${SPEC_UNVERIFIED:-0}" = "1" ]; then
    VL_VERDICT="unverified"
    echo ""
    # A：有 spec 自报 SKIPPED 时必须显式给「N 真跑通过 / M 未验证（SKIPPED）」；
    # 只有全部 spec 都真跑通过（SPEC_VERIFIED=1）时结论行才可写「已真跑并通过」。
    if [ "${SPEC_RUN_SKIP:-0}" -gt 0 ]; then
      echo "级自洽验证：未判定（机械判据无 FAIL 项；2.3 执行判据 ${SPEC_RUN_PASS:-0} 真跑通过 / ${SPEC_RUN_SKIP} 未验证（SKIPPED），不计入 PASS；证据不足 → exit 3）"
    elif [ "$lv" = "0" ]; then
      VL_VERDICT="unverified"
      echo "级自洽验证：未判定（纯 L0 长驻；机械判据无 FAIL 项；2.3 执行判据 SKIPPED——本次未验证，不计入 PASS；证据不足 → exit 3）"
    else
      echo "级自洽验证：未判定（机械判据无 FAIL 项；2.3 执行判据 SKIPPED——本次未验证，不计入 PASS；证据不足 → exit 3）"
    fi
    return 0
  fi
  local spec_note=""
  # F2：全部 spec 真跑通过 → 结论行显式声明执行判据已跑（不得含 SKIPPED / 未验证）
  if [ "${SPEC_VERIFIED:-0}" = "1" ]; then
    spec_note="；2.3 执行判据 已真跑并通过"
  fi
  # 2.5/2.6 条件判据结论行（Q1=A + F9）：
  #   任一条件判据 off（显式 opt-out）→ 基线改写为"2.1–2.4 PASS"并逐条列「未启用」，**禁写「全部 PASS」**；
  #   任一未声明 → 该判据 SKIPPED 不计入 PASS（WARN 已在对应分支输出）；
  #   两者皆无 → 基线 =「${verified_range} 判据 1.1–1.9 PASS」+ 覆盖边界声明。
  # 1.9b 条件子项（C3）：off / 未声明 ai-surface → 该子项 SKIPPED，L1 基线必须从
  #   「1.1–1.9 PASS」改写为「1.1–1.8 PASS」并附「1.9b SKIPPED……不计入 PASS」——
  #   只加一行 SKIP 不改基线，等于让"1.9 PASS"字样冒充一个未判的子项（假绿）。
  #
  # 判据覆盖声明（Wave13 P0-2）：本命令的机械影子只覆盖 1.1–1.9；1.10（必含
  # `## Alternatives considered`）由判定真源 verify-note.sh / A1 / A4 判定，**本命令不执行仓库脚本**
  # 故无法验证它。未验证不得计为 PASS——结论行必须点明这条边界，且整行禁用「全部 PASS」。
  # 无门禁**接线**载体（无可执行 pre-commit、无 CI 适配器）时改称「无门禁载体」，并单独打一行 + WARN；
  # 载体是接线点而非资产存在性（A1/A4 文件在场但没人跑它，等于 1.10 无人验证）。
  local base_txt="" cond_txt="" cond_off="" cond_skip="" b19="" l1_range="1.1–1.9"
  if [ "${AS19_SKIP:-0}" = "1" ]; then
    l1_range="1.1–1.8"
    b19="；1.9b SKIPPED——根 AGENTS.md 索引链未判定（${AS19_WHY:-未声明 ai-surface}），不计入 PASS"
  fi
  if [ "${DT_OFF:-0}" = "1" ]; then cond_off="${cond_off}；2.5 未启用"; fi
  if [ "${AS_OFF:-0}" = "1" ]; then cond_off="${cond_off}；2.6 未启用"; fi
  if [ "${DT_SKIP:-0}" = "1" ]; then cond_skip="${cond_skip}；2.5 SKIPPED——未声明 docs-tier，不计入 PASS"; fi
  if [ "${AS_SKIP:-0}" = "1" ]; then cond_skip="${cond_skip}；2.6 SKIPPED——${AS_WHY:-未声明 ai-surface}，不计入 PASS"; fi
  local cover_txt="" carrier=0
  if lv110_carrier; then carrier=1; fi
  if [ "$carrier" = "1" ]; then
    cover_txt="；1.10 未由本命令验证——由 A1/A4 门把关"
  else
    cover_txt="；1.10 未由本命令验证——无门禁载体"
  fi
  local pass_txt=""
  VL_VERDICT="pass"
  # 判词诚实化（W2a/U5）：L1/L2 的通过行写「已判定部分通过」，因为本命令**并不判全部判据**
  # （1.10/2.3 等由 A1/A4 门或 opt-in 执行判据承担，见下面各括注子句）。写「通过」会让人把
  # 「本命令判过的都过了」读成「全部通过」= 假绿。L0 行保持「通过（纯 L0 长驻：合法终态）」：
  # L0 没有 ADR/门禁判据可判，不存在"部分"。判词只改措辞，退出码与 --json 词表零改动。
  if [ -n "$cond_off" ]; then
    # 显式 opt-out 分支：基线必须仍是「2.1–2.4 PASS；<判据> 未启用」（既有断言逐字节不变），
    # 1.9b 子句紧跟基线（它也是子项状态，不是覆盖声明），覆盖声明与 SKIPPED 子句排在其后。
    pass_txt="级自洽验证：已判定部分通过（2.1–2.4 PASS${cond_off}${b19}${cond_skip}${cover_txt}${spec_note}）"
  else
    # 覆盖声明紧跟「1.1–1.9 PASS」（1.9b 未判定时退为「1.1–1.8 PASS」+ 紧随的 1.9b SKIPPED 子句）；
    # 其余条件子句（若有）排在覆盖声明之后。
    pass_txt="级自洽验证：已判定部分通过（${verified_range} 判据 ${l1_range} PASS${b19}${cover_txt}${cond_skip}${spec_note}）"
  fi
  echo ""
  if [ "$lv" = "0" ]; then
    echo "级自洽验证：通过（纯 L0 长驻：合法终态）"
  else
    if [ "$DATE_OK" != "1" ]; then
      echo "${pass_txt}；日期合法性：靠 review"
    else
      echo "$pass_txt"
    fi
    if [ "$carrier" != "1" ]; then
      printf 'ponygo: WARN 无门禁接线载体（无可执行 pre-commit / CI 适配器）→ 1.10（必含 ## Alternatives considered）当前无任何门验证，不计入 PASS\n' >&2
      echo "1.10 无门禁载体（见接线）"
    fi
  fi
  [ "$verified_range" = "L0-L2" ] && \
    echo "  注：2.2 与 2.3 均为代理判据——2.2 查 bash -n 语法；2.3 查 *.spec.* 存在性 + L2 至少 1 个**实例门**（框架门 A1/A4/A6/A8 不计实例门）+ 逐实例门核对同 Stem/同后缀配对 + 每个 spec 须含拒绝断言（exit/return [1-9]）（只读命令不执行仓库脚本）。" && \
    echo "      执行判据是 opt-in 的 'ponygo audit --run-specs'（跑 *.spec.sh 并断言 exit 0）；" && \
    echo "      真判据的人工补验：'<gate> --help' / 空样本须非零拒绝。"
  return 0
}

# ---------- 门禁负样本自检（opt-in：ponygo audit --run-specs） ----------
# 判据 2.3 的执行侧：跑 gates/ 下全部 *.spec.sh，断言各自 exit 0
# （exit 0 = 该 spec 已证明"门会拒绝非法样本"）。
#
# 为什么默认不跑：本 CLI 的设计约束是"判定优先只读"——status/audit 不得执行仓库里的
# 任意脚本（对陌生遗留仓库执行脚本 = 任意代码执行）。故执行需显式 opt-in。
#
# 护栏（F1：护栏只对**嵌套层**生效——第一层必须真跑）：
#   - 旧入口：环境已有 PONYGO_IN_SPEC=1（外部预置 / 框架 A2 自身识别的旧语义）→ SKIPPED（exit 2）；
#   - 新入口：PONYGO_AUDIT_SPEC_DEPTH ≥ 1（本次执行由 spec 内层发起）→ 拒绝再跑，打印护栏后 exit 2。
#     第一层**不再**向 spec 注入 PONYGO_IN_SPEC=1，只把深度 +1 传下去——故框架自带 spec（A2）
#     在第一层是真跑，不会被自己的护栏吞成 SKIPPED（P0-1 缺陷）；
#   - 超时（Wave-14 契约 C1–C5/C11/C12/C13′）：护栏可用时施加**平台分档**软超时——未设 env 时
#     Windows（OSTYPE msys*/cygwin* 或 uname -s 含 MINGW/MSYS/CYGWIN）180s、其余 90s；
#     `PONYGO_SPEC_TIMEOUT`（正整数秒，值域 1..86400）优先，非法/越界 → stderr FAIL + exit 2
#     （不静默回落默认；越界不能静默接受——GNU timeout 会把它当「不设上限」而预算行照打）；
#     KILL 兜底恒 5s（比软超时多给的强制窗口，不随平台/预算变）。能力判定不只查存在性：
#     `command -v timeout` 仅存在性不足 → 追加语义探针 `timeout 1 bash -c 'exit 0'`，rc=0 才启用
#     （Git Bash 上可能命中 Windows timeout.exe，不接受 `-k 5 90` 语义）；探针失败/无 timeout →
#     固定形态 WARN 降级，不假装有护栏。探针与预算在 spec 循环**外**一次算定（探针在前）。
#   - 平台真值只在本函数一处（C13′）：解析出的预算经 `PONYGO_GATE_SPEC_TIMEOUT` **下传**给 spec
#     的自包裹（spec 内零平台判定，未设时 spec 侧默认 30s）；护栏不可用时另 `export
#     PONYGO_SPEC_NO_GUARD=1`，让 spec 也不被假 timeout 假杀（端到端如实降级，而不是假红）。
#   - 可观测量（C12）：结论区恒打印 `  spec 预算=<N>s（来源：PONYGO_SPEC_TIMEOUT|平台默认）`，
#     便于测试从 SUT 读取预算，而不是各自复制一份平台判定（双份真值）。
#   - 聚合：报告**全部**失败 spec（不只最后一个）。
# 返回：0 全过 / 1 有失败 / 2 跳过（无 *.spec.sh 或有护栏命中）；非法 PONYGO_SPEC_TIMEOUT 属配置类
#       错误，由 audit_done 2 直接结束进程（exit 2，不静默回落默认）。
# P0-3 边界（2026-11-11）：**执行判据不是静态判据的替代品**——本函数只回答「spec 跑起来是否 exit 0」，
# 不判「spec 是否含拒绝断言」（那是 verify_ladder 的 2.3 静态判据）。静态判据 FAIL 时结论行由
# verify_ladder 的 FAIL 分支输出（VL_FAILS 非空 → 提前 return 1），故「2.3 执行判据 已真跑并通过」
# 绝不会与「静态 2.3 FAIL」同屏——执行侧不得给静态侧的失败洗白。
run_gate_specs() {
  local n=0 bad=0 skip=0 legacy=0 f out rc tail_ outfile spec_depth=0 allout="" spec_line="" spec_a="" spec_r=""
  # A：结论行要能说清「N 真跑通过 / M 未验证（SKIPPED）」——计数用文件级变量（verify_ladder 读）
  SPEC_RUN_PASS=0; SPEC_RUN_SKIP=0
  if [ "${PONYGO_IN_SPEC:-0}" = "1" ]; then
    echo "  [skipped] 2.3 执行判据：检测到 PONYGO_IN_SPEC=1（递归护栏）——SKIPPED 不计入 PASS"
    echo "            注：该变量若由外部预置，执行判据同样被跳过，且**不视为验证通过**。"
    return 2
  fi
  # 嵌套深度护栏：第一层 depth=0 真跑；spec 内再触发 audit --run-specs 时 depth≥1 → 拒绝（防无限递归）。
  # W3-7：严格校验——只接受纯十进制且 ≤6 位。超 int64 的数字会让 `[ -ge ]` 报
  # "integer expression expected"（判定被打成假 → 护栏被绕过，且 stderr 混入 bash 报错）；
  # 任何非法取值一律按护栏拒绝（不得真跑 spec）。
  local depth_raw="${PONYGO_AUDIT_SPEC_DEPTH:-0}" depth_bad=0
  case "$depth_raw" in
    *[!0-9]*) depth_bad=1 ;;
    *) [ "${#depth_raw}" -le 6 ] || depth_bad=1 ;;
  esac
  if [ "$depth_bad" = "1" ]; then
    echo "  [skipped] 2.3 执行判据：PONYGO_AUDIT_SPEC_DEPTH 非法（只接受十进制且 ≤6 位，收到：${PONYGO_AUDIT_SPEC_DEPTH:-空}）——按递归护栏拒绝执行；SKIPPED 不计入 PASS"
    return 2
  fi
  spec_depth=$depth_raw
  if [ "$spec_depth" -ge 1 ]; then
    echo "  [skipped] 2.3 执行判据：检测到嵌套执行（PONYGO_AUDIT_SPEC_DEPTH=$spec_depth，递归护栏）——拒绝在 spec 内再跑门禁 spec；SKIPPED 不计入 PASS"
    echo "            注：护栏只拦嵌套层，第一层真跑不受影响；本层未执行任何 spec，不得计为 PASS。"
    return 2
  fi
  spec_depth=$((spec_depth+1))
  # ---- ① 守卫能力判定（C11）：先判「能不能施加时间上限」，再解析预算 ----
  # `command -v timeout` **仅存在性不足**——Git Bash 上可能命中 Windows timeout.exe
  # （不接受 `-k 5 <secs>` 语义）；故追加语义探针 `timeout 1 bash -c 'exit 0'`，rc=0 才启用护栏。
  # 探针每个 audit 进程只做一次（与 C6 同址：在 spec 循环**外**）。
  local spec_soft spec_budget_src spec_guard spec_probe_rc
  spec_guard=0; spec_probe_rc=0
  if command -v timeout >/dev/null 2>&1; then
    timeout 1 bash -c 'exit 0' >/dev/null 2>&1; spec_probe_rc=$?
    if [ "$spec_probe_rc" -eq 0 ]; then spec_guard=1; fi
  else
    spec_probe_rc=127
  fi
  # ---- ② 探针结论：固定可 grep 形态的 WARN（测试按正则断言，不用自由文案）+ 降级信号 ----
  # 守卫不可用 → `PONYGO_SPEC_NO_GUARD=1`，让出厂 spec 也不自包裹——否则假 timeout（如 Windows
  # timeout.exe）会被 spec 自己的 `exec timeout …` 命中，把「守卫不可用」伪装成「spec 失败」。
  if [ "$spec_guard" != "1" ]; then
    export PONYGO_SPEC_NO_GUARD=1
    if [ "$spec_probe_rc" -eq 127 ]; then
      echo "ponygo: WARN spec 守卫不可用：timeout 语义探针失败（rc=127）"
      echo "            原因：本环境无 timeout 可执行文件——spec 自检**无时间上限**（挂死的 spec 会拖住体检），如实披露，不假装有护栏。"
    else
      echo "ponygo: WARN spec 守卫不可用：timeout 语义探针失败（rc=$spec_probe_rc）"
      echo "            原因：'timeout 1 bash -c \"exit 0\"' 预期 rc=0——该 timeout 不接受 -k/秒数参数（如 Windows timeout.exe），无法施加时间上限；spec 自检**无时间上限**（挂死的 spec 会拖住体检），如实披露，不假装有护栏。"
    fi
  else
    unset PONYGO_SPEC_NO_GUARD
  fi
  # ---- ③ 预算解析：在 spec 循环**外一次算定**（契约 C6），两处调用点共用同一变量 ----
  # 平台默认（C3/C4）：Windows 180 / 其余 90（Linux 现状不变）
  spec_soft=90
  spec_budget_src="平台默认"
  case "${OSTYPE:-}" in
    msys*|cygwin*|MSYS*|CYGWIN*) spec_soft=180 ;;
  esac
  case "$(uname -s 2>/dev/null)" in
    MINGW*|MSYS*|CYGWIN*|mingw*|msys*|cygwin*) spec_soft=180 ;;
  esac
  # env 优先（C1/C2）：只接受正整数秒（^[1-9][0-9]*$）；非法值 = 配置类错误 → exit 2，
  # 不得静默回落默认（静默回落会让「以为自己设了预算」的人拿到另一个数字，护栏变成猜谜）。
  if [ -n "${PONYGO_SPEC_TIMEOUT:-}" ]; then
    case "$PONYGO_SPEC_TIMEOUT" in
      *[!0-9]*|0*)
        printf 'ponygo: FAIL 非法 PONYGO_SPEC_TIMEOUT=%s（须为 1..86400 的正整数秒）\n' "$PONYGO_SPEC_TIMEOUT" >&2
        audit_done 2
        ;;
    esac
    # 值域上界 86400（=1 天）：超长整数会被 GNU timeout 接受并当作「不设上限」，而 C12 预算行照打，
    # 读者会误以为有护栏——故越界按配置类错误 exit 2，不静默截断也不静默回落。
    if [ "${#PONYGO_SPEC_TIMEOUT}" -gt 5 ] || { [ "${#PONYGO_SPEC_TIMEOUT}" -eq 5 ] && [ "$PONYGO_SPEC_TIMEOUT" -gt 86400 ]; }; then
      printf 'ponygo: FAIL 非法 PONYGO_SPEC_TIMEOUT=%s（须为 1..86400 的正整数秒）\n' "$PONYGO_SPEC_TIMEOUT" >&2
      audit_done 2
    fi
    spec_soft=$PONYGO_SPEC_TIMEOUT
    spec_budget_src="PONYGO_SPEC_TIMEOUT"
  fi
  # ---- ④ 派生值下传（C13′）：平台真值只在本处，spec 内零平台判定（未设时 spec 侧默认 30s）----
  # 与 C12 打印的预算同源，避免「5 份平台真值」。
  export PONYGO_GATE_SPEC_TIMEOUT="$spec_soft"
  # ---- ⑤ C12 可观测量：结论区恒打印解析后的预算（无 spec 时也打印），测试从 SUT 读真值 ----
  printf '  spec 预算=%ss（来源：%s）\n' "$spec_soft" "$spec_budget_src"
  # W3-5：走 SPEC_TMPFILE（文件级）+ 入口层 EXIT/INT/TERM 清理收口，异常退出也不残留
  SPEC_TMPFILE=$(mktemp 2>/dev/null) || SPEC_TMPFILE=""
  outfile="$SPEC_TMPFILE"
  while IFS= read -r -d '' f; do
    n=$((n+1))
    # W2/W6：空 spec 不得真空通过——无有效内容的文件不执行任何断言，`bash 空文件`（或只有
    # 空白行/# 注释行）恒 exit 0，会被洗成「[ok] 全部自检通过」。直接判 FAIL（硬失败 → exit 1）。
    if ! file_has_content "$f"; then
      bad=$((bad+1))
      printf '  [FAIL] 2.3 spec 自检失败：%s（无有效内容：去掉空白行与 # 注释行后为空——证明不了任何拒绝语义，不得计为通过）\n' "$f"
      continue
    fi
    # 输出重定向到临时文件而非命令替换：命令替换会等管道写端关闭，
    # 后台进程 + 立即退出的 spec 能拖住 timeout（实证）。
    if [ -n "$outfile" ]; then
      if [ "$spec_guard" = "1" ]; then
        PONYGO_AUDIT_SPEC_DEPTH=$spec_depth timeout -k 5 "$spec_soft" bash "$f" >"$outfile" 2>&1 3>&-; rc=$?
      else
        PONYGO_AUDIT_SPEC_DEPTH=$spec_depth bash "$f" >"$outfile" 2>&1 3>&-; rc=$?
      fi
      tail_=$(tail -n 3 "$outfile" 2>/dev/null | tr '\n' ' ')
      allout=$(cat "$outfile" 2>/dev/null)
    else
      if [ "$spec_guard" = "1" ]; then
        out=$(PONYGO_AUDIT_SPEC_DEPTH=$spec_depth timeout -k 5 "$spec_soft" bash "$f" 2>&1 3>&-); rc=$?
      else
        out=$(PONYGO_AUDIT_SPEC_DEPTH=$spec_depth bash "$f" 2>&1 3>&-); rc=$?
      fi
      tail_=$(printf '%s\n' "$out" | tail -n 3 | tr '\n' ' ')
      allout="$out"
    fi
    if [ "$rc" -ne 0 ]; then
      bad=$((bad+1))
      printf '  [FAIL] 2.3 spec 自检失败：%s（exit %s；输出尾部：%s）\n' \
        "$f" "$rc" "${tail_:-（无输出）}"
    elif [ -z "$(printf '%s' "${allout:-}" | tr -d '[:space:]')" ]; then
      # W7（零断言不得记 [ok]）：spec 里只有 `exit 0`（或只 echo 空行）也是 exit 0、输出为空——
      # 它没有执行任何断言，却会被洗成「[ok] 全部自检通过」。空输出 = 未验证 → 判 FAIL。
      bad=$((bad+1))
      printf '  [FAIL] 2.3 spec 自检失败：%s（exit 0 但输出为空——零输出 = 零断言，证明不了任何拒绝语义，不得计为通过）\n' "$f"
    elif printf '%s\n' "${allout:-}" | grep -qE '(^|[^A-Za-z0-9_-])SKIPPED([^A-Za-z0-9_-]|$)'; then
      # 契约：spec 自报 SKIPPED（如 A2 命中 PONYGO_IN_SPEC=1 的递归护栏）= **不计入 PASS**。
      # 把「自报跳过」当「通过」就是假绿——门没跑，就没证明它还会拒绝非法样本。
      # 匹配口径（**独立词**，不是裸子串）：`SKIPPED` 的前一个字符与后一个字符都不属于 [A-Za-z0-9_-]，
      # 或贴着行首/行尾。于是 `SKIPPED（…）` / `SKIPPED: …` / `SKIPPED，` / `（SKIPPED）` 都算自报跳过，
      # 而 `unskipped` / `NOT-SKIPPED-RUN` / `SKIPPEDNESS` 不算（后者不是「门没跑」的自报，是普通正文）。
      # 为什么两端都要放宽到「非标识符字符」而不写死空白：spec 的自报跳过几乎总是后接全角括号或冒号
      # （`SKIPPED（本次未真正跑门）`），只认空白会把真实的「未验证」洗成 [ok]（f2_skipped_exit3 F2-3/F2-9）。
      # 这才是原判据的病根：裸子串 `SKIPPED` 误报、只认空白的词界漏报，两错都让「门没跑」被计成 PASS。
      skip=$((skip+1))
      printf '  [skipped] 2.3 spec 自检：%s 自报 SKIPPED（不计入 PASS）\n' "$f"
    else
      # U4（W3b）：**运行时契约** `##SPEC asserts=<a> rejects=<r>`（spec 成功路径的最后一行）。
      # 为什么需要它：静态扫描（2.3 形状判据）只证明"文本里有 exit 1 字样"，抓不到
      # 「拒绝断言写在不可达分支里」——`if false; then exit 1; fi` 与注释掉调用行都能过静态扫描，
      # 而 spec 照样 exit 0。运行时自报的 rejects 是**执行中真的走到过**的拒绝断言条数。
      # 灰度：rejects=0 → 立即 FAIL（自报"我没有拒绝断言"= 门没被证明过）；
      #       无该行（legacy）→ 本轮只 WARN、不改退出码（存量实例的 spec 不可能一夜改完），v3 起转 FAIL。
      spec_line=$(printf '%s\n' "${allout:-}" | grep -E '^##SPEC[[:space:]]' | tail -n1)
      spec_a=""; spec_r=""
      if [ -n "$spec_line" ]; then
        spec_a=$(printf '%s' "$spec_line" | sed -n 's/.*asserts=\([0-9][0-9]*\).*/\1/p')
        spec_r=$(printf '%s' "$spec_line" | sed -n 's/.*rejects=\([0-9][0-9]*\).*/\1/p')
      fi
      if [ -z "$spec_line" ] || [ -z "$spec_r" ]; then
        legacy=$((legacy+1))
        printf '  [warn]  2.3 %s 未提供 ##SPEC 运行时计数（legacy；本轮 WARN，v3 起判 FAIL）\n' "$f"
      elif [ "$spec_r" -ge 1 ]; then
        printf '  [ok]   2.3 spec 自检：%s（##SPEC asserts=%s rejects=%s）\n' "$f" "${spec_a:-?}" "$spec_r"
      else
        bad=$((bad+1))
        printf '  [bad]   2.3 %s 自报 rejects=0：没有拒绝断言（##SPEC asserts=%s rejects=0）\n' "$f" "${spec_a:-?}"
      fi
    fi
  done < <(find "$META_DIR/gates" -type f -name '*.spec.sh' -print0 2>/dev/null)
  if [ -n "$SPEC_TMPFILE" ]; then rm -f "$SPEC_TMPFILE"; SPEC_TMPFILE=""; fi

  if [ "$n" -eq 0 ] || [ "$skip" -eq "$n" ]; then
    if [ "$n" -eq 0 ]; then
      echo "  [skipped] 2.3 执行判据：gates/ 下无 *.spec.sh——SKIPPED 不计入 PASS（2.3 仍是形状判据）"
    else
      # A（契约演进 #5）：存在 skipped 时必须显式给出「N 真跑通过 / M 未验证（SKIPPED）」计数
      SPEC_RUN_PASS=$((n-skip)); SPEC_RUN_SKIP="$skip"
      echo "  [skipped] 2.3 执行判据：$((n-skip)) 真跑通过 / $n 未验证（SKIPPED）——$n 个 *.spec.sh 全部自报 SKIPPED，SKIPPED 不计入 PASS（本次未真正跑门）"
    fi
    return 2
  fi
  if [ "$bad" -ne 0 ]; then
    printf 'ponygo: 2.3 执行判据未通过：%s/%s 个 spec 自检失败（门可能已失效）\n' "$bad" "$n" >&2
    if [ "$legacy" -gt 0 ]; then
      printf '  [warn]  2.3 legacy spec：%s 个未提供 ##SPEC 运行时计数（本轮 WARN；v3 起判 FAIL）\n' "$legacy"
    fi
    return 1
  fi
  if [ "$skip" -gt 0 ]; then
    # A（契约演进 #5）：**部分** spec 自报 SKIPPED = 那些门没跑 → 未验证，不得计入 PASS。
    # 按 fail-closed 返回 2（上层 → exit 3；若同屏还有 FAIL 则 FAIL 优先 exit 1）。
    SPEC_RUN_PASS=$((n-skip)); SPEC_RUN_SKIP="$skip"
    printf '  [skipped] 2.3 执行判据：%s 真跑通过 / %s 未验证（SKIPPED）——SKIPPED 不计入 PASS（未真正验证的门不算通过）\n' \
      "$((n-skip))" "$skip"
    return 2
  fi
  printf '  [ok]   2.3 执行判据：%s 个 spec 全部自检通过\n' "$n"
  if [ "$legacy" -gt 0 ]; then
    printf '  [warn]  2.3 legacy spec：%s 个未提供 ##SPEC 运行时计数（本轮 WARN；v3 起判 FAIL）\n' "$legacy"
  fi
  return 0
}

