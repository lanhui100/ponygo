#!/usr/bin/env bash
# ============================================================
# skill-meta-verify.spec.sh —— skill-meta-verify.sh 的负样本与契约自检
#
# 断言面：
#   P1 合法技能（含默认、disable-model-invocation: true、user-invocable: false）→ 放行
#   N1 缺少 frontmatter → 拒绝
#   N2 name 与目录名不一致 → 拒绝
#   N3 缺少 description → 拒绝
#   N4 user-invocable 非法布尔值（maybe）→ 拒绝
#   N5 死锁组合（user-invocable: false + disable-model-invocation: true）→ 拒绝
#   N6 未知参数 → fail-closed 拒绝
# ============================================================
set -u

if [ "${PONYGO_SPEC_SELFRUN:-0}" != "1" ] && command -v timeout >/dev/null 2>&1; then
  export PONYGO_SPEC_SELFRUN=1
  exec timeout 40 bash "$0" "$@"
fi

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
GATE="$ROOT/.meta/gates/skill-meta-verify.sh"

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

PASS_N=0
REJECTS=0
fail() { echo "skill-meta-verify.spec: FAIL $*" >&2; exit 1; }

# P1: 合法正样本（含双向调用权限声明）
d="$TMPD/p1"
mkdir -p "$d/.agents/skills/alpha" "$d/.meta/skills-library/beta"
cat > "$d/.agents/skills/alpha/SKILL.md" << 'EOF'
---
name: alpha
description: Trigger when reviewing alpha.
user-invocable: true
disable-model-invocation: true
---
# Alpha
EOF
cat > "$d/.meta/skills-library/beta/SKILL.md" << 'EOF'
---
name: beta
description: Trigger automatically for beta tasks.
user-invocable: false
---
# Beta
EOF
out=$(bash "$GATE" --root "$d" 2>&1) || fail "P1 合法样本被误拒：$out"
PASS_N=$((PASS_N + 1))

# N1: 缺少 frontmatter
d="$TMPD/n1"
mkdir -p "$d/.agents/skills/nofm"
printf '# No frontmatter\n' > "$d/.agents/skills/nofm/SKILL.md"
if out=$(bash "$GATE" --root "$d" 2>&1); then fail "N1 缺 frontmatter 未被拒：$out"; fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# N2: name 与目录名不一致
d="$TMPD/n2"
mkdir -p "$d/.agents/skills/right-dir"
cat > "$d/.agents/skills/right-dir/SKILL.md" << 'EOF'
---
name: wrong-name
description: Some desc.
---
EOF
if out=$(bash "$GATE" --root "$d" 2>&1); then fail "N2 name 不匹配未被拒：$out"; fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# N3: 缺少 description
d="$TMPD/n3"
mkdir -p "$d/.agents/skills/nodesc"
cat > "$d/.agents/skills/nodesc/SKILL.md" << 'EOF'
---
name: nodesc
---
EOF
if out=$(bash "$GATE" --root "$d" 2>&1); then fail "N3 缺 description 未被拒：$out"; fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# N4: 非法布尔值
d="$TMPD/n4"
mkdir -p "$d/.agents/skills/badbool"
cat > "$d/.agents/skills/badbool/SKILL.md" << 'EOF'
---
name: badbool
description: Some desc.
user-invocable: maybe
---
EOF
if out=$(bash "$GATE" --root "$d" 2>&1); then fail "N4 非法布尔未被拒：$out"; fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# N5: 死锁组合（人机均不可调用）
d="$TMPD/n5"
mkdir -p "$d/.agents/skills/deadlock"
cat > "$d/.agents/skills/deadlock/SKILL.md" << 'EOF'
---
name: deadlock
description: Nobody can call this.
user-invocable: false
disable-model-invocation: true
---
EOF
if out=$(bash "$GATE" --root "$d" 2>&1); then fail "N5 死锁权限组合未被拒：$out"; fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

# N6: 未知参数 fail-closed
if out=$(bash "$GATE" --bogus 2>&1); then fail "N6 未知参数未被拒：$out"; fi
PASS_N=$((PASS_N + 1)); REJECTS=$((REJECTS + 1))

printf '##SPEC asserts=%s rejects=%s\n' "$PASS_N" "$REJECTS"
echo "skill-meta-verify.spec: PASS（P1 放行 + N1–N6 拒绝）"
exit 0
