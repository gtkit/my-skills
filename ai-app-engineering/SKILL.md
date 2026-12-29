---
name: ai-app-engineering
description: 开发或审查 AI 应用（LLM 调用、多模型容错、Structured Outputs、Tool Calling/Agent Loop、SSE 流式与上下文预算）时使用；指令保密另见 ai-instruction-privacy。
---

# AI 应用工程（LLM 编排、结构化输出与流式）

面向生产与桌面端 AI 应用的正向工程约束。涉及**内部提示词保密、脱敏预览、外发授权与回显防护**时，必须同时遵守 `ai-instruction-privacy`；涉及评测回归时联动 `ai-evals-and-regression`；涉及本地文档检索时联动 `local-rag-and-doc-pipeline`。

## 六条不可妥协红线

1. **禁止裸接单一厂商 SDK 泄漏到业务层**
   - 业务用例依赖统一的 `ModelClient` 窄接口（`Complete` / `Stream` / `Embed`），各厂商差异（OpenAI / Anthropic / Gemini / 本地 Ollama）收敛在适配器层。
   - 切换或新增模型 Provider 不得修改上层业务状态机与 UI 组件。

2. **强制明确超时、取消与重试边界**
   - 每次调用绑定可取消 `ctx` / `AbortSignal`；**仅对幂等读类或明确可重试的瞬态错误（429 / 502 / 503 / 504 / 网络重置）做带退避 + 抖动的有限重试**。
   - 已开始吐出正文 token 的流式请求，**严禁透明重试拼接**（会导致语义重复或扣费翻倍）；用户取消必须立即中断上游连接并标注“已停止”。

3. **Structured Outputs 必须“Schema 约束 + 运行时校验 + 有限修复”**
   - 模型宣称返回 JSON ≠ 合法结构。每次解析必须经严格 Schema 校验（如 Zod / JSON Schema）；失败时最多执行 1 次带校验错误摘要的修复重试，仍失败则走确定性降级或明确报错，禁止把裸文本硬塞进业务表。

4. **Tool Calling / Agent Loop 必须有硬上限与人机确认边界**
   - 每个 Agent 循环显式配置 `maxSteps`、`maxTotalTokens`、`maxWallTime` 与单工具超时；检测连续重复工具调用（相同参数哈希）立即熔断。
   - 涉及**外部写入、发送邮件/消息、删除文件、花钱或修改系统配置**的工具，必须在执行前走确定性权限校验与用户确认，不能仅靠系统提示词“约束”模型自觉。

5. **上下文窗口预算显式管理**
   - 发送前按模型上下文上限预留输出空间（Output Reserve）与安全余量（10%–15%），优先保留：系统约束 → 当前任务与用户最新指令 → 检索/工具证据 → 最近 N 轮对话。
   - 历史超限时按摘要压缩或滑窗裁剪，禁止静默截断用户关键问题或系统指令。

6. **可观测与成本可控（不泄漏隐私）**
   - 每次请求记录 `requestId`、model、provider、延迟（TTFT / 总耗时）、`prompt_tokens` / `completion_tokens`、结束原因（`stop` / `length` / `tool_calls` / `canceled`）与错误码。
   - 默认不将用户隐私正文或完整系统提示词写入普通业务日志；计费与限流按项目预算拦截。

## 按需查阅参考手册

| 当前任务 / 关注点 | 查阅手册 |
| :--- | :--- |
| 多 Provider 抽象、超时/重试/降级、SSE 流式帧规范、TTFT 与取消、上下文预算裁剪 | [references/provider-and-streaming.md](references/provider-and-streaming.md) |
| Structured Outputs 校验与修复、Tool Calling 契约、Agent Loop 熔断、不可信输出防护 | [references/structured-output-and-tools.md](references/structured-output-and-tools.md) |

## 交付验收清单

- [ ] 业务层未直接绑定单一模型厂商 SDK 请求/响应结构体。
- [ ] 首字前失败、流式中断、429 限流、超长输出（`finish_reason: length`）、用户主动取消均有确定行为与回归用例。
- [ ] 结构化输出在非法 JSON、缺字段、多出危险字段与类型错误时均被校验层拦下。
- [ ] Agent Loop 设有步数、时间、Token 与重复调用熔断；高风险工具执行前有非提示词层的确定性授权检查。
- [ ] 已与 `ai-instruction-privacy` 对齐：预览/日志/导出/错误不泄漏内部提示词。
