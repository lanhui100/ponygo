# Agent Note: Wave C2 —— 拆分 ponygo 为模块化源码平面 src/*.sh 并建立生成物漂移门

Status: implemented

## Problem

仓库根目录的 `ponygo` 单文件已膨胀至 11,688 行（~477 KB），把「源码平面（人/AI 编辑、评审、测试）」与「交付平面（终端用户零依赖单文件下载 + `ponygo.sha256` 校验）」混为一体，直接违背 `docs/methodology.md` §6.2「源码平面与产物平面永不混合」的原则，推高了评审难度与维护税。

## Decision

保留根目录 `ponygo` 单文件零依赖分发形态不变，但将源码拆分为 `src/[0-9][0-9]-*.sh` 10 个按职责边界划分的模块文件，并配齐确定性拼装脚本与逐字节漂移门：

- **10 模块源码平面（`src/`）**：按顶层功能与命令边界无损切分为 `00-core-utils.sh`、`01-skeleton-templates.sh`、`02-projection-hygiene.sh`、`03-ladder-verify.sh`、`04-gate-assets.sh`、`05-gate-wiring.sh`、`06-cmd-init-and-json.sh`、`07-skills-and-audit.sh`、`08-status-upgrade-retire.sh`、`09-observe-and-main.sh`，并附 `src/README.md` 地图说明。
- **确定性拼装与逐字节漂移门（`scripts/build-ponygo.sh` + `scripts/build-ponygo.spec.sh`）**：按 `LC_ALL=C` 确定性顺序拼装 `src/[0-9][0-9]-*.sh` 生成 `ponygo`；`--check` 做逐字节 `cmp -s` 校验，任何手改 `ponygo` 或修改 `src/*.sh` 后未重编均立即 `exit 1`；负样本 spec 覆盖 P1–P2 与 N1–N3（`##SPEC asserts=6 rejects=3`）。
- **零行为变更保证**：本次拆分生成的 `ponygo` 与拆分前 `sha256sum` 逐字节完全一致，零回归风险、零 `ponygo upgrade --check` 漂移、零 `shellcheck.baseline.tsv` 漂移。
- **CI 接线**：在 `.github/workflows/ci.yml` 的 `governance` job 接入 `bash scripts/build-ponygo.sh --check` 与 `bash scripts/build-ponygo.spec.sh` 两个独立 step，并登记至 `.meta/gates/INSTANCE-GATES.md`。

## Alternatives considered

- **直接删掉根目录 `ponygo`、改由 GitHub Release 构建上传**：否决——会破坏既有 `git clone` 直接执行 `./ponygo` 的开发与测试入口，也会破坏 `tests/run.sh` 和 `release.yml` 现有校验和链。
- **拆分的同时顺手重构内部函数或清理 17 条历史 `shellcheck` 告警**：否决——结构拆分与行为/告警修改解耦，保证本 PR 达到逐字节 `sha256sum` 零 diff 等价，后续修改各模块时再借助 `shellcheck-ratchet --prune` 逐步清债。

## Consequences

- `ponygo` 源码平面与交付平面彻底分离，后续维护与 Code Review 只需聚焦对应百行/千行模块，同时终端用户仍享受零依赖单文件与 `ponygo.sha256` 校验。
- CI `governance` job 强制看守 `src/*.sh` 与 `ponygo` 逐字节一致，杜绝双份漂移。
