import Foundation

/// The task list behind the window, `ai-board task` and the MCP tool `board`.
/// It shares `projects`, `tasks` and `reports` with the stream commands, and keeps additions and the log in two tables of its own.
extension PipeStore {
    static let boardSchema: [String] = [
        """
        CREATE TABLE task_additions (
            task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
            number INTEGER NOT NULL,
            body TEXT NOT NULL,
            state TEXT NOT NULL DEFAULT 'open' CHECK(state IN ('open','taken','done')),
            taken_by TEXT,
            PRIMARY KEY(task_id, number)
        )
        """,
        """
        CREATE TABLE task_events (
            id TEXT PRIMARY KEY NOT NULL,
            task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
            kind TEXT NOT NULL,
            actor TEXT NOT NULL,
            addition INTEGER,
            also TEXT,
            body TEXT NOT NULL DEFAULT '',
            to_status TEXT,
            report_id TEXT,
            at TEXT NOT NULL
        )
        """,
        "CREATE INDEX task_events_task_idx ON task_events(task_id, at)"
    ]

    // MARK: - Boards made by older versions

    func isCurrentBoard(_ db: SQLiteConnection) throws -> Bool {
        try db.tableExists("task_events") && db.tableExists("task_additions") && db.tableColumns("projects").contains("repo_path")
            && db.tableColumns("tasks").contains("hidden_at")
    }

    /// Adds two tables and up to four columns in one transaction. No existing row changes, and older versions keep working.
    /// Nothing calls this on its own: a person runs it once per board.
    @discardableResult
    public func upgradeBoard() throws -> Bool {
        let db = try connect(initialize: false)
        let changed: Bool = try db.transaction(write: true) {
            if try isCurrentBoard(db) { return false }
            try prepareTaskKeys(db)
            if try !db.tableColumns("projects").contains("repo_path") {
                try db.execute("ALTER TABLE projects ADD COLUMN repo_path TEXT")
            }
            if try !db.tableColumns("tasks").contains("hidden_at") {
                try db.execute("ALTER TABLE tasks ADD COLUMN hidden_at TEXT")
            }
            if try !db.tableExists("task_events") {
                for statement in Self.boardSchema { try db.execute(statement) }
            }
            return true
        }
        if changed { AIBoardIPC.postBoardChanged() }
        return changed
    }

    private func write<T>(create: Bool = false, _ body: (SQLiteConnection) throws -> T) throws -> T {
        let db = try connect(initialize: create)
        let result = try db.transaction(write: true) {
            guard try isCurrentBoard(db) else {
                throw BoardError(message: "This board was made by an older version. It can be read. To change it, the person who owns it has to update it once, in the AI Board window.")
            }
            return try body(db)
        }
        AIBoardIPC.postBoardChanged()
        return result
    }

    // MARK: - Reading

    public func boardContents(taskID: String? = nil) throws -> BoardContents {
        guard FileManager.default.fileExists(atPath: paths.boardDB.path) else { return .empty }
        return try boardContents(SQLiteConnection.openQueryOnly(path: paths.boardDB.path, applicationID: Self.applicationID), taskID: taskID)
    }

    public func boardContents(_ db: SQLiteConnection, taskID: String? = nil) throws -> BoardContents {
        try db.transaction {
            let current = try isCurrentBoard(db)
            let tasks = try readTasks(db, current: current)
            let detail = try taskID.flatMap { id in tasks.first { $0.id == id } }.map { try readDetail(db, task: $0, current: current) }
            return BoardContents(projects: try readBoardProjects(db, current: current), tasks: tasks, detail: detail, isCurrent: current)
        }
    }

    private func readBoardProjects(_ db: SQLiteConnection, current: Bool) throws -> [BoardProject] {
        let prefix = try db.tableColumns("projects").contains("task_prefix") ? "p.task_prefix" : "NULL"
        let rows = try db.query(
            """
            SELECT p.id, p.name, \(prefix), \(current ? "p.repo_path" : "NULL"), p.hop_key,
                   (SELECT COUNT(*) FROM tasks t WHERE t.project_id=p.id AND t.status!='done'\(current ? " AND t.hidden_at IS NULL" : ""))
            FROM projects p ORDER BY p.created_at, p.id
            """
        ) { ($0.string(0), $0.string(1), $0.text(2), $0.text(3), $0.string(4), $0.int(5)) }
        let projects = rows.enumerated().map { index, row in
            BoardProject(id: row.0, name: row.1, prefix: row.2 ?? TaskPrefix.suggested(for: row.1), repository: row.3,
                         isLoose: row.4 == BoardRules.looseProjectKey, index: index, count: row.5)
        }
        return projects.filter { !$0.isLoose } + projects.filter(\.isLoose)
    }

    private func readTasks(_ db: SQLiteConnection, current: Bool, id: String? = nil) throws -> [BoardTask] {
        // Hiding and unhiding are not work, so they do not make a task look new.
        let latestEvent = current ? "COALESCE((SELECT MAX(at) FROM task_events e WHERE e.task_id=t.id AND e.kind NOT IN ('hidden','unhidden')),'')" : "''"
        var additions: [String: [BoardAddition]] = [:]
        if current {
            let rows = try db.query("SELECT task_id, number, body, state FROM task_additions \(id == nil ? "" : "WHERE task_id=?") ORDER BY number", id.map { [.text($0)] } ?? []) {
                ($0.string(0), BoardAddition(number: $0.int(1), text: $0.string(2), state: AdditionState(rawValue: $0.string(3)) ?? .open))
            }
            for (task, addition) in rows { additions[task, default: []].append(addition) }
        }
        return try db.query(
            """
            SELECT t.id, COALESCE(\(try taskKeyColumn(db)), '#' || t.seq), t.project_id, t.title, t.status, t.body, \(current ? "t.hidden_at" : "NULL"),
                   MAX(t.created_at, COALESCE(t.claimed_at,''),
                       COALESCE((SELECT MAX(at) FROM reports r WHERE r.task_id=t.id),''), \(latestEvent)) AS latest
            FROM tasks t \(id == nil ? "" : "WHERE t.id=?") ORDER BY latest DESC, t.id DESC
            """,
            id.map { [.text($0)] } ?? []
        ) {
            let id = $0.string(0), key = $0.string(1), title = $0.string(3), body = $0.string(5), mine = additions[id] ?? []
            let texts = [key, title, body] + mine.flatMap { ["\(key).\($0.number)", $0.text] }
            return BoardTask(id: id, key: key, projectID: $0.string(2), title: title, status: BoardStatus(database: $0.string(4)),
                             waiting: mine.filter { $0.state == .open }.count, updatedAt: $0.string(7), isHidden: $0.text(6) != nil,
                             body: body, additions: mine, folded: BoardFilter.fold(texts.joined(separator: "\n")))
        }
    }

    private func readTask(_ db: SQLiteConnection, id: String) throws -> BoardTask {
        guard let task = try readTasks(db, current: true, id: id).first else { throw BoardError(message: "This task is no longer on the board.") }
        return task
    }

    private func readDetail(_ db: SQLiteConnection, task: BoardTask, current: Bool) throws -> BoardTaskDetail {
        let additions = task.additions
        guard let row = try db.query(
            """
            SELECT t.created_at, t.created_by, t.claimed_at,
                   (SELECT m.vendor || ' (' || m.session_name || ') | ' || m.session_id FROM members m WHERE m.id=t.member_id)
            FROM tasks t WHERE t.id=?
            """, [.text(task.id)], map: { ($0.string(0), $0.text(1), $0.text(2), $0.text(3)) }
        ).first else { throw BoardError(message: "This task is no longer on the board.") }

        var log: [BoardEntry] = !current ? [] : try db.query(
            "SELECT id, at, actor, kind, addition, also, body, to_status FROM task_events WHERE task_id=? ORDER BY at, rowid", [.text(task.id)]
        ) { entry in
            let number = entry.optionalInt(4), kind = BoardEntry.Kind(rawValue: entry.string(3)) ?? .report
            return BoardEntry(
                id: entry.string(0), at: entry.string(1), actor: BoardActor(stored: entry.string(2)), kind: kind, addition: number,
                also: (entry.text(5) ?? "").split(separator: ",").compactMap { Int($0) },
                text: kind == .added ? additions.first { $0.number == number }?.text ?? "" : entry.string(6),
                to: entry.text(7).flatMap(BoardStatus.init(rawValue:))
            )
        }
        // Work done through the stream commands has reports and a claim time, but no events.
        let worker = BoardActor(stored: row.3)
        if let claimed = row.2, !log.contains(where: { $0.at == claimed }) {
            log.append(BoardEntry(id: "claim", at: claimed, actor: worker, kind: .taken, addition: nil, also: [], text: "", to: nil))
        }
        let known = current ? "AND id NOT IN (SELECT report_id FROM task_events WHERE task_id=r.task_id AND report_id IS NOT NULL)" : ""
        log += try db.query("SELECT id, at, kind, body FROM reports r WHERE task_id=? \(known) ORDER BY rowid", [.text(task.id)]) {
            let kind = $0.string(2)
            return BoardEntry(id: $0.string(0), at: $0.string(1), actor: worker,
                              kind: kind == "done" ? .finished : kind == "blocked" ? .blocked : .report,
                              addition: nil, also: [], text: $0.string(3), to: kind == "done" ? .inReview : nil)
        }
        log.append(BoardEntry(id: "created", at: row.0, actor: BoardActor(stored: row.1), kind: .created, addition: nil, also: [], text: "", to: nil))
        // Stamps have a fixed width, so they sort as text. The sort must be stable: one action can write two entries.
        let sorted = log.enumerated().sorted { ($0.element.at, $0.element.id == "created" ? 0 : 1, $0.offset) < ($1.element.at, $1.element.id == "created" ? 0 : 1, $1.offset) }
        return BoardTaskDetail(task: task, description: task.body, additions: additions, log: sorted.map(\.element))
    }

    // MARK: - Finding a task

    /// Accepts a UUID, `O-15`, or `#15` with a project. `.2` at the end names the second addition.
    func resolveBoardRef(_ db: SQLiteConnection, _ raw: String, project: String? = nil) throws -> (taskID: String, addition: Int?) {
        var ref = raw.trimmingCharacters(in: .whitespacesAndNewlines), addition: Int?
        if let dot = ref.lastIndex(of: ".") {
            guard let number = Int(ref[ref.index(after: dot)...]), number > 0 else {
                throw BoardError(message: "'\(raw)' is not a task. Use a key such as O-15, or O-15.2 for an addition.")
            }
            addition = number
            ref = String(ref[..<dot])
        }
        let projectID = try project.map { try requireProject(db, $0).id }
        if projectID == nil, !UUIDv7.isUUID(ref), let key = TaskPrefix.parseKey(ref) {
            let matches = try db.query(
                "SELECT t.id, p.name FROM tasks t JOIN projects p ON p.id=t.project_id WHERE t.seq=? AND t.task_key=?",
                [.integer(key.seq), .text("\(key.prefix)-\(key.seq)")]
            ) { ($0.string(0), $0.string(1)) }
            guard matches.count < 2 else {
                throw BoardError(message: "\(ref) exists in \(matches.map(\.1).joined(separator: " and ")). Name the project or use the task UUID.")
            }
            guard let only = matches.first else { throw BoardError(message: "There is no task \(ref).") }
            return (only.0, addition)
        }
        return (try resolveTaskID(db, ref: ref, projectID: projectID).id, addition)
    }

    private func requireProject(_ db: SQLiteConnection, _ selector: String) throws -> Project {
        guard let project = try findProject(db, selector: selector) else {
            throw BoardError(message: "There is no project '\(selector)'. Create it with: ai-board task project '\(selector)'")
        }
        return project
    }

    // MARK: - Projects

    @discardableResult
    public func createBoardProject(name: String, repository: String? = nil) throws -> BoardProject {
        let taken = Set(try projects().map(\.taskPrefix))
        if FileManager.default.fileExists(atPath: paths.boardDB.path) { try write { _ in } }
        let project = try createProject(name: name, taskPrefix: TaskPrefix.unused(for: name, taken: taken))
        if let repository { try setRepository(repository, projectID: project.id) }
        return try boardProject(id: project.id)
    }

    public func setRepository(_ path: String, projectID: String) throws {
        let url = AIBoardPaths.standardize(path)
        try write { db in
            _ = try db.run("UPDATE projects SET repo_path=? WHERE id=?", [.text(Self.repositoryRoot(of: url)?.path ?? url.path), .text(projectID)])
        }
    }

    private func boardProject(id: String) throws -> BoardProject {
        guard let project = try boardContents().projects.first(where: { $0.id == id }) else { throw BoardError(message: "This project is no longer on the board.") }
        return project
    }

    /// The main checkout, also when asked from one of its worktrees.
    static func repositoryRoot(of directory: URL) -> URL? {
        guard let shared = gitPath(in: directory, option: "--git-common-dir") else { return nil }
        return shared.lastPathComponent == ".git" ? shared.deletingLastPathComponent().standardizedFileURL : shared
    }

    /// The project for a new task: the named one, or the one whose repository the caller stands in, or the one for tasks without a repository.
    public func projectForNewTask(named name: String?, directory: URL?) throws -> String {
        if let name {
            let db = try connect(initialize: true)
            return try requireProject(db, name).id
        }
        guard let directory, let root = Self.repositoryRoot(of: directory) else { return try looseProject() }
        let projects = try boardContents().projects
        let named = projects.filter { $0.repository == nil && $0.name.caseInsensitiveCompare(root.lastPathComponent) == .orderedSame }
        guard let match = projects.first(where: { $0.repository == root.path }) ?? (named.count == 1 ? named[0] : nil) else {
            throw BoardError(message: "No project has the repository \(root.path). Name a project, or create one with: ai-board task project '\(root.lastPathComponent)' --repo '\(root.path)'")
        }
        return match.id
    }

    public func looseProject() throws -> String {
        if let known = try boardContents().projects.first(where: \.isLoose) { return known.id }
        try write(create: true) { _ in }
        return try ensureProject(key: BoardRules.looseProjectKey, name: BoardRules.looseProjectName, scope: "local").id
    }

    // MARK: - Changing a task

    /// A new task is always a draft.
    public func addBoardTask(title: String, description: String = "", projectID: String, actor: BoardActor) throws -> BoardTaskDetail {
        try write(create: true) { _ in }
        let created = try createTask(project: projectID, title: title, body: description, draft: true, author: actor.stored)
        return try boardDetail(created["id"] as! String)
    }

    public func boardDetail(_ ref: String, project: String? = nil) throws -> BoardTaskDetail {
        let db = try connect(initialize: false)
        return try db.transaction {
            let current = try isCurrentBoard(db)
            let id = try resolveBoardRef(db, ref, project: project).taskID
            guard let task = try readTasks(db, current: current, id: id).first else { throw BoardError(message: "This task is no longer on the board.") }
            return try readDetail(db, task: task, current: current)
        }
    }

    public func describe(_ ref: String, text: String) throws {
        let text = try DomainValidation.validateBody(text)
        try write { db in
            let task = try visibleTask(db, id: resolveBoardRef(db, ref).taskID)
            try BoardRules.checkDescribe(current: task.body)
            try db.run("UPDATE tasks SET body=? WHERE id=?", [.text(text), .text(task.id)])
        }
    }

    /// Returns the key of the new addition, such as `O-15.2`.
    @discardableResult
    public func addAddition(to ref: String, text: String, actor: BoardActor, project: String? = nil) throws -> String {
        let text = try DomainValidation.validateBody(text)
        return try write { db in
            let task = try visibleTask(db, id: resolveBoardRef(db, ref, project: project).taskID)
            let number = (try db.scalarInt("SELECT MAX(number) FROM task_additions WHERE task_id=?", [.text(task.id)]) ?? 0) + 1
            try db.run("INSERT INTO task_additions(task_id, number, body) VALUES (?,?,?)", [.text(task.id), .integer(number), .text(text)])
            let next = BoardRules.statusAfterAdding(to: task.status), at = AIBoardTime.utcStamp()
            try move(db, task, to: next, at: at)
            try log(db, task.id, .added, actor, addition: number, to: next == task.status ? nil : next, at: at)
            return "\(task.key).\(number)"
        }
    }

    /// Taking a task takes its open additions with it. `O-15.2` takes only that addition.
    public func take(_ ref: String, actor: BoardActor, project: String? = nil) throws {
        try write { db in
            let (id, number) = try resolveBoardRef(db, ref, project: project)
            let task = try visibleTask(db, id: id), at = AIBoardTime.utcStamp()
            if let number {
                let (state, owner) = try additionState(db, task, number)
                try BoardRules.checkTakeAddition(key: "\(task.key).\(number)", status: task.status, state: state, takenBy: owner.map { BoardActor(stored: $0).label })
                try setAddition(db, task.id, number, .taken, by: actor)
                try move(db, task, to: .inProgress, at: at)
                try log(db, task.id, .taken, actor, addition: number, at: at)
            } else {
                try BoardRules.checkTakeTask(key: task.key, status: task.status)
                let open = task.additions.filter { $0.state == .open }.map(\.number)
                for number in open { try setAddition(db, task.id, number, .taken, by: actor) }
                try move(db, task, to: .inProgress, at: at)
                try log(db, task.id, .taken, actor, also: open, at: at)
            }
        }
    }

    /// `finish` closes an addition. For the task itself it means the work is ready for review.
    public func reportWork(_ ref: String, text: String, finish: Bool, actor: BoardActor, project: String? = nil) throws {
        let text = try DomainValidation.validateBody(text)
        try write { db in
            let (id, number) = try resolveBoardRef(db, ref, project: project)
            let task = try readTask(db, id: id), at = AIBoardTime.utcStamp()
            var next = task.status
            if let number {
                let state = try additionState(db, task, number).state
                if finish {
                    try BoardRules.checkFinishAddition(key: "\(task.key).\(number)", state: state)
                    try setAddition(db, task.id, number, .done, by: actor)
                    next = BoardRules.statusAfterFinishingAddition(unfinishedLeft: try unfinished(db, task.id), current: task.status)
                }
            } else if finish {
                next = .inReview
                try BoardRules.checkMove(key: task.key, from: task.status, to: next, by: .agent, unfinished: unfinished(db, task.id))
            }
            try move(db, task, to: next, at: at)
            let report = try shareReport(db, task.id, text: number.map { "\(task.key).\($0): \(text)" } ?? text, ready: next == .inReview && finish, at: at)
            try log(db, task.id, finish ? .finished : .report, actor, addition: number, body: text, to: next == task.status ? nil : next, report: report, at: at)
        }
    }

    public func moveBoardTask(_ ref: String, to status: BoardStatus, by mover: BoardMover, actor: BoardActor, project: String? = nil) throws {
        try write { db in
            let (id, number) = try resolveBoardRef(db, ref, project: project)
            guard number == nil else { throw BoardError(message: "An addition has no status of its own. Take it, then report with done.") }
            let task = try visibleTask(db, id: id)
            guard task.status != status else { return }
            try BoardRules.checkMove(key: task.key, from: task.status, to: status, by: mover, unfinished: unfinished(db, task.id))
            if BoardRules.releasesAdditions(movingTo: status) {
                try db.run("UPDATE task_additions SET state='open', taken_by=NULL WHERE task_id=? AND state='taken'", [.text(task.id)])
            }
            let at = AIBoardTime.utcStamp()
            try move(db, task, to: status, at: at)
            try log(db, task.id, .status, actor, to: status, at: at)
        }
    }

    /// Hides tasks or brings them back, all of them or none. A hidden task keeps its status, additions and log.
    /// Returns the tasks that changed. There is no command for it: only the window calls this.
    @discardableResult
    public func setHidden(_ hidden: Bool, taskIDs: [String], actor: BoardActor) throws -> [String] {
        try write { db in
            let at = AIBoardTime.utcStamp()
            return try taskIDs.filter { id in
                let changed = try db.run("UPDATE tasks SET hidden_at=? WHERE id=? AND hidden_at IS \(hidden ? "" : "NOT ")NULL",
                                         [hidden ? .text(at) : .null, .text(id)]) == 1
                if changed { try log(db, id, hidden ? .hidden : .unhidden, actor, at: at) }
                return changed
            }
        }
    }

    // MARK: - Rows

    private func visibleTask(_ db: SQLiteConnection, id: String) throws -> BoardTask {
        let task = try readTask(db, id: id)
        try BoardRules.checkVisible(key: task.key, isHidden: task.isHidden)
        return task
    }

    private func additionState(_ db: SQLiteConnection, _ task: BoardTask, _ number: Int) throws -> (state: AdditionState, owner: String?) {
        guard let row = try db.query(
            "SELECT state, taken_by FROM task_additions WHERE task_id=? AND number=?", [.text(task.id), .integer(number)],
            map: { ($0.string(0), $0.text(1)) }
        ).first else { throw BoardError(message: "There is no addition \(task.key).\(number).") }
        return (AdditionState(rawValue: row.0) ?? .open, row.1)
    }

    private func setAddition(_ db: SQLiteConnection, _ taskID: String, _ number: Int, _ state: AdditionState, by actor: BoardActor) throws {
        try db.run("UPDATE task_additions SET state=?, taken_by=? WHERE task_id=? AND number=?",
                   [.text(state.rawValue), .text(actor.stored), .text(taskID), .integer(number)])
    }

    private func unfinished(_ db: SQLiteConnection, _ taskID: String) throws -> Int {
        try db.scalarInt("SELECT COUNT(*) FROM task_additions WHERE task_id=? AND state!='done'", [.text(taskID)]) ?? 0
    }

    /// Leaves the columns the stream commands read in the state those commands would leave.
    private func move(_ db: SQLiteConnection, _ task: BoardTask, to status: BoardStatus, at: String) throws {
        guard status != task.status else { return }
        switch status {
        case .draft: try db.run("UPDATE tasks SET status='draft', member_id=NULL, claimed_at=NULL WHERE id=?", [.text(task.id)])
        case .toDo: try db.run("UPDATE tasks SET status='queued', member_id=NULL, claimed_at=NULL, queued_at=? WHERE id=?", [.text(at), .text(task.id)])
        case .inProgress: try db.run("UPDATE tasks SET status='running', member_id=NULL, claimed_at=?, attempt=attempt+1 WHERE id=?", [.text(at), .text(task.id)])
        case .inReview, .done: try db.run("UPDATE tasks SET status=? WHERE id=?", [.text(status.databaseValue), .text(task.id)])
        }
    }

    /// Reports also go where the stream commands and older versions look for them.
    private func shareReport(_ db: SQLiteConnection, _ taskID: String, text: String, ready: Bool, at: String) throws -> String? {
        let id = UUIDv7.generate()
        let added = try db.run(
            "INSERT OR IGNORE INTO reports(id, task_id, attempt, kind, body, at) SELECT ?, id, attempt, ?, ?, ? FROM tasks WHERE id=?",
            [.text(id), .text(ready ? "done" : "progress"), .text(text), .text(at), .text(taskID)]
        )
        return added == 1 ? id : nil
    }

    private func log(_ db: SQLiteConnection, _ taskID: String, _ kind: BoardEntry.Kind, _ actor: BoardActor, addition: Int? = nil,
                     also: [Int] = [], body: String = "", to: BoardStatus? = nil, report: String? = nil, at: String) throws {
        try db.run(
            "INSERT INTO task_events(id, task_id, kind, actor, addition, also, body, to_status, report_id, at) VALUES (?,?,?,?,?,?,?,?,?,?)",
            [.text(UUIDv7.generate()), .text(taskID), .text(kind.rawValue), .text(actor.stored), addition.map(SQLValue.integer) ?? .null,
             also.isEmpty ? .null : .text(also.map(String.init).joined(separator: ",")), .text(body),
             to.map { .text($0.rawValue) } ?? .null, report.map(SQLValue.text) ?? .null, .text(at)]
        )
    }
}
