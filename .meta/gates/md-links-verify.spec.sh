#!/usr/bin/env bash
# ============================================================
# md-links-verify.spec.sh —— md-links-verify.sh 的负样本与契约自检
#
# 断言面：
#   P1 合法相对链接 + 外部 URL + 纯锚点 → 放行（exit 0）
#   P2 围栏代码块与行内代码内的假链接不误报 → 放行（exit 0）
#   P3 archived/ 与 .scratch/ 下的断链按排除范围跳过 → 放行（exit 0）
#   N1 活动文档内相对路径断链 → 拒绝（exit 1）并点名文件与断链
#   N2 未知参数 → fail-closed 拒绝（exit 1）
#   N3 --root 指向不存在目录 → fail-closed 拒绝（exit 1）
# ============================================================
set -u

if [ "${PONYGO_SPEC_SELFRUN:-0}" != "1" ] && command -v timeout >/dev/null 2>&1; then
  export PONYGO_SPEC_SELFRUN=1
  exec timeout 40 bash "$0" "$@"
fi

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
GATE="$ROOT/.meta/gates/md-links-verify.sh"

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

PASS_N=0
REJECTS=0
fail() { echo "md-links-verify.spec: FAIL $*" >&2; exit 1; }

# P1: 合法相对链接 + 外部 URL + 纯锚点
d="$TMPD/p1"
mkdir -p "$d/docs"
printf '# Target\n' > "$d/docs/target.md"
printf 'See [ok](docs/target.md#sec), [web](https://example.com), [top](#top).\n' > "$d/README.md"
out=$(bash "$GATE" --root "$d" 2>&1) || fail "P1 合法样本被误拒：$out"
PASS_N=$((PASS_N + 1))

# P2: 围栏代码块与行内代码内的假链接不误报
d="$TMPD/p2"
mkdir -p "$d"
cat > "$d/README.md" << 'EOF'
Inline `[ghost](missing-inline.md)` ignored.
```markdown
[fenced](missing-fenced.md)
```
EOF
out=$(bash "$GATE" --root "$d" 2>&1) || fail "P2 代码块内链接误报：$out"
PASS_N=$((PASS_N + 1))

# P3: archived 与 .scratch 排除范围不报红
d="$TMPD/p3"
mkdir -p "$d/.agents/notes/archived/process" "$d/.scratch/tmp"
printf 'Old [dead](no-such-file.md)\n' > "$d/.agents/notes/archived/process/old.md"
printf 'Tmp [dead](no-such-file.md)\n' > "$d/.scratch/tmp/draft.md"
out=$(bash "$GATE" --root "$d" 2>&1) || fail "P3 排除目录断链误报：$out"
PASS_N=$((PASS_N + 1))

# N1: 活动文档相对断链必须拒绝并点名文件与目标
d="$TMPD/n1"
mkdir -p "$d/docs"
printf 'Broken [link](../missing-doc.md)\n' > "$d/docs/guide.md"
if out=$(bash "$GATE" --root "$d" 2>&1); then
  fail "N1 活动文档断链未被拒绝：$out"
fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))
printf '%s' "$out" | grep -qF 'docs/guide.md' || fail "N1 拒绝输出未点名文件：$out"
printf '%s' "$out" | grep -qF '../missing-doc.md' || fail "N1 拒绝输出未点名断链：$out"
PASS_N=$((PASS_N + 1))

# N2: 未知参数 fail-closed
if out=$(bash "$GATE" --bogus-flag 2>&1); then
  fail "N2 未知参数未被拒绝：$out"
fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# N3: --root 不存在目录 fail-closed
if out=$(bash "$GATE" --root "$TMPD/no-such-dir" 2>&1); then
  fail "N3 不存在目录未被拒绝：$out"
fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

printf '##SPEC asserts=%s rejects=%s\n' "$PASS_N" "$REJECTS"
echo "md-links-verify.spec: PASS（P1–P3 放行 + N1–N3 拒绝）"
exit 0
