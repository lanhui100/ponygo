# Agent Note: Wave C1 —— 沉淀通用技术栈无关「单调收敛基线棘轮」引擎 ratchet-verify

Status: implemented

## Problem

Wave B2（PR #8）落地了面向 Shell 的 `shellcheck-ratchet.sh`，但在 `ponygo` 面向多语言存量项目推广 L1/L2 治理时，仍缺少一个**技术栈无关、可直接复用**的通用单调收敛基线引擎——存量老仓在接入 `eslint`、`ruff`、`golangci-lint`、`mypy`、`grep` 等任意静态检查器时，若每次都要重写基线解析、`--init`、`--prune` 拒写与过期报红逻辑，会制造重复维护税。

## Decision

新增通用单调收敛基线棘轮引擎 `.meta/gates/ratchet-verify.sh` 及其负样本自检 `.meta/gates/ratchet-verify.spec.sh`：

- **通用接口**：通过 `--baseline <tsv> --cmd <shell-cmd>` 接入任意检查命令，原生解析双格式输出（`<scope><TAB><rule>` 与编译器/linter 通用 `<file>:<line>:<col>: ... [<RULE>]`）。
- **严格单调不变量**：`check` 模式下新增或恶化违例（`actual > baseline`）立即 `exit 1`，存量消除未收缩（`actual < baseline`）同样 `exit 1` 提示 `--prune`；`--prune` 仅删减基线，存在任何新增违例时拒绝写入且保持原文件零改动；`--init` 仅在基线不存在时初始化，拒绝覆盖既有基线；检查命令异常退出（`rc` 非 `0`/`1`）或未知参数一律 fail-closed。
- **登记与自检接线**：在 `.meta/gates/INSTANCE-GATES.md` 登记，并在 `.github/workflows/ci.yml` 的 `governance` job 接入 `bash .meta/gates/ratchet-verify.spec.sh`（同时通过 `shellcheck-ratchet.sh` 零新增告警验证）。

## Alternatives considered

- **直接用 `ratchet-verify.sh` 替换并删除 `shellcheck-ratchet.sh`**：否决——`shellcheck-ratchet.sh` 带有 `ponygo` 本仓默认文件列表与 `PONYGO_SHELLCHECK_BIN` 语义，保留二者各自聚焦（专用实例门 + 通用引擎模板）改动面更小、零回退风险。
- **把 `ratchet-verify.sh` 直接塞进 `ponygo` 骨架 A1–A9**：否决——先以本仓实例门/模板形态经过 CI 验证与负样本打磨，确认接口稳定后再评估是否升格进 `UPGRADE_UNIVERSE`。

## Consequences

- 任意语言仓库均可一行复用 `bash .meta/gates/ratchet-verify.sh --baseline ... --cmd ...` 实现「新账零容忍、旧账只减不增」。
- 负样本 spec 覆盖 P1–P2 与 N1–N5（`##SPEC asserts=8 rejects=6`），纳入 CI `governance` job 持续看守。
