@testable import AIBoardCore
import Foundation
import XCTest

final class BoardTests: XCTestCase {
    private var home: URL!
    private var store: PipeStore!
    private let codex = BoardActor(name: "codex", session: "9f2c")
    private let kimi = BoardActor(name: "kimi", session: "7d03")

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appending(path: "aiboard-board-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        store = PipeStore(paths: AIBoardPaths(home: home, boardDBOverride: home.appending(path: "board.db")))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: home)
    }

    private func task(_ title: String = "Send the queue", _ status: BoardStatus = .toDo, project: String? = nil) throws -> String {
        let projectID = try project ?? store.boardContents().projects.first?.id ?? store.createBoardProject(name: "orchard").id
        let created = try store.addBoardTask(title: title, description: "As asked.", projectID: projectID, actor: .person).task, key = created.key
        if status != .draft { try store.moveBoardTask(created.id, to: status, by: .person, actor: .person) }
        return key
    }

    private func status(_ key: String) throws -> BoardStatus { try store.boardDetail(key).task.status }

    private func assertRefused(_ part: String, line: UInt = #line, _ body: () throws -> Void) {
        XCTAssertThrowsError(try body(), line: line) {
            XCTAssertTrue($0.localizedDescription.contains(part), "\($0.localizedDescription)", line: line)
        }
    }

    // MARK: - Rules

    func testAnAdditionReturnsAReviewedOrDoneTaskAndMovesNothingElse() throws {
        for (before, after) in [(BoardStatus.draft, BoardStatus.draft), (.toDo, .toDo), (.inProgress, .inProgress), (.inReview, .toDo), (.done, .toDo)] {
            let key = try task("From \(before)", before)
            XCTAssertEqual(try store.addAddition(to: key, text: "Also this", actor: .person), "\(key).1")
            let detail = try store.boardDetail(key)
            XCTAssertEqual(detail.task.status, after, "from \(before)")
            XCTAssertEqual(detail.description, "As asked.")
            XCTAssertEqual(detail.additions, [BoardAddition(number: 1, text: "Also this", state: .open)])
            XCTAssertEqual(detail.task.waiting, 1)
        }
    }

    func testDescriptionIsWrittenOnceAndNeverAgain() throws {
        let project = try store.createBoardProject(name: "lantern")
        let key = try store.addBoardTask(title: "Only a title", projectID: project.id, actor: .person).task.key
        try store.describe(key, text: "First")
        assertRefused("never changes") { try store.describe(key, text: "Second") }
        try store.addAddition(to: key, text: "More", actor: .person)
        XCTAssertEqual(try store.boardDetail(key).description, "First")
    }

    func testAnAdditionIsTakenAndFinishedOnItsOwn() throws {
        let key = try task()
        try store.take(key, actor: codex)
        try store.reportWork(key, text: "Sending resumes. 9 tests pass.", finish: true, actor: codex)
        try store.addAddition(to: key, text: "Nothing may arrive twice", actor: .person)
        try store.addAddition(to: key, text: "At most once a minute", actor: .person)
        try store.take("\(key).1", actor: kimi)
        XCTAssertEqual(try status(key), .inProgress)
        assertRefused("already taken by kimi") { try store.take("\(key).1", actor: codex) }
        assertRefused("Take \(key).2 before") { try store.reportWork("\(key).2", text: "x", finish: true, actor: kimi) }
        try store.reportWork("\(key).1", text: "200 lost replies tested.", finish: true, actor: kimi)
        XCTAssertEqual(try status(key), .inProgress, "one addition is still open")
        try store.take("\(key).2", actor: kimi)
        try store.reportWork("\(key).2", text: "Once a minute.", finish: true, actor: kimi)
        XCTAssertEqual(try status(key), .inReview)
        assertRefused("already done") { try store.take("\(key).2", actor: codex) }
        assertRefused("no addition") { try store.take("\(key).9", actor: codex) }

        let detail = try store.boardDetail(key)
        XCTAssertEqual(detail.outcome().result, "Sending resumes. 9 tests pass.")
        XCTAssertEqual(detail.outcome().actor, codex)
        XCTAssertEqual(detail.outcome(addition: 1).result, "200 lost replies tested.")
        XCTAssertEqual(detail.outcome(addition: 1).actor, kimi)
        XCTAssertEqual(detail.outcome(addition: 2).state, .done)
    }

    func testTakingATaskTakesItsOpenAdditionsAndGivingItBackReleasesThem() throws {
        let key = try task()
        try store.addAddition(to: key, text: "One", actor: .person)
        try store.addAddition(to: key, text: "Two", actor: .person)
        try store.take(key, actor: codex)
        XCTAssertEqual(try store.boardDetail(key).additions.map(\.state), [.taken, .taken])
        XCTAssertEqual(try store.boardDetail(key).log.last?.also, [1, 2])
        assertRefused("already in progress") { try store.take(key, actor: kimi) }
        try store.reportWork("\(key).1", text: "Done one", finish: true, actor: codex)
        try store.moveBoardTask(key, to: .toDo, by: .agent, actor: codex)
        XCTAssertEqual(try store.boardDetail(key).additions.map(\.state), [.done, .open])
    }

    func testOnlyThePersonStartsADraftAndMarksDone() throws {
        let draft = try task("Draft", .draft)
        assertRefused("draft") { try store.take(draft, actor: codex) }
        assertRefused("draft") { try store.moveBoardTask(draft, to: .toDo, by: .agent, actor: codex) }
        let key = try task()
        assertRefused("Use take") { try store.moveBoardTask(key, to: .inProgress, by: .agent, actor: codex) }
        assertRefused("before sending it to review") { try store.moveBoardTask(key, to: .inReview, by: .agent, actor: codex) }
        try store.take(key, actor: codex)
        assertRefused("Only the person") { try store.moveBoardTask(key, to: .done, by: .agent, actor: codex) }
        try store.moveBoardTask(key, to: .inReview, by: .agent, actor: codex)
        try store.moveBoardTask(key, to: .done, by: .person, actor: .person)
        XCTAssertEqual(try status(key), .done)
        assertRefused("amend") { try store.moveBoardTask(key, to: .toDo, by: .agent, actor: codex) }
    }

    func testUnfinishedAdditionsHoldATaskBackForEverybody() throws {
        let key = try task("Held", .inProgress)
        try store.addAddition(to: key, text: "Open", actor: .person)
        for target in [BoardStatus.inReview, .done] {
            assertRefused("1 unfinished addition.") { try store.moveBoardTask(key, to: target, by: .person, actor: .person) }
        }
        assertRefused("unfinished") { try store.reportWork(key, text: "Ready", finish: true, actor: codex) }
        XCTAssertFalse(try store.boardDetail(key).log.contains { $0.text == "Ready" }, "a refused report leaves nothing behind")
    }

    func testThePersonIsOfferedOnlyStatusesThatWork() throws {
        for current in BoardStatus.allCases {
            XCTAssertEqual(BoardRules.choices(unfinished: 0, current: current), BoardStatus.allCases)
            let key = try task("From \(current)", current)
            let id = try store.boardDetail(key).task.id
            let db = try store.connect()
            try db.run("INSERT INTO task_additions(task_id, number, body) VALUES (?,1,'Open')", [.text(id)])
            let offered = BoardRules.choices(unfinished: 1, current: current)
            XCTAssertTrue(offered.contains(current))
            for status in BoardStatus.allCases where status != current {
                let works = (try? store.moveBoardTask(key, to: status, by: .person, actor: .person)) != nil
                XCTAssertEqual(works, offered.contains(status), "\(current) to \(status)")
                try db.run("UPDATE tasks SET status=? WHERE id=?", [.text(current.databaseValue), .text(id)])
            }
        }
    }

    func testOnlyAnExplicitFlagOpensTheAppBehindOthers() {
        XCTAssertFalse(AIBoardPaths.opensInBackground(["AI Board", "--db", "/tmp/board.db"]))
        XCTAssertTrue(AIBoardPaths.opensInBackground(["AI Board", "--db", "/tmp/board.db", "--background"]))
    }

    func testAnAgentCannotSignAsThePerson() throws {
        XCTAssertEqual(try BoardActor.current(explicit: "User", environment: [:]).label, "agent")
        XCTAssertEqual(try BoardActor.current(explicit: "you/1", environment: [:]).label, "agent")
        XCTAssertEqual(try BoardActor.current(explicit: nil, environment: ["CLAUDE_CODE_SESSION_ID": "01a4-41be"]).stored, "claude/01a4-41be")
        XCTAssertEqual(try BoardActor.current(explicit: "codex/9f2c", environment: ["AI_BOARD_ACTOR": "x"]), codex)
        XCTAssertEqual(BoardActor(stored: "Codex (Night | shift) | abc-1"), BoardActor(name: "codex", session: "abc-1"))
        XCTAssertEqual(BoardActor(stored: "User").label, "You")
    }

    func testNotesBetweenTurningPointsAreGrouped() throws {
        let key = try task()
        try store.take(key, actor: codex)
        for note in ["One", "Two", "Three"] { try store.reportWork(key, text: note, finish: false, actor: codex) }
        try store.reportWork(key, text: "Ready", finish: true, actor: codex)
        let moments = try store.boardDetail(key).moments
        XCTAssertEqual(moments.count, 4)
        guard case .event(let ready) = moments[0], case .notes(let notes) = moments[1], case .event(let taken) = moments[2] else {
            return XCTFail("\(moments)")
        }
        XCTAssertEqual(ready.to, .inReview)
        XCTAssertEqual(notes.map(\.text), ["Three", "Two", "One"])
        XCTAssertEqual(taken.kind, .taken)
    }

    // MARK: - Projects and references

    func testProjectsGetDifferentKeysAndColoursStayWithTheOrderOfCreation() throws {
        let names = ["orchard", "ocean", "Oak", "O", "o2"]
        let projects = try names.map { try store.createBoardProject(name: $0) }
        XCTAssertEqual(projects.map(\.prefix), ["O", "OC", "OA", "O2", "O3"])
        XCTAssertEqual(try store.boardContents().projects.map(\.index), [0, 1, 2, 3, 4])
        XCTAssertThrowsError(try store.createBoardProject(name: "Orchard"))
    }

    func testTasksWithoutARepositoryHaveTheirOwnProject() throws {
        let plain = home.appending(path: "plain")
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
        let first = try store.projectForNewTask(named: nil, directory: plain)
        XCTAssertEqual(try store.projectForNewTask(named: nil, directory: nil), first)
        _ = try store.createBoardProject(name: "later")
        let projects = try store.boardContents().projects
        XCTAssertEqual(projects.map(\.name), ["later", BoardRules.looseProjectName], "it stays last")
        XCTAssertTrue(projects[1].isLoose)
    }

    func testANewTaskGoesToTheProjectOfTheRepositoryAlsoFromAWorktree() throws {
        let repo = home.appending(path: "atlas"), tree = home.appending(path: "atlas-fix")
        func git(_ arguments: String...) throws {
            let out = try SubprocessRunner.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: arguments, captureStderr: false, timeoutSeconds: 10)
            XCTAssertEqual(out.status, 0, arguments.joined(separator: " "))
        }
        try git("init", "-q", repo.path)
        assertRefused("No project has the repository") { _ = try store.projectForNewTask(named: nil, directory: repo) }
        let byName = try store.createBoardProject(name: "atlas")
        XCTAssertEqual(try store.projectForNewTask(named: nil, directory: repo), byName.id)
        try git("-C", repo.path, "-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-q", "--allow-empty", "-m", "x")
        try git("-C", repo.path, "worktree", "add", "-q", tree.path)
        let other = try store.createBoardProject(name: "maps", repository: tree.path)
        XCTAssertEqual(other.repository, repo.resolvingSymlinksInPath().path)
        XCTAssertEqual(try store.projectForNewTask(named: nil, directory: tree), other.id)
        assertRefused("no project 'typo'") { _ = try store.projectForNewTask(named: "typo", directory: repo) }
    }

    func testReferencesFindOneTaskOrSayWhy() throws {
        let key = try task()
        let id = try store.boardDetail(key).task.id
        XCTAssertEqual(try store.boardDetail("o-1").task.id, id)
        XCTAssertEqual(try store.boardDetail(id.uppercased()).task.id, id)
        XCTAssertEqual(try store.boardDetail("#1", project: "orchard").task.id, id)
        let twin = try store.createProject(name: "other", taskPrefix: "O")
        _ = try task("Twin", project: twin.id)
        assertRefused("exists in") { _ = try store.boardDetail("O-1") }
        XCTAssertEqual(try store.boardDetail("O-1", project: "orchard").task.id, id)
        for bad in ["O-1.0", "O-1.x", "O-1.", "O-99", "nothing"] { XCTAssertThrowsError(try store.boardDetail(bad)) }
    }

    // MARK: - Filter

    func testFilterCombinesProjectStatusAndWaiting() throws {
        let one = try store.createBoardProject(name: "orchard").id, two = try store.createBoardProject(name: "ferry").id
        let a = try task("A", .toDo, project: one), b = try task("B", .toDo, project: two)
        let c = try task("C", .done, project: one)
        try store.addAddition(to: a, text: "x", actor: .person)
        let tasks = try store.boardContents().tasks
        func keys(_ filter: BoardFilter) -> Set<String> { Set(tasks.filter(filter.matches).map(\.key)) }
        XCTAssertEqual(keys(BoardFilter()), [a, b, c])
        XCTAssertEqual(keys(BoardFilter(project: one)), [a, c])
        XCTAssertEqual(keys(BoardFilter(status: .toDo)), [a, b])
        XCTAssertEqual(keys(BoardFilter(waiting: true)), [a])
        XCTAssertEqual(keys(BoardFilter(project: two, waiting: true)), [])
        XCTAssertEqual(keys(BoardFilter(project: one, status: .toDo, waiting: true)), [a])
        try store.take("\(a).1", actor: codex)
        XCTAssertEqual(try store.boardContents().tasks.filter(BoardFilter(waiting: true).matches), [])
    }

    // MARK: - Search

    func testSearchReadsTitleKeyDescriptionAndAdditions() throws {
        let one = try store.createBoardProject(name: "orchard").id, two = try store.createBoardProject(name: "ferry").id
        let a = try store.addBoardTask(title: "Send the queue", description: "Entries must reach the server on their own once the phone is online.", projectID: one, actor: .person).task.key
        let b = try store.addBoardTask(title: "Забрать ёлку", description: "Крупный ШРИФТ", projectID: two, actor: .person).task.key
        let c = try task("Finished queue", .done, project: two)
        try store.addAddition(to: a, text: "On mobile data at most once a minute", actor: .person)
        let tasks = try store.boardContents().tasks
        func keys(_ filter: BoardFilter) -> Set<String> { Set(tasks.filter(filter.matches).map(\.key)) }
        XCTAssertEqual(keys(BoardFilter(search: "QUEUE")), [a, c])
        XCTAssertEqual(keys(BoardFilter(search: " queue  server ")), [a], "every word, wherever it is")
        XCTAssertEqual(keys(BoardFilter(search: a.lowercased())), [a])
        XCTAssertEqual(keys(BoardFilter(search: "\(a).1")), [a])
        XCTAssertEqual(keys(BoardFilter(search: "minute")), [a])
        XCTAssertEqual(keys(BoardFilter(search: "елку шрифт")), [b])
        XCTAssertEqual(keys(BoardFilter(search: "nowhere")), [])
        XCTAssertEqual(keys(BoardFilter(search: "   ")), [a, b, c])
        XCTAssertFalse(BoardFilter(search: "   ").narrows)
        XCTAssertEqual(keys(BoardFilter(project: two, search: "queue")), [c])
        XCTAssertEqual(keys(BoardFilter(status: .draft, waiting: true, search: "queue")), [a])

        let found = try XCTUnwrap(tasks.first { $0.key == a })
        XCTAssertNil(BoardFilter(search: "send").excerpt(from: found), "the title shows it")
        XCTAssertEqual(BoardFilter(search: "minute").excerpt(from: found), "\(a).1  …at most once a minute")
        XCTAssertEqual(BoardFilter(search: "server").excerpt(from: found), "…must reach the server on their own once the phone is online.")
        XCTAssertEqual(BoardFilter(search: "entries").excerpt(from: found), "Entries must reach the server on their own once the phone is online.")
    }

    // MARK: - Hidden tasks

    func testAHiddenTaskLeavesListsAndCountsAndComesBackUnchanged() throws {
        let project = try store.createBoardProject(name: "orchard").id
        let key = try task("Old one", .inReview, project: project), other = try task("Other", project: project)
        try store.addAddition(to: key, text: "More", actor: .person)
        let before = try store.boardDetail(key)
        XCTAssertEqual(try store.setHidden(true, taskIDs: [before.task.id, "gone"], actor: .person), [before.task.id])
        XCTAssertEqual(try store.setHidden(true, taskIDs: [before.task.id], actor: .person), [], "hiding twice changes nothing")
        let hidden = try store.boardContents()
        XCTAssertEqual(hidden.projects.first?.count, 1)
        XCTAssertEqual(hidden.tasks.filter(BoardFilter().matches).map(\.key), [other])
        XCTAssertEqual(hidden.tasks.filter(BoardFilter(search: "old").matches), [])
        XCTAssertEqual(hidden.tasks.filter(BoardFilter(waiting: true).matches), [])
        XCTAssertEqual(hidden.tasks.filter(BoardFilter(hidden: true).matches).map(\.key), [key])
        XCTAssertEqual(hidden.tasks.filter(BoardFilter(hidden: true, search: "more").matches).map(\.key), [key])
        XCTAssertEqual(try store.setHidden(false, taskIDs: [before.task.id], actor: .person), [before.task.id])
        let after = try store.boardDetail(key)
        XCTAssertEqual(after.task, before.task, "also the time, so an old task does not look new")
        XCTAssertEqual(after.additions, before.additions)
        XCTAssertEqual(after.log.map(\.kind), before.log.map(\.kind) + [.hidden, .unhidden])
        XCTAssertEqual(after.log.last?.actor, .person)
    }

    func testAHiddenTaskCannotBeTakenOrChanged() throws {
        let key = try task()
        try store.addAddition(to: key, text: "One", actor: .person)
        try store.setHidden(true, taskIDs: [store.boardDetail(key).task.id], actor: .person)
        assertRefused("is hidden") { try store.take(key, actor: codex) }
        assertRefused("is hidden") { try store.take("\(key).1", actor: codex) }
        assertRefused("is hidden") { try store.addAddition(to: key, text: "Two", actor: codex) }
        assertRefused("is hidden") { try store.moveBoardTask(key, to: .done, by: .person, actor: .person) }
        assertRefused("is hidden") { try store.describe(key, text: "x") }
        XCTAssertEqual(try store.boardDetail(key).additions.map(\.state), [.open])
    }

    func testWorkUnderWayOnAHiddenTaskIsNotLost() throws {
        let key = try task()
        try store.take(key, actor: codex)
        try store.setHidden(true, taskIDs: [store.boardDetail(key).task.id], actor: .person)
        XCTAssertEqual(try status(key), .inProgress)
        try store.reportWork(key, text: "Halfway", finish: false, actor: codex)
        try store.reportWork(key, text: "Ready", finish: true, actor: codex)
        let detail = try store.boardDetail(key)
        XCTAssertTrue(detail.task.isHidden, "a report does not bring it back")
        XCTAssertEqual(detail.task.status, .inReview)
        XCTAssertEqual(detail.outcome().result, "Ready")
    }

    func testHidingManyIsOneChange() throws {
        let project = try store.createBoardProject(name: "orchard").id
        for index in 0..<150 { _ = try store.addBoardTask(title: "Task \(index)", projectID: project, actor: .person) }
        let ids = try store.boardContents().tasks.map(\.id)
        XCTAssertEqual(try store.setHidden(true, taskIDs: ids, actor: .person).count, 150)
        XCTAssertEqual(try store.boardContents().tasks.filter(BoardFilter().matches), [])
        XCTAssertEqual(try store.setHidden(false, taskIDs: ids, actor: .person).count, 150)
    }

    // MARK: - Boards made by an older version

    /// The tables exactly as version 0.4.1 leaves them.
    private func makeOlderBoard() throws -> (key: String, member: String, stream: String) {
        let project = try store.createProject(name: "orchard")
        let stream = try XCTUnwrap(store.createStream(project: project.id, name: "One")["id"] as? String)
        for title in ["First", "Second"] { _ = try store.createTask(project: project.id, streamID: stream, title: title, body: "As asked.") }
        let member = try XCTUnwrap(store.bindAgent(target: stream, checkout: home, vendor: "Codex", sessionName: "Night", sessionID: "abc")["member_id"] as? String)
        XCTAssertNotNil(try store.claim(memberID: member, taskRef: "1"))
        _ = try store.report(memberID: member, taskRef: "1", attempt: 1, kind: .progress, body: "Halfway")
        _ = try store.report(memberID: member, taskRef: "1", attempt: 1, kind: .done, body: "## All good\n\nDetails", forReview: true)
        let db = try store.connect()
        try db.execute("DROP TABLE task_events")
        try db.execute("DROP TABLE task_additions")
        try db.execute("ALTER TABLE projects DROP COLUMN repo_path")
        try db.execute("ALTER TABLE tasks DROP COLUMN hidden_at")
        return ("O-1", member, stream)
    }

    private func dump(_ tables: [String]) throws -> [String] {
        let db = try SQLiteConnection.openQueryOnly(path: store.paths.boardDB.path, applicationID: PipeStore.applicationID)
        return try tables.flatMap { table in
            let columns = try db.tableColumns(table).subtracting(["repo_path", "hidden_at"]).sorted().map { "quote(\($0))" }.joined(separator: "||'|'||")
            return try db.query("SELECT \(columns) FROM \(table) ORDER BY rowid") { $0.string(0) }
        }
    }

    func testAnOlderBoardIsReadableAndRefusesChangesUntilUpdated() throws {
        let old = try makeOlderBoard()
        let contents = try store.boardContents(taskID: store.boardDetail(old.key).task.id)
        XCTAssertFalse(contents.isCurrent)
        XCTAssertEqual(contents.tasks.map(\.status).sorted { $0.rawValue < $1.rawValue }, [.inReview, .toDo])
        XCTAssertEqual(contents.detail?.log.map(\.kind), [.created, .taken, .report, .finished])
        XCTAssertEqual(contents.detail?.outcome().result, "All good")
        XCTAssertEqual(contents.detail?.outcome().actor?.stored, "codex/abc")
        let before = try dump(["projects", "tasks", "reports", "members"])
        assertRefused("older version") { try store.addAddition(to: old.key, text: "x", actor: .person) }
        assertRefused("older version") { try store.take("O-2", actor: codex) }
        assertRefused("older version") { _ = try store.createBoardProject(name: "new") }
        assertRefused("older version") { _ = try store.looseProject() }
        let ids = contents.tasks.map(\.id)
        assertRefused("older version") { try store.setHidden(true, taskIDs: ids, actor: .person) }
        XCTAssertEqual(contents.tasks.filter(BoardFilter(search: "first asked").matches).map(\.key), [old.key], "an older board can be searched")
        XCTAssertEqual(try dump(["projects", "tasks", "reports", "members"]), before)
        XCTAssertFalse(try store.boardContents().isCurrent)
    }

    func testUpdatingKeepsEveryRowAndRunsOnce() throws {
        let old = try makeOlderBoard()
        let tables = ["projects", "streams", "tasks", "reports", "members", "agent_bindings"]
        let before = try dump(tables)
        XCTAssertTrue(try store.upgradeBoard())
        XCTAssertFalse(try store.upgradeBoard())
        XCTAssertEqual(try dump(tables), before)
        let db = try store.connect()
        XCTAssertEqual(try db.scalarText("PRAGMA integrity_check"), "ok")
        XCTAssertEqual(try db.scalarInt("PRAGMA user_version"), 1, "older versions refuse any other number")
        try store.addAddition(to: old.key, text: "One more", actor: .person)
        XCTAssertEqual(try status(old.key), .toDo)
        XCTAssertEqual(try store.boardDetail(old.key).log.map(\.kind), [.created, .report, .finished, .added])
        let id = try store.boardDetail(old.key).task.id
        XCTAssertEqual(try store.setHidden(true, taskIDs: [id], actor: .person), [id], "one update also brings hiding")
    }

    func testStreamCommandsAndTheBoardShareOneTask() throws {
        let old = try makeOlderBoard()
        try store.upgradeBoard()
        try store.addAddition(to: old.key, text: "One more", actor: .person)
        try store.take("\(old.key).1", actor: kimi)
        try store.reportWork("\(old.key).1", text: "Finished", finish: true, actor: kimi)
        let shared = try store.reports(streamID: old.stream).reports
        XCTAssertEqual(shared.map(\.body), ["Halfway", "## All good\n\nDetails", "O-1.1: Finished"])
        XCTAssertEqual(shared.last?.kind, "done")
        XCTAssertEqual(try store.boardDetail(old.key).log.filter { $0.text.contains("Finished") }.count, 1, "shown once")
        XCTAssertEqual(try store.claim(memberID: old.member, taskRef: "2")?.seq, 2)
        XCTAssertEqual(try status("O-2"), .inProgress)
        try store.reportWork("O-2", text: "Same words", finish: false, actor: kimi)
        try store.reportWork("O-2", text: "Same words", finish: false, actor: kimi)
        XCTAssertEqual(try store.boardDetail("O-2").log.filter { $0.text == "Same words" }.count, 2)
        _ = try store.setStatus(taskRef: old.key, status: "done", projectID: store.boardContents().projects[0].id)
        _ = try store.deleteTask(taskRef: store.boardDetail(old.key).task.id)
        let db = try store.connect()
        XCTAssertEqual(try db.scalarInt("SELECT COUNT(*) FROM task_additions"), 0, "deleting a task the old way leaves no rows behind")
    }

    func testTwoAgentsCannotTakeTheSameAddition() throws {
        let key = try task("Race", .inProgress)
        try store.addAddition(to: key, text: "Once", actor: .person)
        let paths = store.paths
        let wins = LockedCount()
        DispatchQueue.concurrentPerform(iterations: 8) { index in
            if (try? PipeStore(paths: paths).take("\(key).1", actor: BoardActor(name: "agent\(index)"))) != nil { wins.add() }
        }
        XCTAssertEqual(wins.value, 1)
    }

    // MARK: - CLI and MCP

    func testTheMCPToolRunsTheWholeCycle() throws {
        let server = AIBoardMCPServer(paths: store.paths)
        func call(_ arguments: [String: Any]) throws -> (failed: Bool, body: String, json: [String: Any]) {
            let request: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": "board", "arguments": arguments]]
            let data = try XCTUnwrap(server.handleRequestData(JSONSerialization.data(withJSONObject: request)))
            let result = try XCTUnwrap((JSONSerialization.jsonObject(with: data) as? [String: Any])?["result"] as? [String: Any])
            let text = try XCTUnwrap((result["content"] as? [[String: Any]])?.first?["text"] as? String)
            return (result["isError"] as? Bool ?? true, text, (try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]) ?? [:])
        }
        XCTAssertEqual(try call(["action": "project", "project": "orchard"]).json["prefix"] as? String, "O")
        XCTAssertEqual(try call(["action": "add", "project": "orchard", "title": "Send", "text": "As asked."]).json["status"] as? String, "draft")
        XCTAssertTrue(try call(["action": "take", "task": "O-1"]).failed)
        try store.moveBoardTask("O-1", to: .toDo, by: .person, actor: .person)
        XCTAssertEqual(try call(["action": "amend", "task": "O-1", "text": "More", "as": "codex/9f2c"]).json["addition"] as? String, "O-1.1")
        XCTAssertEqual((try call(["action": "list", "waiting": true]).json["tasks"] as? [[String: Any]])?.count, 1)
        XCTAssertEqual(try call(["action": "take", "task": "O-1", "as": "codex/9f2c"]).json["description"] as? String, "As asked.")
        XCTAssertTrue(try call(["action": "status", "task": "O-1", "status": "done"]).failed)
        XCTAssertEqual(try call(["action": "report", "task": "O-1.1", "text": "Finished", "done": true]).json["status"] as? String, "in-review")
        try store.setHidden(true, taskIDs: [store.boardDetail("O-1").task.id], actor: .person)
        XCTAssertEqual(try call(["action": "list"]).json["total"] as? Int, 0)
        XCTAssertEqual(try call(["action": "list", "search": "send"]).json["total"] as? Int, 0)
        XCTAssertEqual(try call(["action": "list", "status": "in-review"]).json["total"] as? Int, 0)
        XCTAssertEqual(try call(["action": "list", "hidden": true]).json["total"] as? Int, 1)
        XCTAssertTrue(try call(["action": "amend", "task": "O-1", "text": "x"]).failed)
        XCTAssertNotNil(try call(["action": "report", "task": "O-1", "text": "Still here"]).json["hidden"], "the agent is told")
        try store.setHidden(false, taskIDs: [store.boardDetail("O-1").task.id], actor: .person)
        XCTAssertEqual(try call(["action": "list", "search": "send"]).json["total"] as? Int, 1)
        let shown = try call(["action": "show", "task": "O-1"]).json
        XCTAssertNil(shown["hidden"])
        XCTAssertEqual((shown["log"] as? [[String: Any]])?.count, 8)
        XCTAssertTrue(try call(["action": "upgrade"]).body.contains("unsupported"))
        XCTAssertTrue(try call(["action": "list", "limit": 0]).failed)
    }
}

private final class LockedCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func add() { lock.withLock { count += 1 } }
}
