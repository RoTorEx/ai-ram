import Foundation

/// Who did something. It is a note for the reader, not a permission.
public struct BoardActor: Equatable, Hashable, Sendable {
    public let name: String
    public let session: String?

    public static let person = BoardActor(name: "User")

    public init(name: String, session: String? = nil) {
        self.name = name
        self.session = session.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Reads `codex/9f2c` and the older `Codex (Session name) | session-id`.
    public init(stored: String?) {
        let raw = (stored ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let bar = raw.range(of: " | ", options: .backwards) {
            let left = raw[..<bar.lowerBound]
            let vendor = left.range(of: " (").map { left[..<$0.lowerBound] } ?? left
            self.init(name: vendor.lowercased(), session: String(raw[bar.upperBound...]))
        } else if let slash = raw.firstIndex(of: "/") {
            self.init(name: String(raw[..<slash]), session: String(raw[raw.index(after: slash)...]))
        } else {
            self.init(name: raw.isEmpty ? "agent" : raw)
        }
    }

    /// The agent behind a CLI call or an MCP server: an explicit name, then `AI_RAM_ACTOR`, then the client's own variables.
    public static func current(explicit: String?, environment: [String: String] = ProcessInfo.processInfo.environment) throws -> BoardActor {
        if let raw = explicit ?? AIRamPaths.setting("ACTOR", environment: environment), !raw.trimmingCharacters(in: .whitespaces).isEmpty {
            let actor = BoardActor(stored: try DomainValidation.cleanLine(raw, field: "agent name"))
            // "User" is how the window signs. An agent cannot sign as the person.
            return actor.isPerson ? BoardActor(name: "agent", session: actor.session) : actor
        }
        if let session = environment["CLAUDE_CODE_SESSION_ID"] { return BoardActor(name: "claude", session: session) }
        if environment["CLAUDECODE"] != nil { return BoardActor(name: "claude") }
        if let session = environment["CODEX_THREAD_ID"] { return BoardActor(name: "codex", session: session) }
        return BoardActor(name: "agent")
    }

    public var isPerson: Bool { ["user", "you"].contains(name.lowercased()) }
    public var stored: String { session.map { "\(name)/\($0)" } ?? name }
    public var label: String { isPerson ? "You" : name }
    /// The end of a session ID tells two sessions apart; UUIDv7 IDs share their beginning.
    public var shortSession: String? { session.map { $0.count > 8 ? String($0.suffix(4)) : $0 } }
}

public struct BoardProject: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let prefix: String
    public let repository: String?
    public let isLoose: Bool
    /// The place in the order of creation, which picks the project's colour.
    public let index: Int
    /// Tasks that are neither done nor hidden.
    public let count: Int

    public var displayRepository: String {
        guard let repository else { return name }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return repository.hasPrefix(home + "/") ? "~" + repository.dropFirst(home.count) : repository
    }
}

public struct BoardTask: Identifiable, Equatable, Sendable {
    public let id: String
    public let key: String
    public let projectID: String
    public let title: String
    public let status: BoardStatus
    /// Additions nobody has taken.
    public let waiting: Int
    public let updatedAt: String
    /// Hidden tasks keep everything and appear only when asked for.
    public let isHidden: Bool
    public let body: String
    public let additions: [BoardAddition]
    /// Everything a search looks at, ready to compare.
    let folded: String
}

public struct BoardAddition: Identifiable, Equatable, Sendable {
    public let number: Int
    public let text: String
    public let state: AdditionState
    public var id: Int { number }
}

public struct BoardEntry: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case created, taken, report, blocked, finished, added, status, hidden, unhidden
    }
    public let id: String
    public let at: String
    public let actor: BoardActor
    public let kind: Kind
    /// Nil for the task itself.
    public let addition: Int?
    /// Additions taken together with the task.
    public let also: [Int]
    public let text: String
    /// The status the task moved to.
    public let to: BoardStatus?
}

/// What came of one request: the task itself or one addition.
public struct BoardOutcome: Equatable, Sendable {
    public let state: AdditionState
    public let actor: BoardActor?
    public let result: String
    public let at: String?
}

/// Turning points stand out in the activity. Notes between them are grouped.
public enum BoardMoment: Equatable, Sendable {
    case event(BoardEntry)
    case notes([BoardEntry])
}

public struct BoardTaskDetail: Equatable, Sendable {
    public let task: BoardTask
    public let description: String
    public let additions: [BoardAddition]
    /// Oldest first.
    public let log: [BoardEntry]

    public var unfinished: Int { additions.filter { $0.state != .done }.count }

    public func outcome(addition: Int? = nil) -> BoardOutcome {
        var actor: BoardActor?, finishedAt: String?, finisher: BoardActor?, notes: [BoardEntry] = []
        for entry in log {
            let mine = entry.addition == addition
            switch entry.kind {
            case .taken where mine || addition.map(entry.also.contains) == true:
                (actor, finishedAt, notes) = (entry.actor, nil, [])
            case .report where mine, .blocked where mine:
                notes.append(entry)
            case .finished where mine:
                (finishedAt, finisher) = (entry.at, entry.actor)
                notes.append(entry)
            case .status where addition == nil && (entry.to == .toDo || entry.to == .draft):
                finishedAt = nil
            default: break
            }
            // Finishing the last addition also finishes the task it belongs to.
            if addition == nil, entry.to == .inReview || entry.to == .done, finishedAt == nil {
                (finishedAt, finisher) = (entry.at, entry.actor)
            }
        }
        let who = actor ?? finisher
        let result = notes.last { !$0.text.isEmpty && $0.actor.name == who?.name }?.text ?? ""
        let state: AdditionState
        if let addition {
            state = additions.first { $0.number == addition }?.state ?? .open
        } else if finishedAt != nil || task.status == .inReview || task.status == .done {
            state = .done
        } else {
            state = task.status == .inProgress ? .taken : .open
        }
        return BoardOutcome(state: state, actor: who, result: Self.firstLine(result), at: finishedAt)
    }

    /// Newest first.
    public var moments: [BoardMoment] {
        var rows: [BoardMoment] = []
        for entry in log.reversed() {
            let minor = [.report, .created, .hidden, .unhidden].contains(entry.kind) || (entry.kind == .status && entry.to != .done)
            if !minor {
                rows.append(.event(entry))
            } else if case .notes(let notes) = rows.last {
                rows[rows.count - 1] = .notes(notes + [entry])
            } else {
                rows.append(.notes([entry]))
            }
        }
        return rows
    }

    static func firstLine(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#*- ").union(.whitespaces)) }
            .first { !$0.isEmpty }
        return line ?? ""
    }
}

public struct BoardContents: Equatable, Sendable {
    public let projects: [BoardProject]
    public let tasks: [BoardTask]
    public let detail: BoardTaskDetail?
    /// False for a board made by an older version, which can be read but not changed.
    public let isCurrent: Bool

    public static let empty = BoardContents(projects: [], tasks: [], detail: nil, isCurrent: true)
}
