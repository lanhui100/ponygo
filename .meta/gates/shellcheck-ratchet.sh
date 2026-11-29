#!/usr/bin/env bash
# ============================================================
# 门禁：shellcheck-ratchet.sh —— Shell 静态检查单调收敛基线门（实例门）
#
# 用法：bash .meta/gates/shellcheck-ratchet.sh [--prune] [--root <dir>] [--baseline <file>] [--files <f1,f2,...>]
#       -h|--help 打印用法后 exit 0；未知参数一律 exit 1（fail-closed）。
# 机制（单调收敛棘轮 Ratchet）：
#   1) 对目标 Shell 脚本运行 `shellcheck -S warning -f gcc`；
#   2) 与基线（file<TAB>SCcode<TAB>count）逐项比对：
#      - 新增告警或计数上升（actual > baseline）→ 立即 FAIL（exit 1）；
#      - 告警减少或已清零（actual < baseline）→ 默认模式下 FAIL（exit 1）提示跑 --prune 收缩基线；
#   3) --prune 模式：若存在任何 actual > baseline 则拒绝写入（exit 1）；否则仅删减基线条目并写回。
# 环境变量：PONYGO_SHELLCHECK_BIN（可选，默认 shellcheck）。
# ============================================================
set -u

ROOT=$(cd "$(dirname "$0")/../.." && pwd) || {
  echo "shellcheck-ratchet: FAIL 无法解析仓库根" >&2
  exit 1
}

TARGET_ROOT="$ROOT"
BASELINE_FILE=""
FILES_CSV=""
MODE="check"

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help)
      printf '%s\n' '用法：bash .meta/gates/shellcheck-ratchet.sh [--prune] [--root <dir>] [--baseline <file>] [--files <csv>]' \
        '单调收敛 shellcheck 静态检查基线门：新增告警拒绝，消除存量告警须 --prune 收缩基线。'
      exit 0 ;;
    --prune)
      MODE="prune"
      shift ;;
    --root)
      shift
      [ "$#" -gt 0 ] && [ -n "$1" ] || { echo "shellcheck-ratchet: FAIL --root 缺少参数" >&2; exit 1; }
      TARGET_ROOT="$1"
      shift ;;
    --baseline)
      shift
      [ "$#" -gt 0 ] && [ -n "$1" ] || { echo "shellcheck-ratchet: FAIL --baseline 缺少参数" >&2; exit 1; }
      BASELINE_FILE="$1"
      shift ;;
    --files)
      shift
      [ "$#" -gt 0 ] && [ -n "$1" ] || { echo "shellcheck-ratchet: FAIL --files 缺少参数" >&2; exit 1; }
      FILES_CSV="$1"
      shift ;;
    *)
      printf 'shellcheck-ratchet: FAIL 未知参数：%s（--help 看用法）\n' "$1" >&2
      exit 1 ;;
  esac
done

[ -n "$BASELINE_FILE" ] || BASELINE_FILE="$TARGET_ROOT/.meta/gates/shellcheck.baseline.tsv"

if [ ! -d "$TARGET_ROOT" ]; then
  printf 'shellcheck-ratchet: FAIL 目标目录不存在：%s\n' "$TARGET_ROOT" >&2
  exit 1
fi
if [ ! -f "$BASELINE_FILE" ]; then
  printf 'shellcheck-ratchet: FAIL 基线文件不存在：%s\n' "$BASELINE_FILE" >&2
  exit 1
fi

SC_BIN="${PONYGO_SHELLCHECK_BIN:-shellcheck}"
if ! command -v "$SC_BIN" >/dev/null 2>&1 && [ ! -x "$SC_BIN" ]; then
  printf 'shellcheck-ratchet: FAIL 未找到 shellcheck 可执行文件：%s（fail-closed）\n' "$SC_BIN" >&2
  exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then
  echo "shellcheck-ratchet: FAIL 缺少 python3（fail-closed）" >&2
  exit 1
fi

python3 - "$TARGET_ROOT" "$BASELINE_FILE" "$SC_BIN" "$MODE" "$FILES_CSV" << 'PY'
import glob, os, re, subprocess, sys
from collections import Counter

root = os.path.abspath(sys.argv[1])
baseline_path = os.path.abspath(sys.argv[2])
sc_bin = sys.argv[3]
mode = sys.argv[4]
files_csv = sys.argv[5]

if files_csv:
    rel_files = [x.strip() for x in files_csv.split(",") if x.strip()]
else:
    rel_files = []
    for fixed in ("ponygo", "install.sh", ".agents/skills/write-adr/verify-note.sh"):
        if os.path.isfile(os.path.join(root, fixed)):
            rel_files.append(fixed)
    for g in sorted(glob.glob(os.path.join(root, ".meta", "gates", "*.sh"))):
        rel_files.append(os.path.relpath(g, root).replace("\\", "/"))

if not rel_files:
    print("shellcheck-ratchet: FAIL 未发现任何目标 Shell 脚本（fail-closed）", file=sys.stderr)
    sys.exit(1)

# Parse baseline TSV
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
            print(f"shellcheck-ratchet: FAIL 基线格式非法（第 {lineno} 行）：{line}", file=sys.stderr)
            sys.exit(1)
        key = (parts[0], parts[1])
        if key in baseline:
            print(f"shellcheck-ratchet: FAIL 基线存在重复条目：{parts[0]} {parts[1]}", file=sys.stderr)
            sys.exit(1)
        baseline[key] = int(parts[2])

# Run shellcheck -S warning -f gcc
cmd = [sc_bin, "-S", "warning", "-f", "gcc"] + rel_files
proc = subprocess.run(cmd, cwd=root, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
if proc.returncode not in (0, 1):
    print(f"shellcheck-ratchet: FAIL shellcheck 异常退出 rc={proc.returncode}: {proc.stderr}", file=sys.stderr)
    sys.exit(1)

actual = Counter()
for line in proc.stdout.splitlines():
    m = re.match(r'^([^:]+):\d+:\d+:\s+(error|warning):\s+.*\[(SC\d+)\]', line.strip())
    if m:
        f_rel = m.group(1).replace("\\", "/")
        if f_rel.startswith("./"):
            f_rel = f_rel[2:]
        actual[(f_rel, m.group(3))] += 1

regressions = []
stale = []
all_keys = sorted(set(baseline.keys()) | set(actual.keys()))
for key in all_keys:
    b = baseline.get(key, 0)
    a = actual.get(key, 0)
    if a > b:
        regressions.append((key[0], key[1], b, a))
    elif a < b:
        stale.append((key[0], key[1], b, a))

if regressions:
    for f, sc, b, a in regressions:
        print(f"shellcheck-ratchet: FAIL 新增或恶化告警 {f} [{sc}]：基线 {b} → 实测 {a}", file=sys.stderr)
    print(f"shellcheck-ratchet: FAIL 检出 {len(regressions)} 项新增/恶化告警（单调基线拒绝恶化）", file=sys.stderr)
    sys.exit(1)

if mode == "prune":
    out_lines = list(header_lines)
    for (f, sc) in sorted(actual.keys()):
        out_lines.append(f"{f}\t{sc}\t{actual[(f, sc)]}")
    with open(baseline_path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(out_lines) + "\n")
    print(f"shellcheck-ratchet: PRUNED（已收缩 {len(stale)} 项存量告警，当前基线总计 {sum(actual.values())} 条）")
    sys.exit(0)

if stale:
    for f, sc, b, a in stale:
        print(f"shellcheck-ratchet: FAIL 基线过期 {f} [{sc}]：基线 {b} → 实测 {a}（请运行 --prune 收缩基线）", file=sys.stderr)
    sys.exit(1)

print(f"shellcheck-ratchet: PASS（扫描 {len(rel_files)} 个 Shell 脚本，存量基线 {sum(actual.values())} 条精确匹配，0 新增告警）")
sys.exit(0)
PY
