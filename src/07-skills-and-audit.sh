# ============================================================
# 技能三层归属（spec-ponygo-v2.6 §2 / §5.1–§5.5）
#   基线     = .agents/skills/{write-adr,change-review,governance-review}（模板逐字节锁，不计 L3）
#   模板库   = .meta/skills-library/（init 播种、**不自动安装**；= OPTIONAL_UNIVERSE 九文件）
#   实例自有 = 其余 .agents/skills/*（L3 唯一证据来源）
# 只读纪律：只做存在性探测 / sha256 比较 / 文本解析，**不执行**任何仓库脚本
#   （含 install.sh 的 check——判定优先只读，见文件头 C3）。
# 归属真源 = 文件位置 + `.ponygo-installed` 标记；副本三态与 install.sh check 同一口径
#   （spec §3.2：modified 优先，其次 stale，否则 ok），此处不另立第二套判定。
# ============================================================
SKILLS_LIBRARY_DIR="$META_DIR/skills-library"
SKILL_CATALOG="$SKILLS_LIBRARY_DIR/catalog.tsv"
SKILL_MARKER_FILE=".ponygo-installed"
SKILL_BASELINE_NAMES="write-adr change-review governance-review"

# sha256 比较依赖 GNU sha256sum（与 .meta/gates 既有资产同一平台前提：GNU 用户态）。
skill_sha() { sha256sum "$1" 2>/dev/null | awk '{print $1}'; }

skill_names() { # → 逐个打印 .agents/skills/ 下的技能名（以 SKILL.md 在场为「是技能」）
  local d="" n=""
  [ -d "$SKILLS_DIR" ] || return 0
  for d in "$SKILLS_DIR"/*/; do
    [ -d "$d" ] || continue
    [ -f "$d/SKILL.md" ] || continue
    n="${d%/}"
    printf '%s\n' "${n##*/}"
  done
}

skill_marked() { # <name> → 0 = 该技能是库安装副本（带 .ponygo-installed 标记）
  [ -f "$SKILLS_DIR/$1/$SKILL_MARKER_FILE" ]
}

skill_copy_exists() { # <name> → 0 = .agents/skills/<name> 已有副本（不论带不带标记）
  [ -d "$SKILLS_DIR/$1" ]
}

skill_marker_sha() { # <marker 文件> → library_sha256 值（无该行则空）
  sed -n 's/^library_sha256=//p' "$1" 2>/dev/null | head -n1 | tr -d '[:space:]'
}

skill_copy_state() { # <name> → ok|stale|modified|-（- = 非库安装副本）
  # 三态口径同 spec §3.2：本地改过（installed sha ≠ marker.library_sha256）= modified（优先）；
  # 否者库已更新或库侧已不可得（library sha 缺失/不等 marker）= stale；否则 ok。
  local n="$1" mf="$SKILLS_DIR/$1/$SKILL_MARKER_FILE" msha="" inst="" cur=""
  [ -f "$mf" ] || { printf '%s' '-'; return 0; }
  msha=$(skill_marker_sha "$mf")
  inst=$(skill_sha "$SKILLS_DIR/$n/SKILL.md")
  cur=$(skill_sha "$SKILLS_LIBRARY_DIR/$n/SKILL.md")
  if [ -n "$msha" ] && [ "$inst" != "$msha" ]; then
    printf '%s' 'modified'
  elif [ -z "$msha" ] || [ -z "$cur" ] || [ "$cur" != "$msha" ]; then
    printf '%s' 'stale'
  else
    printf '%s' 'ok'
  fi
}

skill_fm_field() { # <SKILL.md> <键> → frontmatter（首个 --- 区块）内该键的值；无则空
  awk -v k="$2" '
    NR == 1 { if ($0 !~ /^---[[:space:]]*$/) exit; infm = 1; next }
    infm && /^---[[:space:]]*$/ { exit }
    infm {
      i = index($0, ":"); if (i < 2) next
      key = substr($0, 1, i - 1); gsub(/[[:space:]]/, "", key)
      if (key != k) next
      v = substr($0, i + 1); sub(/^[[:space:]]+/, "", v); sub(/[[:space:]]+$/, "", v)
      print v; exit
    }
  ' "$1" 2>/dev/null
}

skill_description_ok() { # <SKILL.md> → 0 = frontmatter description 内联触发词（spec §3.3）
  local desc=""
  desc=$(skill_fm_field "$1" description)
  [ -n "$desc" ] || return 1
  printf '%s' "$desc" | grep -Eqi '何时用|use when|when to use|trigger'
}

skill_missing_sections() { # <SKILL.md> → 缺失要素标签（空格分隔；空 = 四要素齐）
  # 四要素（spec §3.3 / §5.2 3.4）：`## 真相源` / `## 步骤` / `## 校准样例` / `## 验证与报告`，
  # 允许英文等价；**围栏感知**——围栏内的标题不算在场（复用 heading_outside_fence，
  # 与 1.8/1.10 同一实现，禁第二份围栏解析）。标题用前缀匹配而非整行等值：既有基线写法
  # `## 真相源（冲突以它们为准）` 必须算在场。
  local f="$1" miss=""
  heading_outside_fence "$f" '## (真相源|Truth sources)'                || miss="$miss 真相源"
  heading_outside_fence "$f" '## (步骤|Steps)'                          || miss="$miss 步骤"
  heading_outside_fence "$f" '## (校准样例|Calibration examples)'        || miss="$miss 校准样例"
  heading_outside_fence "$f" '## (验证与报告|Verification and report)'   || miss="$miss 验证与报告"
  printf '%s' "$miss"
}

skill_shape_audit() { # 3.3 / 3.4 逐技能判定 → SKILL_SHAPE_BAD_33 / SKILL_SHAPE_BAD_34 / SKILL_FAIL_LINES
  # FAIL 行的三要素：判据号 + 技能名 + 缺什么 + **最小修法**（spec §5.2 要求逐技能逐项打印）。
  local n="" f="" nm="" miss="" fix=""
  SKILL_SHAPE_BAD_33=0; SKILL_SHAPE_BAD_34=0; SKILL_FAIL_LINES=""
  for n in $(skill_names); do
    f="$SKILLS_DIR/$n/SKILL.md"
    nm=$(skill_fm_field "$f" name)
    if [ "$nm" != "$n" ]; then
      SKILL_SHAPE_BAD_33=1
      SKILL_FAIL_LINES="${SKILL_FAIL_LINES}  - 3.3 ${n}：frontmatter name 与目录不同名（实得 '${nm:-空}'）"$'\n'
      SKILL_FAIL_LINES="${SKILL_FAIL_LINES}    修法：把 SKILL.md 头部改为 name: ${n}（kebab-case，必须与目录同名）"$'\n'
    elif ! printf '%s' "$nm" | grep -qE '^[a-z0-9]+(-[a-z0-9]+)*$'; then
      SKILL_SHAPE_BAD_33=1
      SKILL_FAIL_LINES="${SKILL_FAIL_LINES}  - 3.3 ${n}：name 不是 kebab-case（实得 '${nm}'）"$'\n'
      SKILL_FAIL_LINES="${SKILL_FAIL_LINES}    修法：改为 name: ${n}（小写字母/数字，单词间用连字符）"$'\n'
    fi
    if ! skill_description_ok "$f"; then
      SKILL_SHAPE_BAD_33=1
      if [ -z "$(skill_fm_field "$f" description)" ]; then
        SKILL_FAIL_LINES="${SKILL_FAIL_LINES}  - 3.3 ${n}：frontmatter 缺 description（或首行不是 --- 区块）"$'\n'
        SKILL_FAIL_LINES="${SKILL_FAIL_LINES}    修法：首两行写 --- / name / description，description 以「何时用：…」开头"$'\n'
      else
        SKILL_FAIL_LINES="${SKILL_FAIL_LINES}  - 3.3 ${n}：description 未内联触发词（缺 何时用 / Use when / When to use / trigger）"$'\n'
        SKILL_FAIL_LINES="${SKILL_FAIL_LINES}    修法：description 写成「何时用：<用变更本身的可见特征写触发条件>」"$'\n'
      fi
    fi
    miss=$(skill_missing_sections "$f")
    if [ -n "$miss" ]; then
      SKILL_SHAPE_BAD_34=1
      SKILL_FAIL_LINES="${SKILL_FAIL_LINES}  - 3.4 ${n}：缺要素${miss}"$'\n'
      SKILL_FAIL_LINES="${SKILL_FAIL_LINES}    修法：补齐缺失小节（英文等价可用：## Truth sources / ## Steps / ## Calibration examples / ## Verification and report；围栏内的标题不算在场）"$'\n'
    fi
  done
  return 0
}

skill_evidence_met() { # <kind> <arg> <min> → 0 = 证据达阈值；1 = 未达/不可求值。副作用：SK_EV_TEXT
  # 证据求值口径 = spec §3.1 的封闭集合；`min` 对布尔型 kind 忽略（写 1）。
  local kind="$1" arg="$2" min="$3" n=0 d="" hit="" td="" ci="" c="" sr=""
  SK_EV_TEXT=""
  case "$kind" in
    none) SK_EV_TEXT="catalog 声明 none（永不建议）"; return 1 ;;
    notes_class)
      d="$DECISIONS_DIR/implemented/$arg"
      if [ -n "$arg" ] && [ "$arg" != "-" ] && [ -d "$d" ]; then
        n=$(find "$d" -maxdepth 1 -type f -name '*.md' ! -name 'README.md' ! -name '*.zh.md' 2>/dev/null | wc -l | tr -d ' ')
      fi
      SK_EV_TEXT="implemented/${arg} 决策 ${n} 篇（阈值 ${min}）"
      [ "${n:-0}" -ge "${min:-1}" ] 2>/dev/null && return 0
      return 1 ;;
    archive_sealed)
      if [ -f "$DECISIONS_DIR/archived/manifest.sha256" ]; then
        n=$(tr -d '\r' < "$DECISIONS_DIR/archived/manifest.sha256" 2>/dev/null | grep -cE '^[0-9a-f]{64}  .' || true)
      fi
      SK_EV_TEXT="已封印归档件 ${n} 条（阈值 ${min}）"
      [ "${n:-0}" -ge "${min:-1}" ] 2>/dev/null && return 0
      return 1 ;;
    docs_scale)
      # 非 .agents/notes/ 的 *.md 计数；.git / .scratch / node_modules 是噪声面，排除。
      n=$(find . -type f -name '*.md' -not -path './.git/*' -not -path './.agents/notes/*' \
            -not -path './.scratch/*' -not -path '*/node_modules/*' 2>/dev/null | wc -l | tr -d ' ')
      SK_EV_TEXT="notes 之外的文档 ${n} 篇（阈值 ${min}）"
      [ "${n:-0}" -ge "${min:-1}" ] 2>/dev/null && return 0
      return 1 ;;
    web_dirs)
      for d in src app web ui packages/client; do [ -e "$d" ] && { hit="$d"; break; }; done
      SK_EV_TEXT="Web 面目录 ${hit:-无}"
      [ -n "$hit" ] && return 0
      return 1 ;;
    test_dirs)
      for d in tests test spec __tests__; do [ -d "$d" ] && { td="$d"; break; }; done
      for c in .github/workflows .gitlab-ci.yml bitbucket-pipelines.yml azure-pipelines.yml .drone.yml Jenkinsfile ci; do
        [ -e "$c" ] && { ci="$c"; break; }
      done
      SK_EV_TEXT="测试目录 ${td:-无} + CI 配置 ${ci:-无}"
      [ -n "$td" ] && [ -n "$ci" ] && return 0
      return 1 ;;
    release_surface)
      for d in CHANGELOG*; do [ -e "$d" ] && { sr="$d"; break; }; done
      if [ -z "$sr" ] && [ -d bin ]; then sr="bin/"; fi
      if [ -z "$sr" ] && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        [ -n "$(git tag 2>/dev/null | head -n1)" ] && sr="git tag"
      fi
      SK_EV_TEXT="发布面 ${sr:-无}"
      [ -n "$sr" ] && return 0
      return 1 ;;
    *) SK_EV_TEXT="未知 evidence_kind '${kind}'（catalog 语法违例）"; return 1 ;;
  esac
}

skill_catalog_eval() { # catalog.tsv × evidence → SK_CANDIDATES（未装且达阈值）/ SK_RETIRE（已装但证据消失）
  # 只读、不安装、不计分、不改退出码（spec §5.3）；一行一条技能，禁止刷屏。
  local name="" kind="" arg="" min="" hint="" met=0
  SK_CANDIDATES=""; SK_RETIRE=""
  [ -f "$SKILL_CATALOG" ] || return 0
  while IFS=$'\t' read -r name kind arg min hint; do
    name=$(printf '%s' "$name" | tr -d '[:space:]')
    case "$name" in ''|'#'*) continue ;; esac
    kind=$(printf '%s' "$kind" | tr -d '[:space:]')
    arg=$(printf '%s' "$arg" | tr -d '[:space:]')
    min=$(printf '%s' "$min" | tr -d '[:space:]')
    hint=$(printf '%s' "$hint" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
    [ -n "$kind" ] || continue
    case "$arg" in ''|-) arg="-" ;; esac
    case "$min" in ''|*[!0-9]*) min=1 ;; esac
    case "$kind" in
      notes_class|archive_sealed|docs_scale|web_dirs|test_dirs|release_surface|none) ;;
      *) printf 'ponygo: WARN %s：未知 evidence_kind（%s）→ 该行不求值；合法集合见 spec §3.1\n' "$SKILL_CATALOG" "$kind" >&2 ;;
    esac
    if skill_evidence_met "$kind" "$arg" "$min"; then met=1; else met=0; fi
    if [ "$met" = "1" ] && ! skill_copy_exists "$name"; then
      # 第 4 字段 = 可安装性：`ok` = 库模板在场（打印可复制的安装命令）；
      # `template_missing` = catalog 有行但库内 <name>/SKILL.md 不在场 → **禁止**打印
      # `install.sh install <name>`（该调用会 exit 2 且不写盘），改指 'ponygo init --repair-skeleton'。
      if [ -f "$SKILLS_LIBRARY_DIR/$name/SKILL.md" ]; then
        SK_CANDIDATES="${SK_CANDIDATES}${name}"$'\t'"${SK_EV_TEXT}"$'\t'"${hint}"$'\t'ok$'\n'
      else
        SK_CANDIDATES="${SK_CANDIDATES}${name}"$'\t'"${SK_EV_TEXT}"$'\t'"${hint}"$'\t'template_missing$'\n'
      fi
    elif [ "$met" = "0" ] && skill_copy_exists "$name" && [ "$kind" != "none" ]; then
      SK_RETIRE="${SK_RETIRE}${SK_RETIRE:+ }${name}"
    fi
  done < <(sed 's/\r$//' "$SKILL_CATALOG" 2>/dev/null)
  return 0
}

compute_skills_state() { # 一次求值，供 audit 计分面 / status·audit 机读面共用（禁第二份口径）
  # 结果（文件级变量；调用方读）：
  #   SKILLS_JUDGED      1 = 本次**真的判过**（JSON 才允许投影成数组；未判不得投影为 [] 通过）
  #   SK_BASELINE_MISSING 基线缺口（空格分隔路径）；SK_BASELINE_OK = 基线技能三篇在场数
  #   SK_LIB_MISSING     库九文件缺口；SK_LIB_INSTALLED = "name:state" 列表；SK_LIB_INSTALLED_N
  #   SK_INSTANCE_OWNED  实例自有技能名；SK_INSTANCE_N
  #   SKILL_LIB_BAD      非 ok 的已装副本 "name:state"；SK_SKILL_N = 技能总数
  #   SKILL_SHAPE_BAD_33 / SKILL_SHAPE_BAD_34 / SKILL_FAIL_LINES / SKILL_HARD_FAIL
  #   SK_CANDIDATES / SK_RETIRE
  SKILLS_JUDGED=1
  SK_BASELINE_MISSING=""; SK_BASELINE_OK=0; SK_LIB_MISSING=""
  SK_LIB_INSTALLED=""; SK_LIB_INSTALLED_N=0
  SK_INSTANCE_OWNED=""; SK_INSTANCE_N=0
  SKILL_LIB_BAD=""; SK_SKILL_N=0
  SKILL_SHAPE_BAD_33=0; SKILL_SHAPE_BAD_34=0; SKILL_FAIL_LINES=""; SKILL_HARD_FAIL=0
  SK_CANDIDATES=""; SK_RETIRE=""
  local f="" n="" st=""
  # ---- B1-a 基线五文件（UPGRADE_UNIVERSE 内的 .agents/skills/**）：缺 → 硬失败 ----
  for f in $UPGRADE_UNIVERSE; do
    case "$f" in
      .agents/skills/*) [ -f "$f" ] || SK_BASELINE_MISSING="${SK_BASELINE_MISSING}${SK_BASELINE_MISSING:+ }$f" ;;
    esac
  done
  for n in $SKILL_BASELINE_NAMES; do
    [ -f "$SKILLS_DIR/$n/SKILL.md" ] && SK_BASELINE_OK=$((SK_BASELINE_OK + 1))
  done
  # ---- B1-b 库九文件（OPTIONAL_UNIVERSE）：缺 → 仅提示（可选资产）----
  for f in $OPTIONAL_UNIVERSE; do
    [ -f "$f" ] || SK_LIB_MISSING="${SK_LIB_MISSING}${SK_LIB_MISSING:+ }$f"
  done
  # ---- B1-c 已装副本三态 + 三层归属（基线名 / 库副本 / 实例自有）----
  for n in $(skill_names); do
    SK_SKILL_N=$((SK_SKILL_N + 1))
    if skill_marked "$n"; then
      st=$(skill_copy_state "$n")
      SK_LIB_INSTALLED="${SK_LIB_INSTALLED}${SK_LIB_INSTALLED:+ }${n}:${st}"
      SK_LIB_INSTALLED_N=$((SK_LIB_INSTALLED_N + 1))
      case "$st" in ok) : ;; *) SKILL_LIB_BAD="${SKILL_LIB_BAD}${SKILL_LIB_BAD:+ }${n}:${st}" ;; esac
    else
      case " $SKILL_BASELINE_NAMES " in
        *" $n "*) : ;;
        *) SK_INSTANCE_OWNED="${SK_INSTANCE_OWNED}${SK_INSTANCE_OWNED:+ }$n"; SK_INSTANCE_N=$((SK_INSTANCE_N + 1)) ;;
      esac
    fi
  done
  # ---- B2 形状（3.3 / 3.4）；零技能不判（无技能可判 ≠ 通过，评分面另有 SK_SKILL_N 门槛）----
  if [ "$SK_SKILL_N" -gt 0 ]; then skill_shape_audit; fi
  # ---- B3 能力缺口建议（advisory）----
  skill_catalog_eval
  # ---- 硬失败 = 基线缺失 + 形状不齐（库缺失 / 副本非 ok 仅提示，不进退出码）----
  # **作用域门槛**：只有声明了治理根（.meta/ 在场）的实例，才把基线缺失 / 形状不齐当硬失败。
  # 理由（与 audit 既有契约一致）：audit 是「打分 + 缺口」命令，可在任意陌生仓库上跑；
  # 无 .meta/ 的仓库连治理根都没有（meta_yaml_missing 已是 gap、级自洽整体跳过），此时把
  # "框架基线三篇不在场" 判成非零退出，等于要求一个从未 `ponygo init` 的仓库自带框架文件，
  # 与该命令「替代物认可 / 只做机械形状探测」的定位冲突。有 .meta/（= 已声明 ponygo 治理）
  # 时，基线缺失与形状不齐是**实例自身的承诺缺口** → vl_fail + 非零退出（spec §5.1/§5.2、A8/A9）。
  # 提示层（gap / advisory）不受此门槛影响：任何仓库都会照实报出缺口，只是不改退出码。
  if [ -d "$META_DIR" ]; then
    if [ -n "$SK_BASELINE_MISSING" ]; then SKILL_HARD_FAIL=1; fi
    if [ "$SKILL_SHAPE_BAD_33" = "1" ] || [ "$SKILL_SHAPE_BAD_34" = "1" ]; then SKILL_HARD_FAIL=1; fi
  fi
  return 0
}

json_skills() { # skills 块（status / audit **同源**，spec §5.5）
  # 未真判定（提前退出分支）→ judged:false + reason，**不投影成 [] 通过**（沿用 coverage 保守语义）。
  if [ "${SKILLS_JUDGED:-0}" != "1" ]; then
    printf '%s' '"skills":{"judged":false,"reason":"not-run"}'
    return 0
  fi
  local x="" n="" st="" inst="" cand="" nm="" ev="" hint=""
  for x in $SK_LIB_INSTALLED; do
    n="${x%:*}"; st="${x##*:}"
    inst="${inst}${inst:+,}{\"name\":\"$(json_escape "$n")\",\"state\":\"${st}\"}"
  done
  while IFS=$'\t' read -r nm ev hint flag; do
    [ -n "$nm" ] || continue
    cand="${cand}${cand:+,}{\"name\":\"$(json_escape "$nm")\",\"evidence\":\"$(json_escape "$ev")\",\"hint\":\"$(json_escape "$hint")\"}"
  done <<< "${SK_CANDIDATES:-}"
  printf '%s' "\"skills\":{\"baseline_missing\":[$(json_path_list "${SK_BASELINE_MISSING:-}")],\"library\":{\"missing\":[$(json_path_list "${SK_LIB_MISSING:-}")],\"installed\":[${inst}]},\"instance_owned\":[$(json_path_list "${SK_INSTANCE_OWNED:-}")],\"candidates\":[${cand}]}"
}

audit_skills_report() { # 人读面（前缀冻结，spec §5.4）+ 缺口 id 登记；advisory 不计分、不改退出码
  local x="" n="" st=""
  echo ""
  echo "===== 技能（三层归属：基线 / 模板库 / 实例自有） ====="
  printf '技能：基线 %s/3 齐；库 %s 安装；实例自有 %s\n' "$SK_BASELINE_OK" "$SK_LIB_INSTALLED_N" "$SK_INSTANCE_N"
  if [ -n "$SK_BASELINE_MISSING" ]; then
    printf '  基线缺失（硬失败——框架必播的三篇技能不在场，缺口 id: skill_baseline_missing）：%s\n' "$SK_BASELINE_MISSING"
    printf '    修法：git checkout 恢复，或跑 '\''ponygo init --repair-skeleton'\'' 只补缺失文件\n'
    AUDIT_GAP_IDS="${AUDIT_GAP_IDS}${AUDIT_GAP_IDS:+ }skill_baseline_missing"
  fi
  if [ -n "$SK_LIB_MISSING" ]; then
    printf '  库缺口（可选资产，仅提示——不计分、不改退出码）：%s\n' "$SK_LIB_MISSING"
    printf '    → 跑 '\''ponygo init --repair-skeleton'\'' 只补缺失的库文件（不覆盖既有文件）\n'
    AUDIT_GAP_IDS="${AUDIT_GAP_IDS}${AUDIT_GAP_IDS:+ }skill_library_missing"
  fi
  for x in $SKILL_LIB_BAD; do
    n="${x%:*}"; st="${x##*:}"
    case "$st" in
      stale)
        printf '  已装副本过期（库已更新，仅提示）：%s\n' "$n"
        printf '    → bash .meta/skills-library/install.sh check；确认后可手删 .agents/skills/%s 再重装（安装永不覆盖）\n' "$n"
        AUDIT_GAP_IDS="${AUDIT_GAP_IDS}${AUDIT_GAP_IDS:+ }skill_library_stale" ;;
      modified)
        printf '  已装副本被本地改造（仅提示，通常正当）：%s\n' "$n"
        printf '    → 本地校准样例是正当改造；若想回到库版本，手删 .agents/skills/%s 再 install\n' "$n"
        AUDIT_GAP_IDS="${AUDIT_GAP_IDS}${AUDIT_GAP_IDS:+ }skill_library_modified" ;;
    esac
  done
  if [ -n "$SKILL_FAIL_LINES" ]; then
    printf '  技能形状判据 FAIL（缺口 id：skill_shape_incomplete；逐技能逐项见下）：\n'
    printf '%s' "$SKILL_FAIL_LINES"
    AUDIT_GAP_IDS="${AUDIT_GAP_IDS}${AUDIT_GAP_IDS:+ }skill_shape_incomplete"
  fi
  if [ -n "$SK_CANDIDATES" ]; then
    echo ""
    echo "能力缺口建议（advisory，靠 review 判定；不计分、不影响退出码）："
    while IFS=$'\t' read -r n st x flag; do
      [ -n "$n" ] || continue
      printf '  - %s：%s（%s）\n' "$n" "$st" "${x:--}"
      if [ "${flag:-ok}" = "ok" ]; then
        printf '    安装：bash .meta/skills-library/install.sh install %s\n' "$n"
      else
        # B3 边界（Lead 裁决）：catalog 有行但库内模板缺失 → 不打印安装命令（该调用会 exit 2），
        # 只打印缺口与补库路径——可复制的命令必须真的能跑通。
        printf '    缺口：库内模板缺 .meta/skills-library/%s/SKILL.md → 跑 '\''ponygo init --repair-skeleton'\'' 只补缺失库文件（模板不在场时 install 会 exit 2，故不给安装命令）\n' "$n"
      fi
    done <<< "$SK_CANDIDATES"
  fi
  if [ -n "$SK_RETIRE" ]; then
    for n in $SK_RETIRE; do printf '退场候选：%s（证据已消失）\n' "$n"; done
  fi
  return 0
}

cmd_audit() {
  # 自适应深度选择：探测重型信号 → M 档；全轻 → S 档
  local heavy=0 reasons="" spec_rc=0
  # F8：--json 机读面。人类报告整体改道 stderr，fd 3 保留原 stdout 只给单行 JSON。
  # W9-8：fd 3 是 JSON 通道，绝不能让**仓库脚本**（*.spec.sh，任意代码执行面）继承——
  # 否则它往 fd3 写一行就会破坏「stdout 恰一行 JSON」；故 run_gate_specs 的每次调用都 `3>&-`。
  AUDIT_JSON="${OBSERVE_JSON:-0}"; AUDIT_GAP_IDS=""; VL_VERDICT=""; VL_FAIL_IDS=""; L1_JUDGED=0
  VL_VERIFIED_LEVEL=0   # P1-1：未跑 ladder 前不得宣称验过任何非 L0 档位（提前退出也照实报 0）
  RESID_PROJ_FILES=""   # P1-10：残留投影 WARN 的机读面（warnings 块）
  AUDIT_DRIFT_FILES=""; AUDIT_DRIFT_COUNT=-1
  # 技能三层归属一次求值（B1 归属完整性 / B2 形状 / B3 advisory 共用一份结果；禁第二份口径）。
  # 只读解析：不执行任何仓库脚本（含 install.sh check）。
  compute_skills_state
  if [ "$AUDIT_JSON" = "1" ]; then exec 3>&1 1>&2; fi
  # 信号1：贡献者数 >= 3（rev-parse 同时支持普通仓与 .git 为文件的 linked worktree）
  local contrib=0
  if [ -e .git ] && git rev-parse --is-inside-work-tree >/dev/null 2>&1 && git rev-parse --verify HEAD >/dev/null 2>&1; then contrib=$(git shortlog -sne HEAD 2>/dev/null | wc -l | tr -d ' '); fi
  [ "${contrib:-0}" -ge 3 ] && { heavy=1; reasons="$reasons 贡献者≥3($contrib)"; }
  # 信号2：多技术栈（多种 manifest 并存）
  local manifests=0
  for f in package.json Cargo.toml go.mod pyproject.toml pom.xml; do [ -e "$f" ] && manifests=$((manifests+1)); done
  [ "$manifests" -ge 2 ] && { heavy=1; reasons="$reasons 多栈manifest×$manifests"; }
  # 信号3：monorepo（packages/ 下多个包）
  local npkgs=0
  [ -d packages ] && npkgs=$(find packages -maxdepth 2 -name package.json 2>/dev/null | wc -l | tr -d ' ')
  [ "${npkgs:-0}" -ge 3 ] && { heavy=1; reasons="$reasons monorepo($npkgs包)"; }
  # 信号4：已有治理痕迹（.github/.githooks 任一已存在 → 值得深查）。
  # 刻意不含 .meta：ponygo init 自己的产物不应把项目自动升 M 档——否则 S 档只剩"零治理"
  # 项目可用，与"S 档=起步/小项目"的口径矛盾（EXTERNAL-001 P1-2）。
  # P1-4（2026-11-11）：同理排除 init 自己写的脚手架——`.githooks/pre-commit`（A3）与
  # `.github/workflows/ponygo-governance.yml`（A5）内容与 init 模板逐字节一致时不计信号；
  # 目录里出现任何**非模板**文件/内容（人接手了）才计。只读判定，不执行仓库脚本。
  local gov=0
  if [ -d .github ] && ! github_only_init_artifacts; then gov=$((gov+1)); fi
  if [ -d .githooks ] && ! githooks_only_init_artifacts; then gov=$((gov+1)); fi
  [ "$gov" -ge 1 ] && { heavy=1; reasons="$reasons 已有治理痕迹×$gov"; }
  # 信号5：强合规（存在认证/合规/追溯相关目录；仅做粗筛，最终靠 review）
  local comp=0
  for g in compliance traceability docs/compliance docs/traceability; do [ -e "$g" ] && comp=$((comp+1)); done
  [ "$comp" -ge 1 ] && { heavy=1; reasons="$reasons 强合规痕迹"; }

  local LEVEL_CHOICE="${LEVEL:-}"
  if [ -n "$LEVEL_CHOICE" ]; then
    LEVEL_CHOICE=$(echo "$LEVEL_CHOICE" | tr 'a-z' 'A-Z')
  elif [ "$heavy" = "1" ]; then
    LEVEL_CHOICE="M"
  else
    LEVEL_CHOICE="S"
  fi

  # F6：帮助文本承诺 S|M，其余显式拒绝
  case "$LEVEL_CHOICE" in
    S|M) ;;
    *) die "审计深度档仅支持 S|M，收到：$LEVEL_CHOICE" ;;
  esac

  AUDIT_TIER="$LEVEL_CHOICE"
  AUDIT_LEVEL_INT="$(level_as_int "$(read_level)")"
  info "审计深度：${LEVEL_CHOICE} 档${reasons:+（触发:$reasons）}"
  [ "${LEVEL_CHOICE}" = "M" ] || { info "S 档——骨架层判定（判「有没有」）。"; }
  [ "${LEVEL_CHOICE}" = "M" ] && { info "M 档——机制层判定（判「对不对」）。"; }

  # ---- 四问打分（S 档查骨架层，M 档追加机制层；每项一条现成命令，命中+1）----
  local hit=0 total=0 hook_ok=0 it=0
  # B022（W3a）：每项一个**稳定 id**，未命中即登记进 AUDIT_MISS_IDS（空格分隔，按四问顺序）。
  # 为什么：`--json` 的 hits<total 时 miss_ids 曾恒为空数组（只有 gap id，混着"事实级"与"项级"），
  # 机读方拿不到"少的是哪一项"，人读也只能看到一个 15/16 的分数。id 只补机器面，
  # **不改计分**：total/hit 的算术与顺序逐字不变（同一处代码同时维护两件事容易漂移，故收在
  # audit_item 一个入口里）。id 词表冻结见 .dev-team/contract-w3a-b022.md §1。
  AUDIT_MISS_IDS=""
  audit_item() { # <冻结 id> <命中 0|1>：total++；命中则 hit++，否则登记 id
    total=$((total + 1))
    if [ "$2" = "1" ]; then
      hit=$((hit + 1))
    else
      AUDIT_MISS_IDS="$AUDIT_MISS_IDS${AUDIT_MISS_IDS:+ }$1"
    fi
  }
  # hook 的评分与 gap 共用 2.4 严格探针；同一次审计不另造「目录/文件存在即接线」口径。
  # **有意设计**（勿再报「一处探针服务两个判据 = 重复计分」）：问①里的 hook 项与 2.4 本地层接线
  # 考察的是**同一个物理事实**——core.hooksPath 指向的 pre-commit 里真有一份可执行、位置正确的
  # ADR 门块。一个事实只该有一次判定：两个判据各消费一次结果，拆成两份探针必然漂移（P9）。
  if gate_24_probe; then hook_ok=1; fi

  # 问① 决策记在哪：目录与四态是独立结构项；零真实决策不得拿决策数或 vacuous Status 分。
  n_dec=$(count_decisions)
  it=0; [ -d "$DECISIONS_DIR" ] && it=1
  audit_item q1.decisions_dir "$it"
  found=0; for lc in $LIFECYCLES; do [ -d "$DECISIONS_DIR/$lc" ] && found=$((found+1)); done
  it=0; [ "$found" -eq 4 ] && it=1
  audit_item q1.lifecycles "$it"
  it=0; [ "${n_dec:-0}" -gt 0 ] && it=1   # 有至少一条决策
  audit_item q1.decisions_present "$it"
  it=0
  if [ -d "$DECISIONS_DIR/rejected" ] && [ -n "$(ls -A "$DECISIONS_DIR/rejected" 2>/dev/null | grep -vE '^(README\.md|\.gitkeep)$')" ]; then it=1; fi  # 被否选项留痕（占位文件不计）
  audit_item q1.rejected_trace "$it"
  # 状态与内容一致：必须有真实决策，且所有决策都有 Status 头（README/AGENTS.md 豁免）。
  bad_status=$(find "$DECISIONS_DIR" -name '*.md' ! -name 'README.md' ! -name 'AGENTS.md' -exec grep -L '^Status:' {} + 2>/dev/null | wc -l | tr -d ' ')
  it=0; [ "${n_dec:-0}" -gt 0 ] && [ "${bad_status:-0}" -eq 0 ] && it=1
  audit_item q1.status_head "$it"

  if [ "$LEVEL_CHOICE" = "M" ]; then
    n_alt=$(grep -rl 'Alternatives' "$DECISIONS_DIR" 2>/dev/null | grep -v '/README\.md$' | wc -l | tr -d ' ')
    it=0; [ "${n_alt:-0}" -gt 0 ] && it=1  # 有 Alternatives 节
    audit_item q1.alternatives "$it"
    it=0; [ "$hook_ok" = "1" ] && it=1  # 触发条件/门禁痕迹（与 2.4 同口径）
    audit_item q1.hook_trace "$it"
  fi

  # 问② 承诺怎么强制
  local gate_spec_gap_txt="" gate_spec_missing=0 gate_spec_fail=0
  if ! gate_spec_gap_txt=$(check_gate_spec_pairing); then gate_spec_missing=1; gate_spec_fail=1; fi
  # 只有出现真正的实例门才启用配对硬判据；初始化骨架的 A1/A6 仍由各自内置 spec 看守。
  local instance_gate_count=0 igf=""
  while IFS= read -r -d '' igf; do
    is_framework_gate "${igf##*/}" && continue   # 框架门资产不算实例门（名单派生自 UPGRADE_UNIVERSE）
    file_has_content "$igf" && instance_gate_count=$((instance_gate_count+1))
  done < <(find "$META_DIR/gates" -maxdepth 1 -type f \
      \( -name '*.sh' -o -name '*.ps1' \) ! -name '*.spec.*' -print0 2>/dev/null)
  [ "$instance_gate_count" -gt 0 ] || gate_spec_fail=0
  # gates/ 有实例自己的实质门禁。README/.gitkeep 占位不计分；框架随 `ponygo init` 交付的
  # ADR 门资产（A1/A2/A4：adr-verify.sh / adr-verify.spec.sh / ci-verify.sh）、归档封印门资产
  # （A6/A7：archive-verify.sh / archive-verify.spec.sh）与引用残留门资产
  # （A8/A9：no-residue.sh / no-residue.spec.sh）同样不计分——
  # 那是**框架侧**证据（每个实例都有），计进来等于白送一分，四问分数就失去区分度。
  # W2/W6：无有效内容的文件同样不计分（空白行/# 注释行之外无内容 = 不是门禁，占位即假绿）。
  local g2=0 g2f=""
  while IFS= read -r -d '' g2f; do
    is_framework_gate_asset "${g2f##*/}" && continue   # 框架门资产不计分（名单派生自 UPGRADE_UNIVERSE）
    if file_has_content "$g2f"; then g2=1; break; fi
  done < <(find "$META_DIR/gates" -maxdepth 1 -type f \
      ! -name 'README.md' ! -name '.gitkeep' -print0 2>/dev/null)
  it=0; [ "$g2" = "1" ] && it=1
  audit_item q2.instance_gate "$it"
  # 本地钩子已挂：复用上方 gate_24_probe 结果，评分与 gap 不可能互相矛盾。
  it=0; [ "$hook_ok" = "1" ] && it=1
  audit_item q2.local_hook "$it"
  # CI 存在：跨平台探测（GitHub/GitLab/Bitbucket/Azure/Drone/Jenkins/通用 ci 目录）
  has_ci=0
  for cf in .github/workflows .gitlab-ci.yml bitbucket-pipelines.yml azure-pipelines.yml .drone.yml Jenkinsfile ci; do
    [ -e "$cf" ] && has_ci=1 && break
  done
  it=0; [ "$has_ci" = "1" ] && it=1
  audit_item q2.ci_present "$it"

  if [ "$LEVEL_CHOICE" = "M" ]; then
    # 已删除的重复计分项：M 档原本额外加一项「[ -d .github/workflows ]」，它与问②上层的跨平台
    # has_ci 探测（.github/workflows / .gitlab-ci.yml / … / ci，用 [ -e ] 已覆盖目录）查的是同一件事，
    # 等于给 GitHub 仓库白送一分。删除后 M 档 total=16（S 档 12 不变）；**不要**再加回来。
    # 负样本 spec（F5）：只认门禁侧负样本——.meta/gates/ 下的 *.spec.*（与 2.3 同一判定域）。
    # 全仓普通单测（*.spec.ts / *_test.go / test_*.py …）不再计分：它不是「门会拒绝非法样本」
    # 的证据，计进来等于白送一分（P1-6）。总项数不变（仍 14 项）。
    # 框架**随骨架交付**的 spec 资产（A2 adr-verify.spec.sh、A7 archive-verify.spec.sh；
    # 将来随骨架交付的其它 spec 同入此清单）
    # 同样不计分——每个新实例都白有它，计进来四问就失去区分度（与上一条「框架侧证据不计分」同源）。
    # W2/W6：无有效内容的 `*.spec.*` 不计分（`> x.spec.sh` 空文件 / `printf '\n'` / 注释-only
    # 都能过 -s，纯可操纵性——故按有效行判定，与 2.3、run_gate_specs 同一口径）。
    negspec=""
    while IFS= read -r -d '' ns1; do
      is_framework_gate_asset "${ns1##*/}" && continue   # 框架自带 spec 不计分（名单派生自 UPGRADE_UNIVERSE）
      if file_has_content "$ns1" && [ "$gate_spec_missing" = "0" ]; then negspec="$ns1"; break; fi
    done < <(find "$META_DIR/gates" -type f -name '*.spec.*' -print0 2>/dev/null)
    it=0; [ -n "$negspec" ] && it=1
    audit_item q2.negative_spec "$it"
    # 配对分与上方「实例门存在分」成对：合法门+spec 得 2；缺 spec 两者皆失，净差 1。
    # **有意设计**（勿再报「两条判据考察同一组文件 = 重复计分」）：两个分量的语义不同——
    # 「实例门存在分」问『有没有门』，「配对分」问『门有没有负样本证据（会拒绝非法样本）』。
    # 只建门不写 spec 得 1 分而非 2；缺 spec 时存在分不扣（门确实在），故两分净差 1、不会双扣。
    it=0; [ "$gate_spec_missing" = "0" ] && [ "$instance_gate_count" -gt 0 ] && it=1
    audit_item q2.gate_spec_paired "$it"
    if [ "$gate_spec_missing" = "1" ] && [ -z "$negspec" ]; then
      printf 'ponygo: 2.3 gates/ 无负样本 spec（实例门无有效同名配对）\n' >&2
    fi
  fi

  # 问③ 重复劳动怎么复用（spec-ponygo-v2.6 §5.2：1 项 → 3 项，替换原「skills/ 目录非空」）
  #   3.2 实例自有技能 ≥1——排除基线三名与带 `.ponygo-installed` 的库安装副本（归属见
  #       .agents/skills/README.md 三层归属；库安装一条 install 命令即可得，计进来等于白送一分）
  #   3.3 全部技能 frontmatter name 与目录同名（kebab-case）且 description 内联触发词
  #   3.4 全部技能四要素齐（真相源/步骤/校准样例/验证与报告；英文等价允许，围栏内标题不算在场）
  # 零技能不判 3.3/3.4（无技能可判 ≠ 通过）；不齐项另见「技能」段的逐技能修法与 gap id。
  it=0; [ "$SK_INSTANCE_N" -gt 0 ] && it=1
  audit_item q3.instance_skill "$it"
  it=0; [ "${SK_SKILL_N:-0}" -gt 0 ] && [ "$SKILL_SHAPE_BAD_33" = "0" ] && it=1
  audit_item q3.skill_shape_name "$it"
  it=0; [ "${SK_SKILL_N:-0}" -gt 0 ] && [ "$SKILL_SHAPE_BAD_34" = "0" ] && it=1
  audit_item q3.skill_shape_four "$it"

  # 问④ 过时怎么退场：**形态不是证据**——`archived/` 目录存在（init 就预建）证明不了任何东西。
  # 只认「已封印归档件」：`archived/manifest.sha256` 存在且含 ≥1 条非空登记
  # （行格式 `<64hex><空格><空格><仓库相对路径>`，与 A6 seal 写入口径一致）。
  # 空 archived / 有件但未封印（无 manifest 或全空行）一律不计分——否则「建了个空目录」就白送一分。
  # 只读纪律：这里只判 manifest 文件的形状，**不执行** archive-verify.sh（判定优先只读，见文件头）。
  it=0
  if [ -f "$DECISIONS_DIR/archived/manifest.sha256" ] \
     && sed 's/\r$//' "$DECISIONS_DIR/archived/manifest.sha256" 2>/dev/null \
        | grep -qE '^[0-9a-f]{64}  .+'; then
    it=1
  fi
  audit_item q4.sealed_archive "$it"

  # ---- 输出 ----
  # 缺配对是明确硬 FAIL：先让机读面、分数与人读缺口完整落盘，再统一非零收口。
  if [ "$gate_spec_fail" = "1" ]; then vl_fail "2.3 gate_spec_missing 实例门缺同名负样本 spec：${gate_spec_gap_txt}"; fi
  AUDIT_HIT="$hit"; AUDIT_TOTAL="$total"
  echo ""
  echo "===== ponygo 审计结果（${LEVEL_CHOICE} 档）====="
  echo "命中 $hit / $total 项"
  # B022：项级未命中只在**有**未命中时追加一行（零未命中不打印 = 既有输出逐字节不变）。
  # 顺序 = 四问顺序（AUDIT_MISS_IDS 按 audit_item 调用序追加），不排序、不去重（同一 id 不会重复计分）。
  [ -n "$AUDIT_MISS_IDS" ] && echo "未命中项：$AUDIT_MISS_IDS"
  info "当前治理级：$(fmt_level "$(read_level)")"
  warn_meta_violations
  warn_governance_hygiene
  warn_adaptation_pending
  # P1-10：与 status **同源同文案**——填槽态 + ai-surface 非 on + 根 AGENTS.md/CLAUDE.md 仍含
  # BEGIN 哨兵块 → WARN（不自动删）。命中项同时进 --json 的 warnings 块（residual_projection:<文件>）。
  warn_residual_projection
  # D5：revisions/ 轨道冻结（只读；WARN-only，不改变 hit 与退出码）
  audit_revisions_report
  # F6b：缺口标题只在**确有**缺口条目时打印（零缺口时不留空标题）
  local gap_txt=""
  if [ ! -f "$META_YAML" ]; then
    gap_txt="${gap_txt}  - 无 .meta/meta.yaml → 跑 'ponygo init' 或手工建 level: 0"$'\n'
    AUDIT_GAP_IDS="${AUDIT_GAP_IDS}${AUDIT_GAP_IDS:+ }meta_yaml_missing"
  fi
  local lv="$(read_level)"
  if [ -d "$DECISIONS_DIR" ] && [ "${n_dec:-0}" -eq 0 ]; then
    gap_txt="${gap_txt}  - notes/ 无任何决策 → 写第一篇 ADR，落 proposed/ 或 implemented/"$'\n'
    AUDIT_GAP_IDS="${AUDIT_GAP_IDS}${AUDIT_GAP_IDS:+ }no_decisions"
  fi
  if [ "$hook_ok" != "1" ]; then
    gap_txt="${gap_txt}  - 本地 ADR 门未接线（${G24_CAUSE:-gate_24_probe 未通过}）→ 这是「强制层」缺口，优先补（放大器）"$'\n'
    AUDIT_GAP_IDS="${AUDIT_GAP_IDS}${AUDIT_GAP_IDS:+ }no_local_hook"
  fi
  if [ "$gate_spec_missing" = "1" ]; then
    gap_txt="${gap_txt}  - gate_spec_missing 实例门缺同名负样本 spec："$'\n'"${gate_spec_gap_txt}"$'\n'
    AUDIT_GAP_IDS="${AUDIT_GAP_IDS}${AUDIT_GAP_IDS:+ }gate_spec_missing"
  fi
  echo ""
  if [ -n "$gap_txt" ]; then
    echo "缺口与最小改进动作（按杠杆排序，优先「强制层」）："
    printf '%s' "$gap_txt"
  fi
  # ---- 技能三层归属（B1 归属完整性 / B2 形状 / B3 advisory；前缀冻结见 spec §5.4）----
  # 只读报告段：基线缺失与形状不齐是硬失败（退出码非零，收口在级自洽验证之后）；
  # 库缺失 / 副本非 ok 是**仅提示**（可选资产，不改退出码）；advisory 段不计分、不改退出码。
  audit_skills_report
  echo ""
  echo "提示：程序只判「有无/对不对」，不判「值不值」——是否值得建某机制，靠 review（P6）。"
  echo ""
  echo "替代物认可：若你用非 ponygo 形态达成同等效果（如 CONTRIBUTING.md + CODEOWNERS + CI，"
  echo "或 docs/adr 而非 .agents/notes），本命令只做机械形状探测、不裁决价值——请按"
  echo "https://github.com/lanhui100/ponygo/blob/main/checklists/audit.md「已认可替代物」条款自评为命中，勿把形状分当价值分。"
  if [ "$comp" -ge 1 ]; then
    echo ""
    echo "合规免责：检测到合规/追溯痕迹（compliance/traceability）。ponygo 是工程化治理脚手架，"
    echo "爬满 L5 不构成任何监管合规背书（FDA、ISO 13485/26262、SOC2、PIPL 等），"
    echo "不替代贵组织的质控与审计流程——合规评判请交由合规流程（P6）。"
  fi
  # ---- 治理门接线现场（ADR 门本地层 + 远端层按 forge 证据报告；报告性，非硬判据） ----
  echo ""
  echo "===== 治理门接线（交付即接线） ====="
  gate_wiring_report
  # ---- 门禁分层报告（P7 时间经济性；报告性，非硬判据） ----
  gate_layers_report
  # ---- 骨架漂移（Wave13 P1-3：观察项，不改退出码）----
  # 与 status **同一判据同源**（同一 UPGRADE_UNIVERSE + 同一模板基准 + 同一个 skeleton_drift），
  # 只读：不写仓库、不执行任何仓库脚本。漂移不是承诺违例（status 管承诺缺口 exit 1），
  # 故此处只报告、绝不改变 audit 的退出码——失败态（判据 FAIL）也照常打印本段，不吞证据。
  echo ""
  echo "===== 骨架漂移（观察项，不改退出码） ====="
  skeleton_drift
  AUDIT_DRIFT_FILES="$SKEL_DRIFT_LIST"
  if [ "${SKEL_CMP_OK:-0}" = "1" ]; then
    AUDIT_DRIFT_COUNT=$(skel_drift_count "$SKEL_DRIFT_LIST")
  else
    AUDIT_DRIFT_COUNT=-1
    AUDIT_DRIFT_FILES=""
  fi
  if [ "${SKEL_CMP_OK:-0}" != "1" ]; then
    echo "漂移未判定（模板基准不可得）——用 'ponygo upgrade' 看漂移"
  elif [ "${AUDIT_DRIFT_COUNT:-0}" -eq 0 ]; then
    echo "漂移 0 处"
  else
    echo "漂移 ${AUDIT_DRIFT_COUNT} 处：${AUDIT_DRIFT_FILES}"
  fi
  # U8（契约 §1.5）：判据明细到此完成——植入基线摘要由 audit_done 在**结论行之前**打印
  # （唯一落点：多分支 exit 各插一处必然漏一条；JSON 面零改动，本行随人类报告改道 stderr）。
  AUDIT_IMPLANT_TAIL=1
  # ---- 负样本自检（opt-in：--run-specs；默认不执行仓库脚本，见 run_gate_specs 头注）----
  if [ "$gate_spec_fail" = "1" ]; then audit_done 1; fi
  if [ "$RUN_SPECS" = "1" ]; then
    echo ""
    echo "===== 2.3 执行判据（--run-specs，opt-in） ====="
    if [ "$DRY_RUN" = "1" ]; then
      echo "  [skipped] --dry-run 下不执行任何仓库脚本——SKIPPED 不计入 PASS"
    else
      run_gate_specs; spec_rc=$?
      # F2（fail-closed）：0 = 全部真跑通过；2 = 证据不足（0 spec / 全部自报 SKIPPED / 递归护栏拦截）
      # → 不计入 PASS，整体按 exit 3 结束；其余（1 及意外码）= 硬失败 → exit 1。
      # 判定优先级 FAIL(1) > 未验证(3)：晋级判定放在级自洽验证之后，ladder FAIL 时仍走 exit 1。
      case "$spec_rc" in
        0) SPEC_VERIFIED=1 ;;
        2) SPEC_UNVERIFIED=1
           # W3-C：这里**不得**预先承诺退出码——同屏若有级自洽 FAIL，下面走的是 exit 1（FAIL 优先）。
           printf 'ponygo: 2.3 执行判据 SKIPPED（证据不足——本次未验证门是否仍会拒绝非法样本）；SKIPPED 不计入 PASS，按 fail-closed 处理。\n' >&2 ;;
        *) audit_done 1 ;;
      esac
    fi
  fi
  # U8（契约 §1.5）：判据明细到此完成——植入基线摘要行落在**结论行（级自洽验证）之前**。
  # audit_done 里另有一道兜底（更早的退出路径也在结论前打印，且由同一旗标保证只打一次）。
  implant_baseline_line
  AUDIT_IMPLANT_TAIL=0
  # U7（W3c）：逃生口留痕观察行——同一落点（判据明细之后、结论行之前），只追加、不改退出码、
  # 不进 --json 词表（JSON 模式下人类行随 `exec 3>&1 1>&2` 整体改道 stderr）。
  bypass_ledger_line
  # ---- 级自洽验证（EXTERNAL-001 P1-1：audit 不再把判据推给 status，直接内嵌）----
  # 有治理根且声明了 level 时，audit 顺手验级：判据不符 → 列 FAIL 项并 exit 1
  # （机器可查缺口 = 非零退出；audit 的"打分"语义不变，只是不再漏掉判据级结论）。
  local ladder_ok=1
  if [ -f "$META_YAML" ]; then
    echo ""
    verify_ladder "$(read_level)" || ladder_ok=0
    # P1-8：声明高于实验时显式点明差额（与 status 同一实现；JSON 侧是 level_declared/level_verified）。
    status_level_gap_line "$AUDIT_LEVEL_INT"
  else
    echo ""
    echo "级自洽验证：跳过（无 .meta/meta.yaml——先 'ponygo init'）。"
  fi
  # ---- 技能硬失败收口（B1 基线缺失 / B2 形状不齐 = 3.2–3.4 的证据缺口）----
  # 必须在 verify_ladder **之后**登记：它在开头清空 VL_FAILS/VL_FAIL_IDS，先登记会被抹掉，
  # JSON 的 ladder.fails 就会丢掉刚判出的 3.x（"判过却报不出来"）。逐项修法已在「技能」段打印。
  if [ "$SKILL_HARD_FAIL" = "1" ]; then
    if [ -n "$SK_BASELINE_MISSING" ]; then
      vl_fail "3.1 技能基线缺失（框架必播三篇不在场）：${SK_BASELINE_MISSING}"
    fi
    if [ "$SKILL_SHAPE_BAD_33" = "1" ]; then
      vl_fail "3.3 技能形状不齐：frontmatter name 未与目录同名或 description 缺触发词（逐技能修法见「技能」段）"
    fi
    if [ "$SKILL_SHAPE_BAD_34" = "1" ]; then
      vl_fail "3.4 技能形状不齐：缺四要素之一（真相源/步骤/校准样例/验证与报告，围栏感知；逐技能修法见「技能」段）"
    fi
    # 人读面：级自洽通过时也要让 FAIL 落屏（否则「级自洽验证：通过」+ 非零退出 = 自相矛盾）。
    # 级自洽已 FAIL 时它的清单已在上方打印，此处不重复。
    if [ "$ladder_ok" = "1" ] && [ -n "$VL_FAILS" ]; then
      echo ""
      echo "技能判据 FAIL（缺口 id：skill_baseline_missing / skill_shape_incomplete；逐技能修法见上「技能」段）："
      printf '%s' "$VL_FAILS"
    fi
    VL_VERDICT="fail"
    audit_done 1
  fi
  if [ "$ladder_ok" != "1" ]; then audit_done 1; fi
  # F2：fail-closed 收口——执行判据证据不足（0 spec / 全 SKIPPED / 护栏拦截）→ exit 3。
  # 走到这里说明级自洽判据无 FAIL（有 FAIL 已在上方 exit 1），故 FAIL(1) > 未验证(3) 成立。
  if [ "${SPEC_UNVERIFIED:-0}" = "1" ]; then
    # W3-C：只有走到这里才真的 exit 3（上方 ladder FAIL 分支已 exit 1）
    printf 'ponygo: 判据证据不足（2.3 执行判据未真正验证）→ exit 3\n' >&2
    audit_done 3
  fi
  audit_done 0
}

# status 模板比对的临时基准树（W7-1）：文件级状态 + 幂等清理，供 EXIT/INT/TERM 三钩共用
STATUS_TMP=""
status_tmp_cleanup() {
  if [ -n "${STATUS_TMP:-}" ]; then rm -rf "${STATUS_TMP}" 2>/dev/null || true; STATUS_TMP=""; fi
  return 0
}

