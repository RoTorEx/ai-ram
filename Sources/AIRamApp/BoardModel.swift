import AIRamCore
import AppKit
import Foundation
import UserNotifications

@MainActor
enum BoardPreferences {
    private static var defaults: UserDefaults { .standard }
    private static let selectedDatabaseKey = "airam.selectedDatabase"
    private static let customDatabasesKey = "airam.customDatabases"

    static var selectedDatabase: String? {
        get { defaults.string(forKey: selectedDatabaseKey).map(HomeMove().current) }
        set { defaults.set(newValue, forKey: selectedDatabaseKey) }
    }

    static var customDatabases: [String] {
        get { (defaults.stringArray(forKey: customDatabasesKey) ?? []).map(HomeMove().current) }
        set { defaults.set(newValue, forKey: customDatabasesKey) }
    }

    /// The first start under the new name takes over the choices made while the app was called AI Board.
    static func takeOverFormerName() {
        guard Bundle.main.bundleIdentifier == AIRamMetadata.bundleIdentifier,
              let former = UserDefaults(suiteName: "com.rotorex.aiboard.desktop") else { return }
        for (old, new) in ["aiboard.selectedDatabase": selectedDatabaseKey, "aiboard.customDatabases": customDatabasesKey,
                           "NSWindow Frame AI Board": "NSWindow Frame AI RAM"] where defaults.object(forKey: new) == nil {
            if let value = former.object(forKey: old) { defaults.set(value, forKey: new) }
        }
    }
}

@MainActor
final class BoardNotifier {
    static let shared = BoardNotifier()
    private var requested = false
    private var known: Set<String>?

    private var canUseNotifications: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    /// A board opened with `--db` is for a demonstration or a test and stays silent.
    func prepare(enabled: Bool) {
        guard enabled, canUseNotifications, !requested else { return }
        requested = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func reset() {
        known = nil
        NSApp.dockTile.badgeLabel = nil
    }

    func observe(_ board: BoardContents) {
        let ready = board.tasks.filter { $0.status == .inReview && !$0.isHidden }
        NSApp.dockTile.badgeLabel = ready.isEmpty ? nil : "\(ready.count)"
        defer { known = Set(ready.map(\.id)) }
        guard let known, requested else { return }
        for task in ready.filter({ !known.contains($0.id) }).prefix(3) {
            let content = UNMutableNotificationContent()
            content.title = "Ready for review"
            content.body = "\(task.key) \(task.title)"
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "airam-\(task.id)", content: content, trigger: nil))
        }
    }
}

/// Reads and writes off the main thread, one call at a time.
actor BoardService {
    private var dbPath: String
    private var reader: SQLiteConnection?
    private var last: (task: String?, version: Int, contents: BoardContents)?

    init(database: String) { dbPath = AIRamPaths.standardize(database).path }

    private var store: PipeStore { PipeStore(paths: AIRamPaths(boardDBOverride: URL(fileURLWithPath: dbPath))) }

    func selectDatabase(_ path: String) {
        dbPath = AIRamPaths.standardize(path).path
        (reader, last) = (nil, nil)
    }

    func contents(task: String?) throws -> BoardContents {
        guard FileManager.default.fileExists(atPath: dbPath) else {
            (reader, last) = (nil, nil)
            return .empty
        }
        if try reader?.identity != FileIdentity.ofRegularFile(path: dbPath) {
            reader = try SQLiteConnection.openQueryOnly(path: dbPath, applicationID: PipeStore.applicationID)
            last = nil
        }
        let version = try reader!.scalarInt("PRAGMA data_version") ?? 0
        if let last, last.task == task, last.version == version { return last.contents }
        let contents = try store.boardContents(reader!, taskID: task)
        last = (task, version, contents)
        return contents
    }

    func change<T: Sendable>(_ body: @Sendable (PipeStore) throws -> T) throws -> T { try body(store) }

    func discoverDatabases(savedCustom: [String]) -> [DiscoveredDatabase] {
        PipeStore.discoverDatabases(currentDB: dbPath, savedCustom: savedCustom)
    }
}

@MainActor
final class BoardModel: ObservableObject {
    enum Tab { case task, activity }
    enum Editor { case task, project, description, addition }
    enum Menu { case project, filter, status }

    let hasExplicitDatabase: Bool
    var onDrawer: (Bool) -> Void = { _ in }
    weak var undo: UndoManager?
    private let service: BoardService
    private let observers = NotificationObserverBag()
    private var polling: Task<Void, Never>?

    @Published private(set) var contents = BoardContents.empty
    /// Stays after closing, so that the drawer does not go blank while it slides away.
    @Published private(set) var detail: BoardTaskDetail?
    @Published private(set) var openTask: String?
    @Published private(set) var filter = BoardFilter()
    @Published var showsDone = false
    @Published var tab = Tab.task
    @Published private(set) var editor: Editor?
    @Published var menu: Menu?
    @Published private(set) var readError: String?
    @Published var actionError: String?

    /// What just happened to which tasks. It offers Undo for a while.
    struct Notice: Equatable { let ids: [String]; let hidden: Bool; let text: String }
    @Published private(set) var notice: Notice?
    @Published private(set) var isSearching = false
    /// Goes up when the search field should take the keyboard.
    @Published private(set) var searchRequests = 0
    private var searchBeganOverTask = false
    @Published private(set) var selection: Set<String> = []
    private var selectionAnchor: String?

    @Published private(set) var databasePath: String
    @Published private(set) var databases: [DiscoveredDatabase] = []
    @Published private(set) var cliStatus: CLIInstallation?

    init() {
        let explicit = AIRamPaths.explicitTasksDBFromArguments()?.path
        hasExplicitDatabase = explicit != nil
        BoardPreferences.takeOverFormerName()
        let usual = AIRamPaths().boardDB.path
        let saved = BoardPreferences.selectedDatabase.map { AIRamPaths.standardize($0).path }
            .flatMap { $0 == usual || PipeStore.probeDatabase(at: $0) != nil ? $0 : nil }
        let path = explicit ?? saved ?? usual
        databasePath = path
        service = BoardService(database: path)
        for name in [AIRamIPC.boardChangedNotificationName, AIRamIPC.formerNotificationName] {
            observers.addDistributed(name: name) { [weak self] _ in
                Task { @MainActor in await self?.refresh() }
            }
        }
        // The notification is the fast path. The timer also covers a missed one and moves "now" on.
        polling = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    // MARK: - What the list shows

    var project: BoardProject? { contents.projects.first { $0.id == filter.project } }

    func color(of projectID: String) -> ProjectColor {
        guard let project = contents.projects.first(where: { $0.id == projectID }), !project.isLoose else { return .loose }
        return ProjectColor(index: project.index)
    }

    /// Done tasks stay folded unless a filter finds them, and the open task never disappears from under the drawer.
    var groups: [(project: BoardProject, tasks: [BoardTask])] {
        let shown = contents.tasks.filter { task in
            task.id == openTask || (filter.matches(task) && (task.status != .done || showsDone || filter.narrows))
        }
        let byProject = Dictionary(grouping: shown, by: \.projectID)
        return contents.projects.compactMap { project in
            guard let tasks = byProject[project.id] else { return nil }
            return (project, BoardStatus.listOrder.flatMap { status in tasks.filter { $0.status == status } })
        }
    }

    var doneCount: Int { !filter.narrows ? contents.tasks.filter { $0.status == .done && filter.matches($0) }.count : 0 }
    var hiddenCount: Int { contents.tasks.filter { $0.isHidden && (filter.project == nil || $0.projectID == filter.project) }.count }

    // MARK: - Moving around

    func toggle(_ task: BoardTask) { openTask == task.id ? close() : open(task.id) }

    func open(_ id: String) {
        (openTask, tab, editor, menu) = (id, .task, nil, nil)
        searchBeganOverTask = false
        Task {
            await refresh()
            if openTask == id, detail?.task.id == id { onDrawer(true) }
        }
    }

    func close() {
        (openTask, editor, menu) = (nil, nil, nil)
        onDrawer(false)
    }

    /// Escape leaves one thing at a time, the latest first: a menu, a field, a selection, the task, the search.
    func escape() {
        if menu != nil {
            (menu, editor) = (nil, editor == .project ? nil : editor)
        } else if editor != nil {
            editor = nil
        } else if !selection.isEmpty {
            clearSelection()
        } else if isSearching && (openTask == nil || searchBeganOverTask) {
            endSearch()
        } else if openTask != nil {
            close()
        } else if filter.hidden {
            showHidden(false)
        }
    }

    func choose(project id: String?) {
        filter.project = id
        clearSelection()
        (menu, editor) = (nil, nil)
        if let id, let open = contents.tasks.first(where: { $0.id == openTask }), open.projectID != id { close() }
    }

    func choose(status: BoardStatus?) { (filter.status, menu) = (status, nil); clearSelection() }
    func toggleWaiting() { (filter.waiting, menu) = (!filter.waiting, nil); clearSelection() }
    func clearFilter() { (filter.status, filter.waiting) = (nil, false); clearSelection() }

    func showHidden(_ on: Bool) {
        (filter.hidden, menu, notice) = (on, nil, nil)
        clearSelection()
        if openTask != nil { close() }
    }

    // MARK: - Search

    func beginSearch() {
        if !isSearching { (isSearching, searchBeganOverTask) = (true, openTask != nil) }
        (menu, editor) = (nil, nil)
        searchRequests += 1
    }

    func search(_ text: String) {
        guard text != filter.search else { return }
        filter.search = text
        clearSelection()
    }

    func endSearch() {
        isSearching = false
        search("")
    }

    // MARK: - Several tasks at once

    /// Command-click picks one task, Shift-click everything up to it. While something is picked, a plain click picks too.
    func click(_ task: BoardTask, command: Bool, shift: Bool) {
        if shift, let anchor = selectionAnchor ?? openTask {
            let rows = groups.flatMap(\.tasks).map(\.id)
            if let from = rows.firstIndex(of: anchor), let to = rows.firstIndex(of: task.id) {
                selection.formUnion(rows[min(from, to)...max(from, to)])
                selectionAnchor = task.id
                return
            }
        }
        if command || shift || !selection.isEmpty { select(task) } else { toggle(task) }
    }

    func select(_ task: BoardTask) {
        if selection.remove(task.id) == nil { selection.insert(task.id) }
        (selectionAnchor, notice) = (selection.isEmpty ? nil : task.id, nil)
    }

    func selectAll() {
        selection = Set(groups.flatMap(\.tasks).filter(filter.matches).map(\.id))
        notice = nil
    }

    func clearSelection() { if !selection.isEmpty { (selection, selectionAnchor) = ([], nil) } }

    // MARK: - Hiding

    /// Nothing is deleted. The task keeps its status, additions and log, and can be brought back.
    func setHidden(_ hidden: Bool, _ ids: [String], undoable: Bool = true) {
        guard !ids.isEmpty else { return }
        menu = nil
        let tasks = contents.tasks.filter { ids.contains($0.id) }
        let working = hidden ? tasks.filter { $0.status == .inProgress }.count : 0
        change({ try $0.setHidden(hidden, taskIDs: ids, actor: .person) }, then: { changed in
            self.clearSelection()
            guard !changed.isEmpty else { return }
            if hidden, let open = self.openTask, changed.contains(open) { self.close() }
            let what = changed.count == 1 ? tasks.first { $0.id == changed[0] }?.key ?? "Task" : "\(changed.count) tasks"
            let still = working == 0 ? "" : changed.count == 1 ? ", still in progress" : ", \(working) still in progress"
            self.show(Notice(ids: changed, hidden: hidden, text: "\(what) \(hidden ? "hidden" : "unhidden")\(still)"))
            if undoable { self.registerUndo(of: hidden, changed) }
        })
    }

    /// Registers the way back at once, so that Command-Z walks through several steps and Shift-Command-Z returns.
    private func registerUndo(of hidden: Bool, _ ids: [String]) {
        undo?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                model.registerUndo(of: !hidden, ids)
                model.setHidden(!hidden, ids, undoable: false)
            }
        }
        undo?.setActionName("Hide")
    }

    func undoNotice() {
        guard let notice else { return }
        setHidden(!notice.hidden, notice.ids, undoable: false)
    }

    private func show(_ next: Notice) {
        notice = next
        Task {
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            if notice == next { notice = nil }
        }
    }

    func toggle(menu next: Menu) { (menu, editor) = (menu == next ? nil : next, nil) }

    func edit(_ next: Editor?) {
        menu = next == .project ? .project : nil
        editor = next
    }

    // MARK: - Changes, all through the rules in AIRamCore

    private func change<T: Sendable>(_ body: @escaping @Sendable (PipeStore) throws -> T, then: @escaping @MainActor (T) -> Void = { _ in }) {
        Task {
            do {
                let result = try await service.change(body)
                await refresh()
                then(result)
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    private func trimmed(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Without a project the task goes to the one for tasks without a repository.
    func createTask(_ title: String, projectID: String?) {
        guard let title = trimmed(title) else { return }
        change({ store in
            let target = try projectID ?? store.looseProject()
            return try store.addBoardTask(title: title, projectID: target, actor: .person).task.id
        }, then: { self.editor = nil; self.open($0) })
    }

    func createProject(_ name: String) {
        guard let name = trimmed(name) else { return }
        change({ try $0.createBoardProject(name: name).id }, then: { self.choose(project: $0) })
    }

    func write(_ text: String) {
        guard let text = trimmed(text), let id = openTask else { return }
        let describing = editor == .description
        change({ store in
            if describing { try store.describe(id, text: text) } else { try store.addAddition(to: id, text: text, actor: .person) }
        }, then: { self.editor = nil })
    }

    func move(to status: BoardStatus) {
        guard let id = openTask else { return }
        menu = nil
        change { try $0.moveBoardTask(id, to: status, by: .person, actor: .person) }
    }

    func upgrade() { change { _ = try $0.upgradeBoard() } }

    func refresh() async {
        let task = openTask, database = databasePath
        do {
            let next = try await service.contents(task: task)
            guard task == openTask, database == databasePath else { return }
            if contents != next { contents = next }
            if let fresh = next.detail, detail != fresh { detail = fresh }
            if task != nil, next.detail == nil { close() }
            if let id = filter.project, !next.projects.contains(where: { $0.id == id }) { filter.project = nil }
            if readError != nil { readError = nil }
            BoardNotifier.shared.observe(next)
        } catch {
            guard database == databasePath else { return }
            if readError != error.localizedDescription { readError = error.localizedDescription }
        }
    }

    // MARK: - Settings

    func refreshEnvironment() async {
        databases = await service.discoverDatabases(savedCustom: BoardPreferences.customDatabases)
        cliStatus = PipeStore.discoverCLI()
    }

    func selectDatabase(_ path: String, rememberCustom: Bool = false) async {
        let path = AIRamPaths.standardize(path).path
        if rememberCustom, !BoardPreferences.customDatabases.contains(path) { BoardPreferences.customDatabases.append(path) }
        if !hasExplicitDatabase { BoardPreferences.selectedDatabase = path }
        BoardNotifier.shared.reset()
        if openTask != nil { close() }
        await service.selectDatabase(path)
        databasePath = path
        filter = BoardFilter()
        (isSearching, notice) = (false, nil)
        clearSelection()
        undo?.removeAllActions(withTarget: self)
        await refreshEnvironment()
        await refresh()
    }

    func linkCLI() async throws -> String {
        let linked = try await service.change { _ in try PipeStore.linkBundledCLI() }
        await refreshEnvironment()
        return linked
    }

    func importLegacyDatabases() async throws -> String {
        let result = try await service.change { _ in
            let raw = try PipeStore().importLegacyDatabases()
            return (imported: raw["imported"] as? [String] ?? [], skipped: raw["skipped"] as? [String] ?? [])
        }
        await refreshEnvironment()
        if result.imported.isEmpty {
            return result.skipped.isEmpty ? "No legacy tactical database found in ~/.toolbelt/ai-board." : "Already present: \(result.skipped.joined(separator: ", "))"
        }
        return "Imported \(result.imported.joined(separator: ", ")) into ~/.ai-ram"
    }
}
