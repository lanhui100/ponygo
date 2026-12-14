# Agent Note: sync 投影穿透符号链接，不再把链接换成普通文件

Status: implemented

## Problem

`CLAUDE.md -> AGENTS.md` 是常见实例布局：同一份常载命约在两处可见，且物理上只有一份字节——不需要「两份都别忘改」的纪律。pony-agent 等实例正是这样组织的（`git ls-tree` 显示 `CLAUDE.md` 为 `120000`）。

但 `projection_write()` 的写路径是「写临时文件 + `mv -f` 原子替换」。`mv` 替换的是**目录项**：目标是符号链接时，被换掉的是链接本身，不是链接指向的文件。一次 `ponygo sync` 之后，`CLAUDE.md` 从 `120000` 静默变成 `100644` 的普通副本，AGENTS.md 与 CLAUDE.md 从此各自演化——而命令输出仍打印「已投影 → AGENTS.md / 已投影 → CLAUDE.md」，看上去一切正常。

实证（2026-12-13）：对 pony-agent 跑一次 `sync` 后 `git status` 出现 `T CLAUDE.md`（typechange），内容与 AGENTS.md 相同，链接已消失。当时靠 `git checkout -- CLAUDE.md` 手工恢复，但根因未修，下次 sync 会再次发生。

这不只是「布局被改写」：它把「单一真源」退化成「两份要同时维护的副本」，而 2.6 判据仍会 PASS（两份内容确实一致），缺陷在机器面上不可见。

## Decision

`projection_write()` 在写入前解析目标：目标是符号链接时，穿透到真实文件写，**链接对象保持不变**；解析（新增辅助函数 `projection_resolve_target`）逐跳 `readlink`，相对目标按链接所在目录拼接，超过 40 跳判为链环（与 Linux 内核对 `ELOOP` 的上限同值）——解析失败则不写、非零退出并给出修法，不做「猜一个目标」的兜底。

边界保持不变：无标记区追加、恰一对标记区只换块内正文、结构损坏（缺 END/重复/倒序）拒绝并提示手工清理；`canonical_block` / `projection_body` 等 canonical 实现不动，2.6 校验也不动（它读的是解引用后的内容，符号链接对它是透明的）。`--dry-run` 语义不受影响（sync 本就不落盘以外的写点）。

文档同步：`docs/architecture.md` §3 的写路径描述补「符号链接穿透」。

## Alternatives considered

- **把符号链接也一起替换成普通文件，并在文档里写明「不要用链接」**：否决——把成本推给实例的既有布局，且 pon-agent 这类「一份内容两处可见」的需求不会消失，只是转为人工同步两份文件；与命约「每个事实一个家」直接冲突。
- **检测到符号链接就跳过并 WARN（不写）**：否决——跳过会让「已投影」的输出变成假绿（命约在目标文件里可能已陈旧），而 2.6 判据会因此报漂移却无法由 sync 修复，闭环断掉。
- **用 `cp` 代替 `mv`（保留目录项，内容直接覆盖目标）**：否决——`cp` 非原子，中断会留下半截文件；原子性是既有写路径的既定承诺（并发 init 场景已被 s59 覆盖），不能为链接支持而放弃。
- **解析用 `realpath`/`readlink -f`**：否决——`readlink -f` 是 GNU 扩展，macOS 默认 `readlink` 无 `-f`；框架要在 Linux/macOS/Git Bash 上同行为，只能逐跳自解析。
- **解析失败时退回「写普通文件」**：否决——链环是实例侧的错误状态，静默降级会把「链接布局」这个事实抹掉，且下次 sync 行为不可预测；fail-closed + 明确修法更诚实。

## Consequences

- `CLAUDE.md -> AGENTS.md` 布局下 `ponygo sync` 保持链接（`git status` 不再出现 `T CLAUDE.md`），一份字节两处可见。
- 链环（`a -> b -> a`）由 sync 非零退出拦下，且不会把链接覆盖成普通文件。
- 新增回归断言并入既有场景 `s05_sync_idempotent`（链接保留 / 链接文本不变 / 命约落在目标 / 链环 fail-closed）；Windows Git Bash 无 `ln -s` 权限时自报 SKIP，由 Linux CI 复现。不新开场景是刻意的：`tests/run.sh` 的场景数被 GH6 契约（R1/B7）冻结为字面量锚，为一条断言改动那组锚不划算。
- 适用面限于根 `AGENTS.md` / `CLAUDE.md` 两个投影目标；`upgrade apply` 用的 `write_atomic` 仍按原语义原子替换（宇宙内十七文件不接受符号链接布局，见 A1 的 F9 判据：ADR 必须是普通文件）。
