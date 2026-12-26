# AI RAM Business & Architecture Truth

AI RAM is a native macOS desktop app and bundled CLI (`AI RAM.app` + `ai-ram`) for orchestrating local AI agent work streams, inspecting live worker telemetry, and maintaining a tactical terminal board — built in a single language (Swift 6, macOS 13+, zero external dependencies) following the Voxray standard.

## Core Invariants

1. **Single-language, single-package, zero external dependencies:**
   - One SwiftPM package (`Package.swift`, Swift 6.0) producing:
     - `AIRamCore` — shared domain models, monotonic RFC 9562 `UUIDv7`, SQLite WAL storage, live telemetry/journal parser, and built-in stdio MCP server.
     - `AIRamApp` — native SwiftUI macOS desktop app calling `AIRamCore` directly in-process (zero subprocesses for board reads or writes).
     - `ai-ram` (`AIRamCLI`) — native CLI executable bundled inside `AI RAM.app/Contents/MacOS/ai-ram` and linked at `~/.local/bin/ai-ram`.
     - `AIRamCoreTests` — automated XCTest suite covering UUIDv7 monotonicity, projects/streams/tasks, per-project `#seq`, telemetry, 5 client journals, concurrent WAL access, tactical board, the board rules, updating an older board, and all MCP tools (including a strict `<= 3,600` compact byte schema guard).
2. **Clean UUIDv7 relational identity & one unified home (`~/.ai-ram/`):**
   - The selected database owns the flat project list. A name is enough to create a project, including one with no streams or tasks. The original `hop_key` column preserves stable keys for existing boards. Worker sessions record their working directory at bind time and validate its identity on subsequent work.
   - Overridable via `AI_RAM_HOME` (or per-DB `AI_RAM_DB`, `AI_RAM_TACTICAL_DB`, `--db`, `--board-db`, `--tactical-db`).
   - Primary database: `~/.ai-ram/board.db` (`AIFL` schema) — normalized `projects`, `streams`, `tasks` (UUIDv7 PK + per-project unique `seq` `#1, #2, #3`), `members`, `reports`, `worker_thoughts`, and `agent_bindings`. Zero prefixed IDs (`P-`/`M-`/`A-`).
   - Tactical terminal database: `~/.ai-ram/tactical.db` (`AIBD` schema).
   - Until 0.4.1 the app was called AI Board. `ai-ram move-home` swaps `~/.ai-board` with a link in one system call and never copies, because running MCP servers keep the database open and session bindings hold its inode. Names inside the data stay: `board.db`, both application IDs and the key `ai-board/no-repository`.
   - Private permissions (`0700` home directory, `0600` database files) with `O_NOFOLLOW` open protection.
   - Safe non-destructive migration of legacy tactical DB via `ai-ram import-legacy` or 1-click **Import ~/.toolbelt DBs** in Settings (SQLite Online Backup API + `PRAGMA integrity_check`, source files untouched).
3. **Instant App ↔ CLI/MCP synchronization:**
   - Every write in `PipeStore` or `WorkerTelemetryService` broadcasts `com.rotorex.airam.boardChanged` over macOS `DistributedNotificationCenter`.
   - `AI RAM.app` observes the notification with leak-free token cleanup (`NotificationObserverBag`) and refreshes the active snapshot immediately.
4. **Crash-safe, lock-safe SQLite WAL storage:**
   - Every connection uses WAL mode, 5 s busy timeout, foreign keys, `sqlite3_close_v2`, and rollback-safe `BEGIN IMMEDIATE` write transactions.
   - `safeBackup` checkpoints WAL cleanly, verifies `PRAGMA integrity_check == ok`, and atomically renames into place with `F_FULLFSYNC` directory sync.
5. **Real-time worker visibility without leaking raw output or slowing hooks:**
   - `ai-ram agent pulse` is fail-open, never creates missing databases, performs zero writes for non-board sessions (~8.7 ms cold-start CLI), and never runs recursive filesystem scans on the hot hook path (~11.9 ms bound worker).
   - On-demand `agent peek` and `AI RAM.app` incrementally tail local client journals (`claude`, `codex`, `kimi`, `qwen`, `antigravity`) with a 64 KB cap per turn, stripping all raw tool stdout/stderr, capping rolling thoughts at 100 entries per worker, and deduplicating by SHA-256 `source_hash`.
6. **Built-in zero-dependency stdio MCP server (`ai-ram mcp`):**
   - Exposes the tool `ram` for the task list in the window (`<= 900` compact bytes) and 4 compact action-dispatched tools (`ram_session`, `ram_tasks`, `ram_worker`, `ram_tactical`) covering projects, streams, tasks (UUIDv7 or `#seq`), live worker visibility, and the tactical board over newline-delimited JSON-RPC 2.0 stdio — strictly `<= 3,600` compact bytes (`<= 4,000` bytes spaced / `<= 1,000` tokens), with explicit schemas, MCP annotations, silent notifications, and strict unknown-argument rejection.
7. **One set of rules for the task list:**
   - The window, `ai-ram task` and the MCP tool `ram` change tasks only through `PipeStore+Board.swift`, which asks `BoardRules.swift`. A rule lives there once: a description is written once, additions are numbered and taken separately, an addition returns a task from review or done to to-do, only the person starts a draft, marks a task done or hides it, a hidden task is listed only on request and changes only through reports on work under way, tasks without a repository have their own project.
   - No binding. An agent signs the log with `--as`, `AI_RAM_ACTOR` or the session id of its client. The signature is a label and not a proof of identity.
   - The stream commands keep their own older behaviour on the same rows.
   - Changes to `board.db` only add tables and columns, and `user_version` stays 1: older versions refuse any other number, and they run next to newer ones on the same file. An older board is updated only on an explicit request.
8. **Self-contained local distribution:**
   - Single macOS bundle (`scripts/bundle-app.sh` → `dist.noindex/AI RAM.app` containing both `AI RAM` and `ai-ram`, codesigned and verified).
   - `make install-local` installs `/Applications/AI RAM.app` via `ditto`, verifies the signature, and symlinks `~/.local/bin/ai-ram -> /Applications/AI RAM.app/Contents/MacOS/ai-ram`.
