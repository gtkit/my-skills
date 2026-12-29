# Windows 主目标与 macOS 开发跨平台兼容

本文规范“**Windows 主交付 + macOS 开发调试**”场景下的系统能力抽象、WebView 内核差异、中文输入法防误提交、Windows 文件锁及安全边界。

## 1. Go Build Tags 平台抽象层

所有依赖操作系统差异的能力统一收口在 `internal/platform/`，由消费方或本包定义清晰接口，通过文件后缀隔离实现：

```text
internal/platform/
├── platform.go              # 平台接口与通用数据结构
├── platform_windows.go      # //go:build windows
├── platform_darwin.go       # //go:build darwin
└── platform_stub.go         # //go:build !windows && !darwin（兜底，避免 Linux CI 编译报错）
```

**必须收口到 `internal/platform/` 的能力：**
- **全局快捷键**（注册/反注册/冲突检测与友好错误提示）
- **窗口材质与外观**（Win11 Mica / Acrylic / 圆角 vs macOS Vibrancy / 红绿灯位置）
- **系统托盘差异**（Windows 左键唤起、右键菜单、双击行为、气泡通知；macOS 顶部状态栏模板图标 Template Icon 与点击行为）
- **自启动管理**（Windows 注册表 Run 项 / 快捷方式 vs macOS LaunchAgent）
- **权限检测与引导**（macOS 辅助功能 `AXIsProcessTrusted`、屏幕录制权限；Windows 普通权限与管理员提权边界）
- **选区读取 / 剪贴板模拟**（如 Ai-popup 的划词获取，严禁污染业务层）
- **系统默认浏览器打开外链、文件管理器定位文件**（`explorer /select,<path>` vs `open -R <path>`）

**前端规则**：业务组件中**严禁散落** `navigator.platform`、`navigator.userAgent`、`if (isMac)` 判断；统一由后端在 `GetAppSnapshot()` 下发一份平台能力描述（`os`, `modKeyLabel: 'Ctrl' | '⌘'`, `windowControlsSide: 'right' | 'left'`, `supportsMica`, `supportsVibrancy`），前端只通过 `src/shared/platform.ts` 消费。

## 2. WebView2（Windows）与 WKWebView（macOS）内核差异

macOS 开发期跑的是 Safari/WebKit，Windows 交付跑的是 Edge/Chromium——两者在交互细节与渲染上差异显著，以下高频坑必须在开发阶段就按双端写法兜底：

### 2.1 中文输入法 IME 防误提交（AI 输入框必做）

用户在拼音/五笔候选框按 `Enter` 上屏时，不同 WebView 的 `compositionend` 与 `keydown` 触发顺序不一致，仅判断 `e.key === 'Enter'` 会把半截拼音直接发出去。统一封装 `useSubmitOnEnter` Hook：

```ts
// 组合键锁 + isComposing + keyCode 229 三重兜底，兼容 Chromium (WebView2) 与 WebKit (WKWebView)
const composingRef = useRef(false);

const handlers = {
  onCompositionStart: () => { composingRef.current = true; },
  onCompositionEnd: () => {
    // WebKit/Safari 部分版本会在 keydown 之前或同帧触发 compositionend，微任务延迟释放更稳
    queueMicrotask(() => { composingRef.current = false; });
  },
  onKeyDown: (e: React.KeyboardEvent<HTMLTextAreaElement>) => {
    if (e.key !== 'Enter' || e.shiftKey) return;
    if (composingRef.current || e.nativeEvent.isComposing || e.keyCode === 229) return;
    e.preventDefault();
    onSubmit();
  },
};
```

### 2.2 常见渲染与样式差异

| 维度 | WebView2 (Windows Chromium) | WKWebView (macOS WebKit) | 兼容约束 |
| :--- | :--- | :--- | :--- |
| 半透明毛玻璃 | `backdrop-filter: blur()` 需配真实底色降级；Win10/老驱动可能性能差 | 必须同时写 `-webkit-backdrop-filter` | 始终提供半透明/实色兜底背景，不依赖纯模糊保证文字可读性 |
| 滚动条 | 支持 `::-webkit-scrollbar` 细窄自定义 | 覆盖式滚动条，默认较细 | 统一定义细窄低对比滑块，并保留 hover 加深与足够拖拽热区 |
| 橡皮筋回弹 | 默认无弹性回弹 | 默认有整页回弹（易露出白底） | 根容器设 `overscroll-behavior: none`，仅内部滚动区允许滚动 |
| 高分屏 1px 边框 | 125% / 150% DPI 下 `1px` 可能发虚或粗细不均 | Retina 2x 清晰 | 避免频繁使用非整数缩放/位移 transform；关键分割线用低透明 `rgba`/token 描边 |
| 字体回退 | `Segoe UI Variable` / `Microsoft YaHei UI` | `SF Pro` / `PingFang SC` | 按平台下发字体变量并在 `@theme` 统一声明，禁用仅单端存在的硬编码字体 |
| 日期/颜色等原生控件 | 视觉偏 Chromium 默认风 | 视觉偏 Safari 原生风 | 核心 UI 一律使用无头组件原语自绘，避免暴露两套不一致的原生下拉/弹窗 |

## 3. Windows 专属工程陷阱

- **文件句柄锁**：Windows 下任何未关闭的文件句柄都会导致删除、重命名、覆盖或清理临时文件失败（报 `The process cannot access the file because it is being used by another process`）。所有 `os.Open`、`*sql.DB`、`mmap` 必须在替换/删除前显式 `Close()`；临时文件优先在 `os.UserCacheDir()` 内创建并 `defer` 清理。
- **路径与文件名**：
  - 始终使用 `filepath.Join` / `filepath.Clean`，禁止手动拼接 `/` 或 `\`；
  - 禁止假定文件名大小写敏感（Windows 默认大小写不敏感）；
  - 避免 Windows 保留文件名（`CON`、`PRN`、`AUX`、`NUL`、`COM1`–`COM9`）及非法字符（`<>:"/\|?*`），导出用户文档前统一 sanitize；
  - 考虑中文用户名与带空格路径，调用外部可执行文件时一律使用 `exec.Command(bin, arg1, arg2)` 分参传递，**严禁拼 shell 字符串**。
- **WebView2 运行时检查**：Windows 11 默认内置 WebView2 Runtime；若覆盖 Win10 机器，安装包须检测并按需引导安装 WebView2 Evergreen Bootstrapper。
- **快捷键修饰符**：内部统一使用逻辑键名 `Mod`（例如 `Mod+K`、`Mod+Enter`），展示层和监听层按平台映射为 Windows `Ctrl` / macOS `⌘`，避免 `Cmd+C` 在 Windows 无效或与系统保留键冲突（如 Win11 `Win+Shift+S`）。

## 4. 桌面端安全基线

- **外链隔离**：拦截 `<a>` 点击与 `window.open`，仅放行白名单 `http://`、`https://`（及经确认的 `mailto:`）并交给 Go 调系统默认浏览器打开，禁止在内置 WebView 里直接导航到不可信外站，防止外站接触 Wails IPC 桥。
- **本地文件与命令最小权限**：严禁将前端传入的任意字符串直接作为 shell 命令执行或直接拼接进文件读写路径；所有涉及用户文件写入/删除/外部发送的操作须配合明确的业务授权与 `ai-instruction-privacy` 校验。
- **验证纪律**：macOS 开发通过**不等于** Windows 通过。交付前必须在真实 Windows（WebView2 + 125%/150% 缩放 + 中文输入法）完成核心路径核验；若当前环境无 Windows 机器，交付说明中必须明确标出“Windows 实机未验证”。
