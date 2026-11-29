#!/usr/bin/env bash
# ============================================================
# md-links-verify.sh —— 活动 Markdown 文档相对路径断链门（实例门）
#
# 用法：bash .meta/gates/md-links-verify.sh [--root <dir>]
#       -h|--help 打印用法后 exit 0；未知参数一律 exit 1（fail-closed）。
# 扫描范围：仓库内所有活动 *.md（排除 .git / .agents/notes/archived / backlog/legacy / revisions / .scratch）。
# 规则：剔除围栏代码块与行内代码后，所有相对路径链接目标必须真实存在（跳过 http(s)://、mailto:、纯 # 锚点）。
# 退出码：0 零断链；1 检出断链、参数非法或缺少 python3。
# ============================================================
set -u

ROOT=$(cd "$(dirname "$0")/../.." && pwd) || {
  echo "md-links-verify: FAIL 无法解析仓库根" >&2
  exit 1
}

TARGET_ROOT="$ROOT"
while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help)
      printf '%s\n' '用法：bash .meta/gates/md-links-verify.sh [--root <dir>]' \
        '校验活动 Markdown 文档中的所有相对路径链接是否存在；0 通过，1 断链或参数非法。'
      exit 0 ;;
    --root)
      shift
      if [ "$#" -eq 0 ] || [ -z "$1" ]; then
        echo "md-links-verify: FAIL --root 缺少目录参数" >&2
        exit 1
      fi
      TARGET_ROOT="$1"
      shift ;;
    *)
      printf 'md-links-verify: FAIL 未知参数：%s（--help 看用法）\n' "$1" >&2
      exit 1 ;;
  esac
done

if [ ! -d "$TARGET_ROOT" ]; then
  printf 'md-links-verify: FAIL 目标目录不存在：%s\n' "$TARGET_ROOT" >&2
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "md-links-verify: FAIL 缺少 python3（fail-closed）" >&2
  exit 1
fi

python3 - "$TARGET_ROOT" << 'PY'
import os, re, sys

root = os.path.abspath(sys.argv[1])
SKIP_PREFIXES = (
    ".git/",
    ".agents/notes/archived/",
    "backlog/legacy/",
    "revisions/",
    ".scratch/",
)

checked_files = 0
checked_links = 0
broken = []

for dirpath, dirnames, filenames in os.walk(root):
    rel_dir = os.path.relpath(dirpath, root).replace("\\", "/")
    if rel_dir == ".":
        rel_dir = ""
    # prune .git and .scratch early
    dirnames[:] = [
        d for d in sorted(dirnames)
        if d not in (".git", ".scratch", "node_modules")
    ]
    for fn in sorted(filenames):
        if not fn.endswith(".md"):
            continue
        rel_path = f"{rel_dir}/{fn}" if rel_dir else fn
        if any(rel_path.startswith(p) for p in SKIP_PREFIXES):
            continue
        checked_files += 1
        full_path = os.path.join(dirpath, fn)
        with open(full_path, "r", encoding="utf-8", errors="replace") as fh:
            raw = fh.read()
        # Strip fenced code blocks (``` or ~~~) and inline code (`...`)
        clean = re.sub(r"```[\s\S]*?```", "", raw)
        clean = re.sub(r"~~~[\s\S]*?~~~", "", clean)
        clean = re.sub(r"`[^`\n]+`", "", clean)
        for m in re.finditer(r"!?\[[^\]]*\]\(([^)]+)\)", clean):
            href = m.group(1).strip()
            if not href:
                continue
            if href.startswith("<") and href.endswith(">"):
                href = href[1:-1].strip()
            href = href.split()[0]
            if href.startswith(("http://", "https://", "mailto:", "tel:", "#")):
                continue
            path_part = href.split("#", 1)[0].split("?", 1)[0]
            if not path_part:
                continue
            checked_links += 1
            target = os.path.normpath(os.path.join(dirpath, path_part))
            if not os.path.exists(target):
                broken.append((rel_path, href))

if broken:
    for rel_path, href in broken:
        print(f"md-links-verify: FAIL 断链 {rel_path} -> {href}", file=sys.stderr)
    print(f"md-links-verify: FAIL 共检出 {len(broken)} 处相对路径断链（扫描 {checked_files} 文件 / {checked_links} 条链接）", file=sys.stderr)
    sys.exit(1)

print(f"md-links-verify: PASS（扫描 {checked_files} 个活动 Markdown 文件，{checked_links} 条相对链接，0 断链）")
sys.exit(0)
PY
