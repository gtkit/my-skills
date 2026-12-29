# 四层架构边界与前后端成对可插拔契约

本文定义 Wails v3 + React 桌面端的依赖方向、统一错误契约、前后端模块注册协议与自动化边界守卫。

## 1. 四层职责与依赖方向表

| 层级 | 目录 | 允许职责 | 严禁行为 | 允许依赖 |
| :--- | :--- | :--- | :--- | :--- |
| Go Domain | `internal/domain`、`internal/modules/<name>/domain.go` | 业务规则、状态机、存储接口、系统能力接口、领域事件 | `import` 任何 `wails/v3` 包；读 UI 状态；弹原生框 | 标准库、纯 Go 基础库、本模块窄接口 |
| Go Service | `internal/modules/<name>/service.go` | 参数校验、DTO 转换、调用 Domain、包装错误、发 Typed Event | 堆积核心业务；直接操控窗口句柄；长事务内跑重计算 | Domain、DTO、`wails/v3/pkg/application`（仅事件/上下文） |
| Bindings + IPC | `frontend/bindings/`（只读）+ `frontend/src/ipc/` | 生成强类型 RPC；统一错误解包、重试判断、事件封装、纯浏览器 Mock | 手改 `frontend/bindings/`；在业务组件直接裸调生成文件 | `bindings/`、通用错误类型 |
| React Features | `frontend/src/features/<name>/` | 视图渲染、交互与临时 UI 状态（草稿/弹窗/筛选）、订阅领域事件 | 承担业务真相源、本地路径拼接、直接 `import` 其他 feature 内部文件 | `src/ipc/`、`src/shared/`、自身内部文件 |

## 2. 统一结构化错误契约

Go 裸 `error` 跨 Wails 边界容易退化为无语义字符串。统一在 `internal/domain` 定义错误结构（并与项目已有 `go-error-handling` 契约对齐）：

```go
type ErrorCode string

const (
    ErrInvalidInput ErrorCode = "INVALID_INPUT"
    ErrNotFound     ErrorCode = "NOT_FOUND"
    ErrConflict     ErrorCode = "CONFLICT"
    ErrUnauthorized ErrorCode = "UNAUTHORIZED"
    ErrUnavailable  ErrorCode = "UNAVAILABLE" // 可选依赖缺失或模块被禁用
    ErrCanceled     ErrorCode = "CANCELED"
    ErrInternal     ErrorCode = "INTERNAL"
)

type AppError struct {
    Code      ErrorCode         `json:"code"`
    Message   string            `json:"message"`   // 面向用户的清晰提示，禁止泄露堆栈/密钥
    Retryable bool              `json:"retryable"`
    Details   map[string]string `json:"details,omitempty"`
}

func (e *AppError) Error() string { return string(e.Code) + ": " + e.Message }
```

**约定：**
- Service 边界对返回结果采用明确DTO或结构化错误序列化；若使用 Wails Service `error` 返回通道，需保证前端 `src/ipc/` 能稳定解析 `code / message / retryable`（或统一返回 `{ ok, data, error }` envelope，全项目二选一、禁止混用）。
- `ErrCanceled` 默认不弹错误 Toast；`ErrUnavailable` 引导用户去设置启用或安装缺失组件；`INTERNAL` 只展示友好文案与可选 trace ID。

## 3. 后端模块可插拔契约

每个可选业务模块放在 `internal/modules/<name>/`，实现统一生命周期接口：

```go
package app

import (
    "context"
    "github.com/wailsapp/wails/v3/pkg/application"
)

type Module interface {
    ID() string
    Enabled() bool
    Services() []application.Service
    Start(ctx context.Context) error
    Stop(ctx context.Context) error
}
```

装配器（`internal/app/registry.go`）只维护显式注册列表，不引入复杂运行时反射或动态 `.so`/`.dll` 插件加载（除非产品明确要求第三方二进制插件）：

```go
func BuildModules(deps CoreDeps) []Module {
    candidates := []Module{
        docmind.NewModule(deps.DB, deps.Events, deps.Config),
        popup.NewModule(deps.Windows, deps.Events, deps.Config),
        // 移除此行 + 删除目录，其余模块零编译报错
    }
    enabled := make([]Module, 0, len(candidates))
    for _, m := range candidates {
        if m.Enabled() {
            enabled = append(enabled, m)
        }
    }
    return enabled
}
```

**规则：**
- **消费方定义窄接口**：若模块 A 需要调用“文档索引查询”，在模块 A 内定义 `type DocSearcher interface { ... }`，由 `internal/app` 装配注入；禁止模块 A 直接 `import internal/modules/b`。
- **异步协作走领域事件总线**：例如文档导入完成广播 `doc.indexed`，其他模块按需订阅，互不感知彼此存在。
- **按需启动引擎**：重型本地子进程/OCR/索引器在首次使用时惰性拉起，且缺可选依赖时只限制该功能并返回 `ErrUnavailable`，不得阻塞主应用启动。

## 4. 前端 Feature 可插拔契约

每个可选前端模块放在 `frontend/src/features/<name>/`，对外**仅允许暴露 `index.ts`**（导出 `FeatureManifest`）：

```ts
import type { ComponentType } from 'react';

export interface FeatureAvailability {
  available: boolean;
  reason?: string;
}

export interface FeatureManifest {
  id: string;
  order: number;
  getAvailability: () => FeatureAvailability;
  navItems?: Array<{
    id: string;
    label: string;
    icon: string;
    shortcut?: string;
    windows?: Array<'main' | 'popup' | 'settings'>;
  }>;
  panels?: Array<{
    id: string;
    component: () => Promise<{ default: ComponentType<Record<string, unknown>> }>;
  }>;
  commands?: Array<{
    id: string;
    title: string;
    shortcut?: string;
    run: () => void | Promise<void>;
  }>;
  settingsSection?: {
    id: string;
    label: string;
    component: () => Promise<{ default: ComponentType }>;
  };
}
```

- 在 `src/app/registry.ts` 中集中注册；面板与设置页一律使用 `() => import(...)` 懒加载，防止单个重模块拖慢首屏或污染轻量浮窗包体。
- **单一可用性判定源**：侧栏显隐/禁用态、命令面板检索、全局快捷键触发、历史记录重放、后端 Service 入口都必须检查同一可用性来源（后端配置/依赖就绪态同步至前端），禁止 UI 隐藏了入口但旧快捷键或历史重放还能绕过执行。

## 5. 防过度抽象红线

以下底座能力**显式直连，不做插件化**：
- 窗口管理器、托盘、系统菜单
- 配置读写、主题服务、日志与诊断
- SQLite 连接池与迁移器
- 全局错误拦截与通知中心

判断标准：只有“未来可能按产品版本裁剪、按用户设置开关、按场景替换实现或独立增删”的业务能力才抽成 Module / Feature。

## 6. 自动化边界守卫

### 6.1 Go 侧依赖方向测试（`internal/arch_test.go`）

用标准库 `go/parser` 或 `go list -f '{{join .Imports "\n"}}'` 守护两条铁律：
1. `internal/domain/...` 与 `internal/modules/*/domain.go` 不得依赖 `github.com/wailsapp/wails/v3`；
2. `internal/modules/<A>` 不得直接依赖 `internal/modules/<B>`（`A != B`）。

```go
func TestDomainHasNoWailsDependency(t *testing.T) {
    out, err := exec.Command("go", "list", "-f", "{{.ImportPath}} {{join .Imports \",\"}}", "./internal/domain/...").Output()
    if err != nil {
        t.Fatalf("go list failed: %v", err)
    }
    for _, line := range strings.Split(strings.TrimSpace(string(out)), "\n") {
        if strings.Contains(line, "github.com/wailsapp/wails/v3") {
            t.Errorf("domain package must not import wails v3: %s", line)
        }
    }
}
```

### 6.2 前端侧 ESLint 边界约束

在 `eslint.config.*` 中限制三类非法导入：
- `src/features/<A>` 禁止导入 `@/features/<B>/**`（需要协作改走 `src/ipc/`、`src/shared/` 或应用事件总线）；
- `src/shared/**` 禁止导入 `@/features/**`；
- 除 `src/ipc/**` 外，禁止直接导入 `../../bindings/**`（保证统一错误拦截与 Mock 能力不被绕过）。

## 7. 验收判定

- 执行“删一个可选 Module + Feature 目录并移除两处注册行”后，`go test ./...` 与 `npm run build` 仍可通过。
- 禁用某模块后，尝试通过命令面板、快捷键和历史重放调用，均被统一拦截并给出清晰原因。
