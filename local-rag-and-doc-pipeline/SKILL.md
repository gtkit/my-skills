---
name: local-rag-and-doc-pipeline
description: 设计或审查本地知识库、文档解析切片（Word/Excel/PPT/PDF/OCR）、SQLite FTS5/向量混合检索、Rerank、引用溯源与增量索引时使用。
---

# 本地 RAG 与文档解析管线

适用于桌面端本地知识库与办公文档问答（如 Ai-DocMind、Ai-Office）的解析、切片、索引、混合检索与引用溯源设计。SQLite 连接池与 WAL 并发见 `wails3-react-desktop`；评测与回归门禁见 `ai-evals-and-regression`；LLM 编排见 `ai-app-engineering`。

## 五条核心红线

1. **禁止粗暴定长截断，必须结构感知切片**
   - 解析阶段保留文档元数据：`docId`、`filePath`、`contentHash`、`headingPath`（章节面包屑）、`pageNo`/`slideNo`/`sheetName`、`blockType`（正文/表格/代码/OCR）。
   - 切片优先按标题层级与自然段落边界切分；**表格、代码块与短列表尽量保持完整**（超大表格按行组切分并重复表头），严禁把一句完整规则从中间硬劈开。

2. **默认采用“FTS5 关键词 + 向量语义”混合检索，而非纯向量**
   - 中文产品编号、专有名词、报错码、合同条款号等精确匹配在纯向量下召回极差；本地桌面端优先用 **SQLite FTS5（BM25，配中文分词策略）+ 向量相似度 + RRF（倒数排名融合）**，按需叠加轻量 Rerank。

3. **每个切片与回答结论必须可追溯到原文定位**
   - 切片入库绑定稳定定位符（`docId` + 页码/页签/段落偏移 + 原文摘要）。
   - 回答引用必须校验所引用的 `chunkId` 真实存在于本轮召回集合中；**严禁让模型凭空编造页码或文档名**。

4. **低置信拒答优于流畅胡编**
   - 检索结果为空或最高相关分低于校准阈值时，明确返回“未在当前知识库找到足够依据”及建议动作（放宽筛选/补充文档），禁止放行模型自由发挥凑答案。

5. **重计算在事务外，索引更新必须幂等且支持增量**
   - 以 `contentHash`（如 SHA-256）+ `parserVersion` + `embeddingModelVersion` 判断是否需要重解析/重嵌入；仅变更或删除的文档更新索引，切换 Embedding 模型时显式触发全量重建或双版本隔离（禁止混用不同维度/不同模型的向量）。
   - 解析、OCR、Embedding HTTP 请求一律在 SQLite 事务外执行；单篇文档删除/替换须同步清理主表、FTS5 与向量表，防止出现“幽灵引用”。

## 按需查阅参考手册

| 当前任务 / 关注点 | 查阅手册 |
| :--- | :--- |
| 多格式解析（Word/Excel/PPT/PDF/OCR）、结构感知切片、增量哈希同步、失败重试 | [references/parsing-and-chunking.md](references/parsing-and-chunking.md) |
| 中文 FTS5 + 向量混合检索、RRF 融合、Rerank、引用对齐与防幻觉拒答 | [references/hybrid-retrieval-and-citations.md](references/hybrid-retrieval-and-citations.md) |

## 交付验收清单

- [ ] 修改文档某一段后重索引：旧切片与旧 FTS/向量记录已彻底清理，无重复/幽灵命中。
- [ ] 删除文档后检索不再返回该文档片段。
- [ ] 精确编号/术语查询（如 `EQ-2048`）与语义改写查询均能命中预期 Top-K 片段。
- [ ] 表格/PPT 页面/PDF 多页内容引用能跳回正确文档与页码；超范围提问能触发低置信拒答。
- [ ] 换用不同 Embedding 模型时拒绝混算余弦相似度并提示重建索引。
