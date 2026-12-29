---
name: react-typescript-engineering
description: 开发或修改 React 19 + TypeScript 应用（组件边界、Compiler 规则、异步竞态取消、状态与表单、Vite/Tailwind 与测试）时使用；桌面壳见 wails3-react-desktop。
---

# React 19 + TypeScript 工程工作流

面向生产 Web / 桌面 WebView 的 React 19 + TypeScript 开发与审查规范。跨框架性能、CWV、SSR/水合与构建底层见 `senior-frontend-engineer`；Wails v3 多窗壳层、IPC 与跨平台细节见 `wails3-react-desktop`；上线准入验收见 `frontend-acceptance`。

## 六条核心红线

1. **严格遵守 React 19 与 Rules of React（适配 React Compiler）**
   - `ref` 直接作为普通 prop 传递（新代码不再包 `forwardRef`）；Context 直接用 `<Ctx value={...}>`；拒绝 `propTypes`、函数组件 `defaultProps`、字符串 ref。
   - **渲染函数必须纯净**：禁止在渲染期修改 props/state、读写 `ref.current` 或触发副作用。开启 React Compiler 后不靠到处手写 `useMemo`/`useCallback` 补丁性能，先修复违反规则导致的跳过编译。

2. **状态归属清晰：派生值不入 state，服务端数据不抄进全局 store**
   - 能从 props / 已有 state 同步算出的值（筛选结果、计数、校验态）**直接计算，禁止用 `useEffect` + `setState` 同步镜像**。
   - 远端/后端异步数据用请求缓存层（TanStack Query 或项目约定）或后端快照事件驱动；Zustand / Context 只存**纯 UI 态与临时草稿**（弹窗开关、选中项、布局宽度）。

3. **所有异步请求与订阅必须处理竞态和清理**
   - 搜索联想、切换文档/标签引发的异步请求必须绑定 `AbortController` 或递增 `requestId` 丢弃迟到响应，禁止慢回包覆盖新状态。
   - 定时器、DOM 监听、IPC/SSE 事件订阅一律在 `useEffect` cleanup 中成对解除。

4. **TypeScript 边界严格，外部数据不靠 `as` 强转**
   - 开启 `strict: true`（面向 TS 6/7 升级时显式写明 `strict`、`module`、`types`、`rootDir`）；外部 API / IPC / LocalStorage JSON 必须经过 Schema 校验或显式类型守卫，禁止 `any` 和 `as Foo` 掩盖契约漂移。

5. **组件职责单一、可扩展且可测试**
   - 容器/Hook 编排数据与副作用，展示组件只收数据与回调；列表 key 禁止用随增删重排变化的数组下标。
   - 弹窗、下拉、菜单等复杂交互优先基于无头原语（Radix UI / Base UI），不手写残缺键盘导航与焦点陷阱。

6. **样式与可访问性守底线**
   - Tailwind v4（CSS-first `@theme`）或 CSS Modules；避免运行时 CSS-in-JS。
   - 语义 HTML（`button` 触发动作、`a` 导航）、可见 `:focus-visible` 焦点框、图标按钮配 `aria-label`、中文输入法 IME `isComposing` 防误提交。

## 按需查阅参考手册

| 当前任务 / 关注点 | 查阅手册 |
| :--- | :--- |
| React 19 原生模式、Compiler 规则、状态分层、派生状态反模式、TS 严格边界 | [references/react19-and-state.md](references/react19-and-state.md) |
| 异步竞态与 `AbortController`、表单、Vitest + Testing Library / Playwright、性能与包体坑 | [references/testing-and-performance.md](references/testing-and-performance.md) |

## 交付验收清单

- [ ] `tsc --noEmit` 与 ESLint（含 `eslint-plugin-react-hooks` 编译器规则）通过；无新增 `any` 或无依据 `as` 断言。
- [ ] 无 `useEffect` 同步派生 state；切换查询/目标无迟到响应覆盖；订阅与定时器均已清理。
- [ ] 关键交互覆盖空态、加载态、错误重试态、禁用态与键盘导航/IME 回车场景。
- [ ] 行为测试优先 `getByRole` 语义查询，不测组件内部 state 或调用次数实现细节。
