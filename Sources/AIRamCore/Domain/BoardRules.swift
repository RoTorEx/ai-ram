import Foundation

/// The five statuses a person sees. The database keeps its seven older values.
public enum BoardStatus: String, CaseIterable, Codable, Sendable {
    case draft
    case toDo = "to-do"
    case inProgress = "in-progress"
    case inReview = "in-review"
    case done

    /// `blocked` counts as in progress: the task is still in somebody's hands. The log says what blocks it.
    public init(database: String) {
        switch database {
        case "draft": self = .draft
        case "queued": self = .toDo
        case "waiting_review", "review": self = .inReview
        case "done": self = .done
        default: self = .inProgress
        }
    }

    public var databaseValue: String {
        switch self {
        case .draft: return "draft"
        case .toDo: return "queued"
        case .inProgress: return "running"
        case .inReview: return "waiting_review"
        case .done: return "done"
        }
    }

    public var label: String {
        switch self {
        case .draft: return "Draft"
        case .toDo: return "To-do"
        case .inProgress: return "In progress"
        case .inReview: return "In review"
        case .done: return "Done"
        }
    }

    /// What needs a person comes first, what is finished comes last.
    public static let listOrder: [BoardStatus] = [.inReview, .inProgress, .toDo, .draft, .done]
}

public enum AdditionState: String, Codable, Sendable {
    case open, taken, done
}

public enum BoardMover: Sendable {
    /// The person at the window.
    case person
    /// Anything that comes through the CLI or MCP.
    case agent
}

/// Every rule of the board. The window, the CLI and MCP all go through here.
public enum BoardRules {
    /// Tasks without a repository live in their own project.
    /// Stored in every board, so it keeps the former name of the app.
    public static let looseProjectKey = "ai-board/no-repository"
    public static let looseProjectName = "No repository"

    /// The description never changes. Only an empty one can be written, once.
    public static func checkDescribe(current: String) throws {
        guard current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BoardError(message: "The description never changes. Add to the task instead.")
        }
    }

    /// An addition to a task in review or done returns the task to to-do. In any other status nothing moves.
    public static func statusAfterAdding(to status: BoardStatus) -> BoardStatus {
        status == .inReview || status == .done ? .toDo : status
    }

    /// Finishing the last addition sends the task to review.
    public static func statusAfterFinishingAddition(unfinishedLeft: Int, current: BoardStatus) -> BoardStatus {
        unfinishedLeft == 0 ? .inReview : current
    }

    public static func checkTakeTask(key: String, status: BoardStatus) throws {
        switch status {
        case .toDo: return
        case .draft: throw BoardError(message: "\(key) is a draft. Only the person at the window starts a draft.")
        case .inProgress: throw BoardError(message: "\(key) is already in progress. If it has an open addition, take that by its number.")
        case .inReview, .done: throw BoardError(message: "\(key) is \(status.label.lowercased()). Add to it with amend, then take the addition.")
        }
    }

    public static func checkTakeAddition(key: String, status: BoardStatus, state: AdditionState, takenBy: String?) throws {
        if status == .draft { throw BoardError(message: "The task of \(key) is a draft. Only the person at the window starts a draft.") }
        switch state {
        case .open: return
        case .taken: throw BoardError(message: "\(key) is already taken\(takenBy.map { " by \($0)" } ?? "").")
        case .done: throw BoardError(message: "\(key) is already done.")
        }
    }

    public static func checkFinishAddition(key: String, state: AdditionState) throws {
        switch state {
        case .taken: return
        case .open: throw BoardError(message: "Take \(key) before finishing it.")
        case .done: throw BoardError(message: "\(key) is already done.")
        }
    }

    /// A hidden task stays as it is until it is unhidden. Reports are still accepted, so that work already under way is not lost.
    public static func checkVisible(key: String, isHidden: Bool) throws {
        if isHidden { throw BoardError(message: "\(key) is hidden. Only the person at the window unhides a task.") }
    }

    /// Only the person moves a task to done or starts a draft. Nobody can finish a task that has unfinished additions.
    public static func checkMove(key: String, from: BoardStatus, to: BoardStatus, by mover: BoardMover, unfinished: Int) throws {
        if mover == .agent {
            if to == .done { throw BoardError(message: "Only the person at the window moves a task to done. Use in-review.") }
            if from == .draft { throw BoardError(message: "\(key) is a draft. Only the person at the window starts a draft.") }
            if from == .done { throw BoardError(message: "\(key) is done. Add to it with amend to bring it back.") }
            if to == .draft { throw BoardError(message: "An agent cannot turn a task into a draft.") }
            if to == .inProgress { throw BoardError(message: "Use take to start \(key).") }
            if to == .inReview && from != .inProgress { throw BoardError(message: "Take \(key) before sending it to review.") }
        }
        if (to == .inReview || to == .done) && unfinished > 0 {
            throw BoardError(message: "\(key) has \(unfinished) unfinished addition\(unfinished == 1 ? "" : "s").")
        }
    }

    /// The statuses the person can choose now. The one the task has is always among them.
    public static func choices(unfinished: Int, current: BoardStatus?) -> [BoardStatus] {
        BoardStatus.allCases.filter { status in
            guard let current, status != current else { return true }
            return (try? checkMove(key: "", from: current, to: status, by: .person, unfinished: unfinished)) != nil
        }
    }

    /// A task that nobody works on cannot keep an addition in somebody's hands.
    public static func releasesAdditions(movingTo status: BoardStatus) -> Bool {
        status == .toDo || status == .draft
    }
}

/// Everything that narrows the list works together. Hidden tasks appear only when asked for, and then alone.
public struct BoardFilter: Equatable, Sendable {
    public var project: String?
    public var status: BoardStatus?
    public var waiting: Bool
    public var hidden: Bool
    public var search: String {
        didSet { words = Self.words(in: search) }
    }
    private var words: [String]

    public init(project: String? = nil, status: BoardStatus? = nil, waiting: Bool = false, hidden: Bool = false, search: String = "") {
        self.project = project
        self.status = status
        self.waiting = waiting
        self.hidden = hidden
        self.search = search
        words = Self.words(in: search)
    }

    public var isSearching: Bool { !words.isEmpty }
    /// Something other than the choice of a project decides what is listed.
    public var narrows: Bool { status != nil || waiting || hidden || isSearching }

    public func matches(_ task: BoardTask) -> Bool {
        (project == nil || task.projectID == project)
            && (status == nil || task.status == status)
            && (!waiting || task.waiting > 0)
            && task.isHidden == hidden
            && words.allSatisfy(task.folded.contains)
    }

    /// Why a task was found, when its title and key do not show it.
    public func excerpt(from task: BoardTask) -> String? {
        let visible = Self.fold(task.key + " " + task.title)
        guard let word = words.first(where: { !visible.contains($0) }) else { return nil }
        let additions = task.additions.map { (key: "\(task.key).\($0.number)", text: $0.text) }
        if let named = additions.first(where: { Self.fold($0.key).contains(word) }) { return "\(named.key)  \(Self.line(named.text))" }
        if let hit = Self.around(word, in: task.body) { return hit }
        for addition in additions {
            if let hit = Self.around(word, in: addition.text) { return "\(addition.key)  \(hit)" }
        }
        return nil
    }

    /// Case and accents do not matter, in any alphabet.
    static func fold(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    private static func words(in search: String) -> [String] { fold(search).split(whereSeparator: \.isWhitespace).map(String.init) }

    private static func line(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    /// The text from a few words before the match on. The row cuts off the rest.
    private static func around(_ word: String, in text: String) -> String? {
        let text = line(text)
        guard let match = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) else { return nil }
        guard let near = text.index(match.lowerBound, offsetBy: -16, limitedBy: text.startIndex), near > text.startIndex,
              let space = text[near..<match.lowerBound].firstIndex(of: " ") else {
            return String(text[(text.distance(from: text.startIndex, to: match.lowerBound) > 16 ? match.lowerBound : text.startIndex)...])
        }
        return "…" + text[text.index(after: space)...]
    }
}
