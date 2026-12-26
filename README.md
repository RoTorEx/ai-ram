# AI RAM

AI RAM is a local macOS app for coordinating work across coding agents.
Group tasks into project streams, see which session needs attention and
review completed work. The native app, command line and [MCP server](#built-in-mcp-server-ai-ram-mcp)
share local SQLite storage. Until version 0.4.1 it was called AI Board.

## Try a temporary board

With macOS 13+, Git and a Swift 6 toolchain, build the CLI and capture one
idea in a separate directory.

```sh
git clone https://github.com/RoTorEx/ai-ram.git
cd ai-ram
swift build --product ai-ram
(
  board="$(mktemp -d)" || exit 1
  export AI_RAM_HOME="$board"
  id=$(.build/debug/ai-ram add "Review the onboarding demo") || exit 1
  .build/debug/ai-ram show "$id"
)
```

The last command shows the new item. The subshell keeps the temporary
board separate from your usual one. [Install the app](#installation) for the
desktop window, or see [Agent CLI](#agent-cli) for project handoffs.

**Agents** carry out those requests with `add`, `set`, `done`, `archive` and `export`. Supply the structured flags yourself, including `--actor`, `--evidence`, `--next`, `--ref` and `--brief-path`. Give the user the updated item or Quick Look file.

## Installation

```sh
make check
make install-local
```

This compiles both `AI RAM` (SwiftUI app) and `ai-ram` (native CLI) in release mode, assembles and signs `dist.noindex/AI RAM.app`, installs `/Applications/AI RAM.app`, and symlinks `~/.local/bin/ai-ram -> /Applications/AI RAM.app/Contents/MacOS/ai-ram`.

Databases live in one unified home directory: `~/.ai-ram/` (`board.db` for the desktop app, projects/streams/tasks with RFC 9562 UUIDv7 keys, and live worker telemetry; `tactical.db` for the terminal tactical board). Override the home directory with `AI_RAM_HOME`, or target individual databases with `AI_RAM_DB`, `AI_RAM_TACTICAL_DB`, `--db PATH`, `--board-db PATH`, or `--tactical-db PATH`.

Upgrading from an older `~/.toolbelt/ai-board/` tactical database? Run `ai-ram import-legacy` (or click **Import ~/.toolbelt DBs** in **Settings**) to safely copy `board.db` into `~/.ai-ram/tactical.db` via SQLite's Online Backup API with `PRAGMA integrity_check` while leaving the original file untouched.

`ai-ram -V`, `--version`, and `version` report the native binary version.

### Upgrading from AI Board

The app, the command `ai-board` and the MCP server were renamed to **AI RAM** and `ai-ram`. After `make install-local`:

```sh
ai-ram move-home
```

This renames `~/.ai-board` to `~/.ai-ram` in one step and leaves a link under the old name. Nothing is copied, so programs that already have the database open keep working on the same files. Repeating it does nothing, `ai-ram move-home --back` takes it back, and until you run it `ai-ram` uses `~/.ai-board`. If both folders exist it stops and changes nothing.

Then register `ai-ram` in your MCP clients instead of `ai-board`. The tools `board`, `board_session`, `board_tasks`, `board_worker` and `board_tactical` are now `ram`, `ram_session`, `ram_tasks`, `ram_worker` and `ram_tactical`. When no program from before the rename is running, delete `/Applications/AI Board.app`, `~/.local/bin/ai-board` and the link `~/.ai-board`.

The variables `AI_BOARD_HOME`, `AI_BOARD_DB`, `AI_BOARD_TACTICAL_DB` and `AI_BOARD_ACTOR` are still read when their `AI_RAM_` form is not set. The database files keep their names and format.

## Release

Set `APP_VERSION` in `Config/AppIdentity.xcconfig`, update `CHANGELOG.md`, verify `make check`, and push the approved `vX.Y.Z` tag. The GitHub Actions release workflow builds and signs `AI RAM.app` (containing both the GUI and `ai-ram` CLI), packages `AI-RAM-vX.Y.Z-macos-aarch64.zip` with a `.sha256` checksum, runs signature and CLI version smoke checks, and publishes the release.

## Work and handoff

```sh
export AI_RAM_ACTOR=Opus
ai-ram add "Home layers" --id F-136 --project tracker --owner Opus --status ready \
  --ref EX-136 --brief-path ~/Desktop/original-brief.md --target "iPhone 13 mini"
ai-ram next --project tracker --owner Opus
ai-ram set F-136 --status in_progress --next "Opus: check the edit controls on the candidate build" --actor Opus
ai-ram add "Check the edit controls" --id G-1 --level task --parent F-136 --project tracker --owner Opus
ai-ram done G-1 --verified --evidence "Edit controls exercised on the candidate device" --actor Opus
ai-ram log --since 1h --project tracker
```

`add` accepts a positional title or `--title`. New items default to project `inbox`, level `feature`, status `planned`, priority 2 and owner `user`. Without `--id`, each writer reserves the next `B-01`, `B-02`, … inside its transaction. `--actor` or `AI_RAM_ACTOR` names the person or client performing a write and defaults to `user`. `--owner` names the person or client responsible for the work.

`set` accepts the same item fields. Repeat `--evidence` or `--next` to append notes. `--clear-next --next "..."` replaces the current steps while retaining the event history. Clear optional metadata with an empty value, for example `--parent ''`. Use `done` for a delivered result and `done --verified` for acceptance on the named target and candidate. Reopening an item via `set --status recheck` clears its completion time. Each project owns its acceptance criteria.

## Views

- `ai-ram` shows up to five items needing user attention, a pulse for every active project and three footer counts. `--all` opens the full attention list. Blocked, to-agree and waiting items qualify under any owner. Ready, in-progress and recheck items assigned to `user` also qualify. Existing databases continue to recognize their original default owner for attention and agent counts. Saved owners and event history retain their original labels.
- `ai-ram PROJECT` or `ai-ram list --project PROJECT --zoom features` shows features and standalone tasks. Child tasks appear on their parent's detail view. A project's name can match a command when passed with `--project`.
- `ai-ram show ID` includes the owner, reference, brief path, session tag, target, timestamps, children and eight latest events. Archived items can still be opened by ID.
- `ai-ram business` or `ai-ram --zoom business` shows business initiatives. A business item may span features in different projects. Each child task belongs to its feature's project.
- `ai-ram next` chooses the highest-priority ready item matching the optional project and owner. It displays the brief and reference. Picking up work is an explicit `set`.
- `ai-ram log --since 1h` shows the actors and changes. Times display in Europe/Warsaw. Stored timestamps use UTC. Relative filters accept minutes, hours, days or weeks and absolute filters accept ISO dates and times.

Rows sort by status, priority (1 first), and ID. A parent counts its directly completed or verified children, including archived children. A leaf counts evidence out of all evidence and next notes. Override a leaf's counts with `--milestones 2/3`, or return to `--milestones auto`.

The pulse counts completed leaf items out of the project's leaf items. Archived completions remain in that total. The agent count is the number of distinct assigned owners with work in progress or recheck, excluding the user and the reserved owner `Unassigned`. AI Fleet owns process liveness. The footer counts currently completed items whose completion falls on today's Warsaw date, archived items and distinct items changed in the last hour.

## Exports and archive

```sh
ai-ram render --project tracker --out ~/Desktop/tracker.txt
ai-ram render --id F-136 --md
ai-ram export add tracker-plan --project tracker --out ~/Desktop/tracker.txt
ai-ram export list
ai-ram archive F-136
ai-ram archive --project tracker --before 1d
ai-ram export rm tracker-plan
```

An explicit archive keeps the item and history. Bulk archive selects completed items older than the cutoff (default one day). `export rm` unregisters a file and leaves its last rendered contents in place. Use `--md` for a fenced text block.

Writes use SQLite WAL, a five-second busy timeout, foreign keys and serialized read-modify-write transactions. Each item mutation and its event commit together. After a successful write, each registered view is rendered from current committed state under the writer lock and replaced atomically. A reader sees one complete version of a file. If publication fails or the process stops between commit and refresh, restore access to the target directory and run `ai-ram export refresh`. Replaying an item mutation can duplicate notes.

The default tactical database is `~/.ai-ram/tactical.db` (overridable via `AI_RAM_HOME`, `AI_RAM_TACTICAL_DB`, or `--tactical-db PATH`). Its directory is private (0700) and the DB and exports use 0600. The selected parent directory of an existing custom path keeps its permissions. A shared board requires each participating client to have filesystem access to that directory, including SQLite's WAL and SHM files. The application stores references to external issues and raw briefs. It makes no network requests.

On macOS, Gemini CLI 0.71.1 with Seatbelt enabled needs the board directory in its sandbox settings to open the default database. In a profile that uses the object form of `tools.sandbox`, keep `enabled` set to `true` and add the absolute board directory to `allowedPaths`. Start Gemini using that profile. Passing `--sandbox` on this version overrides the settings object. For a project-local board, pass `--db` with a path inside the writable workspace.

Tables target a monospace font with one-cell ambiguous characters and two-cell emoji presentation. The renderer keeps combining marks, emoji modifiers, flags, keycaps and joined emoji together. Eight-cell tab stops after fallback glyphs align borders in plain text. Fenced Markdown expands these stops to spaces. The project view fits in 117 terminal columns. Window size, font choice and a terminal's ambiguous-width setting control the final display.

## Desktop app

On macOS 13+ with Xcode command-line tools, build, verify, and install `/Applications/AI RAM.app` + `~/.local/bin/ai-ram` in one command:

```sh
make reinstall
```

Set `INSTALL_DIR="$HOME/Applications"` to install for your user account instead. Use `make app` to build a signed standalone bundle in `dist.noindex/AI RAM.app` without installing it.

The app reads and writes directly through `AIRamCore` in-process (zero Python or subprocess writes) and syncs instantly with CLI and MCP mutations via `DistributedNotificationCenter`.

The window is a list of tasks on this Mac. Click a task and it opens beside the list with two tabs: **Task** says what was asked and what came of it, **Activity** is the log.

- **All projects** chooses one project or creates one. The button next to it filters by status and by additions that wait for an agent.
- **New** (`⌘N`) writes a draft. Move it to **To-do** when an agent may take it.
- **Add to this task** when something is missing. The description never changes. Every addition has its own number, such as `O-15.2`, and an agent can take it on its own. An addition to a task in review or done returns the task to **To-do**.
- Drag a task, an addition or the key into a terminal or chat: it types `ai-ram task show UUID`. Click the key to copy the UUID.
- **Search** (`⌘F`, or in the filter menu) looks at titles, keys, descriptions and additions, in the chosen project or in all of them, together with the filter. Done tasks are found too.
- **Hide** takes a task out of the list, the search and the counts. It is in the status menu of an open task and in the context menu of a row. **Undo** (`⌘Z`) is offered right after. **Hidden tasks** in the filter menu shows them and **Unhide** brings them back. The window never deletes a task.
- To hide several, `⌘`-click or `⇧`-click them, or list what you want with the filter and press `⌘A`.
- **Escape** closes the latest thing first: a menu, a field, a selection, the task, the search.

| | Person at the window | Agent, with `ai-ram task` or the MCP tool `ram` |
| --- | --- | --- |
| Create a task, add to a task | Yes | Yes, a new task is a draft |
| Start a draft | Yes | No |
| Hide and unhide a task | Yes | No, and hidden tasks are listed only with `--hidden` |
| Move a task to done | Yes, when every addition is finished | No, only to review |

A hidden task keeps its status, additions and log. Nobody can take it, add to it or move it. When an agent is already working on it, its reports still arrive, the answer tells it that the task was hidden, and the task stays hidden.

The stream and tactical commands work as before and do not know these rules: they still list, claim and delete tasks, hidden ones too. Streams, sessions and live thoughts are available from the command line and MCP and are no longer shown in the window.

### A board made by an older version

The window and `ai-ram task` read it as it is. To change it, click **Update this board** once, or run `ai-ram task upgrade`. This adds the tables `task_additions` and `task_events` and the columns `projects.repo_path` and `tasks.hidden_at` in one transaction. It changes no existing row and keeps the schema version, so an older app, CLI or MCP server can keep running on the same file. There is no command that takes the tables out again. An older version ignores them: it does not show additions, it still shows hidden tasks, and deleting a task there deletes its additions too.

### Try it without touching your board

```sh
make app && scripts/demo-board.py
```

This opens a copy of the app under another name on a made-up board in a temporary folder, and prints the command for the agent's side.

**Waiting for work** means a CLI process has registered a bounded wait. A queued task with **Needs a nudge** can be collected the next time the agent checks its stream. **Task claimed** describes the recorded claim. A worker can explicitly recover its running task after a restart. After checking the effects of the prior attempt, an orchestrator can requeue it. A delayed report or retry for an older attempt cannot change the new one.

The desktop app and bundled CLI store projects, streams, tasks, reports, and live telemetry in `~/.ai-ram/board.db` (overridable via `AI_RAM_HOME`, `AI_RAM_DB`, `--board-db`, or `--db`). The app lists the default database, the active database and saved custom paths so you can switch databases in **Settings** (`⌘,`). **Settings** also includes one-click **Link CLI** (`~/.local/bin/ai-ram -> /Applications/AI RAM.app/Contents/MacOS/ai-ram`) and **Import ~/.toolbelt DBs** for legacy tactical databases. For a test window, run `open -na "dist.noindex/AI RAM.app" --args --db /absolute/path/to/test-board.db`. Every session in the workflow needs write access to that database and its SQLite sidecars.

The database stores normalized UUIDv7 primary and foreign keys across `projects`, `streams`, `tasks`, `members`, `reports`, `worker_thoughts`, and `agent_bindings`. Projects need only a name. Existing database records keep their UUIDs and keys. Entries that only existed in the external catalog are excluded. Open a separate database through Settings if needed.

## Agent CLI

For setup, direct session assignment, and terminal examples, see the [pipe quick start](docs/agent-pipes-quickstart.md).

The bundled native CLI (`ai-ram`, symlinked at `~/.local/bin/ai-ram -> /Applications/AI RAM.app/Contents/MacOS/ai-ram`) includes `ai-ram agent` and a built-in zero-dependency stdio MCP server (`ai-ram mcp`). For the task list in the window an agent needs no session: `ai-ram task` prints its commands. An agent can use the CLI with or without the desktop window open. Check with `ai-ram --help`.

Create and list projects from the terminal with `ai-ram stream create-project "Research"` and `ai-ram stream projects`. The latter returns the same projects as `ai-ram agent projects`. Use the returned `id` to target the project. Existing `stream ensure-project KEY` scripts remain idempotent. The legacy JSON field `hop_key` is an alias for `key`. The external catalog flag, error, availability and checkout path fields have been removed.

### Built-in MCP server (`ai-ram mcp`)

Register `/Users/<you>/.local/bin/ai-ram` with args `["mcp"]` in any MCP client. The server exposes `ram`, the task list in the window (`action`: `projects | project | list | add | show | take | report | amend | status`), and **4 compact action-dispatched tools** for streams and the tactical board (`<= 4,000` bytes / `<= 1,000` tokens total schema footprint):

- `ram_session` — `action`: `bind | status | take | resume | create_stream` (pass any Project or Stream UUIDv7 via `target`)
- `ram_tasks` — `action`: `assign | move | edit | set_readiness | request_changes | set_status | delete | report | reports` (accepts task UUIDv7 or per-project `#seq`; supports Project Inbox creation and moving non-running tasks across streams)
- `ram_worker` — `action`: `status | thoughts` (live BUSY/IDLE/UNKNOWN verdict and incremental sanitized thought feed; strictly no raw tool stdout)
- `ram_tactical` — `action`: `overview | add | set | done | archive` (tactical `tactical.db`)

Bind to a project or stream already in the selected database. Start a worker in its intended working directory or pass `--checkout PATH`. The session records the directory and its filesystem identity. Check the initial directory yourself because the project has no stored path. The agent keeps the returned AI RAM `session` handle for later turns. The optional external `--session-id` identifies the terminal session on the board. When omitted, the board uses the initial binding handle. To reconnect, use the saved handle or bind with the same vendor and session ID.

```sh
ai-ram agent bind --target "$STREAM_UUID" --role worker --vendor Codex --session-name "Tracker checks"
ai-ram agent status A-...
ai-ram agent take A-... --wait 60
ai-ram agent report A-... 42.1 progress --text 'Verified the candidate build.'
ai-ram agent report A-... 42.1 done --for-review --file evidence.md
```

Replace `A-...` with the returned session and `42.1` with the actual receipt from `take` or `resume`. `status` checks without taking work. `take` defaults to an immediate check, or waits up to 300 seconds when requested. A wait can receive the next task during an active turn. After an idle result, ask the agent to check its track again to start another turn. Use `resume` to recover an in-flight attempt explicitly. A done report with `--for-review` moves the task to **Waiting for Review**.

An orchestrator can bind by project or stream UUID. Use the same request key on a repeated request for the same intended assignment. Use a fresh key for a new assignment, including one with identical text.

```sh
ai-ram agent projects
ai-ram agent bind --target "$STREAM_UUID" --role orchestrator --vendor Opus --session-name "Tracker planning"
ai-ram agent bind --target "$PROJECT_UUID" --vendor Opus --session-name "Tracker planning"
ai-ram agent status A-...
ai-ram agent assign A-... "Build verification" "Check the candidate" --request build-42 --file brief.md
ai-ram agent tasks A-... "Build verification"
ai-ram agent task A-... 42
ai-ram agent reports A-... "Build verification" --after 0
ai-ram agent peek A-... M-... --after 0 --limit 10
ai-ram agent retry A-... "Build verification" 42.1
```

### Live worker visibility (`agent pulse` & `agent peek`)

AI RAM tracks incremental worker activity in `board.db` (`members` live telemetry columns plus the bounded `worker_thoughts` table) without worker LLM token cost, without a background polling daemon, and without ever storing raw tool stdout/stderr:

- Client hooks call `ai-ram agent pulse --session-id ID --event pre_tool|post_tool|stop [--tool NAME] [--status ok|error] [--journal PATH]`. Non-board sessions exit immediately with zero writes.
- Orchestrators and operators inspect live progress with `ai-ram agent peek [SESSION] <MEMBER_OR_SESSION_OR_TASK> [--after CURSOR] [--limit 10]`. `peek` refreshes incrementally from the worker's client JSONL journal tail (Claude, Codex, Kimi, Qwen, Antigravity — max 64 KB per tail step, stripping all raw tool outputs) and returns `{verdict: "BUSY"|"IDLE"|"UNKNOWN", live_state, active_tool, last_activity_at, seconds_since_update, latest_cursor, thoughts}`.
- `ai-ram agent status` and `ai-ram agent reports` also surface each active worker's `live_state`, `active_tool`, and `last_activity_at`.

## Built-in MCP server (`ai-ram mcp`)

AI RAM ships a zero-dependency, newline-delimited JSON-RPC 2.0 stdio MCP server built directly into the packaged `ai-ram` executable:

```sh
ai-ram mcp
```

It resolves `board.db` and `tactical.db` from `--board-db` / `--tactical-db` / `--db`, the environment (`AI_RAM_DB`, `AI_RAM_TACTICAL_DB`, `AI_RAM_HOME`), or `~/.ai-ram/`. All diagnostics go strictly to `stderr`; `stdout` emits only valid JSON-RPC 2.0 frames and exits `0` on EOF.

Register the stable installed launcher in any MCP-capable client (Claude Code, Codex, Qwen Code, Kimi Code, Antigravity, Cursor):

```json
{
  "mcpServers": {
    "ai-ram": {
      "command": "/Users/<you>/.local/bin/ai-ram",
      "args": ["mcp"]
    }
  }
}
```

Never register a temporary build path. The tools are listed [above](#built-in-mcp-server-ai-ram-mcp).

To prepare work for later, save it with `--draft` and mark it ready when the instructions are approved. A title is enough to save a draft. Marking it ready requires instructions and puts it at the end of the ready queue. The original task ID stays the same.

```sh
ai-ram agent assign A-... "Build verification" "Check the candidate" --request build-42 --draft --text ''
ai-ram agent edit-draft A-... "Build verification" 42 "Check the candidate" --file brief.md
ai-ram agent edit-task A-... "Build verification" 42 "Check the candidate" --file brief.md
ai-ram agent set-readiness A-... "Build verification" 42 ready
ai-ram agent set-readiness A-... "Build verification" 42 draft
ai-ram agent set-status A-... "Build verification" 42 review
ai-ram agent request-changes A-... "Build verification" 42 --text "Add edge-case checks."
ai-ram agent delete-task A-... "Build verification" 42
```

Use the task ID returned by `assign`. Plain `assign` queues work immediately. The desktop orchestrator prompt uses `--draft` for preparation and a separate readiness command for release. Worker bindings list and take tasks after release.

Use the returned report cursor to read new reports. Add `--wait 60` to wait for the next report during an active turn. The task cursor pages newly created IDs. Re-read a task by ID to see its current state or full brief. A worker can leave the pipe argument out for its own tasks and reports. Retry only after checking the interrupted attempt's effects. New assignments and retries use SQLite transactions.

Bindings live in the selected database and retain its file identity. A worker binding also holds its pipe, session membership and checkout identity. Ordinary subdirectories are supported. A linked Git worktree must contain the same project-relative directory. Rebind after moving to another checkout or restoring the board to a different file. Finish a classic worker's running task before enrolling the first named session on its pipe. A named pipe uses individual session memberships for claims and reports. The published 0.1.0 worker remains usable on classic pipes.

### Direct pipe commands

The published 0.1.0 app and scripts using the original pipe protocol can still use these commands. Replace `PIPE` and `WORKER` with the returned IDs and use the actual task ID and attempt from `claim`.

```sh
ai-ram pipe projects
ai-ram pipe create personal/example "Build verification"
ai-ram pipe invite PIPE
ai-ram pipe enqueue PIPE "Check the candidate" --file brief.md
ai-ram pipe attach WORKER
ai-ram pipe claim WORKER --wait 60
ai-ram pipe report WORKER 1 1 done --file evidence.md
ai-ram pipe reports PIPE --after 0
```

The report cursor can be passed back with `--after` to read only new reports. `progress` appends evidence while the attempt stays open. `blocked` and `done` finish the attempt. A worker reference is scoped to one pipe in a same-user store. Use `pipe replace-worker PIPE` to retire the previous reference after resolving any running task.

In the current CLI, `pipe enqueue --draft`, `pipe edit-draft PIPE TASK TITLE` and `pipe set-readiness PIPE TASK draft|ready` manage readiness by pipe ID. Existing queued tasks stay ready, and the published 0.1.0 claim command continues to take ready tasks.

The documents below were written while the app was called AI Board and keep that name.

[Pilot decision and measurements](docs/pipes-pilot.md)

[Agent workflow study and model matrix](docs/agent-workflow-benchmark.md)

[Agent handoff format benchmark and Markdown template](docs/benchmarks/agent-handoff-2026-12-08/report.md)

## License

[MIT](LICENSE)
