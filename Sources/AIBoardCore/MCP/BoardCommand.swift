import Foundation

/// The verbs an agent uses on the board. `ai-board task` and the MCP tool `board` both end here, so they cannot drift apart.
public struct BoardCommand {
    public static let actions = ["projects", "project", "list", "add", "show", "take", "report", "amend", "status"]

    public static let usage = """
    ai-board task: the task list in the AI Board window. No session to bind.

      ai-board task projects                              List projects
      ai-board task project NAME [--repo PATH]            Create a project, or set its repository
      ai-board task list [-p NAME] [--status STATUS] [--waiting] [--search TEXT] [--hidden]
                                                          Open tasks; --waiting: an addition nobody has taken
                                                          --search: also done ones, in titles, keys, descriptions and additions
      ai-board task add TITLE [-p NAME] [--text TEXT | --file PATH]
                                                          New draft. Without -p: the project of this repository
      ai-board task show O-15                             Description, additions and log
      ai-board task take O-15                             Start a to-do task, with its open additions
      ai-board task take O-15.2                           Start one addition
      ai-board task report O-15 TEXT                      Write to the log
      ai-board task report O-15.2 TEXT --done             Finish an addition
      ai-board task report O-15 TEXT --done               Send the task to review
      ai-board task amend O-15 TEXT                       Add to a task; its description never changes
      ai-board task status O-15 to-do|in-review           Give a task back, or send it to review
      ai-board task upgrade                               Prepare a board made by an older version, once

    Statuses: draft, to-do, in-progress, in-review, done. Only the person at the window starts a draft or moves a task to done.
    The person can hide a task. It stays out of lists and cannot be taken or changed. Reports on work under way still arrive.
    The log records who acts. Name yourself with --as codex/9f2c or AI_BOARD_ACTOR.
    """

    public let store: PipeStore
    public var project: String?
    public var status: String?
    public var waiting = false
    public var task: String?
    public var title: String?
    public var text: String?
    public var done = false
    public var hidden = false
    public var search: String?
    public var repository: String?
    public var actor: String?
    public var limit = 50
    public var directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)

    public init(store: PipeStore) { self.store = store }

    public func run(_ action: String) throws -> [String: Any] {
        switch action {
        case "projects":
            return ["projects": try store.boardContents().projects.map(Self.json)]

        case "project":
            let name = try need(project, "a project name")
            if let known = try find(name) {
                guard let repository else { throw BoardError(message: "A project named '\(known.name)' already exists.") }
                try store.setRepository(repository, projectID: known.id)
                return Self.json(try find(name) ?? known)
            }
            return Self.json(try store.createBoardProject(name: name, repository: repository))

        case "list":
            guard (1...200).contains(limit) else { throw BoardError(message: "Use a limit from 1 to 200.") }
            let board = try store.boardContents()
            let selected = try project.map { name in
                guard let found = try find(name) else { throw BoardError(message: "There is no project '\(name)'.") }
                return found.id
            }
            let filter = BoardFilter(project: selected, status: try status.map(Self.parseStatus), waiting: waiting, hidden: hidden, search: search ?? "")
            let found = board.tasks.filter { filter.matches($0) && (filter.status != nil || filter.isSearching || filter.hidden || $0.status != .done) }
            let names = Dictionary(uniqueKeysWithValues: board.projects.map { ($0.id, $0.name) })
            return [
                "tasks": found.prefix(limit).map { task in
                    ["key": task.key, "id": task.id, "project": names[task.projectID] ?? "", "title": task.title,
                     "status": task.status.rawValue, "waiting": task.waiting, "updated_at": task.updatedAt] as [String: Any]
                },
                "total": found.count
            ]

        case "add":
            let target = try store.projectForNewTask(named: project, directory: directory)
            return Self.json(try store.addBoardTask(title: need(title, "a title"), description: text ?? "", projectID: target, actor: who()))

        case "show":
            return Self.json(try store.boardDetail(need(task, "a task"), project: project), log: true)

        case "take":
            let ref = try need(task, "a task")
            try store.take(ref, actor: who(), project: project)
            return Self.json(try store.boardDetail(ref, project: project))

        case "report":
            let ref = try need(task, "a task")
            try store.reportWork(ref, text: need(text, "a text"), finish: done, actor: who(), project: project)
            return Self.short(try store.boardDetail(ref, project: project))

        case "amend":
            let key = try store.addAddition(to: need(task, "a task"), text: need(text, "a text"), actor: who(), project: project)
            var result = Self.short(try store.boardDetail(need(task, "a task"), project: project))
            result["addition"] = key
            return result

        case "status":
            let ref = try need(task, "a task")
            try store.moveBoardTask(ref, to: Self.parseStatus(need(status, "a status")), by: .agent, actor: who(), project: project)
            return Self.short(try store.boardDetail(ref, project: project))

        case "upgrade":
            return ["upgraded": try store.upgradeBoard()]

        default:
            throw BoardError(message: "There is no action '\(action)'. Use \(Self.actions.joined(separator: ", ")).")
        }
    }

    private func who() throws -> BoardActor { try BoardActor.current(explicit: actor) }

    private func find(_ name: String) throws -> BoardProject? {
        try store.boardContents().projects.first { $0.id == name.lowercased() || $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    private func need(_ value: String?, _ what: String) throws -> String {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw BoardError(message: "Give \(what).") }
        return value
    }

    private static func parseStatus(_ raw: String) throws -> BoardStatus {
        guard let status = BoardStatus(rawValue: raw) else {
            throw BoardError(message: "There is no status '\(raw)'. Use \(BoardStatus.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        return status
    }

    private static func json(_ project: BoardProject) -> [String: Any] {
        ["id": project.id, "name": project.name, "prefix": project.prefix, "repo": project.repository ?? NSNull(), "tasks": project.count]
    }

    private static func short(_ detail: BoardTaskDetail) -> [String: Any] {
        var out: [String: Any] = ["key": detail.task.key, "id": detail.task.id, "status": detail.task.status.rawValue, "unfinished_additions": detail.unfinished]
        if detail.task.isHidden { out["hidden"] = "The person hid this task. Stop working on it unless they tell you otherwise." }
        return out
    }

    private static func json(_ detail: BoardTaskDetail, log: Bool = false) -> [String: Any] {
        var out = short(detail)
        out["title"] = detail.task.title
        out["description"] = detail.description
        out["additions"] = detail.additions.map { addition in
            ["key": "\(detail.task.key).\(addition.number)", "text": addition.text, "state": addition.state.rawValue]
        }
        if log {
            out["log"] = detail.log.map { entry in
                var row: [String: Any] = ["at": entry.at, "who": entry.actor.stored, "what": entry.kind.rawValue]
                if let number = entry.addition { row["addition"] = number }
                if !entry.also.isEmpty { row["with_additions"] = entry.also }
                if !entry.text.isEmpty { row["text"] = entry.text }
                if let to = entry.to { row["to"] = to.rawValue }
                return row
            }
        }
        return out
    }
}
