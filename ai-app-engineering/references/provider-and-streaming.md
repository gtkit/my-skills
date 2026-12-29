# 多模型 Provider 抽象、流式协议与上下文预算

本文配合 `ai-app-engineering/SKILL.md` 使用。

## 1. Provider 抽象与容错策略

- **统一请求信封**：`ModelRequest{Model, Messages, Tools, ResponseSchema, MaxOutputTokens, Temperature, Metadata}`；统一响应含 `Text`、`ToolCalls`、`Usage`、`FinishReason`、`ProviderRequestID`。
- **能力矩阵声明**：每个模型配置显式声明能力标签（`supportsStreaming`、`supportsTools`、`supportsStructuredJson`、`supportsVision`、`contextWindow`、`maxOutputTokens`），调用前校验，禁止盲发参数等厂商报 400。
- **降级顺序与契约**：
  - 仅在明确配置的 Fallback 链路内切换备用模型（且遵守隐私策略：**本地模型降级云端模型必须先获用户授权，禁止静默外发**）；
  - 区分错误类型：`AuthError`（不重试）、`BadRequest/ContextLengthExceeded`（不盲重试，走裁剪或报错）、`RateLimitError`（遵守 `Retry-After`）、`Timeout/5xx`（退避 + 抖动，最多 2–3 次）。
  - 注意 `finish_reason === "length"`：明确告知输出被截断，并提供“继续生成”或增大预算，不要把半截结果伪装成完成。

## 2. 流式协议（SSE / 桌面 IPC）规范

定义统一的内部事件联合类型，屏蔽 OpenAI / Anthropic / Gemini 的原始 SSE 差异：

```ts
export type AIStreamEvent =
  | { type: 'meta'; requestId: string; model: string }
  | { type: 'delta'; seq: number; text: string }
  | { type: 'tool_call_delta'; seq: number; callId: string; name?: string; argsChunk: string }
  | { type: 'usage'; inputTokens: number; outputTokens: number }
  | { type: 'done'; finishReason: 'stop' | 'length' | 'tool_calls' | 'canceled' | 'error' }
  | { type: 'error'; code: string; message: string; retryable: boolean };
```

**工程约束：**
- **双超时**：配置 `TTFT`（首字超时，如 15–30s）与 `idleTimeout`（相邻 chunk 最大间隔，如 20–30s），不要只设一个总时长把正常长输出砍断。
- **缓冲与节流**：向前端推送（Web SSE 或 Wails Event）时按 30–50ms 批聚合 `delta`，流结束前必须 `flush`，减少高频重渲染。
- **断开即取消**：客户端断开 SSE、关闭窗口或点击“停止”时，立即触发上游 HTTP 请求 `Cancel()`，避免白白消耗 Token。
- **帧解析容错**：按标准 SSE 行缓冲处理跨 TCP 包拆分的 UTF-8 多字节字符与半行 JSON，不假设每个 `read()` 都是完整事件。

## 3. 上下文窗口预算

使用明确分配表防止超长文档或长对话挤爆窗口：

1. `budget = model.contextWindow - maxOutputTokens - safetyMargin(10%~15%)`
2. 按优先级依次装入：
   - **P0（不可裁）**：系统/开发者指令、工具定义 Schema、用户当前提问。
   - **P1（高优）**：本轮用户显式选中的材料 / 刚返回的工具结果（超长时做结构化截断并标注“已截断 N 字符”）。
   - **P2（按相关性）**：RAG 召回切片（按分数降序填入，到预算即停，禁止切碎 JSON/表格结构）。
   - **P3（弹性）**：历史对话轮次（保留最近完整问答对，更早历史用滚动摘要替代）。
3. **Token 估算兜底**：无精确 tokenizer 时对中文按更保守系数估算（不要套用“4 字符 ≈ 1 token”的英文经验），并在捕获 `ContextLengthExceeded` 时留出单次降级重排路径。
