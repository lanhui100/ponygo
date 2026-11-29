#!/usr/bin/env bash
# ============================================================
# ratchet-verify.spec.sh —— ratchet-verify.sh 负样本与契约自检
#
# 断言面：
#   P1 --init 初始化基线（支持 TSV 与 gcc 风格双输入）→ 放行，随后 check 精确匹配放行
#   N1 --init 遇到既有基线拒绝覆盖 → exit 1
#   N2 新增违例（actual > baseline）→ check 拒绝（exit 1）
#   N3 存在新增违例时 --prune 拒绝写入且基线字节不变 → exit 1
#   N4 存量违例消除后未收缩基线 → check 拒绝（exit 1）
#   P2 --prune 收缩已消除违例后 check 放行 → exit 0
#   N5 检查命令异常退出（rc=127）或未知参数 → fail-closed 拒绝（exit 1）
# ============================================================
set -u

if [ "${PONYGO_SPEC_SELFRUN:-0}" != "1" ] && command -v timeout >/dev/null 2>&1; then
  export PONYGO_SPEC_SELFRUN=1
  exec timeout 40 bash "$0" "$@"
fi

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
GATE="$ROOT/.meta/gates/ratchet-verify.sh"

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

PASS_N=0
REJECTS=0
fail() { echo "ratchet-verify.spec: FAIL $*" >&2; exit 1; }

d="$TMPD/case"
mkdir -p "$d"
BASE="$d/debt.tsv"

# 初始 2 条违例（1 条 TSV + 1 条 gcc 风格）
cat > "$d/findings.txt" << 'EOF'
src/a.py	E501
src/b.ts:12:5: warning: unsafe cast [NO_UNKNOWN]
EOF

# P1: --init 生成初始基线 + check 放行
out=$(bash "$GATE" --root "$d" --baseline "$BASE" --cmd "cat findings.txt" --init 2>&1) || fail "P1 --init 失败：$out"
out=$(bash "$GATE" --root "$d" --baseline "$BASE" --cmd "cat findings.txt" 2>&1) || fail "P1 check 失败：$out"
PASS_N=$((PASS_N + 1))

# N1: --init 拒绝覆盖既有基线
if out=$(bash "$GATE" --root "$d" --baseline "$BASE" --cmd "cat findings.txt" --init 2>&1); then
  fail "N1 --init 覆盖了既有基线：$out"
fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# N2: 新增违例拒绝
printf 'src/c.go\tG101\n' >> "$d/findings.txt"
if out=$(bash "$GATE" --root "$d" --baseline "$BASE" --cmd "cat findings.txt" 2>&1); then
  fail "N2 新增违例未被拒：$out"
fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# N3: 存在新增违例时 --prune 拒绝写入且基线字节不变
before_sha=$(sha256sum "$BASE" | awk '{print $1}')
if out=$(bash "$GATE" --root "$d" --baseline "$BASE" --cmd "cat findings.txt" --prune 2>&1); then
  fail "N3 存在新增违例时 --prune 未拒：$out"
fi
after_sha=$(sha256sum "$BASE" | awk '{print $1}')
[ "$before_sha" = "$after_sha" ] || fail "N3 --prune 失败后篡改基线"
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# N4: 违例消除后未收缩 → check 拒绝
printf 'src/a.py\tE501\n' > "$d/findings.txt"
if out=$(bash "$GATE" --root "$d" --baseline "$BASE" --cmd "cat findings.txt" 2>&1); then
  fail "N4 过期基线未被拒：$out"
fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# P2: --prune 收缩后 check 放行
out=$(bash "$GATE" --root "$d" --baseline "$BASE" --cmd "cat findings.txt" --prune 2>&1) || fail "P2 --prune 失败：$out"
out=$(bash "$GATE" --root "$d" --baseline "$BASE" --cmd "cat findings.txt" 2>&1) || fail "P2 收缩后 check 失败：$out"
PASS_N=$((PASS_N + 1))

# N5: 检查命令异常退出（rc=127）& 未知参数 → fail-closed
if out=$(bash "$GATE" --root "$d" --baseline "$BASE" --cmd "nonexistent_cmd_xyz_123" 2>&1); then
  fail "N5 异常命令未被拒：$out"
fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))
if out=$(bash "$GATE" --bogus-flag 2>&1); then
  fail "N5 未知参数未被拒：$out"
fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

printf '##SPEC asserts=%s rejects=%s\n' "$PASS_N" "$REJECTS"
echo "ratchet-verify.spec: PASS（P1–P2 初始化/放行/收缩 + N1–N5 拒绝）"
exit 0
