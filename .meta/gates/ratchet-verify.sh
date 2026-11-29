#!/usr/bin/env bash
# ============================================================
# ratchet-verify.sh —— 通用技术栈无关「单调收敛基线棘轮」引擎（实例门 / 通用模板）
#
# 用途：将任意静态检查或审计命令的输出转换为「新违例零容忍、存量只减不增、过期反向报红」的机械门禁。
# 用法：
#   bash .meta/gates/ratchet-verify.sh --baseline <tsv> --cmd <shell-cmd> [--prune] [--root <dir>] [--init]
#   -h|--help 打印用法后 exit 0；未知参数一律 exit 1（fail-closed）。
#
# 输入约定（--cmd 的 stdout，每行一条违例键，重复出现自动累加计数）：
#   - 格式 A（直接键值）：<scope><TAB><rule>          （如 src/app.py	E501）
#   - 格式 B（编译器/linter gcc 风格）：<file>:<line>:<col>: ... [<RULE>]
# 基线文件格式（UTF-8 TSV，按 scope, rule 字典序排序）：
#   <scope><TAB><rule><TAB><positive_int_count>
#
# 退出语义：
#   - check（默认）：actual == baseline → exit 0；任一 actual > baseline（新增/恶化）→ exit 1；
#     任一 actual < baseline（存量已消除但未收缩基线）→ exit 1 并提示跑 --prune。
#   - --prune：若存在任何 actual > baseline → 拒绝写入并 exit 1；否则仅删减基线条目并写回，exit 0。
#   - --init：仅当基线文件尚不存在时生成初始基线；文件已存在时拒绝覆盖（fail-closed，exit 1）。
# ============================================================
set -u

ROOT=$(cd "$(dirname "$0")/../.." && pwd) || {
  echo "ratchet-verify: FAIL 无法解析仓库根" >&2
  exit 1
}

TARGET_ROOT="$ROOT"
BASELINE_FILE=""
CMD_STR=""
MODE="check"

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help)
      printf '%s\n' '用法：bash .meta/gates/ratchet-verify.sh --baseline <tsv> --cmd <shell-cmd> [--prune|--init] [--root <dir>]' \
        '通用单调收敛基线棘轮门：新增违例拒绝，消除存量须 --prune 收缩，--init 仅在基线不存在时初始化。'
      exit 0 ;;
    --prune)
      MODE="prune"
      shift ;;
    --init)
      MODE="init"
      shift ;;
    --root)
      shift
      [ "$#" -gt 0 ] && [ -n "$1" ] || { echo "ratchet-verify: FAIL --root 缺少参数" >&2; exit 1; }
      TARGET_ROOT="$1"
      shift ;;
    --baseline)
      shift
      [ "$#" -gt 0 ] && [ -n "$1" ] || { echo "ratchet-verify: FAIL --baseline 缺少参数" >&2; exit 1; }
      BASELINE_FILE="$1"
      shift ;;
    --cmd)
      shift
      [ "$#" -gt 0 ] && [ -n "$1" ] || { echo "ratchet-verify: FAIL --cmd 缺少参数" >&2; exit 1; }
      CMD_STR="$1"
      shift ;;
    *)
      printf 'ratchet-verify: FAIL 未知参数：%s（--help 看用法）\n' "$1" >&2
      exit 1 ;;
  esac
done

if [ -z "$BASELINE_FILE" ] || [ -z "$CMD_STR" ]; then
  echo "ratchet-verify: FAIL 必须同时指定 --baseline 与 --cmd（--help 看用法）" >&2
  exit 1
fi
if [ ! -d "$TARGET_ROOT" ]; then
  printf 'ratchet-verify: FAIL 目标目录不存在：%s\n' "$TARGET_ROOT" >&2
  exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then
  echo "ratchet-verify: FAIL 缺少 python3（fail-closed）" >&2
  exit 1
fi

python3 - "$TARGET_ROOT" "$BASELINE_FILE" "$CMD_STR" "$MODE" << 'PY'
import os, re, subprocess, sys
from collections import Counter

root = os.path.abspath(sys.argv[1])
baseline_path = sys.argv[2]
if not os.path.isabs(baseline_path):
    baseline_path = os.path.join(root, baseline_path)
cmd_str = sys.argv[3]
mode = sys.argv[4]

if mode == "init":
    if os.path.exists(baseline_path):
        print(f"ratchet-verify: FAIL --init 拒绝覆盖既有基线：{baseline_path}（收缩请用 --prune）", file=sys.stderr)
        sys.exit(1)
else:
    if not os.path.isfile(baseline_path):
        print(f"ratchet-verify: FAIL 基线文件不存在：{baseline_path}（首次建立请用 --init）", file=sys.stderr)
        sys.exit(1)

proc = subprocess.run(["bash", "-c", cmd_str], cwd=root, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
# Linter tools conventionally exit 0 (clean) or 1 (findings); exit >= 2 or 127 indicates execution failure.
if proc.returncode not in (0, 1):
    print(f"ratchet-verify: FAIL 检查命令异常退出 rc={proc.returncode}: {proc.stderr.strip()}", file=sys.stderr)
    sys.exit(1)

actual = Counter()
for raw in proc.stdout.splitlines():
    line = raw.strip()
    if not line:
        continue
    if "\t" in line:
        parts = line.split("\t")
        if len(parts) >= 2 and parts[0].strip() and parts[1].strip():
            scope = parts[0].strip().replace("\\", "/")
            if scope.startswith("./"):
                scope = scope[2:]
            actual[(scope, parts[1].strip())] += 1
            continue
    m = re.match(r'^([^:]+):\d+(?::\d+)?:\s+.*\[([A-Za-z0-9_.-]+)\]\s*$', line)
    if m:
        scope = m.group(1).strip().replace("\\", "/")
        if scope.startswith("./"):
            scope = scope[2:]
        actual[(scope, m.group(2))] += 1

if mode == "init":
    os.makedirs(os.path.dirname(baseline_path), exist_ok=True)
    out_lines = [
        "# ratchet baseline (scope<TAB>rule<TAB>count; shrink-only via --prune)",
    ]
    for (scope, rule) in sorted(actual.keys()):
        out_lines.append(f"{scope}\t{rule}\t{actual[(scope, rule)]}")
    with open(baseline_path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(out_lines) + "\n")
    print(f"ratchet-verify: INIT（写入初始基线 {sum(actual.values())} 条 / {len(actual)} 组）")
    sys.exit(0)

baseline = {}
header_lines = []
with open(baseline_path, "r", encoding="utf-8") as fh:
    for lineno, raw in enumerate(fh, 1):
        line = raw.rstrip("\r\n")
        if not line or line.startswith("#"):
            if not baseline:
                header_lines.append(line)
            continue
        parts = line.split("\t")
        if len(parts) != 3 or not parts[2].isdigit() or int(parts[2]) <= 0:
            print(f"ratchet-verify: FAIL 基线格式非法（第 {lineno} 行）：{line}", file=sys.stderr)
            sys.exit(1)
        key = (parts[0], parts[1])
        if key in baseline:
            print(f"ratchet-verify: FAIL 基线存在重复条目：{parts[0]} {parts[1]}", file=sys.stderr)
            sys.exit(1)
        baseline[key] = int(parts[2])

regressions = []
stale = []
for key in sorted(set(baseline.keys()) | set(actual.keys())):
    b = baseline.get(key, 0)
    a = actual.get(key, 0)
    if a > b:
        regressions.append((key[0], key[1], b, a))
    elif a < b:
        stale.append((key[0], key[1], b, a))

if regressions:
    for scope, rule, b, a in regressions:
        print(f"ratchet-verify: FAIL 新增或恶化违例 {scope} [{rule}]：基线 {b} → 实测 {a}", file=sys.stderr)
    sys.exit(1)

if mode == "prune":
    out_lines = list(header_lines) if header_lines else ["# ratchet baseline (scope<TAB>rule<TAB>count; shrink-only via --prune)"]
    for (scope, rule) in sorted(actual.keys()):
        out_lines.append(f"{scope}\t{rule}\t{actual[(scope, rule)]}")
    with open(baseline_path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(out_lines) + "\n")
    print(f"ratchet-verify: PRUNED（收缩 {len(stale)} 项，当前基线总计 {sum(actual.values())} 条）")
    sys.exit(0)

if stale:
    for scope, rule, b, a in stale:
        print(f"ratchet-verify: FAIL 基线过期 {scope} [{rule}]：基线 {b} → 实测 {a}（请运行 --prune 收缩基线）", file=sys.stderr)
    sys.exit(1)

print(f"ratchet-verify: PASS（基线 {sum(actual.values())} 条精确匹配，0 新增违例）")
sys.exit(0)
PY
