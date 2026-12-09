# AGENTS.md

四月（Siyue）：Windows / Android 本地 AI 聊天与创作客户端，支持 Chat Completions、Responses 和 Anthropic Messages。

技术栈：Flutter / Dart、Riverpod 3（`NotifierProvider`）、原始 `sqlite3`、原始 `package:http`、`go_router`。SDK 版本以 [CI](.github/workflows/ci.yml) 和 [pubspec.yaml](pubspec.yaml) 为准。

## 按任务读取

本文件适用于整个仓库。修改文件前读取其祖先目录中的 `AGENTS.md`；跨目录任务同时读取相关领域规则。不要假设 Agent 会自动加载所有子目录文件。

| 任务 | 先读 |
| --- | --- |
| 命令、环境、日志、构建、提交或 PR | [CONTRIBUTING.md](CONTRIBUTING.md) |
| `lib/` 代码、启动与跨 feature 组合 | [lib/AGENTS.md](lib/AGENTS.md) |
| Chat、Prompt、消息树、对话历史行为 | [Chat 规则](lib/features/chat/AGENTS.md) |
| LLM 协议、工具调用与原生续接 | [LLM 规则](lib/core/llm/AGENTS.md) |
| HTTP、SSE、取消、凭据与网络日志 | [HTTP 规则](lib/core/http/AGENTS.md) |
| SQLite、schema、迁移与持久化 | [持久化规则](lib/core/persistence/AGENTS.md) |
| Sync、配对授权、Settings 交换格式 | [Sync 规则](lib/features/sync/AGENTS.md) |
| 新增、修改、删除或优化测试 | [test/AGENTS.md](test/AGENTS.md)，以及被测领域的规则 |
| 页面、组件、导航、响应式与可访问性 | [DESIGN.md](DESIGN.md) |

产品内 Agent 功能文档在 `docs/agent/`。

## 工程约定

- 优先使用内置 Patch 编辑文件。批量导入迁移与格式化使用 Dart 工具。
- `master` 受保护。每个功能或修复使用独立的 `feat/`、`fix/`、`refactor/`、`test/`、`chore/` 或 `docs/` 分支，经 PR 合入。分支描述使用 kebab-case，提交与 PR 使用简体中文 Conventional Commit。
- 版本号改为发版/打包前手动更新（直接改 `pubspec.yaml` 或运行 `scripts/bump-version.ps1`）。
- 注释和测试名称使用简体中文。注释解释原因，测试名称描述触发条件与预期行为。历史背景放在 git history 或 `docs/`。
- `lib/` 下的库使用 `package:oh_my_llm/...` 导入和导出，测试辅助文件之间使用相对路径。禁止 `part` / `part of`，大控制器可用 mixin；数据模型使用 `Equatable`。
- 对外名称为 **四月 / Siyue**，Dart 使用 `AppIdentity`。仓库、包名、产物前缀、应用 ID、存储路径、通知身份和同步/交换标识保留原值。Windows 的 `CompanyName=yuzu.shiki` 和 `ProductName=oh_my_llm` 决定持久化目录；窗口标题与 `FileDescription` 使用对外名称。
