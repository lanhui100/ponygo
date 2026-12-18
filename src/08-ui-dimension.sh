# ---------- ui（UI/UX 质量治理维度） ----------
# 外置维度模式（对齐 observe）：主 CLI 纯 Bash、零外部依赖，仅负责命令路由、
# ui0 存在性与占位符检查、技能路径发现、contract.json 版本核验、受控投影与退出码聚合（2 > 3 > 1 > 0）。
# 机械门禁执行逻辑下沉至外置技能 ui-onboarding（ui1 静态检查 / ui2 Playwright 渲染态门禁）。
# ui3 为高阶主观审美评审，不设机械门禁，传入 --level ui3 必须 fail-closed 返回 exit 2。

UI_PROJ_BEGIN='<!-- BEGIN ui-constitution -->'
UI_PROJ_END='<!-- END ui-constitution -->'
UI_CONTRACT_VERSION_MIN='1.0.0'

# 退出码严格优先级聚合：2 > 3 > 1 > 0（非 0/1/2/3 一律按工具错误 2 归一）
ui_rc_norm() {
  case "${1:-2}" in
    0|1|2|3) printf '%s' "$1" ;;
    *) printf '2' ;;
  esac
}

ui_rc_merge() {
  local a b
  a=$(ui_rc_norm "${1:-0}")
  b=$(ui_rc_norm "${2:-0}")
  if [ "$a" = "2" ] || [ "$b" = "2" ]; then printf '2'; return 0; fi
  if [ "$a" = "3" ] || [ "$b" = "3" ]; then printf '3'; return 0; fi
  if [ "$a" = "1" ] || [ "$b" = "1" ]; then printf '1'; return 0; fi
  printf '0'
}

# JSON 字符串转义（单行安全；不依赖外部工具）
ui_json_escape() {
  local s="${1:-}"
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\r'/\\r}
  s=${s//$'\t'/\\t}
  printf '%s' "$s"
}

# 技能路径发现顺序（严格对齐指引 Step 7）：
#   1. --skill-dir <dir>（显式指定，缺即 fail-closed）
#   2. $PONYGO_UI_SKILL_DIR（环境变量显式指定，缺即 fail-closed）
#   3. ~/.agents/skills/ui-onboarding
#   4. <script_dir>/skills/ui-onboarding
ui_skill_dir_soft() {
  if [ -n "${OBSERVE_SKILL_DIR:-}" ]; then
    printf '%s\n' "$OBSERVE_SKILL_DIR"
    return 0
  fi
  if [ -n "${PONYGO_UI_SKILL_DIR:-}" ]; then
    printf '%s\n' "$PONYGO_UI_SKILL_DIR"
    return 0
  fi
  local home_dir script_dir bundled_dir
  home_dir="${HOME:-}/.agents/skills/ui-onboarding"
  if [ -n "${HOME:-}" ] && [ -d "$home_dir" ]; then
    printf '%s\n' "$home_dir"
    return 0
  fi
  script_dir=$(dirname "${PONYGO_SELF:-$0}")
  bundled_dir="$script_dir/skills/ui-onboarding"
  if [ -d "$bundled_dir" ]; then
    printf '%s\n' "$bundled_dir"
    return 0
  fi
  printf '%s\n' "$home_dir"
}

ui_skill_version() {
  local d f
  d=${1:-}
  [ -n "$d" ] || { printf '\n'; return 0; }
  f="$d/references/contract.json"
  [ -f "$f" ] || { printf '\n'; return 0; }
  sed -n 's/.*"contract_version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$f" | head -n1 | tr -d '\r'
}

ui_skill_require() {
  local d c ver why
  d=$(ui_skill_dir_soft)
  c="$d/references/contract.json"
  if [ ! -d "$d" ] || [ ! -f "$c" ]; then
    if [ -d "$d" ]; then why="缺 references/contract.json"; else why="目录不存在"; fi
    printf 'ponygo: ui 技能目录不可用：%s（%s）\n' "$d" "$why" >&2
    printf '  安装：将 skills/ui-onboarding 安装至 ~/.agents/skills/ui-onboarding\n' >&2
    printf '  或通过 --skill-dir <dir> / env PONYGO_UI_SKILL_DIR=<dir> 指定\n' >&2
    exit 2
  fi
  ver=$(ui_skill_version "$d")
  if [ -z "$ver" ] || ! observe_version_ge "$ver" "$UI_CONTRACT_VERSION_MIN"; then
    printf 'ponygo: ui 技能契约版本不满足：%s（要求 >= %s）；升级 ui-onboarding 后重试\n' \
      "${ver:-unknown}" "$UI_CONTRACT_VERSION_MIN" >&2
    exit 2
  fi
  return 0
}

# 声明文件发现：docs/ui-design.yaml > docs/ui-design.json > docs/ui-design.yml
ui_decl_path() {
  local p
  for p in docs/ui-design.yaml docs/ui-design.yml docs/ui-design.json; do
    if [ -f "$p" ]; then
      printf '%s\n' "$p"
      return 0
    fi
  done
  printf '\n'
}

# 从 YAML/JSON 声明中提取顶层标量字段（纯 Bash/awk，零外部依赖）
# YAML：仅匹配顶层 ^key:，优先解析首尾引号（保护引号内 #），无引号值以 # 开头视为空；
# JSON：跟踪括号层级，仅提取顶层 depth==1 的字符串标量，避免嵌套同名键遮蔽。
ui_decl_get_scalar() {
  local f="$1" key="$2" raw=""
  [ -f "$f" ] || { printf '\n'; return 0; }
  case "$f" in
    *.json)
      raw=$(awk -v k="$key" '
        BEGIN { depth = 0; in_str = 0; esc = 0; tok = ""; cur_key = ""; want_val = 0; found = 0 }
        {
          line = $0
          sub(/\r$/, "", line)
          n = length(line)
          for (i = 1; i <= n && !found; i++) {
            c = substr(line, i, 1)
            if (in_str) {
              if (esc) { tok = tok c; esc = 0; continue }
              if (c == "\\") { esc = 1; continue }
              if (c == "\"") {
                in_str = 0
                if (depth == 1) {
                  if (want_val) { print tok; found = 1; exit }
                  else { cur_key = tok }
                }
                tok = ""
                continue
              }
              tok = tok c
              continue
            }
            if (c == "\"") { in_str = 1; tok = ""; continue }
            if (c == "{") {
              if (depth == 1 && want_val) { want_val = 0; cur_key = "" }
              depth++
              continue
            }
            if (c == "}") { depth--; continue }
            if (c == "[") {
              if (depth == 1 && want_val) { want_val = 0; cur_key = "" }
              depth++
              continue
            }
            if (c == "]") { depth--; continue }
            if (depth == 1 && c == ":" && cur_key == k) { want_val = 1; continue }
            if (depth == 1 && c == ",") { cur_key = ""; want_val = 0; continue }
          }
        }
      ' "$f" 2>/dev/null)
      ;;
    *)
      raw=$(awk -v k="$key" '
        {
          line = $0
          sub(/\r$/, "", line)
          if (index(line, k ":") == 1) {
            v = substr(line, length(k) + 2)
            sub(/^[[:space:]]+/, "", v)
            if (substr(v, 1, 1) == "\"") {
              v = substr(v, 2)
              idx = index(v, "\"")
              if (idx > 0) { print substr(v, 1, idx - 1); exit }
              print v; exit
            } else if (substr(v, 1, 1) == "\x27") {
              v = substr(v, 2)
              idx = index(v, "\x27")
              if (idx > 0) { print substr(v, 1, idx - 1); exit }
              print v; exit
            } else {
              if (substr(v, 1, 1) == "#") { print ""; exit }
              sub(/[[:space:]]+#.*$/, "", v)
              sub(/[[:space:]]+$/, "", v)
              print v; exit
            }
          }
        }
      ' "$f" 2>/dev/null)
      ;;
  esac
  printf '%s\n' "$raw"
}

# 检查路径是否在当前仓库根内（词法穿越 + 文件/父目录符号链接逃逸 + 链环全拦截）
ui_path_inside_repo() {
  local p="${1:-}" repo_root target dir_part base_part real_dir real_path
  [ -n "$p" ] || return 1
  case "$p" in
    /*|..|../*|*/..|*/../*) return 1 ;;
  esac
  repo_root=$(pwd -P 2>/dev/null) || return 1
  if [ -L "$p" ]; then
    target=$(projection_resolve_target "$p") || return 1
  else
    target="$p"
  fi
  dir_part=$(dirname "$target")
  base_part=$(basename "$target")
  # 逐级向上找到已存在的最近祖先目录，校验其物理路径在 repo_root 内
  while [ ! -d "$dir_part" ] && [ "$dir_part" != "." ] && [ "$dir_part" != "/" ]; do
    dir_part=$(dirname "$dir_part")
  done
  [ -d "$dir_part" ] || return 1
  real_dir=$(cd -P "$dir_part" 2>/dev/null && pwd -P) || return 1
  if [ "$target" = "$dir_part" ]; then
    real_path="$real_dir"
  else
    real_path="$real_dir/$base_part"
  fi
  case "$real_path" in
    "$repo_root"|"$repo_root"/*) return 0 ;;
    *) return 1 ;;
  esac
}

# 检查文件是否含未替换占位符（过滤纯注释行，与 lib-config.mjs PLACEHOLDER_RE 对齐）
ui_file_has_placeholder() {
  local f="$1"
  [ -f "$f" ] || return 1
  awk '
    {
      l = $0
      sub(/\r$/, "", l)
      if (l ~ /^[[:space:]]*(#|\/\/|\/\*|\*)/) next
      if (l ~ /(__REPLACE_ME__|REPLACE_ME|CHANGEME|【TODO:)/ || l ~ /(^|[^A-Za-z0-9_])(TODO|TBD)([^A-Za-z0-9_]|$)/) {
        found = 1
        exit
      }
    }
    END { exit(found ? 0 : 1) }
  ' "$f" 2>/dev/null
}

# 检查 AGENTS.md 中的 ui-constitution 受控投影块状态：present | missing | corrupted
ui_proj_state() {
  local f="${1:-AGENTS.md}" b_cnt e_cnt b_ln e_ln
  [ -f "$f" ] || { printf 'missing\n'; return 0; }
  b_cnt=$(projection_marker_count "$f" "$UI_PROJ_BEGIN")
  e_cnt=$(projection_marker_count "$f" "$UI_PROJ_END")
  if [ "$b_cnt" = "0" ] && [ "$e_cnt" = "0" ]; then
    printf 'missing\n'
    return 0
  fi
  if [ "$b_cnt" != "1" ] || [ "$e_cnt" != "1" ]; then
    printf 'corrupted\n'
    return 0
  fi
  b_ln=$(projection_marker_line "$f" "$UI_PROJ_BEGIN")
  e_ln=$(projection_marker_line "$f" "$UI_PROJ_END")
  if [ "$e_ln" -le "$b_ln" ]; then
    printf 'corrupted\n'
    return 0
  fi
  printf 'present\n'
}

# AGENTS.md 受控投影块正文（与 skills/ui-onboarding/SKILL.md 逐字同源）
ui_constitution_body() {
  cat <<'UI_CONST_EOF'
## UI/UX 质量宪法（PonyGo `ui` 维度）

1. **认知与格式塔**：用留白代替线条分组，用克制确立唯一焦点。
2. **排版与几何**：用标尺与几何建立精密秩序，再用视觉重心做最后校准。
3. **光学、色彩与材质**：用真实光学替代主观调色，用明度与折射交代空间层次。
4. **人机工学与交互**：让可点处有物理手感，让热区宽容、选项克制。
5. **物理动效与空间连续性**：用物理惯性代替固定时长，让每次运动交代空间因果。
6. **工程系统化**：把五层规律写进 Token，用工程约束守住审美下限。
7. **标杆页参照**：新增或重构页面前，先读取 `docs/ui-design.yaml` 中的 `reference_page.file`，对齐其留白密度、组件用法与视觉层级，避免跨页面风格漂移。
UI_CONST_EOF
}

# 穿透符号链接写入 ui-constitution 投影块（不破坏 CLAUDE.md -> AGENTS.md 符号链接）
ui_proj_write() {
  local name="$1" target="$1" body b_cnt e_cnt b_ln e_ln tmp_f
  if [ -L "$name" ]; then
    target=$(projection_resolve_target "$name") || {
      printf 'ponygo: %s 是无法解析的符号链接（链环），拒绝写入 ui-constitution 投影块\n' "$name" >&2
      return 2
    }
  fi
  body=$(ui_constitution_body)
  if [ ! -f "$target" ]; then
    printf '%s\n%s\n%s\n' "$UI_PROJ_BEGIN" "$body" "$UI_PROJ_END" > "$target" || return 2
    return 0
  fi
  b_cnt=$(projection_marker_count "$target" "$UI_PROJ_BEGIN")
  e_cnt=$(projection_marker_count "$target" "$UI_PROJ_END")
  if [ "$b_cnt" = "0" ] && [ "$e_cnt" = "0" ]; then
    tmp_f=$(mktemp "${target}.ui.tmp.XXXXXX" 2>/dev/null) || return 2
    if {
      cat "$target"
      [ -n "$(tail -c 1 "$target" 2>/dev/null)" ] && printf '\n'
      printf '\n%s\n%s\n%s\n' "$UI_PROJ_BEGIN" "$body" "$UI_PROJ_END"
    } > "$tmp_f"; then
      mv -f "$tmp_f" "$target" || { rm -f "$tmp_f"; return 2; }
    else
      rm -f "$tmp_f"
      return 2
    fi
    return 0
  fi
  if [ "$b_cnt" != "1" ] || [ "$e_cnt" != "1" ]; then
    printf 'ponygo: %s 的 ui-constitution 标记区损坏（BEGIN %s / END %s），拒绝写入\n' \
      "$target" "$b_cnt" "$e_cnt" >&2
    return 2
  fi
  b_ln=$(projection_marker_line "$target" "$UI_PROJ_BEGIN")
  e_ln=$(projection_marker_line "$target" "$UI_PROJ_END")
  if [ "$e_ln" -le "$b_ln" ]; then
    printf 'ponygo: %s 的 ui-constitution 标记区倒序（END %s <= BEGIN %s），拒绝写入\n' \
      "$target" "$e_ln" "$b_ln" >&2
    return 2
  fi
  tmp_f=$(mktemp "${target}.ui.tmp.XXXXXX" 2>/dev/null) || return 2
  if printf '%s\n' "$body" | awk -v b="$UI_PROJ_BEGIN" -v e="$UI_PROJ_END" '
    FILENAME == "-" { bodytext = bodytext $0 "\n"; next }
    {
      line = $0; cmp = line; sub(/\r$/, "", cmp)
      if (cmp == b) { print line; printf "%s", bodytext; inblk = 1; next }
      if (cmp == e) { print line; inblk = 0; next }
      if (inblk) next
      print
    }
  ' - "$target" > "$tmp_f"; then
    mv -f "$tmp_f" "$target" || { rm -f "$tmp_f"; return 2; }
  else
    rm -f "$tmp_f"
    return 2
  fi
  return 0
}

# 穿透符号链接移除 ui-constitution 投影块（不触碰块外内容与业务源码）
ui_proj_remove() {
  local name="$1" target="$1" state tmp_f
  if [ -L "$name" ]; then
    target=$(projection_resolve_target "$name") || {
      printf 'ponygo: %s 是无法解析的符号链接（链环），拒绝修改\n' "$name" >&2
      return 2
    }
  fi
  [ -f "$target" ] || return 0
  state=$(ui_proj_state "$target")
  if [ "$state" = "missing" ]; then return 0; fi
  if [ "$state" = "corrupted" ]; then
    printf 'ponygo: %s 的 ui-constitution 标记区损坏，拒绝自动清理，请手工检查\n' "$target" >&2
    return 2
  fi
  tmp_f=$(mktemp "${target}.ui.rm.XXXXXX" 2>/dev/null) || return 2
  if awk -v b="$UI_PROJ_BEGIN" -v e="$UI_PROJ_END" '
    {
      line = $0; cmp = line; sub(/\r$/, "", cmp)
      if (cmp == b) { inblk = 1; next }
      if (cmp == e) { inblk = 0; next }
      if (inblk) next
      print
    }
  ' "$target" > "$tmp_f"; then
    mv -f "$tmp_f" "$target" || { rm -f "$tmp_f"; return 2; }
  else
    rm -f "$tmp_f"
    return 2
  fi
  return 0
}

# 检查 AGENTS.md 内的 ui-constitution 投影块是否与当前规范正文完全一致（返回 0=一致，1=漂移/缺失，2=损坏）
ui_proj_in_sync() {
  local f="${1:-AGENTS.md}" state b_ln e_ln actual expected
  state=$(ui_proj_state "$f")
  if [ "$state" = "corrupted" ]; then return 2; fi
  if [ "$state" = "missing" ]; then return 1; fi
  b_ln=$(projection_marker_line "$f" "$UI_PROJ_BEGIN")
  e_ln=$(projection_marker_line "$f" "$UI_PROJ_END")
  actual=$(projection_block_body "$f" "$b_ln" "$e_ln")
  expected=$(ui_constitution_body)
  if [ "$actual" = "$expected" ]; then
    return 0
  fi
  return 1
}

# 判断 CLAUDE.md 是否为独立常规文件（非指向 AGENTS.md 的符号链接）
ui_has_distinct_claude_md() {
  [ -f "CLAUDE.md" ] || return 1
  if [ -e "AGENTS.md" ] && [ "CLAUDE.md" -ef "AGENTS.md" ]; then
    return 1
  fi
  return 0
}

# ui0 机械判定（纯 Bash）：检查 AGENTS.md 投影块、docs/ui-design.yaml、tokens_file 存在且无占位符
# $1 = verbose (1 打印诊断到 stderr，0 静默)
ui_check_ui0() {
  local verbose="${1:-1}" rc=0 proj_st decl tok
  proj_st=$(ui_proj_state "AGENTS.md")
  if [ "$proj_st" = "corrupted" ]; then
    [ "$verbose" = "1" ] && printf '  [ui0 FAIL/2] AGENTS.md 中 ui-constitution 标记区结构损坏\n' >&2
    rc=$(ui_rc_merge "$rc" 2)
  elif [ "$proj_st" != "present" ]; then
    [ "$verbose" = "1" ] && printf '  [ui0 FAIL/1] AGENTS.md 缺失 %s … %s 受控投影块\n' "$UI_PROJ_BEGIN" "$UI_PROJ_END" >&2
    rc=$(ui_rc_merge "$rc" 1)
  fi

  decl=$(ui_decl_path)
  if [ -z "$decl" ]; then
    [ "$verbose" = "1" ] && printf '  [ui0 FAIL/1] 缺失声明文件 docs/ui-design.yaml（或 .json）\n' >&2
    rc=$(ui_rc_merge "$rc" 1)
  else
    if ui_file_has_placeholder "$decl"; then
      [ "$verbose" = "1" ] && printf '  [ui0 FAIL/1] %s 含未替换占位符（TODO/TBD/REPLACE_ME/CHANGEME）\n' "$decl" >&2
      rc=$(ui_rc_merge "$rc" 1)
    fi
    tok=$(ui_decl_get_scalar "$decl" "tokens_file")
    if [ -z "$tok" ]; then
      [ "$verbose" = "1" ] && printf '  [ui0 FAIL/2] %s 缺少 tokens_file 声明\n' "$decl" >&2
      rc=$(ui_rc_merge "$rc" 2)
    elif ! ui_path_inside_repo "$tok"; then
      [ "$verbose" = "1" ] && printf '  [ui0 FAIL/2] tokens_file 路径越界或为绝对路径：%s\n' "$tok" >&2
      rc=$(ui_rc_merge "$rc" 2)
    elif [ ! -f "$tok" ]; then
      [ "$verbose" = "1" ] && printf '  [ui0 FAIL/1] tokens_file 不存在：%s\n' "$tok" >&2
      rc=$(ui_rc_merge "$rc" 1)
    elif ui_file_has_placeholder "$tok"; then
      [ "$verbose" = "1" ] && printf '  [ui0 FAIL/1] tokens_file 含未替换占位符：%s\n' "$tok" >&2
      rc=$(ui_rc_merge "$rc" 1)
    fi
  fi
  return "$rc"
}

# 带超时保护执行 Node 技能脚本；输出统一走 stderr，防污染 --json stdout
ui_run_node_script() {
  local tmo="$1" script="$2" out rc
  shift 2
  if ! command -v node >/dev/null 2>&1; then
    printf 'ponygo: ui 维度需要 node 运行时，但当前 PATH 未找到 node\n' >&2
    return 2
  fi
  if [ ! -f "$script" ]; then
    printf 'ponygo: ui 技能脚本缺失：%s\n' "$script" >&2
    return 2
  fi
  out=$(mktemp "${TMPDIR:-/tmp}/ponygo-ui.XXXXXX") || {
    printf 'ponygo: 无法创建临时文件（TMPDIR=%s）\n' "${TMPDIR:-/tmp}" >&2
    return 2
  }
  OBS_TMPFILE=$out
  if observe_timeout_ok; then
    timeout "$tmo" node "$script" "$@" >"$out" 2>&1
    rc=$?
  else
    node "$script" "$@" >"$out" 2>&1
    rc=$?
  fi
  cat "$out" >&2
  rm -f "$out"
  OBS_TMPFILE=""
  return "$(ui_rc_norm "$rc")"
}

# ---------- ponygo ui status [--json] ----------
ui_status() {
  local json="${OBSERVE_JSON:-0}"
  local decl mode tok tok_ok="false" proj_st skill_dir skill_present="false"
  local ver ver_json compat="false" baseline_ok="false"
  local ui0_rc ui0_ready="false" ui1_ready="false" ui2_ready="false"

  decl=$(ui_decl_path)
  mode=""
  tok=""
  if [ -n "$decl" ]; then
    mode=$(ui_decl_get_scalar "$decl" "mode")
    tok=$(ui_decl_get_scalar "$decl" "tokens_file")
    if [ -n "$tok" ] && ui_path_inside_repo "$tok" && [ -f "$tok" ]; then
      tok_ok="true"
    fi
  fi
  proj_st=$(ui_proj_state "AGENTS.md")
  [ -f ".agents/ui-baseline.json" ] && baseline_ok="true"

  skill_dir=$(ui_skill_dir_soft)
  ver=""
  if [ -d "$skill_dir" ] && [ -f "$skill_dir/references/contract.json" ]; then
    skill_present="true"
    ver=$(ui_skill_version "$skill_dir")
    if [ -n "$ver" ] && observe_version_ge "$ver" "$UI_CONTRACT_VERSION_MIN"; then
      compat="true"
    fi
  fi
  ver_json=$(observe_version_json "$ver")

  ui_check_ui0 0
  ui0_rc=$?
  if [ "$ui0_rc" = "0" ]; then
    ui0_ready="true"
  fi
  if [ "$ui0_ready" = "true" ] && [ "$skill_present" = "true" ] && [ "$compat" = "true" ] \
     && [ -f "$skill_dir/scripts/check-declaration.mjs" ] && command -v node >/dev/null 2>&1; then
    ui1_ready="true"
  fi
  if [ "$ui1_ready" = "true" ] && [ -f "$skill_dir/scripts/audit-ui.mjs" ]; then
    ui2_ready="true"
  fi

  if [ "$json" = "1" ]; then
    {
      echo "===== ponygo ui status ====="
      printf 'declaration: %s\n' "${decl:-（无）}"
      printf 'mode: %s\n' "${mode:-unknown}"
      printf 'tokens_file: %s (exists=%s)\n' "${tok:-（无）}" "$tok_ok"
      printf 'agents_projection: %s\n' "$proj_st"
      printf 'baseline_file: .agents/ui-baseline.json (exists=%s)\n' "$baseline_ok"
      printf 'skill: %s (present=%s, contract_version=%s, compatible=%s)\n' \
        "$skill_dir" "$skill_present" "$ver_json" "$compat"
      printf 'readiness: ui0=%s ui1=%s ui2=%s (ui3=human-review-only)\n' \
        "$ui0_ready" "$ui1_ready" "$ui2_ready"
    } >&2
    printf '{"dimension":"ui","command":"status","exit":0,"mode":"%s","declaration":"%s","tokens_file":"%s","tokens_exists":%s,"agents_projection":"%s","baseline_exists":%s,"skill_dir":"%s","skill_present":%s,"contract_version":"%s","contract_compatible":%s,"ui0_ready":%s,"ui1_ready":%s,"ui2_ready":%s}\n' \
      "$(ui_json_escape "${mode:-unknown}")" \
      "$(ui_json_escape "$decl")" \
      "$(ui_json_escape "$tok")" \
      "$tok_ok" \
      "$(ui_json_escape "$proj_st")" \
      "$baseline_ok" \
      "$(ui_json_escape "$skill_dir")" \
      "$skill_present" \
      "$(ui_json_escape "$ver_json")" \
      "$compat" \
      "$ui0_ready" \
      "$ui1_ready" \
      "$ui2_ready"
    exit 0
  fi

  echo "===== ponygo ui status ====="
  printf '声明文件: %s\n' "${decl:-（缺失）}"
  printf '模式: %s\n' "${mode:-unknown}"
  printf 'tokens_file: %s（存在=%s）\n' "${tok:-（缺失）}" "$tok_ok"
  printf 'AGENTS.md 投影块: %s\n' "$proj_st"
  printf '棘轮基线: .agents/ui-baseline.json（存在=%s）\n' "$baseline_ok"
  printf '外置技能: %s（在场=%s，契约版本=%s，兼容=%s）\n' \
    "$skill_dir" "$skill_present" "$ver_json" "$compat"
  printf '就绪状态: ui0=%s  ui1=%s  ui2=%s  （ui3 仅人工 Review，不参与机械判定）\n' \
    "$ui0_ready" "$ui1_ready" "$ui2_ready"
  exit 0
}

# ---------- ponygo ui init [--mode greenfield|brownfield] [--force] [--dry-run] ----------
ui_init() {
  local mode="${UI_MODE:-greenfield}" dry="${DRY_RUN:-0}" force="${OBS_FORCE:-0}"
  local skill_dir decl_out="docs/ui-design.yaml" tok_out="src/styles/tokens.css"
  local showcase_out="src/pages/ui-showcase.html"

  case "$mode" in
    greenfield|brownfield) : ;;
    *)
      printf 'ponygo: ui init --mode 只接受 greenfield 或 brownfield（收到：%s）\n' "$mode" >&2
      exit 2 ;;
  esac

  ui_skill_require
  skill_dir=$(ui_skill_dir_soft)

  local existing_decl
  existing_decl=$(ui_decl_path)
  if [ -n "$existing_decl" ] && [ "$force" != "1" ]; then
    printf 'ponygo: %s 已存在；如需覆盖请显式传 --force\n' "$existing_decl" >&2
    exit 1
  fi

  if [ "$dry" = "1" ]; then
    info "[dry-run] ponygo ui init --mode $mode"
    info "[dry-run] 将注入 ui-constitution 投影块 → AGENTS.md"
    if ui_has_distinct_claude_md; then
      info "[dry-run] 将同步注入 ui-constitution 投影块 → CLAUDE.md"
    fi
    info "[dry-run] 将生成声明文件 → $decl_out"
    info "[dry-run] 将复制三层 Token 模板 → $tok_out"
    if [ "$mode" = "greenfield" ]; then
      info "[dry-run] 将生成示范页骨架 → $showcase_out"
    fi
    exit 0
  fi

  # 1. 写入 AGENTS.md 受控投影块（若 CLAUDE.md 为独立文件一并注入；符号链接自动穿透不破坏）
  ui_proj_write "AGENTS.md" || exit 2
  info "已注入 ui-constitution 投影块 → AGENTS.md"
  if ui_has_distinct_claude_md; then
    ui_proj_write "CLAUDE.md" || exit 2
    info "已注入 ui-constitution 投影块 → CLAUDE.md"
  fi

  # 2. 复制三层 Design Tokens 模板
  mkdir -p "$(dirname "$tok_out")" || { printf 'ponygo: 无法创建目录 %s\n' "$(dirname "$tok_out")" >&2; exit 2; }
  if [ ! -f "$tok_out" ] || [ "$force" = "1" ]; then
    cp "$skill_dir/references/tokens.css" "$tok_out" || { printf 'ponygo: 复制 tokens.css 失败\n' >&2; exit 2; }
    info "已写入三层 Design Tokens → $tok_out"
  else
    info "保留既有 $tok_out（加 --force 可覆盖）"
  fi

  # 3. Greenfield 默认落地零依赖示范页骨架（指向 ../styles/tokens.css），供 Few-Shot 与 ui2 审计
  if [ "$mode" = "greenfield" ]; then
    mkdir -p "$(dirname "$showcase_out")" || { printf 'ponygo: 无法创建目录 %s\n' "$(dirname "$showcase_out")" >&2; exit 2; }
    if [ ! -f "$showcase_out" ] || [ "$force" = "1" ]; then
      if [ -f "$skill_dir/references/showcase.example.html" ]; then
        sed 's|href="./tokens.css"|href="../styles/tokens.css"|g' \
          "$skill_dir/references/showcase.example.html" > "$showcase_out" || {
          printf 'ponygo: 生成示范页骨架失败\n' >&2; exit 2
        }
        info "已生成示范页参考骨架 → $showcase_out"
      fi
    else
      info "保留既有 $showcase_out（加 --force 可覆盖）"
    fi
  fi

  # 4. 生成 docs/ui-design.yaml
  mkdir -p "$(dirname "$decl_out")" || { printf 'ponygo: 无法创建目录 %s\n' "$(dirname "$decl_out")" >&2; exit 2; }
  if [ "$mode" = "greenfield" ]; then
    cat > "$decl_out" <<'UI_YAML_GF'
schema_version: 2
mode: greenfield
stack:
  styling:
    - vanilla-css
dark_mode:
  strategy: class
tokens_file: src/styles/tokens.css
reference_page:
  file: src/pages/ui-showcase.html
  route: /__ui-kit
targets:
  - http://127.0.0.1:4173/__ui-kit
viewports:
  desktop:
    width: 1440
    height: 900
  mobile:
    width: 390
    height: 844
hit_target:
  mobile_min_px: 44
  desktop_min_px: 24
baseline_file: .agents/ui-baseline.json
exemptions: []
UI_YAML_GF
  else
    cat > "$decl_out" <<'UI_YAML_BF'
schema_version: 2
mode: brownfield
stack:
  styling:
    - vanilla-css
dark_mode:
  strategy: class
tokens_file: src/styles/tokens.css
# Brownfield 初期允许省略 reference_page；确立标杆页后再取消注释并纳入 targets：
# reference_page:
#   file: src/pages/UiShowcase.vue
#   route: /__ui-kit
targets:
  - http://127.0.0.1:4173/
viewports:
  desktop:
    width: 1440
    height: 900
  mobile:
    width: 390
    height: 844
hit_target:
  mobile_min_px: 44
  desktop_min_px: 24
baseline_file: .agents/ui-baseline.json
exemptions: []
UI_YAML_BF
  fi
  info "已生成声明契约 → $decl_out（mode=$mode）"
  if [ "$mode" = "greenfield" ]; then
    info "下一步：按技术栈调整 $decl_out 与 $showcase_out，随后运行 ponygo ui audit --level ui1"
  else
    info "下一步：配置 $decl_out 的 stack.styling 与 targets，随后运行 ponygo ui audit --level ui2 --update-baseline 固化存量棘轮基线"
  fi
  exit 0
}

# ---------- ponygo ui audit [--level ui0|ui1|ui2] [--base <rev>] [--json] [--run-specs] ----------
ui_audit() {
  local level="${UI_LEVEL:-ui1}" json="${OBSERVE_JSON:-0}" run_specs="${RUN_SPECS:-0}"
  local base="${OBSERVE_BASE:-}" skill_dir decl
  local final_rc=0 ui0_rc="null" ui1_rc="null" ui2_rc="null" specs_rc="null" r

  case "$level" in
    ui0|ui1|ui2) : ;;
    ui3)
      printf 'ponygo: --level ui3 不可用于机械判定：ui3 属于高阶审美与体验人工评审，fail-closed 返回 exit 2\n' >&2
      exit 2 ;;
    *)
      printf 'ponygo: ui audit --level 只接受 ui0|ui1|ui2（收到：%s）\n' "$level" >&2
      exit 2 ;;
  esac

  # 若用户显式传了 --skill-dir，即使仅跑 ui0 也必须校验其有效性（不静默忽略）
  if [ -n "${OBSERVE_SKILL_DIR:-}" ]; then
    ui_skill_require
  fi

  # 1. ui0（始终执行，纯 Bash）
  ui_check_ui0 1
  r=$?
  ui0_rc="$r"
  final_rc=$(ui_rc_merge "$final_rc" "$r")

  # 2. ui1（level 为 ui1 或 ui2）
  if [ "$level" = "ui1" ] || [ "$level" = "ui2" ]; then
    ui_skill_require
    skill_dir=$(ui_skill_dir_soft)
    decl=$(ui_decl_path)
    if [ -z "$decl" ]; then
      printf 'ponygo: ui1 无法执行：缺失 docs/ui-design.yaml（或 .json）\n' >&2
      ui1_rc="2"
      final_rc=$(ui_rc_merge "$final_rc" 2)
    else
      if [ -n "$base" ]; then
        ui_run_node_script 60 "$skill_dir/scripts/check-declaration.mjs" --config "$decl" --base "$base"
        r=$?
      else
        ui_run_node_script 60 "$skill_dir/scripts/check-declaration.mjs" --config "$decl"
        r=$?
      fi
      ui1_rc="$r"
      final_rc=$(ui_rc_merge "$final_rc" "$r")
    fi
  fi

  # 3. ui2（level 为 ui2）
  if [ "$level" = "ui2" ]; then
    ui_skill_require
    skill_dir=$(ui_skill_dir_soft)
    decl=$(ui_decl_path)
    if [ -z "$decl" ]; then
      printf 'ponygo: ui2 无法执行：缺失 docs/ui-design.yaml（或 .json）\n' >&2
      ui2_rc="2"
      final_rc=$(ui_rc_merge "$final_rc" 2)
    else
      if [ "${UI_UPDATE_BASELINE:-0}" = "1" ]; then
        ui_run_node_script 180 "$skill_dir/scripts/audit-ui.mjs" --config "$decl" --update-baseline
        r=$?
      else
        ui_run_node_script 180 "$skill_dir/scripts/audit-ui.mjs" --config "$decl"
        r=$?
      fi
      ui2_rc="$r"
      final_rc=$(ui_rc_merge "$final_rc" "$r")
    fi
  fi

  # 4. --run-specs（显式 opt-in，默认绝不执行仓库脚本）
  if [ "$run_specs" = "1" ]; then
    ui_skill_require
    skill_dir=$(ui_skill_dir_soft)
    ui_run_node_script 180 "$skill_dir/specs/run-specs.mjs"
    r=$?
    specs_rc="$r"
    final_rc=$(ui_rc_merge "$final_rc" "$r")
  fi

  if [ "$json" = "1" ]; then
    printf 'ponygo ui audit: level=%s ui0=%s ui1=%s ui2=%s specs=%s exit=%s\n' \
      "$level" "$ui0_rc" "$ui1_rc" "$ui2_rc" "$specs_rc" "$final_rc" >&2
    printf '{"dimension":"ui","command":"audit","level":"%s","exit":%s,"ui0_rc":%s,"ui1_rc":%s,"ui2_rc":%s,"specs_rc":%s}\n' \
      "$level" "$final_rc" "$ui0_rc" "$ui1_rc" "$ui2_rc" "$specs_rc"
    exit "$final_rc"
  fi

  echo "===== ponygo ui audit ====="
  printf '目标等级: %s\n' "$level"
  printf '分项退出码: ui0=%s  ui1=%s  ui2=%s  specs=%s\n' "$ui0_rc" "$ui1_rc" "$ui2_rc" "$specs_rc"
  printf '聚合退出码（优先级 2 > 3 > 1 > 0）: %s\n' "$final_rc"
  exit "$final_rc"
}

# ---------- ponygo ui upgrade [--check] [--dry-run] ----------
ui_upgrade() {
  local check="${UPGRADE_CHECK:-0}" dry="${DRY_RUN:-0}"
  local skill_dir ver sync_rc=0

  ui_skill_require
  skill_dir=$(ui_skill_dir_soft)
  ver=$(ui_skill_version "$skill_dir")

  ui_proj_in_sync "AGENTS.md"
  sync_rc=$?
  if [ "$sync_rc" = "0" ] && ui_has_distinct_claude_md; then
    ui_proj_in_sync "CLAUDE.md"
    sync_rc=$?
  fi

  echo "===== ponygo ui upgrade ====="
  printf 'skill: %s\n' "$skill_dir"
  printf 'contract_version: %s（要求 >= %s，兼容）\n' "$ver" "$UI_CONTRACT_VERSION_MIN"

  if [ "$check" = "1" ]; then
    if [ "$sync_rc" = "2" ]; then
      printf '结论: AGENTS.md 投影块标记区损坏（exit 2）\n' >&2
      exit 2
    fi
    if [ "$sync_rc" != "0" ]; then
      printf '结论: AGENTS.md 中的 ui-constitution 投影块缺失或已漂移（运行 ponygo ui upgrade 刷新）\n' >&2
      exit 1
    fi
    printf '结论: 契约兼容且投影块一致（PASS）\n'
    exit 0
  fi

  if [ "$dry" = "1" ]; then
    info "[dry-run] 将刷新 AGENTS.md 中的 ui-constitution 投影块"
    if ui_has_distinct_claude_md; then
      info "[dry-run] 将同步刷新 CLAUDE.md 中的 ui-constitution 投影块"
    fi
    exit 0
  fi

  ui_proj_write "AGENTS.md" || exit 2
  info "已刷新 ui-constitution 投影块 → AGENTS.md"
  if ui_has_distinct_claude_md; then
    ui_proj_write "CLAUDE.md" || exit 2
    info "已刷新 ui-constitution 投影块 → CLAUDE.md"
  fi
  exit 0
}

# ---------- ponygo ui retire --level <ui0|ui1|ui2|off> [--dry-run] ----------
ui_retire() {
  local target="${UI_LEVEL:-}" dry="${DRY_RUN:-0}"

  case "$target" in
    ui0|ui1|ui2|off) : ;;
    "")
      printf 'ponygo: ui retire 必须显式指定 --level <ui0|ui1|ui2|off>\n' >&2
      exit 2 ;;
    *)
      printf 'ponygo: ui retire --level 只接受 ui0|ui1|ui2|off（收到：%s）\n' "$target" >&2
      exit 2 ;;
  esac

  echo "===== ponygo ui retire (--level $target) ====="
  case "$target" in
    ui2)
      info "维持 ui2 渲染态门禁，无需清理"
      exit 0 ;;
    ui1|ui0)
      if [ "$dry" = "1" ]; then
        [ -f ".agents/ui-baseline.json" ] && info "[dry-run] 将移除 .agents/ui-baseline.json（退回 $target）"
        info "[dry-run] 保留 AGENTS.md 投影块、docs/ui-design.yaml 与业务源码"
        exit 0
      fi
      if [ -f ".agents/ui-baseline.json" ]; then
        rm -f ".agents/ui-baseline.json" || { printf 'ponygo: 移除 .agents/ui-baseline.json 失败\n' >&2; exit 2; }
        info "已移除 .agents/ui-baseline.json（ui2 棘轮基线已停用）"
      fi
      info "已降级至 $target（保留 AGENTS.md 投影块、docs/ui-design.yaml 与业务源码）"
      exit 0 ;;
    off)
      if [ "$dry" = "1" ]; then
        info "[dry-run] 将从 AGENTS.md 移除 ui-constitution 受控投影块"
        if ui_has_distinct_claude_md; then
          info "[dry-run] 将从 CLAUDE.md 移除 ui-constitution 受控投影块"
        fi
        [ -f ".agents/ui-baseline.json" ] && info "[dry-run] 将移除 .agents/ui-baseline.json"
        info "[dry-run] 绝不触碰业务源码（docs/ui-design.yaml 与 tokens.css 保留由人工决定去留）"
        exit 0
      fi
      ui_proj_remove "AGENTS.md" || exit 2
      info "已从 AGENTS.md 移除 ui-constitution 受控投影块"
      if ui_has_distinct_claude_md; then
        ui_proj_remove "CLAUDE.md" || exit 2
        info "已从 CLAUDE.md 移除 ui-constitution 受控投影块"
      fi
      if [ -f ".agents/ui-baseline.json" ]; then
        rm -f ".agents/ui-baseline.json" || { printf 'ponygo: 移除 .agents/ui-baseline.json 失败\n' >&2; exit 2; }
        info "已移除 .agents/ui-baseline.json"
      fi
      info "已撤出 UI 维度治理（业务源码、docs/ui-design.yaml 与 tokens.css 均未被修改）"
      exit 0 ;;
  esac
}

# ui 段帮助：usage() 与 'ponygo ui --help' 共用同一份文案
usage_ui() {
  cat <<'EOF'
ui —— UI/UX 质量治理维度（判定 ui0/ui1/ui2；ui3 仅为人工审美评审，传 --level ui3 返回 exit 2）
  ponygo ui status [--json]                       静态报告（只读，exit 0）：声明/Token/投影块/技能就绪度
  ponygo ui init   [--mode greenfield|brownfield] [--force] [--dry-run]
                                                  注入 AGENTS.md 受控投影块，生成 docs/ui-design.yaml 与 tokens.css
  ponygo ui audit  [--level ui0|ui1|ui2] [--base <rev>] [--update-baseline] [--json] [--run-specs]
                                                  按 2 > 3 > 1 > 0 聚合退出码（--level ui3 返回 exit 2）
  ponygo ui upgrade [--check] [--dry-run]         核验 contract.json 契约版本并刷新 AGENTS.md 受控投影块
  ponygo ui retire --level <ui0|ui1|ui2|off> [--dry-run]
                                                  双向降级或撤出治理（仅清理受控投影块与基线，绝不触碰业务源码）
  ponygo ui --help | -h                           本段帮助

ui 选项：
  --mode greenfield|brownfield  init 模式（默认 greenfield）
  --level ui0|ui1|ui2|off       audit 目标档（ui0/ui1/ui2；ui3 显式拒绝 exit 2）或 retire 目标档
  --base <rev>                  ui1 增量 Git Diff 基线（audit 专用）
  --update-baseline             固化或更新 Brownfield 棘轮基线（仅 ui audit --level ui2）
  --json                        单行固定词表 JSON 输出（ui status|audit）
  --run-specs                   显式 opt-in 运行 ui-onboarding/specs/run-specs.mjs 自测套件
  --skill-dir <dir>             指定 ui-onboarding 技能目录（优先级高于 env PONYGO_UI_SKILL_DIR）
EOF
}
