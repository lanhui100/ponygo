#!/usr/bin/env bash
# ============================================================
# tests/acceptance/ui-dimension/run-all.sh —— ponygo ui 维度 CLI 端到端回归测试套件
#
# 边界说明：
#   - 独立验收套件（对齐 observe-b027 模式），不改 tests/run.sh 的 94 场景硬锚；
#   - 所有夹具全在 mktemp -d 隔离沙箱内创建，EXIT 自动清理；零外网依赖；
#   - 验证覆盖：help/status(--json)/init(greenfield|brownfield|dry-run|symlink)/
#     audit(ui0|ui1|ui3 fail-closed|--base|2>3>1>0 聚合|--warn-only 拒绝)/
#     upgrade(--check|漂移修复|契约版本拒绝)/retire(ui1|off 零业务破坏)/
#     技能路径发现优先级与选项守卫隔离。
# ============================================================
set -u

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
CLI="$ROOT/ponygo"
SKILL_DIR="$ROOT/skills/ui-onboarding"

TMP_BASE=$(mktemp -d "${TMPDIR:-/tmp}/ponygo-ui-acc.XXXXXX") || exit 2
trap 'rm -rf "$TMP_BASE"' EXIT

PASS=0
FAIL=0

ok() {
  PASS=$((PASS + 1))
  printf '  PASS  %s\n' "$1"
}

bad() {
  FAIL=$((FAIL + 1))
  printf '  FAIL  %s\n' "$1" >&2
}

assert_eq() {
  local desc="$1" exp="$2" got="$3"
  if [ "$exp" = "$got" ]; then ok "$desc"; else bad "$desc（期望 [$exp] 实得 [$got]）"; fi
}

assert_contains() {
  local desc="$1" hay="$2" needle="$3"
  case "$hay" in
    *"$needle"*) ok "$desc" ;;
    *) bad "$desc（未找到 [$needle]）" ;;
  esac
}

assert_not_contains() {
  local desc="$1" hay="$2" needle="$3"
  case "$hay" in
    *"$needle"*) bad "$desc（不应包含 [$needle]）" ;;
    *) ok "$desc" ;;
  esac
}

new_sandbox() {
  local d
  d=$(mktemp -d "$TMP_BASE/case.XXXXXX")
  printf '%s\n' "$d"
}

echo "===== ponygo ui 维度 CLI 验收测试 ====="

# 1. Help & Option Guards
echo "--- [1] 帮助文案与非法选项守卫"
out=$(bash "$CLI" ui --help 2>&1); rc=$?
assert_eq "ui --help exit 0" "0" "$rc"
assert_contains "ui --help 包含子命令列表" "$out" "ponygo ui audit"
assert_contains "ui --help 写明 ui3 返回 exit 2" "$out" "exit 2"

out=$(bash "$CLI" --help 2>&1); rc=$?
assert_eq "top --help exit 0" "0" "$rc"
assert_contains "top --help 注册顶层 ui 命令" "$out" "  ponygo ui"

# --level ui3 必须 fail-closed exit 2
D=$(new_sandbox)
out=$(cd "$D" && bash "$CLI" ui audit --level ui3 2>&1); rc=$?
assert_eq "ui audit --level ui3 fail-closed exit 2" "2" "$rc"
assert_contains "ui audit --level ui3 提示人工评审" "$out" "ui3"

# --warn-only 必须被拒绝（非 0）
out=$(cd "$D" && bash "$CLI" ui audit --warn-only 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then ok "ui audit --warn-only 被拒绝（rc=$rc）"; else bad "ui audit --warn-only 不得返回 0"; fi

# 跨命令选项隔离
out=$(cd "$D" && bash "$CLI" status --mode greenfield 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then ok "--mode 仅限 ui init（status 拒绝，rc=$rc）"; else bad "status 不应接受 --mode"; fi

out=$(cd "$D" && bash "$CLI" ui status --level ui1 2>&1); rc=$?
assert_eq "ui status 拒绝 --level（exit 2）" "2" "$rc"

# 2. ui status（未初始化状态，只读 exit 0 + --json 合法单行）
echo "--- [2] ui status 只读与 JSON 机读面"
D=$(new_sandbox)
out=$(cd "$D" && bash "$CLI" ui status --json 2>/dev/null); rc=$?
assert_eq "未初始化仓 ui status --json exit 0" "0" "$rc"
lines=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
assert_eq "ui status --json stdout 恰为单行" "1" "$lines"
parsed=$(node -e 'const j = JSON.parse(process.argv[1]); console.log([j.dimension, j.command, j.exit, j.ui0_ready, j.skill_present].join("|"));' "$out" 2>/dev/null || echo "BAD_JSON")
assert_eq "ui status --json 字段校验" "ui|status|0|false|true" "$parsed"

# 3. ui init --dry-run 零落盘
echo "--- [3] ui init --dry-run 零落盘"
D=$(new_sandbox)
out=$(cd "$D" && bash "$CLI" ui init --mode greenfield --dry-run 2>&1); rc=$?
assert_eq "ui init --dry-run exit 0" "0" "$rc"
if [ ! -e "$D/docs/ui-design.yaml" ] && [ ! -e "$D/AGENTS.md" ]; then
  ok "ui init --dry-run 零落盘"
else
  bad "ui init --dry-run 不应写入文件"
fi

# 4. ui init --mode greenfield + 符号链接 CLAUDE.md -> AGENTS.md 保护 + ui0/ui1 全通
echo "--- [4] Greenfield 初始化、符号链接穿透与 ui0/ui1 通过"
D=$(new_sandbox)
printf '# Custom Agents\n' > "$D/AGENTS.md"
ln -s AGENTS.md "$D/CLAUDE.md"
out=$(cd "$D" && bash "$CLI" ui init --mode greenfield 2>&1); rc=$?
assert_eq "ui init --mode greenfield exit 0" "0" "$rc"
if [ -L "$D/CLAUDE.md" ]; then ok "CLAUDE.md -> AGENTS.md 符号链接保持未破坏"; else bad "CLAUDE.md 符号链接被破坏"; fi
assert_contains "AGENTS.md 注入第 7 条 reference_page.file 准则" "$(cat "$D/AGENTS.md")" "reference_page.file"
assert_contains "AGENTS.md 保留原有正文" "$(cat "$D/AGENTS.md")" "# Custom Agents"
if [ -f "$D/docs/ui-design.yaml" ] && [ -f "$D/src/styles/tokens.css" ] && [ -f "$D/src/pages/ui-showcase.html" ]; then
  ok "greenfield 生成 ui-design.yaml、tokens.css、ui-showcase.html"
else
  bad "greenfield 缺少初始化文件"
fi

# 重复 init 无 --force 必须拒绝
out=$(cd "$D" && bash "$CLI" ui init --mode greenfield 2>&1); rc=$?
assert_eq "重复 ui init 无 --force 拒绝（exit 1）" "1" "$rc"

# ui0 & ui1 全部通过
out=$(cd "$D" && bash "$CLI" ui audit --level ui0 2>&1); rc=$?
assert_eq "greenfield 初始化后 ui0 exit 0" "0" "$rc"

out=$(cd "$D" && bash "$CLI" ui audit --level ui1 --json 2>/dev/null); rc=$?
assert_eq "greenfield 初始化后 ui1 --json exit 0" "0" "$rc"
parsed=$(node -e 'const j = JSON.parse(process.argv[1]); console.log([j.dimension, j.command, j.level, j.exit, j.ui0_rc, j.ui1_rc].join("|"));' "$out" 2>/dev/null || echo "BAD_JSON")
assert_eq "ui audit --level ui1 --json 词表准确" "ui|audit|ui1|0|0|0" "$parsed"

# 故意引入硬编码颜色 → ui1 exit 1
mkdir -p "$D/src/components"
printf '.bad-btn { color: #ff0000; }\n' > "$D/src/components/bad.css"
out=$(cd "$D" && bash "$CLI" ui audit --level ui1 2>&1); rc=$?
assert_eq "引入裸色值后 ui1 拦截（exit 1）" "1" "$rc"

# 5. Brownfield 初始化 + --base 增量模式
echo "--- [5] Brownfield 初始化与 --base 增量 Diff 扫描"
D=$(new_sandbox)
(cd "$D" && git init -q && git config user.email "t@example.com" && git config user.name "t")
mkdir -p "$D/src/legacy"
printf '.legacy { color: #123456; }\n' > "$D/src/legacy/old.css"
out=$(cd "$D" && bash "$CLI" ui init --mode brownfield 2>&1); rc=$?
assert_eq "ui init --mode brownfield exit 0" "0" "$rc"
(cd "$D" && git add -A && git commit -q -m "baseline")
# 增量无变更 → --base HEAD 通过（存量 old.css 不阻塞）
out=$(cd "$D" && bash "$CLI" ui audit --level ui1 --base HEAD 2>&1); rc=$?
assert_eq "brownfield --base HEAD 无增量变更 → exit 0" "0" "$rc"
# 新增违规文件 → --base HEAD~1 拦截
printf '.new-bad { color: #ff00ff; }\n' > "$D/src/legacy/new.css"
(cd "$D" && git add -A && git commit -q -m "add bad")
out=$(cd "$D" && bash "$CLI" ui audit --level ui1 --base HEAD~1 2>&1); rc=$?
assert_eq "brownfield --base HEAD~1 拦截新增裸色 → exit 1" "1" "$rc"

# 6. 退出码严格优先级聚合（2 > 3 > 1 > 0）
echo "--- [6] 退出码严格优先级 2 > 3 > 1 > 0"
D=$(new_sandbox)
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
# 制造 ui0=2（标记区损坏）+ ui1=1（裸色违规）→ 聚合必须为 2
printf '\n<!-- BEGIN ui-constitution -->\n' >> "$D/AGENTS.md"
printf '.x { color: #ff0000; }\n' > "$D/src/bad.css"
out=$(cd "$D" && bash "$CLI" ui audit --level ui1 2>&1); rc=$?
assert_eq "ui0=2 + ui1=1 聚合优先级返回 exit 2" "2" "$rc"

# 7. ui upgrade --check / 漂移修复 / 契约版本不兼容拒绝
echo "--- [7] ui upgrade 契约检查与投影块刷新"
D=$(new_sandbox)
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
out=$(cd "$D" && bash "$CLI" ui upgrade --check 2>&1); rc=$?
assert_eq "ui upgrade --check 一致时 exit 0" "0" "$rc"

# 人为篡改投影块正文 → --check 返回 exit 1；运行 upgrade 后恢复 exit 0
sed -i 's/标杆页参照/标杆页漂移/' "$D/AGENTS.md"
out=$(cd "$D" && bash "$CLI" ui upgrade --check 2>&1); rc=$?
assert_eq "投影块漂移后 ui upgrade --check exit 1" "1" "$rc"
out=$(cd "$D" && bash "$CLI" ui upgrade 2>&1); rc=$?
assert_eq "ui upgrade 刷新投影块 exit 0" "0" "$rc"
out=$(cd "$D" && bash "$CLI" ui upgrade --check 2>&1); rc=$?
assert_eq "刷新后 ui upgrade --check 恢复 exit 0" "0" "$rc"

# 技能路径发现优先级：--skill-dir 指向版本过低假技能 → exit 2
FAKE_SKILL="$TMP_BASE/fake-skill"
mkdir -p "$FAKE_SKILL/references"
printf '{"contract_version":"0.1.0"}\n' > "$FAKE_SKILL/references/contract.json"
out=$(cd "$D" && bash "$CLI" ui upgrade --check --skill-dir "$FAKE_SKILL" 2>&1); rc=$?
assert_eq "低版本契约 --skill-dir fail-closed exit 2" "2" "$rc"

# PONYGO_UI_SKILL_DIR 指向不存在目录 → exit 2
out=$(cd "$D" && PONYGO_UI_SKILL_DIR="$TMP_BASE/nope" bash "$CLI" ui audit --level ui1 2>&1); rc=$?
assert_eq "缺失 PONYGO_UI_SKILL_DIR fail-closed exit 2" "2" "$rc"

# 8. ui retire 双向降级与撤出（不破坏业务代码与符号链接）
echo "--- [8] ui retire 降级与撤出（零业务破坏）"
D=$(new_sandbox)
printf '# Project Rules\n' > "$D/AGENTS.md"
ln -s AGENTS.md "$D/CLAUDE.md"
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
mkdir -p "$D/.agents" "$D/src/app"
printf '{"version":1,"counts":{}}\n' > "$D/.agents/ui-baseline.json"
printf 'export const app = 1;\n' > "$D/src/app/index.js"

# 降级到 ui1：移除 baseline，保留投影块
out=$(cd "$D" && bash "$CLI" ui retire --level ui1 2>&1); rc=$?
assert_eq "ui retire --level ui1 exit 0" "0" "$rc"
if [ ! -f "$D/.agents/ui-baseline.json" ]; then ok "retire --level ui1 移除 .agents/ui-baseline.json"; else bad "retire --level ui1 未移除 baseline"; fi
assert_contains "retire --level ui1 保留 AGENTS.md 投影块" "$(cat "$D/AGENTS.md")" "<!-- BEGIN ui-constitution -->"

# 撤出到 off：移除投影块，保留块外正文、CLAUDE.md 符号链接、业务源码、docs/ui-design.yaml 与 tokens.css
out=$(cd "$D" && bash "$CLI" ui retire --level off 2>&1); rc=$?
assert_eq "ui retire --level off exit 0" "0" "$rc"
assert_not_contains "retire --level off 清除 BEGIN 标记" "$(cat "$D/AGENTS.md")" "<!-- BEGIN ui-constitution -->"
assert_contains "retire --level off 保留块外既有内容" "$(cat "$D/AGENTS.md")" "# Project Rules"
if [ -L "$D/CLAUDE.md" ]; then ok "retire --level off 保持 CLAUDE.md 符号链接"; else bad "retire --level off 破坏 CLAUDE.md 符号链接"; fi
if [ -f "$D/src/app/index.js" ] && [ -f "$D/docs/ui-design.yaml" ] && [ -f "$D/src/styles/tokens.css" ]; then
  ok "retire --level off 零触碰业务源码与静态资产"
else
  bad "retire --level off 误删文件"
fi

# 缺 --level 的 retire → exit 2
out=$(cd "$D" && bash "$CLI" ui retire 2>&1); rc=$?
assert_eq "ui retire 缺 --level 返回 exit 2" "2" "$rc"


# 9. 安全边界与解析准确性（占位符/符号链接逃逸/YAML&JSON 顶层解析/保护既有 tokens.css）
echo "--- [9] 安全边界、占位符拦截与解析准确性"

# 9a. TODO / TBD 占位符在 ui-design.yaml 与 tokens.css 均必须被 ui0 拦截（exit 1）
D=$(new_sandbox)
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
printf 'extra_note: TODO\n' >> "$D/docs/ui-design.yaml"
out=$(cd "$D" && bash "$CLI" ui audit --level ui0 2>&1); rc=$?
assert_eq "ui-design.yaml 含 TODO 占位符 → ui0 exit 1" "1" "$rc"

D=$(new_sandbox)
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
printf ':root { --x-placeholder: TBD; }\n' >> "$D/src/styles/tokens.css"
out=$(cd "$D" && bash "$CLI" ui audit --level ui0 2>&1); rc=$?
assert_eq "tokens.css 含 TBD 占位符 → ui0 exit 1" "1" "$rc"

# 9b. tokens_file 词法越界、文件符号链接逃逸、父目录符号链接逃逸均必须 exit 2
D=$(new_sandbox)
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
sed -i 's|tokens_file:.*|tokens_file: ../outside.css|' "$D/docs/ui-design.yaml"
out=$(cd "$D" && bash "$CLI" ui audit --level ui0 2>&1); rc=$?
assert_eq "tokens_file 相对越界 ../outside.css → ui0 exit 2" "2" "$rc"

sed -i 's|tokens_file:.*|tokens_file: /etc/passwd|' "$D/docs/ui-design.yaml"
out=$(cd "$D" && bash "$CLI" ui audit --level ui0 2>&1); rc=$?
assert_eq "tokens_file 绝对路径 /etc/passwd → ui0 exit 2" "2" "$rc"

D=$(new_sandbox)
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
rm -f "$D/src/styles/tokens.css"
ln -s /etc/passwd "$D/src/styles/tokens.css"
out=$(cd "$D" && bash "$CLI" ui audit --level ui0 2>&1); rc=$?
assert_eq "tokens_file 文件符号链接逃逸 → ui0 exit 2" "2" "$rc"

D=$(new_sandbox)
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
rm -rf "$D/src/styles"
ln -s /etc "$D/src/styles"
sed -i 's|tokens_file:.*|tokens_file: src/styles/passwd|' "$D/docs/ui-design.yaml"
out=$(cd "$D" && bash "$CLI" ui audit --level ui0 2>&1); rc=$?
assert_eq "tokens_file 父目录符号链接逃逸 → ui0 exit 2" "2" "$rc"

# 9c. YAML 嵌套键不遮蔽顶层键、空值带注释返回 exit 2、引号内 # 不被截断、单行 JSON 顶层键正确解析
D=$(new_sandbox)
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
cat > "$D/docs/ui-design.yaml" <<'YAML_CASE'
schema_version: 2
dark_mode:
  mode: nested-fake
  strategy: class
mode: greenfield
tokens_file: "src/styles/tokens #1.css"
YAML_CASE
cp "$D/src/styles/tokens.css" "$D/src/styles/tokens #1.css"
out=$(cd "$D" && bash "$CLI" ui status --json 2>/dev/null); rc=$?
parsed=$(node -e 'const j = JSON.parse(process.argv[1]); console.log([j.mode, j.tokens_file, j.tokens_exists].join("|"));' "$out" 2>/dev/null || echo "BAD")
assert_eq "YAML 顶层 mode 与引号内 # tokens_file 正确解析" "greenfield|src/styles/tokens #1.css|true" "$parsed"

cat > "$D/docs/ui-design.yaml" <<'YAML_CASE2'
schema_version: 2
mode: greenfield
tokens_file: # empty comment
YAML_CASE2
out=$(cd "$D" && bash "$CLI" ui audit --level ui0 2>&1); rc=$?
assert_eq "YAML 空值带行尾注释 tokens_file → ui0 exit 2（缺声明）" "2" "$rc"

rm -f "$D/docs/ui-design.yaml"
printf '{"mode":"greenfield","tokens_file":"src/styles/tokens.css","dark_mode":{"mode":"nested-dark"}}\n' > "$D/docs/ui-design.json"
out=$(cd "$D" && bash "$CLI" ui status --json 2>/dev/null); rc=$?
parsed=$(node -e 'const j = JSON.parse(process.argv[1]); console.log(j.mode);' "$out" 2>/dev/null || echo "BAD")
assert_eq "单行 JSON 顶层 mode 不被嵌套键遮蔽" "greenfield" "$parsed"

# 9d. 已有 src/styles/tokens.css 时 ui init 默认保留不覆盖；已有 docs/ui-design.json 时无 --force 拒绝
D=$(new_sandbox)
mkdir -p "$D/src/styles"
printf '/* custom-tokens-marker */\n:root { --hit-min: 44px; }\n' > "$D/src/styles/tokens.css"
out=$(cd "$D" && bash "$CLI" ui init --mode brownfield 2>&1); rc=$?
assert_eq "已有 tokens.css 时 ui init exit 0" "0" "$rc"
assert_contains "已有 tokens.css 默认保留不覆盖" "$(cat "$D/src/styles/tokens.css")" "custom-tokens-marker"

D=$(new_sandbox)
mkdir -p "$D/docs"
printf '{"schema_version":2}\n' > "$D/docs/ui-design.json"
out=$(cd "$D" && bash "$CLI" ui init --mode greenfield 2>&1); rc=$?
assert_eq "已有 docs/ui-design.json 时无 --force 拒绝（exit 1）" "1" "$rc"

# 10. 退出码 3 > 1 聚合、--run-specs 集成与重复词/非法旗标拦截
echo "--- [10] 3 > 1 聚合、--run-specs 集成与边界命令拦截"
MOCK_SKILL="$TMP_BASE/mock-skill"
mkdir -p "$MOCK_SKILL/references" "$MOCK_SKILL/scripts" "$MOCK_SKILL/specs"
printf '{"contract_version":"1.0.0"}\n' > "$MOCK_SKILL/references/contract.json"
printf 'process.exit(0);\n' > "$MOCK_SKILL/scripts/check-declaration.mjs"
printf 'process.exit(3);\n' > "$MOCK_SKILL/scripts/audit-ui.mjs"
printf 'console.log("mock-specs-ran"); process.exit(0);\n' > "$MOCK_SKILL/specs/run-specs.mjs"

D=$(new_sandbox)
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
# 移除 AGENTS.md 投影块制造 ui0=1，同时 mock ui2 返回 3 → 3 > 1 聚合必须返回 3
rm -f "$D/AGENTS.md"
out=$(cd "$D" && bash "$CLI" ui audit --level ui2 --skill-dir "$MOCK_SKILL" --json 2>/dev/null); rc=$?
assert_eq "ui0=1 + ui2=3 聚合优先级返回 exit 3" "3" "$rc"
parsed=$(node -e 'const j = JSON.parse(process.argv[1]); console.log([j.exit, j.ui0_rc, j.ui1_rc, j.ui2_rc].join("|"));' "$out" 2>/dev/null || echo "BAD")
assert_eq "ui0=1 + ui2=3 JSON 分项与聚合码一致" "3|1|0|3" "$parsed"

# --run-specs 显式触发 mock specs/run-specs.mjs
D=$(new_sandbox)
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
out=$(cd "$D" && bash "$CLI" ui audit --level ui1 --run-specs --skill-dir "$MOCK_SKILL" --json 2>/dev/null); rc=$?
assert_eq "ui audit --run-specs 集成调用返回 exit 0" "0" "$rc"
parsed=$(node -e 'const j = JSON.parse(process.argv[1]); console.log([j.exit, j.specs_rc].join("|"));' "$out" 2>/dev/null || echo "BAD")
assert_eq "ui audit --run-specs JSON 记录 specs_rc=0" "0|0" "$parsed"

# 重复位置词 ponygo ui status ui 与 ui retire --skill-dir 均必须拒绝
out=$(cd "$D" && bash "$CLI" ui status ui 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then ok "重复位置词 ponygo ui status ui 被拒绝（rc=$rc）"; else bad "ponygo ui status ui 应被拒绝"; fi

out=$(cd "$D" && bash "$CLI" ui retire --level off --skill-dir "$MOCK_SKILL" 2>&1); rc=$?
assert_eq "ui retire 拒绝 --skill-dir（exit 2）" "2" "$rc"

out=$(cd "$D" && bash "$CLI" ui audit --level ui0 --skill-dir "$TMP_BASE/no-such-dir" 2>&1); rc=$?
assert_eq "ui audit --level ui0 显式无效 --skill-dir 返回 exit 2" "2" "$rc"


# 11. 真实项目实测加固项（--update-baseline 守卫与透传、mask-image 零误报、独立 CLAUDE.md 漂移检测）
echo "--- [11] 真实项目加固项回归验证"

# --update-baseline 仅允许在 ui audit --level ui2 下使用
D=$(new_sandbox)
(cd "$D" && bash "$CLI" ui init --mode brownfield >/dev/null 2>&1)
out=$(cd "$D" && bash "$CLI" ui audit --level ui1 --update-baseline 2>&1); rc=$?
assert_eq "ui audit --level ui1 --update-baseline 被拒绝（exit 2）" "2" "$rc"

# mock skill 验证 --update-baseline 正确透传给 audit-ui.mjs
MOCK_BL="$TMP_BASE/mock-bl-skill"
mkdir -p "$MOCK_BL/references" "$MOCK_BL/scripts"
printf '{"contract_version":"1.0.0"}\n' > "$MOCK_BL/references/contract.json"
printf 'process.exit(0);\n' > "$MOCK_BL/scripts/check-declaration.mjs"
printf 'if (!process.argv.includes("--update-baseline")) process.exit(1); process.exit(0);\n' > "$MOCK_BL/scripts/audit-ui.mjs"
out=$(cd "$D" && bash "$CLI" ui audit --level ui2 --update-baseline --skill-dir "$MOCK_BL" 2>&1); rc=$?
assert_eq "ui audit --level ui2 --update-baseline 透传至 audit-ui.mjs（exit 0）" "0" "$rc"

# CSS mask-image / -webkit-mask-image 中的 #000 / rgba(0,0,0,...) 不误报为 hardcoded-color
D=$(new_sandbox)
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
cat > "$D/src/styles/mask.css" <<'MASK_CSS'
.fade-mask {
  -webkit-mask-image: linear-gradient(
    to bottom,
    transparent 0%,
    rgba(0, 0, 0, 0.5) 20%,
    #000 80%,
    transparent 100%
  );
  mask-image: linear-gradient(to bottom, #000 0%, transparent 100%);
}
MASK_CSS
out=$(cd "$D" && bash "$CLI" ui audit --level ui1 2>&1); rc=$?
assert_eq "mask-image / -webkit-mask-image 透明通道色标零误报（exit 0）" "0" "$rc"

# 独立 CLAUDE.md 单独漂移时 ui upgrade --check 应检出（exit 1）
D=$(new_sandbox)
printf '# Agents\n' > "$D/AGENTS.md"
printf '# Claude\n' > "$D/CLAUDE.md"
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
sed -i 's/标杆页参照/标杆页已改/' "$D/CLAUDE.md"
out=$(cd "$D" && bash "$CLI" ui upgrade --check 2>&1); rc=$?
assert_eq "独立 CLAUDE.md 投影漂移时 ui upgrade --check 返回 exit 1" "1" "$rc"
out=$(cd "$D" && bash "$CLI" ui upgrade 2>&1); rc=$?
assert_eq "ui upgrade 修复独立 CLAUDE.md 漂移（exit 0）" "0" "$rc"
out=$(cd "$D" && bash "$CLI" ui upgrade --check 2>&1); rc=$?
assert_eq "修复后 ui upgrade --check 恢复 exit 0" "0" "$rc"

# allowed_radii_px 允许项目声明合法微圆角（如 2px），同时仍拦截未声明圆角与超限滥用
D=$(new_sandbox)
(cd "$D" && bash "$CLI" ui init --mode greenfield >/dev/null 2>&1)
printf 'allowed_radii_px: [2]\n' >> "$D/docs/ui-design.yaml"
printf '.chip { border-radius: 2px; }\n' > "$D/src/styles/chip.css"
out=$(cd "$D" && bash "$CLI" ui audit --level ui1 2>&1); rc=$?
assert_eq "allowed_radii_px:[2] 放行合法 2px 微圆角（exit 0）" "0" "$rc"
printf '.chip { border-radius: 3px; }\n' > "$D/src/styles/chip.css"
out=$(cd "$D" && bash "$CLI" ui audit --level ui1 2>&1); rc=$?
assert_eq "allowed_radii_px:[2] 仍拦截未声明的 3px 魔法圆角（exit 1）" "1" "$rc"
sed -i 's/allowed_radii_px: \[2\]/allowed_radii_px: [1, 2, 3, 5, 6, 7, 9, 10, 11]/' "$D/docs/ui-design.yaml"
out=$(cd "$D" && bash "$CLI" ui audit --level ui1 2>&1); rc=$?
assert_eq "allowed_radii_px 超过 8 项防滥用上限返回 exit 2" "2" "$rc"

echo ""
printf '##SUMMARY ui-dimension pass=%s fail=%s\n' "$PASS" "$FAIL"
if [ "$FAIL" -ne 0 ]; then
  echo "结果：FAIL（$FAIL 项失败）" >&2
  exit 1
fi
echo "结果：PASS（$PASS 项全过）"
exit 0
