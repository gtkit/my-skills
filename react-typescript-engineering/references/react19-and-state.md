# React 19 原生模式、状态分层与 TypeScript 边界

本文配合 `react-typescript-engineering/SKILL.md` 使用。

## 1. React 19 常用模式（替代旧习惯）

- **`ref` 作为普通 Prop**：直接写 `function Input({ ref, ...props }: ComponentProps<'input'>)`，不再包 `forwardRef`。
- **Ref 回调清理函数**：`ref={(el) => { const obs = ...; return () => obs.disconnect(); }}`。
- **`useTransition` / `useDeferredValue`**：大列表筛选、Tab 切换、长文本渲染使用过渡更新避免阻塞输入。
- **`useEffectEvent`（19.2+）**：在 `useEffect` 内读取最新回调或配置值而不迫使 Effect 反复重订阅（仅在项目 React 版本支持时使用）。
- **`<Activity>`（19.2+）**：需要保活隐藏面板状态并释放后台渲染优先级时按需选用。

## 2. 状态归属决策表

| 状态类型 | 归属位置 | 禁止做法 |
| :--- | :--- | :--- |
| 仅影响单个组件的展开/悬停/草稿 | 组件局部 `useState` / `useReducer` | 塞进全局 Zustand store |
| 可从已有 props/state 计算的值 | 渲染期直接计算（必要时在未开 Compiler 时用 `useMemo`） | `useEffect(() => setFiltered(...), [list, q])` |
| URL 可表达的列表筛选/页码/Tab（Web） | URL `searchParams`（桌面多窗按窗口路由或后端快照） | 只存内存刷新即丢 |
| 服务端 / Go 后端持久化状态 | 查询缓存层（TanStack Query）或后端快照 + 事件广播 | 多窗口各维护一份互不同步的副本 |
| 跨多个无关组件的纯 UI 态（侧栏折叠、主题缓存） | 轻量 Zustand / Context（按字段 selector 订阅） | 整棵 store 裸解构导致全局重渲染 |

## 3. 消除 `useEffect` 滥用

- **用户点击/提交引发的副作用** → 放在事件处理器里，不要写 `setShouldSubmit(true)` 再在 `useEffect` 里发请求。
- **切换 `itemId` 重置表单草稿** → 给表单组件传 `key={itemId}`，比 `useEffect(() => setDraft(init), [itemId])` 更干净且避免多渲染一帧旧数据。
- **订阅外部 store / 浏览器 API** → 优先 `useSyncExternalStore` 或带 cleanup 的标准订阅 Hook。

## 4. TypeScript 严格边界与 Tailwind v4

- **判别联合类型（Discriminated Union）**：异步 UI 态用 `{ status: 'idle' } | { status: 'loading' } | { status: 'error'; error: AppError } | { status: 'ready'; data: T }` 替代 `isLoading && isError && data?` 多个布尔值拼装出的非法组合态。
- **边界校验**：`JSON.parse`、IPC 返回或表单提交入口使用 Zod / Valibot 校验并推导类型（`z.infer`），内部纯函数享受完整收窄类型。
- **Tailwind v4**：样式变量统一写在 `@theme` / CSS custom properties，条件类名使用 `cn`（`clsx` + `tailwind-merge`）；禁止动态拼接不完整类名字符串（如 `` `bg-${color}-500` `` 会被扫描器裁掉）。
