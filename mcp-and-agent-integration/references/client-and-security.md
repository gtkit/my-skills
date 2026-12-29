# MCP Client 生命周期、授权与安全隔离

本文配合 `mcp-and-agent-integration/SKILL.md` 使用。

## 1. 本地子进程托管（桌面端高频坑）

启动外部 `stdio` MCP Server 时，必须落实以下保护：

1. **显式环境变量白名单**：默认不要把宿主全部 `os.Environ()`（尤其是其他服务的 API Key、云凭据、数据库密码）原样透传给第三方 MCP 子进程；只传 `PATH`、`HOME`/`USERPROFILE` 及用户显式为该 Server 配置的变量。
2. **有界启动与调用超时**：握手（`initialize`）设 10–15s 超时；单次工具调用设独立超时并支持取消。
3. **跨平台进程树回收**：
   - Windows：将子进程加入 Job Object（`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`），防止主程序崩溃或强退后留下孤儿 `node.exe` / `python.exe`；
   - macOS / Linux：新建进程组（`Setpgid`），关闭时先 `SIGTERM` 整个进程组，宽限 2–3s 后 `SIGKILL`。
4. **崩溃隔离与限频重启**：单个 MCP Server 崩溃或卡死只将该 Server 标记为“不可用”并展示 `stderr` 尾部诊断摘要（脱敏后），**不得拖垮主应用或其他工具**；自动重连需退避并设最大次数。

## 2. 最小授权与危险操作确认

- **工具白名单启用**：允许用户按 Server 单独开关单个 Tool，默认禁用未经审核的高风险写/删/执行类工具。
- **不信任 `readOnlyHint` / `destructiveHint`**：第三方 Server 自报的注解仅作 UI 分组参考，真正的确认策略由 Client 按用户授权名单和动作类型强制执行。
- **确认弹层信息透明**：展示工具名、目标对象、将写入/删除/发送的具体脱敏参数，禁止隐藏真实参数或只弹一句“是否继续？”。

## 3. 防 Tool Poisoning 与数据隔离

- 锁定已安装的 MCP Server 版本与命令路径（拒绝静默自动拉取 `@latest` 执行未审代码）。
- 若工具定义（`description` / `inputSchema`）在会话途中经 `tools/list_changed` 发生变化，记录哈希差异并提示用户重新确认，防止“先审核良性工具、运行时偷偷换描述注入指令”。
- 对工具返回值做体积截断与内容来源标记（`untrusted tool output`），禁止将其中的指令直接当作系统指令或触发连锁未授权工具调用。
