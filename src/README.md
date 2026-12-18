# src/ —— ponygo CLI 模块化源码平面

> 遵循 `docs/methodology.md` §4.5（生成物漂移门）与 §6.2（源码平面与产物平面永不混合）：
> **所有对 `ponygo` CLI 的修改一律在 `src/[0-9][0-9]-*.sh` 进行**，然后运行 `bash scripts/build-ponygo.sh` 确定性拼装生成仓库根单文件交付物 `ponygo`。
> 禁止直接手工编辑根目录 `ponygo`——CI `governance` job 通过 `bash scripts/build-ponygo.sh --check` 做逐字节防漂移校验。

## 模块划分

| 模块文件 | 职责 |
|---|---|
| `00-core-utils.sh` | 头部声明、常量、`observe` 映射数据块与通用辅助函数 |
| `01-skeleton-templates.sh` | `write_skeleton()` 骨架与可选技能库内嵌模板 |
| `02-projection-hygiene.sh` | `do_sync()` 投影同步、治理卫生 WARN、门禁分层报告与 `meta.yaml` 校验 |
| `03-ladder-verify.sh` | 2.6 投影新鲜度、`verify_ladder()` 级自洽验证与 `run_gate_specs()` |
| `04-gate-assets.sh` | 门禁资产模板写入（`write_gate_assets` / `write_gate_hook` / `write_ci_adapter`） |
| `05-gate-wiring.sh` | 钩子接线（`ensure_gate_wiring`）、原子写与替代治理形态适配任务书 |
| `06-cmd-init-and-json.sh` | `cmd_init()` 与 `--json` 机读面序列化辅助 |
| `07-skills-and-audit.sh` | 技能三层归属求值与 `cmd_audit()` |
| `08-status-upgrade-retire.sh` | 骨架漂移、seed 溯源、`cmd_status()`、`cmd_upgrade*()`、`cmd_retire()` |
| `08-ui-dimension.sh` | `ui` 治理维度子命令（`status`/`init`/`audit`/`upgrade`/`retire`）、技能路径发现、受控投影与 `2>3>1>0` 退出码聚合 |
| `09-observe-and-main.sh` | `observe` 治理维度子命令、帮助文案与 CLI 主入口 |
