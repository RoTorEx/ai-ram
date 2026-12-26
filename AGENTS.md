# AI RAM

AI RAM is a single-package Swift 6 macOS application and bundled CLI (`AI RAM.app` + `ai-ram`) with zero external dependencies, backing two local SQLite boards under `~/.ai-ram/` (`AI_RAM_HOME`):

1. **AI RAM (`~/.ai-ram/board.db`, `AIFL` UUIDv7 relational schema):** Database-owned projects (`projects`), work streams (`streams`), project-level and stream-level tasks (`tasks` with UUIDv7 PK + per-project `#seq`), named orchestrator/worker sessions (`members`, `agent_bindings`), task reports (`reports`), live worker telemetry & sanitized thought feeds (`worker_thoughts`), built-in zero-dependency stdio MCP server (`ai-ram mcp`), multi-location database discovery, live `DistributedNotificationCenter` sync, and the native SwiftUI window.
   - Core library (`Sources/AIRamCore/`):
     - `Config/AIRamPaths.swift` — unified `~/.ai-ram/` home (`board.db` + `tactical.db`), bundled CLI & symlink paths
     - `Runtime/AIRamRuntime.swift` — version metadata, monotonic RFC 9562 `UUIDv7`, `DistributedNotificationCenter` IPC, time helpers, leak-free subprocess runner, SHA-256 hashing
     - `Domain/{PipeDomain,TelemetryDomain,TacticalDomain}.swift` — `Sendable` DDD models
     - `Storage/{FileSync,SQLiteConnection,PipeStore,TacticalStore}.swift` — WAL SQLite repositories & Online Backup API migration
     - `Telemetry/{JournalParser,WorkerTelemetryService}.swift` — 5-client incremental JSONL tail parser & fast-path `pulse`/`peek`
     - `Domain/{BoardRules,BoardDomain}.swift`, `Storage/PipeStore+Board.swift`, `MCP/BoardCommand.swift` — the task list of the window: its rules (in `BoardRules` only), storage, and the verbs shared by `ai-ram task` and the MCP tool `ram`
     - `MCP/AIRamMCPServer.swift` — `ram` plus the compact 4-tool (`<= 3,600` compact bytes) zero-dependency stdio JSON-RPC 2.0 MCP server
   - Native desktop app (`Sources/AIRamApp/`): calls `AIRamCore` directly in-process.
   - Bundled CLI (`Sources/AIRamCLI/main.swift`): shipped at `AI RAM.app/Contents/MacOS/ai-ram` and symlinked at `~/.local/bin/ai-ram`.
   - Architecture truth: [BUSINESS.md](BUSINESS.md), quick start: [docs/agent-pipes-quickstart.md](docs/agent-pipes-quickstart.md), window boards: [design/README.md](design/README.md).
2. **Terminal & Quick Look tactical board (`~/.ai-ram/tactical.db`, `AIBD` schema):** hierarchical task/feature/business status tables and atomic Quick Look exports (`TacticalStore.swift`).

## Verification and local installs

- Run `make check` to execute `swift build` and the full `AIRamCoreTests` XCTest suite against temporary databases.
- Run `make app` to build and sign `dist.noindex/AI RAM.app` (bundling both `AI RAM` and `ai-ram`).
- Run `make install-local` to install `/Applications/AI RAM.app` and symlink `~/.local/bin/ai-ram`.
- Run `make reinstall` to verify, build, sign, and install locally in one step.
- Keep the former name AI Board only where it is needed: `HomeMove`, `AIRamPaths.setting`, `AIRamIPC.formerNotificationName`, `BoardPreferences.takeOverFormerName`, stored keys, old changelog entries and dated reports. "Board" on its own means the task list.
- Run `ai-ram import-legacy` to safely copy legacy `~/.toolbelt/ai-board/board.db` into `~/.ai-ram/tactical.db` without mutating the source file.
- Run `scripts/demo-board.py` after `make app` to open the built app under another identity on a made-up board.
- Always use a disposable `--db` or `AI_RAM_HOME` for demonstrations and manual tests; never write test data to the user's default `~/.ai-ram/` databases.
