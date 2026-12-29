# Skills 仓库协作规则

## 目标

本仓库维护可安装的 Agent skills。各 skill 目录中的 `SKILL.md` 是内容源；根目录的 `README.md` 负责目录、组合和边界说明；`catalog.yaml`、`scripts/validate.py`（Windows 兼容 `scripts/validate.ps1`）与 `evals/` 负责元数据和维护校验。

## 修改前

1. 读取根目录 `README.md` 和目标 skill 的 `SKILL.md`。
2. 修改触发条件、授权边界或职责路由时，只读取相关相邻 skill 的名称、description 和路由段，不默认加载全库正文。
3. 先判断变更等级：
   - 文案、格式、链接：结构检查即可。
   - description、frontmatter、流程或路由：结构检查加 `evals/routing.md` 的代表场景。
   - 安全、权限、数据一致性、跨 skill 边界：增加负向场景和人工复核。

## 修改后

1. 运行 `python3 scripts/validate.py --strict --check-sync`（Windows 可运行 `pwsh -File scripts/validate.ps1`）。
2. 触发语义或路由有变化时，按 `evals/routing.md` 记录静态推演；目标平台和工具可用时再做实际运行。平台不可用时明确记录“未验证”，不伪造触发结论。
3. 更新 `catalog.yaml` 中受影响 skill 的状态、分类、平台、`tier`/`profiles` 或引用信息。
4. 只在用户明确要求时运行 `pack`、`sync`、安装、提交、推送或其他外部写入操作。

## 边界

- `skill-optimizer` 只审查 skill 的设计和维护，不自动执行被审查 skill 的业务操作。
- 未经需求、接口契约、测试或运行结果支持的业务规则必须标为假设或未验证，不能写成事实。
- 根级 `AGENTS.md` 只约束维护流程，不复制领域知识、版本速查或动态测试结果。
- 真实运行才能证明触发率、完成率、耗时或上下文用量改善；静态检查和场景推演只能报告其各自证据层级。
- 第三方只读上游技能需在 `catalog.yaml` 显式标记 `third_party: true`，仅豁免 `description` 150 字符限制，不豁免路径与元数据一致性检查。

## 发布门槛

发布前应从指定 commit 生成产物，校验通过，并保留上一个可回滚版本。工作区存在未提交修改、未验证的路由变化或关键引用错误时，不得把产物标记为稳定发布。
