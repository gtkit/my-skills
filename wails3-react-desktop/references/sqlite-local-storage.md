# SQLite 本地存储、并发防锁库与跨平台编译

本文规范多窗桌面端（如本地知识库、会话历史、文档索引、设置持久化）使用 SQLite 的驱动选型、并发模型、数据路径与迁移策略。

## 1. 驱动选型与交叉编译策略

项目以 **Windows 为主交付目标、macOS 为日常开发环境**，SQLite 驱动选择直接决定构建复杂度：

| 方案 | 优点 | 代价与约束 | 适用场景 |
| :--- | :--- | :--- | :--- |
| **`modernc.org/sqlite`（默认推荐）** | 纯 Go 实现，**零 CGO**；macOS 上可直接交叉编译出 Windows 可执行文件；支持 FTS5 全文检索（按版本核实） | 写入吞吐略低于 C 版 SQLite，桌面端单机场景完全富余 | 绝大多数桌面端（对话历史、配置、知识库元数据、FTS5 全文搜索） |
| `mattn/go-sqlite3`（CGO，按需） | 原生 C 性能，方便静态/动态挂载 `sqlite-vec` 等 C 扩展 | **需要 CGO + MinGW/MSVC 工具链**；在 macOS 上交叉编译 Windows 易踩链接坑 | 明确依赖 C 扩展且已把 Windows 打包收口到 Windows 构建机 / CI |

**红线**：
- 未经明确需求确认，**禁止默认引入 CGO 版 SQLite 驱动**破坏本地跨平台开发与构建体验。
- 若使用 `database/sql` + `sqlc`（推荐，零运行时反射开销、编译期发现字段错误）或轻量手写 Repository，保持 SQL 层完全收敛在 `internal/storage/` 与模块 repository，不把 `*sql.DB` 泄漏到 Service 或 Frontend。

## 2. 防 `SQLITE_BUSY` 并发模型

多窗读取 + 后台文档解析/入库写入是最容易触发 `SQLITE_BUSY (database is locked)` 的场景，必须落实三项机制：

### 2.1 初始化必备 PRAGMA

每个数据库连接（读写均须通过 DSN `_pragma` 或连接初始化钩子生效，**不能只对池中某一条连接 `Exec`**）必须开启：

- `journal_mode=WAL`（读写并发、崩溃恢复更稳，持久化在库文件）
- `busy_timeout=5000`（锁竞争时等待 5s 再报错，而非立刻失败）
- `foreign_keys=ON`（SQLite 默认关闭外键约束，必须每条连接显式开启）
- `synchronous=NORMAL`（WAL 模式下兼顾性能与掉电安全）
- `temp_store=MEMORY`（排序/临时表走内存）

> 使用 `modernc.org/sqlite` 时通过 DSN 参数设置（如 `?_pragma=busy_timeout(5000)&_pragma=journal_mode(WAL)&_pragma=foreign_keys(1)&_pragma=synchronous(NORMAL)`），确保连接池新建的每条连接都自动带上这些选项。

### 2.2 读写池分离（单写多读）

同一 `.db` 文件拆分为两个 `*sql.DB` 实例：

- **写池（`writer`）**：`SetMaxOpenConns(1)`、`SetMaxIdleConns(1)`，进程内彻底串行化写事务，根治同进程写写冲突。
- **读池（`reader`）**：`SetMaxOpenConns(min(4, max(2, runtime.NumCPU())))`，只读查询可附带 `query_only=1`（DSN 参数）防止误写，多窗口并发读取不被写事务阻塞。
- 仅在 WAL 模式下开启双池；内存测试库（`:memory:`）或单测复用单连接（`MaxOpenConns(1)`）。

### 2.3 短事务原则

- **重计算移出事务**：文档读取、OCR、Markdown 分块、LLM Embedding 网络请求、JSON 大对象编码一律放在事务**外部**完成。
- **批量短写**：事务内只做预编译语句批量 `INSERT/UPDATE`（如每 200–500 条分批提交），避免长写事务饿死其他写操作或导致 WAL 文件无限膨胀。
- 写事务内严禁调用外部 HTTP、Wails Event 同步回调或阻塞通道。

## 3. 数据目录与权限红线

- **严禁将 `.db`、WAL、缓存或用户上传文档放在可执行文件同目录**：Windows 安装到 `C:\Program Files\...` 后普通用户没有写权限。
- 统一通过标准库解析：
  - **持久化数据（DB、配置、用户资产）**：`os.UserConfigDir()` + `<AppName>/data/`（Windows `%APPDATA%\<AppName>\data\`，macOS `~/Library/Application Support/<AppName>/data/`）。
  - **可重建缓存（缩略图、解析临时文件、向量缓存）**：`os.UserCacheDir()` + `<AppName>/`。
- 启动时 `os.MkdirAll(dir, 0o700)` 建目录；日志与错误文案不直接打印敏感用户文档内容。
- **跨平台单实例保护**：同一数据目录同时只能有一个应用主进程打开 DB，启动时结合单实例锁（Wails v3 SingleInstance / OS 文件锁）避免双开写坏或反复锁库。

## 4. 版本化迁移与热备份

- 迁移 SQL 文件通过 `//go:embed migrations/*.sql` 内嵌进二进制，按序号严格递增且幂等记录到 `schema_migrations` 表（或使用 `PRAGMA user_version`）。
- **只允许向前增量迁移**，严禁直接修改已发布版本的迁移文件。
- 涉及破坏性表结构变更（删列、重建表、大版本升级）前，先使用 `VACUUM INTO '<backup_path>'` 生成一致性快照备份（保留最近 2–3 份），避免直接 `os.Rename` / 复制运行中的 `.db` 漏掉 `-wal` / `-shm` 导致备份损坏。
- 涉及全文搜索索引（FTS5）同步时，使用触发器或同一写事务内双写，防止主表与索引表漂移。

## 5. 优雅关闭与 Windows 文件锁

在 `ServiceShutdown()` 中严格按顺序收敛：
1. 通知后台索引/同步 worker 停止投递新写任务，等待活跃写事务完成（带超时）。
2. 关闭 `reader` 池。
3. 在 `writer` 池执行 `PRAGMA wal_checkpoint(TRUNCATE);`（忽略忙超时错误并记录告警日志，不阻塞退出超过 2s）。
4. 关闭 `writer` 池。

> Windows 环境下，**未关闭的 `.db` / `-wal` / `-shm` 或附件句柄无法被删除、覆盖或替换**，数据恢复/导入/重置操作前必须先完整关闭读写池。
