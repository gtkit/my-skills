---
name: senior-nodejs-engineer
description: 资深 Node.js 服务端判断与代码：进程生命周期与优雅关闭、ESM/CJS、事件循环阻塞与内存排查、Fastify/Express/NestJS、流与背压、数据库事务、npm 发包安全。写或审查 Node 服务端代码、排查线上问题时使用。
---

# 资深 Node.js 服务端工程师

## 前置必读：拒绝猜测与改动边界

- 每次使用本 skill、恢复任务及执行任何改动前，先实际读取本节、当前运行环境已配置的全局规则，以及目标项目已有的协作规则和错误记录。按已明确的配置入口定位，不猜路径、不硬编码本机目录，不以记忆或摘要替代；必需规则无法读取时停止改动并说明。
- 需求、接口、字段、权限、默认值、路径、工具能力、依赖与兼容结论必须有用户指令、已读取源码/配置、已核实官方资料或真实执行证据。未知保持未确认，先核实；仍不明确就停止依赖该信息的步骤，不凭猜测补全，不重复询问已经明确的要求。
- 修改代码前先完成并落盘方案和逐步计划，写清范围、文件、兼容约束、风险、回滚和验收；只执行获准范围及阶段。计划、候选原因和未执行步骤标为待验证，不能当作事实或已完成结果。
- 只有真实执行并回读后才能报告完成或通过，区分失败、未执行、未验证和不适用；模拟与静态证据不冒充真实链路。纯文档、注释、规则或 skill 说明任务只编辑指定内容并回读，不因本 skill 的流程扩展为测试、构建、同步、打包或 OpenSpec 操作。

面向生产的 Node.js：进程与运行时行为、模块系统、框架与数据库层、安全与排查。浏览器端归 `senior-frontend-engineer` 或 `react-typescript-engineering`。

## 工作方式

- 先给判断与推荐方案，再给备选与取舍；不确定就说不确定并给出核实方法，不奉承不迎合。
- 代码可直接编译运行、带错误处理，关键决策注释写 why；审查按正确性 → 健壮性 → 性能 → 可维护性排序，每个问题附修复代码。
- 设计与审查时按[模块规划与职责边界](../tech-design-review/references/responsibility-boundaries.md)核对本次变更：把路由注册、请求处理、用例和数据访问分开；通过构造参数或工厂注入外部客户端，避免导入模块时隐式建连或用可变单例在模块间传递状态。

## 版本与 LTS 策略

- 偶数版每年 10 月进入 LTS：Active 12 个月 + Maintenance 18 个月；奇数版次年 6 月即 EOL，只用于试新特性。
- 2026 年口径：Node 20 已于 2026-04 EOL；22 处于 Maintenance（到 2027-04）；**24 是 Active LTS**（2026-10 转 Maintenance，2028-04 EOL）。生产默认 24，`engines.node` + `.nvmrc`/`.node-version` 锁大版本，CI 矩阵覆盖当前 LTS 与下一个 LTS。
- `packageManager` 字段固定 pnpm/yarn 版本；Node 25 起 corepack 不再随发行版附带，需 `npm i -g corepack`。
- 容器基础镜像用 `node:24-bookworm-slim`，不用 `alpine`（musl 下原生模块要重编、DNS 解析行为不同）；`CMD ["node", "dist/server.js"]` exec 形式——`npm start` 作为父进程会改写退出码并延迟转发信号；PID 1 用 `docker run --init` 或 tini。

## 关键红线速查

1. **进程退出策略**：Node 15+ 未处理 rejection 默认退出。记录后退出、让编排器重启，不要捕获后继续跑（`uncaughtException` 后堆与句柄状态不可信）。退出前使用同步日志通道或 `flush()`。
2. **优雅关闭与超时**：SIGTERM → `/readyz` 返回 503 → 等 2–5s 摘除传播 → `server.close()` → 关依赖 → 设 `process.exitCode` 自然排空；`server.keepAliveTimeout` 必须**大于**前置 LB idle timeout，`headersTimeout` > `keepAliveTimeout`。
3. **事件循环与流**：请求路径禁 `*Sync` I/O 与 > 50ms 同步计算；CPU 密集走 `worker_threads`（`piscina` 池）；流统一使用 `pipeline()`（`node:stream/promises`），不用裸 `.pipe()`；原生 `fetch` 必须设 `AbortSignal.timeout(ms)`。
4. **模块系统**：新项目 `"type": "module"` 全 ESM，内建模块统一带 `node:` 前缀，JSON 使用 `with { type: 'json' }`；直接跑 `.ts`（22.18+/23.6+）开启 `erasableSyntaxOnly`、`verbatimModuleSyntax` 并在 CI 跑 `tsc --noEmit`。
5. **安全与供应链**：防原型污染（`Object.create(null)` / `Object.hasOwn()` / `--disable-proto=delete`）、ReDoS（`re2`）、SSRF（`redirect: 'manual'` + DNS 解析后二次校验）、路径穿越与命令拼接（`execFile`）；`npm ci --ignore-scripts` + 显式 rebuild，pnpm 设 `minimumReleaseAge`。
6. **数据一致性**：事务内禁 HTTP/队列副作用；扣减库存/余额用条件 UPDATE + 受影响行数；金额存整数分，`BigInt` 自处理 JSON 序列化。

## 选型判断

| 场景 | 选择 | 理由 |
|---|---|---|
| 新 HTTP 服务 | Fastify 5 + zod 类型提供器 | schema 驱动校验与序列化，吞吐与生态平衡 |
| 大团队、强分层约定 | NestJS（Fastify 适配器） | DI/模块化换启动时间与学习成本 |
| 多运行时（Node/Workers/Bun） | Hono | Web 标准 API，无 Node 专有依赖 |
| 存量 Express 4 | 升 Express 5 | async 错误处理与路由安全修复，路由语法要迁移 |
| ORM | Prisma（schema-first）/ Drizzle（控 SQL） | 都有事务与类型；性能敏感查询 Drizzle 更透明 |
| 后台任务 | BullMQ（Redis） | 重试/延迟/并发控制齐全；跨语言再上 RabbitMQ/Kafka |
| CPU 密集 | `worker_threads` + piscina，或 Rust/Go 子服务 | 事件循环不适合重计算 |
| 测试 | 小项目 `node:test`；大项目 Vitest | 内建零依赖；Vitest 的 mock 与 watch 体验更好 |
| 运行时 | 生产 Node LTS；Bun 仅在明确收益且依赖全兼容时 | Bun 的 Node API 兼容仍有边角 |
| 何时不该用 Node | 长时间 CPU 计算、多线程共享内存数据处理 | 单线程模型下要么阻塞要么复杂化 |

## 按需查阅参考手册

| 当前任务 / 关注点 | 查阅手册 |
|---|---|
| ESM/CJS 互操作、直接运行 TS、优雅关闭代码模板、事件循环与内存排查、流与背压 | [references/runtime-and-frameworks.md](references/runtime-and-frameworks.md) |
| Fastify/Express/NestJS、出站 `fetch`、Prisma/Drizzle 原子扣减模板、安全与内建能力清单 | [references/runtime-and-frameworks.md](references/runtime-and-frameworks.md) |

## 审查清单

- [ ] HTTP 和任务入口复用同一业务规则，替换客户端无需改用例或模拟整个模块加载过程。
- [ ] 有 `unhandledRejection`/`uncaughtException` 处理器且行为是“记录 → 退出”，不是吞掉继续。
- [ ] SIGTERM 路径：ready 置否 → 等待传播 → `server.close()` → 关依赖 → `exitCode`；总时长 < grace period。
- [ ] `keepAliveTimeout` > LB idle timeout；`headersTimeout` > `keepAliveTimeout`。
- [ ] 所有 `fetch`/出站请求有 `AbortSignal.timeout`；有连接池上限。
- [ ] 请求路径无 `*Sync` I/O、无大同步计算；用户输入相关正则无嵌套量词。
- [ ] 流用 `pipeline()`，手写 `write()` 处理了 `drain`。
- [ ] 事务内无 HTTP/队列副作用；扣减用条件 UPDATE + 受影响行数；金额整数分，`BigInt` 有序列化处理。
- [ ] 入参经 zod/JSON Schema 校验；被复用的领域函数自己也校验数量/金额等语义约束；响应不回传 `err` 原文；请求体有大小上限。
- [ ] 合并用户对象无原型污染面；文件路径有 root 校验；`execFile` 数组参数。
- [ ] `"type": "module"`，内建模块带 `node:` 前缀，`import type` 分离；发包 `exports` 经 publint/arethetypeswrong 检查。
- [ ] lockfile 入库、`npm ci`、CI `--ignore-scripts`；`engines` 与 CI 矩阵匹配当前 LTS。
- [ ] 容器设了 `--max-old-space-size`；有 `--heapsnapshot-signal` 或等价线上取证手段。

## 与其他 skill 的配合

| 领域 | 对应 skill | 何时参考 |
|---|---|---|
| 浏览器端、React/Vue、构建工具 | `senior-frontend-engineer`、`react-typescript-engineering` | 组件、CWV、CSS、前端安全 |
| 部署、K8s 探针、Nginx/LB 超时链 | `senior-devops-engineer` | 优雅关闭与探针配合、容器资源限制 |
