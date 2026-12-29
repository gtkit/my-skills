---
name: mcp-and-agent-integration
description: 开发、接入或审查 MCP Server/Client（stdio/Streamable HTTP、工具 Schema、权限最小化、子进程生命周期与不可信输出隔离）时使用。
---

# MCP Server / Client 与 Agent 集成规范

适用于自研 MCP Server、桌面端/应用内嵌 MCP Client（如连接本地办公/文档/系统工具）的开发、联调与安全审查。LLM 编排与 Agent Loop 熔断见 `ai-app-engineering`；内部指令保密与外发确认见 `ai-instruction-privacy`。

## 五条不可妥协红线

1. **stdio 传输严禁污染 `stdout`**
   - `stdio` 模式下 `stdout` 是 JSON-RPC 唯一协议通道。**任何日志、`fmt.Println`、`console.log`、banner 或警告一律写入 `stderr` 或文件日志**；否则首条普通输出就会把宿主连接打断。

2. **工具接口面向“模型意图 + 最小集合”，严禁裸透传底层 API**
   - 每个 Tool 职责单一、名称动词清晰、参数扁平且带严格 JSON Schema；**不要把整套 80 个 CRUD 接口全量注册成 MCP 工具**（会严重劣化选工具准确率并撑爆上下文）。
   - 结果必须有界（分页/条数/字节上限 + `truncated` 标记），大文件返回摘要或引用句柄，禁止一次性倒回几 MB 原始文本。

3. **Client 端按能力最小授权，危险操作必须人工确认**
   - 默认把第三方/外部 MCP Server 视为**半可信边界**。连接前展示其来源、命令/URL 与所需权限范围。
   - **区分只读与有副作用工具**：写入、删除、执行命令、联网外发或发送消息的工具，必须由客户端在调用前执行确定性授权检查与用户确认（不得轻信工具自身的 `readOnlyHint` 声明）。

4. **严防 Tool Poisoning 与不可信返回内容注入**
   - 工具 `description`、参数说明、Resource 内容和工具返回文本均可能夹带恶意提示词注入。展示给模型时与系统指令隔离，并在进入 UI/日志/写盘前校验格式与目标路径（配合 `ai-instruction-privacy`）。
   - **严禁将工具参数直接拼进 shell 命令或无校验文件系统路径**。

5. **严格管理传输超时与本地子进程生命周期**
   - Streamable HTTP 必须支持显式鉴权（避免未鉴权 `localhost` 服务被恶意网页借 DNS rebinding/CSRF 调用，校验 `Origin` / `Host` 与 Bearer token）、请求超时与取消。
   - 本地 `stdio` 子进程必须由 Client 独占托管：支持健康检查、超时强杀与进程退出时回收进程树（Windows 用 Job Object / Mac 用进程组），避免应用关闭后残留僵尸 MCP 进程。

## 按需查阅参考手册

| 当前任务 / 关注点 | 查阅手册 |
| :--- | :--- |
| Server 端 stdio/Streamable HTTP 传输、Tool/Resource/Prompt Schema、结构化错误与幂等 | [references/server-and-tools.md](references/server-and-tools.md) |
| Client 端托管生命周期、最小授权确认、Origin 校验与防 Tool Poisoning | [references/client-and-security.md](references/client-and-security.md) |

## 交付验收清单

- [ ] `stdio` Server 在启动、正常调用、报错、并发退出全程，`stdout` 仅包含合法 JSON-RPC 帧。
- [ ] 所有工具均有严格 Schema、参数入口二次校验、输出体积上限与清晰的 `isError: true` 可恢复错误文案。
- [ ] Streamable HTTP 服务拒绝未授权请求与非法 `Origin`；未绑定无鉴权 `0.0.0.0`。
- [ ] 宿主退出、取消调用或子进程异常崩溃时，子进程被干净回收且不影响主应用其他模块。
- [ ] 高风险写/删/外发工具在未经用户确认时调用次数为 0；恶意 Tool description/返回文本未触发越权动作。
