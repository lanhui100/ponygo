# ---------- 骨架漂移（status 与 audit 的**唯一**口径，Wave13 P1-3） ----------
# 基准 = 同一 UPGRADE_UNIVERSE（十七文件）+ 同一模板基准（write_skeleton 0，mktemp 临时目录）+
# EOL 归一逐字节。只读：不写仓库、不执行任何仓库脚本（GI-4）。
# docs-tier 已激活实例豁免 `.meta/docs-tier/README.md`（激活必改写该文件，比对即恒漂移——与
# cmd_upgrade 的 dt_skip 同口径）。
# 结果（文件级变量，供调用方读）：
#   SKEL_DRIFT_LIST — 漂移文件（空格分隔的仓库相对路径）
#   SKEL_CMP_OK     — 1 = 真的比过；0 = 模板基准不可得（此时漂移"未判定"，不得当 0 报）
#   SKEL_CLS_*      — U8 四分类计数（in-sync/stale/modified/unknown），判定走 seed_classify（唯一实现）；
#                     与逐文件比对同一趟：in-sync = 比对相等者，其余三类 = 各漂移文件的分类。
#                     只给 status/audit 的 §1.5 摘要行消费，不进 JSON 词表、不改退出码。
SKEL_TMP=""
skel_tmp_cleanup() {
  if [ -n "${SKEL_TMP:-}" ]; then rm -rf "${SKEL_TMP}" 2>/dev/null || true; SKEL_TMP=""; fi
  return 0
}
skeleton_drift() {
  # 可选资产（库九文件）的漂移单独记账，不混进 skeleton.drift（该字段是十七文件口径，W9-B3）；
  # 只比在场的库文件——库文件缺失是「可选资产缺口」（status 单独一行、不计 exit 1），不是漂移。
  SKEL_DRIFT_LIST=""; SKEL_CMP_OK=0; SKEL_OPT_DRIFT_LIST=""; SKEL_OPT_UNDECIDED=0
  # P0-4 结果分类：门资产漂移单独记账（→ vl_fail），其余 universe 漂移留在 SKEL_DRIFT_LIST（观察项）。
  SKEL_GATE_DRIFT_LIST=""
  # U8：四分类计数（§1.5 摘要行的唯一来源；分类函数 = seed_classify，不在此复刻判据）
  SKEL_CLS_INSYNC=0; SKEL_CLS_STALE=0; SKEL_CLS_MODIFIED=0; SKEL_CLS_UNKNOWN=0
  local st_dt=0 stf cmp_rc=0 cls="" t_exit="" t_int="" t_term=""
  # 三钩收口（与既有 status 实现同款）：信号落在基准树生成/比对窗口时不残留临时树
  t_exit=$(trap -p EXIT); t_int=$(trap -p INT); t_term=$(trap -p TERM)
  trap 'skel_tmp_cleanup' EXIT
  trap 'skel_tmp_cleanup; observe_tmp_cleanup; trap - EXIT INT TERM; exit 130' INT
  trap 'skel_tmp_cleanup; observe_tmp_cleanup; trap - EXIT INT TERM; exit 143' TERM
  SKEL_TMP=$(mktemp -d 2>/dev/null) || SKEL_TMP=""
  if [ -n "$SKEL_TMP" ] && ( cd "$SKEL_TMP" && write_skeleton 0 ) >/dev/null 2>&1; then
    SKEL_CMP_OK=1
    if [ -f "$META_DIR/docs-tier/README.md" ] \
       && grep -q '## 已激活文档家清单' "$META_DIR/docs-tier/README.md" 2>/dev/null; then
      st_dt=1
    fi
    for stf in $UPGRADE_UNIVERSE; do
      [ "$st_dt" = "1" ] && [ "$stf" = ".meta/docs-tier/README.md" ] && continue
      [ -f "$SKEL_TMP/$stf" ] || continue
      [ -f "$stf" ] || continue
      cmp -s <(tr -d '\r' < "$stf") <(tr -d '\r' < "$SKEL_TMP/$stf")
      cmp_rc=$?
      if [ "$cmp_rc" -eq 1 ]; then
        SKEL_DRIFT_LIST="${SKEL_DRIFT_LIST}${SKEL_DRIFT_LIST:+ }$stf"
        # 分类（P0-4）：命中框架门资产集合 → 另记一份；status/audit 的级自洽验证据此 vl_fail。
        case " $GATE_ASSET_UNIVERSE " in
          *" $stf "*) SKEL_GATE_DRIFT_LIST="${SKEL_GATE_DRIFT_LIST}${SKEL_GATE_DRIFT_LIST:+ }$stf" ;;
        esac
        # 分类（U8）：漂移文件才需要 seed 判定（in-sync 不落分类、不额外算 sha）
        cls=$(seed_classify "$stf" "$(seed_eol_sha "$stf")" "$(seed_eol_sha "$SKEL_TMP/$stf")")
        case "$cls" in
          stale)    SKEL_CLS_STALE=$((SKEL_CLS_STALE + 1)) ;;
          modified) SKEL_CLS_MODIFIED=$((SKEL_CLS_MODIFIED + 1)) ;;
          *)        SKEL_CLS_UNKNOWN=$((SKEL_CLS_UNKNOWN + 1)) ;;
        esac
      elif [ "$cmp_rc" -eq 0 ]; then
        SKEL_CLS_INSYNC=$((SKEL_CLS_INSYNC + 1))
      elif [ "$cmp_rc" -ge 2 ]; then
        SKEL_CMP_OK=0; SKEL_DRIFT_LIST=""; SKEL_GATE_DRIFT_LIST=""
        SKEL_CLS_INSYNC=0; SKEL_CLS_STALE=0; SKEL_CLS_MODIFIED=0; SKEL_CLS_UNKNOWN=0
        break
      fi
    done
    # 可选资产（库文件，模板所有）：只在**两侧都在场**时比对——实例侧缺失 = 可选资产缺口
    # （不计 exit 1，由 status 的「骨架可选资产缺口」行表达）；模板侧缺失 = 未判定，
    # 不得当成"零漂移"（P6 诚实条款：没判过就不许报一致的绿）。
    for stf in $OPTIONAL_UNIVERSE; do
      [ -f "$stf" ] || continue
      if [ ! -f "$SKEL_TMP/$stf" ]; then SKEL_OPT_UNDECIDED=$((SKEL_OPT_UNDECIDED + 1)); continue; fi
      cmp -s <(tr -d '\r' < "$stf") <(tr -d '\r' < "$SKEL_TMP/$stf")
      cmp_rc=$?
      if [ "$cmp_rc" -eq 1 ]; then
        SKEL_OPT_DRIFT_LIST="${SKEL_OPT_DRIFT_LIST}${SKEL_OPT_DRIFT_LIST:+ }$stf"
      elif [ "$cmp_rc" -ge 2 ]; then
        SKEL_CMP_OK=0; SKEL_DRIFT_LIST=""; SKEL_OPT_DRIFT_LIST=""; SKEL_GATE_DRIFT_LIST=""
        SKEL_CLS_INSYNC=0; SKEL_CLS_STALE=0; SKEL_CLS_MODIFIED=0; SKEL_CLS_UNKNOWN=0
        break
      fi
    done
  fi
  skel_tmp_cleanup
  if [ -n "$t_exit" ]; then eval "$t_exit"; else trap - EXIT; fi
  if [ -n "$t_int" ]; then eval "$t_int"; else trap - INT; fi
  if [ -n "$t_term" ]; then eval "$t_term"; else trap - TERM; fi
  return 0
}
skel_drift_count() { # <空格分隔列表> → 计数
  local n=0 x
  for x in $1; do n=$((n + 1)); done
  printf '%s' "$n"
}

# ---------- 植入基线 seed（U8：provenance 证据；`.meta/.ponygo-seed`，机器写入，**禁止手填**） ----------
# 契约：.dev-team/contract-w0-u6-u8.md §1.4（init/apply 是唯一写点、无刷新旗标）/ §1.5（status/audit 摘要行）/
#       §1.2（--check 行尾分类）/ §2.2（文件 schema）/ §3.1（四分类判定表）/ §9（provenance **不是门**）。
# 为什么需要它：`drift:` 只说「与模板不同」，说不出「是谁改的」。没有植入时字节，"实例仍是植入字节、
#   只是模板前进了"（stale，可安全 apply）与"实例侧被人改过"（modified，不得静默覆盖）无法区分。
# 唯一口径：sha256 的输入是 **EOL 归一后**字节（`tr -d '\r'`），与 skeleton_drift / cmd_upgrade 的
#   比对口径同源——否则 Windows 侧 CRLF 检出会把全部文件误判 modified。
# 清单来源：files 键集从 UPGRADE_UNIVERSE **派生**（禁第二份清单；键按路径字节序写，宇宙表重排不引起 seed 假变更）。
# 退出码纪律：seed 缺失/损坏/写入失败一律只降级分类 + WARN，**不改任何命令的退出码**（把 provenance
#   变成门 = 重演 upgrade cliff，见契约 §9）。
SEED_REL="$META_DIR/.ponygo-seed"
SEED_STATE="absent"      # absent | ok | corrupt（seed_read 的三态；corrupt = 只降级不解引用）
SEED_CREATED_AT=""
SEED_COMMIT=""
SEED_TREF=""
SEED_MAP=""              # "仓库相对路径<TAB>sha256" 逐行（仅 ok 态填充）
SEED_LOADED=0            # 进程内只读一次（status/audit/upgrade 共用；seed_write 后置 0 强制重读）

seed_eol_sha() { # <文件> → EOL 归一后 sha256；文件缺失/sha 工具缺失 → 空串（分类降级 unknown，不伪造绿）
  [ -f "$1" ] || { printf ''; return 0; }
  if command -v sha256sum >/dev/null 2>&1; then
    tr -d '\r' < "$1" 2>/dev/null | sha256sum | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    tr -d '\r' < "$1" 2>/dev/null | shasum -a 256 | awk '{print $1}'
  else
    printf ''
  fi
}

# framework 血缘（§2.2 framework 恰 2 键）：取不到一律写空串——**不猜**分支名/tag（与 adopt 同口径）。
seed_git_commit() {
  local c=""
  if command -v git >/dev/null 2>&1 && git rev-parse --git-dir >/dev/null 2>&1; then
    c=$(git rev-parse HEAD 2>/dev/null || true)
  fi
  printf '%s' "$c" | grep -Eq '^[0-9a-f]{40}$' || c=""
  printf '%s' "$c"
}
seed_git_tref() {
  local t=""
  if command -v git >/dev/null 2>&1 && git rev-parse --git-dir >/dev/null 2>&1; then
    t=$(git describe --tags --always --dirty 2>/dev/null || true)
  fi
  printf '%s' "$t"
}

# 写 seed（§2.2 逐字节格式：2 空格缩进、files 每键独占一行、键按路径字节序；原子写 644）。
# 返回 1 = 未写成（调用方 WARN 后**继续**，不改既有命令的退出码）。
seed_write() { # <created_at（%Y-%m-%dT%H:%M:%S%z）>
  local gen="$1" commit="" tref="" content="" sorted="" tot=0 i=0 f="" sha=""
  [ -d "$META_DIR" ] || return 1
  commit=$(seed_git_commit)
  tref=$(seed_git_tref)
  sorted=$(printf '%s\n' $UPGRADE_UNIVERSE | LC_ALL=C sort)
  tot=$(printf '%s\n' "$sorted" | grep -c . 2>/dev/null || true)
  [ "${tot:-0}" -gt 0 ] || return 1
  content=$(
    printf '{\n'
    printf '  "schema": "ponygo.seed/1",\n'
    printf '  "version": 1,\n'
    printf '  "created_at": "%s",\n' "$gen"
    printf '  "framework": {"commit": "%s", "template_ref": "%s"},\n' "$commit" "$tref"
    printf '  "files": {\n'
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      i=$((i+1))
      # 文件缺失 → 空串（无植入字节可证 → 该条在分类里等同 unknown；键集仍须恰为宇宙表）
      sha=$(seed_eol_sha "$f")
      if [ "$i" -lt "$tot" ]; then
        printf '    "%s": "%s",\n' "$f" "$sha"
      else
        printf '    "%s": "%s"\n' "$f" "$sha"
      fi
    done <<< "$sorted"
    printf '  }\n'
    printf '}\n'
  )
  printf '%s\n' "$content" | write_atomic "$SEED_REL" 644 || return 1
  SEED_LOADED=0     # 内容已变：下次 seed_read 重新解析（禁缓存幽灵）
  SEED_STATE="ok"; SEED_CREATED_AT="$gen"; SEED_COMMIT="$commit"; SEED_TREF="$tref"
  return 0
}

# init 的 seed 写点（契约 §1.4）：无 seed → 写一次；已存在 → **一字不动**（刷新唯一走 upgrade apply）。
# --dry-run = 只打印计划（零落盘）；--repair-skeleton 由调用方整段跳过（补缺失 ≠ 改 provenance）。
seed_init_write() { # <dry 0|1>
  local dry="$1" n=0
  if [ -f "$SEED_REL" ]; then
    if [ "$dry" = "1" ]; then
      info "[dry-run] seed：已存在 $SEED_REL（将跳过，不改写）"
    else
      info "seed：已存在 $SEED_REL，跳过（刷新走 'ponygo upgrade apply'）"
    fi
    return 0
  fi
  n=$(printf '%s\n' $UPGRADE_UNIVERSE | grep -c . 2>/dev/null || true)
  if [ "$dry" = "1" ]; then
    info "[dry-run] 将写入植入基线 $SEED_REL（宇宙内 ${n:-0} 个文件的 EOL 归一 sha256，机器写入禁手填）"
    return 0
  fi
  if seed_write "$(date '+%Y-%m-%dT%H:%M:%S%z')"; then
    info "seed：已写入植入基线 $SEED_REL（机器写入，禁止手填；刷新走 'ponygo upgrade apply'）"
  else
    printf 'ponygo: WARN seed 写失败：%s（骨架已就位，provenance 缺失）→ 修法：重跑 ponygo init 或 upgrade apply\n' "$SEED_REL" >&2
  fi
  return 0
}

# 读 seed（只读；fail-closed 解析：任何不合 §2.2 的形态 → corrupt，**不猜**）。
# 校验范围 = 契约明写的「可机检」部分：顶层键集恰 5 / schema+version / created_at 在场 /
#   framework 含 commit+template_ref / files 条目恰 = 宇宙表条数且路径 ∈ 宇宙表、值为 64hex 或空串。
seed_read() {
  local txt="" k="" nk=0 ntop=0 nent=0 bad=0 ln="" f="" s="" n=0 fw_blk="" files_blk=""
  SEED_STATE="absent"; SEED_CREATED_AT=""; SEED_COMMIT=""; SEED_TREF=""; SEED_MAP=""; SEED_LOADED=1
  [ -f "$SEED_REL" ] || return 0
  txt=$(tr -d '\r' < "$SEED_REL" 2>/dev/null) || txt=""
  SEED_STATE="corrupt"
  [ -n "$txt" ] || return 0
  # 顶层键（恰 2 空格缩进）：键集必须恰为 5 个合法键（多/缺/未知一律损坏）
  for k in schema version created_at framework files; do
    printf '%s\n' "$txt" | grep -qE "^  \"$k\":" && nk=$((nk+1))
  done
  [ "$nk" -eq 5 ] || return 0
  ntop=$(printf '%s\n' "$txt" | grep -cE '^  "[A-Za-z_]+":' 2>/dev/null || true)
  [ "${ntop:-0}" -eq 5 ] || return 0
  printf '%s\n' "$txt" | grep -qE '^  "schema": "ponygo\.seed/1",?$' || return 0
  printf '%s\n' "$txt" | grep -qE '^  "version": 1,?$' || return 0
  SEED_CREATED_AT=$(printf '%s\n' "$txt" | sed -n 's/^  "created_at": "\([^"]*\)",\{0,1\}$/\1/p' | head -n1)
  [ -n "$SEED_CREATED_AT" ] || return 0
  # framework 块（只取 `"framework":` 到 `"files":` 之间）：恰 2 键 commit/template_ref，
  # 排版不问（一行内联 或 展开成缩进块都接受——契约只锁键集与键序，不锁排版宽度）。
  fw_blk=$(printf '%s\n' "$txt" | sed -n '/"framework":/,/"files":/p' | grep -v '^  "files":')
  printf '%s\n' "$fw_blk" | grep -q '"commit": "[0-9a-f]\{0,40\}"' || return 0
  printf '%s\n' "$fw_blk" | grep -q '"template_ref": "' || return 0
  n=$(printf '%s\n' "$fw_blk" | grep -oE '"[A-Za-z_]+":' | wc -l | tr -d ' \t')
  [ "${n:-0}" -eq 3 ] || return 0     # framework + commit + template_ref，多/缺键 = 损坏
  SEED_COMMIT=$(printf '%s\n' "$fw_blk" | sed -n 's/.*"commit": "\([0-9a-f]*\)".*/\1/p' | head -n1)
  SEED_TREF=$(printf '%s\n' "$fw_blk" | sed -n 's/.*"template_ref": "\([^"]*\)".*/\1/p' | head -n1)
  # files 块（`  "files": {` 到 `  }`）：**只在这个块内**取条目——否则 framework 的缩进子键
  # 会被误当成 files 条目（写成缩进展开时两者同缩进深度，必须靠块作用域区分）。
  files_blk=$(printf '%s\n' "$txt" | sed -n '/^  "files": {/,/^  }/p')
  while IFS= read -r ln; do
    [ -n "$ln" ] || continue
    nent=$((nent+1))
    f=$(printf '%s' "$ln" | sed -n 's/^    "\([^"]*\)": .*$/\1/p')
    s=$(printf '%s' "$ln" | sed -n 's/^    "[^"]*": "\([^"]*\)",\{0,1\}$/\1/p')
    case " $UPGRADE_UNIVERSE " in *" $f "*) ;; *) bad=1 ;; esac
    printf '%s' "$s" | grep -Eq '^([0-9a-f]{64})?$' || bad=1
    SEED_MAP="$SEED_MAP$f"$'\t'"$s"$'\n'
  done < <(printf '%s\n' "$files_blk" | grep -E '^    "' || true)
  n=$(printf '%s\n' $UPGRADE_UNIVERSE | grep -c . 2>/dev/null || true)
  [ "$nent" -eq "${n:-0}" ] || bad=1
  # 重复键 = 损坏（条数相等但路径重复会漏掉另一个文件；§2.2 键集铁律）
  n=$(printf '%s\n' "$files_blk" | grep -E '^    "' | sed 's/^    "\([^"]*\)".*/\1/' | LC_ALL=C sort -u | grep -c . 2>/dev/null || true)
  [ "${n:-0}" -eq "$nent" ] || bad=1
  [ "$bad" -eq 0 ] || { SEED_MAP=""; return 0; }
  SEED_STATE="ok"
  return 0
}

seed_map_get() { # <仓库相对路径> → seed 里记的 sha256；无该条目 → 空串
  local ln=""
  while IFS= read -r ln; do
    [ -n "$ln" ] || continue
    if [ "${ln%%$'\t'*}" = "$1" ]; then printf '%s' "${ln#*$'\t'}"; return 0; fi
  done <<< "$SEED_MAP"
  return 0
}

# 四分类判定（§3.1 **唯一实现**；`upgrade --check`、`status`、`audit` 三面共用，禁第二份判据）：
#   当前 == 模板 → in-sync（不打印）；否则 == seed → stale；否则（seed 有条目）modified；无条目/无 seed → unknown
seed_classify() { # <仓库相对路径> <当前 EOL 归一 sha> <模板 EOL 归一 sha> → in-sync|stale|modified|unknown
  local rel="$1" cur="$2" tpl="$3" ss=""
  if [ -n "$tpl" ] && [ "$cur" = "$tpl" ]; then printf 'in-sync'; return 0; fi
  [ "${SEED_LOADED:-0}" = "1" ] || seed_read
  [ "$SEED_STATE" = "ok" ] || { printf 'unknown'; return 0; }
  ss=$(seed_map_get "$rel")
  [ -n "$ss" ] || { printf 'unknown'; return 0; }
  if [ "$cur" = "$ss" ]; then printf 'stale'; else printf 'modified'; fi
}

# 存量基线的**判据面**读取（B023）：把 criterion=="1.8" 的条目 file 收成集合，
# 供 verify_ladder 的 1.8 循环做**逐文件豁免**。为什么需要它：基线豁免原先只长在判定真源
# verify-note.sh 里，而 CLI 的 verify_ladder 自己复刻了 1.1–1.9 却不读基线 → 同一实例
# 「verify-note/A1/A4/ci-verify 全绿，status 却 exit 1」的相反结论（ponylm 实机 48 条存量冻结后复现）。
# 三态：不存在 → 不豁免；expires_at 不可解析或已过期 → 不豁免 + 一行 WARN；可用 → 生效。
# **粒度诚实条款**（写在这里也写进 .meta/gates/README.md）：CLI 面按 (file, criterion) 豁免，
# 比真源的 (criterion, file, 明细) **指纹**更粗——同一文件"换了一种 1.8 违例"在 CLI 面会被一并豁免，
# 但真源（A1/A4 及 CI 全树门）仍会按指纹拒绝。故 CLI 面只是摘要视图，不替代真源。
# 零依赖解析：先去掉全部空白再匹配——同时容错紧凑 `{"file":"x","criterion":"1.8"}` 与
# pretty-print `{"file": "x", "criterion": "1.8"}` 两种写法（不引入 jq/python）。
BASELINE_18_SET=" "
BASELINE_18_EXPIRES=""
baseline_18_files() { # → 全局 BASELINE_18_SET（" p1 p2 "）/ BASELINE_18_EXPIRES；返回 0=可用豁免
  local p="$META_DIR/notes-baseline.json" c="" exp="" objs="" obj f cr
  BASELINE_18_SET=" "; BASELINE_18_EXPIRES=""
  [ -f "$p" ] || return 1
  c=$(tr -d ' \t\r\n' < "$p" 2>/dev/null) || c=""
  [ -n "$c" ] || return 1
  exp=$(printf '%s' "$c" | sed -e 's/.*"expires_at":"//' -e 's/","framework_ref".*//')
  case "$exp" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
    *)  printf 'ponygo: WARN 存量基线已过期（expires_at=%s）→ 判据 1.8 按全量判定；跑 '\''ponygo upgrade adopt'\'' 重签\n' "${exp:-无法解析}" >&2
        return 1 ;;
  esac
  if ! date -d "$exp" >/dev/null 2>&1; then
    printf 'ponygo: WARN 存量基线已过期（expires_at=%s）→ 判据 1.8 按全量判定；跑 '\''ponygo upgrade adopt'\'' 重签\n' "$exp" >&2
    return 1
  fi
  if [ "$exp" \< "$(date '+%Y-%m-%d')" ]; then
    printf 'ponygo: WARN 存量基线已过期（expires_at=%s）→ 判据 1.8 按全量判定；跑 '\''ponygo upgrade adopt'\'' 重签\n' "$exp" >&2
    return 1
  fi
  BASELINE_18_EXPIRES="$exp"
  objs=$(printf '%s' "$c" | grep -oE '\{"file":"[^"]*","criterion":"1\.8","fingerprint":"[0-9a-f]{64}"\}')
  while IFS= read -r obj; do
    [ -n "$obj" ] || continue
    f=$(printf '%s' "$obj" | sed -e 's/^{"file":"//' -e 's/","criterion":.*//')
    cr=$(printf '%s' "$obj" | sed -e 's/.*","criterion":"//' -e 's/","fingerprint":.*//')
    [ -n "$f" ] && [ "$cr" = "1.8" ] || continue
    case "$BASELINE_18_SET" in *" $f "*) ;; *) BASELINE_18_SET="$BASELINE_18_SET$f " ;; esac
  done <<< "$objs"
  return 0
}

# 存量基线（U6 `upgrade adopt` 的产物 .meta/notes-baseline.json）的人类摘要片段。
# **只读解析、不执行任何仓库脚本**（status 的只读边界不变；也绝不复刻 verify-note 的判据）。
notes_baseline_summary() {
  local p="$META_DIR/notes-baseline.json" c="" exp="" add="" drop="" n=0
  [ -f "$p" ] || { printf '无'; return 0; }
  # 与判定真源 verify-note.sh **同口径**：先去掉全部空白再抽字段——容忍 json 工具重排
  # （indent=2、entries 对象跨行都不改变语义），不依赖固定缩进与单行 regex。
  # 为什么必须同口径：verify-note 用宽容解析豁免了基线条目（门禁 rc=0），人读面若用窄 regex
  # 改口"文件损坏"，同一份文件在两处给出互相打脸的结论（对抗审核 A6）。
  c=$(tr -d ' \t\r\n' < "$p" 2>/dev/null) || c=""
  [ -n "$c" ] || { printf '无法汇总（空文件；修法：重跑 '\''ponygo upgrade adopt'\'' 重写基线）'; return 0; }
  exp=$(printf '%s' "$c" | sed -e 's/.*"expires_at":"//' -e 's/","framework_ref".*//')
  add=$(printf '%s' "$c" | sed -e 's/.*"delta":{"added":\([0-9][0-9]*\),"dropped":[0-9][0-9]*\}.*/\1/')
  drop=$(printf '%s' "$c" | sed -e 's/.*"delta":{"added":[0-9][0-9]*,"dropped":\([0-9][0-9]*\)\}.*/\1/')
  n=$(printf '%s' "$c" | grep -oF '{"file":' | wc -l | tr -d ' \t')
  case "$exp" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
    # 解析不出 ≠ 文件损坏：人读面只陈述「汇总不了」，判定归 verify-note（它才 exit 2）
    *) printf '无法汇总（解析不出 expires_at；修法：重跑 '\''ponygo upgrade adopt'\'' 重写基线）'; return 0 ;;
  esac
  if [ -z "$add" ] || [ -z "$drop" ]; then
    printf '无法汇总（解析不出 delta；修法：重跑 '\''ponygo upgrade adopt'\'' 重写基线）'
    return 0
  fi
  printf '%s 条（到期 %s；较上次 +%s/-%s）' "${n:-0}" "$exp" "$add" "$drop"
}

# status / audit 的**同一行**摘要（契约 §1.5：文案同源，禁两套）。四分类计数由 skeleton_drift
# 顺带累积（同一模板基准、同一判定函数），本函数只做排版——不改任何退出码、不进 JSON 词表。
# 逃生口留痕（bypass ledger，W3c/U7）：**非门禁**的观察面——只回答"有没有留痕"，
# 不回答"理由成不成立"（那是语义判断，P6）。
# 路径：<git-common-dir>/ponygo-gate/bypass.log（`git rev-parse --git-common-dir`；相对路径
# 相对仓库根拼接）。非 git 仓 / 文件不存在 / 空文件 → 视为"无 ledger"，本行不打印。
# 格式：JSONL，一行一次放行事件，必填 ts / gate / why（见 .meta/gates/README.md
# 「逃生口留痕（bypass ledger，非门禁）」）。口径是**形状判据**：该行同时含非空的 ts/gate/why
# 三键即算合法——不做完整 JSON 解析（值里出现引号等极端形态不追求），语义靠 review。
bypass_ledger_path() { # → 打印 ledger 路径；无法解析（非 git 仓等）→ 返回 1
  local gcd="" top=""
  command -v git >/dev/null 2>&1 || return 1
  gcd=$(git rev-parse --git-common-dir 2>/dev/null) || return 1
  [ -n "$gcd" ] || return 1
  case "$gcd" in
    /*) ;;
    *)
      top=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
      [ -n "$top" ] || return 1
      gcd="$top/$gcd"
      ;;
  esac
  printf '%s/ponygo-gate/bypass.log' "${gcd%/}"
}
bypass_ledger_line() { # 人读一行（无 ledger / 空文件 → 不打印；不改任何退出码、不进 --json）
  local p="" ln="" ts="" gate="" why="" n=0 bad=0 lts="" lgate="" lwhy=""
  p=$(bypass_ledger_path) || return 0
  [ -f "$p" ] || return 0
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln%$'\r'}"
    # 跳过空行/纯空白行（追加-only 的 JSONL 末尾留空行不该被算成"一条事件"）
    case "$ln" in ''|*[![:space:]]*) ;; *) continue ;; esac
    n=$((n + 1))
    ts=$(printf '%s' "$ln" | sed -n 's/.*"ts"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
    gate=$(printf '%s' "$ln" | sed -n 's/.*"gate"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
    why=$(printf '%s' "$ln" | sed -n 's/.*"why"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
    if [ -n "$ts" ] && [ -n "$gate" ] && [ -n "$why" ]; then
      lts="$ts"; lgate="$gate"; lwhy="$why"
    else
      bad=$((bad + 1))
    fi
  done < "$p"
  [ "$n" -gt 0 ] || return 0
  if [ "$bad" -eq 0 ]; then
    printf '逃生口留痕：%s 条（最近 %s %s：%s）\n' "$n" "$lts" "$lgate" "${lwhy:0:40}"
  else
    printf '逃生口留痕：%s 条，其中 %s 条格式不合法（按 gates/README 的格式修复：ts/gate/why 三键必填）\n' "$n" "$bad"
  fi
}

implant_baseline_line() {
  local nb="" commit8=""
  [ "${SEED_LOADED:-0}" = "1" ] || seed_read
  nb=$(notes_baseline_summary)
  case "$SEED_STATE" in
    ok)
      commit8=$(printf '%s' "$SEED_COMMIT" | cut -c1-8)
      [ -n "$commit8" ] || commit8="（空串——无 git 血缘）"
      if [ "${SKEL_CMP_OK:-0}" != "1" ]; then
        printf '植入基线：未判定（模板基准不可得——用 '\''ponygo upgrade'\'' 看漂移）；存量基线 %s\n' "$nb"
        return 0
      fi
      printf '植入基线：in-sync %s / stale %s / modified %s / unknown %s（seed %s，framework %s）；存量基线 %s\n' \
        "${SKEL_CLS_INSYNC:-0}" "${SKEL_CLS_STALE:-0}" "${SKEL_CLS_MODIFIED:-0}" "${SKEL_CLS_UNKNOWN:-0}" \
        "$SEED_CREATED_AT" "$commit8" "$nb"
      ;;
    corrupt)
      printf 'ponygo: WARN %s 损坏（§2.2 顶层键/schema/条目不合规）→ 植入基线未判定（不改退出码）\n' "$SEED_REL" >&2
      printf '植入基线：%s 损坏 → 修法：重跑 '\''ponygo upgrade apply'\'' 重签 seed；存量基线 %s\n' "$SEED_REL" "$nb"
      ;;
    *)
      printf '植入基线：无 %s（旧实例）→ 跑 '\''ponygo upgrade apply'\'' 重签 seed；存量基线 %s\n' "$SEED_REL" "$nb"
      ;;
  esac
}

cmd_status() {
  local lv
  lv=$(read_level)
  # F8：--json 机读面（人类报告改道 stderr；fd 3 只给单行 JSON）
  STATUS_JSON="${OBSERVE_JSON:-0}"; STATUS_LEVEL_INT="$(level_as_int "$lv")"
  # W9-B2/B3：JSON 的 skeleton 与人类清单**同源**——三者都存「仓库相对路径列表」，
  # 计数由列表长度派生（禁两套口径：数组与「骨架文件缺口：N」必须同数）。
  STATUS_MISSING_DIRS=""; STATUS_MISSING_FILES=""; STATUS_DRIFT=""; VL_VERDICT=""; VL_FAIL_IDS=""; L1_JUDGED=0
  VL_VERIFIED_LEVEL=0
  RESID_PROJ_FILES=""
  if [ "$STATUS_JSON" = "1" ]; then exec 3>&1 1>&2; fi
  echo "===== ponygo status ====="
  echo "治理级：$(fmt_level "$lv")"
  # Wave13 P3-6：运行时依赖一行（缺项 ✗），紧跟治理级；零旗标、不改退出码、不写仓库文件。
  status_env_line
  warn_meta_violations
  warn_governance_hygiene
  warn_adaptation_pending
  # P1-7：`retire --level off` 后无需再跑 sync 即可见残留投影告警（与 sync 同一实现同一文案）。
  warn_residual_projection
  echo ""
  echo "骨架完整度："
  local missing=0
  for d in "$META_DIR" "$META_DIR/constitution" "$META_DIR/gates" "$META_DIR/docs-tier" "$AGENTS_RUNTIME_DIR" "$DECISIONS_DIR" "$SKILLS_DIR"; do
    if [ -d "$d" ]; then printf '  [ok]  %s\n' "$d"; else printf '  [缺]  %s\n' "$d"; missing=$((missing+1)); STATUS_MISSING_DIRS="${STATUS_MISSING_DIRS}${STATUS_MISSING_DIRS:+ }$d"; fi
  done
  # meta.yaml 不属 skeleton.missing_files（W9-B3：该字段 = UPGRADE_UNIVERSE 十七文件口径）；
  # 它缺失由「骨架完整度」行 + 级自洽 0.2 判据表达，退出码照旧非零。
  [ -f "$META_YAML" ] && printf '  [ok]  %s\n' "$META_YAML" || { printf '  [缺]  %s\n' "$META_YAML"; missing=$((missing+1)); }

  # ---- 骨架文件口径（F4：与 'ponygo upgrade' 同一 UPGRADE_UNIVERSE 十七文件）----
  # 只判**存在性**（不读模板、不执行任何脚本——只读命令的边界不变）。缺口数必须与 upgrade
  # 的缺口行数逐一相等，否则「status 绿 / upgrade 报缺口」的结论分裂就地复发（P1-4）。
  local sf_n=0 sf_total=0 sf_list="" sf
  for sf in $UPGRADE_UNIVERSE; do
    sf_total=$((sf_total+1))
    [ -f "$sf" ] && continue
    sf_n=$((sf_n+1))
    sf_list="$sf_list $sf"
  done
  STATUS_MISSING_FILES="$sf_list"
  # U8：四分类计数与逐文件比对同一趟求值——挪到分支**之前**调用（只读、只生成一次模板基准），
  # 这样「骨架有缺口」的分支也能给出 §1.5 的植入基线行（否则那行只能退化成"未判定"）。
  skeleton_drift
  if [ "$sf_n" -gt 0 ]; then
    printf '骨架文件缺口：%s\n' "$sf_n"
    for sf in $sf_list; do printf '  [缺]  %s\n' "$sf"; done
    echo "  → 跑 'ponygo init --repair-skeleton' 只补缺失骨架文件（不覆盖既有文件；--dry-run 先看计划）"
    missing=$((missing+sf_n))
  else
    # W6-4：只判存在性却宣称「与模板一致」= 声明与实现不一致（实测：清空 .meta/gates/ci-verify.sh
    # 后 status 仍 rc=0 且称「一致」，而 upgrade 报 drift）。这里**真的**比：
    # 与 'ponygo upgrade' 同一模板基准 + EOL 归一逐字节——判据实现抽到 skeleton_drift（唯一口径，
    # audit 的骨架漂移段复用同一函数，禁第二份实现）。漂移是**观察**，不改退出码。
    STATUS_DRIFT="$SKEL_DRIFT_LIST"
    local st_drift=0
    st_drift=$(skel_drift_count "$SKEL_DRIFT_LIST")
    if [ "${SKEL_CMP_OK:-0}" != "1" ]; then
      printf '骨架文件齐全（%s 个；内容未比对：模板基准不可得——用 '\''ponygo upgrade'\'' 看漂移）\n' "$sf_total"
    elif [ "$st_drift" -gt 0 ]; then
      printf '骨架文件齐全（%s 个），但内容漂移 %s 处（逐字节比对，见 '\''ponygo upgrade'\''）\n' "$sf_total" "$st_drift"
    else
      printf '骨架文件与模板一致（%s 个骨架文件齐全，逐字节比对）\n' "$sf_total"
    fi
  fi

  # ---- 可选资产口径（OPTIONAL_UNIVERSE = 模板库九文件，spec-ponygo-v2.6 §4）----
  # 语义边界（与十七文件不同）：库是**可选资产**——缺失只提示，**不计 exit 1**，
  # 也不并入 skeleton.missing_files（该字段仍是十七文件口径，W9-B3）；
  # 存在即模板所有，与模板不一致照常报漂移（观察项，同样不改退出码）。
  local of_n=0 of_total=0 of_list="" of=""
  for of in $OPTIONAL_UNIVERSE; do
    of_total=$((of_total+1))
    [ -f "$of" ] && continue
    of_n=$((of_n+1))
    of_list="$of_list $of"
  done
  if [ "$of_n" -gt 0 ]; then
    printf '骨架可选资产缺口：%s\n' "$of_n"
    for of in $of_list; do printf '  [缺]  %s\n' "$of"; done
    echo "  → 跑 'ponygo init --repair-skeleton' 只补缺失的库文件（不覆盖既有文件；缺失属可选资产，不计入 exit 1）"
  else
    local of_drift=0 of_why=""
    of_drift=$(skel_drift_count "${SKEL_OPT_DRIFT_LIST:-}")
    if [ "${SKEL_CMP_OK:-0}" != "1" ]; then
      of_why="；内容未比对：模板基准不可得"
    elif [ "${SKEL_OPT_UNDECIDED:-0}" -gt 0 ]; then
      of_why="；${SKEL_OPT_UNDECIDED} 个未比对（模板基准缺该文件）"
    fi
    if [ "$of_drift" -gt 0 ]; then
      printf '骨架可选资产齐全（%s 个），但内容漂移 %s 处（模板所有，见 '\''ponygo upgrade'\''）：%s\n' "$of_total" "$of_drift" "${SKEL_OPT_DRIFT_LIST}"
    elif [ -n "$of_why" ]; then
      printf '骨架可选资产齐全（%s 个库文件%s）\n' "$of_total" "$of_why"
    else
      printf '骨架可选资产齐全（%s 个库文件，逐字节比对）\n' "$of_total"
    fi
  fi

  # 植入基线摘要（U8 契约 §1.5）：位置在「骨架可选资产」段之后、'  决策数：' 之前；
  # 与 audit 同一实现（implant_baseline_line），观察项——不改退出码、不进 JSON 词表。
  implant_baseline_line

  # 技能三层归属一次求值——只为 --json 的 skills 块（人读面在 audit；status 不判分）。
  compute_skills_state
  local n_dec=0
  n_dec=$(count_decisions)
  printf '  决策数：%s\n' "$n_dec"
  echo ""
  # 治理门接线现场（本地层 2.4 同口径 + 远端层按 forge 证据报告，§6.3）——报告性，不改退出码
  gate_wiring_report
  echo ""
  if [ "$missing" -gt 0 ]; then
    echo "下一步（去下一级 / 补缺口）："
    [ ! -f "$META_YAML" ] && echo "  - 补 $META_YAML（level: 0）"
    echo "  骨架不完整，exit 1（机器可查的缺口 = 非零退出）。"
    status_done 1
  else
    echo "骨架完整。"
    # 级自洽验证：失败项输出取代"去下一级"建议文本（不叠床架屋）
    if ! verify_ladder "$lv"; then status_level_gap_line "$(level_as_int "$lv")"; status_done 1; fi
    status_level_gap_line "$(level_as_int "$lv")"
    case "$lv" in
      0|1) echo "去 L$((lv+1))：见 https://github.com/lanhui100/ponygo/blob/main/maturity-ladder.md 对应级退出标准与布尔检查项。" ;;
      2)   echo "已达机械判定的上限。L3+ 为「靠 review」的目标画像，按需选装。" ;;
      *)   echo "已声明 $(fmt_level "$lv")，但 L3-L5 属目标画像：请对照 https://github.com/lanhui100/ponygo/blob/main/maturity-ladder.md §2 的依赖清单自证，否则视为散文（P6 诚实条款）。" ;;
    esac
  fi
  status_done 0
}

# ---------- upgrade 漂移报告（v2.4：Q2=A） ----------
# 比对宇宙 = s14 的 10 个文件精确路径（详见 tests/run.sh s14/s31），不另立清单文件（第三副本，slop 第一条）。
# 语义：漂移是**观察**不是承诺（status 管骨架缺口 exit 1，upgrade 管"与模板差多少"）；默认 exit 0，
# --check 漂移非零供 CI。宇宙外文件（根 README / meta.yaml / 已填 constitution / 根 AGENTS.md /
# CLAUDE.md / classes.local / docs-tier/exemptions 等）不判漂移——"无基线"不判定，报告头一句话声明盲区。
# 已激活 docs-tier 实例：`.meta/docs-tier/README.md` 不参与漂移比对（激活必改写该文件，比对即恒漂移、
# --check 恒红）。实例侧口径：生成物仍是模板态（由 write_skeleton 的 heredoc 提供）；s14 用同一判据分支，
# 不再假定"仓库文件 = 模板"——模板仓自身也可以是一个已激活实例。
# 教训归因（假漂移历史）真源：TASK-002 双审，见 docs/dev-team/reviews/——不塞进用户可见输出。
# 门禁资产只登记**不可变**的 A1/A2/A4/A6/A7/A8/A9（§6.3/R8）：A3（.githooks/pre-commit）与 A5（workflow）
# 是实例可编辑文件（有人会追加自己的钩子逻辑、改 CI 触发），进表 = 三仓永久 drift 红。
# 十七文件 = 十文件骨架 + 门禁资产 A1/A2/A4/A6/A7/A8/A9
# （A6/A7 = 归档 SHA-256 封印门与其负样本自检；A8/A9 = 引用残留门与其负样本自检）。
UPGRADE_UNIVERSE=".agents/notes/README.md .agents/skills/README.md .meta/docs-tier/README.md \
.agents/skills/write-adr/SKILL.md .agents/skills/write-adr/verify-note.sh \
.agents/skills/governance-review/SKILL.md .meta/gates/README.md \
.agents/skills/change-review/SKILL.md .agents/notes/AGENTS.md .agents/notes/archived/AGENTS.md \
.meta/gates/adr-verify.sh .meta/gates/adr-verify.spec.sh .meta/gates/ci-verify.sh \
.meta/gates/archive-verify.sh .meta/gates/archive-verify.spec.sh \
.meta/gates/no-residue.sh .meta/gates/no-residue.spec.sh"

# ---------- 框架门资产集合（P0-4，2026-11-11）：UPGRADE_UNIVERSE 的**判定子集** ----------
# 语义：这些文件是框架不可变门资产（A1/A2/A4/A6/A7），实例侧不编辑；它们与模板不一致
# = 门**可能被替换/弱化**（形状判据仍绿，字节已变），故漂移判 vl_fail，而不是观察项。
# 其余 universe 文件（README / AGENTS / SKILL）漂移仍是 WARN 观察项（不改退出码）——
# 那是文档面，实例确实会改，判 FAIL 等于逼人 fork 模板。
# 契约冻结清单（5 文件）；A8/A9（no-residue.*）暂留观察项，扩张需新契约。
GATE_ASSET_UNIVERSE=".meta/gates/adr-verify.sh .meta/gates/adr-verify.spec.sh .meta/gates/ci-verify.sh \
.meta/gates/archive-verify.sh .meta/gates/archive-verify.spec.sh"

# 框架门资产名单（P0-2 的「实例门」排除集）：从 UPGRADE_UNIVERSE 的 .meta/gates/ 子集**派生**，
# 不再手抄文件名。为什么派生：手抄四个名字时，未来新增的框架门（A8/A9 就是这么来的）不会自动进
# 排除集，2.3 会把框架资产误算成「实例自己的门」——判据白送分且无人发现（第二份清单 = 漂移源）。
#   framework_gate_names       → 非 spec 框架门（A1/A4/A6/A8…）：不计入实例门
#   framework_gate_names all   → 含 spec 的框架门资产全集（A1/A2/A4/A6/A7/A8/A9）：不计入「有实质门禁」计分
framework_gate_names() {
  local f
  for f in $UPGRADE_UNIVERSE; do
    case "$f" in
      .meta/gates/*)
        case "${f##*/}" in
          *.spec.*) [ "${1:-}" = "all" ] && printf '%s\n' "${f##*/}" ;;
          *) printf '%s\n' "${f##*/}" ;;
        esac
        ;;
    esac
  done
}
is_framework_gate() { # <文件名> → 0 = 不计入实例门的框架门（非 spec 资产）
  framework_gate_names | grep -qxF -- "$1"
}
is_framework_gate_asset() { # <文件名> → 0 = 框架门资产（含 .spec.*，用于「实质门禁」计分排除）
  framework_gate_names all | grep -qxF -- "$1"
}

# ---------- 可选资产宇宙（OPTIONAL_UNIVERSE：模板库九文件，spec-ponygo-v2.6 §4） ----------
# 与 UPGRADE_UNIVERSE（十七文件，**不变**）并列的第二张宇宙表。语义差别只有一条：
# 库文件是**可选资产**——缺失只提示，不判 drift、不计 exit 1（status 行 / upgrade「缺口（可选资产）」）；
# 存在即模板所有，与模板不一致照常报 drift（库正文由 write_skeleton 的 heredoc 提供，EOL 归一逐字节）。
# 为什么与十七文件分表而不是并表：并表会让每个历史实例的 `status` 在获得库的那一刻之前恒红，
# 与「可选」语义矛盾（决策见 .agents/notes/implemented/process/2026-11-10-skill-tiers-library-and-shape-audit.md）。
OPTIONAL_UNIVERSE=".meta/skills-library/README.md .meta/skills-library/install.sh \
.meta/skills-library/catalog.tsv \
.meta/skills-library/pg-delivery-checks/SKILL.md .meta/skills-library/pg-find-simplifications/SKILL.md \
.meta/skills-library/pg-doc-hygiene/SKILL.md .meta/skills-library/pg-test-reliability/SKILL.md \
.meta/skills-library/pg-upgrade-guide/SKILL.md .meta/skills-library/pg-gc-agent-notes/SKILL.md \
.meta/skills-library/pg-pr-description/SKILL.md \
.meta/skills-library/pg-public-content-check/SKILL.md"

# ---------- 骨架缺口补齐（`ponygo init --repair-skeleton`；F3：并入 init，不新增顶层命令） ----------
# 命令面固定六条（ADR 2026-08-30-six-command-surface）：骨架补缺是 init 的一个旗标，不是新命令。
# 口径与 cmd_upgrade **完全同一**：同一 UPGRADE_UNIVERSE（十七文件）+ 同一模板基准（write_skeleton 0）。
# 铁律：
#   - 只补**缺失**：已存在文件（含内容已漂移的实例文件）一律一字不动，绝不覆盖；
#   - 写入走 write_atomic（同目录 mktemp + mv 原子替换）——中断/并发下不留 0 字节半截文件；
#   - 权限位取自模板（模板里可执行的仍可执行：A1/A2/A4 = 755），不替人改既有文件权限。
# 输出契约：N>0 → 「骨架补齐：N」；N=0 → 「骨架零缺口」。--dry-run 只打印计划、零落盘。
# 返回：0 无写失败；1 有写失败/模板基准不可得（写失败另登记 gate_write_fail，由 init 汇总非零）。
# 骨架补齐的清理状态（文件级：信号 handler 可能在函数返回后触发，故不放 local）
REPAIR_TMP=""; REPAIR_LOCKFILE=""; REPAIR_LOCKDIR=""
# 幂等收口：临时目录 + 持锁 fd + mkdir 降级锁目录；重复调用无害（正常/报错/信号三条路径共用）
repair_skeleton_cleanup() {
  if [ -n "${REPAIR_TMP:-}" ]; then rm -rf "${REPAIR_TMP}" 2>/dev/null || true; REPAIR_TMP=""; fi
  if [ -n "${REPAIR_LOCKFILE:-}" ]; then { exec 8>&-; } 2>/dev/null || true; REPAIR_LOCKFILE=""; fi
  if [ -n "${REPAIR_LOCKDIR:-}" ]; then rmdir "${REPAIR_LOCKDIR}" 2>/dev/null || true; REPAIR_LOCKDIR=""; fi
  return 0
}

repair_skeleton_gaps() { # <dry:0|1>
  local dry="${1:-0}" f mode n=0 fails=0 gd="" w=0
  local lockfile="" lk="" trap_exit="" trap_int="" trap_term=""
  # 失败登记铁律（W3-1）：本函数任何一条失败路径都必须 `gate_write_fail` 登记，由 cmd_init 的
  # gate_assembly_failed 统一打印清单并 exit 1——warn 一句后 return 0 就是「骨架仍缺但机器说成功」。
  # 并发锁（W3-6）：与 ensure_gate_wiring **同一把锁**，路径解析也同一套（git-common-dir + pwd -P；
  # `git rev-parse --git-dir` 在 linked worktree 下会指向 .git/worktrees/<name>，等于第二把锁）。
  # flock 缺失时降级 mkdir 原子锁（与装配同一降级路径）。dry-run 不写盘、不取锁。
  if [ "$dry" != "1" ] && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    gd=$(git rev-parse --git-common-dir 2>/dev/null || true)
    [ -n "$gd" ] || gd=$(git rev-parse --git-dir 2>/dev/null || true)
    if [ -n "$gd" ]; then
      gd=$(cd "$gd" 2>/dev/null && pwd -P) || gd=""
      if [ -n "$gd" ] && [ -d "$gd" ]; then lockfile="$gd/ponygo-init.lock"; fi
    fi
  fi
  if [ -n "$lockfile" ]; then
    if command -v flock >/dev/null 2>&1; then
      if exec 8>>"$lockfile"; then
        REPAIR_LOCKFILE="$lockfile"
        flock -w 10 8 || warn "骨架补齐锁等待超时（10s，$lockfile）→ 继续；写入仍为 mktemp+mv 原子替换"
      else
        # W6-2：打开锁失败不得静默降级（装配路径同样 WARN）——本次无锁继续，但必须说出来
        warn "无法打开骨架补齐锁文件（$lockfile）→ 本次无锁继续；写入仍为 mktemp+mv 原子替换"
      fi
    else
      lk="$lockfile.d"
      while ! mkdir "$lk" 2>/dev/null; do
        w=$((w+1))
        if [ "$w" -ge 100 ]; then
          warn "骨架补齐锁等待超时（10s，$lk）→ 继续；写入仍为 mktemp+mv 原子替换"
          lk=""
          break
        fi
        sleep 0.1
      done
      if [ -n "$lk" ]; then REPAIR_LOCKDIR="$lk"; fi
    fi
  fi
  # 清理收口（W3-2/W3-3）：EXIT/INT/TERM 三钩（与 cmd_upgrade 同款写法），任何退出路径都释放
  # 临时目录 + 持锁 fd；INT/TERM 保留入口层既有语义（observe 临时文件清理 + 130/143 退出码）。
  trap_exit=$(trap -p EXIT); trap_int=$(trap -p INT); trap_term=$(trap -p TERM)
  trap 'repair_skeleton_cleanup' EXIT
  trap 'repair_skeleton_cleanup; observe_tmp_cleanup; trap - EXIT INT TERM; exit 130' INT
  trap 'repair_skeleton_cleanup; observe_tmp_cleanup; trap - EXIT INT TERM; exit 143' TERM
  if ! REPAIR_TMP=$(mktemp -d 2>/dev/null); then
    REPAIR_TMP=""
    warn "骨架补齐：无法创建临时目录——本次未写任何文件，骨架缺口仍在"
    gate_write_fail "骨架补齐（UPGRADE_UNIVERSE 十七文件）" "mktemp -d 失败——无法生成模板基准，骨架缺口未被补齐"
    repair_skeleton_cleanup
    if [ -n "$trap_exit" ]; then eval "$trap_exit"; else trap - EXIT; fi
    if [ -n "$trap_int" ]; then eval "$trap_int"; else trap - INT; fi
    if [ -n "$trap_term" ]; then eval "$trap_term"; else trap - TERM; fi
    return 1
  fi
  if ! ( cd "$REPAIR_TMP" && write_skeleton 0 ) >/dev/null 2>&1; then
    warn "骨架补齐：无法生成模板基准（write_skeleton 失败）——本次未写任何文件，骨架缺口仍在"
    gate_write_fail "骨架补齐（UPGRADE_UNIVERSE 十七文件）" "模板基准生成失败（write_skeleton 0 非零）——骨架缺口未被补齐"
    fails=1
  else
    for f in $UPGRADE_UNIVERSE; do
      [ -f "$f" ] && continue   # 已存在（含内容漂移）→ 一字不动：只补缺失，绝不覆盖
      if [ ! -f "$REPAIR_TMP/$f" ]; then
        warn "骨架补齐：模板基准缺 $f（UPGRADE_UNIVERSE 与 write_skeleton 生成集漂移）→ 该项仍是缺失态"
        gate_write_fail "$f" "模板基准缺该文件（UPGRADE_UNIVERSE 与 write_skeleton 生成集漂移）——该骨架文件仍是缺失态"
        fails=1
        continue
      fi
      n=$((n+1))
      if [ "$dry" = "1" ]; then
        info "[dry-run] 将补骨架文件 $f（缺失；不覆盖既有文件，权限同模板）"
        continue
      fi
      mode=$(file_mode "$REPAIR_TMP/$f")
      if write_atomic "$f" "$mode" < "$REPAIR_TMP/$f"; then
        info "补骨架文件：$f"
      else
        gate_write_fail "$f" "骨架补齐写入失败（原子替换 mv 失败/目录不可写）——该文件仍是缺失态"
        fails=1
      fi
    done
    # 可选资产（OPTIONAL_UNIVERSE：模板库九文件）——历史项目获得库的唯一路径（spec §4）。
    # 与十七文件的差别只有退出码语义：库是**可选资产**，缺口/写入失败只提示（warn），
    # 不登记 gate_write_fail、不改 exit 1（缺失由 'ponygo status' 的可选资产缺口行 + audit 的
    # skill_library_missing 提示表达）。只补缺失、绝不覆盖的纪律与十七文件完全相同。
    for f in $OPTIONAL_UNIVERSE; do
      [ -f "$f" ] && continue   # 已存在（含内容漂移）→ 一字不动：只补缺失，绝不覆盖
      if [ ! -f "$REPAIR_TMP/$f" ]; then
        warn "骨架补齐：模板基准缺可选资产 $f（OPTIONAL_UNIVERSE 与 write_skeleton 生成集漂移）→ 该项仍是缺失态"
        continue
      fi
      n=$((n+1))
      if [ "$dry" = "1" ]; then
        info "[dry-run] 将补库文件 $f（缺失；可选资产，不覆盖既有文件，权限同模板）"
        continue
      fi
      mode=$(file_mode "$REPAIR_TMP/$f")
      if write_atomic "$f" "$mode" < "$REPAIR_TMP/$f"; then
        info "补库文件（可选资产）：$f"
      else
        warn "骨架补齐：可选资产写入失败 $f（目录不可写 / 原子替换失败）→ 该项仍是缺失态；不计入 exit 1"
      fi
    done
  fi
  repair_skeleton_cleanup
  if [ -n "$trap_exit" ]; then eval "$trap_exit"; else trap - EXIT; fi
  if [ -n "$trap_int" ]; then eval "$trap_int"; else trap - INT; fi
  if [ -n "$trap_term" ]; then eval "$trap_term"; else trap - TERM; fi
  if [ "$fails" -ne 0 ]; then
    warn "骨架补齐未完成——见下方失败清单（本次不打印「骨架零缺口」，也不得报成功）"
    return 1
  fi
  if [ "$n" -eq 0 ]; then
    printf '骨架零缺口（UPGRADE_UNIVERSE 十七文件齐全，未写任何文件）\n'
  else
    printf '骨架补齐：%s\n' "$n"
    info "骨架补齐只补缺失项：既有十七文件一字不动（缺口口径与 'ponygo upgrade' 同一宇宙表）"
  fi
  return 0
}

# ---------- upgrade apply（D4：把宇宙内文件刷新为内嵌模板的**写路径**） ----------
# 为什么是位置子命令而不是旗标：旗标预算受 flag-budget ADR 约束（零新旗标）；语义上 apply 是
# upgrade 的写路径变体，位置词不会被误当"只读检查"。
# 与 --check 的**共同口径**（禁第二份判断）：
#   - 同一宇宙表 UPGRADE_UNIVERSE（十七文件）；
#   - 同一模板基准（write_skeleton 0 到 mktemp 目录）；
#   - 同一 docs-tier 跳过规则（已激活实例的 .meta/docs-tier/README.md 不参与比对/刷新）；
#   - 同一内容比较口径（EOL 归一后 diff）。
# 差别只在**有漂移时做什么**：--check 报 drift 并非零退出；apply 原子写回模板字节。
cmd_upgrade_apply() {
  echo "===== ponygo upgrade apply ====="
  has_meta || die "无 .meta/ 治理根（meta.yaml 缺失）——先 'ponygo init'；apply 只刷新宇宙内十七文件，不播种骨架"
  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    printf 'ponygo: WARN 不在 git 仓库内——apply 不依赖 git，但无法派生版本/血缘（与 --check 同款 WARN）\n' >&2
  fi
  local tmp="" f="" n=0 fails=0 mode="" dt_skip=0 existed=1
  tmp=$(mktemp -d) || die "无法创建临时目录——apply 未写任何文件"
  trap 'rm -rf "${tmp:-}" 2>/dev/null || true; trap - EXIT INT TERM' EXIT INT TERM
  ( cd "$tmp" && write_skeleton 0 ) >/dev/null 2>&1 \
    || { rm -rf "$tmp"; trap - EXIT INT TERM; die "无法生成模板基准（write_skeleton 0 非零）——apply 未写任何文件"; }
  # docs-tier 已激活实例：该文件跳过（与 --check 完全同一口径）
  if [ -f "$META_DIR/docs-tier/README.md" ] && grep -q '## 已激活文档家清单' "$META_DIR/docs-tier/README.md"; then
    dt_skip=1
    echo "注：docs-tier 已激活实例——.meta/docs-tier/README.md 跳过刷新（与 --check 同口径：激活必改写它，覆盖即抹掉实例申报）；其余十六文件照常处理。"
  fi
  for f in $UPGRADE_UNIVERSE; do
    [ "$dt_skip" = "1" ] && [ "$f" = ".meta/docs-tier/README.md" ] && continue
    if [ ! -f "$tmp/$f" ]; then
      printf '内部不一致: 模板基准缺 %s（UPGRADE_UNIVERSE 与 write_skeleton 生成集漂移）——该项未刷新\n' "$f" >&2
      fails=$((fails+1)); continue
    fi
    mode=$(file_mode "$tmp/$f")
    # 内容一致（EOL 归一后）→ 一字不动。这条是幂等的机械保证：第二次 apply 必报「零变更」。
    if [ -f "$f" ] && diff -q <(tr -d '\r' < "$f") <(tr -d '\r' < "$tmp/$f") >/dev/null 2>&1; then
      continue
    fi
    existed=1
    [ -f "$f" ] || existed=0
    if write_atomic "$f" "$mode" < "$tmp/$f"; then
      n=$((n+1))
      if [ "$existed" = "1" ]; then info "应用（刷新）：$f"; else info "应用（补缺失）：$f"; fi
    else
      printf 'ponygo: WARN 写入失败：%s（目录不可写 / 原子替换失败）→ 该项未刷新\n' "$f" >&2
      fails=$((fails+1))
    fi
  done
  # 可选资产（OPTIONAL_UNIVERSE：模板库九文件）：只刷新**已在场**的库文件——库文件是模板所有，
  # 在场即受模板约束（与 --check 的 drift 口径同源）；**缺失不补**，库文件的缺失由
  # 'ponygo init --repair-skeleton' 只补缺失负责，apply 不越界创建可选资产。
  for f in $OPTIONAL_UNIVERSE; do
    [ -f "$f" ] || continue
    if [ ! -f "$tmp/$f" ]; then
      printf '内部不一致: 模板基准缺可选资产 %s（OPTIONAL_UNIVERSE 与 write_skeleton 生成集漂移）——该项未刷新\n' "$f" >&2
      continue
    fi
    if diff -q <(tr -d '\r' < "$f") <(tr -d '\r' < "$tmp/$f") >/dev/null 2>&1; then
      continue
    fi
    mode=$(file_mode "$tmp/$f")
    if write_atomic "$f" "$mode" < "$tmp/$f"; then
      n=$((n+1)); info "应用（刷新可选资产）：$f"
    else
      printf 'ponygo: WARN 写入失败：%s（可选资产，目录不可写 / 原子替换失败）→ 该项未刷新\n' "$f" >&2
      fails=$((fails+1))
    fi
  done
  rm -rf "$tmp"; trap - EXIT INT TERM
  if [ "$fails" -ne 0 ]; then
    printf 'apply 未完成：%s 项写入失败（见上）；本次成功应用 %s 处\n' "$fails" "$n"
    return 1
  fi
  if [ "$n" -eq 0 ]; then
    printf 'apply 零变更（宇宙内十七文件与在场库文件已与内嵌模板一致，未写任何文件）\n'
  else
    printf '应用 %s 处（宇宙内十七文件与在场库文件已与内嵌模板对齐；跑 ponygo upgrade --check 复核零漂移）\n' "$n"
  fi
  # U8（契约 §1.4）：apply 是**唯一**重签路径——刷新成功即重写 files 与 created_at（无刷新旗标）。
  # 零变更也重签：本次 apply 已把"实例此刻认同模板字节"这件事重新证明了一次（provenance 是陈述，不是版本号）。
  # 写失败只 WARN，**不改既有 apply 语义/退出码**（provenance 不是门，§9）。
  local seed_gen=""
  seed_gen=$(date '+%Y-%m-%dT%H:%M:%S%z')
  if seed_write "$seed_gen"; then
    info "seed：已随 upgrade apply 重签（$seed_gen）"
  else
    printf 'ponygo: WARN seed 重签失败：%s 未写（apply 结果不受影响）；修法：确认 %s 可写后重跑本命令\n' "$SEED_REL" "$META_DIR" >&2
  fi
  return 0
}

cmd_upgrade() {
  echo "===== ponygo upgrade ====="
  # 升级纪律最先打印（任何分支都可见；s15 空目录用例断言其存在）
  echo "升级纪律（首版不实际执行 diff 合并，那是 v+2 能力）："
  echo "  1) 实例化禁止 cp -r / degit 抹历史——保留 fork 图方可跟随升级。"
  echo "  2) 保留血缘：git remote add upstream <ponygo 模板> && git fetch upstream && git merge upstream/main"
  echo "  3) 已失去血缘（cp 产生）→ 升级退化为人肉对照，漂移自担（诚实声明，勿假装可自动升级）。"
  # donot：无 .meta/ → die 并指引 init（对齐 retire/status）。真·空目录（s15 历史 fixture，仅 .git 也算空）
  # 温和跳过，有实质内容的目录（s31③ fixture：有 README 或任何文件）die——两种 fixture 语义不同（spec §8 s31③ / D2 修法）。
  if ! has_meta; then
    if [ -z "$(ls -A . 2>/dev/null | grep -v '^\.git$')" ]; then
      echo "无 .meta/ 治理根（空目录）——无可漂移基线。先 'ponygo init' 播种，再看本报告。"
      echo "tmpdir 已清理"
      return 0
    fi
    die "无 .meta/ 治理根（meta.yaml 缺失）——先 'ponygo init' 再跟随升级"
  fi
  # donot：非 git → WARN（对齐 status；漂移参照 git 血缘时不可用，退化为纯文件比对）
  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    printf 'ponygo: WARN 不在 git 仓库内——无法从 git 派生版本/血缘，漂移报告退化为纯文件比对（对齐 status 的 WARN）\n' >&2
  fi
  # donot：无 level → 按 L0 处理（read_level 三态之"缺文件/缺 level 行"；空值/畸形仍走 0.4 FAIL 语义，不走 L0）
  local lv=""
  lv=$(read_level)
  case "$lv" in
    ''|*[!0-9]*) echo "当前 level：缺失/非法（按 L0 处理漂移基线；level 合法性请交给 'ponygo status' 的 0.4 判据）" ;;
    *)            echo "当前 level：$(fmt_level "$lv")" ;;
  esac
  # 报告头：盲区声明（升级纪律已在函数头打印）
  echo "漂移报告：本报告只覆盖 s14 宇宙内十七文件（十文件骨架 + 门禁资产 A1/A2/A4/A6/A7/A8/A9）；宇宙外文件无基线，不判定。漂移=观察，非承诺违例（status 管承诺）。"
  # 已激活 docs-tier 实例：本文件不参与漂移比对（激活必改写该文件，比对即恒漂移、--check 恒红）。
  # 实例侧口径：生成物仍是模板态（由 write_skeleton 的 heredoc 提供）；s14 用同一判据分支，
  # 不再假定"仓库文件 = 模板"——模板仓自身也可以是一个已激活实例。
  local dt_skip=0
  if [ -f "$META_DIR/docs-tier/README.md" ] && grep -q '## 已激活文档家清单' "$META_DIR/docs-tier/README.md"; then
    dt_skip=1
    echo "注：docs-tier 已激活实例——.meta/docs-tier/README.md 不参与漂移比对（本仓该文件是激活版，模板基准仍是 heredoc 提供的模板态）；其余十六文件照常比对（宇宙 17 − 本文件 1）。"
  fi
  # 生成模板基准（临时目录，用 write_skeleton 同源 heredoc；eol 归一后逐字节比对）。
  # write_skeleton 是当前进程内的函数（相对路径常量），在子 shell cd 后调用即生成一套模板骨架。
  local tmp="" f="" drift_n=0 missing_n=0
  # U8（契约 §1.2）：分类计数（in-sync/stale/modified/unknown）。漂移是观察，分类也不改退出码。
  local insync_n=0 cls_stale=0 cls_mod=0 cls_unk=0 cur_sha="" tpl_sha="" cls=""
  tmp=$(mktemp -d) || die "无法创建临时目录"
  trap 'rm -rf "${tmp:-}" 2>/dev/null || true; trap - EXIT INT TERM' EXIT INT TERM
  ( cd "$tmp" && write_skeleton 0 ) >/dev/null 2>&1 || { rm -rf "$tmp"; trap - EXIT INT TERM; die "无法生成模板基准"; }
  # U8：加载植入基线（只读）。缺失 → 全部漂移 unknown；损坏 → 同样降级 + WARN。
  # **两条都不改退出码**（§9：把 provenance 变成门 = 重演 upgrade cliff）。
  seed_read
  if [ "$SEED_STATE" = "corrupt" ]; then
    printf 'ponygo: WARN %s 损坏（§2.2 顶层键/schema/条目不合规）→ 漂移分类降级为 unknown（不改退出码）\n' "$SEED_REL" >&2
  fi
  for f in $UPGRADE_UNIVERSE; do
    # P2-1：docs-tier 已激活实例跳过该文件比对（激活必改写该文件，比对恒漂移）
    [ "$dt_skip" = "1" ] && [ "$f" = ".meta/docs-tier/README.md" ] && continue
    if [ ! -f "$f" ]; then
      # 缺骨架文件（实例侧缺失）：gates/README 是"仅空目录时生成"的条件写入口——
      # gates 目录已有实质门禁时缺 README 报"缺口"（缺骨架文件）而非"漂移"（D2 边界）
      missing_n=$((missing_n+1))
      # W3-B/W6：同口径——无有效内容的文件不算「已有实质门禁」
      # （否则空文件/注释-only 文件即可把该缺口判成 README 分支）
      local gu=0 guf=""
      if [ "$f" = ".meta/gates/README.md" ] && [ -d "$META_DIR/gates" ]; then
        while IFS= read -r -d '' guf; do
          if file_has_content "$guf"; then gu=1; break; fi
        done < <(find "$META_DIR/gates" -maxdepth 1 -type f \
            ! -name 'README.md' ! -name '.gitkeep' -print0 2>/dev/null)
      fi
      if [ "$f" = ".meta/gates/README.md" ] && [ "$gu" = "1" ]; then
        echo "缺口: $f（gates/ 已有实质门禁但缺 README——跑 'ponygo init --repair-skeleton' 只补缺失，或手建）"
      else
        echo "缺口: $f（缺骨架文件——跑 'ponygo init --repair-skeleton' 补全后再跟随升级）"
      fi
      continue
    fi
    # P3-1：模板侧缺失 = 清单与 write_skeleton 生成集漂移（内部不一致），报内部错误而非误归 drift
    if [ ! -f "$tmp/$f" ]; then
      missing_n=$((missing_n+1))
      echo "内部不一致: 模板基准缺 $f（UPGRADE_UNIVERSE 与 write_skeleton 生成集漂移——联系维护者对齐清单或生成逻辑）"
      continue
    fi
    if ! diff -q <(tr -d '\r' < "$f") <(tr -d '\r' < "$tmp/$f") >/dev/null 2>&1; then
      drift_n=$((drift_n+1))
      # U8（契约 §1.2/§3.1）：既有 `drift: <path>` 前缀**逐字节不变**，只在行尾追加分类后缀。
      # 分类走 seed_classify（唯一实现：status/audit 的 §1.5 摘要行用同一函数，禁第二份判据）。
      cur_sha=$(seed_eol_sha "$f"); tpl_sha=$(seed_eol_sha "$tmp/$f")
      cls=$(seed_classify "$f" "$cur_sha" "$tpl_sha")
      case "$cls" in
        stale)    cls_stale=$((cls_stale+1)) ;;
        modified) cls_mod=$((cls_mod+1)) ;;
        *)        cls_unk=$((cls_unk+1)) ;;
      esac
      echo "drift: $f  [$cls]"
    else
      insync_n=$((insync_n+1))
    fi
  done
  # ---- 可选资产（OPTIONAL_UNIVERSE = 模板库九文件；spec §4 语义与十七文件不同）----
  # 缺失 → 打印「缺口（可选资产）」：**不判 drift、不改退出码**（历史实例可暂不装库，
  # 缺失只由 status 的可选资产缺口行 / audit 的 skill_library_missing 提示表达）；
  # 存在但与模板不一致 → 照常报 drift（库文件是模板所有，实例改动即漂移）。
  local opt_missing_n=0 opt_undecided=0
  for f in $OPTIONAL_UNIVERSE; do
    if [ ! -f "$f" ]; then
      opt_missing_n=$((opt_missing_n+1))
      echo "缺口（可选资产）: $f（可选资产缺失——跑 'ponygo init --repair-skeleton' 只补缺失；不计入退出码）"
      continue
    fi
    if [ ! -f "$tmp/$f" ]; then opt_undecided=$((opt_undecided+1)); continue; fi
    if ! diff -q <(tr -d '\r' < "$f") <(tr -d '\r' < "$tmp/$f") >/dev/null 2>&1; then
      drift_n=$((drift_n+1))
      echo "drift: $f"
    fi
  done
  rm -rf "$tmp"
  trap - EXIT INT TERM
  if [ "$drift_n" -eq 0 ] && [ "$missing_n" -eq 0 ]; then
    echo "宇宙内十七文件与模板基准一致，零漂移。"
  else
    echo "发现 $drift_n 处漂移 + $missing_n 处缺口（drift:/缺口: 前缀行）——离线源是模板基准，逐条合入或按升级纪律重建血缘。"
  fi
  if [ "$opt_missing_n" -gt 0 ]; then
    echo "可选资产缺口 $opt_missing_n 处（见上「缺口（可选资产）」行；可选资产缺失不判 drift、不改退出码）"
  elif [ "$opt_undecided" -gt 0 ]; then
    echo "可选资产 $opt_undecided 个未比对（模板基准缺该文件——观察项，不计入漂移）"
  fi
  # U8（契约 §1.2）：seed 分类计数摘要 / 无 seed 时的修法提示。位置 = 可选资产段之后、
  # `tmpdir 已清理` 之前（契约指定）。分类与 seed 状态**都不改退出码**。
  if [ "$SEED_STATE" = "ok" ]; then
    printf 'seed 分类：in-sync %s / stale %s / modified %s / unknown %s（seed 生成于 %s，framework %s）\n' \
      "$insync_n" "$cls_stale" "$cls_mod" "$cls_unk" "$SEED_CREATED_AT" "${SEED_COMMIT:-（空串——无 git 血缘）}"
  elif [ "$SEED_STATE" = "corrupt" ]; then
    printf 'seed：%s 损坏（§2.2 口径不合规）→ 全部漂移按 unknown 归类；修法：重跑 '\''ponygo upgrade apply'\'' 重签 seed\n' "$SEED_REL"
  else
    printf 'seed：未找到 %s（旧实例植入无基线）→ 全部漂移按 unknown 归类；修法：跑 '\''ponygo upgrade apply'\'' 重签 seed（或删掉该文件后重跑 ponygo init）\n' "$SEED_REL"
  fi
  echo "tmpdir 已清理"
  # exit 语义：默认报告 exit 0（漂移是观察）；--check 漂移**或缺口**非零（供 CI——删骨架文件比内容漂移更严重，CI 应拦住）
  if [ "${UPGRADE_CHECK:-0}" = "1" ]; then
    [ "$drift_n" -eq 0 ] && [ "$missing_n" -eq 0 ] || exit 1
  fi
  return 0
}

# ---------- upgrade adopt：存量违例基线棘轮（W0/U6） ----------
# 命令面：**不是**第七个顶层命令——`adopt` 是 upgrade 的位置模式（与 apply 同款先例，
# 见 implemented/process/2026-08-30-six-command-surface.md 与 2026-11-07-flag-budget.md；
# 冻结核验 tests/acceptance/auditfix/f3_repair_idempotent.sh 把顶层命令词集合钉死为 7 词）。
# 契约：.dev-team/contract-w0-u6-u8.md（§1.1 CLI 表面 / §2.1 基线 schema / §4 退出码矩阵 / §7 待实现清单）。
# 违例来源 MUST shell out 到 `bash .agents/skills/write-adr/verify-note.sh --json`（整树模式、无路径参数），
# 本命令只读其 violations[] 的 file/criterion/fingerprint 与 baseline 块——**不复刻任何 1.x 判据、
# 不自己算 fingerprint**（P9：一份判据一份实现；两份必然漂移）。基线状态（corrupt/expired）也由它判定。
# 棘轮语义（§1.1.6）：新增违例**无开关**直接并入；出册条目自动删除（只收紧不膨胀）；
#   过期按**全新冻结**处理（旧 entries 不参与运算）。写盘走同目录 mktemp + mv 原子替换，权限 644。

# --json 单行机读面（§1.1.3，schema=ponygo.upgrade-adopt/1）；人类报告在 --json 时整体改道 stderr。
adopt_json_emit() { # <written 0|1> <dry_run 0|1> <expires_at 字面量（带引号或 null）> <entries> <previous_entries> <added_json> <dropped_json> <violations_total> <exit>
  local wb="false" db="false"   # 契约 §1.1.3：written / dry_run 是 JSON 布尔字面量
  [ "$1" = "1" ] && wb="true"
  [ "$2" = "1" ] && db="true"
  printf '{"schema":"ponygo.upgrade-adopt/1","command":"upgrade","mode":"adopt","baseline":"%s","written":%s,"dry_run":%s,"expires_at":%s,"entries":%s,"previous_entries":%s,"added":[%s],"dropped":[%s],"violations_total":%s,"exit":%s}\n' \
    "$META_DIR/notes-baseline.json" "$wb" "$db" "$3" "$4" "$5" "$6" "$7" "$8" "$9"
}

# 人类报告出口：--json 时一律走 stderr（stdout 只留那行 JSON，与 audit --json 同款改道纪律）
adopt_say() { # <json 载体 0|1> <一行文本>
  if [ "$1" = "1" ]; then printf '%s\n' "$2" >&2; else printf '%s\n' "$2"; fi
}

# fail-closed 出口（§4 E-13/E-15/E-16）：人读因由走 stderr（--json 时另补一行 exit=2 的 JSON），**零落盘**
adopt_fail() { # <json 载体 0|1> <因由>
  printf 'upgrade adopt：%s\n' "$2" >&2
  [ "$1" = "1" ] && adopt_json_emit 0 0 null 0 0 "" "" 0 2
  exit 2
}

# 基线条目提取（供集合运算：删除出册项、记录 previous 头）。只读**本命令自己写的** schema 文件；
# 文件合法性由 verify-note 的 baseline 块判定（状态 corrupt 时本命令已在前面 exit 2，不做二套校验）。
# 口径：先去掉全部空白再逐对象匹配——容忍 json 工具重排（缩进/换行不该改变语义），
# 但每个对象必须恰为 file→criterion→fingerprint 三键（格式铁律，§2.1）。
adopt_read_entries() { # <基线路径> → 全局 ADOPT_OLD（"file\tcriterion\tfingerprint" 逐行）、ADOPT_OLD_GEN、ADOPT_OLD_N
  local compact="" objs="" obj f c p
  ADOPT_OLD=""; ADOPT_OLD_GEN=""; ADOPT_OLD_N=0
  [ -f "$1" ] || return 0
  compact=$(tr -d ' \t\r\n' < "$1" 2>/dev/null) || compact=""
  [ -n "$compact" ] || return 0
  ADOPT_OLD_GEN=$(printf '%s' "$compact" | sed -e 's/^{"schema":"ponygo\.notes-baseline\/1","version":1,"generated_at":"//' -e 's/","expires_at".*//')
  objs=$(printf '%s' "$compact" | grep -oE '\{"file":"[^"]*","criterion":"[^"]*","fingerprint":"[0-9a-f]{64}"\}')
  while IFS= read -r obj; do
    [ -n "$obj" ] || continue
    f=$(printf '%s' "$obj" | sed -e 's/^{"file":"//' -e 's/","criterion":.*//')
    c=$(printf '%s' "$obj" | sed -e 's/.*","criterion":"//' -e 's/","fingerprint":.*//')
    p=$(printf '%s' "$obj" | sed -e 's/.*","fingerprint":"//' -e 's/"}$//')
    # 同上：file 可空（整树级判据），只要求 criterion 非空 + 指纹 64hex
    [ -n "$c" ] || continue
    printf '%s' "$p" | grep -Eq '^[0-9a-f]{64}$' || continue
    ADOPT_OLD="$ADOPT_OLD$f"$'\t'"$c"$'\t'"$p"$'\n'
    ADOPT_OLD_N=$((ADOPT_OLD_N+1))
  done <<< "$objs"
  return 0
}

cmd_upgrade_adopt() {
  local j="${OBSERVE_JSON:-0}" dry="${DRY_RUN:-0}"
  local vn=".agents/skills/write-adr/verify-note.sh"
  local bpath="$META_DIR/notes-baseline.json"
  local sha="" ref="" today="" exp="" max="" err="" jout="" jrc=0
  local bstate="" bexp="" bcount="" ogen="" prev_ent=0 prev_gen="null"
  local viol="" cur="" ln="" obj="" cf="" cc="" cp="" added_json="" dropped_json=""
  local n_cur=0 n_add=0 n_drop=0 idx=0 sep="" pfx="" gen="" rest="" f="" c="" p=""
  local added_lines="" dropped_lines="" content="" oldset=" " curset=" "
  ADOPT_OLD=""; ADOPT_OLD_GEN=""; ADOPT_OLD_N=0

  # ---- 前置 fail-closed（§1.1.2 第 2 条）----
  [ -d "$META_DIR" ] || adopt_fail "$j" "缺治理根 $META_DIR/（先 ponygo init）"
  [ -f "$vn" ] || adopt_fail "$j" "缺约定资产 $vn（先 ponygo init 或 ponygo upgrade apply）"
  command -v sha256sum >/dev/null 2>&1 && sha=sha256sum
  [ -n "$sha" ] || { command -v shasum >/dev/null 2>&1 && sha=shasum; }
  [ -n "$sha" ] || adopt_fail "$j" "缺少 sha256 工具（需要 sha256sum 或 shasum -a 256）"
  date -d @0 '+%Y' >/dev/null 2>&1 || adopt_fail "$j" "缺 GNU date（无法机械校验到期日；本命令 fail-closed 而非静默放行）"

  # ---- 到期日（§1.1 表：缺省 = 生成日 + 90 天；非法一律 exit 2 且零落盘）----
  today=$(date '+%Y-%m-%d')
  exp="${ADOPT_EXPIRES:-}"
  if [ -z "$exp" ]; then
    exp=$(date -d '+90 days' '+%Y-%m-%d') || adopt_fail "$j" "无法计算默认到期日（date -d '+90 days' 失败）"
  fi
  case "$exp" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
    *) adopt_fail "$j" "--expires 必须形如 YYYY-MM-DD（实得：$exp）" ;;
  esac
  date -d "$exp" >/dev/null 2>&1 || adopt_fail "$j" "--expires 不是可解析日期（$exp）"
  [ "$exp" \> "$today" ] || adopt_fail "$j" "--expires 必须严格晚于今天（今天 $today，实得 $exp）"
  max=$(date -d '+365 days' '+%Y-%m-%d')
  [ "$exp" \> "$max" ] && adopt_fail "$j" "--expires 不得超过今天+365 天（上限 $max，实得 $exp）"

  # framework_ref：40hex，取不到（无 git / 无提交）写空串——不猜分支名/tag（与 seed 同口径）
  if command -v git >/dev/null 2>&1 && git rev-parse --git-dir >/dev/null 2>&1; then
    ref=$(git rev-parse HEAD 2>/dev/null || true)
  fi
  printf '%s' "$ref" | grep -Eq '^[0-9a-f]{40}$' || ref=""

  # ---- 违例来源：verify-note.sh --json（单一口径；rc=2 原样透传 → exit 2，不得吞） ----
  err=$(mktemp 2>/dev/null) || err=""
  if [ -n "$err" ]; then
    jout=$(bash "$vn" --json 2>"$err"); jrc=$?
  else
    jout=$(bash "$vn" --json 2>/dev/null); jrc=$?
  fi
  if [ "$jrc" = "2" ]; then
    [ -n "$err" ] && cat "$err" >&2
    rm -f "$err"
    adopt_fail "$j" "verify-note.sh 判定 fail-closed（exit 2）——见上方其 stderr；本次未写盘"
  fi
  rm -f "$err"

  bstate=$(printf '%s' "$jout" | sed -n 's/.*"state":"\([a-z]*\)".*/\1/p' | head -n1)
  bexp=$(printf '%s' "$jout" | sed -n 's/.*"expires_at":"\([0-9-]*\)".*/\1/p' | head -n1)
  bcount=$(printf '%s' "$jout" | sed -n 's/.*"entries":\([0-9][0-9]*\).*/\1/p' | head -n1)
  [ -n "$bstate" ] || adopt_fail "$j" "无法解析 verify-note.sh --json 的 baseline 块（版本不匹配？）"
  [ -n "$bcount" ] || bcount=0

  # ---- 当前违例（verify-note 已按 §1.1.4 排好序；这里只展平，不重排）----
  viol=$(printf '%s' "$jout" | sed -e 's/.*"violations":\[//' -e 's/\],"counts":.*//')
  if [ -n "$viol" ] && [ "$viol" != "]" ]; then
    viol="${viol%]}"
    while IFS= read -r obj; do
      [ -n "$obj" ] || continue
      cc=$(printf '%s' "$obj" | sed -e 's/^{"criterion":"//' -e 's/","file".*//')
      cf=$(printf '%s' "$obj" | sed -e 's/.*","file":"//' -e 's/","detail".*//')
      cp=$(printf '%s' "$obj" | sed -e 's/.*","fingerprint":"//' -e 's/".*//')
      # `file` 允许为空串：1.3/1.4/1.9 是目录级/实例级判据（没有文件位），这类存量违例
      # 必须能入册，否则「冻结全部存量」对整树类判据永久失效（对抗审核 BLOCKING#2）。
      # 有效性判据改为 criterion 非空 + 指纹 64hex（空 file 不得被当成解析失败丢掉）。
      [ -n "$cc" ] || continue
      printf '%s' "$cp" | grep -Eq '^[0-9a-f]{64}$' || continue
      cur="$cur$cf"$'\t'"$cc"$'\t'"$cp"$'\n'
      n_cur=$((n_cur+1))
    done < <(printf '%s\n' "$viol" | sed 's/},{"criterion":/}\n{"criterion":/g')
  fi

  # ---- 既有基线（§1.1.6）：ok 才参与集合运算；expired 按全新冻结；absent 全量冻结 ----
  if [ "$bstate" = "ok" ] || [ "$bstate" = "expired" ]; then
    adopt_read_entries "$bpath"
    ogen="$ADOPT_OLD_GEN"
    prev_ent="$ADOPT_OLD_N"
    [ -n "$ogen" ] && prev_gen="\"$(json_escape "$ogen")\""
  fi

  # added = 当前 - 旧（无开关直接并入）；dropped = 旧 - 当前（棘轮只收紧不膨胀）
  # 集合口径：把 "file\tcriterion\tfp" 行摊成空格分隔的 token 串，**两侧各留一个空格**再匹配
  # （否则行尾指纹后面跟的是换行，`*" fp "*` 恒不命中 → 老违例被误判成"既新增又出册"）。
  if [ "$bstate" = "ok" ]; then
    oldset=" $(printf '%s' "$ADOPT_OLD" | tr '\t\n' '  ') "
    curset=" $(printf '%s' "$cur" | tr '\t\n' '  ') "
  else
    oldset=" "; curset=" "
  fi
  while IFS= read -r ln; do
    [ -n "$ln" ] || continue
    cp="${ln##*$'\t'}"
    cf="${ln%%$'\t'*}"; rest="${ln#*$'\t'}"; cc="${rest%%$'\t'*}"
    if [ "$bstate" = "ok" ]; then
      case "$oldset" in *" $cp "*) continue ;; esac
    fi
    n_add=$((n_add+1))
    added_lines="$added_lines$ln"$'\n'
    added_json="$added_json${added_json:+,}{\"file\":\"$(json_escape "$cf")\",\"criterion\":\"$(json_escape "$cc")\",\"fingerprint\":\"$cp\"}"
  done <<< "$cur"
  if [ "$bstate" = "ok" ]; then
    while IFS= read -r ln; do
      [ -n "$ln" ] || continue
      cp="${ln##*$'\t'}"
      cf="${ln%%$'\t'*}"; rest="${ln#*$'\t'}"; cc="${rest%%$'\t'*}"
      case "$curset" in *" $cp "*) continue ;; esac
      n_drop=$((n_drop+1))
      dropped_lines="$dropped_lines$ln"$'\n'
      dropped_json="$dropped_json${dropped_json:+,}{\"file\":\"$(json_escape "$cf")\",\"criterion\":\"$(json_escape "$cc")\",\"fingerprint\":\"$cp\"}"
    done <<< "$ADOPT_OLD"
  fi

  # ---- 序列化（§2.1 逐字节格式：2 空格缩进、entries 每对象独占一行、键序 file→criterion→fingerprint）----
  gen=$(date '+%Y-%m-%dT%H:%M:%S%z')
  content=$(
    printf '{\n'
    printf '  "schema": "ponygo.notes-baseline/1",\n'
    printf '  "version": 1,\n'
    printf '  "generated_at": "%s",\n' "$gen"
    printf '  "expires_at": "%s",\n' "$exp"
    printf '  "framework_ref": "%s",\n' "$ref"
    printf '  "previous": {"generated_at": %s, "entries": %d},\n' "$prev_gen" "$prev_ent"
    printf '  "delta": {"added": %d, "dropped": %d},\n' "$n_add" "$n_drop"
    if [ "$n_cur" -eq 0 ]; then
      printf '  "entries": []\n'
    else
      printf '  "entries": [\n'
      while IFS= read -r ln; do
        [ -n "$ln" ] || continue
        idx=$((idx+1))
        f="${ln%%$'\t'*}"; rest="${ln#*$'\t'}"; c="${rest%%$'\t'*}"; p="${rest#*$'\t'}"
        [ "$idx" -lt "$n_cur" ] && sep="," || sep=""
        printf '    {"file": "%s", "criterion": "%s", "fingerprint": "%s"}%s\n' \
          "$(json_escape "$f")" "$(json_escape "$c")" "$p" "$sep"
      done <<< "$cur"
      printf '  ]\n'
    fi
    printf '}\n'
  )

  # ---- 人类报告（§1.1.1 固定可 grep 行）：摘要行 → 明细行 → 写入/未写盘 ----
  [ "$dry" = "1" ] && pfx="[dry-run] " || pfx=""
  adopt_say "$j" "${pfx}存量 $n_cur（较上次 +$n_add/-$n_drop）"
  while IFS= read -r ln; do
    [ -n "$ln" ] || continue
    f="${ln%%$'\t'*}"; rest="${ln#*$'\t'}"; c="${rest%%$'\t'*}"; p="${rest#*$'\t'}"
    adopt_say "$j" "${pfx}+ $f [$c] ${p:0:12}"
  done <<< "$added_lines"
  while IFS= read -r ln; do
    [ -n "$ln" ] || continue
    f="${ln%%$'\t'*}"; rest="${ln#*$'\t'}"; c="${rest%%$'\t'*}"; p="${rest#*$'\t'}"
    adopt_say "$j" "${pfx}- $f [$c] ${p:0:12}"
  done <<< "$dropped_lines"
  if [ "$bstate" = "expired" ]; then
    adopt_say "$j" "upgrade adopt：既有基线已过期（expires_at=${bexp:-未知}），本次按全新冻结处理"
  fi

  if [ "$dry" = "1" ]; then
    if [ "$n_cur" -eq 0 ]; then
      adopt_say "$j" "[dry-run] upgrade adopt：将写入空基线（无存量违例）"
    else
      adopt_say "$j" "[dry-run] upgrade adopt：将写入 $bpath（到期 $exp，framework ${ref:-空}）"
    fi
    adopt_say "$j" "upgrade adopt：[dry-run] 未写盘"
  else
    if ! printf '%s\n' "$content" | write_atomic "$bpath" 644; then
      adopt_say "$j" "存量基线：写盘失败"
      [ "$j" = "1" ] && adopt_json_emit 0 0 "\"$exp\"" "$n_cur" "$prev_ent" "$added_json" "$dropped_json" "$n_cur" 2
      exit 2
    fi
    if [ "$n_cur" -eq 0 ]; then
      adopt_say "$j" "upgrade adopt：已写入空基线（无存量违例）"
    else
      adopt_say "$j" "upgrade adopt：已写入 $bpath（到期 $exp，framework ${ref:-空}）"
    fi
  fi

  # --json：stdout 只留这一行；exit 字段 == 真实退出码
  if [ "$j" = "1" ]; then
    if [ "$dry" = "1" ]; then
      adopt_json_emit 0 1 "\"$exp\"" "$n_cur" "$prev_ent" "$added_json" "$dropped_json" "$n_cur" 0
    else
      adopt_json_emit 1 0 "\"$exp\"" "$n_cur" "$prev_ent" "$added_json" "$dropped_json" "$n_cur" 0
    fi
  fi
  return 0
}

# ---------- 退级（停止线执行器） ----------
cmd_retire() {
  local target="${1:-}"
  if [ -z "$target" ]; then
    echo "用法：ponygo retire --level <N|off>   （注意 off 必须挂在 --level 后：ponygo retire --level off）"
    echo "  N     把 meta.yaml 的 level 改写为目标档（降级，如 2 → 1），并提示移除超档机制"
    echo "  off   整体退场：ai-surface 置 off（不再生成 AI 投影）+ level 归 0（纯 L0 长驻模式）"
    echo "说明：删除是独立工程（P9）——退级须录一条 decision 到 .agents/notes/。"
    return 0
  fi
  has_meta || die "无 .meta/ 治理根（meta.yaml 缺失）——先 'ponygo init' 再退级"
  [ -f "$META_YAML" ] || die "$META_YAML 缺失或不是常规文件——先 'ponygo init' 再退级"
  case "$target" in
    off)
      # wave-5：无交互确认（收到即执行）；--dry-run 仍须零落盘
      if [ "${DRY_RUN:-0}" = "1" ]; then
        info "[dry-run] 把 ai-surface 置 off 且 level 归 0（整体退场到纯 L0 长驻模式）"
        return 0
      fi
      sed -i 's/^level:.*/level: 0/' "$META_YAML"
      grep -qE '^ai-surface:' "$META_YAML" || printf 'ai-surface: off\n' >> "$META_YAML"
      sed -i 's/^ai-surface:.*/ai-surface: off/' "$META_YAML"
      info "已整体退场：level 0 + ai-surface off。勿忘录一条退级 decision。"
      ;;
    [0-5])
      if [ "${DRY_RUN:-0}" = "1" ]; then
        info "[dry-run] 把 level 降级到 $target（并提示移除超档机制）"
        return 0
      fi
      sed -i "s/^level:.*/level: $target/" "$META_YAML"
      # 联动：降到 L0 时应清掉 ai-surface 悬挂（否则 sync 仍会生成投影，与退场语义冲突）
      if [ "$target" = "0" ] && grep -qE '^ai-surface:[[:space:]]*on' "$META_YAML"; then
        info "已降级到 L0，检测到 ai-surface: on —— 若要纯 L0 长驻，请改 'ponygo retire --level off'。"
      fi
      info "level 已降到 $target。超档机制（gates/skills/docs-tier）请按 P9 连根拔并录 decision。"
      ;;
    *) die "retire 目标非法：$target（用 0-5 或 off）" ;;
  esac
}

