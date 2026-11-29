---
name: pg-pr-description
description: 创建 PR 或在后续变更与评审轮次后同步更新 PR 描述时自动使用；规定 Motivation / Changes / Testing / AI Usage 四段结构、证据收据与 AI 参与度披露规则。
user-invocable: false
---

# pg-pr-description —— 标准化 PR 描述与 AI 使用披露

> 归属：`.meta/skills-library/` 可选模板库；按需执行 `bash .meta/skills-library/install.sh install pg-pr-description` 安装至 `.agents/skills/`。
> 权限声明：`user-invocable: false`（仅由 AI 代理在创建/更新 PR 时自动加载，不占用用户斜杠命令菜单）。

## 何时使用

- 新建 Pull Request 时（包括使用 `gh pr create --body-file` 或 GitHub API 绕过仓库 PR 模板的场景）。
- PR 在评审迭代或 rebase 改动了行为、影响面或验证方式后，同步刷新受影响的段落。

## 固定四段结构（按顺序）

1. **`## Motivation`**：一句话讲清为什么要改、解决什么缺陷或债务（可链接关联 Issue / ADR），不写实现流水账。
2. **`## Changes`**：按文件或模块分组列出实际改动点、契约变化与受影响表面；只描述本 PR 相对 base 分支的净变化。
3. **`## Testing`**：列出实际执行过的命令与可复跑结果（通过数/退出码/负样本覆盖）；未运行的测试诚实标注未跑，严禁把跳过冒充通过。
4. **`## AI Usage`**：明确披露 AI 代理在本次 PR 中的参与范围（如需求调研、代码/门禁编写、测试生成、文档更新）以及人工复核/验收环节，便于评审者校准审查重点。

## 纪律

- **拒绝空话与占位符**：不得残留 `TODO`、`[填写原因]` 或无实跑证据的“已充分测试”。
- **与代码事实一致**：修改代码后若测试命令或改动范围变化，必须在合入前同步更新 PR 描述。
