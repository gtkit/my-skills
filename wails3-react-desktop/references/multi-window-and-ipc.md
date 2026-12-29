# 多窗口生命周期、跨窗同步与三通道 IPC

本文规范 Wails v3 多窗口桌面端（常驻快捷浮窗 + 主工作台/文档窗/设置窗）的窗体管理、状态同步、LLM 流式推送与大文件传输。

## 1. 窗体分型与包体隔离

| 窗体类型 | 典型场景 | 生命周期策略 | 前端加载策略 |
| :--- | :--- | :--- | :--- |
| 常驻预热浮窗（Popup） | 划词助手、快捷问答、命令启动器 | 应用启动后创建并隐藏；拦截 `Close` 改为 `Hide`；失焦自动隐藏（置顶/固定态除外），保障毫秒级唤起 | 独立 Vite HTML 入口或极简路由，**严禁加载**富文本编辑器、PDF 渲染器、图谱、代码 Diff 等主窗重依赖 |
| 主工作台 / 文档窗 | 知识库、多栏编辑器、任务面板 | 按需创建，默认单实例（再次唤起执行 `UnMinimise` / `Restore` + `Show` + `Focus`） | 路由级与面板级懒加载 |
| 设置 / 独立辅助窗 | 模型设置、组件管理、完整 PDF 工具箱 | 按需创建、单实例聚焦；关闭即销毁释放 WebView 内存 | 独立入口或按需 chunk |

## 2. 窗口管理器归口（`internal/window/`）

所有窗口创建、定位、显隐、销毁与跨屏适配统一收口到 `internal/window/`，**业务 Service 禁止直接持有或操纵 `*application.WebviewWindow` 实例**。

- **多屏与 DPI 边界钳制**：唤起鼠标附近浮窗（Popup）前，必须查询目标显示器工作区（剔除 Windows 任务栏 / macOS Dock 与菜单栏安全区），将弹窗坐标钳制在可视区域内，避免在副屏拔除或 125%/150%/200% 缩放切换后飞出屏幕。
- **固定窗口 ID 枚举**：为每类窗口定义唯一 `WindowID`（如 `main`、`popup`、`settings` 或 `doc:<id>`），所有日志、事件路由与取消注册表都以 `WindowID` 索引。
- **无焦点抢占唤起**（按需）：提醒类浮窗展示时不抢夺用户当前输入焦点；快捷问答浮窗展示后须确保输入框可靠获焦。

## 3. 跨窗状态同步（Single Source of Truth）

Wails v3 每个窗口都是独立 WebView 进程/上下文，**窗口间 React / Zustand / LocalStorage 内存并不自动一致**（且多窗并发写 LocalStorage 易覆盖）。

- **真相源铁律**：主题、语言、模型配置、文档索引进度、当前激活模块等跨窗共享状态，**唯一真相源在 Go 层**。
- **同步流向**：窗口 A 调 Binding 修改状态 → Go 持久化并更新内存快照 → Go 通过 `app.Event.Emit` 广播 Typed Event → 所有活跃窗口（含 A、B）订阅该事件更新各自视图缓存。
- **新开窗口首帧对齐**：窗口挂载时先调用一次只读 `GetAppSnapshot()` 拉取 Go 当前快照，再订阅增量事件，避免丢掉挂载前的历史广播。

## 4. 窗口级任务隔离与迟到更新防护

借鉴真实桌面多窗的常见 Bug（切窗/关窗后旧 AI 响应覆盖新文档或已隐藏浮窗）：

1. 每次发起异步任务或流式请求携带 `windowId` + 唯一 `requestId`。
2. Go 侧维护按 `(windowId, requestId)` 索引的 `context.CancelFunc` 注册表；窗口关闭、隐藏（当配置为中断时）或文档切换时立即取消对应 `ctx` 并清理条目。
3. 前端在请求回包或收到流式分片时，**必须比对当前激活的 `requestId` 与目标上下文 ID**，不匹配则直接丢弃，严禁写入当前 UI 状态。
4. 切窗/关窗不得误停共享底层服务（如 SQLite、全局模型连接池、后台文档索引队列）。

## 5. 三通道 IPC 规范

禁止把所有通信都塞进 Binding RPC 或 Event；按负载与语义严格分流：

### 5.1 控制面：Go Service Binding（强类型 RPC）

- 适用：配置读写、列表分页、创建/重命名/删除、触发任务、获取快照。
- 前端一律经 `src/ipc/` 调用生成的 `frontend/bindings/`，方便：
  - 统一解包结构化错误 `AppError`；
  - 注入 `windowId` / 取消信号；
  - 在纯浏览器环境（`vite dev`）提供 Mock 适配器，脱离 Wails 宿主也能调试 UI 布局。
- 耗时超过 ~100ms 的本地操作应异步化（立即返回 `taskId`，进度走推送面），避免界面按钮假死。

### 5.2 推送面：Typed Event（`application.RegisterEvent[T]`）

- 适用：LLM 流式输出、索引/OCR 进度、下载进度、跨窗状态变更、剪贴板/选区触发通知。
- **先注册强类型事件**（Wails v3 范式，具体包签名以项目 `go.mod` 所用 v3 版本为准），保持 Go 与 TS 类型同步生成。
- **高频节流/批聚合红线**：严禁在 Go 循环里逐 token 或逐文件无节流 `Emit`。LLM 流式输出在 Go 侧按 **30–50ms 窗口或缓冲阈值（如 20–40 字符）批聚合**后再发出，最后一片在流结束前 `flush`，并附带递增 `seq` 序号和 `done` 标记。
- **防泄漏**：React 每次调用 `Events.On` 必须保存其返回的取消订阅函数，并在 `useEffect` cleanup 中调用，防止路由切换或 Vite HMR 导致监听器叠加重复触发。

### 5.3 数据面：自定义 `AssetServer` HTTP Handler

- 适用：本地图片缩略图、PDF 预览、音视频播放、大文件导出/预览、超大日志流。
- **严禁将大文件转 Base64 字符串经 Binding 或 Event 传递**（JSON 序列化与 IPC 拷贝会成倍吞噬内存并卡顿 WebView）。
- 通过 Wails v3 `AssetServer` 挂载自定义路径前缀（如 `/local-asset/<id>` 或 `/files?token=...`）：
  - 优先使用**随机 opaque ID / 短时签名 token 映射到 Go 侧允许清单**，不要直接把任意磁盘绝对路径拼接进 URL；
  - 若业务必须传路径，强制执行 `filepath.Clean` + 白名单根目录校验，严防路径穿越；
  - 音视频与 PDF 支持 HTTP `Range` 请求与流式 `io.Copy`，并设置正确的 `Content-Type`、`Cache-Control` 与响应头，避免长期占用内存。

## 6. 进程与后台任务收敛

- 每个 Service 在 `ServiceStartup(ctx, opts)` 中保存宿主 `ctx` 并派生自身 goroutine，**严禁使用无法取消的 `context.Background()` 跑常驻任务**。
- 在 `ServiceShutdown()` 中用带超时（如 3–5 秒）的 `ctx` 取消并等待任务收敛，显式清理子进程、文件监听（fsnotify）、临时句柄，避免退出后残留僵尸进程。
- 修改任何 Go 导出方法、DTO 或 Typed Event 后，强制重新执行 `wails3 generate bindings`。
