#!/usr/bin/env bash
# ============================================================
# skill-meta-verify.sh —— 技能 YAML frontmatter 与双向调用权限门（实例门）
#
# 用法：bash .meta/gates/skill-meta-verify.sh [--root <dir>]
#       -h|--help 打印用法后 exit 0；未知参数一律 exit 1（fail-closed）。
# 扫描范围：.agents/skills/*/SKILL.md 与 .meta/skills-library/*/SKILL.md。
# 规则：
#   1) 必须以合法闭合 YAML frontmatter（--- ... ---）开头；
#   2) 必填非空 name，且必须与所在技能目录名一致；
#   3) 必填非空 description（触发条件内联）；
#   4) 若声明 user-invocable 或 disable-model-invocation，必须为严格布尔 true/false；
#   5) 禁止死锁组合：user-invocable: false 且 disable-model-invocation: true（人机均不可调用）。
# 退出码：0 全部合规；1 检出违规、参数非法或缺少 python3。
# ============================================================
set -u

ROOT=$(cd "$(dirname "$0")/../.." && pwd) || {
  echo "skill-meta-verify: FAIL 无法解析仓库根" >&2
  exit 1
}

TARGET_ROOT="$ROOT"
while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help)
      printf '%s\n' '用法：bash .meta/gates/skill-meta-verify.sh [--root <dir>]' \
        '校验 .agents/skills/*/SKILL.md 与 .meta/skills-library/*/SKILL.md 的元数据与调用权限。'
      exit 0 ;;
    --root)
      shift
      if [ "$#" -eq 0 ] || [ -z "$1" ]; then
        echo "skill-meta-verify: FAIL --root 缺少目录参数" >&2
        exit 1
      fi
      TARGET_ROOT="$1"
      shift ;;
    *)
      printf 'skill-meta-verify: FAIL 未知参数：%s（--help 看用法）\n' "$1" >&2
      exit 1 ;;
  esac
done

if [ ! -d "$TARGET_ROOT" ]; then
  printf 'skill-meta-verify: FAIL 目标目录不存在：%s\n' "$TARGET_ROOT" >&2
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "skill-meta-verify: FAIL 缺少 python3（fail-closed）" >&2
  exit 1
fi

python3 - "$TARGET_ROOT" << 'PY'
import glob, os, sys

root = os.path.abspath(sys.argv[1])
patterns = [
    os.path.join(root, ".agents", "skills", "*", "SKILL.md"),
    os.path.join(root, ".meta", "skills-library", "*", "SKILL.md"),
]

files = []
for pat in patterns:
    files.extend(sorted(glob.glob(pat)))

if not files:
    print("skill-meta-verify: FAIL 未发现任何 SKILL.md（fail-closed）", file=sys.stderr)
    sys.exit(1)

errors = []

def parse_frontmatter(path):
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        lines = fh.read().splitlines()
    if not lines or lines[0].strip() != "---":
        return None, "缺少开头的 --- YAML frontmatter"
    end_idx = None
    for i in range(1, len(lines)):
        if lines[i].strip() == "---":
            end_idx = i
            break
    if end_idx is None:
        return None, "YAML frontmatter 未闭合"
    meta = {}
    cur_key = None
    for raw in lines[1:end_idx]:
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        if raw[0].isspace() and cur_key is not None:
            meta[cur_key] = (meta[cur_key] + " " + raw.strip()).strip()
            continue
        if ":" not in raw:
            return None, f"frontmatter 非法行：{raw}"
        k, v = raw.split(":", 1)
        k = k.strip()
        v = v.strip()
        if len(v) >= 2 and ((v[0] == '"' and v[-1] == '"') or (v[0] == "'" and v[-1] == "'")):
            v = v[1:-1].strip()
        meta[k] = v
        cur_key = k
    return meta, None

for f in files:
    rel = os.path.relpath(f, root).replace("\\", "/")
    dir_name = os.path.basename(os.path.dirname(f))
    meta, err = parse_frontmatter(f)
    if err:
        errors.append(f"{rel}: {err}")
        continue
    name = meta.get("name", "").strip()
    desc = meta.get("description", "").strip()
    if not name:
        errors.append(f"{rel}: 缺少必填字段 name")
    elif name != dir_name:
        errors.append(f"{rel}: name ({name}) 与目录名 ({dir_name}) 不一致")
    if not desc:
        errors.append(f"{rel}: 缺少必填字段 description")

    ui = meta.get("user-invocable")
    dmi = meta.get("disable-model-invocation")
    for flag_name, flag_val in (("user-invocable", ui), ("disable-model-invocation", dmi)):
        if flag_val is not None and flag_val not in ("true", "false"):
            errors.append(f"{rel}: {flag_name} 必须为严格布尔 true/false（实得 {flag_val!r}）")

    if ui == "false" and dmi == "true":
        errors.append(f"{rel}: 死锁权限组合（user-invocable: false 且 disable-model-invocation: true，人机均不可调用）")

if errors:
    for e in errors:
        print(f"skill-meta-verify: FAIL {e}", file=sys.stderr)
    sys.exit(1)

print(f"skill-meta-verify: PASS（校验 {len(files)} 个 SKILL.md，name/description/调用权限全部合规）")
sys.exit(0)
PY
