#!/usr/bin/env bash
# ============================================================
# 门禁：shellcheck-ratchet.spec.sh —— shellcheck-ratchet.sh 负样本与契约自检
#
# 断言面：
#   P1 基线与实测告警精确匹配 → 放行（exit 0）
#   N1 新增未登记告警 → 拒绝（exit 1）
#   N2 存量告警已消除但未收缩基线 → 拒绝（exit 1，提示 --prune）
#   P2 --prune 收缩已消除告警并写回 → 通过，随后 check 放行（exit 0）
#   N3 存在新增告警时 --prune 必须拒绝写入且不篡改基线（exit 1）
#   N4 未知参数 / 缺失 shellcheck → fail-closed 拒绝（exit 1）
# ============================================================
set -u

if [ "${PONYGO_SPEC_SELFRUN:-0}" != "1" ] && command -v timeout >/dev/null 2>&1; then
  export PONYGO_SPEC_SELFRUN=1
  exec timeout 40 bash "$0" "$@"
fi

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
GATE="$ROOT/.meta/gates/shellcheck-ratchet.sh"

SC_BIN="${PONYGO_SHELLCHECK_BIN:-shellcheck}"
if ! command -v "$SC_BIN" >/dev/null 2>&1 && [ ! -x "$SC_BIN" ]; then
  echo "shellcheck-ratchet.spec: FAIL 缺少 shellcheck（$SC_BIN），无法执行自检（fail-closed）" >&2
  exit 1
fi

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

PASS_N=0
REJECTS=0
fail() { echo "shellcheck-ratchet.spec: FAIL $*" >&2; exit 1; }

# 构造带 1 条 SC2034 告警的夹具脚本
d="$TMPD/case"
mkdir -p "$d"
cat > "$d/sample.sh" << 'EOF'
#!/usr/bin/env bash
unused_var="hello"
echo "ok"
EOF
cat > "$d/base.tsv" << 'EOF'
# test baseline
sample.sh	SC2034	1
EOF

# P1: 精确匹配放行
out=$(PONYGO_SHELLCHECK_BIN="$SC_BIN" bash "$GATE" --root "$d" --baseline "$d/base.tsv" --files sample.sh 2>&1) || fail "P1 匹配样本被误拒：$out"
PASS_N=$((PASS_N + 1))

# N1: 新增一条告警（SC2034 变为 2）→ 必须拒绝
cat > "$d/sample.sh" << 'EOF'
#!/usr/bin/env bash
unused_var="hello"
unused_var2="world"
echo "ok"
EOF
if out=$(PONYGO_SHELLCHECK_BIN="$SC_BIN" bash "$GATE" --root "$d" --baseline "$d/base.tsv" --files sample.sh 2>&1); then
  fail "N1 新增告警未被拒绝：$out"
fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# N3: 存在新增告警时 --prune 必须拒绝写入且基线保持原样
before_sha=$(sha256sum "$d/base.tsv" | awk '{print $1}')
if out=$(PONYGO_SHELLCHECK_BIN="$SC_BIN" bash "$GATE" --prune --root "$d" --baseline "$d/base.tsv" --files sample.sh 2>&1); then
  fail "N3 存在新增告警时 --prune 未拒绝：$out"
fi
after_sha=$(sha256sum "$d/base.tsv" | awk '{print $1}')
[ "$before_sha" = "$after_sha" ] || fail "N3 --prune 失败后篡改了基线文件"
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# N2: 告警已清零但基线未收缩 → check 必须拒绝
cat > "$d/sample.sh" << 'EOF'
#!/usr/bin/env bash
echo "clean"
EOF
if out=$(PONYGO_SHELLCHECK_BIN="$SC_BIN" bash "$GATE" --root "$d" --baseline "$d/base.tsv" --files sample.sh 2>&1); then
  fail "N2 过期基线未被拒绝：$out"
fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# P2: --prune 收缩后 check 放行
out=$(PONYGO_SHELLCHECK_BIN="$SC_BIN" bash "$GATE" --prune --root "$d" --baseline "$d/base.tsv" --files sample.sh 2>&1) || fail "P2 --prune 失败：$out"
out=$(PONYGO_SHELLCHECK_BIN="$SC_BIN" bash "$GATE" --root "$d" --baseline "$d/base.tsv" --files sample.sh 2>&1) || fail "P2 收缩后 check 未放行：$out"
PASS_N=$((PASS_N + 1))

# N4: 未知参数 & 缺失 shellcheck → fail-closed
if out=$(bash "$GATE" --bogus-opt 2>&1); then fail "N4 未知参数未被拒：$out"; fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))
if out=$(PONYGO_SHELLCHECK_BIN=/nonexistent/shellcheck bash "$GATE" --root "$d" --baseline "$d/base.tsv" --files sample.sh 2>&1); then
  fail "N4 缺失 shellcheck 未被拒：$out"
fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

printf '##SPEC asserts=%s rejects=%s\n' "$PASS_N" "$REJECTS"
echo "shellcheck-ratchet.spec: PASS（P1–P2 放行与收缩 + N1–N4 拒绝）"
exit 0
