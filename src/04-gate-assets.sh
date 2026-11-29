# ---------- 「交付即接线」门禁资产（plan-freeze §2/§6.1/§6.3） ----------
# 双写纪律（§2）：下列 heredoc 与仓库模板文件 EOL 归一后**逐字节一致**：
#   A1 .meta/gates/adr-verify.sh / A2 .meta/gates/adr-verify.spec.sh / A4 .meta/gates/ci-verify.sh
#   A6 .meta/gates/archive-verify.sh / A7 .meta/gates/archive-verify.spec.sh
#   A8 .meta/gates/no-residue.sh / A9 .meta/gates/no-residue.spec.sh
#   A3 .githooks/pre-commit（落点由 core.hooksPath 决定，见 ensure_gate_wiring）
#   A5 .github/workflows/ponygo-governance.yml（仅检出厂 github 证据时才落地，§6.3）
# 只写**缺失**项；A1/A2/A4 例外——它们是框架不可变资产，内容与内置规范不一致时
# **自愈覆盖**（F10，gate_asset_put），管线归「实例可编辑」的 A3/A5 才只补缺失。
# 写后 chmod +x：git 会静默忽略不可执行的钩子，判据会假达标（R3）。
# 铁律（R2）：本函数与 write_skeleton 内**严禁**出现 `git config`——cmd_upgrade 在非 git 的
#            mktemp 目录里调用 write_skeleton 造漂移基准，git config 会 die。
write_gate_assets() {
  mkdir -p "$META_DIR/gates" || gate_write_fail "$META_DIR/gates" "写入失败（目录不可写）——门禁资产无落点"
  gate_asset_put "$META_DIR/gates/adr-verify.sh" 755 "A1 adr-verify.sh" <<'PONYGO_EOF'
#!/usr/bin/env bash
# ============================================================
# adr-verify.sh —— 暂存区 ADR 格式门（门禁资产 A1）
#
# 用法：
#   bash .meta/gates/adr-verify.sh            # 无参 = 校验「暂存区里改动的 ADR」
#   bash .meta/gates/adr-verify.sh <rel>...   # 带参 = 校验指定相对路径（相对仓库根）
#
# 退出码：0 = 放行；非零 = 拒绝（pre-commit 会把非零翻译成"提交被拒"）。
#
# 语义边界（P6 诚实条款）：本门**不自己判** ADR 格式——判定真源是
# `.agents/skills/write-adr/verify-note.sh`（maturity-ladder §5 的 1.1–1.10 机械影子）。
# 本门只多做三件它做不到的事：
#   1) R6 TOCTOU：verify-note 读**工作区**，而 pre-commit 的输入是**暂存区文件名**。
#      两者不一致时（staged 后又在工作区改过），校验的就不是将要提交的那份字节。
#      故先做「暂存区 blob vs 工作区」比对，不一致 → 直接拒绝，要求先 git add。
#   2) R7 覆盖面：用 `--diff-filter=ACMRD`（含 R 重命名，`git mv` 不能绕过；含 D 删除，
#      见 U3：删除必须同提交入册简化记录，否则 `die` 拒绝），并豁免 README.md / AGENTS.md
#      （治理契约载体，非决策记录）。
#   3) F9 非普通文件：symlink（120000）/ gitlink（160000）ADR 一律拒绝——否则"被校验的字节"
#      可以指向工作区外内容，判定面被换掉。此检查必须排在 EOL 归一兜底之前（见 §4a 注释）。
# 为什么不在本门里重写 1.1–1.10：一份判据两份实现必然漂移（P9），
# 且 `ponygo gate adr` 子命令已按同一理由被否决（见 ADR 的 Alternatives R-新子命令）。
#
# 只读纪律：本脚本**不写仓库任何文件**。临时文件一律 `mktemp -d`，`trap` 清理。
# 空场景一律放行（exit 0）：非 git 仓 / 无 .agents/notes / 无暂存 ADR 改动——
# 门禁只对"真的落了 ADR"这一事实负责，不替实例决定要不要写 ADR。
# ============================================================
set -u

PROG=adr-verify
MARK='ADR 有未暂存改动，请先 git add'

note() { printf '[%s] %s\n' "$PROG" "$*"; }
die() {
  printf '[%s] FAIL：%s\n' "$PROG" "$*" >&2
  exit 1
}
# 归档封印的评估结果（在**任何 skip 之前**算好；输出留到 ADR 段之后打印，见 archive_finish）
ARCHIVE_GATE=".meta/gates/archive-verify.sh"
ARCHIVE_DONE=0
ARCHIVE_RC=0
ARCHIVE_OUT=""

# 收口：打印归档段 → 归档未通过则拒绝（fail-closed），否则按调用方的退出码走。
# 顺序语义：ADR 段永远在前、归档段永远在后（本地层两段既有顺序不变）；但**判定**发生在
# 早期（archive_probe），所以"这次没有暂存 ADR"不能成为绕过封印的门。
archive_finish() {
  if [ "${ARCHIVE_DONE:-0}" = "1" ] && [ -n "${ARCHIVE_OUT:-}" ]; then
    printf '%s\n' "$ARCHIVE_OUT"
  fi
  if [ "${ARCHIVE_DONE:-0}" = "1" ] && [ "${ARCHIVE_RC:-0}" -ne 0 ]; then
    printf '[%s] 拒绝：归档封印未通过（见上：归档件被改动或未封印）→ 恢复原字节，或追加封印（bash .meta/gates/archive-verify.sh seal）后再提交\n' "$PROG" >&2
    exit 1
  fi
  return 0
}

# 归档封印探测（A6 缺失/被清空/被换成不判封印的空壳 → 一律 fail-closed：
# 删掉或掏空一个文件不能把封印从提交窗口里摘掉）
archive_probe() {
  if [ ! -f "$ARCHIVE_GATE" ]; then
    ARCHIVE_OUT="[adr-verify] 拒绝：归档封印门 A6 缺失（$ARCHIVE_GATE）——A6 不可判定 = fail-closed；跑 'ponygo init' 补回"
    ARCHIVE_RC=2
    ARCHIVE_DONE=1
    return 0
  fi
  ARCHIVE_OUT=$(bash "$ARCHIVE_GATE" check 2>&1)
  ARCHIVE_RC=$?
  ARCHIVE_DONE=1
  # 可判定性证据：A6 的 check 输出必须带「归档封印」判定标记（正常恒有——
  # `== 归档封印校验（…）==` / `== 归档封印：通过 ==`）。标记缺失 = 门被清空、或换成了
  # 不判封印的空壳：此时 rc 可能仍是 0，但封印**从未被判定过**——这与"删掉 A6"等价，
  # 同样 fail-closed（否则 `: > .meta/gates/archive-verify.sh` 一句就把判定摘掉了）。
  case "$ARCHIVE_OUT" in
    *归档封印*) ;;
    *)
      if [ -n "$ARCHIVE_OUT" ]; then
        ARCHIVE_OUT="$ARCHIVE_OUT
[adr-verify] 拒绝：归档封印门 A6 的输出不含「归档封印」判定标记（$ARCHIVE_GATE）——不可判定 = fail-closed；跑 'ponygo init' 补回 A6 后重试"
      else
        ARCHIVE_OUT="[adr-verify] 拒绝：归档封印门 A6 未输出任何封印判定（$ARCHIVE_GATE 输出不含「归档封印」判定标记）——不可判定 = fail-closed；跑 'ponygo init' 补回 A6 后重试"
      fi
      ARCHIVE_RC=2
      ;;
  esac
  return 0
}

skip() {
  printf '[%s] 跳过：%s\n' "$PROG" "$*"
  archive_finish
  exit 0
}

# 1) 非 git 仓 → 无暂存区可言，放行（2.4 会另行判"钩子无从挂载"）
ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || skip "非 git 仓库"
[ -n "$ROOT" ] || skip "非 git 仓库"
cd "$ROOT" || die "无法进入仓库根：$ROOT"

# 1b) 归档封印（A6）在**任何 skip 之前**评估：删除/移出归档件不产生暂存 ADR 变更，
#     若把 A6 留在末尾（旧实现），"本次没有暂存 ADR" 就成了绕过封印的门（实测缺陷）。
archive_probe

# 2) 无 .agents/notes → 该实例没有决策记录制度，本门不越权造制度
[ -d .agents/notes ] || skip "无 .agents/notes 决策记录目录"

# 3) 判定真源必须在位；缺失 = 安装损坏，fail-closed（不得静默放行）
VERIFY=".agents/skills/write-adr/verify-note.sh"
[ -f "$VERIFY" ] || die "缺判定真源 $VERIFY → 恢复该文件后重跑（ponygo init，或 git checkout -- $VERIFY）"

# README.md / AGENTS.md 是治理契约载体，不是决策记录（同 verify-note 1.5/1.6 豁免）
is_adr() {
  case "$1" in
    *.md) ;;
    *) return 1 ;;
  esac
  case "${1##*/}" in
    README.md | AGENTS.md) return 1 ;;
  esac
  return 0
}

PATHS=()
if [ "$#" -gt 0 ]; then
  # 带参模式：只接受 .agents/notes/ 下的相对路径；其余跳过（避免误伤调用者的宽参）
  for p in "$@"; do
    # 未知选项一律拒绝（fail-closed）：早先把 `--x` 当"非 ADR 宽参"跳过并以 0 退出，
    # 等于给 pre-commit 负样本开了 fail-open 后门（实测：pre-commit.spec.sh 在 HEAD 即红）。
    case "$p" in
      -*) die "未知参数：$p（本门只接受 .agents/notes/ 下的相对路径；未知选项一律拒绝）" ;;
    esac
    p=${p#./}
    case "$p" in
      .agents/notes/*) ;;
      *)
        note "忽略非 ADR 路径：$p"
        continue
        ;;
    esac
    is_adr "$p" || {
      note "忽略豁免文件：$p"
      continue
    }
    [ -f "$p" ] || die "指定路径不存在：$p（带参校验要求工作区可见该文件）"
    PATHS+=("$p")
  done
else
  # U3（W2a）：删除决策记录必须**同提交入册**简化记录。
  # 为什么：删除是不可逆的治理动作；只留一个空 diff 等于把「为什么删/什么条件下装回来」
  # 丢给后人考古（常载命约 3 + 判据 1.11）。A1 只判**入册事实**，1.11 的形状仍由真源
  # verify-note.sh 判（P9：一份判据一份实现，本门不复刻）。
  #
  # 两类**不算删除**（否则就是 FALSE_REJECT）：
  #   a) 生命周期迁移：proposed→implemented 用 `git rm` + `git add`（或改写后相似度 <50%）时，
  #      暂存区是 D+A 两个路径，但**同一个 basename** 的新文件已经进 PATHS、照常由真源校验——
  #      "搬了一次家"不是删除（真仓 8edd7cf 就是这种形态）。
  #   b) `*.zh.md` 译文：与 1.7/1.10/1.11 的 zh 口径一致（译文随母语版同批补齐，不独立判）。
  # 归档件（.agents/notes/archived/**）的删除/移出由 A6 封印门（含 manifest 孤儿检测）承担，
  # 本判据只管**非 archived** 的删除，不重复判定。
  # rename 检测兜一层 `--find-renames=50%`：实例侧 diff.renames=false / renameLimit 很小时，
  # 改写幅度大的迁移会被表示成 D+A 而不是 R，上面的 basename 规则就是第二道网。
  DEL_ALL=" "
  ADD_BASE=" "
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    is_adr "$p" || continue
    ADD_BASE="$ADD_BASE${p##*/} "
  done < <(git diff --cached --name-only --find-renames=50% --diff-filter=A -- '.agents/notes/*.md' 2>/dev/null)
  FIRST_DEL=""
  DEL_NEEDED=0
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    is_adr "$p" || continue
    DEL_ALL="$DEL_ALL$p "
    case "$p" in
      .agents/notes/archived/*) continue ;;   # 归档件由 A6 封印门管（含 manifest 孤儿检测）
      *.zh.md) continue ;;                    # 译文不独立判（与 1.7/1.10/1.11 同口径）
    esac
    case "$ADD_BASE" in
      *" ${p##*/} "*) continue ;;             # 同 basename 的新增 = 生命周期迁移，不是删除
    esac
    DEL_NEEDED=$((DEL_NEEDED + 1))
    [ -n "$FIRST_DEL" ] || FIRST_DEL="$p"
  done < <(git diff --cached --name-only --find-renames=50% --diff-filter=D -- '.agents/notes/*.md' 2>/dev/null)
  if [ "$DEL_NEEDED" -gt 0 ]; then
    # 入册载体必须是**真决策记录**：`is_adr` 已排除 README.md/AGENTS.md，另按 zh 口径排除译文
    # （否则往 simplification/ 丢一个 README.md 就能"入册"——那是把门槛换成了目录存在性）。
    SIMPL_NOTE=""
    while IFS= read -r sp; do
      [ -n "$sp" ] || continue
      is_adr "$sp" || continue
      case "$sp" in *.zh.md) continue ;; esac
      SIMPL_NOTE="$sp"
      break
    done < <(git diff --cached --name-only --find-renames=50% --diff-filter=AM -- '.agents/notes/implemented/simplification/*.md' 2>/dev/null)
    if [ -z "$SIMPL_NOTE" ]; then
      die "拒绝：删除决策记录（$FIRST_DEL）必须同提交入册 implemented/simplification/（须含围栏外 ## Reintroduction conditions；若写了 ## Removed surface 还须给一行 rg/grep 检索收据）——移除本身是一次决策"
    fi
    # 语义关联（"这条简化记录讲的是不是这次移除"）不做硬判（P6）：只打一行可复核提示，
    # 让 review 有落点。未提及被删路径时把提示写得更具体（这是最常被漏的那类）。
    if grep -Fq "${FIRST_DEL##*/}" "$SIMPL_NOTE" 2>/dev/null; then
      printf '[%s] WARN 删除决策记录（%s）已入册 %s——语义关联靠 review，建议复核：该记录是否写清了移除范围与复活条件\n' "$PROG" "$FIRST_DEL" "$SIMPL_NOTE" >&2
    else
      printf '[%s] WARN 删除决策记录（%s）已入册 %s，但该记录**未提及**被删路径 %s——建议复核：它是否真是这次移除的简化记录\n' "$PROG" "$FIRST_DEL" "$SIMPL_NOTE" "${FIRST_DEL##*/}" >&2
    fi
  fi
  # 无参模式：暂存区改动的 ADR（ACMRD = 新增/复制/修改/重命名/删除；R7 + U3）
  # 删除项不进 PATHS：内容已不在暂存区，没有可校验的字节（删除入册已在上面判过）。
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    is_adr "$p" || continue
    case "$DEL_ALL" in *" $p "*) continue ;; esac
    PATHS+=("$p")
  done < <(git diff --cached --name-only --find-renames=50% --diff-filter=ACMRD -- '.agents/notes/*.md' 2>/dev/null)
fi

[ "${#PATHS[@]}" -gt 0 ] || skip "无暂存 ADR 变更"

# 4) R6 TOCTOU：暂存字节 vs 工作区字节。不一致 = 校验对象不是将要提交的内容。
TMP=$(mktemp -d) || die "mktemp -d 失败"
trap 'rm -rf "$TMP"' EXIT

drift=0
bad_mode=0
for p in ${PATHS[@]+"${PATHS[@]}"}; do
  if ! git cat-file -e ":$p" 2>/dev/null; then
    printf '[%s] %s：%s（暂存区无该文件；只自查未暂存的新 ADR 请直接跑 bash %s）\n' \
      "$PROG" "$MARK" "$p" "$VERIFY" >&2
    drift=1
    continue
  fi
  git show ":$p" >"$TMP/staged" 2>/dev/null || die "读取暂存区内容失败：$p"
  # 4a) F9：ADR 必须是普通文件（symlink 120000 / gitlink 160000 一律拒绝）。
  # 位置是判据本身的部分：必须早于 cmp 与下面的 EOL 归一兜底——
  # symlink 暂存时 blob = 链接文本、cmp 读工作区 = 目标内容，两者必然不同，
  # 而 `git diff --quiet` 对 symlink 只说"链接自身没改"（无差异）→ 会被兜底当假阳性放过。
  # 实测根因即此，故模式检查排在兜底之前。
  mode=$(git ls-files -s -- "$p" 2>/dev/null | awk '{print $1}' | head -1)
  case "$mode" in
    120000 | 160000)
      printf '[%s] 拒绝：%s 不是普通文件（mode=%s；ADR 必须是普通文件）\n' "$PROG" "$p" "$mode" >&2
      bad_mode=1
      continue
      ;;
  esac
  if cmp -s "$TMP/staged" "$p"; then
    continue
  fi
  # 字节不同还要排除一种假阳性：属性层 EOL 归一（.gitattributes `* text=auto eol=lf`）。
  # `git diff --quiet` 按 clean filter 比较索引与工作区——它说"无差异"，
  # 说明差异只来自归一化而非未暂存编辑。
  if git diff --quiet -- "$p" 2>/dev/null; then
    continue
  fi
  printf '[%s] %s：%s\n' "$PROG" "$MARK" "$p" >&2
  drift=1
done

if [ "$bad_mode" -ne 0 ] || [ "$drift" -ne 0 ]; then
  # 按因给补救（不给一条万能命令）：两类成因的修法完全不同。
  if [ "$bad_mode" -ne 0 ]; then
    printf '[%s] 拒绝：ADR 必须是普通文件（符号链接/gitlink 会让被校验的字节指向工作区外）→ 用普通文件重写该 ADR 后 git add\n' "$PROG" >&2
  fi
  if [ "$drift" -ne 0 ]; then
    printf '[%s] 拒绝：暂存区与工作区不一致（verify-note 读工作区，会校验错字节）→ 先 git add 再提交\n' "$PROG" >&2
  fi
  exit 1
fi

# 5) 交给判定真源（唯一真值，不在本门复刻 1.1–1.10）
bash "$VERIFY" ${PATHS[@]+"${PATHS[@]}"} || exit 1

printf '[%s] 通过：%d 条 ADR 经 %s 校验（暂存区与工作区一致）\n' "$PROG" "${#PATHS[@]}" "$VERIFY"

# 5) 归档 SHA-256 封印（A6 check）：**判定**已在步骤 1b 完成，这里只打印其输出并收口——
#    归档件被改一字节、或归档件未封印、或**A6 门本身缺失**（fail-closed：删掉门不能把封印
#    从提交窗口里摘掉），都拒绝提交。
archive_finish
exit 0
PONYGO_EOF
  # 已有但丢执行位（如经 Windows/zip 转手）→ 补回；A1/A2/A4 是框架不可变资产，改权限不改字节
  [ -x "$META_DIR/gates/adr-verify.sh" ] || chmod +x "$META_DIR/gates/adr-verify.sh" 2>/dev/null || true
  gate_asset_put "$META_DIR/gates/adr-verify.spec.sh" 755 "A2 adr-verify.spec.sh" <<'PONYGO_EOF'
#!/usr/bin/env bash
# ============================================================
# adr-verify.spec.sh —— 暂存区 ADR 格式门的负样本执行判据（门禁资产 A2）
#
# 契约（.meta/gates/README.md「负样本 spec 的两种形态」）：
#   - 自包含：从自身路径解析仓库根，不依赖调用者 cwd；
#   - 只读仓库：样本一律建在 `mktemp -d` 临时目录，退出时清理；不改仓库任何文件；
#   - 秒级：自包裹上限 = `PONYGO_GATE_SPEC_TIMEOUT`（由 ponygo 派生下传，未设默认 90s），
#     KILL 兜底 `-k 5`；无 timeout 或 ponygo 报告守卫不可用（`PONYGO_SPEC_NO_GUARD=1`）时不加包裹；
#   - `PONYGO_IN_SPEC` 仅为旧环境信息，不作为本 spec 的跳过开关；
#   - exit 0 = 自检通过（"门确实会拒绝非法样本，且会放行合法样本"）。
#
# 本 spec 证明的是 A1 的**拒绝语义**，不是"格式判据本身对不对"——后者是
# `.agents/skills/write-adr/verify-note.sh` 的自检范围（诚实条款：执行判据只证明
# 门会响，证明不了抽样无偏；抽样设计靠 review）。
# ============================================================
set -u

SPEC=adr-verify.spec

# 自包裹上限：PONYGO_GATE_SPEC_TIMEOUT（由 ponygo 派生下传，未设默认 90s）；KILL 兜底恒 5s。
# spec 内**不做平台判定**（平台真值只留在 ponygo 一处），只读 env + 校验格式。
GT=${PONYGO_GATE_SPEC_TIMEOUT:-90}
case "$GT" in
  *[!0-9]*|0*)
    printf '[%s] FAIL 非法 PONYGO_GATE_SPEC_TIMEOUT=%s（须为 1..86400 的正整数秒）\n' "$SPEC" "$GT" >&2
    exit 2 ;;
esac
# 值域上界（1..86400）：超长整数会让 GNU timeout 接受并视为「不设上限」，而预算行照打 = 假护栏。
if [ "${#GT}" -gt 5 ] || { [ "${#GT}" -eq 5 ] && [ "$GT" -gt 86400 ]; }; then
  printf '[%s] FAIL 非法 PONYGO_GATE_SPEC_TIMEOUT=%s（须为 1..86400 的正整数秒）\n' "$SPEC" "$GT" >&2
  exit 2
fi
if [ "${PONYGO_SPEC_SELFRUN:-0}" != "1" ] && [ "${PONYGO_SPEC_NO_GUARD:-0}" != "1" ] && command -v timeout >/dev/null 2>&1; then
  export PONYGO_SPEC_SELFRUN=1
  exec timeout -k 5 "$GT" bash "$0" "$@"
fi

ROOT=$(cd "$(dirname "$0")/../.." && pwd) || {
  printf '[%s] FAIL：无法解析仓库根\n' "$SPEC" >&2
  exit 1
}
GATE="$ROOT/.meta/gates/adr-verify.sh"
VERIFY="$ROOT/.agents/skills/write-adr/verify-note.sh"
# A6（归档封印门）：A1 在它缺失时 fail-closed（W1/U2）。夹具默认**在场**，否则"放行"类用例
# 会一律被拒；「A6 缺失」专项用例自己删掉它再验拒绝语义。
A6="$ROOT/.meta/gates/archive-verify.sh"
for f in "$GATE" "$VERIFY" "$A6"; do
  [ -f "$f" ] || {
    printf '[%s] FAIL：缺被测资产 %s\n' "$SPEC" "$f" >&2
    exit 1
  }
done

TMP=$(mktemp -d) || {
  printf '[%s] FAIL：mktemp -d 失败\n' "$SPEC" >&2
  exit 1
}
trap 'rm -rf "$TMP"' EXIT

FAIL=0
# U4（W3b）运行时计数：asserts = PASS_N + FAIL_N；REJECTS = **期望被拒/期望非零退出**的断言条数，
# 逐条在断言点累加（禁止手写常数——常数与真实断言数脱钩时，运行时契约就退化成又一个静态扫描）。
PASS_N=0
FAIL_N=0
REJECTS=0
fail() {
  printf 'FAIL  %s\n' "$*" >&2
  FAIL=1
  FAIL_N=$((FAIL_N+1))
}

# 造一个"已安装接线"的最小 git 仓：A1 + 判定真源 + 四态 notes 目录
new_repo() { # $1 = 目录名（在 $TMP 下）
  local d="$TMP/$1"
  mkdir -p "$d/.meta/gates" "$d/.agents/skills/write-adr" \
    "$d/.agents/notes/proposed/process" "$d/.agents/notes/implemented/process" \
    "$d/.agents/notes/rejected" "$d/.agents/notes/archived"
  cp "$GATE" "$d/.meta/gates/adr-verify.sh"
  cp "$A6" "$d/.meta/gates/archive-verify.sh"
  cp "$VERIFY" "$d/.agents/skills/write-adr/verify-note.sh"
  git -C "$d" -c init.defaultBranch=main init -q
  git -C "$d" config user.email spec@example.invalid
  git -C "$d" config user.name spec
  printf '%s\n' "$d"
}

# 写一个 ADR 样本（$1=仓 $2=相对路径 $3=正文）
write_adr() {
  mkdir -p "$1/$(dirname "$2")"
  printf '%s\n' "$3" >"$1/$2"
}

# 跑门：cwd 必须在被检仓内（A1 自行 cd 到 toplevel）
run_gate() { # $1=仓，余下=透传参数
  local d="$1"
  shift
  ( cd "$d" && bash .meta/gates/adr-verify.sh "$@" ) 2>&1
}

expect_accept() { # $1=用例名 $2=仓 [extra args]
  local name="$1" d="$2" out rc
  shift 2
  out=$(run_gate "$d" "$@") && rc=0 || rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "$name：门应放行，实得 exit $rc"
    printf '%s\n' "$out" | tail -n 3 | sed 's/^/      /' >&2
    return
  fi
  PASS_N=$((PASS_N+1))
  printf 'PASS  %s（exit 0）\n' "$name"
}

expect_reject() { # $1=用例名 $2=仓 [extra args]
  local name="$1" d="$2" out rc
  shift 2
  REJECTS=$((REJECTS+1))
  out=$(run_gate "$d" "$@") && rc=0 || rc=$?
  if [ "$rc" -eq 0 ]; then
    fail "$name：门应拒绝，实得 exit 0"
    printf '%s\n' "$out" | tail -n 3 | sed 's/^/      /' >&2
    return
  fi
  PASS_N=$((PASS_N+1))
  printf 'PASS  %s（exit %d）\n' "$name" "$rc"
}

expect_reject_with() { # $1=用例名 $2=仓 $3=拒绝文案正则（补救必须可执行）
  local name="$1" d="$2" pat="$3" out rc
  REJECTS=$((REJECTS+1))
  out=$(run_gate "$d") && rc=0 || rc=$?
  if [ "$rc" -eq 0 ]; then
    fail "$name：门应拒绝，实得 exit 0"
    printf '%s\n' "$out" | tail -n 3 | sed 's/^/      /' >&2
    return
  fi
  if ! printf '%s' "$out" | grep -qE "$pat"; then
    fail "$name：拒绝文案不含 /$pat/ → 补救不可执行"
    printf '%s\n' "$out" | tail -n 3 | sed 's/^/      /' >&2
    return
  fi
  PASS_N=$((PASS_N+1))
  printf 'PASS  %s（exit %d）\n' "$name" "$rc"
}

LEGAL_BODY='# Agent Note: 合法样本

Status: implemented

## Problem

样本：为证明门会放行而构造的合规 ADR。

## Decision

样本决定。

## Alternatives considered

- 样本备选（落选原因：只是样本）。

## Consequences

- 样本后果。'

# ---------- 1. 合法 ADR → 放行 ----------
R=$(new_repo legal)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-legal-sample.md "$LEGAL_BODY"
git -C "$R" add -A >/dev/null 2>&1
expect_accept "合法 ADR 放行" "$R"
# 带参模式：同一份合法 ADR 显式指定路径
expect_accept "合法 ADR 带参放行" "$R" .agents/notes/implemented/process/2026-10-29-legal-sample.md

# ---------- 2. 时态错位：proposed 下写现在时 ## Decision（判据 1.8）→ 拒绝 ----------
R=$(new_repo tense-drift)
write_adr "$R" .agents/notes/proposed/process/2026-10-29-tense-drift.md '# Agent Note: 时态错位

Status: proposed

## Problem

样本：未批准的提案伪装成已落地的决定。

## Decision

不该出现在 proposed 的现在时标题。

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_reject "时态错位（proposed + ## Decision）拒绝" "$R"

# ---------- 3. implemented 带提案时代标题（判据 1.8）→ 拒绝 ----------
R=$(new_repo proposal-era)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-proposal-era.md '# Agent Note: 提案时代标题

Status: implemented

## Problem

样本：迁移到 implemented 却没把 ## Proposal 改写为现在时。

## Proposal

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_reject "implemented 含 ## Proposal 拒绝" "$R"

# ---------- 4. Status 与所在目录不一致（判据 1.7）→ 拒绝 ----------
R=$(new_repo status-drift)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-status-drift.md '# Agent Note: Status 漂移

Status: proposed

## Problem

样本：Status 行与目录不一致。

## Decision

样本。

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_reject "Status 与目录不一致拒绝" "$R"

# ---------- 5. R6 TOCTOU：staged 后又在工作区改动 → 拒绝且文案可执行 ----------
R=$(new_repo toctou)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-toctou.md "$LEGAL_BODY"
git -C "$R" add -A >/dev/null 2>&1
printf '\n<!-- 暂存后又在工作区改了这一行，制造 TOCTOU -->\n' \
  >>"$R/.agents/notes/implemented/process/2026-10-29-toctou.md"
OUT=$(run_gate "$R") && RC=0 || RC=$?
if [ "$RC" -eq 0 ]; then
  fail "TOCTOU（staged 后工作区再改）应拒绝，实得 exit 0"
elif ! printf '%s' "$OUT" | grep -q 'ADR 有未暂存改动，请先 git add'; then
  fail "TOCTOU 拒绝文案缺「ADR 有未暂存改动，请先 git add」→ 补救不可执行"
  printf '%s\n' "$OUT" | tail -n 3 | sed 's/^/      /' >&2
else
  REJECTS=$((REJECTS+1))
  PASS_N=$((PASS_N+1))
  printf 'PASS  TOCTOU 拒绝且文案可执行（exit %d）\n' "$RC"
fi

# ---------- 6. R6 TOCTOU 反向：暂存非法 + 工作区改好但未 git add → 仍拒绝 ----------
# 这个方向才是 R6 真正保护的对象：将要提交的字节是**非法**的，工作区看起来已修好。
# 若门读工作区（TOCTOU 未防），非法 ADR 会带着"已修好"的工作区一起进主干。
R=$(new_repo toctou-reverse)
write_adr "$R" .agents/notes/proposed/process/2026-10-29-rev.md '# Agent Note: 暂存非法

Status: proposed

## Problem

样本：暂存区里是非法版本（时态错位）。

## Decision

不该出现在 proposed。'
git -C "$R" add -A >/dev/null 2>&1
write_adr "$R" .agents/notes/proposed/process/2026-10-29-rev.md '# Agent Note: 工作区已修好

Status: proposed

## Problem

样本：工作区合法，但没 git add。

## Proposal

将来时。

## Alternatives considered

- 样本。'
expect_reject_with "TOCTOU 反向（暂存非法/工作区合法）拒绝且文案可执行" "$R" \
  'ADR 有未暂存改动，请先 git add'

# ---------- 7. F9：符号链接 ADR（index 模式 120000）→ 拒绝 ----------
# ADR 必须是普通文件：符号链接让"被校验的字节"可指向工作区外内容（判定面可被换掉）。
# 断言强度说明：拒绝是**硬断言**（红相 driver）。实测（Wave-2）当前 A1 会放过
# symlink ADR：暂存 blob 是链接文本、`cmp` 读工作区解引用后是目标内容，两者必然不同，
# 但 A1 的 EOL 归一兜底（`git diff --quiet` 说"无差异"）把它当假阳性放行了。
# F9（A1 先查 `git ls-files -s` 模式 120000/160000）由 Executor 落地，落地前本 case 必然 FAIL。
R=$(new_repo symlink-adr)
write_adr "$R" legal-target.md "$LEGAL_BODY"
# 用 git 索引的 120000 模式构造 symlink 样本，不依赖 OS 的 ln -s 权限（Windows runner 默认
# 无 symlink 权限；A1 的 F9 判据只看 index 模式，故可跨平台证明同一拒绝语义）。
link_blob=$(printf '%s' '../../../../legal-target.md' | git -C "$R" hash-object -w --stdin)
git -C "$R" update-index --add --cacheinfo 120000,"$link_blob",.agents/notes/implemented/process/2026-10-29-link.md
OUT=$(run_gate "$R") && RC=0 || RC=$?
if [ "$RC" -eq 0 ]; then
  fail "符号链接 ADR 应拒绝，实得 exit 0（F9 未落地：ADR 必须是普通文件）"
  printf '%s\n' "$OUT" | tail -n 3 | sed 's/^/      /' >&2
elif printf '%s' "$OUT" | grep -qE '普通文件|符号链接|120000'; then
  REJECTS=$((REJECTS+1))
  PASS_N=$((PASS_N+1))
  printf 'PASS  符号链接 ADR 拒绝且文案指向"必须是普通文件"（exit %d）\n' "$RC"
else
  REJECTS=$((REJECTS+1))
  PASS_N=$((PASS_N+1))
  printf 'PASS  符号链接 ADR 已拒绝（exit %d）；WARN: 文案未指向"必须是普通文件"（F9 文案待补）\n' "$RC"
fi

# ---------- 8. 缺 ## Alternatives considered → 硬断言拒绝（判据 1.10，2026-10-29 起为硬判据） ----------
# 历史：本 case 原为"覆盖探针"——`## Alternatives considered` 是 notes/README 的强制契约，但判定真源
# verify-note.sh 的 1.1–1.9 里没有这一项，故只在真源覆盖时才断言拒绝，否则打 WARN 且不计入 PASS。
# 2026-10-29 起真源新增 1.10（revisions/accepted/2026-10-29-alternatives-criterion-1-10.md），
# 缺口闭合 → 本 case 从**探针升级为硬断言**：非法样本（只有 ## Problem + ## Decision）必须被拒，
# 且文案须含判据号 `1.10`（补救可执行 = 能定位真源条目）。仍不私设第二真值：断言的是"门会响"，
# 判据实现只有 verify-note.sh 一处。
R=$(new_repo missing-alternatives)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-missing-alt.md '# Agent Note: 缺备选节

Status: implemented

## Problem

样本：缺 ## Alternatives considered。

## Decision

样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_reject_with "缺 ## Alternatives considered 拒绝（1.10 硬判据，文案带判据号）" "$R" '1\.10'

# ---------- 9. 空场景一律放行：无暂存 ADR 变更 ----------
R=$(new_repo no-change)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-legal-sample.md "$LEGAL_BODY"
git -C "$R" add -A >/dev/null 2>&1
git -C "$R" commit -q -m init >/dev/null 2>&1
expect_accept "无暂存 ADR 变更放行" "$R"

# ---------- 10. 空场景一律放行：无 .agents/notes ----------
# 夹具同样带 A6：真实实例的 gates 是框架资产（A6 与 notes 无关），本 case 要证明的是
# 「没有决策记录制度时不越权」，不是「A6 缺失时也放行」——后者是 W1/U2 明确要堵的洞（见用例 17）。
R="$TMP/no-notes"
mkdir -p "$R/.meta/gates"
cp "$GATE" "$R/.meta/gates/adr-verify.sh"
cp "$A6" "$R/.meta/gates/archive-verify.sh"
git -C "$R" -c init.defaultBranch=main init -q
expect_accept "无 .agents/notes 放行" "$R"

# ---------- 11. 判据 1.7 补强：rejected 必须带一行理由（拒 → 补理由 → 放行） ----------
# 断言关键词与 tests/run.sh 场景 79 逐字一致（「缺一行理由」）：门禁侧镜像是同一契约的
# 第二执行面，两边文案漂移即等于两种判据。本 case 只证明"门会响"，判据实现仍在 verify-note.sh。
R=$(new_repo rejected-no-reason)
write_adr "$R" .agents/notes/rejected/process/2026-10-29-no-reason.md '# Agent Note: 否决无理由

Status: rejected

## Problem

样本：rejected 却没写为什么否决。

## Proposal

样本提案。

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_reject_with "rejected 缺一行理由拒绝（文案带「缺一行理由」）" "$R" '缺一行理由'
# 正向对照：同一行补理由（分隔符 — + 非空理由）→ 放行（证明判据不是"一律拒绝"）
write_adr "$R" .agents/notes/rejected/process/2026-10-29-no-reason.md '# Agent Note: 否决带理由

Status: rejected — 与 X 冲突

## Problem

样本：rejected 带一行理由。

## Proposal

样本提案。

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_accept "rejected 带一行理由放行" "$R"
# 负样本：**纯分隔符**不是理由——旧口径只数「非空白字节」，`——` 有 6 字节 → 被放行（实测漏洞）。
# 新口径：剥掉分隔符与空白/ASCII 标点/em dash 后，剩余正文须 ≥2 字节。
write_adr "$R" .agents/notes/rejected/process/2026-10-29-no-reason.md '# Agent Note: 只有分隔符

Status: rejected ——

## Problem

样本：Status 行只有一个双破折号，没有理由。

## Proposal

样本提案。

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_reject_with "rejected 只有分隔符（—— ）拒绝（文案带「缺一行理由」）" "$R" '缺一行理由'
# 正向对照：理由带句尾标点仍放行（证明确实是"剥标点后看正文"，不是"见标点就拒"）
write_adr "$R" .agents/notes/rejected/process/2026-10-29-no-reason.md '# Agent Note: 否决带理由与句号

Status: rejected — 与 X 冲突。

## Problem

样本：理由带句尾标点。

## Proposal

样本提案。

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_accept "rejected 理由带句尾标点放行" "$R"

# ---------- 12. 判据 1.8 补强：implemented 必须含 ## Decision；中文提案时代标题禁入 ----------
R=$(new_repo implemented-no-decision)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-no-decision.md '# Agent Note: 缺现在时 Decision

Status: implemented

## Problem

样本：迁移到 implemented 却没写现在时 ## Decision。

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_reject_with "implemented 缺 ## Decision 拒绝（文案带「缺 ## Decision」）" "$R" '缺 ## Decision'
# 中文提案时代标题：## Decision 在场也拒——标题语言不该成为绕过判据的后门（判据 1.8 中文等价禁入）
R=$(new_repo implemented-chinese-proposal-title)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-cn-title.md '# Agent Note: 中文提案标题残留

Status: implemented

## Problem

样本：迁移后正文里还留着 ## 验收。

## Decision

样本决定。

## 验收

样本验收条目。

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_reject_with "implemented 含中文提案时代标题拒绝（文案带「提案时代标题」）" "$R" '提案时代标题'
# 复合词同一语义：中文标题无词间空格，边界匹配（`([[:space:]]|$)`）会让 `## 验收清单` 过关——
# 故 CJK 分支按**前缀**匹配。本 case 是该收口的执行判据（不做它，前缀匹配退化回边界匹配即红）。
R=$(new_repo implemented-chinese-compound-title)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-cn-compound.md '# Agent Note: 中文复合提案标题残留

Status: implemented

## Problem

样本：迁移后正文里还留着 ## 验收清单（复合词，无空格）。

## Decision

样本决定。

## 验收清单

样本验收清单。

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_reject_with "implemented 含中文复合提案标题（## 验收清单）拒绝" "$R" '提案时代标题'

# ---------- 13. Wave-2 §D1：CJK 标点不得充作 rejected 理由 ----------
# 旧口径只剥 ASCII 标点 → `Status: rejected — 。` 有 3 字节，被当作"有理由"放行。
# 新口径剥掉 CJK 标点闭集后剩余正文须 ≥2 字节（两面同实现：verify-note.sh 的 reason_body_of）。
R=$(new_repo cjk-punct-reason)
write_adr "$R" .agents/notes/rejected/process/2026-11-09-cjk-punct.md '# Agent Note: 理由只有中文句号

Status: rejected — 。

## Problem

样本：rejected 的理由只有一个中文句号。

## Proposal

样本提案。

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_reject_with "rejected 理由只有中文句号拒绝（文案带「缺一行理由」）" "$R" '缺一行理由'
# 正向对照：真实理由带句末中文标点 → 放行（剥离不得误伤正文——逐个 UTF-8 序列剥，不按字节）
write_adr "$R" .agents/notes/rejected/process/2026-11-09-cjk-punct.md '# Agent Note: 理由带句末句号

Status: rejected — 与 X 冲突。

## Problem

样本：真实理由 + 句末标点。

## Proposal

样本提案。

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_accept "rejected 真实理由带句末中文标点放行" "$R"

# ---------- 14. Wave-2 §D2：围栏代码块内的标题不计入（1.8） ----------
R=$(new_repo fenced-decision)
write_adr "$R" .agents/notes/implemented/process/2026-11-09-fenced-decision.md '# Agent Note: Decision 只在围栏内

Status: implemented

## Problem

样本：把 ## Decision 塞进示例代码块骗过在场判据。

## 示例

```text
## Decision
what
```

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_reject_with "围栏内的 ## Decision 不算在场（文案带「缺 ## Decision」）" "$R" '缺 ## Decision'
# 正向对照：真标题在围栏外、围栏内只有示例 → 放行（围栏外的标题必须仍被认）
write_adr "$R" .agents/notes/implemented/process/2026-11-09-fenced-decision.md '# Agent Note: Decision 在围栏外

Status: implemented

## Problem

样本：围栏外有真标题，围栏内只有示例片段。

## Decision

what

```text
示例片段，不含标题语义
```

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_accept "围栏外 ## Decision + 围栏内示例放行" "$R"

# ---------- 15. Wave-2 §D2：未闭合围栏 → 其后全部视为围栏内（fail-closed） ----------
R=$(new_repo unclosed-fence)
write_adr "$R" .agents/notes/implemented/process/2026-11-09-unclosed.md '# Agent Note: 未闭合围栏

Status: implemented

## Problem

样本：围栏从不闭合，其后的标题都在围栏内。

```text
## Decision
what

## Alternatives considered
other'
git -C "$R" add -A >/dev/null 2>&1
expect_reject_with "未闭合围栏后的 ## Decision 不算在场（文案带「缺 ## Decision」）" "$R" '缺 ## Decision'

# ---------- 16. Wave-2 §D2：围栏内的 ## Alternatives considered 不计入（1.10） ----------
R=$(new_repo fenced-alternatives)
write_adr "$R" .agents/notes/proposed/process/2026-11-09-fenced-alt.md '# Agent Note: 备选节只在围栏内

Status: proposed

## Problem

样本：把 ## Alternatives considered 塞进示例代码块骗过 1.10。

## Proposal

样本提案。

```text
## Alternatives considered
other
```'
git -C "$R" add -A >/dev/null 2>&1
expect_reject_with "围栏内的 ## Alternatives considered 不算在场（文案带「缺 ## Alternatives considered」）" "$R" '缺 ## Alternatives considered'

# ---------- 17. W1/U2：A6 缺失 → A1 fail-closed（删掉门不能把封印从提交窗口里摘掉）----------
# 正控制先立：A6 在场 + 无暂存 ADR → 仍放行（证明下面的拒绝来自 A6 缺失，不是门变严格了）
R=$(new_repo a6-present-control)
expect_accept "A6 在场 + 无暂存 ADR 放行（正控制，不得回退）" "$R"
# 拒绝语义：删掉 A6 → 即便本次没有暂存 ADR 变更也必须非零（旧实现"缺失则优雅回退"正是被删的洞）
R=$(new_repo a6-missing)
rm -f "$R/.meta/gates/archive-verify.sh"
expect_reject_with "A6 缺失 → fail-closed 拒绝（文案点名 A6 + fail-closed）" "$R" 'A6 缺失.*fail-closed|fail-closed.*A6'
# 同样场景再点一次 A6 字样与补救可执行性（分两条断言，便于定位是"没拒"还是"没点名"）
if printf '%s' "$(run_gate "$R")" | grep -q 'A6'; then
  REJECTS=$((REJECTS+1))
  PASS_N=$((PASS_N+1))
  printf 'PASS  A6 缺失拒绝文案点名 A6\n'
else
  fail "A6 缺失拒绝文案未点名 A6（补救不可执行）"
fi
# 反向对照：A6 补回后同一棵树恢复放行（证明拒绝确由 A6 缺失造成）
cp "$A6" "$R/.meta/gates/archive-verify.sh"
expect_accept "A6 缺失用例：A6 补回后恢复放行（拒绝确由 A6 缺失造成）" "$R"

# 同族第二形态：A6 不是被删除，而是被**清空/换成不判封印的空壳**（`> A6` 一行即可）。
# 判据 = A6 的 check 输出必须带「归档封印」判定标记；缺标记的 rc=0 不算"通过"，算"没判过"。
R=$(new_repo a6-emptied)
: > "$R/.meta/gates/archive-verify.sh"
expect_reject_with "A6 清空（0 字节）→ fail-closed 拒绝（文案点名 A6 不可判定）" "$R" 'A6.*不可判定|不可判定.*fail-closed'
printf '#!/usr/bin/env bash\nexit 0\n' > "$R/.meta/gates/archive-verify.sh"
expect_reject_with "A6 换成只 exit 0 的假门（无判定标记）→ 同样拒绝" "$R" 'A6.*fail-closed|fail-closed.*A6'
cp "$A6" "$R/.meta/gates/archive-verify.sh"
expect_accept "A6 清空用例：A6 补回后恢复放行" "$R"

# ---------- 18. W2a/U3：删除决策记录必须同提交入册简化记录 ----------
# A1 只判「入册事实」（有无同提交的 simplification 记录）；1.11 的形状（复活条件 + 检索收据）
# 仍由真源 verify-note.sh 判——本 spec 同时证明这两层各自会响、且合法组合会放行。
COMMIT_AS=(git -c user.name=spec -c user.email=spec@example.invalid)
spec_commit() { # $1=仓 $2=说明
  ( cd "$1" && "${COMMIT_AS[@]}" add -A >/dev/null 2>&1 && "${COMMIT_AS[@]}" commit -q -m "$2" >/dev/null 2>&1 )
}
write_simpl_note() { # $1=仓 [$2=--no-reintroduce]
  local d="$1" mode="${2:-}"
  mkdir -p "$d/.agents/notes/implemented/simplification"
  {
    printf '# Agent Note: 移除夹具决策（简化）\n\nStatus: implemented\n\n## Decision\n\n删掉夹具决策，能力由简化 note 接管。\n\n## Alternatives considered\n\n- 保留并标注过时：否决，过时决策会挤掉当前事实。\n\n## Removed surface\n\n- `.agents/notes/implemented/process/2026-10-29-to-remove.md`\n\n- 检索收据：rg --fixed-strings 2026-10-29-to-remove .agents/notes\n'
    if [ "$mode" != "--no-reintroduce" ]; then
      printf '\n## Reintroduction conditions\n\n若该决策重新成为当前事实，把它按 implemented 重新入册。\n'
    fi
  } > "$d/.agents/notes/implemented/simplification/2026-10-30-remove-sample.md"
}

# ① 删 ADR 且无同提交简化 note → 拒绝（A1 自己的入册判据）
R=$(new_repo rm-adr-no-note)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-to-remove.md "$LEGAL_BODY"
spec_commit "$R" base
git -C "$R" rm -q .agents/notes/implemented/process/2026-10-29-to-remove.md >/dev/null 2>&1
expect_reject_with "删除 ADR 而无简化 note → 拒绝（文案点名 simplification）" "$R" 'simplification'
if printf '%s' "$(run_gate "$R")" | grep -q '移除本身是一次决策'; then
  REJECTS=$((REJECTS+1))
  PASS_N=$((PASS_N+1))
  printf 'PASS  删除 ADR 拒绝文案声明「移除本身是一次决策」\n'
else
  fail "删除 ADR 拒绝文案缺「移除本身是一次决策」（理由不可见）"
fi

# ② 删 ADR + 同提交合法简化 note（含复活条件 + 检索收据）→ 放行
R=$(new_repo rm-adr-with-note)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-to-remove.md "$LEGAL_BODY"
spec_commit "$R" base
git -C "$R" rm -q .agents/notes/implemented/process/2026-10-29-to-remove.md >/dev/null 2>&1
write_simpl_note "$R"
git -C "$R" add -A >/dev/null 2>&1
expect_accept "删除 ADR + 同提交简化 note（含复活条件/检索收据）放行" "$R"

# ③ 删 ADR + 简化 note 缺 ## Reintroduction conditions → 拒绝（由真源 1.11 判，A1 不复刻）
R=$(new_repo rm-adr-note-no-reintro)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-to-remove.md "$LEGAL_BODY"
spec_commit "$R" base
git -C "$R" rm -q .agents/notes/implemented/process/2026-10-29-to-remove.md >/dev/null 2>&1
write_simpl_note "$R" --no-reintroduce
git -C "$R" add -A >/dev/null 2>&1
expect_reject_with "删除 ADR + 简化 note 缺 ## Reintroduction conditions → 拒绝（1.11）" "$R" '缺 ## Reintroduction conditions'

# ⑤ 生命周期迁移（同 basename 的 D+A）**不是删除**：新文件已进 PATHS 由真源校验 → 放行
R=$(new_repo rm-adr-migration)
write_adr "$R" .agents/notes/proposed/architecture/2026-10-29-migrate.md '# Agent Note: 待迁移提案

Status: proposed

## Problem

样本。

## Proposal

样本提案。

## Alternatives considered

- 样本。'
spec_commit "$R" base
git -C "$R" rm -q .agents/notes/proposed/architecture/2026-10-29-migrate.md >/dev/null 2>&1
write_adr "$R" .agents/notes/implemented/architecture/2026-10-29-migrate.md '# Agent Note: 迁移后

Status: implemented

## Decision

样本决定。

## Alternatives considered

- 样本。'
git -C "$R" add -A >/dev/null 2>&1
expect_accept "生命周期迁移（同 basename 的 D+A）不算删除，不要求入册简化记录" "$R"

# ⑥ 入册载体必须是真决策记录：simplification/README.md 不算
R=$(new_repo rm-adr-readme-carrier)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-to-remove.md "$LEGAL_BODY"
spec_commit "$R" base
git -C "$R" rm -q .agents/notes/implemented/process/2026-10-29-to-remove.md >/dev/null 2>&1
write_adr "$R" .agents/notes/implemented/simplification/README.md '# 简化记录目录说明

本目录放简化记录。'
git -C "$R" add -A >/dev/null 2>&1
expect_reject_with "simplification/README.md 不是决策记录 → 仍拒绝（目录说明不能充当入册载体）" "$R" 'simplification'

# ④ 带参模式语义不变：指定路径仍只判给定文件（删除项不参与）
R=$(new_repo rm-adr-argmode)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-keep.md "$LEGAL_BODY"
spec_commit "$R" base
git -C "$R" rm -q .agents/notes/implemented/process/2026-10-29-keep.md >/dev/null 2>&1
write_adr "$R" .agents/notes/implemented/process/2026-10-29-other.md "$LEGAL_BODY"
git -C "$R" add -A >/dev/null 2>&1
expect_accept "带参模式不受删除入册判据影响（只判给定文件）" "$R" .agents/notes/implemented/process/2026-10-29-other.md

# ⑦ 带参模式的未知选项必须 fail-closed（B0xx：早先 `--x` 被当"非 ADR 宽参"跳过并以 0 退出，
#    等于给 pre-commit 负样本开 fail-open 后门——pre-commit.spec.sh 在 HEAD 即红）。
R=$(new_repo argmode-unknown-flag)
write_adr "$R" .agents/notes/implemented/process/2026-10-29-legal-flag.md "$LEGAL_BODY"
spec_commit "$R" base
out=$(run_gate "$R" --non-existent-illegal-flag-test-fail) && rc=0 || rc=$?
REJECTS=$((REJECTS+1))
if [ "$rc" -eq 0 ]; then
  fail "未知选项 --non-existent-illegal-flag-test-fail 应被拒绝，实得 exit 0（fail-open）"
else
  PASS_N=$((PASS_N+1))
  printf 'PASS  %s（exit %d）\n' "带参模式未知选项 fail-closed" "$rc"
fi
# 反向对照：同一份仓 + 合法相对路径仍放行（证明不是"带参一律拒"）
expect_accept "带参模式未知选项拒绝后，合法路径仍放行" "$R" .agents/notes/implemented/process/2026-10-29-legal-flag.md

if [ "$FAIL" -ne 0 ]; then
  printf '[%s] 未通过：门禁的拒绝/放行语义与预期不符（见上方 FAIL）\n' "$SPEC" >&2
  exit 1
fi
# U4（W3b）运行时契约：**成功路径的最后一行**。asserts = 本 spec 自身 PASS+FAIL；
# rejects = 期望被拒/期望非零退出的断言条数（逐断言累加，不是手写的常数）。
printf '[%s] 全部通过：拒绝语义 + 放行语义 + TOCTOU 双向 + 非普通文件 + 1.10 缺备选节 + 1.7 rejected 理由（含 CJK 标点）+ 1.8 ## Decision/中文提案标题（含复合词）+ 围栏感知（1.8/1.10）+ A6 缺失/被清空/被换成假门 → fail-closed（含 A6 在场正控制与补回反向对照）+ 删除 ADR 必须同提交入册简化记录（无 note 拒 / 有合法 note 放 / 缺复活条件由 1.11 拒 / 带参模式不受影响 / 生命周期迁移不算删除 / README 不算入册载体） + 带参模式未知选项 fail-closed（含合法路径反向对照）均已证明（exit 0）\n' "$SPEC"
printf '##SPEC asserts=%s rejects=%s\n' "$((PASS_N + FAIL_N))" "$REJECTS"
exit 0
PONYGO_EOF
  # 已有但丢执行位（如经 Windows/zip 转手）→ 补回；A1/A2/A4 是框架不可变资产，改权限不改字节
  [ -x "$META_DIR/gates/adr-verify.spec.sh" ] || chmod +x "$META_DIR/gates/adr-verify.spec.sh" 2>/dev/null || true
  gate_asset_put "$META_DIR/gates/ci-verify.sh" 755 "A4 ci-verify.sh" <<'PONYGO_EOF'
#!/usr/bin/env bash
# ============================================================
# ci-verify.sh —— forge 无关的全树门（门禁资产 A4）
#
# 为什么需要它：CI 平台是外壳，门禁逻辑本体必须在本仓内**真实可执行**。
# 于是把"远端层要跑的检查"抽成本脚本：
#   - GitHub 由 10 行适配器 `.github/workflows/ponygo-governance.yml` 调它；
#   - GitLab / Jenkins / Drone / Azure / Bitbucket 在自己的流水线里加一行同样调用即可；
#   - 本地也能直接 `bash .meta/gates/ci-verify.sh` 复现远端结论（不用开 PR 才知道）。
# 平台适配器是薄壳（A5 不进宇宙表），门禁本体在这里（A4 恒生成、进宇宙表）。
#
# 四段：
#   1) 全树 ADR 格式（判定真源 verify-note.sh 无参模式：1.1–1.11，含 1.9 文档有家、1.10 备选节
#      与 1.11 负空间形状 / 重引入条件）
#   2) 暂存区门的负样本 spec（证明 A1 会拒绝非法样本——门禁自证，非产品检查）
#   3) 归档 SHA-256 封印（A6 check + A7 负样本自检）——缺 A6/A7 时 **fail-closed**（exit 1），
#      不静默跳过：全树兜底门缺件 = 封印无人看守，按「未验证不得计为 PASS」处理。
#   4) 引用残留（A8 no-residue.sh + A9 自检）——**缺件不失败**（A8/A9 属实例登记类门：清单不存在
#      = 无可判定项，门自己打印跳过并 exit 0），但文件在场就按真实退出码判，不得「在场但跳过」。
#
# 参数：本脚本零旗标（runner 直接调）；**未知参数一律 exit 1**（fail-closed）——静默忽略参数会让
#       `bash ci-verify.sh --strict` 这类误用变成「跑了、全绿」的假证据。`-h|--help` 打印用法后 exit 0。
#
# 约定：本目录脚本一律 `chmod +x`（非可执行钩子会被 git 静默忽略，判据会假达标）。
# 只读：不写仓库任何文件。
# ============================================================
set -u

ROOT=$(cd "$(dirname "$0")/../.." && pwd) || {
  echo "ci-verify: 无法解析仓库根" >&2
  exit 1
}
cd "$ROOT" || exit 1

for a in "$@"; do
  case "$a" in
    -h|--help)
      printf '%s\n' '用法：bash .meta/gates/ci-verify.sh    （零旗标；四段：全树 ADR 格式 / 暂存区门自检 / 归档封印 / 引用残留）' \
        '退出码：0 全部通过；1 任一段 FAIL 或参数错误。'
      exit 0 ;;
    *)
      printf 'ci-verify: FAIL 未知参数：%s（本脚本零旗标；--help 看用法）\n' "$a" >&2
      exit 1 ;;
  esac
done

fail=0

echo "== [1/4] 全树 ADR 格式（verify-note.sh，1.1–1.11）=="
if ! bash .agents/skills/write-adr/verify-note.sh; then
  echo "ci-verify: FAIL 全树 ADR 格式门未通过 → 逐项修 FAIL 后重跑" >&2
  fail=1
fi

echo "== [2/4] 暂存区门负样本 spec（adr-verify.spec.sh）=="
# 分开捕获真实退出码与输出：SKIPPED + 0 同样是未验证，不得被 ! 改写后洗成通过。
spec_out=$(bash .meta/gates/adr-verify.spec.sh 2>&1); spec_rc=$?
printf '%s\n' "$spec_out"
if [ "$spec_rc" -ne 0 ] || ! printf '%s\n' "$spec_out" | grep -qF '[adr-verify.spec] 全部通过'; then
  echo "ci-verify: FAIL 门禁自检未通过（exit $spec_rc；缺 A2 精确完成标记即未验证）" >&2
  fail=1
fi

echo "== [3/4] 归档封印（archive-verify.sh check + archive-verify.spec.sh）=="
if [ ! -f .meta/gates/archive-verify.sh ]; then
  echo "ci-verify: FAIL 第 3 段缺资产 .meta/gates/archive-verify.sh（fail-closed：缺件不得静默跳过）→ 跑 'ponygo init --repair-skeleton' 补齐" >&2
  fail=1
elif ! bash .meta/gates/archive-verify.sh check; then
  echo "ci-verify: FAIL 归档封印未通过（归档件被改动或未封印）→ 恢复原字节，或按 append-only 跑架构封印追加（archive-verify.sh seal）" >&2
  fail=1
fi
if [ ! -f .meta/gates/archive-verify.spec.sh ]; then
  echo "ci-verify: FAIL 第 3 段缺资产 .meta/gates/archive-verify.spec.sh（fail-closed：缺件不得静默跳过）→ 跑 'ponygo init --repair-skeleton' 补齐" >&2
  fail=1
else
  archive_spec_out=$(bash .meta/gates/archive-verify.spec.sh 2>&1); archive_spec_rc=$?
  printf '%s\n' "$archive_spec_out"
  if [ "$archive_spec_rc" -ne 0 ] || ! printf '%s\n' "$archive_spec_out" | grep -qF '== archive-verify.spec：通过（5 类负样本 + 1 合法样本全部符合预期）=='; then
    echo "ci-verify: FAIL 归档封印门自检未通过（exit $archive_spec_rc；缺 A7 精确完成标记即未验证）" >&2
    fail=1
  fi
fi

echo "== [4/4] 引用残留（no-residue.sh + no-residue.spec.sh）=="
# 缺件只提示、不失败：A8/A9 属「实例登记」类门（登记什么被删名字由人写清单），
# 与 A6/A7 的「封印无人看守即安全洞」不同类——没登记不等于有残留。
if [ -f .meta/gates/no-residue.sh ]; then
  if ! bash .meta/gates/no-residue.sh; then
    echo "ci-verify: FAIL 引用残留门未通过（清单登记的被删名字仍能被检索到）→ 清残留，或确认无需再守后移除该条登记" >&2
    fail=1
  fi
else
  echo "ci-verify: 提示 第 4 段缺资产 .meta/gates/no-residue.sh（不失败：A8 属实例登记类门；需要时跑 'ponygo init --repair-skeleton' 补齐）"
fi
if [ -f .meta/gates/no-residue.spec.sh ]; then
  nr_spec_out=$(bash .meta/gates/no-residue.spec.sh 2>&1); nr_spec_rc=$?
  printf '%s\n' "$nr_spec_out"
  if [ "$nr_spec_rc" -ne 0 ] || ! printf '%s\n' "$nr_spec_out" | grep -qF '== no-residue.spec：通过'; then
    echo "ci-verify: FAIL 残留门自检未通过（exit $nr_spec_rc；缺 A9 精确完成标记即未验证）" >&2
    fail=1
  fi
else
  echo "ci-verify: 提示 第 4 段缺资产 .meta/gates/no-residue.spec.sh（不失败：A8/A9 属实例登记类门；需要时跑 'ponygo init --repair-skeleton' 补齐）"
fi

if [ "$fail" -ne 0 ]; then
  echo "ci-verify: 未通过（见上方 FAIL）" >&2
  exit 1
fi
echo "ci-verify: 通过（四段：全树 ADR 格式 + 暂存区门自检 + 归档封印 + 引用残留）"
exit 0
PONYGO_EOF
  # 已有但丢执行位（如经 Windows/zip 转手）→ 补回；A1/A2/A4 是框架不可变资产，改权限不改字节
  [ -x "$META_DIR/gates/ci-verify.sh" ] || chmod +x "$META_DIR/gates/ci-verify.sh" 2>/dev/null || true

  gate_asset_put "$META_DIR/gates/archive-verify.sh" 755 "A6 archive-verify.sh" <<'PONYGO_EOF'
#!/usr/bin/env bash
# ============================================================
# archive-verify.sh —— 归档 SHA-256 封印门（门禁资产 A6）
#
# 用法（位置子命令，零旗标）：
#   bash .meta/gates/archive-verify.sh            # 无参 = check
#   bash .meta/gates/archive-verify.sh check      # 校验封印（只读）
#   bash .meta/gates/archive-verify.sh seal       # 追加新封印（唯一写入路径）
#   旗标形态（--check / --seal / -c / -s）一律按未知输入拒绝（exit 1）。
#
# manifest：`.agents/notes/archived/manifest.sha256`，纯文本**追加式**，每行
#   `<64hex><空格><空格><仓库相对路径>`（= `sha256sum` 原生格式；十六进制必须小写）。
#
# check（只读）：manifest 登记集 ↔ 归档实体集（`archived/` 下**递归** `*.md`，排除
#   basename 为 `README.md` / `AGENTS.md` 的文件；归档区内**任何符号链接**（含**目录**符号链接）
#   与 `$ARCH` 自身是符号链接的情形一律拒绝——目录 symlink 会让 `find` 完全看不见其中的 `.md`，
#   文件 symlink 会换掉被校验的字节来源）双向一致：
#     - 归档件哈希不符（封印后被改一字节）/ 归档件未封印（manifest 缺条目）/
#       孤儿条目（manifest 有、磁盘无）/ 重复条目 / 行格式非法（含注释行）→ exit 1；
#     - 无 archived 目录、空目录、空 manifest → exit 0（门禁只对"真的归档了"负责，
#       不替实例决定要不要归档）。
# seal（唯一写入）：先按 check 的**全部**判据校验既有条目（append-only：既有行绝不重写、
#   不排序、不删除），再只为缺失条目追加新行：
#     - 既有条目被改动（哈希不符/孤儿/重复/非法）→ 拒绝且**零写入**（不得把篡改洗白）；
#     - 新条目要求该归档件的 `Status:` 首词 ∈ {implemented, archived}（**来源代理判据**：
#       `archived/` 下合法的 archived 态同样可封印；proposed / rejected 仍拒）。
#       已知局限：不做 git rename 溯源（只允许 implemented → archived 的 `git mv`），靠 review
#       与该判据兜底；
#     - 写入是**原子替换**（临时文件 = 旧字节前缀 + 新块，同目录 mv）：追加被截断留下半截行的
#       死锁红在此不可能发生——要么旧 manifest 完整、要么新 manifest 完整；
#     - 全一致态再 seal = 追加 0 条、manifest 字节不变（幂等）。
#
# 退出码：0 = 通过 / 已追加；1 = 拒绝。只允许 0/1。
# 并发（A6-24 / NFR concurrency_lock）：seal 的 read→判定→append 整段在互斥锁内（flock 优先，
#   退化为目录原子锁），获锁后重新 scan；check 只读不加锁。
# 诚实边界（A6 的威胁模型）：封印拦的是"归档件被改动而 manifest 未同步"。若有人**同时**改归档件
#   与 manifest 行，纯内容校验无法分辨（没有 git 前缀校验就没有历史真值）——那道防线属 review 与
#   CI 的可追溯性，不由本脚本冒充。
# 只读纪律（C3）：check 不写仓库任何文件、不执行任何仓库脚本（只做 sha256 比对与文本解析）；
#   seal 只追加 manifest，中间文件走 `mktemp`（系统临时目录），仓库内不留 `.tmp` / `.new` 残留。
# 零依赖（C4）：bash + GNU 用户态（sha256sum / find / awk / sed）；不引入 jq / python。
# ============================================================
set -u

PROG=archive-verify
ARCH=".agents/notes/archived"
MANIFEST="$ARCH/manifest.sha256"
MANIFEST_REL="$MANIFEST"

ROOT=$(cd "$(dirname "$0")/../.." 2>/dev/null && pwd) || {
  printf '[%s] FAIL：无法解析仓库根（本脚本须位于 <repo>/.meta/gates/）\n' "$PROG" >&2
  exit 1
}
cd "$ROOT" || {
  printf '[%s] FAIL：无法进入仓库根 %s\n' "$PROG" "$ROOT" >&2
  exit 1
}

usage() {
  printf '[%s] 用法：bash .meta/gates/archive-verify.sh [check|seal]\n' "$PROG" >&2
  printf '  check （默认）校验归档封印；只读，不写仓库任何文件\n' >&2
  printf '  seal          为未封印的归档件追加 manifest 行（append-only，不重写既有行）\n' >&2
  printf '  零旗标：不接受 --check / --seal / -c / -s 等旗标形态\n' >&2
}

if [ "$#" -gt 1 ]; then
  printf '[%s] FAIL：多余参数（只接受一个位置子命令 check|seal）\n' "$PROG" >&2
  usage
  exit 1
fi
MODE="${1:-check}"
case "$MODE" in
  check | seal) ;;
  *)
    printf '[%s] FAIL：未知输入：%s\n' "$PROG" "$MODE" >&2
    usage
    exit 1
    ;;
esac

FAILS=0
fail() {
  printf '[%s] FAIL：%s\n' "$PROG" "$*" >&2
  FAILS=$((FAILS + 1))
}

# 归档实体集 B：archived 下递归 *.md，排除 basename README.md / AGENTS.md（任意深度）
# 输出仓库相对路径（find 的打印前缀即 `.agents/notes/archived/...`），字典序稳定。
list_archived() {
  [ -d "$ARCH" ] || return 0
  find "$ARCH" -type f -name '*.md' ! -name 'README.md' ! -name 'AGENTS.md' -print 2>/dev/null |
    LC_ALL=C sort
}

# `$ARCH` 下的**所有**符号链接（-type l，不按名字过滤——**目录**符号链接同样致命）：
# 归档区的语义是"冻结的普通文件树"。任何符号链接都会让"被校验的字节/被枚举的集合"指向
# 仓库外或别处：文件 symlink 换掉内容来源；**目录 symlink** 更狠——`find` 默认不跟随，
# 于是 `find -type f -name '*.md'` 完全看不见链接目录里的 `.md`（未封印件凭空隐身），
# 而它们的可见性又随目标目录变化。故一律拒绝（C3 / F9 同源的诚实边界）。
list_archived_symlinks() {
  [ -d "$ARCH" ] || return 0
  find "$ARCH" -type l -print 2>/dev/null | LC_ALL=C sort
}

scan_symlinks() {
  local f rc=0 kind=""
  # 归档根本身是符号链接：整个判定面都在仓库外 → 直接拒绝（dir/file 都不放行）
  if [ -L "$ARCH" ]; then
    fail "归档目录是符号链接（拒绝：判定面被指向仓库外，'$ARCH' 必须是仓库内的普通目录）→ 换回普通目录后重跑"
    return 1
  fi
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if [ -d "$f" ]; then kind="目录"; else kind="文件"; fi
    fail "归档区含符号链接（$kind 链接；拒绝：链接目标可被换掉，被校验/枚举的字节不是仓库内内容）→ 换成真实$kind后重跑：$f"
    rc=1
  done < <(list_archived_symlinks)
  return "$rc"
}

sha_of() { sha256sum "$1" 2>/dev/null | awk '{print $1}'; }

# 路径必须是**仓库相对**且落在归档目录内、不得越界
path_ok() {
  case "$1" in
    /*) return 1 ;;
    .. | ../* | */.. | */../*) return 1 ;;
  esac
  case "$1" in
    "$ARCH"/*) return 0 ;;
    *) return 1 ;;
  esac
}

# 扫描 manifest（check 与 seal 共用同一套判据；唯一实现）
# 结果：SEEN（换行包裹 + 换行分隔的已登记路径，供"是否已登记"查询）
# 返回：0 = 全部条目自洽；1 = 存在格式/重复/孤儿/哈希不符
SEEN='
'
manifest_scan() {
  local line h p n=0 rc=0 real
  SEEN='
'
  [ -f "$MANIFEST" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    # CRLF 容忍：core.autocrlf=true 的检出会让行尾带 \r；读取时归一，写入恒为 LF。
    line="${line%$'\r'}"
    # 空行（含仅空白行）忽略，不参与判定（A6-8）
    case "$line" in
      *[![:space:]]*) ;;
      *) continue ;;
    esac
    if ! [[ "$line" =~ ^([0-9a-f]{64})\ \ (.+)$ ]]; then
      fail "manifest 格式非法（第 $n 行；期望 <64hex><空格><空格><仓库相对路径>，十六进制须小写；不支持注释行）：$line"
      rc=1
      continue
    fi
    h="${BASH_REMATCH[1]}"
    p="${BASH_REMATCH[2]}"
    if ! path_ok "$p"; then
      fail "manifest 条目路径非法（第 $n 行；须为 $ARCH/ 下的仓库相对路径，不得越界）：$p"
      rc=1
      continue
    fi
    case "$SEEN" in
      *"
$p
"*)
        fail "manifest 重复条目（同一路径登记了多次）：$p"
        rc=1
        continue
        ;;
    esac
    SEEN="$SEEN$p
"
    if [ ! -f "$p" ]; then
      fail "manifest 孤儿条目（manifest 有、磁盘无）：$p"
      rc=1
      continue
    fi
    real=$(sha_of "$p")
    if [ -z "$real" ] || [ "$real" != "$h" ]; then
      fail "归档件哈希不符（封印后被改动；期望 ${h}，实得 ${real:-<不可读>}）：$p"
      rc=1
      continue
    fi
  done <"$MANIFEST"
  return "$rc"
}

is_seen() { # <path> → 0 = 已登记
  case "$SEEN" in
    *"
$1
"*) return 0 ;;
  esac
  return 1
}

# 未封印：归档实体集 B 中有、manifest 登记集 A 中无
scan_unsealed() {
  local f rc=0
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if is_seen "$f"; then continue; fi
    fail "归档件未封印（manifest 缺条目）：$f"
    rc=1
  done < <(list_archived)
  return "$rc"
}

do_check() {
  printf '== 归档封印校验（%s）==\n' "$MANIFEST_REL"
  local rc=0
  if [ -L "$ARCH" ]; then
    fail "归档目录是符号链接（拒绝：判定面被指向仓库外，'$ARCH' 必须是仓库内的普通目录）→ 换回普通目录后重跑"
    printf '[%s] 拒绝：归档目录是符号链接（见上）→ 恢复为仓库内普通目录后重跑 check\n' "$PROG" >&2
    exit 1
  fi
  if [ ! -d "$ARCH" ]; then
    if arch_deleted_vs_head; then
      fail "归档目录被删除（HEAD 有归档内容、工作区 ${ARCH} 已不存在；拒绝：归档是冻结资产，整块删除必须显式裁决）→ 恢复该目录（git checkout -- ${ARCH}），或确有裁决时用 'git commit --no-verify' 提交该删除并同步删除 manifest"
      printf '[%s] 拒绝：归档目录被删除（见上）→ 恢复目录后重跑 check\n' "$PROG" >&2
      exit 1
    fi
    printf '无归档件（目录 %s 不存在；0 条）—— 无需封印校验\n' "$ARCH"
    printf '== 归档封印：通过（无归档）==\n'
    exit 0
  fi
  manifest_scan || rc=1
  scan_symlinks || rc=1
  scan_unsealed || rc=1
  if [ "$rc" -ne 0 ] || [ "$FAILS" -ne 0 ]; then
    printf '[%s] 拒绝：归档封印不自洽（见上方 FAIL 行）→ 归档件被改动则恢复原字节；未封印件则跑 bash .meta/gates/archive-verify.sh seal\n' "$PROG" >&2
    exit 1
  fi
  local n=0
  while IFS= read -r _; do n=$((n + 1)); done < <(list_archived)
  if [ "$n" -eq 0 ]; then
    printf '无归档件（0 条）—— 无需封印校验\n'
  else
    printf '通过：%s 条归档件与 manifest 逐一一致（sha256）\n' "$n"
  fi
  printf '== 归档封印：通过 ==\n'
  exit 0
}

# 归档目录整体消失的检测（可选加固）：git 可用、HEAD 里确有归档内容、而工作区 `$ARCH` 已不存在
# → 这是"整块归档被删"，不是"从没归档过"。判据只读 git（`ls-tree`），不执行仓库脚本；
# 非 git 仓 / 新仓（HEAD 无归档记录）→ 返回 1，走"无归档 → exit 0"的老路径。
arch_deleted_vs_head() {
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 1
  git rev-parse --verify HEAD >/dev/null 2>&1 || return 1
  [ -n "$(git ls-tree -r --name-only HEAD -- "$ARCH" 2>/dev/null)" ] && return 0
  return 1
}

status_first_word() { # <文件> → Status: 的首词（无 Status 行则空）
  sed -n 's/^Status:[[:space:]]*//p' "$1" 2>/dev/null | head -n1 | awk '{print $1}'
}

# ---------- seal 的互斥锁（read → 判定 → append 必须串行） ----------
# 两个并发 seal 会各自读到"未登记"并各追加同一行 → manifest 重复条目，随后 check 报重复
# （门禁自伤：封印门被自己的写路径弄红）。故整个「scan → 判定 → append」段落在锁内完成，且
# **获锁后重新 scan**（锁外读到的一切都已过期）。
# 锁位置优先级：① `flock`（可用且有 .git）→ `.git/ponygo-seal.lock`（不进工作区、不进版本库）；
#               ② 否则 `$ARCH/.manifest.lock` **目录原子锁**（mkdir 的原子性）+ 超时 + trap 清理。
# check 不加锁（只读，不加锁也就不会被锁拖慢/被残留锁卡住）。
SEAL_LOCK_FD=""
SEAL_LOCK_DIR=""
SEAL_TMP_FILE=""
seal_unlock() {
  if [ -n "${SEAL_TMP_FILE:-}" ]; then
    rm -f "$SEAL_TMP_FILE" 2>/dev/null || true
    SEAL_TMP_FILE=""
  fi
  if [ -n "${SEAL_LOCK_FD:-}" ]; then
    # 只关 fd 9，**不得**追加 `2>/dev/null`：`exec` 的重定向会永久作用于当前 shell，
    # 之后所有诊断（含锁超时）都会被吞掉，seal 变成"返回 1 但零诊断"。
    exec 9>&-
    SEAL_LOCK_FD=""
  fi
  if [ -n "${SEAL_LOCK_DIR:-}" ]; then
    rmdir "$SEAL_LOCK_DIR" 2>/dev/null || rm -rf "$SEAL_LOCK_DIR" 2>/dev/null || true
    SEAL_LOCK_DIR=""
  fi
  return 0
}
seal_lock() {
  local lf="$ROOT/.git/ponygo-seal.lock" i=0
  if command -v flock >/dev/null 2>&1 && [ -d "$ROOT/.git" ]; then
    if ! { exec 9>>"$lf"; } 2>/dev/null; then
      printf '[%s] FAIL：无法创建锁文件 %s（权限/磁盘/只读挂载）→ 检查 .git 目录可写后重跑 seal\n' "$PROG" "$lf" >&2
      return 1
    fi
    if ! flock -w 10 9; then
      exec 9>&-
      printf '[%s] FAIL：等待归档封印锁超时（%s 被占用 >10s）→ 确认没有并发 seal 后重跑\n' "$PROG" "$lf" >&2
      return 1
    fi
    SEAL_LOCK_FD=9
    return 0
  fi
  # 无 flock（或无 .git）：目录原子锁（mkdir 成功即获锁；失败即被占用）
  SEAL_LOCK_DIR="$ARCH/.manifest.lock"
  if [ ! -d "$ARCH" ]; then
    # 无归档目录 = 没有任何可封印的文件；不加锁也不建目录，直接走"追加 0 条"路径
    SEAL_LOCK_DIR=""
    return 0
  fi
  while ! mkdir "$SEAL_LOCK_DIR" 2>/dev/null; do
    i=$((i + 1))
    if [ "$i" -ge 100 ]; then
      SEAL_LOCK_DIR=""
      printf '[%s] FAIL：等待归档封印锁超时（%s 被占用约 10s）→ 若无 seal 在跑，该锁目录是异常退出残留，手工删除后重跑\n' "$PROG" "$ARCH/.manifest.lock" >&2
      return 1
    fi
    sleep 0.1 2>/dev/null || sleep 1
  done
  return 0
}
seal_lock_traps() {
  trap 'seal_unlock' EXIT
  trap 'seal_unlock; trap - EXIT INT TERM; exit 130' INT
  trap 'seal_unlock; trap - EXIT INT TERM; exit 143' TERM
}

do_seal() {
  printf '== 归档封印追加（%s）==\n' "$MANIFEST_REL"
  # 0a) 归档根不得是符号链接：判定面被指向仓库外时，任何"追加"都可能写进非预期目录
  if [ -L "$ARCH" ]; then
    fail "归档目录是符号链接（拒绝：判定面被指向仓库外，'$ARCH' 必须是仓库内的普通目录）→ 换回普通目录后重跑"
    printf '[%s] 拒绝：归档目录是符号链接（见上）→ manifest 零写入\n' "$PROG" >&2
    exit 1
  fi
  # 0b) 互斥：整段 read-modify-append 串行（并发 seal 会写出重复行 → check 判红，门禁自伤）
  if ! seal_lock; then
    exit 1
  fi
  seal_lock_traps
  # 1) 既有条目必须先自洽：append-only 只允许"往后加"，不允许重写/删除/排序
  manifest_scan || {
    printf '[%s] 拒绝：既有 manifest 条目不自洽（append-only：既有行不得改动，seal 不会重写/删除它们）→ 恢复被改动的归档件，或由人工裁决后重跑\n' "$PROG" >&2
    exit 1
  }
  if [ "$FAILS" -ne 0 ]; then
    printf '[%s] 拒绝：既有 manifest 条目不自洽（append-only）→ 恢复被改动的归档件后重跑\n' "$PROG" >&2
    exit 1
  fi
  # 1b) 符号链接不得混进封印：它绕开 `find -type f`，会让"被校验的字节"指向仓库外
  if ! scan_symlinks; then
    printf '[%s] 拒绝：归档目录含符号链接（见上方 FAIL 行）→ 换成普通文件后重跑 seal；manifest 零写入\n' "$PROG" >&2
    exit 1
  fi
  # 2) 只为缺失条目构造追加块；任一新条目不合法 → 整批拒绝且零写入
  #    来源代理判据（放宽后）：Status 首词 ∈ {implemented, archived}——`archived/` 下合法的
  #    archived 态（verify-note 1.7 允许）同样可封印；proposed / rejected 仍拒（未落地的决策）。
  local f st n=0 block="" h
  block=""
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if is_seen "$f"; then continue; fi
    st=$(status_first_word "$f")
    case "$st" in
      implemented | archived) ;;
      *)
        fail "归档件 Status 非 implemented/archived（来源代理判据：只封印已落地的决策；当前 Status 首词：${st:-缺失}）：$f"
        continue
        ;;
    esac
    h=$(sha_of "$f")
    if [ -z "$h" ]; then
      fail "无法计算 sha256（文件不可读）：$f"
      continue
    fi
    block="$block$h  $f
"
    n=$((n + 1))
  done < <(list_archived)
  if [ "$FAILS" -ne 0 ]; then
    printf '[%s] 拒绝：新条目不满足封印条件（见上方 FAIL 行）→ manifest 零写入\n' "$PROG" >&2
    exit 1
  fi
  if [ "$n" -eq 0 ]; then
    printf '追加 0 条（全一致态；manifest 字节不变）\n'
    printf '== 归档封印：通过（0 条新增）==\n'
    seal_unlock
    trap - EXIT INT TERM
    exit 0
  fi
  # 3) 原子提交：临时文件 = 既有 manifest 原字节（逐字节前缀）+ 换行分隔（若末行缺）+ 新块，
  #    然后同目录 `mv` 原子替换。为什么不用 `cat >>`：追加被 ulimit/中断截断会留下**半截行**
  #    （torn line），此后 regex 判定恒失败、seal 也不可自愈（死锁红）。原子替换保证
  #    「要么旧内容完整、要么新内容完整」；既有行内容逐字节不变（append-only 在内容层成立）。
  mkdir -p "$ARCH" || {
    printf '[%s] FAIL：无法创建 %s\n' "$PROG" "$ARCH" >&2
    exit 1
  }
  local newf=""
  # 后缀必须是 `.tmp`：冻结断言的残留判据是 `-name '*.tmp'`，且 SIGKILL 残留也一眼可辨
  # （`.manifest.XXXXXX.tmp` 同样非 `.md`，不会被归档实体集/摘要统计计入）。
  newf=$(mktemp "$ARCH/.manifest.XXXXXX.tmp" 2>/dev/null) || newf=""
  if [ -z "$newf" ]; then
    printf '[%s] FAIL：无法创建临时文件（%s/.manifest.XXXXXX.tmp）——本次未写入 manifest\n' "$PROG" "$ARCH" >&2
    exit 1
  fi
  SEAL_TMP_FILE="$newf"
  if ! {
    if [ -s "$MANIFEST" ]; then
      cat "$MANIFEST" || exit 1
      if [ -n "$(tail -c 1 "$MANIFEST" 2>/dev/null)" ]; then printf '\n' || exit 1; fi
    fi
    printf '%s' "$block" || exit 1
  } >"$newf"; then
    printf '[%s] FAIL：写临时 manifest 失败（磁盘/权限）——本次未写入，旧 manifest 保持完整\n' "$PROG" >&2
    exit 1
  fi
  chmod 644 "$newf" 2>/dev/null || true
  if ! mv -f "$newf" "$MANIFEST" 2>/dev/null; then
    printf '[%s] FAIL：原子替换 manifest 失败（同目录 mv 失败）——旧 manifest 保持完整\n' "$PROG" >&2
    exit 1
  fi
  SEAL_TMP_FILE=""
  printf '追加 %s 条新封印（既有条目零改动）\n' "$n"
  printf '== 归档封印：通过（%s 条新增）==\n' "$n"
  seal_unlock
  trap - EXIT INT TERM
  exit 0
}

case "$MODE" in
  check) do_check ;;
  seal) do_seal ;;
esac
PONYGO_EOF
  # 已有但丢执行位（如经 Windows/zip 转手）→ 补回；A6/A7 同样是框架不可变资产，改权限不改字节
  [ -x "$META_DIR/gates/archive-verify.sh" ] || chmod +x "$META_DIR/gates/archive-verify.sh" 2>/dev/null || true
  gate_asset_put "$META_DIR/gates/archive-verify.spec.sh" 755 "A7 archive-verify.spec.sh" <<'PONYGO_EOF'
#!/usr/bin/env bash
# ============================================================
# A7 —— 归档封印门（A6）的负样本执行判据（门禁资产 A7）
#
# 契约（.meta/gates/README.md「负样本 spec 的两种形态」）：
#   - 自包含：以**自身所在目录**为基准寻址 A6（同目录 archive-verify.sh），
#     不依赖调用者 cwd，也不从 PATH 找同名脚本；
#   - 只读仓库：样本一律建在 `mktemp -d` 临时目录，退出时清理；不改被检仓库任何文件；
#   - 秒级：自包裹上限 = `PONYGO_GATE_SPEC_TIMEOUT`（由 ponygo 派生下传，未设默认 90s），
#     KILL 兜底 `-k 5`；无 timeout 或 ponygo 报告守卫不可用（`PONYGO_SPEC_NO_GUARD=1`）时不加包裹；不调用自身（无递归）；
#   - exit 0 = 自检通过（门确实会拒绝五类非法样本，且会放行合法样本）；只允许 0/1。
#
# 五类负样本（每类都必须被 A6 拒绝，且配有正向对照，防「一律拒绝」的门混过）：
#   N1 篡改     归档件封印后被改一字节（长度不变的最坏情形）→ check 必须 1
#   N2 缺条目   归档件存在但 manifest 无该条目（未封印）→ check 必须 1
#   N3 孤儿     manifest 条目指向不存在的归档件 → check 必须 1
#   N4 重复     manifest 同一路径登记两行 → check 必须 1
#   N5 非追加   既有条目被改动后再 seal → seal 必须 1，且 manifest 零写入
#   合法样本    两件合规归档件 → seal 0 且 check 0
#
# 诚实条款：本 spec 只证明"门会响"，证明不了抽样无偏——抽样设计靠 review。
# 注：`PONYGO_IN_SPEC` 只是信息变量，**不作为自我跳过开关**（本 spec 恒完整执行）；
#     门 A6 对该变量无感（判定与输出不随其变化）。
# ============================================================
set -u

SPEC=archive-verify.spec
GATE_DIR=$(cd "$(dirname "$0")" && pwd) || {
  printf '[%s] FAIL：无法解析自身目录\n' "$SPEC" >&2
  exit 1
}
GATE="$GATE_DIR/archive-verify.sh"

# 自包裹上限：PONYGO_GATE_SPEC_TIMEOUT（由 ponygo 派生下传，未设默认 90s）；KILL 兜底恒 5s。
# spec 内**不做平台判定**（平台真值只留在 ponygo 一处），只读 env + 校验格式。
GT=${PONYGO_GATE_SPEC_TIMEOUT:-90}
case "$GT" in
  *[!0-9]*|0*)
    printf '[%s] FAIL 非法 PONYGO_GATE_SPEC_TIMEOUT=%s（须为 1..86400 的正整数秒）\n' "$SPEC" "$GT" >&2
    exit 2 ;;
esac
# 值域上界（1..86400）：超长整数会让 GNU timeout 接受并视为「不设上限」，而预算行照打 = 假护栏。
if [ "${#GT}" -gt 5 ] || { [ "${#GT}" -eq 5 ] && [ "$GT" -gt 86400 ]; }; then
  printf '[%s] FAIL 非法 PONYGO_GATE_SPEC_TIMEOUT=%s（须为 1..86400 的正整数秒）\n' "$SPEC" "$GT" >&2
  exit 2
fi
if [ "${PONYGO_SPEC_SELFRUN:-0}" != "1" ] && [ "${PONYGO_SPEC_NO_GUARD:-0}" != "1" ] && command -v timeout >/dev/null 2>&1; then
  export PONYGO_SPEC_SELFRUN=1
  exec timeout -k 5 "$GT" bash "$0" "$@"
fi

[ -f "$GATE" ] || {
  printf '[%s] FAIL：缺被测门禁 %s（A6 未随框架交付或路径被改）\n' "$SPEC" "$GATE" >&2
  exit 1
}

TMP=$(mktemp -d 2>/dev/null) || {
  printf '[%s] FAIL：mktemp -d 失败\n' "$SPEC" >&2
  exit 1
}
trap 'rm -rf "$TMP" 2>/dev/null || true' EXIT INT TERM

FAIL=0
# U4（W3b）运行时计数：asserts = PASS_N + FAIL_N；REJECTS = **期望被拒**的断言条数（逐断言累加）。
PASS_N=0
FAIL_N=0
REJECTS=0
# 通过行（A7 的 [ok] 行数被上游计数：5 负样本 + 1 合法样本 = 6）
ok_case() { PASS_N=$((PASS_N+1)); printf '[ok]   %s\n' "$*"; }
fail_case() {
  FAIL=1
  FAIL_N=$((FAIL_N+1))
  printf '[fail] %s\n' "$*"
  printf '[%s] 失败：%s\n' "$SPEC" "$*" >&2
}
# 期望被拒的断言：先记一条 rejects，再按 rc 判通过/失败（计数点贴着断言，禁止手写常数）
reject_case() { # <rc> <描述>：rc≠0 即门确实拒绝了
  REJECTS=$((REJECTS+1))
  if [ "$1" -ne 0 ]; then ok_case "$2"; else fail_case "$2（门未拒绝，exit 0）"; fi
}

# 造一个独立样本仓：只放被测门禁 + 归档目录（不需要 git，A6 以自身路径解析仓库根）
new_repo() { # <name> → 目录路径
  local d="$TMP/$1"
  mkdir -p "$d/.meta/gates" "$d/.agents/notes/archived/testing" || return 1
  cp "$GATE" "$d/.meta/gates/archive-verify.sh" || return 1
  printf '%s\n' "$d"
}

mk_adr() { # <dir> <文件名> [status]
  cat >"$1/.agents/notes/archived/testing/$2" <<ADREOF
# Agent Note: archive-verify spec fixture

Status: ${3:-implemented}

## Problem

spec 夹具：用于证明封印门会拒绝非法样本。

## Decision

夹具正文（内容无关，仅用于 sha256 封印）。
ADREOF
}

run_gate() { # <dir> [check|seal] → 0/1（输出丢弃，只看退出码）
  local d="$1"
  shift
  ( cd "$d" && bash "$d/.meta/gates/archive-verify.sh" "$@" ) >"$TMP/gate.log" 2>&1
}

sha_of() { sha256sum "$1" 2>/dev/null | awk '{print $1}'; }

# 篡改一字节（长度不变、确定性）：把首字节换成不同的字符
bend_byte() { # <file>
  local f="$1" first repl
  first=$(head -c 1 "$f" 2>/dev/null)
  case "$first" in
    Z) repl='Y' ;;
    *) repl='Z' ;;
  esac
  printf '%s' "$repl" | dd of="$f" bs=1 count=1 conv=notrunc status=none 2>/dev/null || return 1
  [ "$(head -c 1 "$f" 2>/dev/null)" = "$repl" ] || return 1
  return 0
}

# ---------------- N1 篡改 ----------------
d=$(new_repo n1) || { fail_case "N1 篡改：夹具创建失败"; d=""; }
if [ -n "$d" ]; then
  mk_adr "$d" "a.md"
  if ! run_gate "$d" seal; then
    fail_case "N1 篡改：夹具 seal 未成功（正向对照失败）"
  else
    bend_byte "$d/.agents/notes/archived/testing/a.md" || fail_case "N1 篡改：夹具篡改失败"
    if run_gate "$d" check; then
      fail_case "N1 篡改：归档件被改一字节后 check 仍放行（门未拒绝哈希不符）"
    else
      reject_case 1 "N1 篡改：封印后被改一字节 → check 拒绝（exit 1）"
    fi
  fi
fi

# ---------------- N2 缺条目（未封印） ----------------
d=$(new_repo n2) || { fail_case "N2 缺条目：夹具创建失败"; d=""; }
if [ -n "$d" ]; then
  mk_adr "$d" "a.md"
  if run_gate "$d" check; then
    fail_case "N2 缺条目：归档件未封印时 check 仍放行（门未报未封印）"
  else
    reject_case 1 "N2 缺条目：归档件未封印 → check 拒绝（exit 1）"
  fi
fi

# ---------------- N3 孤儿（manifest 有、磁盘无） ----------------
d=$(new_repo n3) || { fail_case "N3 孤儿：夹具创建失败"; d=""; }
if [ -n "$d" ]; then
  mk_adr "$d" "a.md"
  if ! run_gate "$d" seal; then
    fail_case "N3 孤儿：夹具 seal 未成功（正向对照失败）"
  else
    rm -f "$d/.agents/notes/archived/testing/a.md"
    if run_gate "$d" check; then
      fail_case "N3 孤儿：manifest 条目指向不存在文件时 check 仍放行（门未报孤儿）"
    else
      reject_case 1 "N3 孤儿：manifest 条目指向不存在的归档件 → check 拒绝（exit 1）"
    fi
  fi
fi

# ---------------- N4 重复条目 ----------------
d=$(new_repo n4) || { fail_case "N4 重复：夹具创建失败"; d=""; }
if [ -n "$d" ]; then
  mk_adr "$d" "a.md"
  if ! run_gate "$d" seal; then
    fail_case "N4 重复：夹具 seal 未成功（正向对照失败）"
  else
    cp "$d/.agents/notes/archived/manifest.sha256" "$TMP/man4" 2>/dev/null || true
    cat "$TMP/man4" "$TMP/man4" >"$d/.agents/notes/archived/manifest.sha256" 2>/dev/null || true
    if run_gate "$d" check; then
      fail_case "N4 重复：manifest 同一路径登记两行时 check 仍放行（门未报重复）"
    else
      reject_case 1 "N4 重复：manifest 重复条目 → check 拒绝（exit 1）"
    fi
  fi
fi

# ---------------- N5 非追加（既有条目被改动后 seal） ----------------
d=$(new_repo n5) || { fail_case "N5 非追加：夹具创建失败"; d=""; }
if [ -n "$d" ]; then
  mk_adr "$d" "a.md"
  if ! run_gate "$d" seal; then
    fail_case "N5 非追加：夹具 seal 未成功（正向对照失败）"
  else
    before=$(sha_of "$d/.agents/notes/archived/manifest.sha256")
    bend_byte "$d/.agents/notes/archived/testing/a.md" || fail_case "N5 非追加：夹具篡改失败"
    if run_gate "$d" seal; then
      fail_case "N5 非追加：既有条目被改动后 seal 仍放行（append-only 被破坏）"
    else
      after=$(sha_of "$d/.agents/notes/archived/manifest.sha256")
      if [ "$before" = "$after" ]; then
        reject_case 1 "N5 非追加：既有条目被改动 → seal 拒绝且 manifest 零写入"
      else
        fail_case "N5 非追加：seal 拒绝但仍改写了 manifest（篡改被洗白）"
      fi
    fi
  fi
fi

# ---------------- 合法样本（正向对照：门不得一律拒绝） ----------------
d=$(new_repo legal) || { fail_case "合法样本：夹具创建失败"; d=""; }
if [ -n "$d" ]; then
  mk_adr "$d" "a.md"
  mk_adr "$d" "b.md"
  if ! run_gate "$d" seal; then
    fail_case "合法样本：合规归档件 seal 被拒（门过度拒绝）"
  elif ! run_gate "$d" check; then
    fail_case "合法样本：封印后 check 被拒（门过度拒绝）"
  else
    ok_case "合法样本：合规归档件 seal 通过且 check 通过"
  fi
fi

rm -rf "$TMP" 2>/dev/null || true
trap - EXIT INT TERM

if [ "$FAIL" -eq 0 ]; then
  # U4（W3b）运行时契约：成功路径打印机读计数（asserts=PASS+FAIL；rejects=期望被拒断言数）。
  # 位置放在人类「通过」横幅**之前**：末行「通过」是 A7-1 的既有断言（wave13 f2），
  # 计数行只需存在于输出中（CLI 取最后一条 ##SPEC），不必抢末行。
  printf '##SPEC asserts=%s rejects=%s\n' "$((PASS_N + FAIL_N))" "$REJECTS"
  printf '== %s：通过（5 类负样本 + 1 合法样本全部符合预期）==\n' "$SPEC"
  exit 0
fi
printf '== %s：未通过（见上方 [fail] 行）==\n' "$SPEC"
exit 1
PONYGO_EOF
  [ -x "$META_DIR/gates/archive-verify.spec.sh" ] || chmod +x "$META_DIR/gates/archive-verify.spec.sh" 2>/dev/null || true
  gate_asset_put "$META_DIR/gates/no-residue.sh" 755 "A8 no-residue.sh" <<'PONYGO_EOF'
#!/usr/bin/env bash
# ============================================================
# no-residue.sh —— 引用残留门（门禁资产 A8）
#
# 用途：删符号/删文件/删目录之后，用「被删名字的字面串」扫全树，证明「搜索零残留」
#       （常载命约 3：删代码前先搜消费者，验收 = 搜索零残留 + 门禁照常绿）。
#       门禁只做**判定**；登记什么名字、范围多宽，由人写在清单里。
#
# 用法：
#   bash .meta/gates/no-residue.sh                # 默认清单 .meta/gates/no-residue.manifest
#   bash .meta/gates/no-residue.sh <清单路径>     # 指定清单（CI / 夹具 / 多清单）
#   bash .meta/gates/no-residue.sh --help         # 打印本用法
#
# 清单格式（UTF-8，每行一条，TAB 分隔）：
#   <被删名字的字面串><TAB><检索范围>
#   - 字面串 = 固定字符串（**不做**正则解释）；首个 TAB 之前为字面串，其后整段为范围；
#   - 范围 = 相对仓库根的路径（目录或文件）；`.` = 全树；范围不存在 = 该条无可检索面（不判）；
#   - 空行与 `#` 开头的行忽略；非空且无 TAB 的行 = 格式非法 → exit 1（fail-closed）。
#
# 退出语义：
#   0  零残留；或「无可判定项」——清单不存在 / 清单为空（含只有注释）→ 打印「跳过」，不判定；
#   1  命中残留（逐条列出「字面串 ← 命中文件」）；清单格式非法；参数错误（未知参数 / 多余参数）。
#
# 判定口径（固定字符串，字面匹配）：
#   rg --no-ignore --fixed-strings --hidden --no-messages -l -e <字面串> -- <范围>
#   （`--hidden` + `--no-ignore` + 只排除 .git：检索面 = 当前树的**全部**文件——含 .meta/ .agents/
#     .github/ 等隐藏目录，也含被 .gitignore/.ignore 忽略的文件。rg 默认跳过隐藏项与 ignore 规则，
#     漏任何一个都是假绿：删掉的符号若只在隐藏目录或被忽略的构建产物里被引用，门会说"零残留"）
#   本框架的运行时承诺只有 bash，rg 不是保证存在的依赖 → 无 rg 时退化为
#   grep -rIlF -e <字面串> -- <范围>（同样字面匹配、列文件名、抑制杂音），并在 stderr 声明退化，
#   不假装「有 rg 的精确度」。两者都：排除 .git/；排除清单文件自身（清单里写着字面串，否则自命中）。
# 检索面（两条分支一致，这是判据的一部分而不是"边界"）：**都不尊重 ignore 规则**，检索 = 当前树
#   全部文件（含隐藏目录与被 .gitignore/.ignore 忽略者），两边都只排除 .git/ 与清单自身。
#   rg 侧靠 `--hidden --no-ignore` 达成（少任何一个都会比 grep 侧更松 = 假放行）；grep 侧 `grep -r`
#   本来就含隐藏项且不看 ignore。
# 已知边界（诚实条款，剩下只有这一条）：跨行字符串（一个字面串被换行拆开）两边都查不到。
# 测试接缝：NO_RESIDUE_FORCE_GREP=1 强制走退化路径（仅 A9 自检用，正常运行不需要设它）。
#
# 约定：本目录脚本一律 `chmod +x`（非可执行门禁会被静默跳过，判据会假达标）。
# 只读：不写仓库任何文件。
# ============================================================
set -u

usage() {
  printf '%s\n' \
    '用法：bash .meta/gates/no-residue.sh [清单路径]' \
    '  （无参）      默认清单 = .meta/gates/no-residue.manifest' \
    '  <清单路径>    指定清单文件' \
    '  --help        打印用法' \
    '' \
    '清单格式（每行一条，TAB 分隔）：<被删名字的字面串><TAB><检索范围>' \
    '退出码：0 零残留/无可判定项；1 命中残留、清单格式非法或参数错误。'
}

ROOT=$(cd "$(dirname "$0")/../.." && pwd) || {
  printf 'no-residue: 无法解析仓库根\n' >&2
  exit 1
}
cd "$ROOT" || exit 1

MANIFEST=".meta/gates/no-residue.manifest"
seen_pos=0
for a in "$@"; do
  case "$a" in
    -h|--help) usage; exit 0 ;;
    -*) printf 'no-residue: 未知参数：%s（用法见 --help）\n' "$a" >&2; exit 1 ;;
    *)
      if [ "$seen_pos" -eq 1 ]; then
        printf 'no-residue: 多余参数：%s（只接受一个清单路径）\n' "$a" >&2
        exit 1
      fi
      MANIFEST="$a"; seen_pos=1 ;;
  esac
done

if [ ! -f "$MANIFEST" ]; then
  printf 'no-residue: 跳过（清单不存在：%s —— 无被删名字登记 = 无可判定项）\n' "$MANIFEST"
  exit 0
fi

# 清单路径归一为「相对仓库根」，用于把清单自身从命中里剔掉（绝对路径 → 相对；仓外 → 原样，不命中）
MANIFEST_REL="$MANIFEST"
case "$MANIFEST_REL" in
  "$ROOT"/*) MANIFEST_REL="${MANIFEST_REL#"$ROOT"/}" ;;
esac
MANIFEST_REL="${MANIFEST_REL#./}"

HAS_RG=0
command -v rg >/dev/null 2>&1 && HAS_RG=1
# 测试接缝（A9 用）：强制走 grep 退化路径，证明「有 rg / 无 rg」两条检索路径语义一致
# （否则退化路径只在没装 rg 的机器上被跑过，等于没看守）。
[ "${NO_RESIDUE_FORCE_GREP:-0}" = "1" ] && HAS_RG=0

n=0 hits=0 bad=0 lineno=0 noted_fallback=0 pat="" scope="" found="" line=""
while IFS= read -r line || [ -n "$line" ]; do
  lineno=$((lineno+1))
  line="${line%$'\r'}"
  case "$line" in ''|'#'*) continue ;; esac
  case "$line" in
    *$'\t'*) pat="${line%%$'\t'*}"; scope="${line#*$'\t'}" ;;
    *)
      printf 'no-residue: 清单第 %s 行格式非法（应为 <字面串>TAB<范围>）：%s\n' "$lineno" "$line" >&2
      bad=1; continue ;;
  esac
  if [ -z "$pat" ]; then
    printf 'no-residue: 清单第 %s 行字面串为空（空串会命中一切）→ 拒绝\n' "$lineno" >&2
    bad=1; continue
  fi
  [ -n "$scope" ] || scope="."
  n=$((n+1))
  if [ "$HAS_RG" = "0" ] && [ "$noted_fallback" = "0" ]; then
    printf 'no-residue: 注：rg 不可用 → 退化 grep -F（字面匹配语义等价；检索面同口径：都不尊重 ignore 规则）\n' >&2
    noted_fallback=1
  fi
  found=""
  if [ "$HAS_RG" = "1" ]; then
    # `--hidden` 必须有：rg 默认跳过隐藏文件/目录，范围 `.` 时 `.meta/`、`.agents/`、`.github/`
    # 会整个不被检索 → 「删掉的符号只在隐藏目录被引用」时门报零残留 = 假绿（真机复现过）。
    # `.git/` 不是检索面（历史不是当前树），显式排除；清单自身也排除（否则清单里的字面串自命中）。
    # `--no-ignore` 必须有：rg 默认尊重 .gitignore/.ignore/.ignore 规则，而 grep 退化路径**不**尊重——
    # 于是同一个被忽略目录里的残留，rg 路径 exit 0、grep 路径 exit 1（更松的一侧是 rg = 假放行，
    # 真机复现：`.gitignore` 写 `dist/`，`dist/bundle.js` 含被删字面串）。加 `--no-ignore` 后两条
    # 路径的检索面一致 = 当前树全部文件（含被忽略者），门才说得出口径同一。
    found=$(rg --no-ignore --fixed-strings --hidden --no-messages -l \
      --glob '!.git' --glob '!.git/**' --glob "!$MANIFEST_REL" \
      -e "$pat" -- "$scope" 2>/dev/null || true)
  else
    found=$(grep -rIlF --exclude-dir=.git -e "$pat" -- "$scope" 2>/dev/null || true)
  fi
  # 路径归一（去掉 rg 的 ./ 前缀）后剔除清单自身：清单里登记的字面串不该被自己命中
  if [ -n "$found" ]; then
    found=$(printf '%s\n' "$found" | sed 's|^\./||' | grep -vxF -e "$MANIFEST_REL" || true)
  fi
  if [ -n "$found" ]; then
    hits=$((hits+1))
    printf 'no-residue: 残留命中「%s」← %s\n' "$pat" "$(printf '%s' "$found" | tr '\n' ' ')"
  fi
done < "$MANIFEST"

if [ "$bad" -ne 0 ]; then
  printf 'no-residue: FAIL 清单格式非法（见上）——宁拒不猜，修好清单再跑\n' >&2
  exit 1
fi
if [ "$n" -eq 0 ]; then
  printf 'no-residue: 跳过（清单为空/只有注释：%s —— 无可判定项）\n' "$MANIFEST"
  exit 0
fi
if [ "$hits" -ne 0 ]; then
  printf 'no-residue: FAIL %s/%s 条登记仍有残留（删干净 = 搜索零残留；修法：清掉残留，或确认无需再守后移除该条登记）\n' \
    "$hits" "$n" >&2
  exit 1
fi
printf 'no-residue: 通过（%s 条登记的被删名字全树零残留）\n' "$n"
exit 0
PONYGO_EOF
  # 已有但丢执行位（如经 Windows/zip 转手）→ 补回；A8/A9 是框架不可变资产，改权限不改字节
  [ -x "$META_DIR/gates/no-residue.sh" ] || chmod +x "$META_DIR/gates/no-residue.sh" 2>/dev/null || true
  gate_asset_put "$META_DIR/gates/no-residue.spec.sh" 755 "A9 no-residue.spec.sh" <<'PONYGO_EOF'
#!/usr/bin/env bash
# ============================================================
# no-residue.spec.sh —— A8（no-residue.sh）的负样本执行判据（门禁资产 A9）
#
# 为什么需要它：一个「永远 exit 0」的残留门等于没有门。本 spec 用 mktemp -d 造**独立**样本仓，
# 把被测门禁复制进去（门按自身所在位置解析仓库根，故不看 cwd、不从 PATH 取同名脚本），
# 逐类断言「该拒的必拒、该放行的必放行」：
#   ① 命中残留 → 必拒，且必须点名命中文件
#   ② 零残留 → 必放行（门不得一律拒绝 = 正控制）
#   ③ 空清单 → 放行并打印「跳过」（无可判定项，不是通过）
#   ④ 清单缺文件 → 放行并打印「跳过」（缺登记 ≠ 有残留）
#   ⑤ 未知参数 / 多余参数 → 必拒（fail-closed，不静默忽略）
#   ⑥ 正则元字符按**字面**匹配（`a.b*c[d]` 命中原文；`a.b` 不命中 `axb`）
#   ⑦ 范围生效（scope 外的命中不计分）
#   ⑧ 清单格式非法（非空行无 TAB）→ 必拒
#   ⑨ 清单登记的字面串不得被清单文件自身命中
#   ⑩ grep 退化路径（NO_RESIDUE_FORCE_GREP=1）与 rg 路径语义一致（命中/放行两个方向）
#   ⑪ 隐藏目录（.agents/ .meta/ .github/ …）同样在检索面内——两条检索路径都必须命中
#      （防「rg 默认跳过隐藏项 → 范围 . 时 .meta/ 与 .agents/ 整片不检索」的假绿回归）
#
# 自包裹（B025）：上限 = PONYGO_GATE_SPEC_TIMEOUT（由 ponygo 派生下传，未设默认 90s），KILL 兜底 -k 5；
# 非法/越界（1..86400）→ exit 2；PONYGO_SPEC_NO_GUARD=1 或环境无 timeout 时不加包裹（如实降级，不假红）。
# 文件末尾有对这段包裹**自身**的形状断言（读自身源码；断言串分段拼接 = 防「断言看见自己」的自指假护栏）。
#
# 用法：bash .meta/gates/no-residue.spec.sh
# 退出码：0 = 全部样本符合预期；1 = 有样本不符预期（逐项 [FAIL]）。
# 依赖：bash + coreutils/mktemp + grep（rg 可选——缺 rg 时 A8 走 grep 退化路径）。
# 只读：只在 mktemp 目录里造样本，不写仓库任何文件。
# ============================================================
set -u

# 自包裹上限：PONYGO_GATE_SPEC_TIMEOUT（由 ponygo 派生下传，未设默认 90s）；KILL 兜底恒 5s。
# spec 内**不做平台判定**（平台真值只留在 ponygo 一处），只读 env + 校验格式。
GT=${PONYGO_GATE_SPEC_TIMEOUT:-90}
case "$GT" in
  *[!0-9]*|0*)
    printf 'no-residue.spec: FAIL 非法 PONYGO_GATE_SPEC_TIMEOUT=%s（须为 1..86400 的正整数秒）\n' "$GT" >&2
    exit 2 ;;
esac
# 值域上界（1..86400）：超长整数会让 GNU timeout 接受并视为「不设上限」，而预算行照打 = 假护栏。
if [ "${#GT}" -gt 5 ] || { [ "${#GT}" -eq 5 ] && [ "$GT" -gt 86400 ]; }; then
  printf 'no-residue.spec: FAIL 非法 PONYGO_GATE_SPEC_TIMEOUT=%s（须为 1..86400 的正整数秒）\n' "$GT" >&2
  exit 2
fi
if [ "${PONYGO_SPEC_SELFRUN:-0}" != "1" ] && [ "${PONYGO_SPEC_NO_GUARD:-0}" != "1" ] && command -v timeout >/dev/null 2>&1; then
  export PONYGO_SPEC_SELFRUN=1
  exec timeout -k 5 "$GT" bash "$0" "$@"
fi

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || {
  printf 'no-residue.spec: 无法解析脚本目录\n' >&2
  exit 1
}
GATE="$HERE/no-residue.sh"
[ -f "$GATE" ] || {
  printf 'no-residue.spec: FAIL 缺被测门禁 %s（A9 失去被测对象 → 判未验证）\n' "$GATE" >&2
  exit 1
}

FAILN=0
# U4（W3b）运行时计数：asserts = PASS_N + FAIL_N；REJECTS = **期望被拒（期望非零退出）**的断言条数，
# 由 assert_rc 依"期望值"自动累加（贴着断言走，不是手写常数）。
PASS_N=0
FAIL_N=0
REJECTS=0
ok()  { PASS_N=$((PASS_N+1)); printf '  [ok]   %s\n' "$*"; }
bad() { printf '  [FAIL] %s\n' "$*" >&2; FAILN=$((FAILN+1)); FAIL_N=$((FAIL_N+1)); }

TMP=$(mktemp -d 2>/dev/null) || { printf 'no-residue.spec: FAIL 无法创建样本目录\n' >&2; exit 1; }
trap 'rm -rf "$TMP"' EXIT

CASE=0
new_case() { # → 打印新建的样本仓根（内含可执行的门禁副本）
  # 目录名用 mktemp 生成：本函数在 $( ) 子 shell 里跑，变量计数器不会回传，靠 mktemp 保证每次唯一。
  local d=""
  CASE=$((CASE+1))
  d=$(mktemp -d "$TMP/case.XXXXXX" 2>/dev/null) || return 1
  mkdir -p "$d/.meta/gates" || return 1
  cp "$GATE" "$d/.meta/gates/no-residue.sh" || return 1
  chmod +x "$d/.meta/gates/no-residue.sh" 2>/dev/null || true
  printf '%s' "$d"
}

OUT=""
RC=0
run_gate() { # <样本仓根> [门禁参数…]
  local d="$1"; shift
  if [ "$#" -gt 0 ]; then
    OUT=$( cd "$d" && bash .meta/gates/no-residue.sh "$@" 2>&1 ); RC=$?
  else
    OUT=$( cd "$d" && bash .meta/gates/no-residue.sh 2>&1 ); RC=$?
  fi
}
run_gate_grep() { # <样本仓根>（强制 grep 退化路径）
  local d="$1"
  OUT=$( cd "$d" && NO_RESIDUE_FORCE_GREP=1 bash .meta/gates/no-residue.sh 2>&1 ); RC=$?
}
tail_of() { printf '%s' "$OUT" | tail -n 2 | tr '\n' ' '; }
assert_rc() { # <期望 rc> <描述>
  case "$1" in 0) ;; *) REJECTS=$((REJECTS+1)) ;; esac   # 期望非零 = 一条拒绝断言
  if [ "$RC" -eq "$1" ]; then ok "$2（exit $RC）"
  else bad "$2（期望 exit $1，实得 $RC；输出尾部：$(tail_of)）"; fi
}
assert_out_has() { # <子串> <描述>
  if printf '%s\n' "$OUT" | grep -qF -- "$1"; then ok "$2"
  else bad "$2（输出未含「$1」；输出尾部：$(tail_of)）"; fi
}
manifest_of() { printf '%s/.meta/gates/no-residue.manifest' "$1"; }

D=""

# ---------- ① 命中残留 → 必拒 ----------
D=$(new_case) || { bad "A9① 样本仓创建失败"; D=""; }
if [ -n "$D" ]; then
  mkdir -p "$D/src"
  printf 'const gone = "PonyGoResidueProbe42";\n' > "$D/src/app.js"
  printf 'PonyGoResidueProbe42\t.\n' > "$(manifest_of "$D")"
  run_gate "$D"
  assert_rc 1 "A9① 命中残留必须拒"
  assert_out_has "src/app.js" "A9① 命中必须点名命中文件"
fi

# ---------- ② 零残留 → 必放行（正控制）----------
D=$(new_case) || bad "A9② 样本仓创建失败"
if [ -n "$D" ]; then
  mkdir -p "$D/src"
  printf 'clean\n' > "$D/src/app.js"
  printf 'PonyGoNeverThere99\t.\n' > "$(manifest_of "$D")"
  run_gate "$D"
  assert_rc 0 "A9② 零残留必须放行（门不得一律拒绝）"
fi

# ---------- ③ 空清单 / 只有注释 → 放行 + 打印跳过 ----------
D=$(new_case) || bad "A9③ 样本仓创建失败"
if [ -n "$D" ]; then
  : > "$(manifest_of "$D")"
  run_gate "$D"
  assert_rc 0 "A9③ 空清单放行（无可判定项）"
  assert_out_has "跳过" "A9③ 空清单必须打印「跳过」（不得冒充通过）"
  printf '# 只有注释，没有登记\n# PonyGoResidueProbe42\n' > "$(manifest_of "$D")"
  run_gate "$D"
  assert_rc 0 "A9③ 只有注释的清单放行"
fi

# ---------- ④ 清单缺文件 → 放行 + 打印跳过 ----------
D=$(new_case) || bad "A9④ 样本仓创建失败"
if [ -n "$D" ]; then
  run_gate "$D"
  assert_rc 0 "A9④ 清单缺文件放行（缺登记 ≠ 有残留）"
  assert_out_has "跳过" "A9④ 清单缺文件必须打印「跳过」"
fi

# ---------- ⑤ 未知参数 / 多余参数 → 必拒 ----------
D=$(new_case) || bad "A9⑤ 样本仓创建失败"
if [ -n "$D" ]; then
  run_gate "$D" --bogus
  assert_rc 1 "A9⑤ 未知参数必须拒（fail-closed）"
  assert_out_has "未知参数" "A9⑤ 未知参数必须点名参数"
  : > "$(manifest_of "$D")"
  run_gate "$D" a.manifest b.manifest
  assert_rc 1 "A9⑤ 多余参数必须拒（不静默忽略后照常判定）"
fi

# ---------- ⑥ 正则元字符按字面匹配 ----------
D=$(new_case) || bad "A9⑥ 样本仓创建失败"
if [ -n "$D" ]; then
  mkdir -p "$D/src"
  printf 'const re = "a.b*c[d]";\n' > "$D/src/rx.js"
  printf 'a.b*c[d]\t.\n' > "$(manifest_of "$D")"
  run_gate "$D"
  assert_rc 1 "A9⑥ 含正则元字符的字面串命中必须拒（不做正则解释）"
  D=$(new_case) || bad "A9⑥ 反向样本创建失败"
  if [ -n "$D" ]; then
    mkdir -p "$D/src"
    printf 'axb\n' > "$D/src/x.js"
    printf 'a.b\t.\n' > "$(manifest_of "$D")"
    run_gate "$D"
    assert_rc 0 "A9⑥ 正则等价但字面不存在 → 必须放行（字面口径）"
  fi
fi

# ---------- ⑦ 范围（scope）生效 ----------
D=$(new_case) || bad "A9⑦ 样本仓创建失败"
if [ -n "$D" ]; then
  mkdir -p "$D/src" "$D/docs"
  printf 'PonyGoScopeProbe7\n' > "$D/docs/note.md"
  printf 'PonyGoScopeProbe7\tsrc\n' > "$(manifest_of "$D")"
  run_gate "$D"
  assert_rc 0 "A9⑦ 范围外命中不计（scope 生效）"
  printf 'PonyGoScopeProbe7\tdocs\n' > "$(manifest_of "$D")"
  run_gate "$D"
  assert_rc 1 "A9⑦ 范围内命中必须拒（正控制）"
fi

# ---------- ⑧ 清单格式非法 → 必拒 ----------
D=$(new_case) || bad "A9⑧ 样本仓创建失败"
if [ -n "$D" ]; then
  printf 'no-tab-line\n' > "$(manifest_of "$D")"
  run_gate "$D"
  assert_rc 1 "A9⑧ 清单行缺 TAB → 必拒（宁拒不猜）"
  assert_out_has "格式非法" "A9⑧ 必须报「格式非法」并指明行号口径"
fi

# ---------- ⑨ 清单自身不得被自己命中 ----------
D=$(new_case) || bad "A9⑨ 样本仓创建失败"
if [ -n "$D" ]; then
  mkdir -p "$D/src"
  printf 'untouched\n' > "$D/src/a.js"
  # 字面串只出现在清单文件自身里 → 全树检索不得把它算成残留
  printf 'PonyGoManifestOnlyProbe5\t.\n' > "$(manifest_of "$D")"
  run_gate "$D"
  assert_rc 0 "A9⑨ 清单文件自身不构成残留命中"
fi

# ---------- ⑩ grep 退化路径与 rg 路径语义一致 ----------
D=$(new_case) || bad "A9⑩ 样本仓创建失败"
if [ -n "$D" ]; then
  mkdir -p "$D/src"
  printf 'const gone = "PonyGoResidueProbe42";\n' > "$D/src/app.js"
  printf 'PonyGoResidueProbe42\t.\n' > "$(manifest_of "$D")"
  run_gate_grep "$D"
  assert_rc 1 "A9⑩ 退化 grep 路径：命中同样必须拒"
  assert_out_has "src/app.js" "A9⑩ 退化路径同样必须点名命中文件"
  D=$(new_case) || bad "A9⑩ 反向样本创建失败"
  if [ -n "$D" ]; then
    mkdir -p "$D/src"
    printf 'clean\n' > "$D/src/app.js"
    printf 'PonyGoNeverThere99\t.\n' > "$(manifest_of "$D")"
    run_gate_grep "$D"
    assert_rc 0 "A9⑩ 退化 grep 路径：零残留同样必须放行"
  fi
fi

# ---------- ⑪ 隐藏目录同样在检索面内（rg 默认跳过隐藏项 = 假绿）----------
D=$(new_case) || bad "A9⑪ 样本仓创建失败"
if [ -n "$D" ]; then
  mkdir -p "$D/.agents/notes"
  # 字面串只出现在隐藏目录里的文件：rg 不带 --hidden 时整个 .agents/ 不被检索 → 假绿
  printf 'ref to PonyGoHiddenProbe8 in a hidden dir\n' > "$D/.agents/notes/probe.txt"
  printf 'PonyGoHiddenProbe8\t.\n' > "$(manifest_of "$D")"
  run_gate "$D"
  assert_rc 1 "A9⑪ 命中只在隐藏目录（.agents/）→ 必须拒（rg 须 --hidden）"
  assert_out_has ".agents/notes/probe.txt" "A9⑪ 必须点名隐藏目录里的命中文件"
  # 退化路径同样必须命中（grep -r 本就含隐藏项——两条路径口径一致）
  run_gate_grep "$D"
  assert_rc 1 "A9⑪ 退化 grep 路径：隐藏目录命中同样必须拒"
  # 反向控制：隐藏目录里零命中 → 仍必须放行（别把 --hidden 写成一律拒绝）
  D=$(new_case) || bad "A9⑪ 反向样本创建失败"
  if [ -n "$D" ]; then
    mkdir -p "$D/.meta/gates"
    printf 'clean hidden file\n' > "$D/.meta/gates/note.txt"
    printf 'PonyGoHiddenNever9\t.\n' > "$(manifest_of "$D")"
    run_gate "$D"
    assert_rc 0 "A9⑪ 隐藏目录内零命中 → 放行（正控制）"
  fi
fi

# ---------- ⑫ 被 .gitignore 忽略的目录同样在检索面内（两条路径同口径）----------
# 复现的假放行：.gitignore 写 dist/，dist/bundle.js 含被删字面串；rg 默认尊重 ignore → exit 0，
# 而 grep 退化路径不看 ignore → exit 1。更松的一侧是 rg = 假放行（W2b/U10）。
D=$(new_case) || bad "A9⑫ 样本仓创建失败"
if [ -n "$D" ]; then
  printf 'dist/\n' > "$D/.gitignore"
  mkdir -p "$D/dist"
  printf 'var x = PonyGoIgnoredProbe7;\n' > "$D/dist/bundle.js"
  printf 'PonyGoIgnoredProbe7\t.\n' > "$(manifest_of "$D")"
  run_gate "$D"
  assert_rc 1 "A9⑫ 命中只在被 .gitignore 忽略的目录 → 必须拒（rg 须 --no-ignore）"
  assert_out_has "dist/bundle.js" "A9⑫ rg 路径必须点名被忽略目录里的命中文件"
  run_gate_grep "$D"
  assert_rc 1 "A9⑫ 退化 grep 路径：被忽略目录命中同样必须拒（两条路径口径一致）"
  assert_out_has "dist/bundle.js" "A9⑫ 退化路径同样点名该文件"
  # 正控制：删掉残留 → 两条路径都必须放行（别把 --no-ignore 写成一律拒绝）
  rm -f "$D/dist/bundle.js"
  run_gate "$D"
  assert_rc 0 "A9⑫ 被忽略目录清空后 → rg 路径放行（正控制）"
  run_gate_grep "$D"
  assert_rc 0 "A9⑫ 被忽略目录清空后 → grep 路径放行（正控制）"
fi

# ---------- 附：自包裹在场（形状断言，B025）----------
# 为什么需要它：A9 长期缺自包裹——真挂死时只能拖到 CI job 的 timeout-minutes，日志里不点名。
# 这里直接读**自身源码**断言包裹层未丢：删掉包裹层 → 本 spec 自己先红，而不是等下一次真挂死。
# 断言串一律**分段拼接**：整串写出来就会被自身源码"看见"，删掉真包裹后断言依旧绿 = 自指假护栏。
SELF_SRC=$(cat "$HERE/no-residue.spec.sh" 2>/dev/null || true)
shape_self() { # <拼好的字面串> <描述>
  if printf '%s\n' "$SELF_SRC" | grep -qF -- "$1"; then ok "$2"
  else bad "$2（自身源码未见该包裹标志：$1 → 自包裹已失效）"; fi
}
if [ -n "$SELF_SRC" ]; then
  shape_self 'GT=${PONYGO_GATE_SPEC_'"TIMEOUT"':-90}' \
    "A9⑬ 自包裹读 PONYGO_GATE_SPEC_TIMEOUT（未设默认 90s）"
  shape_self 'exec timeout -k '"5"' "$GT" bash "$0" "$@"' \
    "A9⑬ 自包裹 exec 形态与 A2/A7 同款（KILL 兜底 timeout -k 5）"
  shape_self 'PONYGO_SPEC_SEL'"FRUN" \
    "A9⑬ 重入判据在场（SELFRUN 防无限自包裹）"
else
  bad "A9⑬ 读不到自身源码 $HERE/no-residue.spec.sh（形状断言无从判定 → fail-closed）"
fi

if [ "$FAILN" -ne 0 ]; then
  printf '== no-residue.spec：未通过（%s 项不符预期——门要么失效要么误拒）==\n' "$FAILN" >&2
  exit 1
fi
printf '== no-residue.spec：通过（负样本必拒 + 正样本放行 + 参数/清单/范围/字面口径 + rg/grep 检索面同口径（隐藏目录、被 ignore 目录）全部符合预期）==\n'
# U4（W3b）运行时契约：成功路径的最后一行
printf '##SPEC asserts=%s rejects=%s\n' "$((PASS_N + FAIL_N))" "$REJECTS"
exit 0
PONYGO_EOF
  [ -x "$META_DIR/gates/no-residue.spec.sh" ] || chmod +x "$META_DIR/gates/no-residue.spec.sh" 2>/dev/null || true
}

# A3 / A5 的 init 侧模板（**唯一真值**，P1-4 / 2026-11-11）：
# 用途一 = write_gate_hook / write_ci_adapter 的落盘内容（内容只有一个家，计划与实跑不可能漂移）；
# 用途二 = 自适应深度信号 4 判「这份治理痕迹是不是 `ponygo init` 自己造的」——与模板逐字节一致
# （EOL 归一）= 脚手架产物，不是项目自己的痕迹，不计重型信号；否则每个干净实例 init 完就自动
# 升 M 档，S 档只剩「零治理」项目可用（与 P1-2「仅 .meta 不升 M」同一理由链）。
init_hook_template() { cat <<'PONYGO_EOF'
#!/usr/bin/env bash
# 本地层（秒级）门禁：暂存区 ADR 格式门。
# 由 `ponygo init` 生成（不存在时）或**非破坏性追加**哨兵块（已存在未接线时可执行时）；
# 本仓自用 = dogfood。允许 `git commit --no-verify` 绕过，但 CI 层（A4/A5）兜底。
#
# marker（2.4 机器识别用，与哨兵同文）：下一行
# ponygo-gate: adr-verify v2
#
# >>> ponygo-gate: adr-verify v2 >>>
if [ -f "$(git rev-parse --show-toplevel)/.meta/gates/adr-verify.sh" ]; then
  bash "$(git rev-parse --show-toplevel)/.meta/gates/adr-verify.sh" || exit 1
else
  printf '[pre-commit] 拒绝：缺失 .meta/gates/adr-verify.sh（A1 不可判定 = fail-closed）→ 跑 ponygo init 补回\n' >&2
  exit 1
fi
# <<< ponygo-gate: adr-verify v2 <<<
PONYGO_EOF
}

# A3 全量钩子（仅当目标位置**不存在**时新建）：marker 行 + 哨兵块 + 非注释调用行（§6.5）
# F4：写入失败不再静默——chmod 的裸 `Permission denied` 会变成失败清单里的一条可执行项。
# 内容取自 init_hook_template（同一真值；此处不再复制一份正文）。
write_gate_hook() { # <hook 文件绝对/相对路径>
  [ -f "$1" ] && return 0
  if ! mkdir -p "$(dirname "$1")"; then
    gate_write_fail "$1" "写入失败（父目录不可写，mkdir 失败）——钩子未能生成"; return 1
  fi
  if ! init_hook_template | write_atomic "$1" 755
  then
    gate_write_fail "$1" "写入失败（原子替换 mv 失败/目录不可写）——钩子未能生成"; return 1
  fi
  if ! chmod +x "$1" 2>/dev/null; then
    gate_write_fail "$1" "写入失败（chmod +x 不可执行，文件不可写）——钩子无法被 git 执行"; return 1
  fi
  return 0
}

# A5 薄适配器（10 行壳）：只在检出厂 GitHub 证据时落地（§6.3）；换 forge 只换这层壳
# 内容取自 ci_adapter_template（同一真值，理由同 A3）。
ci_adapter_template() { cat <<'PONYGO_EOF'
# ponygo 治理门（A5 = 薄适配器）：门禁逻辑本体在 .meta/gates/ci-verify.sh（A4），
# 换 forge 只换这几行壳；本地等价命令 = bash .meta/gates/ci-verify.sh
name: ponygo-governance
permissions:
  contents: read
on:
  push:
  pull_request:
jobs:
  governance:
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - uses: actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4
      - run: bash .meta/gates/ci-verify.sh
      - name: ponygo 判据面（status）
        # 2.1/2.4/2.5/2.6/1.2/1.9b/1.9c 只在 CLI 判定，A4 看不到（实测「CI 绿 / status 红」）。
        # 实例自带 CLI 才跑；未携带 → WARN + exit 0（如实声明"判据面未验证"，不是通过）。
        run: |
          CLI=""
          if [ -x ./ponygo ]; then
            CLI=./ponygo
          elif [ -n "${PONYGO_BIN:-}" ]; then
            if [ -x "${PONYGO_BIN}" ]; then
              CLI="${PONYGO_BIN}"
            else
              echo "::warning::PONYGO_BIN=${PONYGO_BIN} 已设置但不可执行（手误？）→ 判据面 2.1/2.4/2.5/2.6 未验证（这不是通过）"
              exit 0
            fi
          fi
          if [ -z "$CLI" ]; then
            echo "::warning::实例未携带 ponygo CLI（./ponygo 或 PONYGO_BIN）→ 判据面 2.1/2.4/2.5/2.6 未验证（这不是通过）"
            exit 0
          fi
          bash "$CLI" status
PONYGO_EOF
}

write_ci_adapter() { # 无参；已存在则不覆盖（实例可编辑文件，不进宇宙表，R8）
  [ -f .github/workflows/ponygo-governance.yml ] && return 0
  mkdir -p .github/workflows || return 1
  ci_adapter_template | write_atomic .github/workflows/ponygo-governance.yml 644
}

