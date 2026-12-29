# 异步竞态、表单、测试与渲染性能

本文配合 `react-typescript-engineering/SKILL.md` 使用。

## 1. 异步竞态取消标准写法

```ts
useEffect(() => {
  const controller = new AbortController();
  let active = true;

  setState({ status: 'loading' });
  fetchItems(query, controller.signal)
    .then((data) => {
      if (!active) return; // 防止不支持 AbortSignal 的底层 IPC 迟到覆盖
      setState({ status: 'ready', data });
    })
    .catch((err: unknown) => {
      if (!active || (err instanceof DOMException && err.name === 'AbortError')) return;
      setState({ status: 'error', error: normalizeError(err) });
    });

  return () => {
    active = false;
    controller.abort();
  };
}, [query]);
```

- 涉及写操作提交时，必须通过 `inFlight` 状态或后端幂等键防止用户连点触发重复请求。
- 错误状态应保留用户当前输入的草稿，提供一键重试，不直接清空表单。

## 2. 表单与中文输入法

- 复杂表单优先受控 Schema 校验（React Hook Form + Zod），简单 1–2 个字段直接局部 `useState` + 原生 `<form onSubmit>`。
- **IME 保护**：凡支持“回车发送/提交”的文本框，统一检测 `isComposing`、`keyCode === 229` 及 `compositionstart/end` 状态锁，避免拼音选词按回车误触发提交。
- 校验提示绑定 `aria-invalid` 与 `aria-describedby`，聚焦首个非法字段。

## 3. 测试分层与写法

- **Vitest + React Testing Library**：
  - 按用户可见行为查询：`getByRole` > `getByLabelText` > `getByText`（`data-testid` 仅作最后兜底）。
  - 模拟真实交互使用 `userEvent.setup()`，不要用 `fireEvent` 绕过焦点与键盘事件链。
  - 网络层使用 MSW 拦截真实 `fetch`，不 mock 内部私有工具函数。
  - **必测异步竞态用例**：人为让第 1 次请求晚于第 2 次返回，断言界面最终只展示第 2 次结果。
- **Playwright**：覆盖核心端到端路径（创建→编辑→搜索→取消→错误恢复）及关键可访问性扫描（`@axe-core/playwright`）。

## 4. 高频性能坑

- **重依赖隔离**：Markdown 渲染器、代码高亮、PDF.js、图表、富文本编辑器全部用 `React.lazy(() => import(...))` + `<Suspense>` 按需加载，避免打进首屏或轻量浮窗 chunk。
- **长列表**：超过 ~200–500 个复杂节点时引入虚拟列表（`@tanstack/react-virtual`），禁止一次性全量挂载 DOM。
- **避免匿名对象抖动**：未启用 React Compiler 时，传递给 `React.memo` 子组件或 Effect 依赖的回调/对象需保持引用稳定；启用 Compiler 后先查看编译报告是否跳过某组件再定向优化。
