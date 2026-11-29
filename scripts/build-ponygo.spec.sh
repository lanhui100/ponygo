#!/usr/bin/env bash
# ============================================================
# build-ponygo.spec.sh —— scripts/build-ponygo.sh 的负样本与契约自检
#
# 断言面：
#   P1 build 生成 ponygo 后，--check 逐字节校验放行（exit 0）
#   N1 修改 src/*.sh 但未重新 build → --check 拒绝（exit 1）
#   N2 直接手改 ponygo 产物 → --check 拒绝（exit 1）
#   P2 重新 build 后恢复一致 → --check 放行（exit 0）
#   N3 未知参数与空 src 目录 → fail-closed 拒绝（exit 1）
# ============================================================
set -u

if [ "${PONYGO_SPEC_SELFRUN:-0}" != "1" ] && command -v timeout >/dev/null 2>&1; then
  export PONYGO_SPEC_SELFRUN=1
  exec timeout 40 bash "$0" "$@"
fi

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILDER="$ROOT/scripts/build-ponygo.sh"

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

PASS_N=0
REJECTS=0
fail() { echo "build-ponygo.spec: FAIL $*" >&2; exit 1; }

d="$TMPD/repo"
mkdir -p "$d/src"
printf '#!/usr/bin/env bash\npart_a() { echo a; }\n' > "$d/src/00-a.sh"
printf 'part_b() { echo b; }\n' > "$d/src/01-b.sh"

# P1: build + --check 放行
out=$(bash "$BUILDER" --root "$d" 2>&1) || fail "P1 build 失败：$out"
out=$(bash "$BUILDER" --check --root "$d" 2>&1) || fail "P1 --check 误拒：$out"
PASS_N=$((PASS_N + 1))

# N1: 改源码未重编译 → --check 必须拒绝
printf 'part_b() { echo b2; }\n' > "$d/src/01-b.sh"
if out=$(bash "$BUILDER" --check --root "$d" 2>&1); then
  fail "N1 源码漂移未被 --check 拒绝：$out"
fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# P2: 重建后恢复一致
out=$(bash "$BUILDER" --root "$d" 2>&1) || fail "P2 重建失败：$out"
out=$(bash "$BUILDER" --check --root "$d" 2>&1) || fail "P2 重建后 --check 误拒：$out"
PASS_N=$((PASS_N + 1))

# N2: 直接手改产物 ponygo → --check 必须拒绝
printf '# hand edit\n' >> "$d/ponygo"
if out=$(bash "$BUILDER" --check --root "$d" 2>&1); then
  fail "N2 手改产物未被 --check 拒绝：$out"
fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# N3: 未知参数 & 空 src 目录 → fail-closed
if out=$(bash "$BUILDER" --bogus 2>&1); then fail "N3 未知参数未被拒：$out"; fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))
mkdir -p "$TMPD/empty/src"
if out=$(bash "$BUILDER" --check --root "$TMPD/empty" 2>&1); then fail "N3 空 src 未被拒：$out"; fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

printf '##SPEC asserts=%s rejects=%s\n' "$PASS_N" "$REJECTS"
echo "build-ponygo.spec: PASS（P1–P2 构建校验 + N1–N3 漂移与非法输入拒绝）"
exit 0
