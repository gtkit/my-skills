---
name: wails3-react-desktop
description: 用于 Wails v3 + React 多窗桌面端（SQLite、Win 主目标/Mac 开发）的架构分层、前后端可插拔模块、IPC/流式、跨平台与桌面质感约束。
---

# Wails v3 + React 多窗桌面端架构约束

适用于多窗口、带本地 SQLite 存储、以 Windows 为主目标且兼容 macOS 开发调试的 Wails v3 + React（TypeScript）桌面应用（例如快捷浮窗工具、本地知识库/AI 工作台、托盘效率工具）的架构设计、模块开发、重构与审查。

## 技能分工与边界

本技能只约束 **Wails v3 专属范式、跨端分层边界、前后端可插拔装配、多窗与本地存储、Win/Mac 兼容及桌面端质感**；通用规范按需联动对应技能，不在此重复：

- Go 并发、错误、安全、现代写法：`go-concurrency`、`go-error-handling`、`go-security`、`use-modern-go`
- React 19 / Vite 通用工程与状态：`react-typescript-engineering`、`senior-frontend-engineer`
- 视觉方向与界面打磨：`frontend-design`
- AI 调用、流式编排、Tool Calling 与 RAG：`ai-app-engineering`、`local-rag-and-doc-pipeline`
- AI 提示词隔离与外发确认：`ai-instruction-privacy`

## 六条不可妥协红线

1. **锁定 Wails v3 范式，严禁混用 v2 API**
   - 统一使用 `application.New`、`application.NewService`、`ServiceStartup(ctx, opts)` / `ServiceShutdown()`、`application.RegisterEvent[T]`、`app.Event.Emit`、`app.Window.NewWithOptions` 与 `wails3 generate bindings`。
   - 严禁出现 Wails v2 写法：`wails.Run`、`runtime.EventsEmit`、`OnStartup(ctx)`、`OnShutdown(ctx)` 或 `wailsjs/` 手改封装。
   - **不凭记忆猜 Wails v3 Alpha/Beta 细节 API**：调用前核对当前项目 `go.mod` 与本机已安装的 Wails v3 源码/文档。

2. **四层职责与依赖方向铁律**
   - **Go Domain（`internal/domain` / 模块业务核）**：纯业务状态机、规则、本地存储接口与系统能力抽象。**严禁 `import` 任何 `wails/v3` 包**，确保脱离 GUI 可直接 `go test`。
   - **Go Service（`internal/service` 或模块 `service.go`）**：只做薄适配——接收调用、参数校验、DTO 转换、调用 Domain、包装结构化错误、发送 Typed Event。不堆核心业务，不直接操纵窗口实例。
   - **Bindings 契约层（`frontend/bindings/`）**：由 `wails3 generate bindings` 自动生成，**只读严禁手改**。
   - **React 前端（`src/`）**：统一通过 `src/ipc/` 封装调用 Bindings 与订阅事件；React 仅管渲染和临时 UI 状态（弹窗、表单草稿、筛选），**业务真相源归 Go**。

3. **前后端成对可插拔**
   - 可选业务能力按 **后端 `internal/modules/<name>/` + 前端 `src/features/<name>/`** 成对自治，分别通过统一 `Module` 接口与 `FeatureManifest` 集中注册。
   - **Feature 之间严禁直接 `import` 内部文件**；公共组件与底座严禁反向依赖业务模块。
   - 菜单、侧栏、命令面板、全局快捷键、历史重放**共用同一可用性判定源**；缺可选依赖仅降级对应功能并说明原因，禁止静默绕过。
   - **可插拔硬反证**：删除单个可选模块目录并移除一行注册后，项目仍能通过编译与测试。底座能力（窗口、配置、日志、主题、DB 连接池）保持显式直连，不过度插件化。

4. **多窗隔离与迟到更新防护**
   - 窗体按形态分级：快捷浮窗预热常驻（拦截 Close 改 Hide、失焦隐藏、独立轻量入口/严禁加载主窗重型依赖）；主窗/文档窗/设置窗按需创建且单实例复用。
   - 跨窗共享状态由 Go 持有并通过 Typed Event 广播，每个窗口的 React/Zustand 内存视为隔离视图缓存。
   - 异步请求绑定 `windowID + requestID`；关闭、隐藏或切窗立即 `cancel` 关联上下文并丢弃迟到更新，禁止覆盖已切换的新目标状态。

5. **三通道 IPC 与 SQLite 本地存储红线**
   - **控制面**走 Binding（RPC 请求/响应）；**推送面**走 Typed Event（高频事件必须节流/批聚合，LLM 流式建议 30–50ms 批聚合）；**数据面**（大文件、PDF、图片、音频、日志流）走自定义 `AssetServer` HTTP Handler 流式传输，**严禁转 Base64 走 Binding**。
   - SQLite 默认优先纯 Go 驱动 `modernc.org/sqlite`（免 CGO 交叉编译、内置 FTS5）；强制 `WAL` + `busy_timeout` + `foreign_keys=ON` + 写连接串行化；数据目录用 `os.UserConfigDir()`，**严禁写在可执行文件安装目录**。

6. **跨平台隔离与 Craft-Native 桌面质感**
   - OS 能力（快捷键、托盘、材质、DPI、权限、自启动）收口到 `internal/platform/*_{windows,darwin}.go`；前端禁止在业务组件散落 `if (isMac)` / `if (isWin)`。
   - 视觉遵循 **Craft-Native 精致原生极简风**（支持浅/暗/跟随系统双主题 + 系统材质 + 1px hairline 描边）；Feature 禁止硬编码 hex 色值，统一消费语义 Design Tokens。
   - 守住反“套壳网页”底线：无边框拖拽区与 `no-drag`、默认不可选中（正文/代码块/输入框除外）、细滚动条、外链交系统浏览器、中文输入法 IME `isComposing` 防误提交。

## 标准目录拓扑

```text
<project>/
├── main.go                          # 仅做组合根：装配底座、模块、窗口、托盘与生命周期
├── internal/
│   ├── app/                         # 启动编排、模块注册表 registry.go、配置与日志初始化
│   ├── platform/                    # OS 抽象：*_windows.go / *_darwin.go / *_stub.go
│   ├── window/                      # 窗口管理器：创建、预热浮窗、多屏 DPI 钳制、单实例激活
│   ├── storage/                     # SQLite 读写池、embed 迁移、热备与安全 checkpoint
│   ├── domain/                      # 共享领域类型、错误码 AppError、轻量事件总线（禁 import wails/v3）
│   └── modules/<name>/              # 可插拔业务模块
│       ├── module.go                # 实现 Module 生命周期接口
│       ├── domain.go                # 纯业务逻辑（禁 import wails/v3）
│       └── service.go               # Wails Service 薄适配（校验/DTO/错误包装/事件）
└── frontend/
    ├── bindings/                    # [只读] wails3 generate bindings 生成，严禁手改
    └── src/
        ├── app/                     # 入口、Window Shell、Feature 注册表 registry.ts
        ├── ipc/                     # 统一 IPC 适配、错误拦截、事件订阅封装与浏览器 Mock
        ├── shared/                  # 语义 Tokens、无头基础组件、通用 Hooks（禁反向依赖 features）
        └── features/<name>/         # 可插拔前端模块
            ├── index.ts             # 导出 FeatureManifest（入口/命令/面板/设置/可用性）
            └── ...                  # 内部组件与状态（禁被其他 feature 直接 import）
```

> 若快捷浮窗（Popup）与主工作台体积差异大，在 Vite 中配置多入口（如 `main.html` 与 `popup.html`）或严格按窗口路由动态 `import()`，防止浮窗冷启动背负编辑器/图谱/PDF 等重依赖。

## 按需查阅参考手册

进入具体设计或实现阶段时，只读取与当前任务相关的手册，不一次性预读全部：

| 当前任务 / 关注点 | 查阅手册 |
| :--- | :--- |
| 四层边界、结构化错误、前后端 `Module` / `FeatureManifest` 契约、依赖守卫 | [references/architecture-and-plugins.md](references/architecture-and-plugins.md) |
| 多窗分型、窗口管理器、跨窗同步、三通道 IPC、LLM 流式批聚合与取消、AssetServer | [references/multi-window-and-ipc.md](references/multi-window-and-ipc.md) |
| SQLite 驱动与交叉编译、WAL 读写池、重计算事务外移、迁移与退出 checkpoint | [references/sqlite-local-storage.md](references/sqlite-local-storage.md) |
| Win 主目标 + Mac 开发、Build Tags、WebView2/WKWebView 差异、IME、文件锁、权限 | [references/windows-macos-compat.md](references/windows-macos-compat.md) |
| Craft-Native 质感、语义 Token、浅暗双主题、无边框标题栏、AI 流式交互验收 | [references/desktop-ui-craft.md](references/desktop-ui-craft.md) |

## 交付验收门禁

完成模块新增、契约变更或架构调整后，按以下清单逐项核验：

1. **契约与构建**：若改动了 Go 导出方法、DTO 或 Typed Event，先重新运行 `wails3 generate bindings`，再通过前端 `tsc --noEmit` 与构建、后端 `go test -race ./...`（无 CGO 或支持 race 的环境）；无法在当前系统验证的目标平台显式标记为“未验证”。
2. **依赖方向**：确认 `internal/domain` 及各模块纯业务文件零 `wails/v3` 依赖；`frontend/bindings/` 无手改；`features/` 间零跨模块内部 `import`；`shared/` 无反向依赖 `features/`。
3. **可插拔反证**：涉及可选模块时，核验其入口（侧栏/菜单/命令/快捷键/历史重放）共用可用性判定；停用或模拟移除该模块及注册项后无悬空引用与编译错误。
4. **生命周期与多窗**：后台 goroutine 绑定 `ServiceStartup` 的 `ctx` 并在 `ServiceShutdown` 有界收敛；React 事件订阅在 `useEffect` cleanup 解绑；流式请求取消与切窗/关窗迟到更新被正确拦截。
5. **存储与双端体验**：SQLite 已配置 `WAL` + `busy_timeout` + `foreign_keys` 且数据未落在安装目录；无硬编码 hex 违例、无默认网页右键/全局乱选、中文输入法回车不误提交；涉 AI 数据外发时同步对照 `ai-instruction-privacy` 核验。
