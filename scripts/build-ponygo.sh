#!/usr/bin/env bash
# ============================================================
# build-ponygo.sh —— ponygo 源码平面（src/*.sh）拼装与产物平面（ponygo）漂移门
#
# 用法：
#   bash scripts/build-ponygo.sh            从 src/[0-9][0-9]-*.sh 确定性拼装生成根目录 ponygo
#   bash scripts/build-ponygo.sh --check    逐字节校验 ponygo 与 src/*.sh 拼装产物一致（漂移门）
#   --root <dir>                            指定仓库根（供负样本 spec 隔离测试）
#   -h|--help                               打印用法后 exit 0；未知参数一律 exit 1（fail-closed）
# ============================================================
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd) || {
  echo "build-ponygo: FAIL 无法解析仓库根" >&2
  exit 1
}

TARGET_ROOT="$ROOT"
MODE="build"

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help)
      printf '%s\n' '用法：bash scripts/build-ponygo.sh [--check] [--root <dir>]' \
        '从 src/[0-9][0-9]-*.sh 确定性拼装单文件交付物 ponygo；--check 做逐字节防漂移校验。'
      exit 0 ;;
    --check)
      MODE="check"
      shift ;;
    --root)
      shift
      [ "$#" -gt 0 ] && [ -n "$1" ] || { echo "build-ponygo: FAIL --root 缺少参数" >&2; exit 1; }
      TARGET_ROOT="$1"
      shift ;;
    *)
      printf 'build-ponygo: FAIL 未知参数：%s（--help 看用法）\n' "$1" >&2
      exit 1 ;;
  esac
done

SRC_DIR="$TARGET_ROOT/src"
OUT_FILE="$TARGET_ROOT/ponygo"

if [ ! -d "$SRC_DIR" ]; then
  printf 'build-ponygo: FAIL 源码目录不存在：%s\n' "$SRC_DIR" >&2
  exit 1
fi

shopt -s nullglob
PARTS=("$SRC_DIR"/[0-9][0-9]-*.sh)
shopt -u nullglob

if [ "${#PARTS[@]}" -eq 0 ]; then
  printf 'build-ponygo: FAIL 未在 %s 找到 [0-9][0-9]-*.sh 模块文件（fail-closed）\n' "$SRC_DIR" >&2
  exit 1
fi

# 按 LC_ALL=C 确定性排序，避免不同 locale 下拼装顺序差异
mapfile -t SORTED_PARTS < <(printf '%s\n' "${PARTS[@]}" | LC_ALL=C sort)

TMP_OUT=$(mktemp)
trap 'rm -f "$TMP_OUT"' EXIT

cat "${SORTED_PARTS[@]}" > "$TMP_OUT"

if [ "$MODE" = "check" ]; then
  if [ ! -f "$OUT_FILE" ]; then
    printf 'build-ponygo: FAIL 交付产物缺失：%s（请先运行 bash scripts/build-ponygo.sh）\n' "$OUT_FILE" >&2
    exit 1
  fi
  if ! cmp -s "$TMP_OUT" "$OUT_FILE"; then
    echo "build-ponygo: FAIL 产物漂移——ponygo 与 src/*.sh 拼装结果不一致（禁止手改 ponygo；改 src/*.sh 后请运行 bash scripts/build-ponygo.sh）" >&2
    exit 1
  fi
  echo "build-ponygo: PASS（${#SORTED_PARTS[@]} 个模块与 ponygo 交付产物逐字节一致）"
  exit 0
fi

mv "$TMP_OUT" "$OUT_FILE"
chmod +x "$OUT_FILE"
echo "build-ponygo: BUILT（已由 ${#SORTED_PARTS[@]} 个模块确定性拼装生成 ponygo）"
exit 0
