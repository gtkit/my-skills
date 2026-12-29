# Craft-Native 桌面端 UI 质感与交互规范

本文定义 Wails v3 + React 桌面端的基础视觉架构、语义 Token 约束、反“套壳网页”验收清单及 AI 交互专属细节。具体品牌调性与页面构图创意可与 `frontend-design`、`anti-ui-slop` 配合使用，但不得违背本规范的工程底线。

## 1. 风格定位：Craft-Native 精致原生极简风

继承 **Fluent 2 Light** 在办公场景验证过的优点（克制中性灰阶、清晰信息层级、1px 细腻描边、充足留白），并升级为**跨平台独立桌面产品水准**（对齐 Linear / Raycast / Notion / Cursor 的演进方向）：

- **双主题一等公民**：从第一天起完整支持 **浅色（Light）/ 暗黑（Dark）/ 跟随系统（System）**，并跨窗口实时同步，禁止先写死纯白背景后期再打补丁。
- **外壳融入系统，内部保持克制**：Windows 11 可按需开启 Mica/Acrylic 质感与柔和圆角；macOS 可按需开启 Vibrancy 与红绿灯安全区；内部 90%+ 面积维持中性灰阶微深度，仅用**单一高质感强调色（Accent）**点亮主操作、焦点框与 AI 生成态。
- **两类产品的侧重区分**：
  - **快捷浮窗型（Ai-popup）**：偏 Raycast / Spotlight + Acrylic 紧凑浮窗感——高密度、强聚焦输入栏、全键盘上下键选择、零多余左侧导航。
  - **知识库/文档工作台型（Ai-DocMind）**：偏 Linear / Notion 工作台感——可拖拽折叠的多栏布局、高可读性 Markdown/代码/引用排版、安静耐看、低视觉疲劳。

## 2. 技术底座与语义 Design Tokens

- **推荐底座**：Tailwind CSS + 无头组件原语（Radix UI / Base UI，如 shadcn/ui 组织方式）+ CSS Custom Properties 语义 Token。无头组件负责焦点陷阱、键盘导航、ARIA 与弹层定位，视觉 100% 受 Token 掌控，同时避免暴露 Chromium/WebKit 不一致的原生控件。
- **硬红线**：`src/features/**` **严禁硬编码 hex 色值、rgb 字面量或任意厚重黑阴影**，所有颜色、边框、圆角、阴影必须引用语义变量（支撑换肤、双主题与插件化视觉一致）。

### 最小语义 Token 契约示例

```css
:root, [data-theme='light'] {
  --surface-canvas: #f5f5f5;       /* 主画布底色 */
  --surface-rail: #fafafa;         /* 侧边窄导航 / 标题栏 */
  --surface-panel: #ffffff;        /* 卡片 / 内容面板 */
  --surface-elevated: #ffffff;     /* 弹层 / 浮窗菜单 */
  --surface-hover: rgba(0, 0, 0, 0.04);

  --border-subtle: rgba(0, 0, 0, 0.08);   /* 1px hairline 分割线 */
  --border-strong: rgba(0, 0, 0, 0.16);   /* 输入框/聚焦态外框 */

  --text-primary: #1f2328;
  --text-secondary: #59636e;
  --text-muted: #768390;

  --accent-primary: #0f6cbd;       /* 单一品牌强调色，可按产品替换 */
  --accent-soft: rgba(15, 108, 189, 0.10);

  --font-ui: "Segoe UI Variable", "Microsoft YaHei UI", "SF Pro Text", "PingFang SC", system-ui, sans-serif;
  --font-mono: "Cascadia Code", "JetBrains Mono", "SF Mono", ui-monospace, monospace;
}

[data-theme='dark'] {
  --surface-canvas: #16181c;
  --surface-rail: #121417;
  --surface-panel: #1d2025;
  --surface-elevated: #242830;
  --surface-hover: rgba(255, 255, 255, 0.06);

  --border-subtle: rgba(255, 255, 255, 0.09);
  --border-strong: rgba(255, 255, 255, 0.18);

  --text-primary: #eef0f3;
  --text-secondary: #a1a9b4;
  --text-muted: #788291;

  --accent-primary: #4aa3f0;
  --accent-soft: rgba(74, 163, 240, 0.16);
}
```

> 若窗口启用系统半透明材质（Mica / Vibrancy），在 `--surface-rail` 与 `--surface-canvas` 使用带透明度的叠加层，并为不支持材质的旧系统保留上述实色回退。

## 3. 反“套壳网页”硬验收清单

交付前必须逐条核验以下桌面原生细节：

- [ ] **无边框融合标题栏**：拖拽空白区设置 `--wails-draggable: drag`；标题栏内所有按钮、输入框、Tab、下拉必须显式设置 `--wails-draggable: no-drag`，避免按钮点不动或误拖窗口。
- [ ] **窗口控制区安全留白**：macOS 左侧预留红绿灯按钮安全区（约 72–80px）；Windows 右侧预留最小化/最大化/关闭按钮安全区（统一消费后端下发的平台能力，不在业务组件硬编码）。
- [ ] **文本可选性控制**：根容器默认 `user-select: none`；仅对 `input`、`textarea`、AI 回复正文、Markdown 文档内容、代码块、错误详情ID放开 `user-select: text`。
- [ ] **禁用默认浏览器右键菜单**：拦截全局 `contextmenu`（除可编辑输入框及有选中文本区域），高频操作提供自绘桌面右键菜单。
- [ ] **细窄悬浮滚动条 + 禁弹性回弹**：根容器 `overscroll-behavior: none`；滚动条改为低对比度细窄样式，不出现占满视觉的灰色粗滚动条。
- [ ] **克制动效**：状态切换与浮层进出控制在 **120–180ms**（ease-out），高频键盘切换（如命令面板上下键）零拖沓动画；尊重 `prefers-reduced-motion`。
- [ ] **键盘优先与静默界面**：核心动作支持键盘快捷键并配低饱和键帽徽章（如 `Ctrl K` / `⌘K`）；列表中复制、删除、重命名等次要操作默认隐藏，Hover 或 Focus 时浮现，避免满屏按钮噪声。
- [ ] **中文输入法兼容**：所有输入框遵守 IME 组合态防误提交规范（见 [windows-macos-compat.md](windows-macos-compat.md)）。

## 4. AI 桌面交互专属质感

- **流式渲染不抖动**：为代码块、表格、引用角标预留稳定排版样式（`line-height` 与外边距固定）；避免每个 chunk 到达都整页重排或反复闪烁骨架屏。
- **智能贴底滚动**：AI 输出时若用户位于底部阈值（如 48px）内则自动跟随；**用户主动上滑阅读历史时立刻解除自动滚动**，并展示轻量的“回到底部”悬浮按钮。
- **清晰生成控制态**：生成中主按钮切换为显眼的“停止生成”，点击即触发后端 `Cancel`；取消后保留已生成内容并标注“已停止”，不弹报错弹窗。
- **可核验的引用与状态**：DocMind 类引用溯源用清晰可点击角标/卡片展示来源文档与片段，并在空态、加载中、无结果、可选依赖缺失、网络/权限错误态提供明确下一步操作（如重试、打开设置），禁止留白或裸报错码。
