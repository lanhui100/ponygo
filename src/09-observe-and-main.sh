# ---------- observe（可观测性治理维度） ----------
# W0 契约冻结：此处只暴露**命令面与退出码骨架**，不含任何判定逻辑。
# ob0/ob1/ob2 的判据实现（声明存在/无占位/check-declaration rc 白名单/audit-diff 收口）
# 属 Executor task-3；--json 词表、init 声明模板、upgrade 版本比较同属 task-3。
# EXEC: 完整校验与 --mapping 覆盖见 task-3

# ---------- observe 辅助函数（映射/版本/技能目录/超时/probe） ----------
# PONYGO_SELF：单文件自路径（映射数据块与脚本同文件；取数不依赖调用时 CWD）。
PONYGO_SELF=$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/$(basename "${BASH_SOURCE[0]:-$0}")

# 映射文件：--mapping 值 > env PONYGO_OBSERVE_MAPPING > 嵌入数据块（=脚本自身）
observe_mapping_file() {
  if [ -n "${OBSERVE_MAPPING_FILE:-}" ]; then printf '%s\n' "$OBSERVE_MAPPING_FILE"; return 0; fi
  if [ -n "${PONYGO_OBSERVE_MAPPING:-}" ]; then printf '%s\n' "${PONYGO_OBSERVE_MAPPING}"; return 0; fi
  printf '%s\n' "$PONYGO_SELF"
}

# 数据块 fail-closed 校验：必需键各恰好一行且取值非空；mapping_version 必须为 1。
# 首次调用一次即可（OBS_MAP_VERIFIED 防重复）。
observe_require_keys() {
  [ "${OBS_MAP_VERIFIED:-0}" = "1" ] && return 0
  local f k n mv keys bad
  f=$(observe_mapping_file)
  if [ ! -f "$f" ]; then
    printf 'ponygo: 映射文件不存在：%s\n' "$f" >&2
    printf '  排查：改用 --mapping <file> 或 env PONYGO_OBSERVE_MAPPING=<file>\n' >&2
    exit 2
  fi
  keys="mapping_version ob_levels ob_level0_name ob_level1_name ob_level2_name
ob_advisory_name target_level_0 target_level_1 target_level_2 target_level_3
target_level_4 target_level_5 kind_enum contract_version_min declaration_paths
placeholder_token mount_carriers skill_dir_rel external_timeout_seconds
local_timeout_seconds"
  bad=""
  for k in $keys; do
    n=$(grep -E "^${k}:[[:space:]]*[^[:space:]]" "$f" | wc -l)
    n=${n//[!0-9]/}
    if [ "$n" != "1" ]; then
      bad="$bad$k(命中${n:-0}次) "
    fi
  done
  if [ -n "$bad" ]; then
    printf 'ponygo: 映射数据块键异常：\n' >&2
    for k in $bad; do
      printf '  - %s\n' "$k" >&2
    done
    printf '  期望每键恰好一行且取值非空；排查：grep -n "^<key>:" %s\n' "$f" >&2
    exit 2
  fi
  # CRLF 归一改用 bash 参数展开而非 `tr`（CT-10 同源）：tr 缺失/被替换时管道输出为空，
  # 会让版本解析误判「mapping_version 不支持（空）」而 exit 2，把工具缺失伪装成数据块损坏。
  mv=$(sed -n 's/^mapping_version:[[:space:]]*//p' "$f" | head -n1)
  mv=${mv%$'\r'}
  if [ "$mv" != "1" ]; then
    printf 'ponygo: 映射数据块版本不支持：%s（本版本只认 mapping_version: 1）\n' "${mv:-（空）}" >&2
    exit 2
  fi
  OBS_MAP_VERIFIED=1
}

# 取值：键白名单 + 缺失 fail-closed（sed 首命中即停，不依赖管道求首行）
observe_map_get() {
  local key f v
  key=${1:-}
  case "$key" in ''|*[!a-z0-9_]*) die "映射键非法：${key:-（空）}" ;; esac
  observe_require_keys
  f=$(observe_mapping_file)
  v=$(sed -n "/^${key}:[[:space:]]*/{s/^${key}:[[:space:]]*//;s/\r\$//;p;q;}" "$f")
  if [ -z "$v" ]; then
    printf 'ponygo: 映射键缺失：%s\n' "$key" >&2
    printf '  排查：grep -n "^%s:" %s\n' "$key" "$f" >&2
    exit 2
  fi
  printf '%s\n' "$v"
}

# $1 >= $2 → 0（按 . 拆三段整数；缺段按 0；非数字按 0）
observe_version_ge() {
  local v1 v2 i a b
  local -a s1 s2
  v1=${1:-}; v2=${2:-}; s1=(); s2=()
  while [ -n "$v1" ]; do
    s1+=("${v1%%.*}")
    case "$v1" in *.*) v1=${v1#*.} ;; *) v1="" ;; esac
  done
  while [ -n "$v2" ]; do
    s2+=("${v2%%.*}")
    case "$v2" in *.*) v2=${v2#*.} ;; *) v2="" ;; esac
  done
  for i in 0 1 2; do
    a=${s1[$i]:-0}; b=${s2[$i]:-0}
    case "$a" in ''|*[!0-9]*) a=0 ;; esac
    case "$b" in ''|*[!0-9]*) b=0 ;; esac
    a=$((10#$a)); b=$((10#$b))
    [ "$a" -gt "$b" ] && return 0
    [ "$a" -lt "$b" ] && return 1
  done
  return 0
}

# contract_version 进 JSON 前净化（F7）：只认 ^[0-9]+\.[0-9]+\.[0-9]+$，其余一律 unknown
# （版本源是 skill 侧文件，可能含引号/反斜杠——不净化会直接产出非法 JSON）
observe_version_json() {
  local v=${1:-}
  if printf '%s' "$v" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    printf '%s' "$v"
  else
    printf 'unknown'
  fi
}

# skill 目录：--skill-dir > ${PONYGO_SKILL_DIR} > $HOME/<skill_dir_rel>（不校验存在性）
observe_skill_dir_soft() {
  if [ -n "${OBSERVE_SKILL_DIR:-}" ]; then printf '%s\n' "$OBSERVE_SKILL_DIR"; return 0; fi
  if [ -n "${PONYGO_SKILL_DIR:-}" ]; then printf '%s\n' "${PONYGO_SKILL_DIR}"; return 0; fi
  printf '%s/%s\n' "${HOME:-}" "$(observe_map_get skill_dir_rel)"
}

# $1=dir → 打印 references/contract.json 的 contract_version；取不到打印空
observe_skill_version() {
  local d f
  d=${1:-}
  if [ -z "$d" ]; then printf '\n'; return 0; fi
  f="$d/references/contract.json"
  if [ ! -f "$f" ]; then printf '\n'; return 0; fi
  sed -n 's/.*"contract_version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$f" | head -n1 | tr -d '\r'
}

# audit/upgrade 前置：skill 目录或 contract.json 缺失 → exit 2（附安装提示）
observe_skill_require() {
  local d c why
  d=$(observe_skill_dir_soft)
  c="$d/references/contract.json"
  if [ -d "$d" ] && [ -f "$c" ]; then return 0; fi
  if [ -d "$d" ]; then why="缺 references/contract.json"; else why="目录不存在"; fi
  printf 'ponygo: 技能目录不可用：%s（%s）\n' "$d" "$why" >&2
  printf '  安装：从所属 skill 仓把 observability-onboarding 安装到 ~/.agents/skills/observability-onboarding\n' >&2
  printf '  或：ponygo observe <status|audit|upgrade> --skill-dir <dir>（等价 env PONYGO_SKILL_DIR=<dir>）\n' >&2
  exit 2
}

# `timeout` 语义探针（惰性一次；OBS_TIMEOUT_OK=1/0）
# 不可用时一次性 WARN（F4）：外部命令（skill 脚本）将无超时保护，不得静默降级
observe_timeout_ok() {
  if [ -z "${OBS_TIMEOUT_OK:-}" ]; then
    if timeout 1 bash -c 'exit 0' >/dev/null 2>&1; then OBS_TIMEOUT_OK=1; else OBS_TIMEOUT_OK=0; fi
  fi
  if [ "$OBS_TIMEOUT_OK" != "1" ] && [ "${OBS_TIMEOUT_WARNED:-0}" != "1" ]; then
    OBS_TIMEOUT_WARNED=1
    printf 'ponygo: WARN 未找到可用的 timeout，外部命令无超时保护（评审建议：安装 coreutils timeout）\n' >&2
  fi
  [ "$OBS_TIMEOUT_OK" = "1" ]
}

# 超时秒数判据（CT-6，**locale 无关**）：只接受纯 ASCII 十进制数字，且长度 ≤ 6 位。
# 为什么不只靠 `case "$v" in *[!0-9]*)`：UTF-8 locale 下该字符类对**全角数字**（如 ６０）不命中，
# 值会原样透传给 `timeout ６０` → GNU timeout 报 `invalid time interval`、rc=125 → 落回 rc 白名单外
# ⇒ gaps=tool_error ⇒ 假红复活（正是本修复要消灭的形态）。故改用 LC_ALL=C 的 tr 在**字节层**剔除
# ASCII 0-9 后判残渣，与 locale 无关。
# 长度上限同理：GNU timeout 接受 20 位天文数字（rc=0）等于「永不超时」，会破坏 fail-closed 语义。
# CT-10：判据自身也必须 fail-closed——`tr` 缺失/被替换而失败时输出为空，若只看输出就会把**任意值**
# 判成「纯数字」并放行（于是又回到 `timeout abc` → invalid interval → 假红）。故把 tr 的退出码纳入
# 判据：非零即判非法。
observe_timeout_num_ok() {
  local v=${1:-} rest
  [ -n "$v" ] || return 1
  [ "${#v}" -le 6 ] || return 1
  rest=$(printf '%s' "$v" | LC_ALL=C tr -d '0-9') || return 1
  [ -z "$rest" ] || return 1
  return 0
}

# audit-diff 独立超时预算（CT-1/CT-2）：
#   * 取数 = data 块 diff_timeout_seconds（缺省 60 秒）。**不复用** local_timeout_seconds——
#     后者是本地快命令预算（3s），而 audit-diff 要扫描整仓变更（实测大仓 12.1s / 637 文件），
#     3s 会稳定把进程打死成 rc=124，真违规与工具超时因此不可辨（假红淹没真红）。
#   * 覆盖 = env PONYGO_OBS_DIFF_TIMEOUT（正整数）优先。非法值（空/0/负数/非数字/非整数/全角数字/
#     超长数字）一律**忽略并告警**，绝不静默接受——预算漂移必须留痕（0 在 GNU timeout 下等于
#     「不限时」，会把 fail-closed 变成挂死，故 0 与 00 同样判非法）。
#   * $1 = data 块原值（可空：旧 --mapping 覆盖文件没有该键，按可选键软读处理）。
observe_diff_timeout() {
  local base raw bad orig cleaned
  orig=${1:-}
  base=$orig
  # 值清洗与 observe_audit 里 kind 的取数同口径：去行内注释、去首尾空白、去成对引号。
  base=${base%%[[:space:]]#*}
  base=${base#"${base%%[![:space:]]*}"}
  base=${base%"${base##*[![:space:]]}"}
  case "$base" in \"*\") base=${base#\"}; base=${base%\"} ;; esac
  case "$base" in \'*\') base=${base#\'}; base=${base%\'} ;; esac
  cleaned=$base
  bad=0
  if [ -n "$cleaned" ]; then
    observe_timeout_num_ok "$cleaned" || bad=1
    if [ "$bad" = "0" ]; then
      while [ "${base#0}" != "$base" ]; do base=${base#0}; done
      [ -n "$base" ] || bad=1      # 全 0（0/00/000…）：GNU timeout 0 = 不限时，等同 fail-open
    fi
  fi
  if [ "$bad" = "1" ]; then
    # 显式写了却清洗不出来：必须告警，否则与 env 路径「非法必告警」不对称，预算漂移无法追溯。
    printf 'ponygo: WARN 映射键 diff_timeout_seconds 取值非法（须为纯 ASCII 十进制正整数且 ≤6 位，实得 [%s]），已回退缺省 60 秒\n' \
      "$orig" >&2
    base=60
  elif [ -z "$cleaned" ]; then
    # 键缺失（旧 --mapping 覆盖文件没这一行）＝「未声明」，按缺省 60 处理；不算清洗失败，不告警。
    base=60
  fi
  raw=${PONYGO_OBS_DIFF_TIMEOUT:-}
  # 区分「未设置」与「显式设为空串」：后者是非法值（CT-2 明列），必须告警而不是静默沿用缺省。
  [ -n "${PONYGO_OBS_DIFF_TIMEOUT+set}" ] || { printf '%s\n' "$base"; return 0; }
  bad=0
  observe_timeout_num_ok "$raw" || bad=1
  if [ "$bad" = "0" ]; then
    while [ "${raw#0}" != "$raw" ]; do raw=${raw#0}; done
    [ -n "$raw" ] || bad=1         # 全 0：同上，timeout 0 等于不限时
  fi
  if [ "$bad" = "1" ]; then
    printf 'ponygo: WARN 环境变量 PONYGO_OBS_DIFF_TIMEOUT 取值非法（须为纯 ASCII 十进制正整数且 ≤6 位，实得 [%s]），已忽略，沿用 diff_timeout_seconds=%s 秒\n' \
      "${PONYGO_OBS_DIFF_TIMEOUT:-}" "$base" >&2
    printf '%s\n' "$base"
    return 0
  fi
  printf '%s\n' "$raw"
}

# $1=timeout_seconds $2=script 其余=args → 返回 skill 的 rc；skill 原始输出统一走 stderr
# 输出捕获用文件重定向（绝不用 $(...)）：skill 可能输出大/多行/含 NUL 前导空字节，
# 且 --json 时 stdout 必须干净。临时文件路径登记到全局 OBS_TMPFILE：EXIT/INT/TERM trap 兜底 rm
# （F3，防信号打断执行中的 skill 时残留）；正常返回前显式 rm 并置空。
# mktemp 失败 → return 240（哨兵：>=200 一律按「工具错误」，调用方不得读成 skill 的 rc=2）。
observe_run_skill() {
  local tmo script out rc
  tmo=${1:-0}; script=${2:-}
  if [ $# -ge 2 ]; then shift 2; else set --; fi
  out=$(mktemp "${TMPDIR:-/tmp}/ponygo-obs.XXXXXX") || {
    printf 'ponygo: 错误 无法创建临时文件（TMPDIR=%s），skill 输出无法捕获：%s\n' "${TMPDIR:-/tmp}" "$script" >&2
    printf '  排查：TMPDIR 是否可写 / 磁盘是否满；本项按工具错误处理（不是 skill 判定结论）\n' >&2
    return 240
  }
  OBS_TMPFILE=$out
  if observe_timeout_ok; then
    timeout "$tmo" bash "$script" "$@" >"$out" 2>&1; rc=$?
  else
    bash "$script" "$@" >"$out" 2>&1; rc=$?
  fi
  cat "$out" >&2
  rm -f "$out"
  OBS_TMPFILE=""
  return $rc
}

# 声明文件：data 块 declaration_paths 中第一个存在的；都没有 → 打印空
# 含 glob 元字符（* ? [）的项不参与匹配（F7）：先 set -f 关掉路径展开，再按字面路径逐项判存在，
# 否则 'docs/*.yaml' 这类项会被 shell 展开成真实文件、绕过「不参与匹配」。
observe_decl_path() {
  local p found="" glob_on=0
  case "$-" in *f*) : ;; *) set -f; glob_on=1 ;; esac
  for p in $(observe_map_get declaration_paths); do
    case "$p" in *'*'*|*'?'*|*'['*) continue ;; esac
    if [ -f "$p" ]; then found=$p; break; fi
  done
  [ "$glob_on" = "1" ] && set +f
  printf '%s\n' "$found"
}

# 软读映射键：键不存在时返回空串（**不** fail-closed）。只给**可选**键用（如 declaration_extra_dir），
# 避免「新增可选键」把旧的 --mapping 覆盖文件判成坏块。
observe_map_try() {
  local key f
  key=${1:-}
  case "$key" in ''|*[!a-z0-9_]*) return 0 ;; esac
  f=$(observe_mapping_file)
  sed -n "/^${key}:[[:space:]]*/{s/^${key}:[[:space:]]*//;s/\r\$//;p;q;}" "$f" 2>/dev/null
}

# 附加声明目录（同目录多声明，缺陷 E）：默认 docs/observability.d，可由映射键覆盖。
observe_decl_extra_dir() {
  local d
  d="$(observe_map_try declaration_extra_dir)"
  [ -n "$d" ] || d="docs/observability.d"
  printf '%s\n' "$d"
}

# 附加声明清单（排序；不含主声明）。同目录多形态靠它表达：kind 是单值，
# 一份 docs/observability.yaml 无法同时是 k8s-service 和 pipeline。
observe_decl_extra_list() {
  local d
  d="$(observe_decl_extra_dir)"
  [ -d "$d" ] || return 0
  find "$d" -maxdepth 1 -type f \( -name '*.yaml' -o -name '*.yml' \) 2>/dev/null | LC_ALL=C sort
}

# YAML 单引号标量（F1）：值内单引号写成两个；只用于已过 observe_scalar_check 的值
observe_yaml_sq() {
  local v=${1:-}
  printf "'%s'" "${v//\'/\'\'}"
}

# 挂载载体命中判定（缺陷 F：ob2 的 mount 判据曾纯文本 grep，注释里写 audit-diff 就 PASS）。
# 规则：必须有**非注释行**引用 audit-diff。注释前缀覆盖 shell/yaml/py(#)、js/ts(//、/*、*)、md/html(<!--)。
# 局限（如实标注）：这仍是文本判据，不解析 AST，也不验证「该钩子真的会执行」；真执行证据是
# `ponygo observe audit --level ob2` 里 audit-diff 本身的 rc（K7）。
observe_mount_hit() {
  local target=${1:-} hits
  [ -n "$target" ] && [ -e "$target" ] || return 1
  if [ -d "$target" ]; then
    hits=$(grep -rIn --binary-files=without-match -F 'audit-diff' "$target" 2>/dev/null || true)
  else
    hits=$(grep -HIn --binary-files=without-match -F 'audit-diff' "$target" 2>/dev/null || true)
  fi
  [ -n "$hits" ] || return 1
  printf '%s\n' "$hits" | grep -qvE ':[0-9]+:[[:space:]]*(#|//|/\*|\*|<!--)'
}

# anchor/reason 值的 YAML 标量校验（F1，防 YAML 注入）：$1=值 $2=旗标名
# 空值=未提供（调用方自行处理）；非法 → exit 2（写盘前拦截，绝不写出重复键/非法 YAML/null）
observe_scalar_check() {
  local v flag
  v=${1:-}; flag=${2:-值}
  [ -z "$v" ] && return 0
  case "$v" in
    *[[:cntrl:]]*)
      printf 'ponygo: observe init：%s 含换行/回车/制表符/控制字符，拒绝写入（YAML 标量注入风险）\n' "$flag" >&2
      printf '  改为单行文本；需要多行说明请写进声明文件后手改（init 只写单行标量）\n' >&2
      exit 2 ;;
  esac
  case "$v" in
    '#'*|'&'*|'*'*|'!'*|'|'*|'>'*|'{'*|'['*|'-'*|'?'*|':'*)
      printf 'ponygo: observe init：%s 以 YAML 指示符开头（# & * ! | > { [ - ? :），拒绝写入\n' "$flag" >&2
      exit 2 ;;
  esac
  case "$v" in
    *': '*)
      printf 'ponygo: observe init：%s 含 ": "（会被读成第二个键），拒绝写入：%s\n' "$flag" "$v" >&2
      exit 2 ;;
  esac
  case "$v" in
    *' #'*)
      printf 'ponygo: observe init：%s 含 " #"（YAML 注释起始，值会被截断/成 null），拒绝写入：%s\n' "$flag" "$v" >&2
      exit 2 ;;
  esac
  if [ "${#v}" -gt 500 ]; then
    printf 'ponygo: observe init：%s 长度 %s 超过 500，拒绝写入\n' "$flag" "${#v}" >&2
    exit 2
  fi
  return 0
}

# 目标级：.meta/meta.yaml 的 level 经 target_level_<N> 映射；空/非数字/越界 → 0
observe_target_level() {
  local lv target
  lv=$(read_level)
  case "$lv" in ''|*[!0-9]*) lv=0 ;; esac
  case "$lv" in 0|1|2|3|4|5) : ;; *) printf 'ob0\n'; return 0 ;; esac
  target=$(observe_map_get "target_level_$lv")
  if [ -z "$target" ]; then target=ob0; fi
  printf '%s\n' "$target"
}

# 级别序：ob0<ob1<ob2；未知 → -1
observe_rank() { case "${1:-}" in ob0) echo 0 ;; ob1) echo 1 ;; ob2) echo 2 ;; *) echo -1 ;; esac; }

# 只读静态报告：不调用任何 skill 脚本、不写盘、rc 恒 0（映射数据坏 → 2，由 observe_map_get 抛出）
observe_status() {
  local decl present ph skill_dir ver min target compat kind raw gaps sep sp
  observe_require_keys
  decl=$(observe_decl_path)
  present=false
  if [ -n "$decl" ]; then present=true; fi

  # 占位符：非注释行命中即"有占位"（注释行不算，模板注释可能自带示例 token）
  ph=false
  if [ "$present" = "true" ]; then
    if grep -v '^[[:space:]]*#' "$decl" | grep -q -F "$(observe_map_get placeholder_token)"; then
      ph=true
    fi
  fi

  skill_dir=$(observe_skill_dir_soft)
  ver=$(observe_skill_version "$skill_dir")
  min=$(observe_map_get contract_version_min)
  compat=false
  if [ -n "$ver" ] && observe_version_ge "$ver" "$min"; then compat=true; fi
  target=$(observe_target_level)

  # 声明 kind：净化后仅当匹配 ^[a-z0-9-]+$ 且 ∈ kind_enum 才回显，否则 unknown
  kind=unknown
  if [ -n "$decl" ]; then
    raw=$(sed -n 's/^[[:space:]]*kind:[[:space:]]*//p' "$decl" | head -n1 | tr -d '\r')
    raw=${raw%%[[:space:]]#*}                       # 去行内注释
    while :; do case "$raw" in *[[:space:]]) raw=${raw%?} ;; *) break ;; esac; done
    case "$raw" in \"*\") raw=${raw#\"}; raw=${raw%\"} ;; esac
    case "$raw" in \'*\') raw=${raw#\'}; raw=${raw%\'} ;; esac
    case "$raw" in
      ''|*[!a-z0-9-]*) : ;;
      *) case " $(observe_map_get kind_enum) " in *" $raw "*) kind=$raw ;; esac ;;
    esac
  fi

  # Monorepo 多组件感知（方案 A）：探测当前目录一级子目录中是否存在独立前端工程且未声明
  local unmanaged_sub="" unmanaged_found=0
  local sub cand
  for cand in front_end frontend web client ui app; do
    if [ -d "$cand" ] && [ -f "$cand/package.json" ]; then
      if [ ! -f "$cand/docs/observability.yaml" ] && [ ! -f "$cand/docs/observability.yml" ]; then
        unmanaged_sub="${unmanaged_sub}  - [ ] ${cand}/：Web 前端未接入，请进入该目录执行 ponygo observe init --kind frontend\n"
        unmanaged_found=1
      fi
    fi
  done

  # gaps：本命令产 declaration_missing / placeholder_present / unmanaged_subcomponents
  gaps=""; sep=""
  if [ "$present" != "true" ]; then gaps="\"declaration_missing\""; sep=","; fi
  if [ "$ph" = "true" ]; then gaps="${gaps}${sep}\"placeholder_present\""; sep=","; fi
  if [ "$unmanaged_found" = "1" ]; then gaps="${gaps}${sep}\"unmanaged_subcomponents\""; fi

  if [ "${OBSERVE_JSON:-0}" = "1" ]; then
    sp=false
    if [ -n "$skill_dir" ] && [ -f "$skill_dir/references/contract.json" ]; then sp=true; fi
    local jp jph jc vj
    if [ "$present" = "true" ]; then jp=pass; else jp=fail; fi
    # 无声明 ⇒ 占位符无从判 → skip（与 audit 一致；旧行为误报 pass，ADVISORY-1）
    if [ "$present" = "true" ]; then
      if [ "$ph" = "true" ]; then jph=fail; else jph=pass; fi
    else
      jph=skip
    fi
    if [ "$compat" = "true" ]; then jc=true; else jc=false; fi
    vj=$(observe_version_json "$ver")
    printf '{"schema":"ponygo.observe/1","command":"status","declared_kind":"%s","current":"unknown","target":"%s","skill":{"present":%s,"contract_version":"%s","compatible":%s},"judges":[{"id":"declaration_present","status":"%s"},{"id":"no_placeholder","status":"%s"},{"id":"declaration_consistent","status":"skip"},{"id":"enforcement_mounted","status":"skip"}],"gaps":[%s]}\n' \
      "$kind" "$target" "$sp" "$vj" "$jc" "$jp" "$jph" "$gaps"
    exit 0
  fi

  echo "===== ponygo observe status ====="
  if [ "$unmanaged_found" = "1" ]; then
    printf '[WARN] 发现未纳管的 Monorepo 子组件（存在独立前端工程但未声明）\n'
  fi
  if [ "$present" = "true" ]; then printf '声明: %s\n' "$decl"; else printf '声明: 缺失\n'; fi
  if [ "$ph" = "true" ]; then printf '占位符: 有\n'; else printf '占位符: 无\n'; fi
  if [ "$present" = "true" ]; then
    if grep -q '^[[:space:]]*enforcement_points:' "$decl" 2>/dev/null; then
      printf '收口点: 已配置\n'
      # 提取 enforcement_points 下一级规则及 path
      awk '
        /^[[:space:]]*enforcement_points:[[:space:]]*$/ { in_ep=1; next }
        in_ep && /^[[:alnum:]_]/ { in_ep=0 }
        in_ep && /^[[:space:]]{2}[[:alnum:]_]+:[[:space:]]*$/ {
          gsub(/^[[:space:]]+|:[[:space:]]*$/, "", $0)
          rule=$0; next
        }
        in_ep && rule != "" && /^[[:space:]]{4}path:[[:space:]]*/ {
          val=$0; sub(/^[[:space:]]*path:[[:space:]]*/, "", val)
          gsub(/["'\''\r]/, "", val)
          printf "  - %s -> %s\n", rule, val
          rule=""
        }
      ' "$decl" 2>/dev/null || true
    else
      printf '收口点: 未配置（enforcement_points 缺失，ob2 变更门禁将空转）\n'
      printf '  推荐收口项：http_client（统一网络出口）/ error_boundary（全局异常）/ error_classifier（错误分类）\n'
    fi
  fi
  if [ "$compat" = "true" ]; then
    printf 'skill: %s（contract_version=%s，兼容=yes）\n' "$skill_dir" "$ver"
  else
    printf 'skill: %s（contract_version=%s，兼容=no）\n' "$skill_dir" "${ver:-unknown}"
  fi
  printf '目标级: %s\n' "$target"
  local _extras _ext_n=0
  _extras="$(observe_decl_extra_list)"
  if [ -n "$_extras" ]; then
    _ext_n=$(printf '%s\n' "$_extras" | grep -c . )
    printf '附加声明: %s 份（%s，同目录多形态；本命令只判主声明，audit 会逐份巡检）\n' \
      "$_ext_n" "$(observe_decl_extra_dir)"
  fi
  printf "判定项：需 'ponygo observe audit'（本命令不执行 skill 脚本）\n"
  if [ "$present" != "true" ]; then
    local hint_kind=""
    if [ -f "src-tauri/tauri.conf.json" ] || [ -f "tauri.conf.json" ]; then
      hint_kind="desktop（检测到 Tauri 桌面端配置）"
    elif [ -f "package.json" ] && [ ! -f "go.mod" ] && [ ! -f "Cargo.toml" ]; then
      hint_kind="frontend（检测到 Web 前端配置）"
    elif [ -f "Cargo.toml" ] || [ -f "go.mod" ]; then
      hint_kind="k8s-service（检测到后端微服务工程）"
    elif [ -d ".github/workflows" ] || [ -f ".gitlab-ci.yml" ]; then
      hint_kind="pipeline（检测到 CI/CD 流水线配置）"
    fi
    if [ -n "$hint_kind" ]; then
      printf '建议形态: %s\n' "$hint_kind"
      printf '缺口: declaration_missing —— 未找到可观测性声明；下一步：ponygo observe init --kind <k>（参考上述建议形态）\n'
    else
      printf '缺口: declaration_missing —— 未找到可观测性声明；下一步：ponygo observe init --kind <k>\n'
    fi
  fi
  if [ "$ph" = "true" ]; then
    printf '缺口: placeholder_present —— 声明中占位符未替换；下一步：填实四维归属与落点\n'
  fi

  if [ -n "$unmanaged_sub" ]; then
    printf '未纳管子组件待办（Monorepo 架构治理）：\n'
    printf '%b' "$unmanaged_sub"
  fi

  # CI/CD 流水线工程资产感知：若当前工作区包含流水线且未声明为 pipeline，透出资产信息与治理建议
  if [ "$kind" != "pipeline" ]; then
    local pipe_info=""
    if [ -d ".github/workflows" ]; then
      local n_wf
      n_wf=$(find .github/workflows -maxdepth 1 -name '*.yml' -o -name '*.yaml' 2>/dev/null | wc -l | tr -d ' ')
      if [ "${n_wf:-0}" -gt 0 ]; then
        pipe_info="  - .github/workflows（检测到 ${n_wf} 个 Actions 工作流；治理建议：ponygo observe init --kind pipeline）\n"
      fi
    elif [ -f ".gitlab-ci.yml" ]; then
      pipe_info="  - .gitlab-ci.yml（检测到 GitLab CI 流水线；治理建议：ponygo observe init --kind pipeline）\n"
    fi
    if [ -n "$pipe_info" ]; then
      printf 'CI/CD 流水线工程资产：\n'
      printf '%b' "$pipe_info"
    fi
  fi

  exit 0
}

# observe init：落地四维归属声明（observe 唯一写命令；已存在声明需 --force；--dry-run 零落盘）
observe_init() {
  local kind svc decl target ph skill_rel date_s content dim_block dim d d0 anchor reason usable gaps
  local ph_hit cur tgt lv tmp dir skill_dir skill_ver min_ver
  observe_require_keys

  # 1) kind：必填且在枚举内（枚举来自映射数据块 kind_enum）
  kind=${OBS_KIND:-}
  if [ -z "$kind" ]; then
    printf 'ponygo: observe init：缺必填 --kind（枚举：%s）\n' "$(observe_map_get kind_enum)" >&2
    printf '  例：ponygo observe init --kind cli --dims metrics,logs\n' >&2
    exit 2
  fi
  case "$kind" in
    *[!a-z0-9-]*)
      printf 'ponygo: observe init：--kind 取值非法：%s（枚举：%s）\n' "$kind" "$(observe_map_get kind_enum)" >&2
      exit 2 ;;
  esac
  case " $(observe_map_get kind_enum) " in
    *" $kind "*) : ;;
    *)
      printf 'ponygo: observe init：--kind 不在枚举内：%s（枚举：%s）\n' "$kind" "$(observe_map_get kind_enum)" >&2
      exit 2 ;;
  esac

  # 2) service：--service 优先；否则 $PWD 基线名净化（保留 [A-Za-z0-9._-]，其余换 '-'）
  svc=${OBS_SERVICE:-}
  if [ -z "$svc" ]; then
    svc=$(basename "$PWD" 2>/dev/null)
    svc=$(printf '%s\n' "$svc" | sed 's/[^A-Za-z0-9._-]/-/g' | head -n1)
  fi
  if [ -z "$svc" ]; then
    printf 'ponygo: observe init：service 无法确定（--service 为空且 $PWD 基线名净化后为空）\n' >&2
    printf '  用：ponygo observe init --kind %s --service <name>\n' "$kind" >&2
    exit 2
  fi
  # --service 值只收 YAML 标量安全字符（防 'a: b' 之类注入出第二个键）
  case "$svc" in
    *[!A-Za-z0-9._-]*)
      printf 'ponygo: observe init：--service 取值非法：%s\n' "$svc" >&2
      printf '  只允许 [A-Za-z0-9._-]（YAML 标量安全）；例：--service checkout-api\n' >&2
      exit 2 ;;
  esac

  # 2.4) F1：--anchor-<dim>/--reason-<dim> 写盘前逐个做 YAML 标量校验（防注入出重复键/非法 YAML/null）；
  #      anchor 给了值还必须是真实存在的落点（schema 要求 anchor 指向该维唯一实现落点）→ 否则 exit 2。
  #      先于技能契约门：输入非法先报输入错（与 --kind/--service 校验次序一致），也便于离线自测。
  for d0 in metrics tracing logs issues; do
    case "$d0" in
      metrics) anchor=${OBS_ANCHOR_METRICS:-}; reason=${OBS_REASON_METRICS:-} ;;
      tracing) anchor=${OBS_ANCHOR_TRACING:-}; reason=${OBS_REASON_TRACING:-} ;;
      logs)    anchor=${OBS_ANCHOR_LOGS:-};    reason=${OBS_REASON_LOGS:-} ;;
      issues)  anchor=${OBS_ANCHOR_ISSUES:-};  reason=${OBS_REASON_ISSUES:-} ;;
    esac
    observe_scalar_check "$anchor" "--anchor-$d0"
    observe_scalar_check "$reason" "--reason-$d0"
    if [ -n "$anchor" ] && [ ! -e "$anchor" ]; then
      printf 'ponygo: observe init：--anchor-%s 指向的路径不存在：%s\n' "$d0" "$anchor" >&2
      printf '  schema 要求 anchor 必须是真实落点（相对项目根 %s）；先建好该文件再重试\n' "$PWD" >&2
      exit 2
    fi
  done

  # 2.5) 技能契约门（A8）：<skill>/references/contract.json 是唯一版本源；缺目录/低版本 → exit 2
  observe_skill_require
  skill_dir=$(observe_skill_dir_soft)
  skill_ver=$(observe_skill_version "$skill_dir")
  min_ver=$(observe_map_get contract_version_min)
  if [ -z "$skill_ver" ] || ! observe_version_ge "$skill_ver" "$min_ver"; then
    printf 'ponygo: observe init：skill 契约版本不满足：%s（要求 >= %s）\n' "${skill_ver:-unknown}" "$min_ver" >&2
    printf '  升级 skill 到 >= %s 后重试（版本源：%s/references/contract.json）\n' "$min_ver" "$skill_dir" >&2
    exit 2
  fi

  # 3) 目标路径：目标 = 已存在声明（含 .yml）否则 docs/observability.yaml；已存在且无 --force：
  #    若为 --dry-run 则允许预览（提示覆盖需 --force），真实落盘时无 --force 则 exit 2
  decl=$(observe_decl_path)
  if [ -n "$decl" ] && [ "${OBS_FORCE:-0}" != "1" ]; then
    if [ "${DRY_RUN:-0}" != "1" ]; then
      printf 'ponygo: observe init：声明已存在：%s\n' "$decl" >&2
      printf '  覆盖请加 --force：ponygo observe init --kind %s --force\n' "$kind" >&2
      exit 2
    fi
  fi
  if [ -n "$decl" ]; then
    target=$decl
  elif [ -f "docs/observability.yml" ]; then
    target="docs/observability.yml"
  else
    target="docs/observability.yaml"
  fi

  # 4) 生成声明内容：四维齐全；未给 --dims ⇒ 四维 applicable: true（anchor 缺则占位），
  #    给了 --dims ⇒ 列表内 true（anchor 缺占位），列表外 false（reason 缺占位）。
  #    智能继承（P0-Feedback）：若 decl 存在且目标维在原声明中已配置非占位内容，在用户未显式传参时优先继承原值
  ph=$(observe_map_get placeholder_token)
  skill_rel=$(observe_map_get skill_dir_rel)
  date_s=$(date +%F)
  dim_block=""; gaps=""
  for dim in metrics tracing logs issues; do
    case "$dim" in
      metrics) anchor=${OBS_ANCHOR_METRICS:-}; reason=${OBS_REASON_METRICS:-} ;;
      tracing) anchor=${OBS_ANCHOR_TRACING:-}; reason=${OBS_REASON_TRACING:-} ;;
      logs)    anchor=${OBS_ANCHOR_LOGS:-};    reason=${OBS_REASON_LOGS:-} ;;
      issues)  anchor=${OBS_ANCHOR_ISSUES:-};  reason=${OBS_REASON_ISSUES:-} ;;
    esac
    usable=true
    if [ -n "${OBS_DIMS:-}" ]; then
      usable=false
      for d in $(printf '%s' "$OBS_DIMS" | tr ',' ' '); do
        if [ "$d" = "$dim" ]; then usable=true; fi
      done
    fi
    # 智能继承：原文件存在且当前未提供显式值
    if [ -n "$decl" ] && [ -f "$decl" ]; then
      if [ "$usable" = "true" ] && [ -z "$anchor" ]; then
        local old_anc
        old_anc=$(awk -v d="$dim" '
          $0 ~ "^[[:space:]]*" d ":[[:space:]]*$" { in_d=1; next }
          in_d && /^[[:space:]]{2}[[:alnum:]_]+:[[:space:]]*$/ { in_d=0 }
          in_d && /^[[:space:]]{4}anchor:[[:space:]]*/ {
            val=$0; sub(/^[[:space:]]*anchor:[[:space:]]*/, "", val)
            gsub(/["'\''\r]/, "", val)
            print val; exit
          }
        ' "$decl" 2>/dev/null || true)
        if [ -n "$old_anc" ] && [ "$old_anc" != "$ph" ]; then
          anchor=$old_anc
        fi
      elif [ "$usable" = "false" ] && [ -z "$reason" ]; then
        local old_rsn
        old_rsn=$(awk -v d="$dim" '
          $0 ~ "^[[:space:]]*" d ":[[:space:]]*$" { in_d=1; next }
          in_d && /^[[:space:]]{2}[[:alnum:]_]+:[[:space:]]*$/ { in_d=0 }
          in_d && /^[[:space:]]{4}reason:[[:space:]]*/ {
            val=$0; sub(/^[[:space:]]*reason:[[:space:]]*/, "", val)
            gsub(/^>[[:space:]]*|^-[[:space:]]*|["'\''\r]/, "", val)
            print val; exit
          }
        ' "$decl" 2>/dev/null || true)
        if [ -n "$old_rsn" ] && [ "$old_rsn" != "$ph" ]; then
          reason=$old_rsn
        fi
      fi
    fi
    if [ "$usable" = "true" ]; then
      if [ -z "$anchor" ]; then
        anchor=$ph
        gaps="${gaps}缺口: ${dim}.anchor 仍是占位符（applicable: true）—— 填实：--anchor-${dim} <path> 后 --force 重写\n"
      fi
      dim_block="${dim_block}  ${dim}:
    applicable: true
    anchor: $(observe_yaml_sq "$anchor")
"
    else
      if [ -z "$reason" ]; then
        reason=$ph
        gaps="${gaps}缺口: ${dim}.reason 仍是占位符（applicable: false）—— 填实：--reason-${dim} <结构性理由> 后 --force 重写\n"
      fi
      dim_block="${dim_block}  ${dim}:
    applicable: false
    reason: $(observe_yaml_sq "$reason")
"
    fi
  done

  # 注释行不含占位符字面（占位符判定只扫非注释行，注释里也不埋字面以免误导）
  content=$(cat <<EOF
# ${svc} 的可观测性适用性声明（ponygo observe init 生成）
# 形状契约：${skill_rel}/references/declaration.schema.json；判定口径：${skill_rel}/references/declaration-rubric.md
# 四维必须齐全：省略 != 不适用。applicable: false 必须写结构性 reason（不是排期理由）；
# applicable: true 必须 anchor 指向该维唯一实现落点。
service: ${svc}
kind: ${kind}
dimensions:
${dim_block}reviewed_at: "${date_s}"
EOF
)

  # 5) --dry-run：只打印将写入的完整内容，零落盘
  if [ "${DRY_RUN:-0}" = "1" ]; then
    if [ -n "$decl" ] && [ "${OBS_FORCE:-0}" != "1" ]; then
      warn "[dry-run] 声明已存在（${decl}），真实落盘需加 --force"
    fi
    info "[dry-run] observe init：将写入 ${target}（未落盘）"
    printf '%s\n' "$content"
    exit 0
  fi

  # 6) 落盘（原子）：mkdir -p → 写 <target>.tmp.$$ → mv -f；任一步失败清理临时文件并 exit 2
  dir=$(dirname "$target")
  if [ ! -d "$dir" ]; then
    if ! mkdir -p "$dir"; then
      printf 'ponygo: observe init：目录创建失败：%s\n' "$dir" >&2
      exit 2
    fi
  fi
  tmp="${target}.tmp.$$"
  if ! printf '%s\n' "$content" > "$tmp"; then
    rm -f "$tmp"
    printf 'ponygo: observe init：临时文件写入失败：%s\n' "$tmp" >&2
    exit 2
  fi
  if ! mv -f "$tmp" "$target"; then
    rm -f "$tmp"
    printf 'ponygo: observe init：落盘失败：%s\n' "$target" >&2
    exit 2
  fi

  # 7) 收尾：静态级别（声明存在 + 非注释行无占位符）+ 目标级 + 逐条缺口 + 下一步
  ph_hit=false
  if grep -v '^[[:space:]]*#' "$target" | grep -q -F "$ph"; then ph_hit=true; fi
  cur=达成
  if [ "$ph_hit" = "true" ]; then cur=未达; fi
  lv=$(read_level)
  tgt=$(observe_target_level)

  printf '当前静态级别: ob0 %s\n' "$cur"
  printf '目标级: %s（ponygo level=%s）\n' "$tgt" "${lv:-0}"
  if [ -n "$gaps" ]; then
    printf '%b' "$gaps"
  else
    printf '缺口: 无（ob0 静态判据满足：声明存在且非注释行无占位符）\n'
  fi
  printf '下一步: ponygo observe audit\n'
  exit 0
}
# audit：真判定（会调用 skill 脚本）。退出码优先级 2 > 3 > 1 > 0：
#   2=工具/输入错误（判定中止）；3=证据不足；1=有缺口（含 below_target）；0=达标。
observe_audit() {
  local skill decl present ph rc rd ver min compat sp kind raw target cur
  local ob0 ob1 ob2 s0 s1 s2 jp jph jc jm mounted diff_log diff_tmo diff_ep abort exit2 exit3
  local gap_incon gap_ev gap_ep gap_diff gap_viol gap_mount gap_tool gap_below
  local ids gaps sep g c n0 n1 n2 adv code cr trk dabort glob_on
  local sub_rcs="" sub_bad=0 sub_unknown=0 sub_line sub_dir

  # 映射数据块先做一次 fail-closed 校验：map_get 多在 $(...) 子 shell 里调用，
  # 子 shell 里的 exit 2 拦不住父 shell，故必须在此以普通语句显式校验一次。
  observe_require_keys
  observe_skill_require
  skill=$(observe_skill_dir_soft)
  ver=$(observe_skill_version "$skill")
  min=$(observe_map_get contract_version_min)
  compat=false
  if [ -n "$ver" ] && observe_version_ge "$ver" "$min"; then compat=true; fi
  sp=false
  if [ -f "$skill/references/contract.json" ]; then sp=true; fi

  # 目标级：meta.yaml 的 level 映射；--level obN 作为断言目标覆盖它
  target=$(observe_target_level)
  if [ -n "${OBSERVE_LEVEL:-}" ]; then target="$OBSERVE_LEVEL"; fi

  n0=$(observe_map_get ob_level0_name)
  n1=$(observe_map_get ob_level1_name)
  n2=$(observe_map_get ob_level2_name)
  adv=$(observe_map_get ob_advisory_name)

  # 声明在场 / 占位符（口径与 observe_status 一致：只扫非注释行）
  decl=$(observe_decl_path)
  present=false
  if [ -n "$decl" ]; then present=true; fi
  ph=false
  if [ "$present" = "true" ]; then
    if grep -v '^[[:space:]]*#' "$decl" | grep -q -F "$(observe_map_get placeholder_token)"; then
      ph=true
    fi
  fi

  # declared_kind：净化后仅当匹配 ^[a-z0-9-]+$ 且 ∈ kind_enum 才回显，否则 unknown
  kind=unknown
  if [ -n "$decl" ]; then
    raw=$(sed -n 's/^[[:space:]]*kind:[[:space:]]*//p' "$decl" | head -n1 | tr -d '\r')
    raw=${raw%%[[:space:]]#*}                       # 去行内注释
    while :; do case "$raw" in *[[:space:]]) raw=${raw%?} ;; *) break ;; esac; done
    case "$raw" in \"*\") raw=${raw#\"}; raw=${raw%\"} ;; esac
    case "$raw" in \'*\') raw=${raw#\'}; raw=${raw%\'} ;; esac
    case "$raw" in
      ''|*[!a-z0-9-]*) : ;;
      *) case " $(observe_map_get kind_enum) " in *" $raw "*) kind=$raw ;; esac ;;
    esac
  fi

  # judges 默认值：声明缺失 → declaration_present=fail，占位符与后两项 skip
  if [ "$present" = "true" ]; then jp=pass; else jp=fail; fi
  if [ "$present" = "true" ]; then
    if [ "$ph" = "true" ]; then jph=fail; else jph=pass; fi
  else
    jph=skip
  fi
  jc=skip; jm=skip

  rc="-"; abort=0; exit2=0; exit3=0; dabort=0
  gap_incon=0; gap_ev=0; gap_ep=0; gap_diff=0; gap_viol=0; gap_mount=0; gap_tool=0; gap_below=0

  # 声明层：有声明才跑 check-declaration（无声明时 ob0 直接不成立）
  if [ "$present" = "true" ]; then
    observe_run_skill "$(observe_map_get external_timeout_seconds)" \
      "$skill/scripts/check-declaration.sh" --project "$PWD"
    rc=$?
    case "$rc" in
      0) jc=pass ;;
      2) jc=fail; gap_incon=1 ;;
      3) jc=unknown; gap_ev=1; exit3=1 ;;
      240|2[0-9][0-9])
        # F2 哨兵：observe_run_skill 建不了临时文件 → 工具错误（绝不读成 skill 的 rc=2 声明不一致）
        jc=unknown; abort=1; exit2=1; gap_tool=1
        printf 'ponygo: check-declaration.sh 未能执行（退出码=%s，工具/环境错误）\n' "$rc" >&2
        printf '  排查：TMPDIR 是否可写、磁盘是否满、%s/scripts/check-declaration.sh 是否可读；修好后重跑\n' "$skill" >&2
        ;;
      *)
        # 4 或其它：判定中止（不是「未达标」）
        jc=unknown; abort=1; exit2=1; gap_tool=1
        printf 'ponygo: check-declaration.sh 退出码=%s（不在 0/2/3 白名单内）\n' "$rc" >&2
        printf "声明层不可判定（可能：声明不合规 / 工具与环境错误）；先看上面的 stderr，再跑 'bash %s/scripts/check-declaration.sh --help' 自检\n" "$skill" >&2
        ;;
    esac
  fi

  # ob0 = 声明存在 && 非注释行无占位符 && rc ∈ {0,2,3}；ob1 = ob0 && rc == 0
  ob0=0; ob1=0; ob2=0
  if [ "$abort" = "0" ]; then
    if [ "$present" = "true" ] && [ "$ph" != "true" ]; then
      case "$rc" in 0|2|3) ob0=1 ;; esac
    fi
    if [ "$ob0" = "1" ] && [ "$rc" = "0" ]; then ob1=1; fi
  fi

  # ob1 成立才跑 audit-diff；rc=1 的 gap 需读 skill 输出关键词，故临时文件捕获后原样转发 stderr
  # 预算：独立键 diff_timeout_seconds（缺省 60，可被 PONYGO_OBS_DIFF_TIMEOUT 覆盖），**不得**复用
  # local_timeout_seconds（3s 级快命令预算）——否则大仓 audit-diff 必被 timeout 打死成假红。
  rd="-"; diff_log=""; diff_tmo=""; diff_ep=0; mounted=0
  if [ "$ob1" = "1" ]; then
    diff_tmo=$(observe_diff_timeout "$(observe_map_try diff_timeout_seconds)")
    diff_log=$(mktemp "${TMPDIR:-/tmp}/ponygo-obs-diff.XXXXXX") || diff_log=""
    # 登记到全局供 trap 兜底（CT-9）：预算从 3s 放宽到 60s 后，Ctrl-C 撞上 audit-diff 运行窗口的
    # 概率放大约 20 倍，只清 observe_run_skill 的临时文件会在 /tmp 残留 ponygo-obs-diff.XXXXXXXX。
    OBS_DIFF_TMPFILE=$diff_log
    if [ -n "$diff_log" ]; then
      observe_run_skill "$diff_tmo" \
        "$skill/scripts/audit-diff.sh" --repo "$PWD" --base "${OBSERVE_BASE:-HEAD}" 2>"$diff_log"
      rd=$?
      cat "$diff_log" >&2
      if grep -q -F '收口点' "$diff_log"; then diff_ep=1; fi
    else
      # 建不了临时文件：无法分关键词，rc=1 退化为 diff_warn
      observe_run_skill "$diff_tmo" \
        "$skill/scripts/audit-diff.sh" --repo "$PWD" --base "${OBSERVE_BASE:-HEAD}"
      rd=$?
    fi
    case "$rd" in
      0)
        # 载体发现（缺陷 D）：静态清单 + 动态发现的钩子目录。
        # 静态清单漏了 husky（core.hooksPath=.husky）——实测 job_copilot 的 .husky/pre-push 已接
        # audit-diff，却因为清单里没有 .husky 而拿不到 ob2。现在追加：
        #   ① git config core.hooksPath 指向的目录（唯一权威：git 实际会执行那里的钩子）；
        #   ② 存在 .husky/ 就纳入（husky v9 把 core.hooksPath 写成 .husky/_，钩子本体在 .husky/）。
        # 匹配一律走 observe_mount_hit（缺陷 F：排除纯注释行，堵住「只在注释里提 audit-diff」的假绿）。
        glob_on=0
        case "$-" in *f*) : ;; *) set -f; glob_on=1 ;; esac
        local carriers c hp
        carriers="$(observe_map_get mount_carriers)"
        hp="$(git config --get core.hooksPath 2>/dev/null || true)"
        [ -n "$hp" ] && carriers="$carriers $hp ${hp%/}/_"
        [ -d ".husky" ] && carriers="$carriers .husky"
        for c in $carriers; do
          case "$c" in *'*'*|*'?'*|*'['*) continue ;; esac
          if observe_mount_hit "$c"; then mounted=1; break; fi
        done
        [ "$glob_on" = "1" ] && set +f
        if [ "$mounted" = "1" ]; then jm=pass; ob2=1; else jm=fail; gap_mount=1; fi
        ;;
      1) jm=fail; if [ "$diff_ep" = "1" ]; then gap_ep=1; else gap_diff=1; fi ;;
      2) jm=fail; gap_viol=1 ;;
      # F7：rc=3 是「证据不可得」（与 check-declaration rc=3 同义），不是工具错误；exit 仍 3、current 仍 unknown
      3) jm=fail; gap_ev=1; exit3=1; dabort=1 ;;
      # CT-3/CT-8 超时专支（timeout 默认 124；--preserve-status 或子进程自行处理 SIGTERM 时为 143）：
      # 仍然 fail-closed（exit 2 + gaps 含 tool_error），但诊断必须点名「超时」与「audit-diff」，
      # 否则与检查器自身崩溃混为一谈，假红淹没真红。绝不并进 240/2xx 哨兵分支——哨兵语义是
      # 「临时文件建不了」，与「预算用尽/被杀」是两种不同故障，处置动作也不同。
      # 文案纪律（CT-8）：143 只说明「进程死于 SIGTERM」，**不等于**「预算内没跑完」（瞬时崩溃也会
      # 是 143），故不得写「N 秒内未跑完」这类断言，否则会给出「加预算」这种错误处置建议。
      124|143)
        jm=fail; gap_tool=1; exit2=1; dabort=1
        printf 'ponygo: audit-diff（变更级收口门禁）疑似超时或进程被 SIGTERM 终止：退出码=%s，预算 diff_timeout_seconds=%s 秒\n' "$rd" "$diff_tmo" >&2
        printf '  退出码 124 = 预算用尽被 timeout 杀掉；143 = 进程死于 SIGTERM（可能是超时，也可能是 skill 自身崩溃/被外部信号打断）\n' >&2
        printf '  这意味着「未判定」，不是「无违规」；ob2 按 fail-closed 处理（exit 2）\n' >&2
        printf '  处置：大仓且确为预算不足 → 抬高 data 块 diff_timeout_seconds 或 env PONYGO_OBS_DIFF_TIMEOUT=<正整数>；瞬时 143 → 先修 skill 自身，别只加预算\n' >&2
        ;;
      240|2[0-9][0-9]) jm=fail; gap_tool=1; exit2=1; dabort=1 ;;
      *) jm=fail; gap_tool=1; exit2=1; dabort=1 ;;
    esac
    if [ -n "$diff_log" ]; then rm -f "$diff_log"; fi
    OBS_DIFF_TMPFILE=""
  fi

  cur=unknown
  if [ "$ob2" = "1" ]; then cur=ob2
  elif [ "$ob1" = "1" ]; then cur=ob1
  elif [ "$ob0" = "1" ]; then cur=ob0
  fi
  # audit-diff 判定中止（rc ∉ {0,1,2}）时没有可信的当前级
  if [ "$dabort" = "1" ]; then cur=unknown; fi

  # 目标断言（--level obN 覆盖 meta 级）：只在 current ∈ {ob0,ob1,ob2} 时判 below_target。
  # F6a：below_target 是「用户显式断言的目标级没达到」这一事实，**只有显式 --level 才成立**——
  # 体检模式（目标级取自 meta.yaml）下不打 below_target，否则 gap 文案会谎称用户传了 --level。
  cr=$(observe_rank "$cur"); trk=$(observe_rank "$target")
  if [ -n "${OBSERVE_LEVEL:-}" ] && [ "$cr" -ge 0 ] && [ "$trk" -ge 0 ] && [ "$cr" -lt "$trk" ]; then gap_below=1; fi

  # gaps 顺序固定（见施工单 §8 词表）
  ids=""
  if [ "$present" != "true" ]; then ids="$ids declaration_missing"; fi
  if [ "$ph" = "true" ]; then ids="$ids placeholder_present"; fi
  if [ "$gap_incon" = "1" ]; then ids="$ids declaration_inconsistent"; fi
  if [ "$gap_ev" = "1" ]; then ids="$ids evidence_insufficient"; fi
  if [ "$gap_ep" = "1" ]; then ids="$ids enforcement_points_missing"; fi
  if [ "$gap_diff" = "1" ]; then ids="$ids diff_warn"; fi
  if [ "$gap_viol" = "1" ]; then ids="$ids enforcement_violation"; fi
  if [ "$gap_mount" = "1" ]; then ids="$ids mount_missing"; fi
  if [ "$gap_tool" = "1" ]; then ids="$ids tool_error"; fi
  if [ "$gap_below" = "1" ]; then ids="$ids below_target"; fi

  # 子组件声明巡检（缺陷 E）：observe status 会推荐「进入 front_end/ 执行 ponygo observe init」，
  # 但旧版 observe audit 只判根声明，从不巡检子组件 —— 等于推荐了一个自己无法验收的动作。
  # 现在逐份巡检已探测到的子组件声明（front_end/ web/ client/ ... 下的 docs/observability.*），
  # 并把结果作为独立缺口暴露。缺口语义与既有一致：默认只进 backlog，`--strict` 才影响退出码。
  for sub_dir in front_end frontend web client ui app; do
    [ -d "$sub_dir" ] || continue
    [ -f "$sub_dir/docs/observability.yaml" ] || [ -f "$sub_dir/docs/observability.yml" ] || continue
    ( cd "$sub_dir" && observe_run_skill "$(observe_map_get external_timeout_seconds)" \
        "$skill/scripts/check-declaration.sh" --project "$PWD" ) >/dev/null 2>&1
    sub_rcs="${sub_rcs}${sub_rcs:+ }${sub_dir}:$?"
  done
  if [ -n "$sub_rcs" ]; then
    for sub_line in $sub_rcs; do
      case "${sub_line##*:}" in
        0) : ;;
        2) sub_bad=1 ;;
        3) sub_unknown=1 ;;
        *) sub_bad=1 ;;
      esac
    done
    if [ "$sub_bad" = "1" ]; then ids="$ids subcomponent_inconsistent"; fi
    if [ "$sub_unknown" = "1" ] && [ "$sub_bad" = "0" ]; then ids="$ids subcomponent_evidence_insufficient"; fi
  fi

  # 同目录多声明（缺陷 E 剩余部分）：`docs/observability.d/*.yaml` 里每份都是独立形态声明
  # （典型：根声明 k8s-service + docs/observability.d/pipeline.yaml）。逐份跑 check-declaration，
  # 结果并入 backlog。主声明（docs/observability.yaml）仍独占 ob0/ob1/ob2 的判定权——
  # 附加声明改变的是「覆盖范围」，不是「主形态的达标线」。
  local extra_rcs="" extra_f extra_bad=0 extra_rc=0
  while IFS= read -r extra_f; do
    [ -n "$extra_f" ] || continue
    observe_run_skill "$(observe_map_get external_timeout_seconds)" \
      "$skill/scripts/check-declaration.sh" --declaration "$extra_f" >/dev/null 2>&1
    extra_rc=$?
    extra_rcs="${extra_rcs}${extra_rcs:+ }${extra_f##*/}:${extra_rc}"
  done <<EOF
$(observe_decl_extra_list)
EOF
  if [ -n "$extra_rcs" ]; then
    for sub_line in $extra_rcs; do
      case "${sub_line##*:}" in 0) : ;; *) extra_bad=1 ;; esac
    done
    if [ "$extra_bad" = "1" ]; then ids="$ids extra_declaration_inconsistent"; fi
  fi

  if [ "$abort" = "1" ]; then
    s0=SKIP; s1=SKIP; s2=SKIP
  else
    if [ "$ob0" = "1" ]; then s0=PASS; else s0=FAIL; fi
    if [ "$ob1" = "1" ]; then s1=PASS; elif [ "$ob0" = "1" ]; then s1=FAIL; else s1=SKIP; fi
    if [ "$ob2" = "1" ]; then s2=PASS; elif [ "$ob1" = "1" ]; then s2=FAIL; else s2=SKIP; fi
  fi

  # 退出码优先级：2（工具/输入错误）> 3（证据不可得）> 1（未达目标级）> 0（已达目标级）。
  # 目标级来源：显式 --level obN，否则 .meta/meta.yaml 的 level 经映射表求得。
  # 缺口列表是「距下一级的 backlog」，默认不直接决定退出码（否则目标已达仍会 exit 1，CI 无法分档推进）。
  # --strict 模式下：任一缺口均非零退出（保持最硬门禁，供全量绿门禁使用）。
  if [ "$exit2" = "1" ]; then code=2
  elif [ "$exit3" = "1" ]; then code=3
  elif [ "${OBSERVE_STRICT:-0}" = "1" ] && [ -n "$ids" ]; then code=1
  elif [ "$cr" -ge 0 ] && [ "$cr" -ge "$trk" ]; then code=0
  else code=1
  fi

  # 人读报告（--json 时整体走 stderr，stdout 只留一行 JSON）
  observe_audit_report() {
    printf '===== ponygo observe audit =====\n'
    printf '[%s] ob0 %s\n' "$s0" "$n0"
    printf '[%s] ob1 %s\n' "$s1" "$n1"
    printf '[%s] ob2 %s\n' "$s2" "$n2"
    printf '当前级: %s\n' "$cur"
    printf '目标级: %s\n' "$target"
    if [ "${OBSERVE_STRICT:-0}" = "1" ]; then
      if [ -n "${OBSERVE_LEVEL:-}" ]; then
        printf '模式: 断言 ob%s [strict]（任一缺口 exit 非零）\n' "$(observe_rank "$OBSERVE_LEVEL")"
      else
        printf '模式: 体检 [strict]（目标级取自 meta.yaml；任一缺口 exit 非零）\n'
      fi
    elif [ -n "${OBSERVE_LEVEL:-}" ]; then
      printf '模式: 断言 ob%s（判据：当前级 ≥ 目标级；缺口列表为 backlog）\n' "$(observe_rank "$OBSERVE_LEVEL")"
    else
      printf '模式: 体检（目标级取自 meta.yaml；判据：当前级 ≥ 目标级；缺口列表为 backlog）\n'
    fi
    if [ "$code" = "0" ]; then
      printf '结论: PASS（当前级 %s 已达目标级 %s，exit=0）\n' "$cur" "$target"
      if [ -n "$ids" ]; then
        printf '后续升级建议（下一级待办 / Backlog）：\n'
      fi
    else
      # 结论行必须说实话：--strict 下即使已达标也会 exit 非零（缺口强制），
      # 旧文案会打成「未达目标级」——那是假陈述，会误导排障方向。
      if [ "$cr" -ge 0 ] && [ "$cr" -ge "$trk" ]; then
        printf '结论: FAIL（当前级 %s 已达目标级 %s，但 --strict 下存在缺口故 exit=%s）\n' "$cur" "$target" "$code"
      else
        printf '结论: FAIL（当前级 %s 未达目标级 %s，exit=%s）\n' "$cur" "$target" "$code"
      fi
    fi
    if [ -n "$sub_rcs" ]; then
      printf '子组件声明巡检（逐份判定，rc=0 一致 / 2 不一致 / 3 证据不可得）：%s\n' "$sub_rcs"
    fi
    if [ -n "$extra_rcs" ]; then
      printf '附加声明巡检（docs/observability.d/，逐份判定）：%s\n' "$extra_rcs"
    fi
    for g in $ids; do
      case "$g" in
        declaration_missing) printf '  - [ ] declaration_missing: 未找到可观测性声明（查找路径：%s）；下一步：ponygo observe init --kind <k>\n' "$(observe_map_get declaration_paths)" ;;
        placeholder_present) printf '  - [ ] placeholder_present: 声明中占位符未替换；下一步：填实四维归属与落点\n' ;;
        declaration_inconsistent) printf '  - [ ] declaration_inconsistent: 声明与巡检结果不一致（check-declaration rc=2）；下一步：按上面 stderr 修正声明\n' ;;
        evidence_insufficient) printf '  - [ ] evidence_insufficient: 证据不可得（check-declaration 或 audit-diff rc=3，不是「未达标」，也不是声明本身错）；补证据后重跑\n' ;;
        enforcement_points_missing) printf '  - [ ] enforcement_points_missing: 变更门禁里没有 audit-diff 收口点；下一步：挂到 pre-commit / CI\n' ;;
        diff_warn) printf '  - [ ] diff_warn: 变更门禁（enforcement points）有非阻断告警（见上面 stderr）\n' ;;
        enforcement_violation) printf '  - [ ] enforcement_violation: 变更门禁判定不通过（见上面 stderr）\n' ;;
        mount_missing) printf '  - [ ] mount_missing: 未在挂载载体（mount_carriers）发现 audit-diff 调用\n' ;;
        tool_error) printf '  - [ ] tool_error: 工具或环境错误，本次判定不可信（见上面 stderr）\n' ;;
        below_target) printf '  - [ ] below_target: 当前级低于 --level 断言的目标级\n' ;;
        subcomponent_inconsistent) printf '  - [ ] subcomponent_inconsistent: 子组件声明与实测不一致（%s）；下一步：进入对应子目录按 stderr 修正声明\n' "${sub_rcs:-?}" ;;
        subcomponent_evidence_insufficient) printf '  - [ ] subcomponent_evidence_insufficient: 子组件证据不可得（%s）；补证据后重跑\n' "${sub_rcs:-?}" ;;
        extra_declaration_inconsistent) printf '  - [ ] extra_declaration_inconsistent: 同目录附加声明与实测不一致（%s）；下一步：按对应声明的 stderr 修正\n' "${extra_rcs:-?}" ;;
      esac
    done
    if [ -z "$ids" ]; then printf '缺口: 无\n'; fi
    printf '%s：\n' "$adv"
    printf '  - 采样策略：按流量与成本定采样率（head-based，必要时 tail 兜底），别默认全采\n'
    printf '  - gen_ai.* 成本归因：LLM/Agent 调用的 token 与成本标到 gen_ai.* 语义约定\n'
    printf '  - SLI 告警组：每个 SLI 建告警组与 burn-rate 阈值，而非单点阈值\n'
    printf '判定口径见 %s/references/declaration-rubric.md §6.6\n' "$skill"
  }

  if [ "${OBSERVE_JSON:-0}" = "1" ]; then
    observe_audit_report >&2
    gaps=""; sep=""
    for g in $ids; do gaps="$gaps$sep\"$g\""; sep=","; done
    local vj
    vj=$(observe_version_json "$ver")
    printf '{"schema":"ponygo.observe/1","command":"audit","declared_kind":"%s","current":"%s","target":"%s","skill":{"present":%s,"contract_version":"%s","compatible":%s},"judges":[{"id":"declaration_present","status":"%s"},{"id":"no_placeholder","status":"%s"},{"id":"declaration_consistent","status":"%s"},{"id":"enforcement_mounted","status":"%s"}],"gaps":[%s]}\n' \
      "$kind" "$cur" "$target" "$sp" "$vj" "$compat" "$jp" "$jph" "$jc" "$jm" "$gaps"
    exit "$code"
  fi

  observe_audit_report
  exit "$code"
}

# 本地版本兼容门：不联网、不调集群、不调 check-drift；--check 时兼容=0/不兼容=2，否则恒 0
# ---------- F10：受控探针（ponygo observe probe） ----------
# 由 ponygo 自己投递一个带 provenance 的 OTLP/HTTP span，用来证明「链路真的通」而不是「声明看起来对」。
# 三条硬约束：
#   1) 凭证只从 env 读（PONYGO_OTEL_TOKEN），**永不回显明文**；凭据仅经 `0600` 临时配置文件传给
#      curl（-K），用后即删；**不出现在 argv / 日志**；dry-run 与错误信息一律 <redacted>；
#   2) endpoint/服务名可显式给，但都不写进任何文件（本命令只读）；
#   3) 探针不是判定：成功只说明「管道可达」，判定仍由 'ponygo observe audit' 做（输出指引等待窗口）。
# 退出码：0 = 投递成功；1 = 用法/缺参；2 = 工具或网络/HTTP 非 2xx（含超时）——不复用 3（证据不足属 audit）。
# probe 的 curl 配置文件（含 Authorization 头）——token 严禁进 argv；文件级状态 + 三钩清理
PROBE_CURL_CONF=""; PROBE_ERR_FILE=""
probe_conf_cleanup() {
  if [ -n "${PROBE_CURL_CONF:-}" ]; then rm -f "${PROBE_CURL_CONF}" 2>/dev/null || true; PROBE_CURL_CONF=""; fi
  if [ -n "${PROBE_ERR_FILE:-}" ]; then rm -f "${PROBE_ERR_FILE}" 2>/dev/null || true; PROBE_ERR_FILE=""; fi
  return 0
}

observe_probe() {
  local dry="${DRY_RUN:-0}" endpoint="" tok="" svc="" envn="" tos="" decl="" url="" code="" payload="" now_ns="" tid="" sid=""
  local req_rc=0 tok_conf="" trap_exit="" trap_int="" trap_term="" old_umask="" why="" errtxt=""
  endpoint="${OBS_ENDPOINT:-}"
  [ -n "$endpoint" ] || endpoint="${PONYGO_OTEL_ENDPOINT:-}"
  tok="${PONYGO_OTEL_TOKEN:-}"
  envn="${OBS_ENV:-local}"
  # W9-B5：--timeout 只接受**正整数**（0 等于取消预算，与「有上限」的声明矛盾）；默认 10s（OPEN-D2）。
  tos="${OBS_TIMEOUT:-10}"
  case "$tos" in
    ''|*[!0-9]*) printf 'ponygo: observe probe：--timeout 只接受正整数秒（收到：%s，0 等于取消预算）\n' "$tos" >&2; return 1 ;;
  esac
  [ "$tos" -gt 0 ] 2>/dev/null || { printf 'ponygo: observe probe：--timeout 只接受正整数秒（收到：%s，0 等于取消预算）\n' "$tos" >&2; return 1; }
  # 服务名：--service > 声明的 service（W9-B4：两者皆缺 → 用法错 exit 1，不再静默兜底 unknown_service）
  svc="${OBS_SERVICE:-}"
  if [ -z "$svc" ]; then
    decl=$(observe_decl_path)
    if [ -n "$decl" ] && [ -f "$decl" ]; then
      svc=$(sed -n 's/^service:[[:space:]]*//p' "$decl" 2>/dev/null | head -n1 | tr -d '\r' | sed 's/[[:space:]]*$//')
    fi
  fi
  # W10-2：纯空白不算给了 service——trim 后再判空（与「缺 service」同一文案）
  case "$svc" in
    *[![:space:]]*) : ;;
    *) svc="" ;;
  esac
  if [ -z "$svc" ]; then
    printf 'ponygo: observe probe：缺 service——用 --service <name> 指定，或先跑 ponygo observe init 声明（--kind/--service）\n' >&2
    return 1
  fi
  if [ -z "$endpoint" ]; then
    printf 'ponygo: observe probe：缺 endpoint——用 --endpoint <url> 或 env PONYGO_OTEL_ENDPOINT\n' >&2
    return 1
  fi
  # W9-A1：endpoint 形状校验（用法错 → exit 1，不是网络错 2）
  case "$endpoint" in
    http://?*|https://?*) : ;;
    *) printf 'ponygo: observe probe：--endpoint 必须以 http:// 或 https:// 开头（收到：%s）\n' "$endpoint" >&2; return 1 ;;
  esac
  if [ -z "$tok" ]; then
    printf 'ponygo: observe probe：缺 token——只从 env PONYGO_OTEL_TOKEN 读取（不回显明文）\n' >&2
    return 1
  fi
  # W10-1：token 必须是**单行可打印**——含 CR/LF/NUL/其它控制字符时，`header = "…"` 会被截断、
  # 甚至折行注入下一条 curl 配置指令（实测服务端只会收到 "Bearer ab"）。直接判用法错，
  # 绝不把这类 token 写进配置文件，也不发起任何请求。
  case "$tok" in
    *[[:cntrl:]]*)
      printf 'ponygo: observe probe：token 含非法控制字符（换行/回车/制表符或其它不可打印字节）——只接受单行可打印 token（未写入文件、未发送请求）\n' >&2
      return 1 ;;
  esac
  url="${endpoint%/}/v1/traces"
  # OTLP/HTTP JSON：resource attrs 必须自证来源（ponygo.probe / version），span 名固定 ponygo.probe。
  # W9-B7：进入 JSON 的字符串一律 json_escape（`"`、`\`、控制字符严格转义，非 ASCII 原样保留）。
  now_ns=$(date +%s 2>/dev/null || echo 0)000000000
  tid=$(od -An -N16 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n'); [ -n "$tid" ] || tid="00000000000000000000000000000000"
  sid=$(od -An -N8 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n');  [ -n "$sid" ] || sid="0000000000000000"
  payload=$(printf '{"resourceSpans":[{"resource":{"attributes":[{"key":"service.name","value":{"stringValue":"%s"}},{"key":"deployment.environment","value":{"stringValue":"%s"}},{"key":"ponygo.probe","value":{"boolValue":true}},{"key":"ponygo.probe.version","value":{"intValue":"1"}}]},"scopeSpans":[{"scope":{"name":"ponygo.probe"},"spans":[{"traceId":"%s","spanId":"%s","name":"ponygo.probe","kind":1,"startTimeUnixNano":"%s","endTimeUnixNano":"%s","status":{"code":1}}]}]}]}' \
    "$(json_escape "$svc")" "$(json_escape "$envn")" "$tid" "$sid" "$now_ns" "$now_ns")
  if [ "$dry" = "1" ]; then
    info "[dry-run] 目标 endpoint：$url（AUTHORIZATION: Bearer <redacted>）"
    info "[dry-run] service.name=$svc deployment.environment=$envn ponygo.probe=true ponygo.probe.version=1 span=ponygo.probe"
    info "[dry-run] 未发送任何请求（零网络，超时预算 ${tos}s）——去掉 --dry-run 才投递"
    info "探针之后：等待 10 秒后执行 ponygo observe audit（判定仍由 audit 做）"
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1; then
    printf 'ponygo: observe probe：本环境无 curl，无法投递 OTLP/HTTP（工具缺失，未发送任何请求）\n' >&2
    return 2
  fi
  # W9-B6：token 严禁出现在 argv（/proc/<pid>/cmdline 对同用户可读）——写 600 权限的 curl 配置文件、
  # 用 `curl -K <file>` 读入 `header = "Authorization: Bearer …"`；文件用 mktemp 生成，EXIT/INT/TERM 三钩清理。
  # （若某平台 curl 不支持 -K 内 header 行，等价手段是 `--header @file`；此处按 -K 实现并显式声明。）
  trap_exit=$(trap -p EXIT); trap_int=$(trap -p INT); trap_term=$(trap -p TERM)
  trap 'probe_conf_cleanup' EXIT
  trap 'probe_conf_cleanup; observe_tmp_cleanup; trap - EXIT INT TERM; exit 130' INT
  trap 'probe_conf_cleanup; observe_tmp_cleanup; trap - EXIT INT TERM; exit 143' TERM
  old_umask=$(umask); umask 077
  PROBE_CURL_CONF=$(mktemp "${TMPDIR:-/tmp}/.ponygo-probe.XXXXXX" 2>/dev/null) || PROBE_CURL_CONF=""
  umask "$old_umask"
  if [ -z "$PROBE_CURL_CONF" ]; then
    printf 'ponygo: observe probe：无法创建 curl 配置文件（凭证不得进 argv，故不降级发送）\n' >&2
    probe_conf_cleanup
    if [ -n "$trap_exit" ]; then eval "$trap_exit"; else trap - EXIT; fi
    if [ -n "$trap_int" ]; then eval "$trap_int"; else trap - INT; fi
    if [ -n "$trap_term" ]; then eval "$trap_term"; else trap - TERM; fi
    return 2
  fi
  chmod 600 "$PROBE_CURL_CONF" 2>/dev/null || true
  # 配置文件只接受**单行** token（上面已拒绝含控制字符的 token）；此处只转义 `\` 与 `"`。
  tok_conf="${tok//\\/\\\\}"; tok_conf="${tok_conf//\"/\\\"}"
  {
    printf 'header = "Content-Type: application/json"\n'
    printf 'header = "Authorization: Bearer %s"\n' "$tok_conf"
  } > "$PROBE_CURL_CONF"
  # W9-9：curl 的 stderr 不能吞——连接被拒/超时/TLS 失败都要给一行可读诊断（仍 exit 2）；
  # 诊断文本先脱敏（token 字面 → <redacted>），且 URL 不含凭据（token 只在 -K 配置文件里）。
  PROBE_ERR_FILE=$(mktemp "${TMPDIR:-/tmp}/.ponygo-probe-err.XXXXXX" 2>/dev/null) || PROBE_ERR_FILE=""
  code=$(printf '%s' "$payload" | curl -sS -K "$PROBE_CURL_CONF" -o /dev/null -w '%{http_code}' \
    --max-time "$tos" -X POST --data-binary @- "$url" 2>"${PROBE_ERR_FILE:-/dev/null}")
  req_rc=$?
  errtxt=$(head -n 2 "${PROBE_ERR_FILE:-/dev/null}" 2>/dev/null | tr '\n' ' ' | sed 's/[[:space:]]*$//')
  # 脱敏（防御纵深）：curl 的诊断不回显 header 值，这里只对**足够长**的 token 做逐字替换——
  # 过短的 token（如 1-2 字符）会把诊断文本打成马赛克，反而毁掉可读性。
  if [ "${#tok}" -ge 8 ]; then errtxt=${errtxt//"$tok"/<redacted>}; fi
  probe_conf_cleanup
  if [ -n "$trap_exit" ]; then eval "$trap_exit"; else trap - EXIT; fi
  if [ -n "$trap_int" ]; then eval "$trap_int"; else trap - INT; fi
  if [ -n "$trap_term" ]; then eval "$trap_term"; else trap - TERM; fi
  if [ "$req_rc" -ne 0 ] || [ -z "$code" ] || [ "$code" = "000" ]; then
    case "$req_rc" in
      0)  why="接收端无 HTTP 应答" ;;
      6)  why="DNS 解析失败" ;;
      7)  why="连接被拒或不可达" ;;
      28) why="超时（--max-time ${tos}s 用尽）" ;;
      35|51|53|54|58|59|60|64|66|77|80|83|90|91)
          why="TLS/证书校验失败（curl=$req_rc）" ;;
      52) why="接收端空响应" ;;
      55) why="发送失败（连接被对端重置）" ;;
      56) why="接收数据失败（连接被重置）" ;;
      *)  why="curl 退出码 $req_rc" ;;
    esac
    printf 'ponygo: observe probe：投递失败（%s）→ %s%s\n' "$why" "$url" \
      "${errtxt:+（$errtxt）}" >&2
    printf 'ponygo: 排查：① endpoint 是否可达/端口是否正确 ② 是否需要出网代理 ③ 加大 --timeout（当前 %ss）；凭证始终 <redacted>\n' "$tos" >&2
    return 2
  fi
  case "$code" in
    2[0-9][0-9]) : ;;
    *) printf 'ponygo: observe probe：OTLP 接收端返回 HTTP %s（非 2xx = 投递失败）→ %s（凭证 <redacted>）\n' "$code" "$url" >&2
       return 2 ;;
  esac
  info "已投递探针 span：service.name=$svc deployment.environment=$envn span=ponygo.probe → HTTP $code"
  info "等待 10 秒后执行 ponygo observe audit（判定仍由 audit 做；探针只证明管道可达）"
  return 0
}


observe_upgrade() {
  local d ver min compat
  observe_require_keys
  observe_skill_require
  d=$(observe_skill_dir_soft)
  ver=$(observe_skill_version "$d")
  min=$(observe_map_get contract_version_min)
  compat=no
  if [ -n "$ver" ] && observe_version_ge "$ver" "$min"; then compat=yes; fi

  echo "===== ponygo observe upgrade ====="
  printf 'skill: %s\n' "$d"
  printf 'contract_version: %s\n' "${ver:-unknown}"
  printf '要求: >= %s\n' "$min"
  if [ "$compat" = "yes" ]; then printf '结论: 兼容\n'; else printf '结论: 不兼容（需升级 skill）\n'; fi

  if [ "${UPGRADE_CHECK:-0}" = "1" ] && [ "$compat" != "yes" ]; then
    printf 'ponygo: skill 契约版本不满足：%s（要求 >= %s）；升级 skill 后重试\n' "${ver:-unknown}" "$min" >&2
    exit 2
  fi
  exit 0
}

# observe 段帮助：usage() 与 'ponygo observe --help' 共用同一份文案（单一真源，防双源漂移）
usage_observe() {
  cat <<'EOF'
observe —— 可观测性治理维度（判定 ob0/ob1/ob2；ob3 仅为目标画像，不参与判定）
  ponygo observe status                           静态报告（不判定）：声明在场/占位残留/skill 在场与版本；只读，exit 0
  ponygo observe init   --kind <k> [--service <s>] [--dims a,b] [--anchor-<dim> <path>]
                        [--reason-<dim> <text>] [--force] [--dry-run]
                                                  落地四维归属声明（唯一写命令；已存在声明需 --force）
  ponygo observe audit  [--level ob0|ob1|ob2] [--base <rev>] [--strict] [--json]
                                                  判定是否达到目标级（缺口仅作 backlog；--strict 时任一缺口非零）
  ponygo observe upgrade [--check]                与技能契约的版本兼容门（CI 用 --check）
  ponygo observe probe [--dry-run] [--endpoint <url>] [--service <s>] [--env <e>] [--timeout <s>]
                                                  受控探针：投递带 provenance 的 OTLP span（凭证只读 env
                                                  PONYGO_OTEL_TOKEN，永不回显；--dry-run 零网络）
  ponygo observe --help | -h                      本段帮助

observe 选项（仅 observe 接受，其余命令拒绝）：
  --level ob0|ob1|ob2  判定目标档（ob3 是成本与 SLO 的目标画像，不参与判定，显式拒绝）
  --strict             严格模式：存在任一缺口均非零退出（audit 专用）
  --json               固定词表 JSON 输出（仅 observe status|audit；顶层 audit/status 同样接受；供 CI 解析）
  --skill-dir <dir>    skill 安装目录（等价 env PONYGO_SKILL_DIR）
  --mapping <file>     覆盖嵌入映射数据块（等价 env PONYGO_OBSERVE_MAPPING）

示例：
  # 1. 前端 SPA 项目（接 tracing 与 issues，免除 metrics 与 logs）
  ponygo observe init --kind frontend --dims tracing,issues \
    --anchor-tracing src/api/client.ts --anchor-issues src/main.ts \
    --reason-metrics "前端静态页面无常驻端口" --reason-logs "不走容器日志采集"

  # 2. 桌面端全栈应用（Tauri）
  ponygo observe init --kind desktop --dims tracing,issues \
    --anchor-tracing crates/core/src/otel.rs --anchor-issues crates/core/src/sentry.rs

  # 3. 门禁达标自检与 CI 阻断
  ponygo observe audit --level ob1                  # 体检：缺口=backlog，已达目标级即 exit 0
  ponygo observe audit --level ob1 --strict --json  # CI：任一缺口（含子组件/附加声明不一致）即 exit 1

阻断语义（唯一的两个维度，按需组合，无第三个 scope 维度）：
  默认      → 缺口只进 backlog，退出码只由「当前级 ≥ 目标级」决定
  --strict  → 任一缺口即非零；这是「全仓一票否决」的开关（子组件/附加声明的不一致也走这条）

退出码白话：0=已达目标级/兼容；1=未达目标级或用法错；2=工具或输入错误（不是"未达标"）；3=证据不足。

已知局限：ob1 只判「声明与巡检一致」；四维全 false 的声明同样 PASS（识别谎言是非机械项，见 revisions/accepted/2026-10-25-observe-dimension.md K4；revisions/ 轨道已冻结，仅作历史只读）。
已知局限：ob2 的挂载证据是形状判据（grep 载体，**已排除纯注释行**；仍不解析 AST，也不验证钩子是否真被执行），真执行证据是 audit-diff 本身（K7）。
已知局限：kind 是单值。同目录多形态靠附加声明 docs/observability.d/*.yaml（主声明 docs/observability.yaml 定 ob 级；附加声明只扩覆盖，逐份巡检后不一致进 backlog，--strict 才影响退出码）；多组件仓仍按项目根拆目录，audit 会逐份巡检子组件声明（front_end/ web/ client/ …）并列出各自 rc。
EOF
}

# ---------- 帮助 ----------
# upgrade 的独立用法段（D4：位置子命令 apply 的写路径语义与边界）。
usage_upgrade() {
  cat <<'EOF'
ponygo upgrade —— 骨架漂移报告 / 宇宙内文件刷新

用法：
  ponygo upgrade              漂移报告（只读；宇宙 = UPGRADE_UNIVERSE 十七文件；默认 exit 0）
  ponygo upgrade --check      同报告，但存在漂移/缺口 → exit 非零（供 CI；与 --dry-run 互斥）
  ponygo upgrade apply        把宇宙内十七文件刷新为内嵌模板（写路径；仅内容不同才写）
  ponygo upgrade adopt [--expires YYYY-MM-DD] [--dry-run] [--json]
                              冻结存量 ADR 违例进 .meta/notes-baseline.json（U6 基线棘轮；写路径）

adopt 的边界（U6）：
  - **没有** --allow-growth：能写基线的唯一途径就是显式跑本模式，每次运行必须打印
    「存量 N（较上次 +M/-K）」——增长不靠开关批准，靠人看见；
  - 到期日缺省 = 生成日 + 90 天，硬上限 365 天（防"永久冻结所有债"）；到期后基线失效、
    全部违例重回生效，必须重跑本模式才留下"我又确认了一次"的 git 证据；
  - 与 --check 互斥（写路径 vs 只读报告）；--dry-run 预览零落盘；--json 单行 JSON（供 CI）；
  - 违例判据不在本命令里复刻：来源是 `.agents/skills/write-adr/verify-note.sh --json`。

apply 的边界（诚实条款）：
  - 只处理 UPGRADE_UNIVERSE 十七文件；宇宙外文件（根 README / meta.yaml / 已填 constitution /
    根 AGENTS.md / CLAUDE.md / classes.local / docs-tier 激活版等）无模板基线，一概不动；
  - docs-tier「已激活实例」（.meta/docs-tier/README.md 含「## 已激活文档家清单」）跳过该文件——
    与 --check 同口径：激活必改写它，覆盖即抹掉实例申报；
  - 写入走原子替换（同目录临时文件 + mv），权限位取模板（A1/A2/A4 = 755）；
  - 幂等：第二次 apply 报「零变更」；无参 upgrade 与 --check 的语义一字不变。

漂移分类与植入基线（U8）：
  - 每条 `drift: <path>` 行尾追加分类：`[in-sync|stale|modified|unknown]`（前缀逐字节不变；
    缺口行 / 内部不一致行 / 可选资产缺口行**不加**分类——缺失不是漂移）；
    · stale     = 实例仍是**植入时字节**，模板已前进 → 可安全 `upgrade apply`；
    · modified  = 实例侧被改过 → 不得静默覆盖，人工比对（本批不自动二选一）；
    · unknown   = 无 seed 或无该条目 → 无法判定植入时字节；
  - 基线真源 = `.meta/.ponygo-seed`（机器写入、**禁止手填**；`init` 首次写，已存在则跳过）；
  - **刷新路径唯一** = `ponygo upgrade apply`（成功后重签 seed，无刷新旗标；`init --repair-skeleton`
    不写不改 seed——补缺失 ≠ 改 provenance）；
  - 分类与 seed 缺失/损坏**都不改退出码**（provenance 是证据，不是门）：--check 仍是
    「有漂移或有缺口 → 1，否则 0」。
EOF
}

usage() {
  cat <<'EOF'
ponygo —— 项目工程化治理元框架命令行（单文件、零依赖）

用法：
  ponygo init     [--dry-run] [--repair-skeleton]  建立/注入 .agents/ + .meta/ 治理骨架（自判新/旧项目；既有 .meta 下按 UPGRADE_UNIVERSE 只补缺失骨架文件；无 .meta/.ponygo-seed 时写入植入基线——已存在不覆盖）
  ponygo audit    [--level S|M] [--run-specs] [--json]  自适应体检：打分 + 缺口 + 最小改进动作（判据不符 exit 1）
  ponygo status   [--json]               查看成熟度级与骨架完整度（骨架缺口或声明级判据不符 exit 1）
  ponygo upgrade  [--check] [apply|adopt]  骨架漂移报告（宇宙=UPGRADE_UNIVERSE 十七文件；默认 exit 0；--check 漂移非零供 CI；apply 刷新为内嵌模板；adopt 冻结存量 ADR 违例基线——U6 位置模式，写 .meta/notes-baseline.json、到期 ≤365 天，详见 'ponygo upgrade adopt' 段）
  ponygo sync                            把 constitution 投影到 AGENTS.md / CLAUDE.md（模板态投影初始引导）
  ponygo retire   --level <N|off>        退级 / 整体退场（停止线执行器）
  ponygo observe  status|init|audit|upgrade|probe  可观测性治理维度（ob0/ob1/ob2 判定；详见 'ponygo observe --help'）
  ponygo ui       status|init|audit|upgrade|retire  UI/UX 质量治理维度（ui0/ui1/ui2 判定；详见 'ponygo ui --help'）

选项：
  --dry-run   只打印将执行的动作，不落盘（唯一预览手段）
  --level S|M 强制指定审计深度档（默认按项目特征自适应）
  --run-specs 执行 gates/ 下 *.spec.sh 负样本自检（opt-in；默认不执行仓库脚本）
  --json      固定词表单行 JSON（接受面：audit / status / observe status|audit / upgrade adopt；其余命令拒绝）
              人类报告改走 stderr，stdout 只留一行 JSON；exit 字段 == 真实退出码
  --expires YYYY-MM-DD  'ponygo upgrade adopt' 专用：存量基线到期日（缺省 = 生成日 + 90 天；上限 365 天）
  --repair-skeleton  ponygo init 专用：按 UPGRADE_UNIVERSE 十七文件只补缺失骨架文件
              （绝不覆盖既有文件；配 --dry-run 只打印计划、零落盘；**不写/不改植入基线 seed**）
  --check     ponygo upgrade 专用：存在漂移 → exit 非零（供 CI；与 --dry-run 互斥）

确认语义：所有命令**无交互确认**（init / sync / retire 收到即执行，无需也无法确认）；
          预览与试跑只用 `--dry-run`（零落盘）；`--yes` 已彻底移除，传入即为未知选项。
EOF
  usage_observe
  usage_ui
}

# ---------- 入口 ----------
DRY_RUN=0; LEVEL=""; CMD=""; RETIRE_LEVEL=""; RUN_SPECS=0; UPGRADE_CHECK=0; REPAIR_SKELETON=0
# W0/U6：'upgrade adopt' 的 --expires（参数型输入，旗标预算内；U6 不新增行为开关，见契约 §8.2）
ADOPT_EXPIRES=""
# D4：upgrade 的位置子命令（零新旗标——flag-budget ADR 约束）。空 = 只读报告（既有语义）。
UPGRADE_SUB=""
# observe 独立变量族：OBSERVE_SUB 承载子命令（与顶层 CMD 分离，防 'observe audit' 被
# 'audit)' 分支二次覆盖），OBSERVE_LEVEL 只收 ob0|ob1|ob2（不复用 LEVEL 的 S|M 值域）。
OBSERVE_SUB=""; OBSERVE_LEVEL=""; OBSERVE_JSON=0; OBSERVE_SKILL_DIR=""; OBSERVE_MAPPING_FILE=""; OBSERVE_STRICT=0
UI_SUB=""; UI_LEVEL=""; UI_MODE=""; UI_UPDATE_BASELINE=0
# observe init/audit 旗标族（值型：--kind/--service/--dims/--anchor-<dim>/--reason-<dim>/--base）
OBS_KIND=""; OBS_SERVICE=""; OBS_DIMS=""; OBS_FORCE=0; OBSERVE_BASE=""
# F10 observe probe 旗标族（endpoint 只进内存，不落盘；token 只从 env 读）
OBS_ENDPOINT=""; OBS_ENV=""; OBS_TIMEOUT=""
OBS_ANCHOR_METRICS=""; OBS_ANCHOR_TRACING=""; OBS_ANCHOR_LOGS=""; OBS_ANCHOR_ISSUES=""
OBS_REASON_METRICS=""; OBS_REASON_TRACING=""; OBS_REASON_LOGS=""; OBS_REASON_ISSUES=""
# 惰性求值的探测缓存（映射数据块校验 / `timeout` 语义探针 + 一次性 WARN 旗标）
OBS_MAP_VERIFIED=0; OBS_TIMEOUT_OK=""; OBS_TIMEOUT_WARNED=0
# observe 外部命令临时文件（F3）：路径登记到全局，EXIT 兜底 rm，防信号打断执行中的 skill 时残留。
# INT/TERM 单独处理：清理后按默认信号语义退出（若只 rm 不退出，Ctrl-C/TERM 会被吞掉、进程继续跑）。
# CT-9：需同时覆盖两个临时文件——observe_run_skill 的输出捕获与 audit-diff 的 stderr 捕获；
# 原实现的 trap 只删单个路径，预算放宽到 60s 后 audit-diff 运行窗口变长，残留概率显著上升。
OBS_TMPFILE=""; OBS_DIFF_TMPFILE=""
# W3-5：spec 执行的输出捕获临时文件也进同一个收口（异常/信号退出时不得残留）
SPEC_TMPFILE=""
observe_tmp_cleanup() {
  local f
  for f in "${OBS_TMPFILE:-}" "${OBS_DIFF_TMPFILE:-}" "${SPEC_TMPFILE:-}"; do
    [ -n "$f" ] && rm -f "$f" 2>/dev/null
  done
  return 0
}
trap 'observe_tmp_cleanup' EXIT
trap 'observe_tmp_cleanup; trap - EXIT INT TERM; exit 130' INT
trap 'observe_tmp_cleanup; trap - EXIT INT TERM; exit 143' TERM
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --run-specs) RUN_SPECS=1 ;;
    --repair-skeleton) REPAIR_SKELETON=1 ;;
    --check) UPGRADE_CHECK=1 ;;
    --strict) OBSERVE_STRICT=1 ;;
    --json) OBSERVE_JSON=1 ;;
    --force) OBS_FORCE=1 ;;
    --mode) [ $# -ge 2 ] || die "--mode 需要取值（greenfield|brownfield）"; shift; UI_MODE="$1" ;;
    --update-baseline) UI_UPDATE_BASELINE=1 ;;
    --skill-dir) [ $# -ge 2 ] || die "--skill-dir 需要目录取值（如 --skill-dir .agents/skills/observability-onboarding）"; shift; OBSERVE_SKILL_DIR="$1" ;;
    --mapping) [ $# -ge 2 ] || die "--mapping 需要文件取值（如 --mapping ./observe-mapping.txt）"; shift; OBSERVE_MAPPING_FILE="$1" ;;
    --base) [ $# -ge 2 ] || die "--base 需要取值（如 --base origin/main）"; shift; OBSERVE_BASE="$1" ;;
    --kind) [ $# -ge 2 ] || die "--kind 需要取值（如 --kind desktop；枚举见映射 kind_enum）"; shift; OBS_KIND="$1" ;;
    --service) [ $# -ge 2 ] || die "--service 需要取值（如 --service checkout-api）"; shift; OBS_SERVICE="$1" ;;
    --dims) [ $# -ge 2 ] || die "--dims 需要取值（如 --dims metrics,tracing）"; shift; OBS_DIMS="$1" ;;
    --endpoint) [ $# -ge 2 ] || die "--endpoint 需要取值（如 --endpoint http://127.0.0.1:4318）"; shift; OBS_ENDPOINT="$1" ;;
    --env) [ $# -ge 2 ] || die "--env 需要取值（如 --env staging；缺省 local）"; shift; OBS_ENV="$1" ;;
    --timeout) [ $# -ge 2 ] || die "--timeout 需要正整数秒（如 --timeout 5）"; shift; OBS_TIMEOUT="$1" ;;
    --anchor-metrics) [ $# -ge 2 ] || die "--anchor-metrics 需要取值（如 --anchor-metrics src/metrics.ts）"; shift; OBS_ANCHOR_METRICS="$1" ;;
    --anchor-tracing) [ $# -ge 2 ] || die "--anchor-tracing 需要取值（如 --anchor-tracing src/tracing.ts）"; shift; OBS_ANCHOR_TRACING="$1" ;;
    --anchor-logs) [ $# -ge 2 ] || die "--anchor-logs 需要取值（如 --anchor-logs src/log.ts）"; shift; OBS_ANCHOR_LOGS="$1" ;;
    --anchor-issues) [ $# -ge 2 ] || die "--anchor-issues 需要取值（如 --anchor-issues src/sentry.ts）"; shift; OBS_ANCHOR_ISSUES="$1" ;;
    --reason-metrics) [ $# -ge 2 ] || die "--reason-metrics 需要取值（结构性理由，不是排期理由）"; shift; OBS_REASON_METRICS="$1" ;;
    --reason-tracing) [ $# -ge 2 ] || die "--reason-tracing 需要取值（结构性理由，不是排期理由）"; shift; OBS_REASON_TRACING="$1" ;;
    --reason-logs) [ $# -ge 2 ] || die "--reason-logs 需要取值（结构性理由，不是排期理由）"; shift; OBS_REASON_LOGS="$1" ;;
    --reason-issues) [ $# -ge 2 ] || die "--reason-issues 需要取值（结构性理由，不是排期理由）"; shift; OBS_REASON_ISSUES="$1" ;;
    --level) [ $# -ge 2 ] || die "--level 需要取值（如 --level S / --level off）"; shift; LEVEL="$1" ;;
    --expires) [ $# -ge 2 ] || die "--expires 需要取值（YYYY-MM-DD；'upgrade adopt' 的存量基线到期日）"; shift; ADOPT_EXPIRES="$1" ;;
    -h|--help)
      # 'ponygo observe --help' 与本段帮助同源（usage_observe 是 usage 的子集文案）
      if [ "${CMD:-}" = "observe" ]; then usage_observe; exit 0; fi
      # D4：'ponygo upgrade --help' 给 upgrade 专用段（含 apply 的写路径边界）
      if [ "${CMD:-}" = "upgrade" ]; then usage_upgrade; exit 0; fi
      if [ "${CMD:-}" = "ui" ]; then usage_ui; exit 0; fi
      usage; exit 0 ;;
    observe)
      # 不盲取下一词：子命令词交给下面的 'init|audit|status|upgrade' 分支（A1 守卫）认领，
      # 旗标仍由本循环正常解析（'observe --skill-dir /x audit' 不得被吞掉或串味）。
      # F6 顶层路由守卫：'ponygo init observe ...' 不得改跑 observe（否则 init 被顶替、还真的写盘）
      if [ -n "${CMD:-}" ] && [ "${CMD:-}" != "observe" ]; then
        die "子命令位置非法：'$CMD' 后不接受 'observe'（见 'ponygo --help'）"
      fi
      CMD=observe
      ;;
    ui)
      if [ -n "${CMD:-}" ]; then
        die "子命令位置非法：'$CMD' 后不接受 'ui'（见 'ponygo --help'）"
      fi
      CMD=ui
      ;;
    probe)
      # F10：probe 只作 observe 的子命令存在——命令面固定六条，不得新增顶层命令词
      if [ "${CMD:-}" = "observe" ]; then
        if [ -n "${OBSERVE_SUB:-}" ]; then die "observe 后不接受第二个子命令词：$1（见 'ponygo observe --help'）"; fi
        OBSERVE_SUB=probe
      else
        die "未知参数或子命令：$1（probe 是 'ponygo observe probe' 的子命令，见 'ponygo --help'）"
      fi
      ;;
    init|audit|status|upgrade|sync|retire)
      # A1 守卫：observe 已占 CMD 时，紧随的第二个子命令词不得覆盖它（'observe status init' 不得变成 init）；
      # 但 'observe --skill-dir /x audit' 这类旗标前置后出现的子命令词仍归 observe。
      if [ "${CMD:-}" = "observe" ]; then
        if [ -n "${OBSERVE_SUB:-}" ]; then
          die "observe 后不接受第二个子命令词：$1（见 'ponygo observe --help'）"
        fi
        OBSERVE_SUB="$1"
      elif [ "${CMD:-}" = "ui" ]; then
        if [ -n "${UI_SUB:-}" ]; then
          die "ui 后不接受第二个子命令词：$1（见 'ponygo ui --help'）"
        fi
        UI_SUB="$1"
      else
        CMD="$1"
      fi
      ;;
    apply)
      # D4：upgrade 的**位置子命令**（不新增旗标——flag-budget ADR）。其它命令收到 'apply' 仍是未知参数。
      if [ "${CMD:-}" = "upgrade" ]; then
        UPGRADE_SUB=apply
      else
        die "未知参数或子命令：apply（位置子命令 apply 仅适用于 'ponygo upgrade'；见 'ponygo --help'）"
      fi
      ;;
    adopt)
      # U6：`upgrade adopt` 的**位置模式**（与 apply 同款先例；命令面仍 7 词、零新增行为开关）。
      # 它是写路径（冻结存量违例进基线）：违例来源 = verify-note.sh --json，本命令只做集合运算与
      # 原子落盘；语义见契约 .dev-team/contract-w0-u6-u8.md §1.1，实现见 cmd_upgrade_adopt。
      if [ "${CMD:-}" = "upgrade" ]; then
        # 位置模式只能有一个：'upgrade apply adopt' 不得在 apply 之后悄悄变成写基线
        if [ -n "${UPGRADE_SUB:-}" ] && [ "${UPGRADE_SUB}" != "adopt" ]; then
          die "upgrade 位置模式只能有一个（已指定 ${UPGRADE_SUB}，又收到 adopt）"
        fi
        UPGRADE_SUB=adopt
      else
        die "未知参数或子命令：adopt（位置模式 adopt 仅适用于 'ponygo upgrade'；见 'ponygo --help'）"
      fi
      ;;
    *)
      # wave-5：`--yes` 已彻底移除（无兼容分支、无交互确认）——按未知选项报错并给替代指引
      if [ "$1" = "--yes" ]; then
        die "未知选项：--yes（已彻底移除，无兼容开关）：已移除交互确认——init/sync/retire 已无交互确认，直接运行 ponygo init；预览用 --dry-run"
      fi
      # observe 上下文里的裸词：不是第二个子命令词就是未知子命令，绝不落到顶层未知参数
      if [ "${CMD:-}" = "observe" ] && [ "${1#-}" = "$1" ]; then
        if [ -n "${OBSERVE_SUB:-}" ]; then
          die "observe 不接受第二个子命令词：$1（见 'ponygo observe --help'）"
        fi
        die "未知 observe 子命令：$1（用 status|init|audit|upgrade，见 'ponygo observe --help'）"
      fi
      if [ "${CMD:-}" = "ui" ] && [ "${1#-}" = "$1" ]; then
        if [ -n "${UI_SUB:-}" ]; then
          die "ui 不接受第二个子命令词：$1（见 'ponygo ui --help'）"
        fi
        printf 'ponygo: 未知 ui 子命令：%s（用 status|init|audit|upgrade|retire，见 ponygo ui --help）\n' "$1" >&2
        exit 2
      fi
      # D4：upgrade 的**未识别位置参数**（如 'upgrade bogus'）→ 直接打印 upgrade 用法并 exit 1
      # （契约要求：不能只指向 'ponygo --help'，必须把「用法」摆在面前）
      if [ "${CMD:-}" = "upgrade" ] && [ "${1#-}" = "$1" ]; then
        usage_upgrade >&2
        printf 'ponygo: 未知位置参数：%s（upgrade 只接受位置子命令 apply，或不带位置参数）\n' "$1" >&2
        exit 1
      fi
      die "未知参数或子命令：$1（见 'ponygo --help'）"
      ;;
  esac
  shift
done

# B2 归一（解析循环结束后、守卫之前）：'--level obN' 写在 observe 之前时先落进 LEVEL，
# 必须在此归一到 OBSERVE_LEVEL 再清空，否则会被后面的守卫当「非 observe 的 --level」丢掉。
if [ "${CMD:-}" = "observe" ]; then
  case "${LEVEL:-}" in
    ob0|ob1|ob2) OBSERVE_LEVEL="$LEVEL"; LEVEL="" ;;
    ob3) die "--level ob3 不可用于判定：ob3 是成本与 SLO 的目标画像，不参与判定；判定档用 ob0|ob1|ob2" ;;
    "") : ;;
    *) die "observe 侧 --level 只收 ob0|ob1|ob2（收到：${LEVEL}）" ;;
  esac
fi
# obN 值域只属 observe；非 observe 命令不得静默接收（LEVEL 的 S|M|off 值域另属 legacy 分支）
if [ "${CMD:-}" != "observe" ] && [ -n "${OBSERVE_LEVEL:-}" ]; then
  die "--level obN 仅适用于 'ponygo observe audit'"
fi
# F5 CONTRACT：--level 的判定目标档只属 'observe audit'；init/status/upgrade 收到即拒绝（不静默忽略）
if [ "${CMD:-}" = "observe" ] && [ -n "${OBSERVE_LEVEL:-}" ]; then
  case "${OBSERVE_SUB:-}" in
    audit|"") : ;;
    *) die "observe 侧 --level 只属 audit（${OBSERVE_SUB} 不接受 --level ${OBSERVE_LEVEL}）" ;;
  esac
fi

# ui 侧 --level 归一（fail-closed：--level ui3 直接返回 exit 2）
if [ "${CMD:-}" = "ui" ]; then
  case "${UI_SUB:-}" in
    audit)
      case "${LEVEL:-}" in
        ui0|ui1|ui2) UI_LEVEL="$LEVEL"; LEVEL="" ;;
        ui3)
          printf 'ponygo: --level ui3 不可用于机械判定：ui3 属于高阶审美与体验人工评审，fail-closed 返回 exit 2\n' >&2
          exit 2 ;;
        "") : ;;
        *)
          printf 'ponygo: ui audit 侧 --level 只收 ui0|ui1|ui2（收到：%s）\n' "${LEVEL}" >&2
          exit 2 ;;
      esac
      ;;
    retire)
      case "${LEVEL:-}" in
        ui0|ui1|ui2|off) UI_LEVEL="$LEVEL"; LEVEL="" ;;
        "") : ;;
        *)
          printf 'ponygo: ui retire 侧 --level 只收 ui0|ui1|ui2|off（收到：%s）\n' "${LEVEL}" >&2
          exit 2 ;;
      esac
      ;;
    *)
      if [ -n "${LEVEL:-}" ]; then
        printf 'ponygo: ui %s 不接受 --level %s（--level 仅适用于 ui audit / ui retire）\n' "${UI_SUB:-}" "${LEVEL}" >&2
        exit 2
      fi
      ;;
  esac
fi
if [ -n "${UI_MODE:-}" ] && ! { [ "${CMD:-}" = "ui" ] && [ "${UI_SUB:-}" = "init" ]; }; then
  die "--mode 仅适用于 'ponygo ui init'（greenfield|brownfield）"
fi
if [ "${UI_UPDATE_BASELINE:-0}" = "1" ] && ! { [ "${CMD:-}" = "ui" ] && [ "${UI_SUB:-}" = "audit" ] && [ "${UI_LEVEL:-}" = "ui2" ]; }; then
  printf 'ponygo: --update-baseline 仅适用于 ponygo ui audit --level ui2\n' >&2
  exit 2
fi

# --repair-skeleton 只属于 init（骨架补缺是 init 的旗标，不是新命令：命令面固定六条）；其余命令拒绝
if [ "${REPAIR_SKELETON:-0}" = "1" ] && [ "${CMD:-}" != "init" ]; then
  die "--repair-skeleton 仅适用于 'ponygo init'（按 UPGRADE_UNIVERSE 只补缺失骨架文件）"
fi
# --run-specs 只属于 audit（执行仓库脚本的 opt-in 入口）；其余命令一律拒绝，避免静默忽略
if [ "$RUN_SPECS" = "1" ] && [ "${CMD:-}" != "audit" ] \
   && ! { [ "${CMD:-}" = "ui" ] && [ "${UI_SUB:-}" = "audit" ]; }; then
  die "--run-specs 仅适用于 'ponygo audit' 或 'ponygo ui audit'（只读命令不执行仓库脚本）"
fi
# --check 只属于 upgrade 与 'observe upgrade'（漂移/版本兼容门）；其余命令一律拒绝（对齐 --run-specs 互斥守卫）
if [ "$UPGRADE_CHECK" = "1" ] && [ "${CMD:-}" != "upgrade" ] \
   && ! { [ "${CMD:-}" = "observe" ] && [ "${OBSERVE_SUB:-}" = "upgrade" ]; } \
   && ! { [ "${CMD:-}" = "ui" ] && [ "${UI_SUB:-}" = "upgrade" ]; }; then
  die "--check 仅适用于 'ponygo upgrade' / 'ponygo observe upgrade' / 'ponygo ui upgrade'"
fi
# --check 必须读真实文件：与 --dry-run 互斥（--check --dry-run → die）
if [ "$UPGRADE_CHECK" = "1" ] && [ "$DRY_RUN" = "1" ]; then
  die "--check 与 --dry-run 互斥——检查必须读真实文件，dry-run 只打印不落盘"
fi
# W0/U6：--expires 只属 'ponygo upgrade adopt'（位置模式；其余命令一律拒绝，避免静默忽略）
if [ -n "${ADOPT_EXPIRES:-}" ] && ! { [ "${CMD:-}" = "upgrade" ] && [ "${UPGRADE_SUB:-}" = "adopt" ]; }; then
  die "--expires 仅适用于 'ponygo upgrade adopt'（存量 ADR 违例基线的到期日）"
fi
# U6：adopt 是写路径（冻结基线），与 --check（只读报告）互斥；--dry-run 允许（预览零落盘）
if [ "${UPGRADE_SUB:-}" = "adopt" ] && [ "$UPGRADE_CHECK" = "1" ]; then
  usage_upgrade >&2
  printf 'ponygo: upgrade adopt 是写路径，不与 --check 组合（--check 只读漂移报告）\n' >&2
  exit 1
fi
# D4：apply 是写路径，与 --check（只读检查）/ --dry-run（预览）组合一律 usage + exit 1
if [ "${UPGRADE_SUB:-}" = "apply" ] && { [ "$UPGRADE_CHECK" = "1" ] || [ "$DRY_RUN" = "1" ]; }; then
  usage_upgrade >&2
  printf 'ponygo: apply 是写路径，不与 --check / --dry-run 组合（先跑 ponygo upgrade 看 drift 列表即可预览）\n' >&2
  exit 1
fi
# --strict 只属于 'observe audit'（严格门禁：任一缺口非零退出）；其余命令拒绝，避免静默忽略
if [ "$OBSERVE_STRICT" = "1" ] \
   && ! { [ "${CMD:-}" = "observe" ] && [ "${OBSERVE_SUB:-}" = "audit" ]; }; then
  die "--strict 仅适用于 'ponygo observe audit'（严格门禁：任一缺口均非零退出）"
fi
# --json 只属于 'audit' / 'status' 与 'observe status|audit'（固定词表 JSON 供 CI）；其余命令拒绝，避免静默忽略
if [ "$OBSERVE_JSON" = "1" ] \
   && ! { [ "${CMD:-}" = "observe" ] && { [ "${OBSERVE_SUB:-}" = "status" ] || [ "${OBSERVE_SUB:-}" = "audit" ]; }; } \
   && ! { [ "${CMD:-}" = "ui" ] && { [ "${UI_SUB:-}" = "status" ] || [ "${UI_SUB:-}" = "audit" ]; }; } \
   && ! { [ "${CMD:-}" = "audit" ] || [ "${CMD:-}" = "status" ]; } \
   && ! { [ "${CMD:-}" = "upgrade" ] && [ "${UPGRADE_SUB:-}" = "adopt" ]; }; then
  die "--json 仅适用于 'ponygo audit' / 'ponygo status' / 'ponygo observe status|audit' / 'ponygo ui status|audit' / 'ponygo upgrade adopt'（固定词表输出，供 CI 解析）"
fi
# --skill-dir / --mapping 只属于 observe（其余命令拒绝，避免静默忽略）
if [ -n "$OBSERVE_SKILL_DIR" ] && [ "${CMD:-}" != "observe" ] && [ "${CMD:-}" != "ui" ]; then
  die "--skill-dir 仅适用于 'ponygo observe' 或 'ponygo ui'（技能安装目录）"
fi
if [ -n "$OBSERVE_SKILL_DIR" ] && [ "${CMD:-}" = "ui" ] && [ "${UI_SUB:-}" = "retire" ]; then
  printf 'ponygo: ui retire 不接受 --skill-dir\n' >&2
  exit 2
fi
if [ -n "$OBSERVE_MAPPING_FILE" ] && [ "${CMD:-}" != "observe" ]; then
  die "--mapping 仅适用于 'ponygo observe'（嵌入映射数据块的覆盖文件）"
fi
# --kind/--service/--dims/--anchor-<dim>/--reason-<dim>/--force 只属 observe init（唯一写命令）；
# --base 只属 observe audit（audit-diff 比较基线）。其余命令一律拒绝，避免静默忽略。
if [ "${CMD:-}" != "observe" ]; then
  if [ -n "${OBS_KIND:-}" ]; then die "--kind 仅适用于 'ponygo observe init'（可观测性声明种类）"; fi
  if [ -n "${OBS_SERVICE:-}" ]; then
    if ! { [ "${CMD:-}" = "observe" ] && { [ "${OBSERVE_SUB:-}" = "init" ] || [ "${OBSERVE_SUB:-}" = "probe" ]; }; }; then
      die "--service 仅适用于 'ponygo observe init' 或 'ponygo observe probe'（服务名）"
    fi
  fi
  if [ -n "${OBS_DIMS:-}" ]; then die "--dims 仅适用于 'ponygo observe init'（四维适用性列表）"; fi
  if [ -n "${OBS_ANCHOR_METRICS:-}${OBS_ANCHOR_TRACING:-}${OBS_ANCHOR_LOGS:-}${OBS_ANCHOR_ISSUES:-}" ]; then
    die "--anchor-<dim> 仅适用于 'ponygo observe init'（该维唯一实现落点）"
  fi
  if [ -n "${OBS_REASON_METRICS:-}${OBS_REASON_TRACING:-}${OBS_REASON_LOGS:-}${OBS_REASON_ISSUES:-}" ]; then
    die "--reason-<dim> 仅适用于 'ponygo observe init'（不适用维的结构性理由）"
  fi
  if [ "${OBS_FORCE:-0}" = "1" ] && ! { [ "${CMD:-}" = "ui" ] && [ "${UI_SUB:-}" = "init" ]; }; then die "--force 仅适用于 'ponygo observe init' 或 'ponygo ui init'（覆盖已存在声明）"; fi
fi
# F10：probe 专用旗标（endpoint/env/timeout）——其余命令一律拒绝，避免静默忽略
if [ -n "${OBS_ENDPOINT:-}${OBS_ENV:-}${OBS_TIMEOUT:-}" ] \
   && ! { [ "${CMD:-}" = "observe" ] && [ "${OBSERVE_SUB:-}" = "probe" ]; }; then
  die "--endpoint / --env / --timeout 仅适用于 'ponygo observe probe'（受控探针）"
fi
if [ -n "${OBSERVE_BASE:-}" ] \
   && ! { [ "${CMD:-}" = "observe" ] && [ "${OBSERVE_SUB:-}" = "audit" ]; } \
   && ! { [ "${CMD:-}" = "ui" ] && [ "${UI_SUB:-}" = "audit" ]; }; then
  die "--base 仅适用于 'ponygo observe audit' 或 'ponygo ui audit'（增量扫描比较基线）"
fi

case "${CMD:-}" in
  init) cmd_init ;;
  audit) cmd_audit ;;
  status) cmd_status ;;
  upgrade)
    case "${UPGRADE_SUB:-}" in
      apply) cmd_upgrade_apply || exit 1 ;;
      adopt) cmd_upgrade_adopt ;;
      *) cmd_upgrade ;;
    esac
    ;;
  sync) do_sync ;;
  retire) cmd_retire "${LEVEL:-}" ;;
  observe)
    case "${OBSERVE_SUB:-}" in
      status) observe_status ;;
      init) observe_init ;;
      audit) observe_audit ;;
      upgrade) observe_upgrade ;;
      probe) observe_probe ;;
      *) die "未知 observe 子命令：${OBSERVE_SUB:-（缺）}（见 'ponygo observe --help'）" ;;
    esac
    ;;
  ui)
    case "${UI_SUB:-}" in
      status) ui_status ;;
      init) ui_init ;;
      audit) ui_audit ;;
      upgrade) ui_upgrade ;;
      retire) ui_retire ;;
      *) printf 'ponygo: 未知 ui 子命令：%s（见 ponygo ui --help）\n' "${UI_SUB:-（缺）}" >&2; exit 2 ;;
    esac
    ;;
  "") usage; exit 0 ;;
esac
