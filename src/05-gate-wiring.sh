# ---------- 「交付即接线」装配（plan-freeze §6.1–6.5；幂等、非破坏） ----------
# 哨兵/标记常量（§6.5 逐字形态）：marker 行与哨兵同文，供 2.4 机器识别。
# **v1 = 冻结的历史值**：只用于「双接受灰度」——合规 v1 块仍算接线（PASS + 一行升级 WARN）。
# 不再由 init 写出；任何改动都视为改历史口径（2.4 的旧实例判定会漂移）。
GATE_SENT_BEGIN='# >>> ponygo-gate: adr-verify v1 >>>'
GATE_SENT_END='# <<< ponygo-gate: adr-verify v1 <<<'
GATE_MARKER='# ponygo-gate: adr-verify v1'
# **v2 = 现行规范**（B020）：哨兵块加 fail-closed 的 else 分支——删掉 A1 自身不再等于「静默放行」。
# 为什么必须 v2：v1 块是 `if [ -f A1 ]; then bash A1 || exit 1; fi`，`rm .meta/gates/adr-verify.sh`
# 之后条件为假、整块跳过 → pre-commit 放行（实测坏 ADR 落库）。删门比改门省事，所以必须让
# 「门不在场」本身成为拒绝理由（与 A1 内部「缺 A6 → fail-closed」同族）。
GATE_SENT_BEGIN_V2='# >>> ponygo-gate: adr-verify v2 >>>'
GATE_SENT_END_V2='# <<< ponygo-gate: adr-verify v2 <<<'
GATE_MARKER_V2='# ponygo-gate: adr-verify v2'

# 规范哨兵块（F3 唯一真值）：gate_hook_bytes_ok（接线判据的字节原子）与它做「EOL 归一后逐字节」比较。
# 末行/首行哨兵标记与测试夹具（tests/run.sh append_gate_block）逐字同款。
# 任何变体（echo adr-verify.sh / || true / if false; then … fi / 注释掉调用行）都不相等 → 未接线。
GATE_BLOCK_CANONICAL='# >>> ponygo-gate: adr-verify v1 >>>
if [ -f "$(git rev-parse --show-toplevel)/.meta/gates/adr-verify.sh" ]; then
  bash "$(git rev-parse --show-toplevel)/.meta/gates/adr-verify.sh" || exit 1
fi
# <<< ponygo-gate: adr-verify v1 <<<'
GATE_BLOCK_CANONICAL_V2='# >>> ponygo-gate: adr-verify v2 >>>
if [ -f "$(git rev-parse --show-toplevel)/.meta/gates/adr-verify.sh" ]; then
  bash "$(git rev-parse --show-toplevel)/.meta/gates/adr-verify.sh" || exit 1
else
  printf '"'"'[pre-commit] 拒绝：缺失 .meta/gates/adr-verify.sh（A1 不可判定 = fail-closed）→ 跑 ponygo init 补回\n'"'"' >&2
  exit 1
fi
# <<< ponygo-gate: adr-verify v2 <<<'

# 取**首个已闭合**哨兵区间（BEGIN..其后首个 END，含两行）。锚定口径与 maturity-ladder §2.4 /
# 测试夹具一致。F17：BEGIN 重复出现时，sed 的 `/BEGIN/,/END/` 会从第一个区间结束后**再开一段**
# 直到文件尾，导致「完整规范块 + 尾随 BEGIN + 用户行」被拼成 8 行、判成「字节非规范」——
# 该文件其实是已接线的（门真的会跑）。故这里只取第一段闭合区间，遇 END 即停。
# 哨兵块**版本**判定（v2 优先）：返回 v2 / v1 / 空（无完整哨兵区间）。
# 双接受灰度的锚点：v2 = 现行规范（含 fail-closed else），v1 = 冻结历史值（只 WARN 不判红）。
gate_hook_block_version() { # <hook 文件>
  local f="$1"
  [ -f "$f" ] || return 1
  if grep -qxF "$GATE_SENT_BEGIN_V2" "$f" 2>/dev/null && grep -qxF "$GATE_SENT_END_V2" "$f" 2>/dev/null; then
    printf 'v2'; return 0
  fi
  if grep -qxF "$GATE_SENT_BEGIN" "$f" 2>/dev/null && grep -qxF "$GATE_SENT_END" "$f" 2>/dev/null; then
    printf 'v1'; return 0
  fi
  return 1
}
# <hook 文件> → 该版本对应的 BEGIN/END 哨兵（无版本时回落到 v2，用于「缺尾行」分因文案）
gate_hook_sentinels() { # <hook 文件> → "BEGIN<TAB>END"
  local ver=""
  ver=$(gate_hook_block_version "$1" 2>/dev/null || true)
  case "$ver" in
    v1) printf '%s\t%s' "$GATE_SENT_BEGIN" "$GATE_SENT_END" ;;
    *)  printf '%s\t%s' "$GATE_SENT_BEGIN_V2" "$GATE_SENT_END_V2" ;;
  esac
}
gate_hook_block() { # <hook 文件>
  local b="" e=""
  b=$(gate_hook_sentinels "$1" | cut -f1)
  e=$(gate_hook_sentinels "$1" | cut -f2)
  awk -v b="$b" -v e="$e" '
    { line = $0; sub(/\r$/, "", line) }
    done { next }
    inb { print; if (line == e) done = 1; next }
    line == b { inb = 1; print }
  ' "$1" 2>/dev/null
}

# F13「首个顶层早退行」识别的**唯一实现**（位置判决只在这里落地一次）。
# 旧判据 `^[[:space:]]*(exit|exec)[[:space:]]` 要求命令后必须有空白，于是**裸 `exit`**、
# `exit;`、`exit $?`、`[ -z "$X" ] && exit 0`（复合命令右侧）全被漏判——块被插在其后、
# 永不执行，而 2.4 仍报「已接线」（假绿）。
# 判据 = 词边界 + 命令分隔：`exit` / `exit 0` / `exit $?` / `exit;` / `… && exit 0` /
# `exec /bin/true` 均命中；`return` 只认**行首**（顶层 return 约定不缩进，函数体内的
# `return` 不构成早退，不得误判）；注释行（含行内注释）不算。
# 哨兵区间**内部**的 `|| exit 1` 属于块自身，不计入（否则块会把自己判成「在早退之后」）。
# F18：只有**顶层（嵌套深度 0）**的 exit/exec 才是早退行——`cleanup() { exit 1; }`（函数体内、
# 且函数未被调用）、`case` 分支内、`( … )` 子壳内的 exit 不结束钩子，判成早退=假红（会误杀
# 真实钩子）。函数体用 `name() {` … `}` 的 `{`/`}` 深度跟踪（`${…}` 参数展开不计），子壳用
# `(`/`)` 深度（`$(…)`/`<(…)` 不计），case 用 `case … in` … `esac` 计数。
gate_hook_early_exit_line() { # <hook 文件> → 首个顶层早退行号（无则空）
  local f="$1" av="" bv="" af="" bf=""
  [ -f "$f" ] || return 0
  bv=$(gate_hook_sentinels "$f" | cut -f1); av=$(gate_hook_sentinels "$f" | cut -f2)
  # 两个版本的哨兵区间都要跳过：v1 遗留块里的 `|| exit 1` 也算块自身，不得判成早退行。
  bf="$GATE_SENT_BEGIN"; af="$GATE_SENT_END"
  awk -v b="$bv" -v e="$av" -v b1="$bf" -v e1="$af" '
    function scandepth(s, upto,   i, c, d, pe) {
      d = 0; pe = 0
      for (i = 1; i <= upto; i++) {
        c = substr(s, i, 1)
        if (c == "{" && substr(s, i - 1, 1) == "$") { pe++; continue }
        if (c == "}" && pe > 0) { pe--; continue }
        if (pe > 0) continue
        if (c == "{") d++
        else if (c == "}" && d > 0) d--
      }
      return d
    }
    function scanparen(s, upto,   i, c, d) {
      d = 0
      for (i = 1; i <= upto; i++) {
        c = substr(s, i, 1)
        if (c == "(" && substr(s, i - 1, 1) != "$" && substr(s, i - 1, 1) != "<") d++
        else if (c == ")" && d > 0) d--
      }
      return d
    }
    {
      line = $0; sub(/\r$/, "", line)
      if (line == b || line == b1) { inb = 1; next }
      if (line == e || line == e1) { inb = 0; next }
      if (inb) next
      code = line
      if (match(code, /(^|[[:space:]])#/)) code = substr(code, 1, RSTART - 1)
      t = code; sub(/^[[:space:]]+/, "", t)
      if (t == "") next
      isdef = (t ~ /^(function[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{/) || (t ~ /^function[[:space:]]/)
      incase = (cd > 0 || t ~ /^case[[:space:]]/ || t ~ /^[^[:space:]]+\)/)
      rest = code; off = 0; hit = 0
      while (match(rest, /(^|[;&|()[:space:]])(exit|exec)([[:space:];&|)]|$)/) > 0) {
        seg = substr(rest, RSTART, RLENGTH)
        p = index(seg, "exit"); if (p == 0) p = index(seg, "exec")
        tp = off + RSTART + p - 1
        dfn = (fn || isdef) ? fd + scandepth(code, tp - 1) : 0
        dpd = pd + scanparen(code, tp - 1)
        if (dfn == 0 && dpd == 0 && !incase) { hit = 1; break }
        off = tp; rest = substr(code, off + 1)
        if (rest == "") break
      }
      if (hit) { print NR; exit }
      if (t ~ /^return([[:space:];&|]|$)/ && !(fn || isdef) && pd == 0 && !incase) { print NR; exit }
      delta = 0
      if (t ~ /^case[[:space:]]/) delta++
      if (code ~ /(^|[[:space:];])esac([[:space:];&|]|$)/) delta--
      cd += delta; if (cd < 0) cd = 0
      if (fn || isdef) {
        fd += scandepth(code, length(code))
        if (fd > 0) fn = 1; else { fd = 0; fn = 0 }
      }
      pd += scanparen(code, length(code)); if (pd < 0) pd = 0
    }
  ' "$f" 2>/dev/null | head -n1
}

# 块必须位于首个顶层早退行（exit/exec/return）**之前**（F1/F13）：末尾追加在 `exit 0` /
# 裸 `exit` / `exec 他脚本` 钩子里永不执行，而旧判据仍报「已接线」= 假绿。
gate_hook_block_before_exit() { # <hook 文件> → 0 = 位置安全
  local f="$1" bs="" es="" gb=""
  gb=$(gate_hook_sentinels "$f" | cut -f1)
  bs=$(grep -nF -m1 "$gb" "$f" 2>/dev/null | head -n1 | cut -d: -f1)
  [ -n "$bs" ] || return 1
  es=$(gate_hook_early_exit_line "$f")
  [ -n "$es" ] || return 0
  [ "$bs" -lt "$es" ]
}

# 哨兵块结构是否完整（BEGIN 与 END 两行都在）——半截块（写中断残留）不完整，须整块重建
gate_hook_block_complete() { # <hook 文件> → 0 = 某个版本的两个哨兵行都在（v1/v2 双接受）
  local f="$1"
  if grep -qxF "$GATE_SENT_BEGIN_V2" "$f" 2>/dev/null && grep -qxF "$GATE_SENT_END_V2" "$f" 2>/dev/null; then
    return 0
  fi
  grep -qxF "$GATE_SENT_BEGIN" "$f" 2>/dev/null || return 1
  grep -qxF "$GATE_SENT_END" "$f" 2>/dev/null || return 1
  return 0
}

# 已接线 = 哨兵区间逐字节等于规范块（EOL 归一，F3）。**只回答问题「字节对不对」**，
# 不回答「这段字节会不会被执行」——后者是 gate_hook_block_before_exit（F1）。
# 两者由 gate_hook_wired 合成唯一对外口径，本函数仅是它的原子谓词之一，勿单独作为接线判据。
gate_hook_bytes_ok() { # <hook 文件> → 0 = 哨兵区间逐字节等于**该版本**的规范块（v2 或 v1 冻结值）
  local f="$1" got="" ver="" canon=""
  [ -f "$f" ] || return 1
  ver=$(gate_hook_block_version "$f") || return 1
  case "$ver" in
    v2) canon="$GATE_BLOCK_CANONICAL_V2" ;;
    v1) canon="$GATE_BLOCK_CANONICAL" ;;
    *) return 1 ;;
  esac
  got=$(gate_hook_block "$f" | tr -d '\r')
  [ "$got" = "$canon" ] || return 1
  return 0
}

# 接线判据的**唯一单点**（F1 + F3 合流）：字节等于规范块（F3）∧ 块在首个顶层 exit/exec
# 之前（F1：位置在后 = 永不执行 = 假绿）。init 侧（已接线则不动 / 未接线则迁移）、
# verify_ladder 2.4、status 的接线报告**全部**只走这一个函数——否则会出现
# 「init 认为已接线、status 认为未接线」的双口径（L3-B 指出的正是这种不一致）。
gate_hook_wired() { # <hook 文件> → 0 = 已接线（字节规范 + 位置可执行）
  gate_hook_bytes_ok "$1" || return 1
  gate_hook_block_before_exit "$1" || return 1
  return 0
}

# 「有效内容」判定（W6）：去掉空白行与 # 注释行后仍无任何字符 = 空文件（不是内容）。
# 用它替代 -size 0 / -s —— `printf '\n' > x.spec.sh`、注释-only 的 spec 都能过 -s，
# 却证明不了任何拒绝语义；三处口径（2.3 形状判据 / M 档 negspec 计分 / run_gate_specs 判 FAIL）
# 必须同一套判定，否则「形状 PASS / 计分 +1 / 执行 [ok]」任一处都能被 1 字节刷绿。
file_has_content() { # <文件> → 0 = 有有效内容；非 0 = 空/仅空白/仅注释/不可读
  [ -f "$1" ] || return 1
  grep -qvE '^[[:space:]]*(#|$)' "$1" 2>/dev/null
}

# 实例门与负样本的机械配对：只按同 Stem、同语言后缀推导，不维护第二份映射表。
# 返回 0 = 全部有配对（含零实例门）；1 = 有缺口，逐行列出具体门与所缺 spec。
# ci-verify.sh 只编排其他门，不是独立判定门；框架内置门与实例门用同一算法配对，
# 但仅实例门参与 M 档计分，防止框架随骨架交付的资产白送实例成熟度分。
check_gate_spec_pairing() {
  local gate="" name="" ext="" stem="" spec="" missing=0
  while IFS= read -r -d '' gate; do
    file_has_content "$gate" || continue
    name="${gate##*/}"; ext="${name##*.}"; stem="${name%.*}"
    case "$ext" in sh|ps1) ;; *) continue ;; esac
    [ "$name" = "ci-verify.sh" ] && continue
    spec="${gate%.*}.spec.${ext}"
    if [ ! -f "$spec" ] || ! file_has_content "$spec"; then
      printf '  - %s 缺负样本 spec %s（同 Stem、同 .%s 后缀；空 spec 不计）\n' "$gate" "$spec" "$ext"
      missing=1
    fi
  done < <(find "$META_DIR/gates" -maxdepth 1 -type f \
      \( -name '*.sh' -o -name '*.ps1' \) ! -name '*.spec.*' -print0 2>/dev/null | sort -z)
  return "$missing"
}

# ---------- 2.3 拒绝断言的证据判据（P1-9 / 2026-11-11；单一实现） ----------
# 为什么加固：旧的 `grep -E '(^|[^[:alnum:]_])(exit|return)[[:space:]]+[1-9]' <spec>` 会被**文本**
# 骗过——`# 违规必须 exit 1` 这样的注释、或 `echo "违规必须 exit 1"` 这样的字符串，都能让一个只
# `exit 0` 的空壳 spec 冒充「证明门会拒绝非法样本」。零断言的 pass 比不写 spec 更坏：它把
# 「没人验证」伪装成「已验证」（零断言 = 零证据）。
# 判据：先剔除**注释与字符串**（整行注释 / 行内 `#` 起的注释 / 单双引号内全部内容——echo/printf 的
# 参数因此一律不算证据），再要求非零退出落在真实控制流位置：
#   (^|[;&|]|then|else)[[:space:]]*(exit|return)[[:space:]]+[1-9]
# 落地取舍（契约 §P1-9 的语义而非字面）：**不**整行剔除「含 echo/printf 的行」。冻结夹具的标准形态
# `if bash <gate> --bad; then echo "未拒绝"; exit 1; fi` 正是「含 echo 的行 + 真实断言」，整行剔除
# 会把它误杀成 FAIL（verify-p0 E/F、verify-p1 add_gate、tests/run.sh add_instance_gate 都这个形态）；
# 剔除**字符串**同样让「echo 里写 exit 1」不算证据，且不误伤真实断言。
spec_reject_assertion() { # <spec 文件> → 0 = 含真实的拒绝断言（非注释/非字符串）
  local f="$1" code=""
  [ -f "$f" ] || return 1
  file_has_content "$f" || return 1
  code=$(awk '
    { line = $0; sub(/\r$/, "", line) }
    line ~ /^[[:space:]]*#/ { next }           # 整行注释：不是代码
    {
      out = ""; i = 1; sq = 0; dq = 0; n = length(line); prev = ""
      while (i <= n) {
        c = substr(line, i, 1)
        if (sq) { if (c == "\047") { sq = 0 }; i++; continue }
        if (dq) { if (c == "\"") { dq = 0 }; i++; continue }
        if (c == "\047") { sq = 1; i++; continue }
        if (c == "\"") { dq = 1; i++; continue }
        # 行内注释起点：`#` 出现在行首或空白/命令分隔之后（`${a#b}` 这类参数展开不算注释）
        if (c == "#" && (prev == "" || prev == " " || prev == "\t" || prev == ";" || prev == "&" || prev == "|")) { break }
        out = out c; prev = c; i++
      }
      print out
    }
  ' "$f" 2>/dev/null)
  printf '%s\n' "$code" | grep -qE '(^|[;&|]|then|else)[[:space:]]*(exit|return)[[:space:]]+[1-9]'
}

# 2.3 的**扫描面**：只查「与门配对」的 spec（同 Stem、同语言后缀；含框架门自带的 spec）。
# 为什么收窄：纯正向 smoke spec（只 `exit 0`、没有对应门）不是负样本证据，也不是欠账——把它算进
# 「缺拒绝断言」等于逼人给冒烟脚本写假的拒绝断言（假门禁）。无对应门的 spec 不在本清单里。
paired_spec_files() { # 逐个打印与门配对的 spec 路径（maxdepth 1，与 check_gate_spec_pairing 同口径）
  local gate="" name="" ext="" spec=""
  while IFS= read -r -d '' gate; do
    file_has_content "$gate" || continue
    name="${gate##*/}"; ext="${name##*.}"
    case "$ext" in sh|ps1) ;; *) continue ;; esac
    spec="${gate%.*}.spec.${ext}"
    [ -f "$spec" ] && printf '%s\n' "$spec"
  done < <(find "$META_DIR/gates" -maxdepth 1 -type f \
      \( -name '*.sh' -o -name '*.ps1' \) ! -name '*.spec.*' -print0 2>/dev/null | sort -z)
  return 0
}

# 文件权限（八进制；GNU/BSD stat 双兼容）
file_mode() { # <文件> → 如 755
  if stat -c %a "$1" >/dev/null 2>&1; then stat -c %a "$1"; else stat -f %Lp "$1" 2>/dev/null; fi
}

# F4 写失败必须响亮：装配期写入失败一律登记到本清单，由 cmd_init 汇总成
# 「[WARN] + 失败清单 + 可执行补救」并**返回非零**。绝不允许把 mv/mktemp 的
# `Permission denied` 裸泄漏成一行噪声后 rc=0（那等于「装配没做成但机器说成功」）。
GATE_WRITE_FAILS=""
gate_write_fail() { # <目标> <因由>
  GATE_WRITE_FAILS="${GATE_WRITE_FAILS}${1} — ${2}"$'\n'
}

# 汇总打印失败清单 + 补救；返回 0 表示「确实有失败」（调用方据此非零退出）。
# 清单口径 = 「装配没能完整达成」：既含写入失败（F4），也含**拒绝装配**（F15 越界、F14 含
# 外来内容需人工清理）——两者都不得以 rc=0 冒充成功。
gate_assembly_failed() {
  [ -n "$GATE_WRITE_FAILS" ] || return 1
  local n=0 ln=""
  n=$(printf '%s' "$GATE_WRITE_FAILS" | grep -c . 2>/dev/null || true)
  warn "[WARN] 门禁装配未完成 ${n:-1} 项（写入失败或被拒绝——本次不会假装成功）："
  printf '%s' "$GATE_WRITE_FAILS" | while IFS= read -r ln; do
    [ -n "$ln" ] && warn "  - $ln"
  done
  warn "补救：按上面清单逐项修——① 目录不可写 → chmod u+w <该目录>（钩子落点 = core.hooksPath 目录，资产 = .meta/gates/）；② 目标文件只读/被占用 → chmod u+w <该文件>；③ 磁盘满/只读挂载 → 换可写盘。修完重跑 ponygo init（幂等装配：资产按规范内容自愈 + 钩子重建）。"
  return 0
}

# F2 原子写：同目录 mktemp → 写入（内容走 stdin）→ chmod → mv -f 原子替换。
# 禁止 `>>` 追加直写目标文件与多次 printf 直写（半截内容会被 git 当成有效钩子执行）。
write_atomic() { # <目标路径> <权限，空=不改> ；内容走 stdin
  local dst="$1" mode="$2" dir="" tmp=""
  dir=$(dirname "$dst")
  mkdir -p "$dir" || return 1
  tmp=$(mktemp "$dir/.ponygo.tmp.XXXXXX" 2>/dev/null) || return 1
  if ! cat > "$tmp"; then rm -f "$tmp"; return 1; fi
  if [ -n "$mode" ]; then
    chmod "$mode" "$tmp" || { rm -f "$tmp"; return 1; }
  fi
  mv -f "$tmp" "$dst" || { rm -f "$tmp"; return 1; }
  return 0
}

# F10 资产自愈：A1/A2/A4 是**框架不可变**资产（宇宙表成员）。规范内容走 stdin。
#   缺失                                  → 原子写入（755）
#   存在但与内置规范不一致（半截/被改）    → 用规范内容原子覆盖 + 一行 WARN
#   一致                                  → 一字不动（幂等：重复 init 的字节/mtime 不变）
# A3（钩子）/A5（workflow）是实例可编辑文件 → **不做**内容自愈，只补接线与缺失。
gate_asset_put() { # <目标路径> <权限> <资产名>；规范内容走 stdin
  local dst="$1" mode="$2" name="$3" canon="" same=0
  canon=$(mktemp) || { gate_write_fail "$dst" "$name 自愈失败：无法创建比对临时文件"; return 1; }
  if ! cat > "$canon"; then rm -f "$canon"; gate_write_fail "$dst" "$name 自愈失败：无法读取内置规范内容"; return 1; fi
  if [ -f "$dst" ]; then
    cmp -s <(tr -d '\r' < "$dst") <(tr -d '\r' < "$canon") && same=1
    if [ "$same" = "0" ]; then
      if write_atomic "$dst" "$mode" < "$canon"; then
        warn "[WARN] $name 与内置规范不一致（半截/被改）→ 已按规范内容原子覆盖（F10 资产自愈）：$dst"
      else
        rm -f "$canon"; gate_write_fail "$dst" "写入失败（原子替换 mv 失败/目录不可写）——$name 未能自愈"; return 1
      fi
    fi
  else
    if ! write_atomic "$dst" "$mode" < "$canon"; then
      rm -f "$canon"; gate_write_fail "$dst" "写入失败（原子替换 mv 失败/目录不可写）——$name 未能生成"; return 1
    fi
  fi
  rm -f "$canon"
  return 0
}

# F14/F17 哨兵块计数（含重复块与残块；grep 按行计）
gate_hook_begin_count() { # <hook 文件> → BEGIN 行数（v1 + v2 都算；无则 0）
  local n=0 n2=0
  [ -f "$1" ] || { printf 0; return 0; }
  n=$(grep -cF "$GATE_SENT_BEGIN" "$1" 2>/dev/null || true)
  n2=$(grep -cF "$GATE_SENT_BEGIN_V2" "$1" 2>/dev/null || true)
  printf '%s' "$(( ${n:-0} + ${n2:-0} ))"
}

# F14+F17「哨兵残留里是否含外来内容」的**唯一判定**：扫描**每一个** BEGIN（重复/尾随/未闭合
# 一律算），只看**未闭合**区间（BEGIN → 下一个 BEGIN 或文件尾；已由 END 闭合的区间语义由
# 哨兵界定，属 F3 变体、可重建，不在本判据内）。
# 判据：未闭合区间的每一非空行必须逐行等于规范块后续行（= 写到一半的纯规范残块）；
# 任何一行不等 → 外来内容（用户自有行）→ 禁止删字节。
# F17：本判据必须**独立于「是否已接线」**——「完整规范块 + 其后又一个 BEGIN + 用户行」时
# 文件是「已接线」的，若先判接线就会跳过保护，把用户行删掉（BLOCKING 数据丢失）。
# 单版本残块扫描（v2 侧复用；判据与 v1 侧逐字同款，只是换哨兵与规范块）
_gate_hook_residue_foreign1() { # <hook> <BEGIN> <END> <CANON>
  local f="$1" b="$2" e="$3" c="$4" verdict=""
  [ -f "$f" ] || return 1
  grep -qxF "$b" "$f" 2>/dev/null || return 1
  verdict=$(PONYGO_CANON="$c" awk -v b="$b" -v e="$e" '
      BEGIN { n = split(ENVIRON["PONYGO_CANON"], C, "\n"); state = 0; idx = 0; bad = 0; foreign = 0 }
      { line = $0; sub(/\r$/, "", line) }
      line == b {
        if (state == 1 && bad) { foreign = 1; exit }
        state = 1; idx = 1; bad = 0; next
      }
      state == 1 && line == e { state = 0; next }
      state == 1 {
        if (line ~ /^[[:space:]]*$/) next
        idx++
        if (idx > n || line != C[idx]) bad = 1
        next
      }
      END {
        if (state == 1 && bad) foreign = 1
        print (foreign ? "FOREIGN" : "PURE")
      }
    ' "$f" 2>/dev/null)
  [ "$verdict" = "FOREIGN" ]
}
gate_hook_residue_foreign() { # <hook 文件> → 0 = 残留含外来内容（禁止删字节）
  local f="$1" verdict=""
  [ -f "$f" ] || return 1
  # 入口闸门必须**版本无关**：v2 残块（新写法）与 v1 残块（历史写法）都要查，
  # 否则「只留 v1 闸门」会让 v2 的未闭合残块漏检 → init 把区间里的用户行当残块删掉（数据丢失）。
  grep -qxF "$GATE_SENT_BEGIN_V2" "$f" 2>/dev/null || grep -qxF "$GATE_SENT_BEGIN" "$f" 2>/dev/null || return 1
  # v2 与 v1 的残块都要查（同一个钩子里可能同时躺着旧 v1 残块与新 v2 块）。
  if _gate_hook_residue_foreign1 "$f" "$GATE_SENT_BEGIN_V2" "$GATE_SENT_END_V2" "$GATE_BLOCK_CANONICAL_V2"; then
    return 0
  fi
  verdict=$(PONYGO_CANON="$GATE_BLOCK_CANONICAL" awk -v b="$GATE_SENT_BEGIN" -v e="$GATE_SENT_END" '
      BEGIN { n = split(ENVIRON["PONYGO_CANON"], C, "\n"); state = 0; idx = 0; bad = 0; foreign = 0 }
      { line = $0; sub(/\r$/, "", line) }
      line == b {
        if (state == 1 && bad) { foreign = 1; exit }
        state = 1; idx = 1; bad = 0; next
      }
      state == 1 && line == e { state = 0; next }
      state == 1 {
        if (line ~ /^[[:space:]]*$/) next
        idx++
        if (idx > n || line != C[idx]) bad = 1
        next
      }
      END {
        if (state == 1 && bad) foreign = 1
        print (foreign ? "FOREIGN" : "PURE")
      }
    ' "$f" 2>/dev/null)
  [ "$verdict" = "FOREIGN" ]
}

# F1+F2：把规范块前置到 shebang 行之后（无 #! 首行 → 文件最前），一次原子替换。
# 既有字节顺序/内容零改动、权限不动。
#   purge=1（默认）：旧块（规范与否）与纯半截块（有 BEGIN 无 END 且只含规范行）先整段摘除
#     再前置重建——自愈；单次 awk 产出完整新内容，杜绝「半截钩子」跨写窗口。
#   purge=0（F14 保字节模式）：只插入规范块，**一行都不删**——用于「未闭合块里含外来内容」
#     的现场（删了就会丢用户的自有行；清理责任交回人）。
gate_hook_write_block() { # <hook 文件> [purge=1|0] → 0 = 已写
  local f="$1" purge="${2:-1}" dir="" tmp="" mode="" blk=""
  [ -f "$f" ] || return 1
  dir=$(dirname "$f")
  mode=$(file_mode "$f" 2>/dev/null || true)
  tmp=$(mktemp "$dir/.ponygo.hook.XXXXXX" 2>/dev/null) || return 1
  blk="$GATE_BLOCK_CANONICAL_V2"
  # CRLF 钩子在 bash 下本就不可执行（`then\r` 不是关键字）——整体归一为 LF（一次原子替换），
  # 既避免同一文件内 EOL 混排，也让既有钩子第一次真正可跑；EOL 归一后判据口径不变（F3）。
  if grep -q $'\r' "$f" 2>/dev/null; then
    warn "既有钩子为 CRLF 行尾（bash 下 then\r 非法）→ 已统一归一为 LF 后前置规范块"
  fi
  # 缺陷修复（W5-4，pre-existing）：规范块原先只在「遇到第一条块外行」时才输出（!placed 分支），
  # 于是「0 字节钩子」与「整文件只有哨兵残块」两种形态根本走不到该分支 → 输出 0 字节、
  # 而调用方照旧打印「已重写为规范块并前置到 shebang 之后」+ rc=0：文件永不愈合，
  # status 2.4 的补救「bash ponygo init」成为死循环；纯残块钩子还会被静默清空（无 WARN）。
  # 收口：END 兜底——块外无行时也写出规范块；整文件确实为空时补 shebang（否则文件没有解释器行）。
  # 边界不变：块外字节一律保留（purge 只吞已识别的哨兵段），绝不删除用户行。
  # 旧块可来自两个版本（v1 迁移 / v2 重建），purge 时两个哨兵对都要识别——否则「v1 块 + 新 v2 块」
  # 会同时留在文件里（begin_count>1 → 下次 init 又判"多块"）。
  if ! PONYGO_BLK="$blk" awk -v b="$GATE_SENT_BEGIN" -v e="$GATE_SENT_END" \
      -v b2="$GATE_SENT_BEGIN_V2" -v e2="$GATE_SENT_END_V2" -v purge="$purge" '
      BEGIN { blk = ENVIRON["PONYGO_BLK"]; if (blk != "") blk = blk "\n" }
      { line = $0; sub(/\r$/, "", line); saw = 1 }
      purge && (line == b || line == b2) { inblk = 1; next }
      inblk && (line == e || line == e2) { inblk = 0; next }
      inblk { next }
      !placed {
        placed = 1
        if (line ~ /^#!/) { print line; printf "%s", blk; next }
        printf "%s", blk
      }
      { print line }
      END {
        if (placed) exit
        if (!saw) print "#!/usr/bin/env bash"
        printf "%s", blk
      }
    ' "$f" > "$tmp"; then
    rm -f "$tmp"
    return 1
  fi
  if [ -n "$mode" ]; then
    chmod "$mode" "$tmp" || { rm -f "$tmp"; return 1; }
  fi
  mv -f "$tmp" "$f" || { rm -f "$tmp"; return 1; }
  return 0
}

# CI provider 探测（§6.3：只按证据说话）。github 优先——A5 是 GitHub 专属薄壳。
# F11：判 github 的证据收窄为「remote URL 含 github」**或**「.github/workflows/ 目录存在」。
# 仅 .github/ 存在（ISSUE_TEMPLATE、CODEOWNERS、dependabot 等）与 Actions 无关，
# 拿它当证据会在 GitLab 项目里凭空生成一个永不运行的 GitHub 适配器，并让 status 误报「已生成」。
ci_provider() { # → github|gitlab|jenkins|azure|drone|bitbucket|none
  local remote=""
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    remote=$(git remote get-url origin 2>/dev/null || true)
  fi
  case "$remote" in *github*) printf 'github'; return 0 ;; esac
  if [ -d .github/workflows ]; then printf 'github'; return 0; fi
  if [ -f .gitlab-ci.yml ]; then printf 'gitlab'; return 0; fi
  if [ -f Jenkinsfile ]; then printf 'jenkins'; return 0; fi
  if [ -f azure-pipelines.yml ]; then printf 'azure'; return 0; fi
  if [ -f .drone.yml ]; then printf 'drone'; return 0; fi
  if [ -f bitbucket-pipelines.yml ]; then printf 'bitbucket'; return 0; fi
  printf 'none'
}

# ---------- 非 GitHub forge 的 1.10 载体（P1-3 / 2026-11-11） ----------
# 「有 CI 配置文件」≠「有人在跑 1.10 判定」：零字节占位文件（`touch .gitlab-ci.yml`）或跑别的
# 流水线的配置都不构成载体。判据 = 该 forge 的 CI 文件**非空**（有效行，空白/注释不算）且含
# `ci-verify` / `verify-note` 的调用痕迹（与 A4 / A1 的接线口径同源）。未命中 → 按 missing 处理：
# 1.10 进 unverified（诚实条款：未验证不得放行，也不得因"文件在场"冒充载体）。
other_forge_ci_wired() { # <provider> → 0 = 该 forge 的 CI 文件是 1.10 的真实载体
  local p="$1" f=""
  case "$p" in
    gitlab)    f=".gitlab-ci.yml" ;;
    jenkins)   f="Jenkinsfile" ;;
    azure)     f="azure-pipelines.yml" ;;
    drone)     f=".drone.yml" ;;
    bitbucket) f="bitbucket-pipelines.yml" ;;
    *) return 1 ;;
  esac
  [ -f "$f" ] || return 1
  file_has_content "$f" || return 1
  grep -qE 'ci-verify|verify-note' "$f" 2>/dev/null
}

# ---------- 自适应深度信号 4：区分 init 自身产物（P1-4 / 2026-11-11） ----------
# 信号 4「已有治理痕迹」问的是「**项目自己**已经建了治理面吗」。`ponygo init` 刚铺下的
# `.githooks/pre-commit`（A3）与 `.github/workflows/ponygo-governance.yml`（A5）是脚手架产物，
# 不是项目痕迹；把两者算成信号会让每个干净实例 init 完就自动升 M 档。
# 判据（只读、不执行任何脚本）：文件内容与 init 模板逐字节一致（EOL 归一）= init 产物。
init_artifact_equal() { # <文件> <模板函数名> → 0 = 内容即 init 模板
  local f="$1" tplfn="$2" want="" got=""
  [ -f "$f" ] || return 1
  want=$("$tplfn" 2>/dev/null | tr -d '\r')
  got=$(tr -d '\r' < "$f" 2>/dev/null)
  [ -n "$want" ] && [ "$got" = "$want" ]
}
githooks_only_init_artifacts() { # → 0 = .githooks 下只有 init 写的 pre-commit（或无内容）
  local f rel
  [ -d .githooks ] || return 0
  while IFS= read -r f; do
    rel="${f#./}"
    case "$rel" in
      .githooks/pre-commit)
        init_artifact_equal "$f" init_hook_template && continue
        # v1 哨兵块（灰度期）：仍是 init 产物——不比对全文（旧实例的钩子字节就是 v1 模板），
        # 也不据此判「人接手治理」。否则 B020 一发布，所有未升级实例的 audit 自动档会从 S 抬到 M。
        [ "$(gate_hook_block_version "$f")" = "v1" ] && continue
        ;;
    esac
    return 1
  done < <(find .githooks -type f 2>/dev/null)
  return 0
}
github_only_init_artifacts() { # → 0 = .github 下只有 init 写的 A5 适配器（或无内容）
  # A5 **只判存在、不比对模板**：它是实例可编辑文件（与 A3 钩子同侧，不进 UPGRADE_UNIVERSE，
  # `ponygo upgrade` 也不刷新它——见 .meta/gates/README.md 的 A5 行）。早先按"内容即模板"比对，
  # 会把"实例在 A5 里补了自己的 step"误判成「人接手治理」证据，从而把 audit 的自动档从 S 抬到 M
  # （12 项 → 16 项，凭空多出一档机制税）——改 A5 不等于接管治理，二者是不同的承诺。
  # 其余 .github 文件（实例自建 workflow 等）仍返回 1 = 有人接手，语义不变。
  local f rel
  [ -d .github ] || return 0
  while IFS= read -r f; do
    rel="${f#./}"
    case "$rel" in
      .github/workflows/ponygo-governance.yml) continue ;;
    esac
    return 1
  done < <(find .github -type f 2>/dev/null)
  return 0
}

# hooksPath → 归一化绝对目录（R9：相对/绝对/符号链接同一口径；不可达 → 空串）
# F6：git 对 core.hooksPath 的 `~` / `~/` 按 $HOME 展开，判定侧必须同口径展开——
# 否则 `core.hooksPath='~/hk'` 会被当成仓内相对路径 `./~/hk`（既假 FAIL，又诱导人在仓里
# 造一个叫 `~` 的目录）。只展开「首个路径段就是 ~」的两种合法形态，其余一律不动。
hook_dir_resolved() { # <repo root> <hooksPath>
  local root="$1" hp="$2" d="" home="${HOME:-}"
  case "$hp" in
    '~')   [ -n "$home" ] && hp="$home" ;;
    '~/'*) [ -n "$home" ] && hp="$home/${hp#\~/}" ;;
  esac
  case "$hp" in
    /*) d=$(cd "$hp" 2>/dev/null && pwd -P) ;;
    *)  d=$(cd "$root/$hp" 2>/dev/null && pwd -P) ;;
  esac
  printf '%s' "${d:-}"
}

# F15 越界判定（**单点**）：钩子目录必须落在仓库根之下，否则装配会把钩子写到仓库外
# （`core.hooksPath=..` → 父目录/pre-commit，等于往别人的目录里塞文件）。
# 两侧都取真实路径（符号链接同一口径）；`<root>/x` 与 root 自身算仓内。
hook_dir_under_root() { # <repo root> <已解析钩子目录> → 0 = 在仓库根之下
  local root="$1" dir="$2" rr=""
  [ -n "$root" ] && [ -n "$dir" ] || return 1
  rr=$(cd "$root" 2>/dev/null && pwd -P) || rr="$root"
  [ -n "$rr" ] || return 1
  case "$dir" in
    "$rr"|"$rr"/*) return 0 ;;
  esac
  return 1
}

# F15 装配侧守卫：hooksPath 越界 → **拒绝装配**（不写任何文件、不 chmod、不改 git config）。
# 返回 0 = 已判定越界（打 WARN + 登记装配失败 → cmd_init 非零）；1 = 无越界 / 无从判定
# （非 git、hooksPath 未设、目录不可达三类各有自己的分支，不在这里抢）。
gate_hooks_path_escape() {
  local root="" hp="" dir=""
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 1
  hp=$(git config core.hooksPath 2>/dev/null || true)
  [ -n "$hp" ] || return 1
  root=$(git rev-parse --show-toplevel 2>/dev/null || true)
  [ -n "$root" ] || return 1
  dir=$(hook_dir_resolved "$root" "$hp")
  [ -n "$dir" ] || return 1
  hook_dir_under_root "$root" "$dir" && return 1
  warn "[WARN] core.hooksPath 越界（钩子目录不在仓库根之下，装配会把钩子写到仓库外）：$hp → $dir"
  warn "  已拒绝装配：不写任何文件、不改权限、不动 git config。补救：git config core.hooksPath .githooks 后重跑 ponygo init"
  gate_write_fail "$dir/pre-commit" "装配被拒绝：core.hooksPath 越界（落点在仓库外 $dir）——未写任何文件"
  return 0
}

# 2.4「本地层已接 ADR 门」判据的**唯一实现**（verify_ladder 2.4 与 status 的
# gate_wiring_report 共用一处口径——两处各写一份必然漂移，F5 的按因补救会有一处退回统一文案）。
# 判据 = ① hooksPath 已设 ② 归一化目录可达且在仓库根之下（F15：越界=落点在仓库外，拒绝）
# ③ pre-commit 存在且可执行
# ④ 哨兵区间逐字节等于规范块（F3）⑤ 块起始行 < 首个顶层早退行（F13：exit/exit 0/exit;/
# `&& exit 0`/exec/return——块落在早退之后 = 永不执行 = 假绿）⑥ <root>/.meta/gates/adr-verify.sh 存在。
# F5：失败**按因**给补救——非 git / 目录不可达 / 钩子不可执行三类给统一「bash ponygo init」
# 是缺陷（对它们无效），各自需要 git init / git config / chmod +x。
# 输出（全局）：G24_OK=1 通过；G24_CAUSE 失败因由；G24_FIX 可执行补救命令。
gate_24_probe() {
  G24_OK=0; G24_CAUSE=""; G24_FIX=""
  local root="" hp="" dir="" hook="" es=""
  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    G24_CAUSE="不在 git 仓库内，本地钩子无从挂载"
    G24_FIX="git init（本目录还不是仓库）后重跑 ponygo init 装配本地层"
    return 1
  fi
  hp=$(git config core.hooksPath 2>/dev/null)
  if [ -z "$hp" ]; then
    G24_CAUSE="core.hooksPath 未设（本地层没有落点）"
    G24_FIX="bash ponygo init（设 core.hooksPath=.githooks + 生成 A3 钩子 + chmod +x）"
    return 1
  fi
  root=$(git rev-parse --show-toplevel 2>/dev/null || true)
  dir=$(hook_dir_resolved "${root:-.}" "$hp")
  if [ -z "$dir" ]; then
    G24_CAUSE="core.hooksPath 指向的目录不可达：$hp"
    G24_FIX="git config core.hooksPath .githooks（把落点改回仓内目录）后重跑 ponygo init 装配"
    return 1
  fi
  # F15：落点在仓库外 → 装配与判据都必须拒绝（不得往仓库外写钩子）
  if ! hook_dir_under_root "${root:-.}" "$dir"; then
    G24_CAUSE="core.hooksPath 越界（钩子目录不在仓库根之下，装配会把钩子写到仓库外）：$hp → $dir"
    G24_FIX="git config core.hooksPath .githooks（把落点改回仓内目录）后重跑 ponygo init 装配"
    return 1
  fi
  hook="$dir/pre-commit"
  if [ ! -f "$hook" ]; then
    G24_CAUSE="钩子缺失：$hp/pre-commit"
    G24_FIX="bash ponygo init（生成 A3：marker + 规范哨兵块 + chmod +x）"
    return 1
  fi
  if [ ! -x "$hook" ]; then
    G24_CAUSE="钩子不可执行（git 会静默忽略）：$hp/pre-commit"
    # F16：只给 chmod +x 是**半截补救**——照做后 2.4 仍红（块还可能未接线/位置不对）。
    # 两步化，且第一句仍是本分支特有因由（不得退化成统一「bash ponygo init」文案，F5）。
    G24_FIX="分两步：① chmod +x $hp/pre-commit（恢复执行位——init 不会替你激活沉睡钩子，执行位是人的决定）② ponygo init（幂等补块：块未接线或位置在早退行之后时按规范块前置；已接线则一字不动）"
    return 1
  fi
  # 缺尾行分因：v1/v2 任一版本的 END 在场即不算"缺尾行"（双接受灰度期间两种钩子都合法）。
  if ! grep -qxF "$GATE_SENT_END_V2" "$hook" 2>/dev/null \
     && ! grep -qxF "$GATE_SENT_END" "$hook" 2>/dev/null; then
    G24_CAUSE="钩子未接 ADR 门（缺哨兵尾行 $GATE_SENT_END_V2）：$hp/pre-commit"
    G24_FIX="bash ponygo init（按规范块重建哨兵块并前置到 shebang 之后）"
    return 1
  fi
  # 判定单点：接线与否只由 gate_hook_wired 裁决（字节 F3 ∧ 位置 F1）。
  # 下面两个原子谓词**只用于分因**给对症补救，不参与裁决——避免双口径。
  if ! gate_hook_wired "$hook"; then
    if ! gate_hook_bytes_ok "$hook"; then
      G24_CAUSE="钩子哨兵块与规范块不逐字节一致（echo/|| true/if false/注释掉调用行等变体一律不算接线）：$hp/pre-commit"
      G24_FIX="bash ponygo init（删旧块 + 前置规范块为一次原子替换）"
    else
      # F13：位置因由复用 gate_hook_early_exit_line（位置判决的单点实现），点名首个早退行号
      es=$(gate_hook_early_exit_line "$hook")
      G24_CAUSE="哨兵块位于首个顶层早退行（第 ${es:-?} 行：exit/exec/return，含裸 exit 与 exit;）之后（该块永不执行）：$hp/pre-commit"
      G24_FIX="bash ponygo init（删旧块并把规范块前置到 shebang 之后）"
    fi
    return 1
  fi
  if [ ! -f "$META_DIR/gates/adr-verify.sh" ]; then
    G24_CAUSE="缺门禁本体 $META_DIR/gates/adr-verify.sh"
    G24_FIX="bash ponygo init（A1 资产按规范内容自愈重建）"
    return 1
  fi
  # B020 灰度：合规 v1 块仍算接线（2.4 PASS），但必须提醒升级——v1 没有「A1 缺失」的 fail-closed
  # 分支（删掉 A1 后整块跳过 = 静默放行）。每次进程只打一行（2.4 判定 / status 报告 / audit 共用
  # 同一个 probe，重复打会把 WARN 变成噪音）。
  if [ "${G24_V1_WARNED:-0}" = "0" ] \
     && [ "$(gate_hook_block_version "$hook")" = "v1" ]; then
    printf 'ponygo: WARN pre-commit 哨兵块为 v1（无「A1 缺失」fail-closed），建议重跑 '\''ponygo init'\'' 升级到 v2\n' >&2
    G24_V1_WARNED=1
  fi
  G24_OK=1
  return 0
}

# ensure_gate_wiring —— 「交付即接线」装配入口（cmd_init 调用；.meta 已存在也照跑，§6.2）。
# 幂等装配：缺失才补；hooksPath 已设一律不动（§6.1）。既有钩子只在「未接线」时被重写，
# 而重写只做两件事——摘除旧哨兵块 + 把规范块前置到 shebang 之后（原字节顺序与权限不动）。
# F2：整个「读-判-写」段在 .git/ponygo-init.lock 上持 flock（无 flock 命令降级 mkdir 原子锁），
#      获锁后重新读取 hooksPath / 钩子内容再判定，并发 init 不可能写出两块。
# 正常装配路径不返回非零（唯一非零 = R15 的非 TTY 未确认，在 cmd_init 里）——
# C2 由「恒定装配」满足，而非由「失败报错」满足。
ensure_gate_wiring() {
  local provid="" fresh="${GATE_FRESH_SEED:-0}"
  provid=$(ci_provider)

  # --dry-run：只打印计划，不落盘、不动 git config（§4 矩阵）
  if [ "${DRY_RUN:-0}" = "1" ]; then
    local a
    # 计划清单必须与 write_gate_assets 的真实落盘集**同源**（A1/A2/A4/A6/A7/A8/A9），
    # 少列一项就是「计划 ≠ 实跑」——dry-run 的意义是让人相信接下来的写盘面。
    for a in adr-verify.sh adr-verify.spec.sh ci-verify.sh archive-verify.sh archive-verify.spec.sh \
             no-residue.sh no-residue.spec.sh; do
      [ -f "$META_DIR/gates/$a" ] || info "[dry-run] 将生成 $META_DIR/gates/$a（缺失）+ chmod +x"
    done
    if [ "$provid" = "github" ]; then
      github_governance_wired || info "[dry-run] 将生成 .github/workflows/ponygo-governance.yml（A5 薄适配器）"
    else
      info "[dry-run] 远端层：未检出 GitHub（provider=$provid）→ 不生成 A5，需在你的 CI 里加 bash .meta/gates/ci-verify.sh"
    fi
    if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      info "[dry-run] 非 git 仓库：不设 core.hooksPath（git init 后重跑 ponygo init 才挂载本地层）"
      return 0
    fi
    local hp="" root="" dir=""
    hp=$(git config core.hooksPath 2>/dev/null || true)
    root=$(git rev-parse --show-toplevel 2>/dev/null || true)
    if [ -z "$hp" ]; then
      # F6c：dry-run 必须与实跑一致——钩子已存在但不可执行时，实跑是「沉睡钩子：不改权限」，
      # 故 dry-run 不得再承诺「创建 + chmod +x」（该文件已存在，框架也不替人改权限）。
      info "[dry-run] 将设 core.hooksPath=.githooks（回读校验）"
      if [ ! -f .githooks/pre-commit ]; then
        info "[dry-run] 将创建 .githooks/pre-commit（A3：marker + 规范哨兵块 + 非注释调用行），新文件自带执行位"
      elif [ -x .githooks/pre-commit ]; then
        info "[dry-run] .githooks/pre-commit 已存在且可执行 —— 不动字节，按哨兵块现状判定是否补/前置"
      else
        info "[dry-run] .githooks/pre-commit 存在但不可执行 —— 不动权限（需人 chmod +x 后重跑）"
      fi
      return 0
    fi
    info "[dry-run] 既有 core.hooksPath=$hp —— 不动，只在其中补/前置 pre-commit 哨兵块"
    dir=$(hook_dir_resolved "$root" "$hp")
    if [ -n "$dir" ] && ! hook_dir_under_root "${root:-.}" "$dir"; then
      info "[dry-run] core.hooksPath 越界（钩子目录不在仓库根之下）：$hp → $dir —— 将拒绝装配（不写任何文件、不改权限；2.4 会 FAIL）"
      return 0
    fi
    if [ -z "$dir" ]; then
      info "[dry-run] hooksPath 目录不可达：$hp（2.4 会 FAIL）"
    elif [ ! -f "$dir/pre-commit" ]; then
      info "[dry-run] 将新建 $hp/pre-commit（A3）+ chmod +x"
    elif gate_hook_residue_foreign "$dir/pre-commit"; then
      info "[dry-run] $hp/pre-commit 含外来内容的哨兵残留（重复/未闭合 BEGIN 区间内有非规范行）—— 先于接线判定保护：零字节删除、只插入规范块（未接线时）+ WARN + 本次 init 非零（需人工清理）"
    elif [ "$(gate_hook_begin_count "$dir/pre-commit")" -gt 1 ]; then
      info "[dry-run] $hp/pre-commit 有多个哨兵块/残块（区间内均无外来内容）→ 将去重为一个规范块（rc=0）"
    elif [ "$(gate_hook_block_version "$dir/pre-commit")" = "v1" ] && gate_hook_wired "$dir/pre-commit"; then
      info "[dry-run] $hp/pre-commit 为合规 v1 块 → 将原子替换为 v2 块（A1 缺失也 fail-closed；原字节顺序与位置不动）"
    elif gate_hook_wired "$dir/pre-commit"; then
      info "[dry-run] $hp/pre-commit 已接线（规范块 + 前置位置）—— 不动"
    elif [ -x "$dir/pre-commit" ]; then
      info "[dry-run] 将把规范哨兵块前置到 shebang 之后（原字节顺序与权限不动；旧块/半截块一并重建）"
    else
      info "[dry-run] $hp/pre-commit 存在但不可执行 —— 不动权限（需人 chmod +x 后重跑）"
    fi
    return 0
  fi

  # F2 锁：写段一律在 git 目录的 ponygo-init.lock 上持锁；非 git / 无 git 目录 → 无共享写目标，直跑
  local lockfile="" gd="" lk="" n=0
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    gd=$(git rev-parse --git-common-dir 2>/dev/null || true)
    [ -n "$gd" ] || gd=$(git rev-parse --git-dir 2>/dev/null || true)
    if [ -n "$gd" ]; then
      gd=$(cd "$gd" 2>/dev/null && pwd -P) || gd=""
      if [ -n "$gd" ] && [ -d "$gd" ]; then lockfile="$gd/ponygo-init.lock"; fi
    fi
  fi
  if [ -z "$lockfile" ]; then
    ensure_gate_wiring_locked
    return 0
  fi
  if command -v flock >/dev/null 2>&1; then
    # 注意：**不使用子 shell**（`( … ) 9>>lock`）——F4 的失败清单是 shell 变量，
    # 在子 shell 里登记的失败会随子 shell 退出一起消失（写失败就又被吞成 rc=0）。
    # 这里用 `exec 9>>` 在同一 shell 内持锁，装配结束后显式关闭 fd。
    if ! exec 9>>"$lockfile"; then
      warn "无法打开装配锁文件（$lockfile）→ 无锁继续；写入仍为 mktemp+mv 原子替换"
      ensure_gate_wiring_locked
      return 0
    fi
    flock -w 10 9 || warn "装配锁等待超时（10s，$lockfile）→ 继续；写入仍为 mktemp+mv 原子替换"
    ensure_gate_wiring_locked
    exec 9>&-
    return 0
  fi
  # 降级：mkdir 原子锁（无 flock 命令时；最多等 10s，超时也继续——原子替换仍保证不写出半截块）
  lk="$lockfile.d"
  while ! mkdir "$lk" 2>/dev/null; do
    n=$((n+1))
    if [ "$n" -ge 100 ]; then
      warn "装配锁等待超时（10s，$lk）→ 继续；写入仍为 mktemp+mv 原子替换"
      lk=""
      break
    fi
    sleep 0.1
  done
  ensure_gate_wiring_locked
  [ -n "$lk" ] && rmdir "$lk" 2>/dev/null
  return 0
}

# 装配主体（持锁调用；F2 要求获锁后**重新读取**再判定，故一切读操作都在这里）
ensure_gate_wiring_locked() {
  local root="" hp="" dir="" hook="" provid=""
  provid=$(ci_provider)

  # 0) F15 越界守卫：hooksPath 解析到仓库外（如 `core.hooksPath=..`）→ 拒绝装配。
  #    放在资产写入之前，保证「不写任何文件、不 chmod、不动 git config」；失败登记进
  #    装配失败清单 → cmd_init 非零（越界不是「装好了」，是「拒绝装」）。
  if gate_hooks_path_escape; then
    return 0
  fi

  # 1) A1/A2/A4：缺失才写 + 内容与规范不一致则自愈覆盖（F10）+ chmod +x
  write_gate_assets

  # 2) A5：只按 forge 证据生成（§6.3）；非 GitHub 不生成，由 status/audit 给可执行指引（不静默）。
  #    主 ci.yml 已有 governance 执行面时视为等价接线，不再生成重复的独立 workflow。
  if [ "$provid" = "github" ]; then
    if github_governance_wired; then
      info "远端层：GitHub 治理执行面已接线（A5 文件或 ci.yml governance job）——不重复生成"
    elif write_ci_adapter; then
      info "远端层：检出 GitHub → 生成 .github/workflows/ponygo-governance.yml（A5 薄壳，调 .meta/gates/ci-verify.sh）"
    else
      gate_write_fail ".github/workflows/ponygo-governance.yml" "写入失败（目录不可写/原子替换失败）——A5 薄适配器未能生成"
    fi
  else
    info "远端层：未检出 GitHub（provider=$provid）→ 不生成 A5；在你的 CI 里加一步 bash .meta/gates/ci-verify.sh（A4 门禁本体已就位）"
  fi

  # 3) 非 git：不设 hooksPath（R14），保持 exit 0，但必须明说补救路径（C2：不得静默缺席）
  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    info "非 git 仓库：本地层钩子无从挂载——先 git init，再重跑 ponygo init（届时自动 git config core.hooksPath .githooks）"
    return 0
  fi
  root=$(git rev-parse --show-toplevel 2>/dev/null || true)
  if [ -z "$root" ]; then
    warn "无法解析仓库根（git rev-parse --show-toplevel 为空）→ 跳过本地层装配"
    return 0
  fi

  # 4) hooksPath：未设 → 设为 .githooks 并回读校验（R13）；已设 → 一律不动（husky 绝对路径同，§6.1）
  local hp_self_set=0
  hp=$(git config core.hooksPath 2>/dev/null || true)
  if [ -z "$hp" ]; then
    git config core.hooksPath .githooks
    hp_self_set=1
    hp=$(git config core.hooksPath 2>/dev/null || true)
    if [ "$hp" = ".githooks" ]; then
      info "已设 core.hooksPath=.githooks（回读校验通过）"
    else
      warn "core.hooksPath 写入后回读不一致（期望 .githooks，实得 ${hp:-空}）→ 手工执行：git config core.hooksPath .githooks"
      return 0
    fi
  else
    info "既有 core.hooksPath=$hp —— 一律不动（改它会静默停用 husky 等既有装配），直接对该目录的 pre-commit 动手"
  fi

  # 5) 归一化钩子目录（R9）；目录不存在时只有「本函数刚设的 hooksPath」才代建——
  #    已设 hooksPath 指向不可达目录属实例配置错误，框架不替它猜（打印指引，2.4 会 FAIL）
  dir=$(hook_dir_resolved "$root" "$hp")
  if [ -z "$dir" ] && [ "$hp_self_set" = "1" ]; then
    mkdir -p "$root/$hp" && dir=$(hook_dir_resolved "$root" "$hp")
  fi
  if [ -z "$dir" ]; then
    warn "core.hooksPath 指向的目录不可达：$hp → 建该目录或改指 .githooks 后重跑 ponygo init（2.4 会 FAIL）"
    return 0
  fi
  hook="$dir/pre-commit"

  # 6) A3（F1/F2/F3 + F14/F17）：
  #    ① 哨兵残留含外来内容 → **先行保护**（独立于「是否已接线」：完整块 + 尾随 BEGIN + 用户行
  #       时文件是「已接线」的，先判接线就会跳过保护、把用户行删掉）；零字节删除 + WARN + 非零；
  #    ② 多个哨兵块/残块但区间内无外来内容 → 安全去重为一个规范块（rc=0）；
  #    ③ 已接线（逐字节等于规范块）且块前置于首个顶层早退行 → 一字不动；
  #    ④ 无块 / 半截块 / 块在早退行之后 → 一次原子替换重写为「shebang 之后前置的规范块」；
  #    ⑤ 首次播种（fresh=1）对「结构完整但内容非规范」的块只 WARN 不动字节——首次播种不得
  #       销毁既有钩子内容，合规性交给 2.4；再跑一次 init（has_meta 幂等装配分支）即重建。
  #    权限永不由框架改（沉睡钩子是人的决定，2.4 会因缺执行位 FAIL 并给出 chmod +x）。
  if [ ! -f "$hook" ]; then
    write_gate_hook "$hook" && info "新建 $hp/pre-commit（A3：marker + 规范哨兵块 + 非注释调用行）并 chmod +x"
  elif gate_hook_residue_foreign "$hook"; then
    # F14/F17：任何 BEGIN 的未闭合区间里含**外来内容** → **一个字节都不删**。
    # 已接线 → 一字不动，只 WARN + 非零；未接线 → 只在 shebang 之后插入规范块（其余行全留）。
    if gate_hook_wired "$hook"; then
      warn "[WARN] 检测到含外来内容的哨兵残留（重复/未闭合 BEGIN 区间内有非规范行），需人工清理：$hp/pre-commit"
      warn "  该钩子已接线，本次未改动任何字节（零丢失）——请人工清理残块后重跑 ponygo init"
      gate_write_fail "$hp/pre-commit" "哨兵残留含外来内容 → 未自愈（避免删除用户行），需人工清理残块后重跑 ponygo init"
    elif gate_hook_write_block "$hook" 0; then
      warn "[WARN] 检测到含外来内容的未闭合哨兵块（有 BEGIN 无 END），需人工清理：$hp/pre-commit"
      warn "  已只在 shebang 之后插入规范块，原文件每一行（含用户自有行）都保留——未删除任何字节；请人工清理残块后重跑 ponygo init"
      gate_write_fail "$hp/pre-commit" "未闭合哨兵块含外来内容 → 未自愈（避免删除用户行），需人工清理残块后重跑 ponygo init"
    else
      gate_write_fail "$hp/pre-commit" "写入失败（原子替换 mktemp/mv 失败，目录不可写？）——规范块未能插入"
    fi
  elif [ "$(gate_hook_begin_count "$hook")" -gt 1 ]; then
    # F17 正向对照：多个哨兵块/残块，但未闭合区间内全是规范行 → 可安全去重为一个规范块，rc=0
    if gate_hook_write_block "$hook"; then
      info "$hp/pre-commit 有多个哨兵块/残块（区间内均为规范行，无外来内容）→ 已去重为一个规范块（原字节顺序与权限不动）"
      [ -x "$hook" ] || info "提示：该钩子不可执行（沉睡钩子）——框架不改权限：chmod +x $hp/pre-commit"
    else
      gate_write_fail "$hp/pre-commit" "写入失败（原子替换/grep 失败，目录不可写？）——哨兵块未能去重"
    fi
  elif [ "$(gate_hook_block_version "$hook")" = "v1" ] && gate_hook_wired "$hook"; then
    # B020：合规 **v1** 块（字节 == 冻结的 v1 canonical）→ 原子替换为 v2 块。其余字节顺序/内容
    # 零改动（写块走「purge 旧哨兵区间 + 在 shebang 后前置」的一次原子替换，位置规则不变）。
    if gate_hook_write_block "$hook"; then
      info "$hp/pre-commit 哨兵块 v1 → 已升级为 v2（A1 缺失也 fail-closed）；原字节顺序与权限不动"
      [ -x "$hook" ] || info "提示：该钩子不可执行（沉睡钩子）——框架不改权限：chmod +x $hp/pre-commit"
    else
      gate_write_fail "$hp/pre-commit" "写入失败（原子替换 mktemp/mv 失败，目录不可写？）——v1 哨兵块未能升级为 v2"
    fi
  elif gate_hook_wired "$hook"; then
    if [ -x "$hook" ]; then
      info "$hp/pre-commit 已接线（规范哨兵块 + 前置位置 + 执行位）——不覆盖、不重复写"
    else
      info "$hp/pre-commit 已接线但缺执行位（git 会静默忽略）——不改权限：chmod +x $hp/pre-commit"
    fi
  elif [ "$fresh" = "1" ] && gate_hook_block_complete "$hook"; then
    warn "$hp/pre-commit 哨兵块非规范或位置在早退行之后（首次播种不改写既有块）→ 再跑一次 ponygo init 将按规范块重建（2.4 现报未接线）"
  elif gate_hook_write_block "$hook"; then
    warn "$hp/pre-commit 哨兵块非规范或位置在早退行之后 → 已重写为规范块并前置到 shebang 之后（原字节顺序与权限不动）"
    [ -x "$hook" ] || info "提示：该钩子不可执行（沉睡钩子）——框架不改权限：chmod +x $hp/pre-commit"
  else
    gate_write_fail "$hp/pre-commit" "写入失败（原子替换/grep 失败，目录不可写？）——哨兵块未能重建"
  fi
  return 0
}

# 治理门接线现场（status / audit 双挂；报告性输出，不改退出码——硬判据在 verify_ladder 2.4）
# 本地层结论**复用 gate_24_probe**（与 2.4 同一口径）；F5：未接线时按因给补救，
# 三类「装配前提未满足」（非 git / 目录不可达 / 钩子不可执行）不得给统一「bash ponygo init」。
# P1-2（2026-11-11）措辞降级：「已接线」→「已挂载」，并紧随一句「未验证门会拒绝」——
# 挂载只回答「钩子/适配器在不在位、字节对不对」，**不回答门是否真跑过**（2.4 判据语义不变，
# 六条 AND 一字未改）；验证入口是 opt-in 的 `ponygo audit --run-specs` 与 CI。
GATE_VERIFY_HINT='未验证门会拒绝（验证入口：`ponygo audit --run-specs` / CI）'
gate_wiring_report() {
  local provid="" state="" hp=""
  provid=$(ci_provider)
  hp=$(git config core.hooksPath 2>/dev/null || true)
  if gate_24_probe; then
    state="已挂载（${hp}/pre-commit → .meta/gates/adr-verify.sh，暂存区 ADR 门生效；$GATE_VERIFY_HINT）"
  else
    state="未接线（本地层不拦截暂存区 ADR）——因由：${G24_CAUSE}；补救：${G24_FIX}；$GATE_VERIFY_HINT"
  fi
  printf '治理门接线：%s\n' "$state"
  case "$provid" in
    github)
      if github_governance_wired; then
        printf '远端层：GitHub Actions 治理执行面已挂载（ponygo-governance.yml 或 ci.yml 的 governance job → bash .meta/gates/ci-verify.sh；%s）\n' "$GATE_VERIFY_HINT"
      else
        printf '远端层：GitHub 证据在但适配器缺失 → 补 bash ponygo init（会生成 .github/workflows/ponygo-governance.yml），或在 ci.yml 增加 governance job 调 bash .meta/gates/ci-verify.sh\n'
      fi
      ;;
    none)
      printf '远端层：无 CI（本地层已强制）→ 远端层未生效；补 .github/workflows/ponygo-governance.yml 或自有 CI 调 bash .meta/gates/ci-verify.sh\n'
      ;;
    *)
      # P1-3：非 GitHub forge 的「接了没接」由 other_forge_ci_wired 单点判定（非空 + 调用痕迹），
      # 与 1.10 载体判据同一口径——报告不再把「文件在场」说成「已接」。
      if other_forge_ci_wired "$provid"; then
        printf '远端层：%s 流水线已挂载 1.10 门（CI 文件内含 ci-verify / verify-note 调用；%s）\n' "$provid" "$GATE_VERIFY_HINT"
      else
        printf '远端层：检出 %s 但未接门（CI 文件为空或无 ci-verify / verify-note 调用痕迹）→ 在你的 CI 里加一步 bash .meta/gates/ci-verify.sh（A4 门禁本体已就位）\n' "$provid"
      fi
      ;;
  esac
  return 0
}

# ---------- 替代治理形态：检出 → 适配任务书（wave-5：不阻断 init） ----------
ADAPT_BOOK_DIR="$META_DIR/adaptation"
ADAPT_BOOK="$ADAPT_BOOK_DIR/alt-governance.md"

# 检出既有治理形态（"已认可替代物"条款），输出按固定序的 "路径<TAB>类别" 行（无命中输出空）。
# 类别：decision=决策载体 hook=本地钩子 ci=远端流水线 contract=协作契约 owner=代码所有权 agents=AI 常载命约
detect_alt_gov_hits() {
  local d
  for d in docs/adr docs/decisions docs/architecture/decisions; do
    [ -d "$d" ] && printf '%s\tdecision\n' "$d"
  done
  # [ -e ] 同时覆盖文件与目录（.github/workflows 是目录，其余是文件）
  for d in .pre-commit-config.yaml lefthook.yml .husky; do
    [ -e "$d" ] && printf '%s\thook\n' "$d"
  done
  # .github/workflows/：只装框架自己生成的 A5（ponygo-governance.yml）不算替代治理形态——
  # 框架自身产物不是「别家流水线」（否则模板仓/已接线实例会永久假 WARN）。
  if [ -d .github/workflows ] \
     && find .github/workflows -maxdepth 1 -type f ! -name 'ponygo-governance.yml' -print -quit 2>/dev/null | grep -q .; then
    printf '%s\tci\n' .github/workflows
  fi
  for d in .gitlab-ci.yml Jenkinsfile azure-pipelines.yml .drone.yml bitbucket-pipelines.yml; do
    [ -e "$d" ] && printf '%s\tci\n' "$d"
  done
  [ -e CONTRIBUTING.md ] && printf 'CONTRIBUTING.md\tcontract\n'
  [ -e CODEOWNERS ] && printf 'CODEOWNERS\towner\n'
  # 既有 AI 常载命约：文件存在且**不含** ponygo 标记（ponygo / BEGIN constitution）才算替代物
  for d in AGENTS.md CLAUDE.md; do
    [ -f "$d" ] || continue
    grep -qE 'ponygo|BEGIN constitution' "$d" 2>/dev/null || printf '%s\tagents\n' "$d"
  done
}

adapt_kind_label() {
  case "$1" in
    decision) printf '决策载体' ;;
    hook)     printf '本地钩子' ;;
    ci)       printf '远端流水线' ;;
    contract) printf '协作契约' ;;
    owner)    printf '代码所有权' ;;
    agents)   printf 'AI 常载命约' ;;
    *)        printf '未知' ;;
  esac
}

# 语义映射：与 .agents/notes / .githooks / ci-verify.sh / constitution 的对应关系
adapt_map_text() {
  case "$1" in
    decision) printf '与 `.agents/notes/` 同权——notes 是决策的唯一真源（lifecycle/class 归档 + `Status:` 头）；既有目录降级为历史存档，不再新增' ;;
    hook)     printf '与 `.githooks/`（A3 钩子）同权——pre-commit 的强制点唯一，哨兵块由框架前置插入，不双跑' ;;
    ci)       printf '与 `.meta/gates/ci-verify.sh`（A4 远端门）同权——流水线只做「调一步门」的薄壳，不承载判定逻辑' ;;
    contract) printf '与 `constitution` 同权——贡献流程属常载命约（`.meta/constitution/constitution.md` → 根 AGENTS.md / CLAUDE.md 投影）' ;;
    owner)    printf '与 `.meta/gates/` 的人审侧互补——机械门判「有没有/对不对」，CODEOWNERS 判「谁批」' ;;
    agents)   printf '与 ponygo 的常载命约投影同权——同一入口文件，ponygo 只占哨兵块区间（`<!-- BEGIN constitution -->`…`<!-- END constitution -->`）' ;;
  esac
}

# 唯一动作（每项只有一条可执行动作，不做迁移工程）
adapt_action_text() {
  case "$1" in
    decision) printf '既有决策目录原样保留只读（不迁移、不改写），新决策一律落 `.agents/notes/{lifecycle}/process/`；并落一条 `*alt-governance*.md` 写明两处分工' ;;
    hook)     printf '无需动手：框架已自动把哨兵块插入其 pre-commit，hooksPath 不动（若 `.pre-commit-config.yaml` 是外部框架的配置文件而 hooksPath 为空，框架挂 `.githooks`，两者同时生效但不重复跑同一脚本）' ;;
    ci)       printf '在既有流水线加一步 `bash .meta/gates/ci-verify.sh`，不要新建 workflow' ;;
    contract) printf '在既有 CONTRIBUTING.md 顶部加一行指向 `.meta/constitution/constitution.md` 与根 `AGENTS.md`（不迁移、不重写既有正文）' ;;
    owner)    printf '在 constitution 的 Mission 节写一句「CODEOWNERS 即人审门」，不新建第二份所有权文件' ;;
    agents)   printf '把既有正文与 ponygo 常载命约并入同一文件：ponygo 区块用哨兵块包裹，其余正文一字不动，随后 `ponygo sync` 只替换哨兵区间' ;;
  esac
}

# 完成判据（机器可查或一次人工确认）
adapt_done_text() {
  case "$1" in
    decision) printf '`.agents/notes/**/process/*alt-governance*.md` 存在，且写明旧决策目录「只读 / 新决策入 notes」' ;;
    hook)     printf '该配置的 pre-commit 内含 ponygo 哨兵块且 `git commit` 仍能通过；`ponygo status` 的 2.4 无 FAIL' ;;
    ci)       printf '流水线里出现 `bash .meta/gates/ci-verify.sh` 这一步，且一次 PR 运行通过' ;;
    contract) printf 'CONTRIBUTING.md 内出现指向 `.meta/constitution/constitution.md` 的路径' ;;
    owner)    printf 'constitution 的 Mission 节有一句明确 CODEOWNERS 是评审门' ;;
    agents)   printf '`AGENTS.md` / `CLAUDE.md` 同时含既有项目指令与 ponygo 标记区（`ponygo` / `BEGIN constitution`），重跑 `ponygo sync` 后既有正文不变' ;;
  esac
}

# 终端摘要用的极短句（一行一项）
adapt_short_text() {
  case "$1" in
    decision) printf '旧决策目录只读，新决策落 .agents/notes/' ;;
    hook)     printf '哨兵块已自动插入其 pre-commit，hooksPath 不动' ;;
    ci)       printf '流水线加一步 bash .meta/gates/ci-verify.sh，勿新建 workflow' ;;
    contract) printf '顶部加一行指向 .meta/constitution/ 与 AGENTS.md' ;;
    owner)    printf 'constitution 记一句「CODEOWNERS = 人审门」' ;;
    agents)   printf '与 ponygo 常载命约合并为同一文件（哨兵块隔离）' ;;
  esac
}

# 幂等重写任务书：命中即生成（内容纯函数 → 二次 init md5 不变）；无命中删文件。
# dry=1 时只打印计划，零落盘。
write_adaptation_book() {
  local dry="${1:-0}" hits n i path kind tmp
  hits=$(detect_alt_gov_hits)
  if [ -z "$hits" ]; then
    if [ -f "$ADAPT_BOOK" ]; then
      if [ "$dry" = "1" ]; then
        info "[dry-run] 已无替代治理形态 → 将删除 $ADAPT_BOOK"
      else
        rm -f "$ADAPT_BOOK"
        rmdir "$ADAPT_BOOK_DIR" 2>/dev/null
        info "已无替代治理形态——$ADAPT_BOOK 已移除"
      fi
    fi
    return 0
  fi
  n=$(printf '%s\n' "$hits" | wc -l | tr -d ' ')
  if [ "$dry" = "1" ]; then
    info "[dry-run] 将幂等重写 $ADAPT_BOOK（检出替代治理形态 $n 项）"
    return 0
  fi
  mkdir -p "$ADAPT_BOOK_DIR" 2>/dev/null
  tmp=$(mktemp "$ADAPT_BOOK_DIR/.alt-governance.XXXXXX" 2>/dev/null) || { warn "无法创建临时文件：适配任务书未更新（重跑 ponygo init）"; return 0; }
  {
    printf '# 替代治理形态适配任务书\n\n'
    printf '> 由 `ponygo init` 生成：**幂等重写，勿手工编辑**（检测清单真源 = `ponygo` 的 `detect_alt_gov_hits`）。\n'
    printf '> 本文件**不阻断**装配（`ponygo init` 照常完成，rc=0）；它替代「先别注入、先去 audit」的旧阻断叙事。\n'
    printf '> 未登记适配决策前 `ponygo status` / `ponygo audit` 会持续 WARN；全局完成判据 = 落一条\n'
    printf '> `.agents/notes/**/process/*alt-governance*.md` 写明下表各项的处置。\n\n'
    printf '## 检出项（%s 项）\n\n' "$n"
    printf '| # | 检出项 | 类别 |\n|---|---|---|\n'
    i=0
    while IFS="$(printf '\t')" read -r path kind; do
      i=$((i+1))
      printf '| %s | `%s` | %s |\n' "$i" "$path" "$(adapt_kind_label "$kind")"
    done <<EOF_HITS
$hits
EOF_HITS
    printf '\n## 逐项适配（检出项 → 语义映射 → 唯一动作 → 完成判据）\n'
    i=0
    while IFS="$(printf '\t')" read -r path kind; do
      i=$((i+1))
      printf '\n### %s. `%s`（%s）\n\n' "$i" "$path" "$(adapt_kind_label "$kind")"
      printf -- '- **检出项**：`%s`（%s）\n' "$path" "$(adapt_kind_label "$kind")"
      printf -- '- **语义映射**：%s\n' "$(adapt_map_text "$kind")"
      printf -- '- **唯一动作**：%s\n' "$(adapt_action_text "$kind")"
      printf -- '- **完成判据**：%s\n' "$(adapt_done_text "$kind")"
    done <<EOF_HITS
$hits
EOF_HITS
  } > "$tmp" 2>/dev/null
  if [ -f "$ADAPT_BOOK" ] && cmp -s "$tmp" "$ADAPT_BOOK"; then
    rm -f "$tmp"
    info "适配任务书已是最新：$ADAPT_BOOK（$n 项）"
  else
    if mv -f "$tmp" "$ADAPT_BOOK" 2>/dev/null; then
      chmod 644 "$ADAPT_BOOK" 2>/dev/null || true
      info "适配任务书已写入：$ADAPT_BOOK（$n 项）"
    else
      rm -f "$tmp"
      warn "写入失败：$ADAPT_BOOK（目录不可写）——适配任务书未更新"
    fi
  fi
  return 0
}

# 终端摘要：首行 N 项 + 任务书路径，每项一行，末行 WARN 提示；总行数恒 ≤ 6（>4 项折叠）
print_adaptation_summary() {
  local hits n i path kind shown=0 rest
  hits=$(detect_alt_gov_hits)
  [ -n "$hits" ] || return 0
  n=$(printf '%s\n' "$hits" | wc -l | tr -d ' ')
  info "检出替代治理形态 $n 项 → 适配任务书：$ADAPT_BOOK"
  if [ "$n" -le 4 ]; then
    while IFS="$(printf '\t')" read -r path kind; do
      info "  - $path（$(adapt_kind_label "$kind")）：$(adapt_short_text "$kind")"
    done <<EOF_HITS
$hits
EOF_HITS
  else
    while IFS="$(printf '\t')" read -r path kind; do
      shown=$((shown+1))
      if [ "$shown" -le 3 ]; then
        info "  - $path（$(adapt_kind_label "$kind")）：$(adapt_short_text "$kind")"
      fi
    done <<EOF_HITS
$hits
EOF_HITS
    rest=$((n-3))
    info "  + $rest 项见任务书"
  fi
  info "未登记适配决策前 status 会持续 WARN（完成判据：.agents/notes/**/process/*alt-governance*.md）"
  return 0
}

