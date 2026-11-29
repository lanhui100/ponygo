# ---------- 命令实现 ----------

cmd_init() {
  local dry=0
  [ "${DRY_RUN:-0}" = "1" ] && dry=1
  # wave-5：`--yes` 与交互确认已彻底移除，R15「非 TTY 且无 --yes → die」随之删除——
  # 无确认可等，非交互环境（CI / 管道 / </dev/null）与 TTY 走同一条路径。
  # --dry-run 语义不变：每个写点显式守 `dry`，dry 下零落盘、零 git config 变更。

  if has_meta; then
    info "已存在 .meta/ 治理根（level=$(read_level)）。"
    # F3/W1：--repair-skeleton 是**单一职责**的骨架补缺——只从 write_skeleton 模板补缺失文件
    # （只补 `! -f`，绝不覆盖既有文件）。它**不跑** ensure_gate_wiring（那里会按模板原子覆盖
    # A1/A2——实例加固过的门禁会被静默回滚，与「骨架零缺口…未写任何文件」自相矛盾）、
    # 不写适配任务书、不投影 constitution：输出只讲骨架事实。
    # 无 .meta/ 时本旗标不生效（走下面的既有「铺新骨架」语义，不额外报错）。
    if [ "${REPAIR_SKELETON:-0}" = "1" ]; then
      if ! repair_skeleton_gaps "$dry"; then
        gate_assembly_failed   # 打印已登记的写失败清单（无失败则静默返回）
        exit 1
      fi
      exit 0
    fi
    info "不重铺骨架；执行「交付即接线」幂等装配（缺什么补什么，既有文件一字不动）。"
    GATE_FRESH_SEED=0
    ensure_gate_wiring
    # F4：写入失败必须响亮——WARN + 失败清单 + 可执行补救，然后非零退出
    # （禁止裸 `Permission denied` 一行噪声 + rc=0：那等于「装配没做成但机器说成功」）
    gate_assembly_failed && exit 1
    write_adaptation_book "$dry"
    print_adaptation_summary
    # U8（契约 §1.4）：既有实例的 provenance 补齐——无 seed 才写，已有则一字不动。
    # 修法位：老实例想拿到植入基线，跑一次 'ponygo init'（或 'ponygo upgrade apply' 重签）。
    seed_init_write "$dry"
    info "完成（幂等装配）。下一步：ponygo status 看级自洽与门禁接线，ponygo audit 体检。"
    exit 0
  fi

  if looks_empty; then
    info "探测：空项目 / 新项目 → 全新铺骨架"
    if [ "$dry" = "1" ]; then
      info "[dry-run] 将在新项目根建立 .agents/ + .meta/ 治理骨架（level: 0）"
    else
      write_skeleton 0
    fi
  else
    if [ -n "$(detect_alt_gov_hits)" ]; then
      info "探测：有代码，且发现既有治理形态（已认可替代物）→ 照常装配，并生成适配任务书（不阻断）"
    else
      info "探测：有代码但无治理 → 注入骨架（不碰业务代码）"
    fi
    if [ "$dry" = "1" ]; then
      info "[dry-run] 注入 .agents/ + .meta/ 治理骨架到既有代码仓库（只增不改业务文件）"
    else
      write_skeleton 0
    fi
  fi

  # 「交付即接线」：A1/A2/A4 已随骨架落地，这里补本地层（hooksPath + A3 钩子）并按 forge 生成 A5。
  # 与 has_meta 分支共用同一函数——两个入口的装配语义必须一致（否则既有实例永远收不到改造）；
  # 唯一差别：首次播种（fresh=1）不重写「结构完整但内容非规范」的既有块，交给下一次 init 重建。
  # F8：fresh 路径在 --dry-run 下也必须走到这里——ensure_gate_wiring 的 dry-run 分支打印
  #     装配计划（hooksPath/A3/A5 的去向）后返回，全程零落盘、零 git config 改动。
  GATE_FRESH_SEED=1
  ensure_gate_wiring
  # F4：同 has_meta 分支——写失败一律非零退出
  gate_assembly_failed && exit 1

  # 替代治理形态 → 适配任务书（幂等；无命中删文件）；摘要打印在同步之前，WARN 指引先于「完成」行
  write_adaptation_book "$dry"
  print_adaptation_summary

  # 铺完骨架后始终投影：模板态投初始引导（bootstrap），已填槽投常载命约
  # （--dry-run 只打印计划：原来由 confirm_or_skip 的 dry-run 分支挡住 do_sync，这里显式守）
  if [ "$dry" = "1" ]; then
    info "[dry-run] 把 constitution 投影到根 AGENTS.md / CLAUDE.md（模板态投影初始引导）"
  else
    do_sync
  fi
  # U8（契约 §1.4）：骨架铺好后写植入基线（首次播种的唯一写点之一；`--repair-skeleton` 不走到这里，
  # 且下面 seed_init_write 由旗标再守一道——补缺失 ≠ 改 provenance）。
  if [ "${REPAIR_SKELETON:-0}" = "1" ]; then
    info "seed：--repair-skeleton 不写/不改 $SEED_REL（补缺失 ≠ 改 provenance；刷新走 'ponygo upgrade apply'）"
  else
    seed_init_write "$dry"
  fi
  info "完成。当前 level=$(read_level)。下一步：ponygo status 查看骨架完整度。"
}

# ---------- F8：机读面（--json）——固定词表、禁自由文本、exit 字段 == 真实退出码 ----------
# 人类报告在 JSON 模式下整体改道 stderr（cmd_audit / cmd_status 入口 `exec 3>&1 1>&2`），
# stdout 只留**单行** JSON；WARN 本来就走 stderr，不混入机器通道。
# fails / gaps 只收**稳定 id**（判据号或固定枚举），绝不塞自由文本——词表变了先改契约。
level_as_int() { # <read_level 的原始值> → 整数；非法/缺失 → -1（JSON 只接受整数，不塞字符串）
  local lv="$1"
  case "$lv" in
    ''|*[!0-9]*) printf -- '-1' ;;
    *) printf '%s' "$lv" ;;
  esac
}
# P1-8（2026-11-11）：`level_declared > level_verified` 时人读面结论行显式写「已声明 Lx，仅验证到 Ly」。
# 为什么必须显式：`level:` 是**声明**（当前档位），本命令只机械验到 min(声明, 2)；两者差一档时
# 只印「级自洽验证：通过」会让人把「声明高」读成「已验证高」（假绿）。一致时零噪音（L0–L2 声明即验到）。
# 与 JSON 的 level_declared / level_verified 同源同一个 VL_VERIFIED_LEVEL（禁第二份计算）。
status_level_gap_line() { # <声明级（整数；非法/缺失 → 不打印）>
  local decl="${1:--1}" ver="${VL_VERIFIED_LEVEL:-0}" tail="未验证 ≠ 通过"
  case "$decl" in ''|*[!0-9]*) return 0 ;; esac
  case "$ver" in ''|*[!0-9]*) return 0 ;; esac
  [ "$decl" -gt "$ver" ] || return 0
  [ "$decl" -ge 3 ] && tail="未验证 ≠ 通过；L3–L5 属目标画像，按 maturity-ladder §2 的依赖清单自证"
  printf '已声明 L%s，仅验证到 L%s——差额 %s 档未验证（%s）\n' "$decl" "$ver" "$((decl-ver))" "$tail"
  return 0
}
gates_local_state() { # → wired|not_wired|skipped（与 2.4 / gate_wiring_report 同一 probe，禁第二口径）
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { printf 'skipped'; return 0; }
  if gate_24_probe; then printf 'wired'; else printf 'not_wired'; fi
}
# GitHub 远端执行面：独立 A5 文件，或主 ci.yml 内 `governance` job 直接跑 A4。
# 后一种是「同 workflow 可被聚合门 needs 消费」的形态，和 A5 等价接线，不得误报缺失。
github_governance_wired() {
  [ -f .github/workflows/ponygo-governance.yml ] && return 0
  [ -f .github/workflows/ci.yml ] || return 1
  awk '
    /^  governance:[[:space:]]*$/ { injob=1; next }
    injob && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { injob=0 }
    injob && /^[[:space:]]*-[[:space:]]*run:[[:space:]]*bash[[:space:]]+\.meta\/gates\/ci-verify\.sh[[:space:]]*$/ { found=1 }
    END { exit(found ? 0 : 1) }
  ' .github/workflows/ci.yml
}

gates_remote_state() { # → wired|missing|none|other（只按 forge 证据形状判定）
  local p=""
  p=$(ci_provider)
  case "$p" in
    none)   printf 'none' ;;
    github) if github_governance_wired; then printf 'wired'; else printf 'missing'; fi ;;
    *)      printf 'other' ;;
  esac
}

# 1.10（必含 ## Alternatives considered）的「门禁载体」判定 —— status / audit 的 coverage 结论唯一口径。
# 载体 = **接线点**：本地层（core.hooksPath 解析出的可执行 pre-commit；未设时看 .githooks/ 与
# .git/hooks/）或远端层（CI 适配器 / 其它 forge 的 CI 配置）。
# 语义边界：载体是"谁会在 commit/CI 时真的跑 1.10 的判定"，**不是**"A1 资产文件是否存在"——
# 一个没人调用的脚本证明不了有人在跑它（诚实条款）。故只探测接线点，不把资产存在性当载体。
# **只做存在性/权限探测**，不执行任何仓库脚本（只读命令边界，C3）。
lv110_carrier() {
  local hp="" hd=""
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    hp=$(git config core.hooksPath 2>/dev/null)
  fi
  if [ -n "$hp" ]; then
    hd="$hp"
    if [ -f "$hd/pre-commit" ] && [ -x "$hd/pre-commit" ]; then return 0; fi
  else
    hd=".githooks"
    if [ -f "$hd/pre-commit" ] && [ -x "$hd/pre-commit" ]; then return 0; fi
    if [ -f ".git/hooks/pre-commit" ] && [ -x ".git/hooks/pre-commit" ]; then return 0; fi
  fi
  local p=""
  p=$(ci_provider)
  case "$p" in
    none) return 1 ;;
    github) github_governance_wired && return 0; return 1 ;;
    # P1-3（2026-11-11）：非 GitHub forge 不再「有文件即算载体」——须该 forge 的 CI 文件非空
    # 且含 ci-verify / verify-note 调用痕迹（other_forge_ci_wired 单点判定）。零字节占位
    # 或跑别的流水线的配置 → 载体缺失，1.10 进 unverified（不放行）。
    *) other_forge_ci_wired "$p" && return 0; return 1 ;;
  esac
}

# status 的「环境依赖」行（Wave13 P3-6）：一行暴露运行时依赖，缺项 ✗；不改退出码、不写仓库文件。
# 探针冻结（契约 §8.1）：git --version / GNU date -d @0 / 临时目录 find -printf /
# mktemp 单文件 sed -i（**禁写仓库**）/ observe skill 目录 + references/contract.json。
# 探针临时资源的清理（信号落在探针窗口也不泄漏：EXIT/INT/TERM 三钩共用，幂等）
ENVPROBE_DIR=""
ENVPROBE_FILE=""
status_env_cleanup() {
  if [ -n "${ENVPROBE_DIR:-}" ]; then rm -rf "$ENVPROBE_DIR" 2>/dev/null || true; ENVPROBE_DIR=""; fi
  if [ -n "${ENVPROBE_FILE:-}" ]; then rm -f "$ENVPROBE_FILE" 2>/dev/null || true; ENVPROBE_FILE=""; fi
  return 0
}
status_env_line() {
  local m_git='✗' m_date='✗' m_find='✗' m_sed='✗' m_obs='✗' d=""
  local t_exit="" t_int="" t_term=""
  # 三钩收口（与 skeleton_drift / cmd_upgrade 同款）：SIGTERM/SIGINT 落在 mktemp 窗口不得残留
  t_exit=$(trap -p EXIT); t_int=$(trap -p INT); t_term=$(trap -p TERM)
  trap 'status_env_cleanup' EXIT
  trap 'status_env_cleanup; observe_tmp_cleanup; trap - EXIT INT TERM; exit 130' INT
  trap 'status_env_cleanup; observe_tmp_cleanup; trap - EXIT INT TERM; exit 143' TERM
  if command -v git >/dev/null 2>&1 && git --version >/dev/null 2>&1; then m_git='✓'; fi
  if date -d @0 '+%Y' >/dev/null 2>&1; then m_date='✓'; fi
  ENVPROBE_DIR=$(mktemp -d 2>/dev/null) || ENVPROBE_DIR=""
  if [ -n "$ENVPROBE_DIR" ]; then
    if ( cd "$ENVPROBE_DIR" && find . -maxdepth 0 -printf '%f' 2>/dev/null | grep -q . ); then m_find='✓'; fi
  fi
  ENVPROBE_FILE=$(mktemp 2>/dev/null) || ENVPROBE_FILE=""
  if [ -n "$ENVPROBE_FILE" ]; then
    printf 'a\n' >"$ENVPROBE_FILE" 2>/dev/null || true
    if sed -i 's/a/b/' "$ENVPROBE_FILE" >/dev/null 2>&1; then m_sed='✓'; fi
  fi
  d=$(observe_skill_dir_soft 2>/dev/null)
  if [ -n "${d:-}" ] && [ -d "$d" ] && [ -f "$d/references/contract.json" ]; then m_obs='✓'; fi
  status_env_cleanup
  if [ -n "$t_exit" ]; then eval "$t_exit"; else trap - EXIT; fi
  if [ -n "$t_int" ]; then eval "$t_int"; else trap - INT; fi
  if [ -n "$t_term" ]; then eval "$t_term"; else trap - TERM; fi
  printf '环境：git %s / GNU date %s / find -printf %s / sed -i %s / observe skill %s\n' \
    "$m_git" "$m_date" "$m_find" "$m_sed" "$m_obs"
}
json_escape() { # <任意字符串> → JSON 安全的内容（不含外层引号；W9-B7）
  # 严格转义 `"`、`\`、换行/回车/制表符与其余 C0 控制字符（→ \u00XX）；非 ASCII 原样保留（UTF-8 直出）。
  awk 'BEGIN{
    s = ARGV[1]
    gsub(/\\/, "\\\\", s)
    gsub(/"/,  "\\\"", s)
    gsub(/\t/, "\\t", s); gsub(/\r/, "\\r", s); gsub(/\n/, "\\n", s)
    for (i = 1; i < 32; i++) {
      if (i == 9 || i == 10 || i == 13) continue
      gsub(sprintf("%c", i), sprintf("\\u%04x", i), s)
    }
    printf "%s", s
  }' "$1"
}
json_id_list() { # <空格分隔的 id 列表> → "a","b"（空输入 → 空；元素为受控 token，无需转义）
  local v out=""
  for v in $1; do out="${out}${out:+,}\"${v}\""; done
  printf '%s' "$out"
}
json_path_list() { # <空格分隔的仓库相对路径> → "a","b"（空 → 空；路径按 JSON 规则转义）
  local v out=""
  for v in $1; do out="${out}${out:+,}\"$(json_escape "$v")\""; done
  printf '%s' "$out"
}
# 配对豁免门（P1-1 / 2026-11-11）：UPGRADE_UNIVERSE 里「有门无同名 spec」的框架门资产。
# 为什么需要这份清单：判据 2.3 要求实例门配同名负样本 spec，而框架门 ci-verify.sh（A4）由
# `ci-verify.sh` 整树跑、无独立 spec——它属**框架侧**豁免，不是实例欠账。把豁免清单从宇宙表
# **派生**（不手抄第二个名单），保证新增框架门时清单自动跟随；JSON 的 exempt_gates 与将来
# 的报告/门禁共用这一处实现（禁第二副本）。
exempt_gate_names() { # → 逐个打印豁免门文件名（至少有 ci-verify.sh）
  local f base stem rel have_spec
  for f in $UPGRADE_UNIVERSE; do
    case "$f" in .meta/gates/*) ;; *) continue ;; esac
    base="${f##*/}"
    # 只认**门禁脚本**（.sh / .ps1）：宇宙表同目录下还有 README.md（契约文档，不是门），
    # 把它算进豁免清单等于给「配对豁免」开一个不可复核的洞。
    case "$base" in
      *.spec.*) continue ;;
      *.sh|*.ps1) ;;
      *) continue ;;
    esac
    stem="${base%.sh}"; stem="${stem%.ps1}"
    have_spec=0
    for rel in $UPGRADE_UNIVERSE; do
      case "$rel" in
        ".meta/gates/${stem}.spec."*) have_spec=1; break ;;
      esac
    done
    [ "$have_spec" = "1" ] || printf '%s\n' "$base"
  done
}
json_exempt_gates() { # → "exempt_gates":[...]（单项文件名；空 → []）
  local v out=""
  for v in $(exempt_gate_names); do out="${out}${out:+,}\"${v}\""; done
  printf '"exempt_gates":[%s]' "$out"
}
# miss_ids（P1-1）：**未达标判据的稳定 id**（级自洽 fail ∪ 缺口 id；去重；hits ≥ total 时为空 = []）。
# 语义边界：这是「缺了什么证据」的机器词表，不是自由文本；与 level_verified 独立——
# 未验证 ≠ 通过，两者都不得靠声明抬价。
json_miss_ids() { # <hits|-> <total|-> [额外 id 列表]
  local h="$1" t="$2" extra="${3:-}" ids="" v seen="" out=""
  if [ "$h" = "-" ]; then
    # status：无四问计分；缺项 = 级自洽判据（verdict 非 pass 时）
    [ "${VL_VERDICT:-unverified}" = "pass" ] && { printf ''; return 0; }
    ids="${VL_FAIL_IDS:-}"
  else
    [ "$h" -ge 0 ] 2>/dev/null || { printf ''; return 0; }
    [ "$t" -gt 0 ] 2>/dev/null || { printf ''; return 0; }
    [ "$h" -lt "$t" ] || { printf ''; return 0; }
    ids="${VL_FAIL_IDS:-}${extra:+${VL_FAIL_IDS:+ }$extra}"
  fi
  for v in $ids; do
    case " $seen " in *" $v "*) continue ;; esac
    seen="$seen $v"; out="${out}${out:+,}\"${v}\""
  done
  printf '%s' "$out"
}
json_warnings() { # P1-10：残留投影等人工处置项 → "warnings":[...]（稳定 id：<类别>:<文件>）
  # 只收**可处置**告警（不是自由文本、不是退出码依据）：`residual_projection:AGENTS.md` 表示
  # 「声明已关掉 AI 投影但该文件仍留 BEGIN 哨兵块」——机器可据此提醒人手工删块。
  local v out=""
  for v in ${RESID_PROJ_FILES:-}; do out="${out}${out:+,}\"residual_projection:${v}\""; done
  printf '"warnings":[%s]' "$out"
}
json_coverage() { # 判据覆盖块 → "coverage":{...}（status / audit **同源**，禁第二副本）
  # L1 未实际运行（含 L0、无 meta 与提前退出）时不得沿用任何非空 verified 默认值。
  # L1 已跑时才按 1.9b 的真实判定状态区分；1.10 始终只读未执行，不冒充已验证。
  if [ "${L1_JUDGED:-0}" != "1" ]; then
    printf '%s' '"coverage":{"verified":[],"unverified":["1.1-1.10"],"reason":"l1-not-run"}'
  elif [ "${AS19_JUDGED:-0}" = "1" ]; then
    printf '%s' '"coverage":{"verified":["1.1-1.9"],"unverified":["1.10"],"reason":"readonly-no-repo-exec"}'
  else
    printf '%s' '"coverage":{"verified":["1.1-1.8"],"unverified":["1.10"],"skipped":["1.9b"],"reason":"readonly-no-repo-exec"}'
  fi
}
audit_json_line() { # <exit code> → 单行 JSON
  # coverage：判据覆盖固定词表（1.10 不由本命令验证）；drift：骨架漂移观察项（不参与退出码）。
  # skills：技能三层归属块（spec §5.5；与 status **同源** compute_skills_state + json_skills）。
  # 键序不作为契约（只保证字段存在/值正确），但保持**单行**。
  # P1-1（2026-11-11）：level_declared/level_verified 分离（未验证 ≠ 通过）、miss_ids（未达标判据
  # id）、exempt_gates（配对豁免门，派生自 UPGRADE_UNIVERSE）。四者与 status 同源同词表。
  printf '{"schema":"ponygo.audit/1","command":"audit","tier":"%s","hits":%s,"total":%s,"level":%s,"level_declared":%s,"level_verified":%s,"ladder":{"verdict":"%s","fails":[%s]},"gates":{"local":"%s","remote":"%s"},"miss_ids":[%s],%s,"gaps":[%s],%s,%s,%s,"drift":{"count":%s,"files":[%s]},"exit":%s}\n' \
    "${AUDIT_TIER:-S}" "${AUDIT_HIT:-0}" "${AUDIT_TOTAL:-0}" "${AUDIT_LEVEL_INT:--1}" \
    "${AUDIT_LEVEL_INT:--1}" "${VL_VERIFIED_LEVEL:-0}" \
    "${VL_VERDICT:-unverified}" "$(json_id_list "${VL_FAIL_IDS:-}")" \
    "$(gates_local_state)" "$(gates_remote_state)" \
    "$(json_miss_ids "${AUDIT_HIT:-0}" "${AUDIT_TOTAL:-0}" "${AUDIT_GAP_IDS:-}${AUDIT_MISS_IDS:+ ${AUDIT_MISS_IDS}}")" "$(json_exempt_gates)" \
    "$(json_id_list "${AUDIT_GAP_IDS:-}")" "$(json_coverage)" "$(json_skills)" "$(json_warnings)" \
    "${AUDIT_DRIFT_COUNT:--1}" "$(json_path_list "${AUDIT_DRIFT_FILES:-}")" "$1"
}
status_json_line() { # <exit code> → 单行 JSON（W9-B2：skeleton 三字段是**仓库相对路径数组**，非计数）
  # coverage：判据覆盖固定词表（lv=0 也带，词表不随级别变化）；drift 在 skeleton 内（与人类输出同源）。
  # skills：技能三层归属块（spec §5.5；库缺失在 library.missing，不并入 skeleton.missing_files）。
  # P1-1（2026-11-11）：与 audit 同源的四字段（level_declared/level_verified/miss_ids/exempt_gates）。
  printf '{"schema":"ponygo.status/1","command":"status","level":%s,"level_declared":%s,"level_verified":%s,"skeleton":{"missing_dirs":[%s],"missing_files":[%s],"drift":[%s]},"gates":{"local":"%s","remote":"%s"},"ladder":{"verdict":"%s","fails":[%s]},"miss_ids":[%s],%s,%s,%s,%s,"exit":%s}\n' \
    "${STATUS_LEVEL_INT:--1}" "${STATUS_LEVEL_INT:--1}" "${VL_VERIFIED_LEVEL:-0}" \
    "$(json_path_list "${STATUS_MISSING_DIRS:-}")" \
    "$(json_path_list "${STATUS_MISSING_FILES:-}")" "$(json_path_list "${STATUS_DRIFT:-}")" \
    "$(gates_local_state)" "$(gates_remote_state)" \
    "${VL_VERDICT:-unverified}" "$(json_id_list "${VL_FAIL_IDS:-}")" \
    "$(json_miss_ids "-" "-")" "$(json_exempt_gates)" "$(json_coverage)" "$(json_skills)" "$(json_warnings)" "$1"
}
json_verdict_fallback() { # <exit code>：ladder 未落 verdict 时的兜底（W9-A3）
  # exit 3 = 证据不足，不是硬失败；其余非零仍按 fail，0 且未判定则为 unverified。
  if [ -z "${VL_VERDICT:-}" ]; then
    if [ "$1" = "3" ]; then VL_VERDICT="unverified";
    elif [ "$1" != "0" ]; then VL_VERDICT="fail";
    else VL_VERDICT="unverified"; fi
  fi
}
audit_done() { # <exit code>：JSON 模式先把单行 JSON 送到原 stdout（fd 3），再按真实码退出
  # U8（契约 §1.5）：植入基线摘要行 = 「判据明细之后、结论行之前」的**唯一**落点。
  # 收口在统一的出口函数里，天然保证「恰好一行、任何退出码前都在场」（多分支 exit 各插一处必然漏）。
  # AUDIT_IMPLANT_TAIL=1 由 cmd_audit 在判据明细完成后置位——参数解析期的 exit 2 不会误打本行。
  if [ "${AUDIT_IMPLANT_TAIL:-0}" = "1" ]; then implant_baseline_line; AUDIT_IMPLANT_TAIL=0; fi
  json_verdict_fallback "$1"
  if [ "${AUDIT_JSON:-0}" = "1" ]; then audit_json_line "$1" >&3; fi
  exit "$1"
}
status_done() { # <exit code>
  json_verdict_fallback "$1"
  if [ "${STATUS_JSON:-0}" = "1" ]; then status_json_line "$1" >&3; fi
  exit "$1"
}

